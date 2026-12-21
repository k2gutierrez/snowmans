// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

library ArtworkShuffle {
    error InvalidShuffleSupply();

    function generate(uint256 supply, bytes32 seed) internal pure returns (bytes memory packed) {
        if (supply == 0 || supply > type(uint16).max) revert InvalidShuffleSupply();

        uint16[] memory order = new uint16[](supply);

        // Initialize all artwork IDs.
        for (uint256 i; i < supply;) {
            order[i] = uint16(i + 1);

            unchecked {
                ++i;
            }
        }

        // Fisher-Yates shuffle.
        for (uint256 i = supply - 1; i > 0;) {
            uint256 random = uint256(keccak256(abi.encode(seed, i)));

            uint256 j = random % (i + 1);

            (order[i], order[j]) = (order[j], order[i]);

            unchecked {
                --i;
            }
        }

        // Pack each artwork ID into two bytes.
        packed = new bytes(supply * 2);

        for (uint256 i; i < supply;) {
            uint16 artworkId = order[i];

            packed[i * 2] = bytes1(uint8(artworkId >> 8));

            packed[i * 2 + 1] = bytes1(uint8(artworkId));

            unchecked {
                ++i;
            }
        }
    }
}
