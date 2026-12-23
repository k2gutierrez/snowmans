// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Snowmans} from "../src/Snowmans.sol";
import {Xmas26TestCommunity} from "../src/Xmas26Test.sol";

/// @notice Deploys a small test community NFT (token 1 -> TEST_COMMUNITY_HOLDER)
/// and registers it on the already deployed Curtis Snowmans contract.
///   make curtis-test-community-deploy
/// Reads NFT_ADDRESS, TEST_COMMUNITY_HOLDER, TEST_COMMUNITY_CAP (default 5).
contract DeployCurtisCommunityTest is Script {
    function run() external returns (address collection) {
        address nft = vm.envAddress("NFT_ADDRESS");
        address holder = vm.envAddress("TEST_COMMUNITY_HOLDER");
        uint256 cap = vm.envOr("TEST_COMMUNITY_CAP", uint256(5));

        vm.startBroadcast();
        Xmas26TestCommunity community = new Xmas26TestCommunity();
        community.mintTo(holder, 1);
        Snowmans(nft).registerCommunity(address(community), cap);
        vm.stopBroadcast();

        collection = address(community);
        console2.log("Test community NFT:", collection);
        console2.log("token 1 owner:", holder);
        console2.log("cap:", cap);
        console2.log("Set in .env: TEST_COMMUNITY_CONTRACT=%s", collection);
    }
}
