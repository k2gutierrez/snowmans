// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Xmas26Test} from "../src/Xmas26Test.sol";

/// @notice Applies the test configuration from the .env file:
///   XMAS26_TEST_ADDRESS      the deployed Xmas26Test contract
///   TEST_THANK_WALLETS       comma-separated ThankAdam wallets (2 mints each)
///   TEST_THANK_ALLOWANCE     mints per wallet (default 2)
///   TEST_COMMUNITY_CONTRACT  a community ERC-721 to register (optional)
///   TEST_COMMUNITY_CAP       its cap (default 5)
///
///   make xmas26-test-configure
contract ConfigureXmas26Test is Script {
    function run() external {
        address nftAddress = vm.envAddress("XMAS26_TEST_ADDRESS");
        Xmas26Test nft = Xmas26Test(nftAddress);
        address[] memory wallets = vm.envOr("TEST_THANK_WALLETS", ",", new address[](0));
        uint8 allowance = uint8(vm.envOr("TEST_THANK_ALLOWANCE", uint256(2)));
        address community = vm.envOr("TEST_COMMUNITY_CONTRACT", address(0));
        uint256 communityCap = vm.envOr("TEST_COMMUNITY_CAP", uint256(5));

        vm.startBroadcast();

        if (wallets.length > 0) {
            nft.setThankAddresses(wallets, allowance);
            console2.log("ThankAdam wallets whitelisted:", wallets.length);
            console2.log("Mints per wallet:", allowance);
        }

        if (community != address(0)) {
            nft.registerCommunity(community, uint16(communityCap));
            console2.log("Community collection registered:", community);
            console2.log("Community cap:", communityCap);
        }

        vm.stopBroadcast();
    }
}
