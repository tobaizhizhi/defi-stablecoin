// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {HelperConfig} from "../../../script/HelperConfig.s.sol";
import {DSCEngine} from "../../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../../src/DecentralizedStableCoin.sol";
import {DecimalsERC20Mock} from "../../mocks/DecimalsERC20Mock.sol";
import {MockV3Aggregator} from "../../mocks/MockV3Aggregator.sol";

contract StopOnRevertHandler is Test {
    DSCEngine public dsce;
    DecentralizedStableCoin public dsc;
    DecimalsERC20Mock public weth;
    DecimalsERC20Mock public wbtc;
    MockV3Aggregator public wethUsdPriceFeed;
    MockV3Aggregator public wbtcUsdPriceFeed;
    address[] public usersWithCollateralDeposited;
    mapping(address user => bool hasDepositedCollateral) public hasDepositedCollateral;

    uint96 public constant DEPOSIT_MAX_SIZE = type(uint96).max;
    uint256 public immutable i_minimumDscMinted;

    constructor(DSCEngine _dsce, DecentralizedStableCoin _dsc) {
        dsce = _dsce;
        dsc = _dsc;
        i_minimumDscMinted = dsce.getMinimumDscMinted();

        address[] memory collateralToken = dsce.getCollateralTokens();

        weth = DecimalsERC20Mock(collateralToken[0]);
        wbtc = DecimalsERC20Mock(collateralToken[1]);

        wethUsdPriceFeed = MockV3Aggregator(dsce.getCollateralTokenPriceFeed(address(weth)));
        wbtcUsdPriceFeed = MockV3Aggregator(dsce.getCollateralTokenPriceFeed(address(wbtc)));
    }

    function mintAndDepositCollateral(uint256 collateralSeed, uint256 collateralAmount) public {
        DecimalsERC20Mock collateralToken = _getCollaateralFromSeed(collateralSeed);
        collateralAmount = bound(collateralAmount, 1, DEPOSIT_MAX_SIZE);

        vm.startPrank(msg.sender);
        collateralToken.mint(msg.sender, collateralAmount);
        collateralToken.approve(address(dsce), collateralAmount);
        dsce.depositCollateral(address(collateralToken), collateralAmount);
        vm.stopPrank();

        if (!hasDepositedCollateral[msg.sender]) {
            hasDepositedCollateral[msg.sender] = true;
            usersWithCollateralDeposited.push(msg.sender);
        }
    }

    function redeemCollateral(uint256 collateralSeed, uint256 redeemAmount) public {
        DecimalsERC20Mock collateralToken = _getCollaateralFromSeed(collateralSeed);
        uint256 maxCollateral = dsce.getCollateralBalanceOfUser(msg.sender, address(collateralToken));
        redeemAmount = bound(redeemAmount, 0, maxCollateral);
        if (redeemAmount == 0) {
            return;
        }
        vm.prank(msg.sender);
        dsce.redeemCollateral(address(collateralToken), redeemAmount);
    }

    function mintDSC(uint256 mintAmount, uint256 addressSeed) public {
        if (usersWithCollateralDeposited.length == 0) {
            return;
        }

        address sender = usersWithCollateralDeposited[addressSeed % usersWithCollateralDeposited.length];
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = dsce.getAccountInformation(sender);
        uint256 maxMint = collateralValueInUsd / 2;
        if (maxMint <= totalDscMinted) {
            return;
        }
        maxMint -= totalDscMinted;
        uint256 minMint = totalDscMinted == 0 ? i_minimumDscMinted : 1;
        if (maxMint < minMint) {
            return;
        }
        mintAmount = bound(mintAmount, minMint, maxMint);

        vm.prank(sender);
        dsce.mintDsc(mintAmount);
    }

    function _getCollaateralFromSeed(uint256 collateralSeed) private view returns (DecimalsERC20Mock) {
        if (collateralSeed % 2 == 0) {
            return weth;
        }
        return wbtc;
    }
}
