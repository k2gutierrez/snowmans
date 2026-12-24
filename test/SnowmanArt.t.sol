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
        assertEq(sha256(bytes(art.staticSVG(1))), hex"d9072f8b6a11c0f5ca87c7209fa4064c4f25dc69d68a4bf33e1a664cc8505e29");
        assertEq(
            sha256(bytes(art.staticSVG(20))), hex"5e912ee124520171dd641c1328e7a9882c79116cf2ece361fdd38975e8727c85"
        );
        assertEq(
            sha256(bytes(art.staticSVG(400))), hex"314fbe33d2764af068730043833773a12b406dbf3e248016cfb36e99cc9bcbb0"
        );
    }

    function testDataUris() public view {
        assertEq(
            art.imageURI(20), string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(art.staticSVG(20))))
        );
        assertEq(
            art.animationURI(20), string.concat("data:text/html;base64,", Base64.encode(bytes(art.animationHTML(20))))
        );
    }

    function testAnimationContainsOriginalEngineAndTraits() public view {
        bytes memory html = bytes(art.animationHTML(20));
        assertTrue(_contains(html, bytes("const S=64,FRAMES=32,DELAY=100;")));
        assertTrue(_contains(html, bytes("const traits=[10,8,3,2,3,0,3]")));
    }

    function testInvalidIds() public {
        vm.expectRevert(SnowmanArt.InvalidArtworkId.selector);
        art.staticSVG(0);
        vm.expectRevert(SnowmanArt.InvalidArtworkId.selector);
        art.animationHTML(401);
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
