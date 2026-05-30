// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract DecentralizedStableCoinTest is Test {
    DecentralizedStableCoin public dsc;

    address public owner = address(this);
    address public user = address(1);

    function setUp() public {
        dsc = new DecentralizedStableCoin();
    }

    //////////////////////
    // Constructor Tests
    //////////////////////
    function testNameAndSymbolAreCorrect() public view {
        assertEq(dsc.name(), "DecentralizedStableCoin");
        assertEq(dsc.symbol(), "DSC");
    }

    function testOwnerIsDeployer() public view {
        assertEq(dsc.owner(), owner);
    }

    //////////////////////
    // Mint Tests
    //////////////////////
    function testRevertsIfNonOwnerMints() public {
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, user));
        dsc.mint(user, 1 ether);
    }

    function testRevertsIfMintToZeroAddress() public {
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin_AddressCantBeZero.selector);
        dsc.mint(address(0), 1 ether);
    }

    function testRevertsIfMintAmountIsZero() public {
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin_AmountMustMoreThanZero.selector);
        dsc.mint(user, 0);
    }

    function testOwnerCanMint() public {
        uint256 amountToMint = 100 ether;

        bool success = dsc.mint(user, amountToMint);

        assertTrue(success);
        assertEq(dsc.balanceOf(user), amountToMint);
        assertEq(dsc.totalSupply(), amountToMint);
    }

    //////////////////////
    // Burn Tests
    //////////////////////
    function testRevertsIfNonOwnerBurns() public {
        dsc.mint(user, 1 ether);
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, user));
        dsc.burn(1 ether);
    }

    function testRevertsIfBurnAmountIsZero() public {
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin_AmountMustMoreThanZero.selector);
        dsc.burn(0);
    }

    function testRevertsIfBurnAmountExceedsOwnerBalance() public {
        dsc.mint(user, 1 ether);
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin_BurnAmountExceedsBalance.selector);
        dsc.burn(1 ether);
    }

    function testOwnerCanBurnOwnBalance() public {
        uint256 amountToMint = 50 ether;
        uint256 amountToBurn = 20 ether;
        dsc.mint(owner, amountToMint);

        dsc.burn(amountToBurn);

        assertEq(dsc.balanceOf(owner), amountToMint - amountToBurn);
        assertEq(dsc.totalSupply(), amountToMint - amountToBurn);
    }
}
