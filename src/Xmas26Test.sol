// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

interface IERC721OwnerOf {
    function ownerOf(uint256 tokenId) external view returns (address);
}

/// @title XMAS 26 Curtis test collection
/// @notice Small test-only collection for the Curtis (ApeChain testnet) mint test.
/// Rules tested here: 2 reserved mints per ThankAdam registration wallet, one
/// community mint per wallet verified through ownerOf on a registered
/// collection, and a reserve that community mints can never consume.
contract Xmas26Test is ERC721, Ownable {
    using Strings for uint256;

    struct CommunityInfo {
        bool registered;
        uint16 cap;
        uint16 minted;
    }

    uint256 public immutable maxSupply;
    uint256 public totalMinted;

    mapping(address => uint8) public thankMintsRemaining;
    uint256 public thankAllowanceRemaining;

    mapping(address => bool) public communityMinted;
    mapping(address => CommunityInfo) public communities;

    string public baseURI;

    event ThankAddressSet(address indexed wallet, uint8 allowance);
    event CommunityRegistered(address indexed collection, uint16 cap);
    event ThankMinted(address indexed to, uint256 indexed tokenId);
    event CommunityMinted(
        address indexed to,
        address indexed collection,
        uint256 communityTokenId,
        uint256 indexed tokenId
    );

    constructor(uint256 maxSupply_) ERC721("XMAS 26", "XMAS26") {
        require(maxSupply_ > 0, "supply");
        maxSupply = maxSupply_;
        baseURI = "https://www.thankadam.com/api/xmas26/test/";
    }

    // ------------------------------------------------------------ owner ----

    function setThankAddresses(address[] calldata wallets, uint8 allowance) external onlyOwner {
        require(allowance > 0, "allowance");
        for (uint256 i; i < wallets.length; i++) {
            address wallet = wallets[i];
            require(wallet != address(0), "zero");
            thankMintsRemaining[wallet] = allowance;
            emit ThankAddressSet(wallet, allowance);
        }
        thankAllowanceRemaining = 0;
        for (uint256 i; i < wallets.length; i++) {
            thankAllowanceRemaining += thankMintsRemaining[wallets[i]];
        }
        require(totalMinted + thankAllowanceRemaining <= maxSupply, "reserve exceeds supply");
    }

    function registerCommunity(address collection, uint16 cap) external onlyOwner {
        require(collection != address(0), "collection");
        require(cap > 0, "cap");
        uint16 already = communities[collection].minted;
        require(cap >= already, "cap below minted");
        communities[collection] = CommunityInfo(true, cap, already);
        emit CommunityRegistered(collection, cap);
    }

    function setBaseURI(string calldata newBaseURI) external onlyOwner {
        baseURI = newBaseURI;
    }

    // ------------------------------------------------------------ views ----

    function thankReserveRemaining() external view returns (uint256) {
        return thankAllowanceRemaining;
    }

    function communityRemaining(address collection) external view returns (uint256) {
        CommunityInfo storage c = communities[collection];
        if (!c.registered || c.minted >= c.cap) return 0;
        return uint256(c.cap - c.minted);
    }

    // ------------------------------------------------------------ mints ----

    function mintThank() external {
        uint8 allowed = thankMintsRemaining[msg.sender];
        require(allowed > 0, "no reserved mints");
        thankMintsRemaining[msg.sender] = allowed - 1;
        thankAllowanceRemaining -= 1;
        require(totalMinted + 1 + thankAllowanceRemaining <= maxSupply, "reserve");
        uint256 id = ++totalMinted;
        _mint(msg.sender, id);
        emit ThankMinted(msg.sender, id);
    }

    function mintCommunity(address collection, uint256 communityTokenId) external {
        CommunityInfo storage c = communities[collection];
        require(c.registered, "collection not registered");
        require(c.minted < c.cap, "community cap");
        require(!communityMinted[msg.sender], "community mint used");
        require(IERC721OwnerOf(collection).ownerOf(communityTokenId) == msg.sender, "not owner");
        require(totalMinted + 1 + thankAllowanceRemaining <= maxSupply, "reserve");
        communityMinted[msg.sender] = true;
        c.minted += 1;
        uint256 id = ++totalMinted;
        _mint(msg.sender, id);
        emit CommunityMinted(msg.sender, collection, communityTokenId, id);
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        ownerOf(tokenId);
        return string.concat(baseURI, tokenId.toString());
    }
}

/// @notice Minimal ERC-721 used only to exercise the community ownerOf check.
contract Xmas26TestCommunity is ERC721, Ownable {
    constructor() ERC721("XMAS 26 Test Community", "X26TC") {}

    function mintTo(address to, uint256 tokenId) external onlyOwner {
        _mint(to, tokenId);
    }
}
