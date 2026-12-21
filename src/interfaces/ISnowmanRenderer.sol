// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface ISnowmanRenderer {
    function SUPPLY() external view returns (uint256);
    function manifestHash() external view returns (bytes32);
    function tokenURI(uint256 tokenId, uint256 artworkId, bool animated) external view returns (string memory);
}
