// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SnowmanTraits} from "./SnowmanTraits.sol";

/// @notice Immutable V9 visual renderer. No token ownership or metadata responsibilities.
contract SnowmanArt {
    error InvalidArtworkId();
    error InvalidTraits();
    error InvalidBlob(uint256 index);

    uint256 public constant SUPPLY = 400;
    uint256 public constant BLOB_COUNT = 6;
    bytes32 public constant TRAITS_HASH = 0x3ac3dcbdc987e39abbd9b8dc175ad127b74f898efee92931385107f4cc2b33c0;
    SnowmanTraits public immutable i_traits;
    address[6] private _blobs;

    // Blob 0: 400 * 8 layer IDs, then 192 five-byte location records.
    // Blob 1: original V9 JavaScript engine. Blobs 2-5: static vector data.
    constructor(address traits_, address[6] memory blobs_) {
        if (traits_.code.length == 0) revert InvalidTraits();
        SnowmanTraits traits = SnowmanTraits(traits_);
        if (traits.SUPPLY() != SUPPLY || traits.manifestHash() != TRAITS_HASH) {
            revert InvalidTraits();
        }
        i_traits = traits;
        bytes32[6] memory expected = [
            bytes32(0xbbe677ddaa25a98c18b50025e40acc92ec55841eb2b0573adb69e8a505db9941),
            bytes32(0x718b5fe5c48b504b1e2ab1bf2a4d57e0357dab00a4a2b9978cd0b425491f82a5),
            bytes32(0x1461fabd1b641973de9ebce0e4a0661639e3798992c2dc02ba1abef824556da3),
            bytes32(0x829be14887916b7c2ea00e4fd1642bf4c9a007efda80989fc2d4a55d38bb36c6),
            bytes32(0xbeadc8d4196a430348675617cb28383fd40c5082c409e5e401818c78e5acfe95),
            bytes32(0x6efc867ff2e5441d44d1105bbae3f140e559f062d84e9bb27d5cfb56b1d552e2)
        ];
        for (uint256 i; i < BLOB_COUNT; ++i) {
            if (blobs_[i].codehash != expected[i]) revert InvalidBlob(i);
            _blobs[i] = blobs_[i];
        }
    }

    function blobOf(uint256 index) external view returns (address) {
        return _blobs[index];
    }

    function imageURI(uint256 artworkId) external view returns (string memory) {
        return string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(staticSVG(artworkId))));
    }

    function animationURI(uint256 artworkId) external view returns (string memory) {
        return string.concat("data:text/html;base64,", Base64.encode(bytes(animationHTML(artworkId))));
    }

    function animationHTML(uint256 artworkId) public view returns (string memory) {
        _checkId(artworkId);
        uint8[7] memory t = i_traits.traitsOf(artworkId);
        bytes memory list = "[";
        for (uint256 i; i < 7; ++i) {
            list = abi.encodePacked(list, i == 0 ? "" : ",", Strings.toString(uint256(t[i])));
        }
        return string(
            abi.encodePacked(
                "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><style>html,body{margin:0;height:100%;background:#131e45;display:grid;place-items:center}canvas{width:min(100vw,100vh);height:min(100vw,100vh);image-rendering:pixelated;cursor:pointer;display:block}</style></head><body><canvas id=\"art\" width=\"64\" height=\"64\"></canvas><script>\n",
                _read(1, 0, 15383),
                "\nconst traits=",
                list,
                "]",
                ";const cv=document.getElementById('art'),ctx=cv.getContext('2d');let paused=false,last=-1,start=performance.now(),elapsed=0;render(ctx,traits,0);cv.addEventListener('click',()=>{if(paused){start=performance.now()-elapsed;paused=false;}else{elapsed=performance.now()-start;paused=true;}});function tick(t){if(!paused){let f=Math.floor(Math.max(0,t-start)/DELAY)%FRAMES;if(f!==last){render(ctx,traits,f);last=f;}}requestAnimationFrame(tick);}requestAnimationFrame(tick);</script></body></html>"
            )
        );
    }

    function staticSVG(uint256 artworkId) public view returns (string memory) {
        _checkId(artworkId);
        bytes memory ids = _read(0, (artworkId - 1) * 8, 8);
        bytes memory data = new bytes(0);
        for (uint256 i; i < 8; ++i) {
            bytes memory loc = _read(0, 3200 + uint256(uint8(ids[i])) * 5, 5);
            uint256 shard = uint8(loc[0]);
            uint256 offset = (uint256(uint8(loc[1])) << 8) | uint8(loc[2]);
            uint256 size = (uint256(uint8(loc[3])) << 8) | uint8(loc[4]);
            data = bytes.concat(data, _read(shard, offset, size));
        }
        return _decodeSVG(data);
    }

    function _checkId(uint256 artworkId) private pure {
        if (artworkId == 0 || artworkId > SUPPLY) revert InvalidArtworkId();
    }

    function _read(uint256 shard, uint256 offset, uint256 size) private view returns (bytes memory result) {
        address blob = _blobs[shard];
        result = new bytes(size);
        // Skip the STOP byte. All blob contents are verified in the constructor.
        assembly ("memory-safe") {
            extcodecopy(blob, add(result, 0x20), add(offset, 1), size)
        }
    }

    // Each group: RGB (3 bytes), rectangle count (2 bytes, big endian),
    // then count * (x,y,width,height), one byte per component.
    function _decodeSVG(bytes memory data) private pure returns (string memory) {
        bytes memory head =
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 64 64\" width=\"64\" height=\"64\" shape-rendering=\"crispEdges\">";
        // A group emits 27 bytes + 16 bytes per rectangle. The allocated
        // bound exceeds that, including padding for the word-sized writes.
        bytes memory out = new bytes(head.length + data.length * 6 + 6 + 32);
        for (uint256 i; i < head.length; ++i) out[i] = head[i];
        uint256 pos = head.length;
        uint256 cursor;
        while (cursor < data.length) {
            (cursor, pos) = _writeGroup(data, cursor, out, pos);
        }
        bytes memory tail = "</svg>";
        for (uint256 i; i < tail.length; ++i) out[pos + i] = tail[i];
        uint256 length = pos + tail.length;
        assembly ("memory-safe") { mstore(out, length) }
        return string(out);
    }

    function _writeGroup(bytes memory data, uint256 cursor, bytes memory out, uint256 pos)
        private
        pure
        returns (uint256, uint256)
    {
        // <path fill="#000000" d=" (24 bytes). Overlapping word writes are intentional.
        assembly ("memory-safe") {
            mstore(add(add(out, 32), pos), 0x3c706174682066696c6c3d22233030303030302220643d220000000000000000)
        }
        bytes16 digits = "0123456789abcdef";
        for (uint256 i; i < 3; ++i) {
            uint8 c = uint8(data[cursor + i]);
            out[pos + 13 + i * 2] = digits[c >> 4];
            out[pos + 14 + i * 2] = digits[c & 15];
        }
        uint256 count = (uint256(uint8(data[cursor + 3])) << 8) | uint8(data[cursor + 4]);
        cursor += 5;
        pos += 24;
        for (uint256 i; i < count; ++i) {
            _writeRect(data, cursor, out, pos);
            cursor += 4;
            pos += 16;
        }
        out[pos] = 0x22;
        out[pos + 1] = 0x2f;
        out[pos + 2] = 0x3e;
        return (cursor, pos + 3);
    }

    function _writeRect(bytes memory data, uint256 cursor, bytes memory out, uint256 pos) private pure {
        // M00 00h00v00H00z (16 bytes). Integer boundaries, non-overlapping same-color runs.
        assembly ("memory-safe") {
            mstore(add(add(out, 32), pos), 0x4d30302030306830307630304830307a00000000000000000000000000000000)
        }
        uint8 x = uint8(data[cursor]);
        _put2(out, pos + 1, x);
        _put2(out, pos + 4, uint8(data[cursor + 1]));
        _put2(out, pos + 7, uint8(data[cursor + 2]));
        _put2(out, pos + 10, uint8(data[cursor + 3]));
        _put2(out, pos + 13, x);
    }

    function _put2(bytes memory out, uint256 pos, uint8 value) private pure {
        assembly ("memory-safe") {
            let dest := add(add(out, 32), pos)
            mstore8(dest, add(48, div(value, 10)))
            mstore8(add(dest, 1), add(48, mod(value, 10)))
        }
    }
}
