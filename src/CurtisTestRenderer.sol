// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ISnowmanRenderer} from "./interfaces/ISnowmanRenderer.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @title Curtis test renderer
/// @notice Minimal renderer for the small Curtis test collection. It satisfies
/// the Snowmans constructor (SUPPLY must match i_maxSupply) and points token
/// metadata at the /api/xmas26/test/[id] endpoint. NOT the production artwork.
contract CurtisTestRenderer is ISnowmanRenderer {
    using Strings for uint256;

    uint256 public immutable override SUPPLY;

    constructor(uint256 supply_) {
        require(supply_ > 0, "supply");
        SUPPLY = supply_;
    }

    function manifestHash() external pure override returns (bytes32) {
        return keccak256("XMAS26_CURTIS_TEST_RENDERER_V1");
    }

    function tokenURI(uint256 tokenId, uint256, bool) external pure override returns (string memory) {
        return string.concat("https://www.thankadam.com/api/xmas26/test/", tokenId.toString());
    }
}
