// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {DecentralizedStableCoin} from "./DecentralizedStableCoin.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {AggregatorV3Interface, OracleLib} from "./Libraries/OracleLib.sol";

contract DSCEngine is ReentrancyGuard {
    error DSCEngine__MustMoreThanZero();
    error DSCEngine__TokenNotAllowed(address token);
    error DSCEngine__TokenAddressesAndPriceFeedAddressesAmountsDontMatch();
    error DSCEngine__AddressCantBeZero();
    error DSCEngine__TransferFailed();
    error DSCEngine__BreakHealthFactor(uint256 userHealthFactor);
    error DSCEngine__MintFailed();
    error DSCEngine__HealthFactorIsOk();
    error DSCEngine__HealthFactorIsNotImproved();
    error DSCEngine__DebtMustBeZeroOrAboveMinimum(uint256 userDebt, uint256 minimumDebt);
    error DSCEngine__DebtToCoverExceedsUserDebt(uint256 debtToCover, uint256 userDebt);
    error DSCEngine__InsufficientCollateralToRedeem(uint256 valueRemaining);

    using OracleLib for AggregatorV3Interface;

    uint256 private constant ADDITIONAL_FEED_PRECISION = 1e10;
    uint256 private constant PRECISION = 1e18;
    uint256 private constant LIQUIDATION_THRESHOLD = 50;
    uint256 private constant LIQUIDATION_PRECISION = 100;
    uint256 private constant LIQUIDATION_BONUS = 10;
    uint256 private constant MIN_HEALTH_FACTOR = 1e18;
    uint256 private constant MIN_DSC_MINTED = 100e18;

    address[] private s_collateralTokens;

    mapping(address collateralToken => address priceFeed) private s_priceFeeds;
    mapping(address collateralToken => uint8 tokenDecimals) private s_tokenDecimals;
    mapping(address collateralToken => uint8 priceFeedDecimals) private s_priceFeedDecimals;
    mapping(address user => mapping(address collateralToken => uint256 amount)) private s_collateralDeposited;
    mapping(address user => uint256 amount) private s_DSCMinted;
    DecentralizedStableCoin private immutable i_dsc;

    event CollateralDeposit(address indexed user, address indexed token, uint256 indexed amount);
    event CollateralRedeemed(address indexed redeemFrom, address indexed redeemTo, address token, uint256 amount);

    modifier moreThanZero(uint256 amount) {
        if (amount == 0) {
            revert DSCEngine__MustMoreThanZero();
        }
        _;
    }

    modifier isAllowedToken(address tokenAddress) {
        if (s_priceFeeds[tokenAddress] == address(0)) {
            revert DSCEngine__TokenNotAllowed(tokenAddress);
        }
        _;
    }

    constructor(address[] memory tokenAddresses, address[] memory priceFeedAddresses, address dscAddress) {
        if (tokenAddresses.length != priceFeedAddresses.length) {
            revert DSCEngine__TokenAddressesAndPriceFeedAddressesAmountsDontMatch();
        }
        if (dscAddress == address(0)) {
            revert DSCEngine__AddressCantBeZero();
        }
        for (uint256 i = 0; i < tokenAddresses.length; i++) {
            if (tokenAddresses[i] == address(0) || priceFeedAddresses[i] == address(0)) {
                revert DSCEngine__AddressCantBeZero();
            }
            s_priceFeeds[tokenAddresses[i]] = priceFeedAddresses[i];
            s_tokenDecimals[tokenAddresses[i]] = IERC20Metadata(tokenAddresses[i]).decimals();
            s_priceFeedDecimals[tokenAddresses[i]] = AggregatorV3Interface(priceFeedAddresses[i]).decimals();
            s_collateralTokens.push(tokenAddresses[i]);
        }
        i_dsc = DecentralizedStableCoin(dscAddress);
    }

    function depositCollateral(address tokenCollateralAddress, uint256 amount)
        public
        isAllowedToken(tokenCollateralAddress)
        moreThanZero(amount)
        nonReentrant
    {
        s_collateralDeposited[msg.sender][tokenCollateralAddress] += amount;
        emit CollateralDeposit(msg.sender, tokenCollateralAddress, amount);
        bool success = IERC20(tokenCollateralAddress).transferFrom(msg.sender, address(this), amount);
        if (!success) {
            revert DSCEngine__TransferFailed();
        }
    }

    function depositCollateralAndMintDsc(address tokenCollateralAddress, uint256 amountCollateral, uint256 amountMint)
        external
    {
        depositCollateral(tokenCollateralAddress, amountCollateral);
        mintDsc(amountMint);
    }

    function redeemCollateralForDSC(address collateralTokenToRedeem, uint256 amountToRedeem, uint256 amountToBurn)
        external
    {
        burnDsc(amountToBurn);
        redeemCollateral(collateralTokenToRedeem, amountToRedeem);
        _revertIfBrokenHealthFactor(msg.sender);
    }

    function redeemCollateral(address collateralToken, uint256 redeemAmount)
        public
        isAllowedToken(collateralToken)
        moreThanZero(redeemAmount)
        nonReentrant
    {
        _redeemCollateral(msg.sender, msg.sender, collateralToken, redeemAmount);
        _revertIfBrokenHealthFactor(msg.sender);
    }

    function mintDsc(uint256 amount) public moreThanZero(amount) nonReentrant {
        s_DSCMinted[msg.sender] += amount;
        _revertIfDebtIsBelowMinimum(msg.sender);
        _revertIfBrokenHealthFactor(msg.sender);
        bool success = i_dsc.mint(msg.sender, amount);
        if (!success) {
            revert DSCEngine__MintFailed();
        }
    }

    function burnDsc(uint256 amountToBurn) public moreThanZero(amountToBurn) nonReentrant {
        _burnDsc(amountToBurn, msg.sender, msg.sender);
        _revertIfDebtIsBelowMinimum(msg.sender);
    }

    function liquidate(address user, uint256 debtToCover) external moreThanZero(debtToCover) nonReentrant {
        uint256 startingHealthFactor = _healthFactor(user);
        if (startingHealthFactor >= MIN_HEALTH_FACTOR) {
            revert DSCEngine__HealthFactorIsOk();
        }
        _revertIfInvalidLiquidationDebt(user, debtToCover);

        (address[] memory tokensToRedeem, uint256[] memory amountsToRedeem,) = _previewLiquidation(user, debtToCover);

        _burnDsc(debtToCover, user, msg.sender);

        for (uint256 index = 0; index < tokensToRedeem.length; index++) {
            if (amountsToRedeem[index] > 0) {
                _redeemCollateral(user, msg.sender, tokensToRedeem[index], amountsToRedeem[index]);
            }
        }

        uint256 endingHealthFactor = _healthFactor(user);
        if (endingHealthFactor <= startingHealthFactor) {
            revert DSCEngine__HealthFactorIsNotImproved();
        }

        _revertIfBrokenHealthFactor(msg.sender);
    }

    ///////////////////
    // Private Functions
    ///////////////////

    function _redeemCollateral(
        address collateralFrom,
        address collateralTo,
        address collateralTokenAddress,
        uint256 redeemAmount
    ) private {
        s_collateralDeposited[collateralFrom][collateralTokenAddress] -= redeemAmount;
        emit CollateralRedeemed(collateralFrom, collateralTo, collateralTokenAddress, redeemAmount);
        bool success = IERC20(collateralTokenAddress).transfer(collateralTo, redeemAmount);
        if (!success) {
            revert DSCEngine__TransferFailed();
        }
    }

    function _burnDsc(uint256 amountDscToBurn, address onBehalfOf, address dscFrom) private {
        s_DSCMinted[onBehalfOf] -= amountDscToBurn;
        bool success = i_dsc.transferFrom(dscFrom, address(this), amountDscToBurn);
        if (!success) {
            revert DSCEngine__TransferFailed();
        }
        i_dsc.burn(amountDscToBurn);
    }

    //////////////////////////////
    // Private & Internal View & Pure Functions
    //////////////////////////////

    function _getAccountInformation(address user)
        private
        view
        returns (uint256 totalDscMint, uint256 collaetralValueInUsd)
    {
        totalDscMint = s_DSCMinted[user];
        collaetralValueInUsd = getAccountCollateralValue(user);
        return (totalDscMint, collaetralValueInUsd);
    }

    function _getUsdValue(address token, uint256 amount) private view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeed.staleCheckLatestRoundData();
        uint256 tokenAmountInWei = Math.mulDiv(amount, PRECISION, 10 ** s_tokenDecimals[token]);
        return Math.mulDiv(uint256(price), tokenAmountInWei, 10 ** s_priceFeedDecimals[token]);
    }

    function _revertIfBrokenHealthFactor(address user) private view {
        uint256 userHealthFactor = _healthFactor(user);
        if (userHealthFactor < MIN_HEALTH_FACTOR) {
            revert DSCEngine__BreakHealthFactor(userHealthFactor);
        }
    }

    function _revertIfDebtIsBelowMinimum(address user) private view {
        uint256 userDebt = s_DSCMinted[user];
        if (userDebt > 0 && userDebt < MIN_DSC_MINTED) {
            revert DSCEngine__DebtMustBeZeroOrAboveMinimum(userDebt, MIN_DSC_MINTED);
        }
    }

    function _revertIfInvalidLiquidationDebt(address user, uint256 debtToCover) private view {
        uint256 userDebt = s_DSCMinted[user];
        if (debtToCover > userDebt) {
            revert DSCEngine__DebtToCoverExceedsUserDebt(debtToCover, userDebt);
        }

        uint256 remainingDebt = userDebt - debtToCover;
        if (remainingDebt > 0 && remainingDebt < MIN_DSC_MINTED) {
            revert DSCEngine__DebtMustBeZeroOrAboveMinimum(remainingDebt, MIN_DSC_MINTED);
        }
    }

    function _getLiquidationCollateralValue(uint256 debtToCover) private pure returns (uint256) {
        return Math.mulDiv(debtToCover, LIQUIDATION_PRECISION + LIQUIDATION_BONUS, LIQUIDATION_PRECISION);
    }

    function _getTokenAmountFromUsdRoundUp(address token, uint256 usdAmountInWei) private view returns (uint256) {
        AggregatorV3Interface priceFeeds = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeeds.staleCheckLatestRoundData();
        uint256 usdAmountInFeedDecimals =
            Math.mulDiv(usdAmountInWei, 10 ** s_priceFeedDecimals[token], PRECISION, Math.Rounding.Ceil);
        return Math.mulDiv(usdAmountInFeedDecimals, 10 ** s_tokenDecimals[token], uint256(price), Math.Rounding.Ceil);
    }

    function _previewLiquidation(address user, uint256 debtToCover)
        private
        view
        returns (address[] memory tokensToRedeem, uint256[] memory amountsToRedeem, uint256 totalValueRedeemed)
    {
        _revertIfInvalidLiquidationDebt(user, debtToCover);

        uint256 remainingValueToRedeem = _getLiquidationCollateralValue(debtToCover);
        tokensToRedeem = new address[](s_collateralTokens.length);
        amountsToRedeem = new uint256[](s_collateralTokens.length);

        for (uint256 index = 0; index < s_collateralTokens.length; index++) {
            address token = s_collateralTokens[index];
            tokensToRedeem[index] = token;

            if (remainingValueToRedeem == 0) {
                continue;
            }

            uint256 userCollateralBalance = s_collateralDeposited[user][token];
            if (userCollateralBalance == 0) {
                continue;
            }

            uint256 userCollateralValue = _getUsdValue(token, userCollateralBalance);
            uint256 amountToRedeem = userCollateralBalance;
            if (userCollateralValue > remainingValueToRedeem) {
                amountToRedeem = _getTokenAmountFromUsdRoundUp(token, remainingValueToRedeem);
            }

            uint256 actualValueRedeemed = _getUsdValue(token, amountToRedeem);
            amountsToRedeem[index] = amountToRedeem;
            totalValueRedeemed += actualValueRedeemed;

            if (actualValueRedeemed >= remainingValueToRedeem) {
                remainingValueToRedeem = 0;
            } else {
                remainingValueToRedeem -= actualValueRedeemed;
            }
        }

        if (remainingValueToRedeem > 0) {
            revert DSCEngine__InsufficientCollateralToRedeem(remainingValueToRedeem);
        }
    }

    function _healthFactor(address user) private view returns (uint256) {
        uint256 totalCollateralValue = getAccountCollateralValue(user);
        uint256 totalDscMinted = s_DSCMinted[user];
        return _calculateHealthFactor(totalDscMinted, totalCollateralValue);
    }

    function _calculateHealthFactor(uint256 totalDscMinted, uint256 totalCollateralValue)
        internal
        pure
        returns (uint256)
    {
        if (totalDscMinted == 0) return type(uint256).max;
        uint256 thresholdValue = (totalCollateralValue * LIQUIDATION_THRESHOLD) / LIQUIDATION_PRECISION;
        return (thresholdValue * PRECISION) / totalDscMinted;
    }

    ////////////////////////////////////////////////////////////////////////////
    ////////////////////////////////////////////////////////////////////////////
    // External & Public View & Pure Functions
    ////////////////////////////////////////////////////////////////////////////
    ////////////////////////////////////////////////////////////////////////////

    function calculateHealthFactor(uint256 totalDscMinted, uint256 collateralValueInUsd)
        external
        pure
        returns (uint256)
    {
        return _calculateHealthFactor(totalDscMinted, collateralValueInUsd);
    }

    function getAccountInformation(address user)
        external
        view
        returns (uint256 totalDscMinted, uint256 collateralValueInUsd)
    {
        return _getAccountInformation(user);
    }

    function getUsdValue(address token, uint256 amount) external view returns (uint256) {
        return _getUsdValue(token, amount);
    }

    function getAccountCollateralValue(address user) public view returns (uint256 totalCollateralValue) {
        for (uint256 index = 0; index < s_collateralTokens.length; index++) {
            address token = s_collateralTokens[index];
            uint256 amount = s_collateralDeposited[user][token];
            totalCollateralValue += _getUsdValue(token, amount);
        }
        return totalCollateralValue;
    }

    function previewLiquidation(address user, uint256 debtToCover)
        public
        view
        returns (address[] memory collateralTokens, uint256[] memory collateralAmount, uint256 totalValueRedeemed)
    {
        return _previewLiquidation(user, debtToCover);
    }

    function getCollateralBalanceOfUser(address user, address token) external view returns (uint256) {
        return s_collateralDeposited[user][token];
    }

    function getTokenAmountFromUsd(address token, uint256 usdAmountInWei) public view returns (uint256) {
        AggregatorV3Interface priceFeeds = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeeds.staleCheckLatestRoundData();
        uint256 usdAmountInFeedDecimals = Math.mulDiv(usdAmountInWei, 10 ** s_priceFeedDecimals[token], PRECISION);
        return Math.mulDiv(usdAmountInFeedDecimals, 10 ** s_tokenDecimals[token], uint256(price));
    }

    function getPrecision() external pure returns (uint256) {
        return PRECISION;
    }

    function getAdditionalFeedPrecision() external pure returns (uint256) {
        return ADDITIONAL_FEED_PRECISION;
    }

    function getLiquidationThreshold() external pure returns (uint256) {
        return LIQUIDATION_THRESHOLD;
    }

    function getLiquidationBonus() external pure returns (uint256) {
        return LIQUIDATION_BONUS;
    }

    function getLiquidationPrecision() external pure returns (uint256) {
        return LIQUIDATION_PRECISION;
    }

    function getMinHealthFactor() external pure returns (uint256) {
        return MIN_HEALTH_FACTOR;
    }

    function getMinimumDscMinted() external pure returns (uint256) {
        return MIN_DSC_MINTED;
    }

    function getCollateralTokens() external view returns (address[] memory) {
        return s_collateralTokens;
    }

    function getDsc() external view returns (address) {
        return address(i_dsc);
    }

    function getCollateralTokenPriceFeed(address token) external view returns (address) {
        return s_priceFeeds[token];
    }

    function getHealthFactor(address user) external view returns (uint256) {
        return _healthFactor(user);
    }

    function getCollateralTokenDecimals(address token) external view returns (uint8) {
        return s_tokenDecimals[token];
    }

    function getPriceFeedDecimals(address token) external view returns (uint8) {
        return s_priceFeedDecimals[token];
    }
}
