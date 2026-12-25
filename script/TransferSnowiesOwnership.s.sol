// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Snowmans} from "../src/Snowmans.sol";

/// @notice Transfers the live Snowies collection ownership from the current
/// owner to NEW_OWNER. Run only after confirming the wallet with the new owner.
/// The Makefile target also requires CONFIRM_OWNER_TRANSFER=YES.
contract TransferSnowiesOwnership is Script {
    function run() external {
        require(block.chainid == 1, "Snowies ownership transfer is mainnet only");

        Snowmans snowmans = Snowmans(vm.envAddress("NFT_ADDRESS"));
        address newOwner = vm.envAddress("NEW_OWNER");
        address currentOwner = snowmans.owner();

        require(newOwner != address(0), "NEW_OWNER is zero");
        require(newOwner != currentOwner, "NEW_OWNER is already the owner");

        console2.log("Collection:", address(snowmans));
        console2.log("Current owner:", currentOwner);
        console2.log("New owner:", newOwner);

        vm.startBroadcast();
        snowmans.transferOwnership(newOwner);
        vm.stopBroadcast();

        require(snowmans.owner() == newOwner, "ownership was not transferred");
        console2.log("Owner after transfer:", snowmans.owner());
    }
}
