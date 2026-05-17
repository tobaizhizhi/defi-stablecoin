// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test,console} from "forge-std/Test.sol";
import {HelperConfig} from "../../../script/HelperConfig.s.sol";
import {DSCEngine} from "../../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../../src/DecentralizedStableCoin.sol";
import {DecimalsERC20Mock} from "../../mocks/DecimalsERC20Mock.sol";
import {MockV3Aggregator} from "../../mocks/MockV3Aggregator.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {DeployDSC} from "../../../script/DeployDSC.s.sol";
import { StopOnRevertHandler } from "./StopOnRevertHandler.t.sol";

contract StopOnRevertInvariants is StdInvariant, Test {
    

    DSCEngine public dsce;
    DecentralizedStableCoin public dsc;
    HelperConfig public helperConfig;
    address public weth;
    address public wbtc;
    address public wethUsdPriceFeed;
    address public wbtcUsdPriceFeed;
    StopOnRevertHandler public handler;

    function setUp() public {
        DeployDSC deployer = new DeployDSC();
        (dsc,dsce,helperConfig)=deployer.run();
        (wethUsdPriceFeed,wbtcUsdPriceFeed,weth,wbtc,)=helperConfig.activeNetworkConfig();
        handler = new StopOnRevertHandler(dsce,dsc);
        targetContract(address(handler));
    }

    function invariant_protocolMustHaveMoreValueThatTotalSupplyDollars() public view{
        uint256 totalSupply =  dsc.totalSupply();
        uint256 wethDeposit =  DecimalsERC20Mock(weth).balanceOf(address(dsce));
        uint256 wbtcDeposit =  DecimalsERC20Mock(wbtc).balanceOf(address(dsce));

        uint256 wethUsdValue = dsce.getUsdValue(address(weth), wethDeposit);
        uint256 wbtcUsdValue = dsce.getUsdValue(address(wbtc), wbtcDeposit);
        

        console.log("wethValue: %s", wethUsdValue);
        console.log("wbtcValue: %s", wbtcUsdValue);
        console.log("totalSupply: %s", totalSupply);

        assert(wethUsdValue + wbtcUsdValue >=totalSupply);
    }
}
