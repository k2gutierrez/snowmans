// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {SnowmanTraits} from "../src/SnowmanTraits.sol";
import {SnowmanArt} from "../src/SnowmanArt.sol";
import {SnowmanArtData} from "../src/SnowmanArtData.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";

contract SnowmanArtTest is Test {
    SnowmanTraits private traits;
    SnowmanArt private art;
    address[6] private blobs;

    function setUp() public {
        traits = new SnowmanTraits();
        for (uint256 i; i < 6; ++i) {
            bytes memory payload = vm.readFileBinary(string.concat("art-data/blob-0", vm.toString(i), ".bin"));
            blobs[i] = address(new SnowmanArtData(payload));
        }
        art = new SnowmanArt(address(traits), blobs);
    }

    function testStaticReferenceHashes() public view {
        assertEq(sha256(bytes(art.staticSVG(1))), hex"7ce1d9aae75c3f2d2f9f8237942380aba177b45e1d945beb115f0ccee31851d2");
        assertEq(
            sha256(bytes(art.staticSVG(448))), hex"3fde0180f702d8a1d74b16bc511dfb6d9c18fd1410c75f2b9ff701bd90fbef25"
        );
        assertEq(
            sha256(bytes(art.staticSVG(900))), hex"5361b261f500324591b0971d14f26d3a9a89f6a60a94838d6fef521a13780be9"
        );
    }

    function testDataUris() public view {
        assertEq(
            art.imageURI(448), string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(art.staticSVG(448))))
        );
        assertEq(
            art.animationURI(448), string.concat("data:text/html;base64,", Base64.encode(bytes(art.animationHTML(448))))
        );
    }

    function testAnimationContainsOriginalEngineAndTraits() public view {
        bytes memory html = bytes(art.animationHTML(448));
        assertTrue(_contains(html, bytes("const S=64,FRAMES=32,DELAY=100;")));
        assertTrue(_contains(html, bytes("const traits=[10,8,0,0,0,0,3]")));
    }

    function testInvalidIds() public {
        vm.expectRevert(SnowmanArt.InvalidArtworkId.selector);
        art.staticSVG(0);
        vm.expectRevert(SnowmanArt.InvalidArtworkId.selector);
        art.animationHTML(901);
    }

    function testWrongBlobRejected() public {
        address[6] memory bad = blobs;
        bad[0] = blobs[1];
        vm.expectRevert(abi.encodeWithSelector(SnowmanArt.InvalidBlob.selector, 0));
        new SnowmanArt(address(traits), bad);
    }

    function _contains(bytes memory haystack, bytes memory needle) private pure returns (bool) {
        if (needle.length > haystack.length) return false;
        for (uint256 i; i <= haystack.length - needle.length; ++i) {
            if (haystack[i] != needle[0]) continue;
            bool match_ = true;
            for (uint256 j = 1; j < needle.length; ++j) {
                if (haystack[i + j] != needle[j]) {
                    match_ = false;
                    break;
                }
            }
            if (match_) return true;
        }
        return false;
    }
}
