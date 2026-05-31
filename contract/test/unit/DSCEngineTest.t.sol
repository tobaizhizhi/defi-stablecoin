// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {AggregatorV3Interface} from "../../src/Libraries/OracleLib.sol";
import {DecimalsERC20Mock} from "../mocks/DecimalsERC20Mock.sol";
import {MockV3Aggregator} from "../mocks/MockV3Aggregator.sol";
import {DecentralizedStableCoin as MockFailedTransfer} from "../mocks/MockFailedTransfer.sol";
import {DecentralizedStableCoin as MockFailedTransferFrom} from "../mocks/MockFailedTransferFrom.sol";
import {DecentralizedStableCoin as MockFailedMintDSC} from "../mocks/MockFailedMintDSC.sol";
import {Test} from "forge-std/Test.sol";

contract DSCEngineTest is Test {
    event CollateralDeposit(address indexed user, address indexed token, uint256 indexed amount);
    event CollateralRedeemed(address indexed redeemFrom, address indexed redeemTo, address token, uint256 amount);

    DSCEngine public dsce;
    DecentralizedStableCoin public dsc;
    HelperConfig public helperConfig;

    uint256 amountCollateral = 10 ether;
    uint256 public constant AMOUNT_TO_MINT = 100 ether;

    address user = address(1);
    address liquidator = address(2);

    uint256 public constant STARTING_USER_BALANCE = 10 ether;

    address public ethUsdPriceFeed;
    address public btcUsdPriceFeed;
    address public weth;
    address public wbtc;
    uint256 public deployerKey;

    function setUp() public {
        DeployDSC deployer = new DeployDSC();
        (dsc, dsce, helperConfig) = deployer.run();
        (ethUsdPriceFeed, btcUsdPriceFeed, weth, wbtc, deployerKey) = helperConfig.activeNetworkConfig();
        if (block.chainid == 31337) {
            vm.deal(user, STARTING_USER_BALANCE);
        }

        DecimalsERC20Mock(weth).mint(user, STARTING_USER_BALANCE);
        DecimalsERC20Mock(wbtc).mint(user, STARTING_USER_BALANCE);
    }

    //////////////////////
    // Constructor Tests
    //////////////////////

    function testRevertsIfTokenLengthDoesNotMatchPriceFeedLength() public {
        address[] memory tokenAddresses = new address[](2);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = weth;
        tokenAddresses[1] = wbtc;
        priceFeedAddresses[0] = ethUsdPriceFeed;

        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressesAndPriceFeedAddressesAmountsDontMatch.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    function testConstructorSetsPriceFeedForEachToken() public {
        MockV3Aggregator ethFeed = new MockV3Aggregator(8, 2_000e8);
        MockV3Aggregator btcFeed = new MockV3Aggregator(8, 1_000e8);
        DecimalsERC20Mock wethMock = new DecimalsERC20Mock("WETH", "WETH", 18, address(this), 1e18);
        DecimalsERC20Mock wbtcMock = new DecimalsERC20Mock("WBTC", "WBTC", 8, address(this), 1e8);
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](2);
        address[] memory priceFeedAddresses = new address[](2);
        tokenAddresses[0] = address(wethMock);
        tokenAddresses[1] = address(wbtcMock);
        priceFeedAddresses[0] = address(ethFeed);
        priceFeedAddresses[1] = address(btcFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(localDsc));

        assertEq(localDsce.getUsdValue(address(wethMock), 1e18), 2_000e18);
        assertEq(localDsce.getUsdValue(address(wbtcMock), 1e8), 1_000e18);
        assertEq(uint256(localDsce.getCollateralTokenDecimals(address(wbtcMock))), 8);
        assertEq(uint256(localDsce.getPriceFeedDecimals(address(wbtcMock))), 8);
    }

    function testRevertsIfTokenAddressIsZero() public {
        address[] memory tokenAddresses = new address[](2);
        address[] memory priceFeedAddresses = new address[](2);
        tokenAddresses[0] = address(0);
        tokenAddresses[1] = wbtc;
        priceFeedAddresses[0] = ethUsdPriceFeed;
        priceFeedAddresses[1] = btcUsdPriceFeed;

        vm.expectRevert(DSCEngine.DSCEngine__AddressCantBeZero.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    function testRevertsIfPriceFeedAddressIsZero() public {
        address[] memory tokenAddresses = new address[](2);
        address[] memory priceFeedAddresses = new address[](2);
        tokenAddresses[0] = weth;
        tokenAddresses[1] = wbtc;
        priceFeedAddresses[0] = address(0);
        priceFeedAddresses[1] = btcUsdPriceFeed;

        vm.expectRevert(DSCEngine.DSCEngine__AddressCantBeZero.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    function testRevertsIfDscAddressIsZero() public {
        address[] memory tokenAddresses = new address[](2);
        address[] memory priceFeedAddresses = new address[](2);
        tokenAddresses[0] = weth;
        tokenAddresses[1] = wbtc;
        priceFeedAddresses[0] = ethUsdPriceFeed;
        priceFeedAddresses[1] = btcUsdPriceFeed;

        vm.expectRevert(DSCEngine.DSCEngine__AddressCantBeZero.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(0));
    }

    //////////////////
    // Price Tests //
    //////////////////
    function testGetUsdValue() public {
        uint256 ethAmount = 15e18;
        (, int256 price,,,) = AggregatorV3Interface(ethUsdPriceFeed).latestRoundData();
        uint256 expectValue = (uint256(price) * 1e10 * ethAmount) / 1e18;
        uint256 actualValue = dsce.getUsdValue(weth, ethAmount);
        assertEq(expectValue, actualValue);
    }

    function testGetTokenAmountFromUsd() public {
        uint256 usdAmountInWei = 100 ether;
        uint256 expectedTokenAmount = 0.05 ether;
        uint256 actualTokenAmount = dsce.getTokenAmountFromUsd(weth, usdAmountInWei);
        assertEq(actualTokenAmount, expectedTokenAmount);
    }

    function testGetUsdValueHandlesEightDecimalsCollateral() public {
        MockV3Aggregator btcFeed = new MockV3Aggregator(8, 100_000e8);
        DecimalsERC20Mock wbtcMock = new DecimalsERC20Mock("WBTC", "WBTC", 8, address(this), 2e8);
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](1);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = address(wbtcMock);
        priceFeedAddresses[0] = address(btcFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(localDsc));
        assertEq(localDsce.getUsdValue(address(wbtcMock), 1e8), 100_000e18);
    }

    function testGetTokenAmountFromUsdHandlesEightDecimalsCollateral() public {
        MockV3Aggregator btcFeed = new MockV3Aggregator(8, 100_000e8);
        DecimalsERC20Mock wbtcMock = new DecimalsERC20Mock("WBTC", "WBTC", 8, address(this), 2e8);
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](1);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = address(wbtcMock);
        priceFeedAddresses[0] = address(btcFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(localDsc));
        assertEq(localDsce.getTokenAmountFromUsd(address(wbtcMock), 100_000e18), 1e8);
    }

    function testGetUsdAndTokenAmountRoundTripForEightDecimalsCollateral() public {
        MockV3Aggregator btcFeed = new MockV3Aggregator(8, 100_000e8);
        DecimalsERC20Mock wbtcMock = new DecimalsERC20Mock("WBTC", "WBTC", 8, address(this), 2e8);
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](1);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = address(wbtcMock);
        priceFeedAddresses[0] = address(btcFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(localDsc));
        uint256 tokenAmount = 15_000_000; // 0.15 WBTC with 8 decimals
        uint256 usdValue = localDsce.getUsdValue(address(wbtcMock), tokenAmount);
        uint256 convertedBack = localDsce.getTokenAmountFromUsd(address(wbtcMock), usdValue);
        assertEq(convertedBack, tokenAmount);
    }

    function testCalculateHealthFactorReturnsMaxIfNoDscMinted() public {
        assertEq(dsce.calculateHealthFactor(0, 1 ether), type(uint256).max);
    }

    function testRevertsIfCollateralZero() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        vm.expectRevert(DSCEngine.DSCEngine__MustMoreThanZero.selector);
        dsce.depositCollateral(weth, 0);
        vm.stopPrank();
    }

    ///////////////////////////////////////
    // depositCollateral Tests //
    ///////////////////////////////////////
    function testRevertsIfTokenNotAllowed() public {
        DecimalsERC20Mock randomToken = new DecimalsERC20Mock("RANDOM", "RND", 18, user, STARTING_USER_BALANCE);

        vm.startPrank(user);
        randomToken.approve(address(dsce), amountCollateral);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__TokenNotAllowed.selector, address(randomToken)));
        dsce.depositCollateral(address(randomToken), amountCollateral);
        vm.stopPrank();
    }

    function testRevertsIfNoAllowance() public {
        vm.prank(user);
        vm.expectRevert();
        dsce.depositCollateral(weth, amountCollateral);
    }

    function testCanDepositCollateralAndUpdateUserBalance() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateral(weth, amountCollateral);
        vm.stopPrank();

        uint256 collateralBalance = dsce.getCollateralBalanceOfUser(user, weth);
        assertEq(collateralBalance, amountCollateral);
    }

    function testCanDepositCollateralAndTransferTokenToDSCEngine() public {
        uint256 startingUserTokenBalance = DecimalsERC20Mock(weth).balanceOf(user);
        uint256 startingEngineTokenBalance = DecimalsERC20Mock(weth).balanceOf(address(dsce));

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateral(weth, amountCollateral);
        vm.stopPrank();

        assertEq(DecimalsERC20Mock(weth).balanceOf(user), startingUserTokenBalance - amountCollateral);
        assertEq(DecimalsERC20Mock(weth).balanceOf(address(dsce)), startingEngineTokenBalance + amountCollateral);
    }

    function testCanGetAccountCollateralValueAcrossTwoCollateralTokens() public {
        uint256 wethAmount = 3 ether;
        uint256 wbtcAmount = 2 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), wethAmount);
        DecimalsERC20Mock(wbtc).approve(address(dsce), wbtcAmount);
        dsce.depositCollateral(weth, wethAmount);
        dsce.depositCollateral(wbtc, wbtcAmount);
        vm.stopPrank();

        uint256 expectedCollateralValue = dsce.getUsdValue(weth, wethAmount) + dsce.getUsdValue(wbtc, wbtcAmount);
        uint256 actualCollateralValue = dsce.getAccountCollateralValue(user);

        assertEq(actualCollateralValue, expectedCollateralValue);
    }

    function testRevertsIfTransferFromFailsInDepositCollateral() public {
        MockV3Aggregator priceFeed = new MockV3Aggregator(8, 2_000e8);
        MockFailedTransferFrom failedTransferFromToken = new MockFailedTransferFrom();
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](1);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = address(failedTransferFromToken);
        priceFeedAddresses[0] = address(priceFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(localDsc));

        uint256 depositAmount = 10 ether;
        failedTransferFromToken.mint(user, depositAmount);
        vm.startPrank(user);
        failedTransferFromToken.approve(address(localDsce), depositAmount);
        vm.expectRevert(DSCEngine.DSCEngine__TransferFailed.selector);
        localDsce.depositCollateral(address(failedTransferFromToken), depositAmount);
        vm.stopPrank();

        assertEq(localDsce.getCollateralBalanceOfUser(user, address(failedTransferFromToken)), 0);
    }

    function testEmitCollateralDepositEvent() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);

        vm.expectEmit(true, true, true, false, address(dsce));
        emit CollateralDeposit(user, weth, amountCollateral);

        dsce.depositCollateral(weth, amountCollateral);
        vm.stopPrank();
    }

    //////////////////////
    // mintDsc Tests //
    //////////////////////
    function testRevertsIfMintAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(DSCEngine.DSCEngine__MustMoreThanZero.selector);
        dsce.mintDsc(0);
    }

    function testCanMintDscAfterDepositingCollateral() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateral(weth, amountCollateral);
        dsce.mintDsc(AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, AMOUNT_TO_MINT);
        assertEq(dsc.balanceOf(user), AMOUNT_TO_MINT);
    }

    function testRevertsIfMintLeavesDebtBelowMinimum() public {
        uint256 minimumDscMinted = dsce.getMinimumDscMinted();
        uint256 dustMintAmount = minimumDscMinted - 1;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateral(weth, amountCollateral);
        vm.expectRevert(
            abi.encodeWithSelector(
                DSCEngine.DSCEngine__DebtMustBeZeroOrAboveMinimum.selector, dustMintAmount, minimumDscMinted
            )
        );
        dsce.mintDsc(dustMintAmount);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, 0);
        assertEq(dsc.balanceOf(user), 0);
    }

    function testRevertsIfMintBreaksHealthFactor() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateral(weth, amountCollateral);
        vm.stopPrank();

        uint256 collateralValueInUsd = dsce.getUsdValue(weth, amountCollateral);
        uint256 amountToMintThatBreaksHealthFactor = (collateralValueInUsd / 2) + 1;
        uint256 expectedHealthFactor =
            dsce.calculateHealthFactor(amountToMintThatBreaksHealthFactor, collateralValueInUsd);

        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__BreakHealthFactor.selector, expectedHealthFactor));
        dsce.mintDsc(amountToMintThatBreaksHealthFactor);

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, 0);
        assertEq(dsc.balanceOf(user), 0);
    }

    function testRevertsIfMintDscReturnsFalse() public {
        MockV3Aggregator priceFeed = new MockV3Aggregator(8, 2_000e8);
        DecimalsERC20Mock collateralToken = new DecimalsERC20Mock("WETH", "WETH", 18, user, amountCollateral);
        MockFailedMintDSC failedMintDsc = new MockFailedMintDSC();

        address[] memory tokenAddresses = new address[](1);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = address(collateralToken);
        priceFeedAddresses[0] = address(priceFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(failedMintDsc));
        failedMintDsc.transferOwnership(address(localDsce));

        vm.startPrank(user);
        collateralToken.approve(address(localDsce), amountCollateral);
        localDsce.depositCollateral(address(collateralToken), amountCollateral);
        vm.expectRevert(DSCEngine.DSCEngine__MintFailed.selector);
        localDsce.mintDsc(AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = localDsce.getAccountInformation(user);
        assertEq(totalDscMinted, 0);
        assertEq(failedMintDsc.balanceOf(user), 0);
    }

    //////////////////////
    // burnDsc Tests //
    //////////////////////
    function testRevertsIfBurnAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(DSCEngine.DSCEngine__MustMoreThanZero.selector);
        dsce.burnDsc(0);
    }

    function testCanBurnDsc() public {
        uint256 mintAmount = AMOUNT_TO_MINT * 2;
        uint256 burnAmount = 40 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, mintAmount);
        dsc.approve(address(dsce), burnAmount);
        dsce.burnDsc(burnAmount);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, mintAmount - burnAmount);
        assertEq(dsc.balanceOf(user), mintAmount - burnAmount);
    }

    function testCanBurnAllDscAndExitMinimumDebt() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        dsc.approve(address(dsce), AMOUNT_TO_MINT);
        dsce.burnDsc(AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, 0);
        assertEq(dsc.balanceOf(user), 0);
    }

    function testRevertsIfBurnLeavesDebtBelowMinimumAndRollsBack() public {
        uint256 mintAmount = AMOUNT_TO_MINT + 50 ether;
        uint256 burnAmount = 60 ether;
        uint256 expectedDebt = mintAmount - burnAmount;
        uint256 minimumDscMinted = dsce.getMinimumDscMinted();

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, mintAmount);
        dsc.approve(address(dsce), burnAmount);
        vm.expectRevert(
            abi.encodeWithSelector(
                DSCEngine.DSCEngine__DebtMustBeZeroOrAboveMinimum.selector, expectedDebt, minimumDscMinted
            )
        );
        dsce.burnDsc(burnAmount);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, mintAmount);
        assertEq(dsc.balanceOf(user), mintAmount);
    }

    function testRevertsIfBurnDscWithoutAllowance() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        vm.expectRevert();
        dsce.burnDsc(1 ether);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, AMOUNT_TO_MINT);
        assertEq(dsc.balanceOf(user), AMOUNT_TO_MINT);
    }

    function testRevertsIfTransferFromFailsInBurnDsc() public {
        MockV3Aggregator priceFeed = new MockV3Aggregator(8, 2_000e8);
        DecimalsERC20Mock collateralToken = new DecimalsERC20Mock("WETH", "WETH", 18, address(this), 1e18);
        MockFailedTransferFrom failedTransferFromDsc = new MockFailedTransferFrom();

        address[] memory tokenAddresses = new address[](1);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = address(collateralToken);
        priceFeedAddresses[0] = address(priceFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(failedTransferFromDsc));

        uint256 burnAmount = 1 ether;
        failedTransferFromDsc.mint(user, burnAmount);
        failedTransferFromDsc.transferOwnership(address(localDsce));

        // s_DSCMinted is mapping(address => uint256) at slot 5.
        bytes32 dscMintedSlot = keccak256(abi.encode(user, uint256(5)));
        vm.store(address(localDsce), dscMintedSlot, bytes32(burnAmount));

        vm.prank(user);
        vm.expectRevert(DSCEngine.DSCEngine__TransferFailed.selector);
        localDsce.burnDsc(burnAmount);

        (uint256 totalDscMinted,) = localDsce.getAccountInformation(user);
        assertEq(totalDscMinted, burnAmount);
        assertEq(failedTransferFromDsc.balanceOf(user), burnAmount);
    }

    /////////////////////////////////////////////////
    // depositCollateralAndMintDsc Tests //
    /////////////////////////////////////////////////
    function testCanDepositCollateralAndMintDsc() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        uint256 collateralBalance = dsce.getCollateralBalanceOfUser(user, weth);

        assertEq(totalDscMinted, AMOUNT_TO_MINT);
        assertEq(dsc.balanceOf(user), AMOUNT_TO_MINT);
        assertEq(collateralBalance, amountCollateral);
    }

    function testRevertsAndRollsBackIfMintBreaksHealthFactorInDepositAndMint() public {
        uint256 collateralValueInUsd = dsce.getUsdValue(weth, amountCollateral);
        uint256 amountToMintThatBreaksHealthFactor = (collateralValueInUsd / 2) + 1;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        vm.expectRevert();
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, amountToMintThatBreaksHealthFactor);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        uint256 collateralBalance = dsce.getCollateralBalanceOfUser(user, weth);
        assertEq(totalDscMinted, 0);
        assertEq(collateralBalance, 0);
        assertEq(dsc.balanceOf(user), 0);
    }

    /////////////////////////////////////////////////
    // redeemCollateral Tests //
    /////////////////////////////////////////////////
    function testCanRedeemCollateral() public {
        uint256 amountToRedeem = 1 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateral(weth, amountCollateral);
        dsce.redeemCollateral(weth, amountToRedeem);
        vm.stopPrank();

        uint256 collateralBalance = dsce.getCollateralBalanceOfUser(user, weth);
        assertEq(collateralBalance, amountCollateral - amountToRedeem);
        assertEq(DecimalsERC20Mock(weth).balanceOf(user), amountToRedeem);
        assertEq(DecimalsERC20Mock(weth).balanceOf(address(dsce)), amountCollateral - amountToRedeem);
    }

    function testEmitCollateralRedeemedEvent() public {
        uint256 amountToRedeem = 1 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateral(weth, amountCollateral);

        vm.expectEmit(true, true, false, true, address(dsce));
        emit CollateralRedeemed(user, user, weth, amountToRedeem);
        dsce.redeemCollateral(weth, amountToRedeem);
        vm.stopPrank();
    }

    function testRevertsIfRedeemCollateralAmountIsZero() public {
        vm.prank(user);
        vm.expectRevert(DSCEngine.DSCEngine__MustMoreThanZero.selector);
        dsce.redeemCollateral(weth, 0);
    }

    function testRevertsIfRedeemCollateralTokenNotAllowed() public {
        DecimalsERC20Mock randomToken = new DecimalsERC20Mock("RANDOM", "RND", 18, user, STARTING_USER_BALANCE);
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__TokenNotAllowed.selector, address(randomToken)));
        dsce.redeemCollateral(address(randomToken), 1 ether);
    }

    function testRevertsIfRedeemCollateralBreaksHealthFactorAndRollsBack() public {
        uint256 mintAmount = 10_000 ether;
        uint256 amountToRedeem = 1 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, mintAmount);

        uint256 expectedHealthFactor =
            dsce.calculateHealthFactor(mintAmount, dsce.getUsdValue(weth, amountCollateral - amountToRedeem));
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__BreakHealthFactor.selector, expectedHealthFactor));
        dsce.redeemCollateral(weth, amountToRedeem);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        uint256 collateralBalance = dsce.getCollateralBalanceOfUser(user, weth);
        assertEq(totalDscMinted, mintAmount);
        assertEq(collateralBalance, amountCollateral);
        assertEq(DecimalsERC20Mock(weth).balanceOf(user), STARTING_USER_BALANCE - amountCollateral);
        assertEq(DecimalsERC20Mock(weth).balanceOf(address(dsce)), amountCollateral);
    }

    function testRevertsIfRedeemCollateralTransferFails() public {
        MockV3Aggregator priceFeed = new MockV3Aggregator(8, 2_000e8);
        MockFailedTransfer failedTransferToken = new MockFailedTransfer();
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();

        address[] memory tokenAddresses = new address[](1);
        address[] memory priceFeedAddresses = new address[](1);
        tokenAddresses[0] = address(failedTransferToken);
        priceFeedAddresses[0] = address(priceFeed);

        DSCEngine localDsce = new DSCEngine(tokenAddresses, priceFeedAddresses, address(localDsc));
        localDsc.transferOwnership(address(localDsce));

        uint256 depositAmount = 10 ether;
        uint256 redeemAmount = 1 ether;

        failedTransferToken.mint(user, depositAmount);
        vm.startPrank(user);
        failedTransferToken.approve(address(localDsce), depositAmount);
        localDsce.depositCollateral(address(failedTransferToken), depositAmount);

        vm.expectRevert(DSCEngine.DSCEngine__TransferFailed.selector);
        localDsce.redeemCollateral(address(failedTransferToken), redeemAmount);
        vm.stopPrank();
    }

    //////////////////////////////////////////////////////////
    // redeemCollateralForDSC Tests  //
    //////////////////////////////////////////////////////////
    function testCanRedeemCollateralForDsc() public {
        uint256 redeemAmount = 1 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        dsc.approve(address(dsce), AMOUNT_TO_MINT);
        dsce.redeemCollateralForDSC(weth, redeemAmount, AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, 0);
        assertEq(dsc.balanceOf(user), 0);
        assertEq(dsce.getCollateralBalanceOfUser(user, weth), amountCollateral - redeemAmount);
    }

    function testRevertsIfBurnAmountIsZeroInRedeemCollateralForDsc() public {
        vm.prank(user);
        vm.expectRevert(DSCEngine.DSCEngine__MustMoreThanZero.selector);
        dsce.redeemCollateralForDSC(weth, 1 ether, 0);
    }

    function testRevertsIfDscAllowanceMissingInRedeemCollateralForDsc() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        vm.expectRevert();
        dsce.redeemCollateralForDSC(weth, 1 ether, AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, AMOUNT_TO_MINT);
        assertEq(dsc.balanceOf(user), AMOUNT_TO_MINT);
        assertEq(dsce.getCollateralBalanceOfUser(user, weth), amountCollateral);
    }

    function testRevertsAndRollsBackIfRedeemFailsAfterBurnInRedeemCollateralForDsc() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        dsc.approve(address(dsce), AMOUNT_TO_MINT);
        vm.expectRevert(DSCEngine.DSCEngine__MustMoreThanZero.selector);
        dsce.redeemCollateralForDSC(weth, 0, AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);
        assertEq(totalDscMinted, AMOUNT_TO_MINT);
        assertEq(dsc.balanceOf(user), AMOUNT_TO_MINT);
        assertEq(dsce.getCollateralBalanceOfUser(user, weth), amountCollateral);
    }

    /////////////////////////////////////////////////
    // liquidate Tests //
    /////////////////////////////////////////////////
    function testRevertsIfLiquidateDebtToCoverIsZero() public {
        vm.expectRevert(DSCEngine.DSCEngine__MustMoreThanZero.selector);
        dsce.liquidate(user, 0);
    }

    function testRevertsIfLiquidateHealthFactorIsOk() public {
        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 5_000 ether);
        vm.stopPrank();

        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorIsOk.selector);
        dsce.liquidate(user, 100 ether);
    }

    function testCanLiquidateAndImproveUserHealthFactor() public {
        uint256 debtToCover = 1_000 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 10_000 ether);
        vm.stopPrank();

        DecimalsERC20Mock(weth).mint(liquidator, amountCollateral);
        vm.startPrank(liquidator);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 5_000 ether);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(1_500e8);

        uint256 startingUserHealthFactor = dsce.getHealthFactor(user);
        uint256 startingLiquidatorWethBalance = DecimalsERC20Mock(weth).balanceOf(liquidator);
        uint256 userStartingCollateral = dsce.getCollateralBalanceOfUser(user, weth);
        uint256 userStartingDebt;
        (userStartingDebt,) = dsce.getAccountInformation(user);

        (, uint256[] memory collateralAmounts,) = dsce.previewLiquidation(user, debtToCover);
        uint256 totalCollateralRedeemed = collateralAmounts[0];

        vm.startPrank(liquidator);
        dsc.approve(address(dsce), debtToCover);
        dsce.liquidate(user, debtToCover);
        vm.stopPrank();

        uint256 endingUserHealthFactor = dsce.getHealthFactor(user);
        uint256 userEndingDebt;
        (userEndingDebt,) = dsce.getAccountInformation(user);

        assertGt(endingUserHealthFactor, startingUserHealthFactor);
        assertEq(userEndingDebt, userStartingDebt - debtToCover);
        assertEq(dsce.getCollateralBalanceOfUser(user, weth), userStartingCollateral - totalCollateralRedeemed);
        assertEq(DecimalsERC20Mock(weth).balanceOf(liquidator), startingLiquidatorWethBalance + totalCollateralRedeemed);
    }

    function testCanLiquidateAcrossMultipleCollateralTokensInDefaultOrder() public {
        uint256 debtToCover = AMOUNT_TO_MINT;
        uint256 userWethCollateral = 0.05 ether;
        uint256 userWbtcCollateral = 0.1 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), userWethCollateral);
        DecimalsERC20Mock(wbtc).approve(address(dsce), userWbtcCollateral);
        dsce.depositCollateral(weth, userWethCollateral);
        dsce.depositCollateralAndMintDsc(wbtc, userWbtcCollateral, debtToCover);
        vm.stopPrank();

        DecimalsERC20Mock(weth).mint(liquidator, amountCollateral);
        vm.startPrank(liquidator);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        dsc.approve(address(dsce), debtToCover);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(1_200e8);
        MockV3Aggregator(btcUsdPriceFeed).updateAnswer(600e8);

        (address[] memory collateralTokens, uint256[] memory collateralAmounts,) =
            dsce.previewLiquidation(user, debtToCover);

        uint256 liquidatorStartingWethBalance = DecimalsERC20Mock(weth).balanceOf(liquidator);
        uint256 liquidatorStartingWbtcBalance = DecimalsERC20Mock(wbtc).balanceOf(liquidator);

        vm.prank(liquidator);
        dsce.liquidate(user, debtToCover);

        uint256 userEndingDebt;
        (userEndingDebt,) = dsce.getAccountInformation(user);
        assertEq(collateralTokens[0], weth);
        assertEq(collateralTokens[1], wbtc);
        assertEq(userEndingDebt, 0);
        assertEq(DecimalsERC20Mock(weth).balanceOf(liquidator), liquidatorStartingWethBalance + collateralAmounts[0]);
        assertEq(DecimalsERC20Mock(wbtc).balanceOf(liquidator), liquidatorStartingWbtcBalance + collateralAmounts[1]);
        assertEq(dsce.getCollateralBalanceOfUser(user, weth), userWethCollateral - collateralAmounts[0]);
        assertEq(dsce.getCollateralBalanceOfUser(user, wbtc), userWbtcCollateral - collateralAmounts[1]);
    }

    function testCanLiquidateSmallPartialDebtIfRemainingDebtIsAboveMinimum() public {
        uint256 debtToCover = 50 ether;
        uint256 userDebt = 1_000 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, userDebt);
        vm.stopPrank();

        DecimalsERC20Mock(weth).mint(liquidator, amountCollateral);
        vm.startPrank(liquidator);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, AMOUNT_TO_MINT);
        dsc.approve(address(dsce), debtToCover);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(150e8);

        uint256 startingUserHealthFactor = dsce.getHealthFactor(user);

        vm.prank(liquidator);
        dsce.liquidate(user, debtToCover);

        uint256 userEndingDebt;
        (userEndingDebt,) = dsce.getAccountInformation(user);
        assertEq(userEndingDebt, userDebt - debtToCover);
        assertGt(dsce.getHealthFactor(user), startingUserHealthFactor);
    }

    function testRevertsIfProtocolCollateralCannotCoverLiquidationValue() public {
        uint256 debtToCover = 1_000 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, debtToCover);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(50e8);

        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__InsufficientCollateralToRedeem.selector, 600 ether));
        dsce.liquidate(user, debtToCover);
    }

    function testRevertsIfLiquidationLeavesDebtBelowMinimum() public {
        uint256 debtToCover = 60 ether;
        uint256 expectedRemainingDebt = 90 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 150 ether);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(20e8);

        vm.expectRevert(
            abi.encodeWithSelector(
                DSCEngine.DSCEngine__DebtMustBeZeroOrAboveMinimum.selector,
                expectedRemainingDebt,
                dsce.getMinimumDscMinted()
            )
        );
        dsce.liquidate(user, debtToCover);
    }

    function testRevertsIfLiquidationDoesNotImproveHealthFactor() public {
        uint256 debtToCover = 1_000 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 10_000 ether);
        vm.stopPrank();

        DecimalsERC20Mock(weth).mint(liquidator, amountCollateral);
        vm.startPrank(liquidator);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 5_000 ether);
        dsc.approve(address(dsce), debtToCover);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(1_000e8);

        uint256 userStartingDebt;
        (userStartingDebt,) = dsce.getAccountInformation(user);
        uint256 userStartingCollateral = dsce.getCollateralBalanceOfUser(user, weth);

        vm.prank(liquidator);
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorIsNotImproved.selector);
        dsce.liquidate(user, debtToCover);

        uint256 userEndingDebt;
        (userEndingDebt,) = dsce.getAccountInformation(user);
        assertEq(userEndingDebt, userStartingDebt);
        assertEq(dsce.getCollateralBalanceOfUser(user, weth), userStartingCollateral);
    }

    function testRevertsIfLiquidatorHealthFactorBreaksAfterLiquidation() public {
        uint256 debtToCover = 1_000 ether;

        vm.startPrank(user);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 10_000 ether);
        vm.stopPrank();

        DecimalsERC20Mock(weth).mint(liquidator, amountCollateral);
        vm.startPrank(liquidator);
        DecimalsERC20Mock(weth).approve(address(dsce), amountCollateral);
        dsce.depositCollateralAndMintDsc(weth, amountCollateral, 10_000 ether);
        dsc.approve(address(dsce), debtToCover);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(1_500e8);

        uint256 liquidatorStartingDebt;
        (liquidatorStartingDebt,) = dsce.getAccountInformation(liquidator);
        uint256 liquidatorStartingWethBalance = DecimalsERC20Mock(weth).balanceOf(liquidator);
        uint256 expectedLiquidatorHealthFactor = dsce.getHealthFactor(liquidator);

        vm.prank(liquidator);
        vm.expectRevert(
            abi.encodeWithSelector(DSCEngine.DSCEngine__BreakHealthFactor.selector, expectedLiquidatorHealthFactor)
        );
        dsce.liquidate(user, debtToCover);

        uint256 liquidatorEndingDebt;
        (liquidatorEndingDebt,) = dsce.getAccountInformation(liquidator);
        assertEq(liquidatorEndingDebt, liquidatorStartingDebt);
        assertEq(DecimalsERC20Mock(weth).balanceOf(liquidator), liquidatorStartingWethBalance);
    }
}
