// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

/// @notice Minimal ERC-6551 account interface used to detect token-bound accounts.
interface IERC6551Account {
    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
}
