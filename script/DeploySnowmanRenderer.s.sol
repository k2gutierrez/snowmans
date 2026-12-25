// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {SnowmanRenderer} from "../src/SnowmanRenderer.sol";

/// @notice Deploy only a new SnowmanRenderer using the existing immutable
/// SnowmanArt stack. Needed after a metadata/text-only renderer change, so the
/// expensive 400-art contracts do not need to be deployed again.
contract DeploySnowmanRenderer is Script {
    function run() external returns (SnowmanRenderer renderer) {
        address art = vm.envAddress("SNOWMAN_ART");
        vm.startBroadcast();
        renderer = new SnowmanRenderer(art);
        vm.stopBroadcast();
        console2.log("SnowmanRenderer:", address(renderer));
    }
}
