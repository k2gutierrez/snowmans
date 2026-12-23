// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Xmas26Test, Xmas26TestCommunity} from "../src/Xmas26Test.sol";

/// @notice Deploys the small Curtis test collection and, optionally, a test
/// community NFT so the ownerOf community flow can be exercised.
///
///   forge script script/DeployXmas26Test.s.sol \
///     --rpc-url https://rpc.curtis.apechain.com --account k2-new --broadcast
///
/// Optional env:
///   TEST_MAX_SUPPLY (default 20)
///   TEST_THANK_WALLETS (comma-separated addresses, allowance 2 each)
///   TEST_COMMUNITY_HOLDER + TEST_COMMUNITY_CAP (deploys a test community NFT
///   and mints token 1 to the holder, then registers the collection)
contract DeployXmas26Test is Script {
    function run() external {
        uint256 supply = vm.envOr("TEST_MAX_SUPPLY", uint256(20));
        address[] memory thankWallets = vm.envOr("TEST_THANK_WALLETS", ",", new address[](0));
        address holder = vm.envOr("TEST_COMMUNITY_HOLDER", address(0));
        uint256 communityCap = vm.envOr("TEST_COMMUNITY_CAP", uint256(5));

        vm.startBroadcast();

        Xmas26Test nft = new Xmas26Test(supply);
        console2.log("Xmas26Test:", address(nft));
        console2.log("maxSupply:", supply);

        if (holder != address(0)) {
            Xmas26TestCommunity community = new Xmas26TestCommunity();
            community.mintTo(holder, 1);
            nft.registerCommunity(address(community), uint16(communityCap));
            console2.log("Xmas26TestCommunity:", address(community));
            console2.log("community minted token 1 to:", holder);
            console2.log("community cap:", communityCap);
        }

        if (thankWallets.length > 0) {
            nft.setThankAddresses(thankWallets, 2);
            console2.log("ThankAdam wallets whitelisted (2 mints each):", thankWallets.length);
        }

        vm.stopBroadcast();
    }
}
