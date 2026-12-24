// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SnowmanTraits} from "../src/SnowmanTraits.sol";

contract SnowmanTraitsTest is Test {
    SnowmanTraits private traits;

    function setUp() public {
        traits = new SnowmanTraits();
    }

    function testCompleteManifest() public view {
        assertEq(traits.SUPPLY(), 400);
        bytes memory packed = new bytes(1200);
        // 22-bit key space; one bit per possible packed value.
        uint256[] memory seen = new uint256[](16384);
        for (uint256 id = 1; id <= 400; ++id) {
            uint24 value = traits.packedTraitsOf(id);
            assertLt(uint256(value), 1 << 22);
            uint256 slot = uint256(value) >> 8;
            uint256 mask = uint256(1) << (uint256(value) & 255);
            assertEq(seen[slot] & mask, 0, "duplicate artwork");
            seen[slot] |= mask;
            uint256 offset = (id - 1) * 3;
            packed[offset] = bytes1(uint8(value >> 16));
            packed[offset + 1] = bytes1(uint8(value >> 8));
            packed[offset + 2] = bytes1(uint8(value));
        }
        assertEq(sha256(packed), hex"fe3e90dc33d8dc6013965f4bf42c543bb7eb9b77abbacbe86362c57b4dcd041a");
        assertEq(keccak256(packed), traits.manifestHash());
    }

    function testDecodeAndQuotas() public view {
        uint256[7] memory limits = [uint256(11), 13, 6, 5, 4, 8, 6];
        uint256[7] memory shifts = [uint256(0), 4, 8, 11, 14, 16, 19];
        uint256[7] memory starts = [uint256(0), 11, 24, 30, 35, 39, 47];
        uint256[53] memory counts;
        for (uint256 id = 1; id <= 400; ++id) {
            uint8[7] memory t = traits.traitsOf(id);
            uint256 rebuilt;
            for (uint256 j; j < 7; ++j) {
                assertLt(uint256(t[j]), limits[j]);
                rebuilt |= uint256(t[j]) << shifts[j];
                ++counts[starts[j] + uint256(t[j])];
            }
            assertEq(rebuilt, uint256(traits.packedTraitsOf(id)), "decode mismatch");
        }
        _checkCounts(counts);
    }

    function _checkCounts(uint256[53] memory counts) private pure {
        uint256[53] memory expected = [
            uint256(115),
            96,
            64,
            20,
            32,
            20,
            8,
            4,
            16,
            20,
            5,
            80,
            60,
            56,
            48,
            40,
            28,
            20,
            16,
            4,
            8,
            16,
            12,
            12,
            176,
            100,
            60,
            36,
            20,
            8,
            180,
            108,
            60,
            40,
            12,
            160,
            120,
            48,
            72,
            100,
            88,
            68,
            52,
            40,
            8,
            16,
            28,
            180,
            100,
            60,
            36,
            20,
            4
        ];
        for (uint256 i; i < 53; ++i) assertEq(counts[i], expected[i], "trait quota mismatch");
    }

    function testTrippyLaser() public view {
        uint8[7] memory t = traits.traitsOf(20);
        uint256[7] memory expected = [uint256(10), 8, 3, 2, 3, 0, 3];
        for (uint256 i; i < 7; ++i) assertEq(uint256(t[i]), expected[i]);
        assertEq(uint256(traits.packedTraitsOf(20)), 0x18d38a);
    }

    function testInvalidArtworkIds() public {
        vm.expectRevert(SnowmanTraits.InvalidArtworkId.selector);
        traits.traitsOf(0);
        vm.expectRevert(SnowmanTraits.InvalidArtworkId.selector);
        traits.traitsOf(401);
    }
}
