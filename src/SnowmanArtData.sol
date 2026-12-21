// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Immutable bytecode data container. Runtime is STOP followed by payload.
contract SnowmanArtData {
    error InvalidDataLength();

    constructor(bytes memory payload) {
        if (payload.length == 0 || payload.length > 24575) revert InvalidDataLength();
        bytes memory runtime = abi.encodePacked(hex"00", payload);
        assembly ("memory-safe") {
            return(add(runtime, 0x20), mload(runtime))
        }
    }
}
