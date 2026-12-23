// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Xmas26TestCommunity} from "../src/Xmas26Test.sol";

/// @notice Deploys only the test community NFT (no Snowmans owner permission
/// needed) and mints token 1 to TEST_COMMUNITY_HOLDER. After this, the Snowmans
/// owner registers the printed address (and a cap) in /admin.
///   make curtis-test-community-nft
contract DeployCurtisCommunityNFT is Script {
    function run() external returns (address collection) {
        address holder = vm.envAddress("TEST_COMMUNITY_HOLDER");

        vm.startBroadcast();
        Xmas26TestCommunity community = new Xmas26TestCommunity();
        community.mintTo(holder, 1);
        vm.stopBroadcast();

        collection = address(community);
        console2.log("Test community NFT:", collection);
        console2.log("token 1 owner:", holder);
        console2.log("Next: /admin -> XMAS 26 owner -> register this address with a cap");
    }
}
