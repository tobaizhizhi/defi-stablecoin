// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {HelperConfig} from "./HelperConfig.s.sol";
import {DSCEngine} from "../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";

contract DeployDSC is Script {
    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function run() external returns (DecentralizedStableCoin, DSCEngine, HelperConfig) {
        HelperConfig helperConfig = new HelperConfig();
        (address wETHUsdPriceFeed, address wBTCUsdPriceFeed, address wETH, address wBTC, uint256 deployerKey) =
            helperConfig.activeNetworkConfig();

        tokenAddresses = [wETH, wBTC];
        priceFeedAddresses = [wETHUsdPriceFeed, wBTCUsdPriceFeed];

        vm.startBroadcast(deployerKey);
        DecentralizedStableCoin decentralizedStableCoin = new DecentralizedStableCoin();
        DSCEngine dscEngine = new DSCEngine(tokenAddresses, priceFeedAddresses, address(decentralizedStableCoin));
        decentralizedStableCoin.transferOwnership(address(dscEngine));
        vm.stopBroadcast();

        return (decentralizedStableCoin, dscEngine, helperConfig);
    }
}
