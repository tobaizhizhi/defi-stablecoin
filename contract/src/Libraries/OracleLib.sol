// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

library OracleLib {
    error OracleLib_StalePrice();
    error OracleLib_InvalidOraclePrice();

    uint256 private constant TIMEOUT = 3 hours;

    function staleCheckLatestRoundData(AggregatorV3Interface chainlinkFeed)
        public
        view
        returns (uint80, int256, uint256, uint256, uint80)
    {
        (uint80 roundId, int256 answer, uint256 startAt, uint256 updateAt, uint80 answeredInRound) =
            chainlinkFeed.latestRoundData();
        if (updateAt == 0 || answeredInRound < roundId) {
            revert OracleLib_StalePrice();
        }
        if (answer <= 0) revert OracleLib_InvalidOraclePrice();
        uint256 secondsSince = block.timestamp - updateAt;
        if (secondsSince > TIMEOUT) revert OracleLib_StalePrice();
        return (roundId, answer, startAt, updateAt, answeredInRound);
    }

    function getTimeout(
        AggregatorV3Interface /*chainlinkFeed*/
    )
        public
        pure
        returns (uint256)
    {
        return TIMEOUT;
    }
}
