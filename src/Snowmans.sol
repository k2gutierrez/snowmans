// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {ERC721C} from "lib/creator-token-standards/src/erc721c/ERC721C.sol";
import {ERC721OpenZeppelin} from "lib/creator-token-standards/src/token/erc721/ERC721OpenZeppelin.sol";
import {OwnableBasic} from "lib/creator-token-standards/src/access/OwnableBasic.sol";
import {ERC2981} from "lib/creator-token-standards/lib/openzeppelin-contracts/contracts/token/common/ERC2981.sol";
import {ReentrancyGuard} from "lib/creator-token-standards/lib/openzeppelin-contracts/contracts/security/ReentrancyGuard.sol";
import {ISnowmanRenderer} from "./interfaces/ISnowmanRenderer.sol";
import {IERC6551Registry} from "./interfaces/IERC6551Registry.sol";
import {IERC6551Account} from "./interfaces/IERC6551Account.sol";
import {ArtworkShuffle} from "./libraries/ArtworkShuffle.sol";
import {IERC721} from "lib/creator-token-standards/lib/openzeppelin-contracts/contracts/token/ERC721/IERC721.sol";

contract Snowmans is OwnableBasic, ERC721C, ERC2981, ReentrancyGuard {

    ////////// Custom Errors //////////
    error Snowmans__InvalidConfiguration();
    error Snowmans__AlreadyClaimed();
    error Snowmans__NotTokenOwner();
    error Snowmans__InvalidRegistry();
    error Snowmans__InvalidImplementation();
    error Snowmans__CollectionAlreadyRegistered();
    error Snowmans__InvalidAmount();
    error Snowmans__NoAddressesToRegister();
    error Snowmans__InvalidAmountOfAddresses();
    error Snowmans__InvalidAddress();
    error Snowmans__NotWhiteListed();
    error Snowmans__CollectionNotAllowed();
    error Snowmans__MaxSupplyReached();
    error Snowmans__NoMintAllowed();
    error Snowmans__OwnershipCycle();
    error Snowmans__SeedAlreadyCommitted();
    error Snowmans__SeedNotCommitted();
    error Snowmans__InvalidCommitment();
    error Snowmans__RevealAlreadyScheduled();
    error Snowmans__RevealNotScheduled();
    error Snowmans__RevealTooEarly();
    error Snowmans__RevealBlockExpired();
    error Snowmans__BlockHashUnavailable();
    error Snowmans__SeedAlreadyGenerated();
    error Snowmans__SeedNotGenerated();
    error Snowmans__ArtworkAlreadyAssigned();
    error Snowmans__TbaDisabled();
    error Snowmans__TbaConfigLocked();
    error Snowmans__NotEligibleForCollection();
    error Snowmans__CommunityCapReached();
    error Snowmans__TokenIdAlreadyClaimed(address community, uint256 tokenId);
    error Snowmans__InvalidName();
    error Snowmans__NotAllowlisted();

    ////////// Structs and Enums //////////

    struct Community {
        bool registered;
        address community;
        uint256 amountAllowed;
        uint256 minted;
    }

    ////////// Constants //////////

    // ERC-4906 interface identifier
    bytes4 private constant ERC4906_ID = 0x49064906;

    // ERC6551
    bytes32 private constant ACCOUNT_SALT = bytes32(0);

    // Seed commitment domain
    string private constant SEED_COMMITMENT_DOMAIN = "SANTADAM_SEED_COMMITMENT_V1";
    string private constant SEED_GENERATION_DOMAIN = "SANTADAM_FINAL_SEED_V1";
    uint256 public constant REVEAL_DELAY = 20;
    uint256 private constant BLOCKHASH_WINDOW = 256;
    uint256 private constant HISTORY_WINDOW = 8191;
    address private constant HISTORY_STORAGE = 0x0000F90827F1C53a10cb7A02335B175320002935;

    uint8 public constant THANKADAM_MINTS = 2;

    ////////// Immutables //////////

    uint256 public immutable i_maxSupply;
    address public immutable i_treasury;
    ISnowmanRenderer public immutable i_renderer;

    // ERC6551
    IERC6551Registry public immutable i_registry;
    address public immutable i_accountImplementation;
    /// @notice When false the collection never creates token accounts. Accounts
    ///         can still be deployed externally through the canonical registry,
    ///         so the transfer guard stays active regardless of this flag.
    bool public immutable i_tbaEnabled;

    ////////// State Variables //////////

    ///// Reveal variables
    bytes32 public s_seedCommitment;
    uint256 public s_targetBlock;
    bytes32 public s_collectionSeed;
    bool public s_seedGenerated;
    bytes private s_artworkOrder;

    ///// Community Counter
    uint8 public s_communityCounter;

    ///// Total remaining ThankAdam reserved mints (2 per whitelisted wallet)
    uint256 public s_thankAdamReserved;
    uint256 public s_communityAllowedTotal;
    uint256 public s_communityMintedTotal;

    ///// Total mint counter, this gives the tokenId
    uint256 public s_totalMinted;

    ///// Create account for Nft bool -> activate to make create account in minting phase
    bool public s_createAccount;

    ///// WhiteList for Phase1
    mapping(address user => bool whiteListed) private _isWhitelistedPhase1;
    mapping(address user => uint8 claimed) public s_hasClaimedPhase1;

    ///// NFT from collection claim and wallet claim variables
    mapping(address collection => mapping(uint256 tokenId => bool claimed)) public s_hasClaimedPhase2;
    mapping(address userClaim => bool claimed) public s_hasClaimedWalletCollection;

    ///// False by default: animated artwork is the default.
    mapping(uint256 => bool) private _staticMode;

    ///// Mapping for Comminty Info
    mapping(uint8 commCounter => Community) public s_communityInfo;

    ///// Allowlist-backed communities (used for holders on other chains).
    mapping(uint8 commCounter => string name) public s_communityName;
    mapping(uint8 communityIndex => mapping(address wallet => bool allowed)) public s_communityAllowlisted;

    ////////// Events //////////

    event MetadataUpdate(uint256 tokenId);
    event BatchMetadataUpdate(uint256 fromTokenId, uint256 toTokenId);
    event ArtworkModeUpdated(uint256 indexed tokenId, bool animated);
    event Claimed(address indexed account, uint256 quantity);
    event TreasuryMinted(uint256 quantity);
    event TokenAccountCreated(uint256 indexed tokenId, address indexed account);
    event AutoCreateAccountUpdated(bool status);
    event SeedCommitted(bytes32 indexed commitment);
    event RevealScheduled(uint256 indexed targetBlock);
    event CollectionSeedGenerated(bytes32 indexed seed, uint256 indexed targetBlock, bytes32 targetBlockHash);
    event ArtworkAssigned(bytes32 indexed collectionSeed, bytes32 artworkOrderHash);
    event CommunityRegistered(uint8 indexed communityIndex, address indexed community, uint256 amountAllowed);
    event CommunityMinted(address indexed wallet, uint8 indexed communityIndex, uint256 communityTokenId);
    event CommunityAllowlistRegistered(uint8 indexed communityIndex, string name, uint256 amountAllowed);
    event CommunityAllowlistUpdated(uint8 indexed communityIndex, address indexed wallet, bool allowed);
    event CommunityAllowlistMinted(address indexed wallet, uint8 indexed communityIndex);

    ////////// Constructor //////////

    constructor(
        string memory name_,
        string memory symbol_,
        uint256 maxSupply_,
        address renderer_,
        address treasury_,
        address royaltyReceiver_,
        uint96 royaltyBps_,
        // uint256 claimOpensAt_,
        // uint256 claimDeadline_,
        address transferValidator_,
        address registry_,
        address accountImplementation_,
        bool tbaEnabled_
    ) ERC721OpenZeppelin(name_, symbol_) {
        if (maxSupply_ == 0) revert Snowmans__InvalidAmount();
        if (
            renderer_.code.length == 0 || treasury_ == address(0) || royaltyReceiver_ == address(0) // ||
            // claimDeadline_ <= claimOpensAt_
        ) {
            revert Snowmans__InvalidConfiguration();
        }

        if (ISnowmanRenderer(renderer_).SUPPLY() != maxSupply_) revert Snowmans__InvalidConfiguration();

        // The token-bound account stack is optional. It is only validated when
        // the feature is explicitly enabled, which also allows deploying this
        // collection on chains without the ERC-6551 registry.
        if (tbaEnabled_) {
            if (registry_.code.length == 0) revert Snowmans__InvalidRegistry();
            if (accountImplementation_.code.length == 0) revert Snowmans__InvalidImplementation();
        }

        i_maxSupply = maxSupply_;
        i_renderer = ISnowmanRenderer(renderer_);
        i_treasury = treasury_;
        // i_claimOpensAt = claimOpensAt_;
        // i_claimDeadline = claimDeadline_;

        i_registry = IERC6551Registry(registry_);
        i_accountImplementation = accountImplementation_;
        i_tbaEnabled = tbaEnabled_;

        // 100 basis points = 1%
        _setDefaultRoyalty(royaltyReceiver_, royaltyBps_);

        // Explicitly configure the validator.
        // address(0) is suitable for isolated local tests.
        setTransferValidator(transferValidator_);
    }

    // --------------------------------------------------
    // Mint functions
    // --------------------------------------------------

    function _mintSnowmen(address to, uint256 amount, bool createAccounts, bool safeMint_) private {
        if (to == address(0)) {
            revert Snowmans__InvalidAddress();
        }

        if (amount == 0) {
            revert Snowmans__InvalidAmount();
        }

        if (amount > i_maxSupply - s_totalMinted) {
            revert Snowmans__MaxSupplyReached();
        }

        // Without phases there is no other gate between deployment and minting.
        // Commit the seed before the first mint, or the reveal can never run
        // (commitSeed requires s_totalMinted == 0).
        if (s_seedCommitment == bytes32(0)) revert Snowmans__SeedNotCommitted();

        uint256 firstTokenId = s_totalMinted + 1;

        // Reserve supply before external calls.
        s_totalMinted += amount;

        for (uint256 i; i < amount;) {
            uint256 tokenId = firstTokenId + i;

            // Once the shuffled order exists, each token draws a fresh random
            // slot from the still-unassigned suffix and swaps into it. This is
            // an online Fisher-Yates shuffle: all artworks stay unique and the
            // already-assigned positions never change.
            if (s_artworkOrder.length != 0) _shuffleArtworkForMint(tokenId);

            // Treasury mints intentionally skip the receiver callback: the
            // treasury is controlled by the owner and a safe-mint there can
            // brick the reveal if the treasury is a contract without an
            // onERC721Received implementation.
            if (safeMint_) {
                _safeMint(to, tokenId);
            } else {
                _mint(to, tokenId);
            }

            if (createAccounts) {
                if (!i_tbaEnabled) revert Snowmans__TbaDisabled();
                _createTokenAccount(tokenId);
            }

            unchecked {
                ++i;
            }
        }
    }

    /// @dev Picks a random still-unassigned artwork slot using the block's
    /// prevrandao. It is pseudo-randomness (validators can influence it), not
    /// a VRF, but it makes the next token's artwork unknown before its block.
    function _shuffleArtworkForMint(uint256 tokenId) private {
        uint256 remaining = i_maxSupply - tokenId + 1;
        uint256 pick = uint256(
            keccak256(abi.encodePacked(block.prevrandao, block.timestamp, msg.sender, tokenId, s_collectionSeed))
        ) % remaining;
        uint256 a = tokenId - 1;
        uint256 b = a + pick;
        if (a == b) return;

        uint256 oa = a * 2;
        uint256 ob = b * 2;
        bytes1 a0 = s_artworkOrder[oa];
        bytes1 a1 = s_artworkOrder[oa + 1];
        bytes1 b0 = s_artworkOrder[ob];
        bytes1 b1 = s_artworkOrder[ob + 1];
        s_artworkOrder[oa] = b0;
        s_artworkOrder[oa + 1] = b1;
        s_artworkOrder[ob] = a0;
        s_artworkOrder[ob + 1] = a1;
    }

    function _mintPhase1(uint256 amount) private {
        if (!_isWhitelistedPhase1[msg.sender]) revert Snowmans__NotWhiteListed();
        if (amount > THANKADAM_MINTS) revert Snowmans__InvalidAmount();
        uint8 claimed = s_hasClaimedPhase1[msg.sender];
        if (claimed + amount > THANKADAM_MINTS) revert Snowmans__AlreadyClaimed();
        s_hasClaimedPhase1[msg.sender] += uint8(amount);
        s_thankAdamReserved -= amount;
        _mintSnowmen(msg.sender, amount, s_createAccount, true);
        emit Claimed(msg.sender, amount);
    }

    function _mintPhase2(uint8 communityIndex, uint256 tokenId) private {
        Community storage com = s_communityInfo[communityIndex];
        // community == address(0) is an owner-managed allowlist community, not
        // an ERC-721 collection on this chain. It has its own mint entrypoint.
        if (!com.registered || com.community == address(0)) revert Snowmans__CollectionNotAllowed();
        if (s_hasClaimedPhase2[com.community][tokenId]) revert Snowmans__TokenIdAlreadyClaimed(com.community, tokenId);
        if (s_hasClaimedWalletCollection[msg.sender]) revert Snowmans__AlreadyClaimed();
        if (com.minted + 1 > com.amountAllowed) revert Snowmans__CommunityCapReached();
        if (IERC721(com.community).ownerOf(tokenId) != msg.sender) revert Snowmans__NotEligibleForCollection();
        if (s_totalMinted + 1 + s_thankAdamReserved > i_maxSupply) revert Snowmans__MaxSupplyReached();
        com.minted += 1;
        s_communityMintedTotal += 1;
        s_hasClaimedPhase2[com.community][tokenId] = true;
        s_hasClaimedWalletCollection[msg.sender] = true;
        _mintSnowmen(msg.sender, 1, s_createAccount, true);
        emit Claimed(msg.sender, 1);
        emit CommunityMinted(msg.sender, communityIndex, tokenId);
    }

    function mintRemainingToTreasury(uint256 amount) external nonReentrant onlyOwner {
        _mintSnowmen(i_treasury, amount, false, false);
        emit TreasuryMinted(amount);
    }

    function mintOwner(address to, uint256 amount) external nonReentrant onlyOwner {
         _mintSnowmen(to, amount, false, false);
    }

    function mintSnowMan(uint256 amount) external nonReentrant {
        _mintPhase1(amount);
    }

    /// @notice Phase 2: one community mint per wallet. The wallet proves it owns
    /// a token of a collection registered by the owner; ownerOf is checked on-chain.
    function mintCommunity(uint8 communityIndex, uint256 tokenId) external nonReentrant {
        _mintPhase2(communityIndex, tokenId);
    }

    /// @notice One allowlist-backed community mint per wallet; it shares the
    /// global community claim flag with ERC-721 community mints.
    function mintCommunityAllowlist(uint8 communityIndex) external nonReentrant {
        Community storage community = s_communityInfo[communityIndex];
        if (!community.registered || community.community != address(0)) revert Snowmans__CollectionNotAllowed();
        if (s_hasClaimedWalletCollection[msg.sender]) revert Snowmans__AlreadyClaimed();
        if (!s_communityAllowlisted[communityIndex][msg.sender]) revert Snowmans__NotAllowlisted();
        if (community.minted + 1 > community.amountAllowed) revert Snowmans__CommunityCapReached();
        if (s_totalMinted + 1 + s_thankAdamReserved > i_maxSupply) revert Snowmans__MaxSupplyReached();

        community.minted += 1;
        s_communityMintedTotal += 1;
        s_hasClaimedWalletCollection[msg.sender] = true;
        _mintSnowmen(msg.sender, 1, s_createAccount, true);
        emit Claimed(msg.sender, 1);
        emit CommunityAllowlistMinted(msg.sender, communityIndex);
    }

    // --------------------------------------------------
    // White List Phase1 and Phase2
    // --------------------------------------------------

    function _checkCapacity() private view {
        if (
            s_totalMinted + s_thankAdamReserved + s_communityAllowedTotal - s_communityMintedTotal
                > i_maxSupply
        ) revert Snowmans__MaxSupplyReached();
    }

    function setWhiteListedAddressesPhase1(address[] calldata wlAddresses, bool status_) external onlyOwner {
        uint256 length = wlAddresses.length;
        if (length == 0) revert Snowmans__NoAddressesToRegister();
        if (length > 100) revert Snowmans__InvalidAmountOfAddresses();
        for (uint256 i; i < length;) {
            address participant = wlAddresses[i];
            if (participant == address(0)) revert Snowmans__InvalidAddress();
            bool wasWhitelisted = _isWhitelistedPhase1[participant];
            if (status_ && !wasWhitelisted) {
                _isWhitelistedPhase1[participant] = true;
                uint8 claimed = s_hasClaimedPhase1[participant];
                if (claimed < THANKADAM_MINTS) s_thankAdamReserved += THANKADAM_MINTS - claimed;
            } else if (!status_ && wasWhitelisted) {
                _isWhitelistedPhase1[participant] = false;
                uint8 claimed = s_hasClaimedPhase1[participant];
                if (claimed < THANKADAM_MINTS) s_thankAdamReserved -= THANKADAM_MINTS - claimed;
            }
            unchecked {
                ++i;
            }
        }
        _checkCapacity();
    }

    /// @notice Registers a community NFT collection with its allocation. The
    /// community mint is verified with ownerOf(tokenId) on this collection.
    function registerCommunity(address community_, uint256 amountAllowed)
        external
        onlyOwner
        returns (uint8 communityIndex)
    {
        if (community_ == address(0)) revert Snowmans__InvalidAddress();
        if (amountAllowed == 0) revert Snowmans__InvalidAmount();
        for (uint8 i; i < s_communityCounter; i++) {
            if (s_communityInfo[i].community == community_) revert Snowmans__CollectionAlreadyRegistered();
        }
        communityIndex = s_communityCounter;
        s_communityCounter += 1;
        s_communityInfo[communityIndex] = Community(true, community_, amountAllowed, 0);
        s_communityAllowedTotal += amountAllowed;
        _checkCapacity();
        emit CommunityRegistered(communityIndex, community_, amountAllowed);
    }

    /// @notice Registers an allowlist-backed community (for holders on another
    /// chain that cannot be verified with ownerOf on this chain). Its community
    /// address is address(0); eligibility comes from setCommunityAllowlist.
    function registerAllowlistCommunity(string calldata name_, uint256 amountAllowed)
        external
        onlyOwner
        returns (uint8 communityIndex)
    {
        if (bytes(name_).length == 0) revert Snowmans__InvalidName();
        if (amountAllowed == 0) revert Snowmans__InvalidAmount();
        communityIndex = s_communityCounter;
        s_communityCounter += 1;
        s_communityInfo[communityIndex] = Community(true, address(0), amountAllowed, 0);
        s_communityName[communityIndex] = name_;
        s_communityAllowedTotal += amountAllowed;
        _checkCapacity();
        emit CommunityAllowlistRegistered(communityIndex, name_, amountAllowed);
    }

    /// @notice Add/remove wallets from an allowlist community. One or several
    /// addresses can be changed in the same transaction (max 100 per call).
    function setCommunityAllowlist(uint8 communityIndex, address[] calldata wallets, bool allowed) external onlyOwner {
        Community storage community = s_communityInfo[communityIndex];
        if (!community.registered || community.community != address(0)) revert Snowmans__CollectionNotAllowed();

        uint256 length = wallets.length;
        if (length == 0) revert Snowmans__NoAddressesToRegister();
        if (length > 100) revert Snowmans__InvalidAmountOfAddresses();

        for (uint256 i; i < length;) {
            address wallet = wallets[i];
            if (wallet == address(0)) revert Snowmans__InvalidAddress();
            s_communityAllowlisted[communityIndex][wallet] = allowed;
            emit CommunityAllowlistUpdated(communityIndex, wallet, allowed);
            unchecked {
                ++i;
            }
        }
    }

    /// @notice Updates a community allocation; it can never go below minted.
    function setCommunityAllowed(uint8 communityIndex, uint256 amountAllowed) external onlyOwner {
        Community storage community = s_communityInfo[communityIndex];
        if (!community.registered) revert Snowmans__CollectionNotAllowed();
        if (amountAllowed < community.minted) revert Snowmans__InvalidAmount();
        s_communityAllowedTotal = s_communityAllowedTotal - community.amountAllowed + amountAllowed;
        community.amountAllowed = amountAllowed;
        _checkCapacity();
    }

    function isWhitelisted(address participant) external view returns (bool) {
            return _isWhitelistedPhase1[participant];
    }

    // --------------------------------------------------
    // ARTWORK PREFERENCES
    // --------------------------------------------------

    function setAnimated(uint256 tokenId, bool animated) external {
        if (ownerOf(tokenId) != msg.sender) {
            revert Snowmans__NotTokenOwner();
        }

        if (_staticMode[tokenId] == !animated) {
            return;
        }

        _staticMode[tokenId] = !animated;

        emit ArtworkModeUpdated(tokenId, animated);

        emit MetadataUpdate(tokenId);
    }

    function isAnimated(uint256 tokenId) public view returns (bool) {
        _requireMinted(tokenId);

        return !_staticMode[tokenId];
    }

    // --------------------------------------------------
    // METADATA
    // --------------------------------------------------

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireMinted(tokenId);

        return i_renderer.tokenURI(tokenId, artworkIdOf(tokenId), !_staticMode[tokenId]);
    }

    // --------------------------------------------------
    // ERC-6551 NFT Account
    // --------------------------------------------------

    function setCreateAccountStatus(bool enabled) external onlyOwner {
        if (!i_tbaEnabled) revert Snowmans__TbaDisabled();
        // Changing the setting once minting starts would leave the collection
        // with a mix of tokens with and without accounts.
        if (s_totalMinted != 0) revert Snowmans__TbaConfigLocked();

        s_createAccount = enabled;

        emit AutoCreateAccountUpdated(enabled);
    }

    function startNftAccount(uint256 tokenId) external nonReentrant returns (address account) {
        if (!i_tbaEnabled) revert Snowmans__TbaDisabled();
        if (ownerOf(tokenId) != msg.sender) revert Snowmans__NotTokenOwner();
        return _createTokenAccount(tokenId);
    }

    function isAccountDeployed(uint256 tokenId) external view returns (bool) {
        if (!i_tbaEnabled) revert Snowmans__TbaDisabled();

        return accountOf(tokenId).code.length > 0;
    }

    function _createTokenAccount(uint256 tokenId) private returns (address account) {
        account = accountOf(tokenId);

        // The account may have been deployed previously.
        if (account.code.length != 0) {
            return account;
        }

        address deployed =
            i_registry.createAccount(i_accountImplementation, ACCOUNT_SALT, block.chainid, address(this), tokenId);

        if (deployed != account || account.code.length == 0) {
            revert Snowmans__InvalidConfiguration();
        }

        emit TokenAccountCreated(tokenId, account);
    }

    function accountOf(uint256 tokenId) public view returns (address) {
        if (!i_tbaEnabled) revert Snowmans__TbaDisabled();

        return i_registry.account(i_accountImplementation, ACCOUNT_SALT, block.chainid, address(this), tokenId);
    }

    /// @dev Returns true when `account` is an ERC-6551 account whose token is
    ///      part of this collection. Those transfers are rejected because they
    ///      can create ownership cycles (A held by B's account and vice versa)
    ///      that permanently lock the tokens.
    function _isOwnCollectionAccount(address account) private view returns (bool) {
        if (account.code.length == 0) return false;

        try IERC6551Account(account).token() returns (uint256, address tokenContract, uint256) {
            return tokenContract == address(this);
        } catch {
            return false;
        }
    }

    // --------------------------------------------------
    // Hooks override
    // --------------------------------------------------

    function _beforeTokenTransfer(address from, address to, uint256 firstTokenId, uint256 batchSize) internal override {
        // `to` is the same for the whole batch, so a single probe is enough.
        if (to != address(0) && _isOwnCollectionAccount(to)) {
            revert Snowmans__OwnershipCycle();
        }

        super._beforeTokenTransfer(from, to, firstTokenId, batchSize);
    }

    // --------------------------------------------------
    // COLLECTION SEED & REVEAL
    // --------------------------------------------------

    function commitSeed(bytes32 commitment) external onlyOwner {
        if (s_totalMinted != 0) revert Snowmans__NoMintAllowed();

        if (s_seedCommitment != bytes32(0)) {
            revert Snowmans__SeedAlreadyCommitted();
        }

        if (commitment == bytes32(0)) {
            revert Snowmans__InvalidCommitment();
        }

        s_seedCommitment = commitment;

        emit SeedCommitted(commitment);
    }

    function verifySeedSecret(string calldata secret, bytes32 nonce) external view returns (bool) {
        if (s_seedCommitment == bytes32(0)) {
            return false;
        }

        bytes32 commitment = keccak256(abi.encode(SEED_COMMITMENT_DOMAIN, block.chainid, address(this), secret, nonce));

        return commitment == s_seedCommitment;
    }

    /// @notice Number of blocks after the target block during which the seed
    ///         can still be generated. EIP-2935 keeps the last 8,191 hashes;
    ///         chains without that system contract only expose the standard
    ///         256-block `blockhash` window.
    function historyWindow() public view returns (uint256) {
        return HISTORY_STORAGE.code.length == 0 ? BLOCKHASH_WINDOW : HISTORY_WINDOW;
    }

    /// @notice Arms the future seed for the shuffled artwork order. In
    /// direct-reveal mode this may be called before all tokens are minted:
    /// once assignArtwork() runs, every already-minted and every future token
    /// has its final artwork assigned immediately.
    function scheduleReveal() external onlyOwner nonReentrant {
        if (s_seedCommitment == bytes32(0)) {
            revert Snowmans__SeedNotCommitted();
        }

        if (s_seedGenerated) {
            revert Snowmans__SeedAlreadyGenerated();
        }

        // If a previous target expired before the seed was generated, allow
        // scheduling again instead of permanently bricking the reveal.
        if (s_targetBlock != 0) {
            if (block.number <= s_targetBlock + historyWindow()) {
                revert Snowmans__RevealAlreadyScheduled();
            }
        }

        s_targetBlock = block.number + REVEAL_DELAY;

        emit RevealScheduled(s_targetBlock);
    }

    function _getTargetBlockHash(uint256 targetBlock) private view returns (bytes32 targetHash) {
        if (block.number <= targetBlock) {
            revert Snowmans__RevealTooEarly();
        }

        uint256 blockAge = block.number - targetBlock;

        if (blockAge > historyWindow()) {
            revert Snowmans__RevealBlockExpired();
        }

        // Standard EVM blockhash.
        if (blockAge <= BLOCKHASH_WINDOW) {
            targetHash = blockhash(targetBlock);
        } else {
            // EIP-2935 historical block hashes.
            (bool success, bytes memory data) = HISTORY_STORAGE.staticcall(abi.encode(targetBlock));

            if (!success || data.length != 32) {
                revert Snowmans__BlockHashUnavailable();
            }

            targetHash = abi.decode(data, (bytes32));
        }

        if (targetHash == bytes32(0)) {
            revert Snowmans__BlockHashUnavailable();
        }
    }

    function generateSeed() external nonReentrant {
        if (s_seedGenerated) {
            revert Snowmans__SeedAlreadyGenerated();
        }

        if (s_targetBlock == 0) {
            revert Snowmans__RevealNotScheduled();
        }

        bytes32 targetBlockHash = _getTargetBlockHash(s_targetBlock);

        s_collectionSeed = keccak256(
            abi.encode(
                SEED_GENERATION_DOMAIN,
                block.chainid,
                address(this),
                i_renderer.manifestHash(),
                s_seedCommitment,
                s_targetBlock,
                targetBlockHash
            )
        );

        s_seedGenerated = true;

        emit CollectionSeedGenerated(s_collectionSeed, s_targetBlock, targetBlockHash);
    }

    function assignArtwork() external nonReentrant {
        if (!s_seedGenerated) {
            revert Snowmans__SeedNotGenerated();
        }

        if (s_artworkOrder.length != 0) {
            revert Snowmans__ArtworkAlreadyAssigned();
        }

        bytes memory order = ArtworkShuffle.generate(i_maxSupply, s_collectionSeed);

        s_artworkOrder = order;

        emit ArtworkAssigned(s_collectionSeed, keccak256(order));

        emit BatchMetadataUpdate(1, i_maxSupply);
    }

    function artworkIdOf(uint256 tokenId) public view returns (uint256) {
        _requireMinted(tokenId);

        // Artwork ID 0 represents unrevealed.
        if (s_artworkOrder.length == 0) {
            return 0;
        }

        uint256 offset = (tokenId - 1) * 2;

        return (uint256(uint8(s_artworkOrder[offset])) << 8) | uint256(uint8(s_artworkOrder[offset + 1]));
    }

    // --------------------------------------------------
    // Getters
    // --------------------------------------------------

    function remainingSupply() external view returns (uint256) {
        return i_maxSupply - s_totalMinted;
    }

    function isRevealed() public view returns (bool) {
        return s_artworkOrder.length != 0;
    }

    function communityInfo(uint8 communityIndex) public view returns (Community memory) {
        return s_communityInfo[communityIndex];
    }

    function thankAdamMintsRemaining(address wallet) external view returns (uint8) {
        if (!_isWhitelistedPhase1[wallet]) return 0;
        uint8 claimed = s_hasClaimedPhase1[wallet];
        return claimed >= THANKADAM_MINTS ? 0 : THANKADAM_MINTS - claimed;
    }

    function communityRemaining(uint8 communityIndex) external view returns (uint256) {
        Community storage community = s_communityInfo[communityIndex];
        if (!community.registered) return 0;
        return community.amountAllowed - community.minted;
    }

    function communitiesInfo() public view returns(Community[] memory) {
        uint8 counter = s_communityCounter;
        Community[] memory com = new Community[](counter);
        for (uint8 i; i < counter; i++) {
            com[i] = s_communityInfo[i];
        }
        return com;
    }

    // --------------------------------------------------
    // INTERFACE SUPPORT
    // --------------------------------------------------

    function supportsInterface(bytes4 interfaceId) public view override(ERC721C, ERC2981) returns (bool) {
        return interfaceId == ERC4906_ID || super.supportsInterface(interfaceId);
    }
}
