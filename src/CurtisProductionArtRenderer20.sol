// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ISnowmanRenderer} from "./interfaces/ISnowmanRenderer.sol";
import {SnowmanRenderer} from "./SnowmanRenderer.sol";

/// @notice Curtis 20-token test renderer that shows the real production Snowie
/// artwork and traits immediately, before the official global reveal. It wraps
/// the deployed 400-art SnowmanRenderer and uses the token id as the artwork id
/// while the Snowmans reveal has not assigned the shuffled artwork order.
/// Test-only adapter: do NOT use this renderer for the production collection.
contract CurtisProductionArtRenderer20 is ISnowmanRenderer {
    uint256 public constant override SUPPLY = 20;

    SnowmanRenderer public immutable i_production;

    constructor(address productionRenderer_) {
        require(productionRenderer_.code.length != 0, "renderer");
        i_production = SnowmanRenderer(productionRenderer_);
    }

    function manifestHash() external view override returns (bytes32) {
        return i_production.manifestHash();
    }

    function tokenURI(uint256 tokenId, uint256 artworkId, bool animated) external view override returns (string memory) {
        require(tokenId >= 1 && tokenId <= SUPPLY, "token");
        uint256 displayId = artworkId == 0 ? tokenId : artworkId;
        return i_production.tokenURI(tokenId, displayId, animated);
    }
}
