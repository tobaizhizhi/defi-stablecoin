// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {OracleLib, AggregatorV3Interface} from "../../src/Libraries/OracleLib.sol";
import {MockV3Aggregator} from "../mocks/MockV3Aggregator.sol";

contract OracleLibTest is Test {
    MockV3Aggregator public priceFeed;

    int256 internal constant INITIAL_PRICE = 2_000e8;
    uint8 internal constant DECIMALS = 8;

    function setUp() public {
        priceFeed = new MockV3Aggregator(DECIMALS, INITIAL_PRICE);
    }

    function testGetTimeoutReturnsThreeHours() public view {
        uint256 timeout = OracleLib.getTimeout(AggregatorV3Interface(address(priceFeed)));
        assertEq(timeout, 3 hours);
    }

    function testStaleCheckLatestRoundDataReturnsDataWhenFresh() public view {
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) =
            OracleLib.staleCheckLatestRoundData(AggregatorV3Interface(address(priceFeed)));

        assertEq(roundId, 1);
        assertEq(answer, INITIAL_PRICE);
        assertEq(startedAt, block.timestamp);
        assertEq(updatedAt, block.timestamp);
        assertEq(answeredInRound, 1);
    }

    function testRevertsIfUpdatedAtIsZero() public {
        priceFeed.updateRoundData(2, INITIAL_PRICE, 0, 0);

        vm.expectRevert(OracleLib.OracleLib_StalePrice.selector);
        OracleLib.staleCheckLatestRoundData(AggregatorV3Interface(address(priceFeed)));
    }

    function testRevertsIfAnsweredInRoundIsLessThanRoundId() public {
        vm.mockCall(
            address(priceFeed),
            abi.encodeWithSelector(AggregatorV3Interface.latestRoundData.selector),
            abi.encode(uint80(2), INITIAL_PRICE, block.timestamp, block.timestamp, uint80(1))
        );

        vm.expectRevert(OracleLib.OracleLib_StalePrice.selector);
        OracleLib.staleCheckLatestRoundData(AggregatorV3Interface(address(priceFeed)));
    }

    function testRevertsIfTimestampIsOlderThanTimeout() public {
        uint256 startingTimestamp = block.timestamp;
        uint256 staleTimestamp = startingTimestamp;
        priceFeed.updateRoundData(2, INITIAL_PRICE, staleTimestamp, staleTimestamp);
        vm.warp(startingTimestamp + 3 hours + 1);

        vm.expectRevert(OracleLib.OracleLib_StalePrice.selector);
        OracleLib.staleCheckLatestRoundData(AggregatorV3Interface(address(priceFeed)));
    }

    function testDoesNotRevertWhenTimestampIsExactlyTimeoutOld() public {
        uint256 startingTimestamp = block.timestamp;
        uint256 boundaryTimestamp = startingTimestamp;
        priceFeed.updateRoundData(2, INITIAL_PRICE, boundaryTimestamp, boundaryTimestamp);
        vm.warp(startingTimestamp + 3 hours);

        (uint80 roundId, int256 answer,, uint256 updatedAt, uint80 answeredInRound) =
            OracleLib.staleCheckLatestRoundData(AggregatorV3Interface(address(priceFeed)));

        assertEq(roundId, 2);
        assertEq(answer, INITIAL_PRICE);
        assertEq(updatedAt, boundaryTimestamp);
        assertEq(answeredInRound, 2);
    }
}
