// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SnowmanTraits} from "./SnowmanTraits.sol";
import {SnowmanArt} from "./SnowmanArt.sol";
import {ISnowmanRenderer} from "./interfaces/ISnowmanRenderer.sol";

/// @notice V9 metadata renderer. Artwork ID 0 is reserved for the unrevealed image.
/// @dev No owner, setters or mutable rendering configuration.
contract SnowmanRenderer is ISnowmanRenderer {
    error InvalidArt();
    error InvalidTokenId();
    error InvalidArtworkId();
    error InvalidLayer();

    uint256 public constant override SUPPLY = 400;
    bytes32 private constant V9_TRAITS_HASH = 0x3ac3dcbdc987e39abbd9b8dc175ad127b74f898efee92931385107f4cc2b33c0;
    string private constant DESCRIPTION =
        "A gift for being thankful. A commemorative digital collectible celebrating Christmas 2026 and the power of gratitude. No roadmap. No promised utility. Just a little piece of Christmas.";
    string private constant UNREVEALED_SVG =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64" shape-rendering="crispEdges"><rect width="64" height="64" fill="#131e45"/><path fill="#7186ae" d="M5 8h1v1H5zM17 15h1v1h-1zM48 6h1v1h-1zM55 20h1v1h-1zM9 38h1v1H9zM51 40h1v1h-1zM35 8h1v1h-1zM12 52h1v1h-1zM57 51h1v1h-1zM28 4h1v1h-1z"/><path fill="#e7eef8" d="M0 57h64v7H0z"/><path fill="#b6c9e6" d="M13 57h38v2H13z"/><path fill="#76283e" d="M16 30h32v26H16z"/><path fill="#b9364d" d="M17 30h29v23H17z"/><path fill="#e25360" d="M13 25h38v9H13z"/><path fill="#f6cf74" d="M29 25h6v31h-6zM24 17h5v5h6v-5h5v8H24z"/><path fill="#fff1bb" d="M29 25h2v31h-2z"/><path fill="#fff9df" d="M30 38h7v3h-3v4h-3v-4h2v-1h-3zM31 47h3v3h-3z"/></svg>';

    SnowmanArt public immutable i_art;
    SnowmanTraits public immutable i_traits;

    constructor(address art_) {
        if (art_.code.length == 0) revert InvalidArt();
        SnowmanArt art = SnowmanArt(art_);
        SnowmanTraits traits = art.i_traits();
        if (
            address(traits).code.length == 0 || art.SUPPLY() != SUPPLY || traits.SUPPLY() != SUPPLY
                || traits.manifestHash() != V9_TRAITS_HASH
        ) {
            revert InvalidArt();
        }
        i_art = art;
        i_traits = traits;
    }

    function manifestHash() external pure override returns (bytes32) {
        return V9_TRAITS_HASH;
    }

    function tokenURI(uint256 tokenId, uint256 artworkId, bool animated)
        external
        view
        override
        returns (string memory)
    {
        return string.concat(
            "data:application/json;base64,", Base64.encode(bytes(tokenJSON(tokenId, artworkId, animated)))
        );
    }

    function tokenJSON(uint256 tokenId, uint256 artworkId, bool animated) public view returns (string memory) {
        if (tokenId == 0 || tokenId > SUPPLY) revert InvalidTokenId();
        if (artworkId > SUPPLY) revert InvalidArtworkId();
        string memory name = string.concat("XMAS 26 #", _paddedId(tokenId));
        string memory head = string.concat('{"name":"', name, '","description":"', DESCRIPTION, '","image":"');
        if (artworkId == 0) {
            return string.concat(head, unrevealedImageURI(), '","attributes":[]}');
        }
        string memory body = string.concat(head, i_art.imageURI(artworkId), '"');
        if (animated) {
            body = string.concat(body, ',"animation_url":"', i_art.animationURI(artworkId), '"');
        }
        return string.concat(body, ',"attributes":', attributesJSON(artworkId), "}");
    }

    function unrevealedImageURI() public pure returns (string memory) {
        return string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(UNREVEALED_SVG)));
    }

    function attributesJSON(uint256 artworkId) public view returns (string memory) {
        if (artworkId == 0 || artworkId > SUPPLY) revert InvalidArtworkId();
        uint8[7] memory t = i_traits.traitsOf(artworkId);
        string[7] memory names = [string("Body"), "Eyes", "Nose", "Arms", "Background Color", "Environment", "Buttons"];
        string memory result = "[";
        for (uint256 i; i < 7; ++i) {
            result = string.concat(
                result, i == 0 ? "" : ",", '{"trait_type":"', names[i], '","value":"', _traitValue(i, t[i]), '"}'
            );
        }
        return string.concat(result, "]");
    }

    function _paddedId(uint256 tokenId) private pure returns (string memory) {
        return string.concat(tokenId < 10 ? "00" : tokenId < 100 ? "0" : "", Strings.toString(tokenId));
    }

    function _traitValue(uint256 layer, uint8 index) private pure returns (string memory) {
        if (layer == 0) {
            string[11] memory values = [
                string("Classic"),
                "Chubby",
                "Tall",
                "Frozen",
                "Dirty Snow",
                "Zombie",
                "Glitch",
                "Golden",
                "Robot",
                "Fire",
                "Trippy"
            ];
            return values[index];
        }
        if (layer == 1) {
            string[13] memory values = [
                string("Coal"),
                "Happy",
                "Sleepy",
                "Angry",
                "Wink",
                "Shades",
                "Red Glow",
                "Cyclops",
                "Laser",
                "Stars",
                "3D Glasses",
                "Hypnotic",
                "Zombie"
            ];
            return values[index];
        }
        if (layer == 2) {
            string[6] memory values = [string("Carrot"), "Long Carrot", "Coal", "Icicle", "Candy Cane", "Golden"];
            return values[index];
        }
        if (layer == 3) {
            string[5] memory values = [string("Branches"), "Raised Sticks", "Bones", "Ice", "Fire"];
            return values[index];
        }
        if (layer == 4) {
            string[4] memory values = [string("Midnight Blue"), "Purple Dusk", "Crimson", "Teal"];
            return values[index];
        }
        if (layer == 5) {
            string[8] memory values = [
                string("Mountains"),
                "Pine Forest",
                "Frozen Lake",
                "Cemetery",
                "City",
                "Aurora",
                "Outer Space",
                "Volcano"
            ];
            return values[index];
        }
        if (layer == 6) {
            string[6] memory values = [string("Classic Coal"), "Copper", "Ice Crystals", "Peppermint", "Ruby", "Golden"];
            return values[index];
        }
        revert InvalidLayer();
    }
}
