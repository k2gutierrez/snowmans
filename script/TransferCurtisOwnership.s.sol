// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Snowmans} from "../src/Snowmans.sol";

/// @notice Transfers Snowmans ownership. Must be run by the current owner
/// (the wallet that deployed the contract).
///   make curtis-test-transfer-owner
/// Reads NFT_ADDRESS and NEW_OWNER from .env.
contract TransferCurtisOwnership is Script {
    function run() external {
        Snowmans snowmans = Snowmans(vm.envAddress("NFT_ADDRESS"));
        address newOwner = vm.envAddress("NEW_OWNER");

        console2.log("Current owner:", snowmans.owner());
        console2.log("New owner:", newOwner);

        vm.startBroadcast();
        snowmans.transferOwnership(newOwner);
        vm.stopBroadcast();

        console2.log("Owner after transfer:", snowmans.owner());
    }
}
