// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {SnowmanTraits} from "../src/SnowmanTraits.sol";
import {SnowmanArtData} from "../src/SnowmanArtData.sol";
import {SnowmanArt} from "../src/SnowmanArt.sol";
import {SnowmanRenderer} from "../src/SnowmanRenderer.sol";

contract DeploySantAdamArt is Script {
    function run() external returns (SnowmanRenderer renderer) {
        bytes[6] memory payloads = _loadArtData();

        vm.startBroadcast();

        // 1. Deploy traits
        SnowmanTraits traits = new SnowmanTraits();

        // 2. Deploy art data
        address[6] memory blobs;

        for (uint256 i; i < 6; ++i) {
            blobs[i] = address(new SnowmanArtData(payloads[i]));
        }

        // 3. Deploy art engine
        SnowmanArt art = new SnowmanArt(address(traits), blobs);

        // 4. Deploy metadata renderer
        renderer = new SnowmanRenderer(address(art));

        vm.stopBroadcast();

        // Deployment addresses
        console2.log("SnowmanTraits:", address(traits));

        for (uint256 i; i < 6; ++i) {
            console2.log("Art Blob:", i, blobs[i]);
        }

        console2.log("SnowmanArt:", address(art));
        console2.log("SnowmanRenderer:", address(renderer));
    }

    function _loadArtData() private view returns (bytes[6] memory payloads) {
        for (uint256 i; i < 6; ++i) {
            string memory path = string.concat("art-data/blob-0", vm.toString(i), ".bin");

            payloads[i] = vm.readFileBinary(path);
        }
    }
}
