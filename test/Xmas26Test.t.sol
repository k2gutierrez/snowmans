// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Xmas26Test, Xmas26TestCommunity} from "../src/Xmas26Test.sol";

contract Xmas26TestTest is Test {
    Xmas26Test nft;
    Xmas26TestCommunity community;

    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address carol = address(0xCA401);

    function setUp() public {
        nft = new Xmas26Test(20);
        community = new Xmas26TestCommunity();
        community.mintTo(alice, 1);
        community.mintTo(carol, 2);
    }

    function testThankAdamTwoMints() public {
        address[] memory wallets = new address[](1);
        wallets[0] = alice;
        nft.setThankAddresses(wallets, 2);
        assertEq(nft.thankMintsRemaining(alice), 2);

        vm.prank(alice);
        nft.mintThank();
        vm.prank(alice);
        nft.mintThank();
        assertEq(nft.totalMinted(), 2);
        assertEq(nft.thankMintsRemaining(alice), 0);

        vm.prank(alice);
        vm.expectRevert("no reserved mints");
        nft.mintThank();
    }

    function testCommunityOwnerOfAndOnePerWallet() public {
        nft.registerCommunity(address(community), 5);

        vm.prank(alice);
        nft.mintCommunity(address(community), 1);
        assertEq(nft.totalMinted(), 1);
        assertEq(nft.communityRemaining(address(community)), 4);

        // A wallet cannot mint again from any community route.
        vm.prank(alice);
        vm.expectRevert("community mint used");
        nft.mintCommunity(address(community), 1);

        // Someone who does not own the token cannot mint.
        vm.prank(bob);
        vm.expectRevert("not owner");
        nft.mintCommunity(address(community), 2);
    }

    function testCommunityCannotConsumeThankAdamReserve() public {
        address[] memory wallets = new address[](2);
        wallets[0] = bob;
        wallets[1] = carol;
        nft.setThankAddresses(wallets, 2); // 4 reserved
        nft.registerCommunity(address(community), 20);

        // 20 - 4 reserved = 16 community mints available in theory, but the
        // registered community cap is 20; the reserve must still hold.
        vm.prank(alice);
        nft.mintCommunity(address(community), 1);

        // Fill the rest of the unreserved capacity.
        address holder = address(0xD00D);
        community.mintTo(holder, 99);
        for (uint256 i = 0; i < 15; i++) {
            address user = address(uint160(0x1000 + i));
            community.mintTo(user, 100 + i);
            vm.prank(user);
            nft.mintCommunity(address(community), 100 + i);
        }
        assertEq(nft.totalMinted(), 16);
        assertEq(nft.thankReserveRemaining(), 4);

        // Another community mint would eat the reserve: refused.
        address late = address(0x1A7E);
        community.mintTo(late, 500);
        vm.prank(late);
        vm.expectRevert("reserve");
        nft.mintCommunity(address(community), 500);
    }

    function testReserveCannotExceedSupply() public {
        address[] memory wallets = new address[](11);
        for (uint256 i = 0; i < 11; i++) wallets[i] = address(uint160(0x2000 + i));
        vm.expectRevert("reserve exceeds supply");
        nft.setThankAddresses(wallets, 2); // 22 > 20
    }
}
