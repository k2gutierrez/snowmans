// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {SnowmanTraits} from "../src/SnowmanTraits.sol";
import {SnowmanArtData} from "../src/SnowmanArtData.sol";
import {SnowmanArt} from "../src/SnowmanArt.sol";
import {SnowmanRenderer} from "../src/SnowmanRenderer.sol";

contract SnowmanRendererTest is Test {
    SnowmanTraits private traits;
    SnowmanArt private art;
    SnowmanRenderer private renderer;

    function setUp() public {
        traits = new SnowmanTraits();
        address[6] memory blobs;
        for (uint256 i; i < 6; ++i) {
            blobs[i] = address(
                new SnowmanArtData(vm.readFileBinary(string.concat("art-data/blob-0", vm.toString(i), ".bin")))
            );
        }
        art = new SnowmanArt(address(traits), blobs);
        renderer = new SnowmanRenderer(address(art));
    }

    function testUnrevealedIgnoresAnimationPreference() public view {
        string memory expected = string.concat(
            '{"name":"XMAS 26 #001","description":"A gift for being thankful. A commemorative digital collectible celebrating Christmas 2026 and the power of gratitude. No roadmap. No promised utility. Just a little piece of Christmas.","image":"',
            renderer.unrevealedImageURI(),
            '","attributes":[]}'
        );
        assertEq(renderer.tokenJSON(1, 0, false), expected);
        assertEq(renderer.tokenJSON(1, 0, true), expected);
        assertEq(
            renderer.tokenURI(1, 0, true),
            string.concat("data:application/json;base64,", Base64.encode(bytes(expected)))
        );
    }

    function testTrippyLaserStaticAndAnimated() public view {
        string memory attributes =
            '[{"trait_type":"Body","value":"Trippy"},{"trait_type":"Eyes","value":"Laser"},{"trait_type":"Nose","value":"Carrot"},{"trait_type":"Arms","value":"Branches"},{"trait_type":"Background Color","value":"Midnight Blue"},{"trait_type":"Environment","value":"Mountains"},{"trait_type":"Buttons","value":"Peppermint"}]';
        string memory head = string.concat(
            '{"name":"XMAS 26 #125","description":"A gift for being thankful. A commemorative digital collectible celebrating Christmas 2026 and the power of gratitude. No roadmap. No promised utility. Just a little piece of Christmas.","image":"',
            art.imageURI(448),
            '"'
        );
        string memory expectedStatic = string.concat(head, ',"attributes":', attributes, "}");
        string memory expectedAnimated =
            string.concat(head, ',"animation_url":"', art.animationURI(448), '","attributes":', attributes, "}");
        assertEq(renderer.attributesJSON(448), attributes);
        assertEq(renderer.tokenJSON(125, 448, false), expectedStatic);
        assertEq(renderer.tokenJSON(125, 448, true), expectedAnimated);
        assertEq(
            renderer.tokenURI(125, 448, true),
            string.concat("data:application/json;base64,", Base64.encode(bytes(expectedAnimated)))
        );
    }

    function testAllTraitLabelsMatchV9() public view {
        // Concatenate 900 canonical attribute arrays in original order.
        // Avoid quadratic copying: write each chunk once into a bounded buffer.
        bytes memory out = new bytes(400000);
        uint256 pos;
        for (uint256 id = 1; id <= 900; ++id) {
            bytes memory chunk = bytes(renderer.attributesJSON(id));
            for (uint256 j; j < chunk.length; ++j) out[pos++] = chunk[j];
        }
        assembly ("memory-safe") { mstore(out, pos) }
        assertEq(sha256(out), hex"0ca7db93c3bd4d0a3e1505a83c0705ad1d200b7b55da298689e43110aeb84fbb");
    }

    function testBoundsAndManifest() public {
        assertEq(renderer.SUPPLY(), 900);
        assertEq(renderer.manifestHash(), traits.manifestHash());
        vm.expectRevert(SnowmanRenderer.InvalidTokenId.selector);
        renderer.tokenURI(0, 0, false);
        vm.expectRevert(SnowmanRenderer.InvalidTokenId.selector);
        renderer.tokenURI(901, 0, false);
        vm.expectRevert(SnowmanRenderer.InvalidArtworkId.selector);
        renderer.tokenURI(1, 901, false);
        vm.expectRevert(SnowmanRenderer.InvalidArtworkId.selector);
        renderer.attributesJSON(0);
    }
}
