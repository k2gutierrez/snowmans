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
    error InvalidConfiguration();
    error ClaimNotOpen();
    error ClaimNotClosed();
    error AlreadyClaimed();
    error InvalidProof();
    error InvalidQuantity();
    error MaxSupplyExceeded();
    error NotTokenOwner();
    error InvalidRegistry();
    error InvalidImplementation();
    error CollectionAlreadyRegistered();
    error InvalidAmount();
    error InvalidName();
    error MintAlreadyClosed();
    error NoAddressesToRegister();
    error InvalidAmountOfAddresses();
    error InvalidAddress();
    error InsufficientAmount(uint256 value);
    error NotWhiteListed();
    error MaxPerWalletBalance();
    error InvalidNftId();
    error InvalidMaxAllowed();
    error CollectionNotAllowed();
    error MaxSupplyReached();
    error NoMintAllowed();
    error OwnershipCycle();
    error SeedAlreadyCommitted();
    error SeedNotCommitted();
    error InvalidCommitment();
    error MintNotCompleted();
    error RevealAlreadyScheduled();
    error RevealNotScheduled();
    error RevealTooEarly();
    error RevealBlockExpired();
    error BlockHashUnavailable();
    error SeedAlreadyGenerated();
    error SeedNotGenerated();
    error ArtworkAlreadyAssigned();
    error TbaDisabled();
    error TbaConfigLocked();
    error InvalidCounter();
    error NotEligibleForCollection();
    error CommunityCapReached();

    ////////// Structs and Enums //////////

    enum Phases {
        CLOSED, // No minting allowed
        PHASE1, // Only WhiteListed Wallets
        PHASE2, // Invited Collections
        FINISHED // Onyl owner mint
    }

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

    ////////// Immutables //////////

    uint256 public immutable i_maxSupply;
    // uint256 public immutable i_claimOpensAt;
    // uint256 public immutable i_claimDeadline;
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

    ///// Mint Phase with its own rules
    Phases public s_mintPhase;

    ///// Minting general rules
    uint8 public s_maxPerWallet = 1;

    ///// Community Counter
    uint8 public s_communityCounter;

    ///// Total remaining ThankAdam reserved mints (2 per whitelisted wallet)
    uint256 public s_thankAdamReserved;
    uint256 public s_communityAllowedTotal;
    uint256 public s_communityMintedTotal;

    uint8 public constant THANKADAM_MINTS = 2;

    ///// Total mint counter, this gives the tokenId
    uint256 public s_totalMinted;

    ///// Create account for Nft bool -> activate to make create account in minting phase
    bool public s_createAccount;

    ///// WhiteList for Phase1
    mapping(address user => bool whiteListed) private _isWhitelistedPhase1;
    mapping(address user => uint8 claimed) public s_hasClaimedPhase1;

    ///// White List for Phase2 variables
    // mapping(address user => bool whiteListed) private _isWhitelistedPhase2; removed, phase2 is for collections
    mapping(address user => bool claimed) public s_hasClaimedPhase2; // used now for community mint, if owner of anu colleciton, can mint only 1

    ///// Mapping to know if address has minted and the amount minted
    mapping(address minter => uint256 amountMinted) public s_mintedPerWallet;

    ///// False by default: animated artwork is the default.
    mapping(uint256 => bool) private _staticMode;

    ///// Mapping for Comminty Info
    mapping(uint8 commCounter => Community) public s_communityInfo;

    ////////// Events //////////

    event MetadataUpdate(uint256 tokenId);
    event BatchMetadataUpdate(uint256 fromTokenId, uint256 toTokenId);
    event ArtworkModeUpdated(uint256 indexed tokenId, bool animated);
    event Claimed(address indexed account, uint256 quantity);
    event TreasuryMinted(uint256 quantity);
    event NftCollectionWhiteListAdded(address indexed collection, uint256 amountAllowed, uint8 maxPerWallet);
    event PhaseChanged(Phases mintPhase, uint256 timestamp);
    event EligibilityUpdated(address indexed participant, Phases indexed phase, bool status);
    event TokenAccountCreated(uint256 indexed tokenId, address indexed account);
    event AutoCreateAccountUpdated(bool status);
    event SeedCommitted(bytes32 indexed commitment);
    event RevealScheduled(uint256 indexed targetBlock);
    event CollectionSeedGenerated(bytes32 indexed seed, uint256 indexed targetBlock, bytes32 targetBlockHash);
    event ArtworkAssigned(bytes32 indexed collectionSeed, bytes32 artworkOrderHash);
    event CommunityRegistered(uint8 indexed communityIndex, address indexed community, uint256 amountAllowed);
    event CommunityMinted(address indexed wallet, uint8 indexed communityIndex, uint256 communityTokenId);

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
        if (maxSupply_ == 0) revert InvalidAmount();
        if (
            renderer_.code.length == 0 || treasury_ == address(0) || royaltyReceiver_ == address(0) // ||
            // claimDeadline_ <= claimOpensAt_
        ) {
            revert InvalidConfiguration();
        }

        if (ISnowmanRenderer(renderer_).SUPPLY() != maxSupply_) revert InvalidConfiguration();

        // The token-bound account stack is optional. It is only validated when
        // the feature is explicitly enabled, which also allows deploying this
        // collection on chains without the ERC-6551 registry.
        if (tbaEnabled_) {
            if (registry_.code.length == 0) revert InvalidRegistry();
            if (accountImplementation_.code.length == 0) revert InvalidImplementation();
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

    function changeMintPhase() external onlyOwner {
        if (s_mintPhase == Phases.CLOSED) {
            if (s_seedCommitment == bytes32(0)) revert SeedNotCommitted();
            s_mintPhase = Phases.PHASE1;
        } else if (s_mintPhase == Phases.PHASE1) {
            s_mintPhase = Phases.PHASE2;
        } else if (s_mintPhase == Phases.PHASE2) {
            s_mintPhase = Phases.FINISHED;
        } else {
            revert MintAlreadyClosed();
        }

        emit PhaseChanged(s_mintPhase, block.timestamp);
    }

    function setMaxPerWallet(uint8 amount) external onlyOwner {
        if (amount == 0 || amount == s_maxPerWallet) revert InvalidAmount();
        s_maxPerWallet = amount;
    }

    function _mintSnowmen(address to, uint256 amount, bool createAccounts, bool safeMint_) private {
        if (to == address(0)) {
            revert InvalidAddress();
        }

        if (amount == 0) {
            revert InvalidAmount();
        }

        if (amount > i_maxSupply - s_totalMinted) {
            revert MaxSupplyReached();
        }

        uint256 firstTokenId = s_totalMinted + 1;

        // Reserve supply before external calls.
        s_totalMinted += amount;

        for (uint256 i; i < amount;) {
            uint256 tokenId = firstTokenId + i;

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
                if (!i_tbaEnabled) revert TbaDisabled();
                _createTokenAccount(tokenId);
            }

            unchecked {
                ++i;
            }
        }
    }

    function _mintPhase1(uint256 amount) private {
        if (!_isWhitelistedPhase1[msg.sender]) revert NotWhiteListed();
        if (amount != 1) revert InvalidAmount();
        uint8 claimed = s_hasClaimedPhase1[msg.sender];
        if (claimed >= THANKADAM_MINTS) revert AlreadyClaimed();
        s_hasClaimedPhase1[msg.sender] = claimed + 1;
        s_mintedPerWallet[msg.sender] += 1;
        s_thankAdamReserved -= 1;
        _mintSnowmen(msg.sender, 1, s_createAccount, true);
        emit Claimed(msg.sender, 1);
    }

    function _mintPhase2(uint8 communityIndex, uint256 tokenId) private {
        if (s_hasClaimedPhase2[msg.sender]) revert AlreadyClaimed();
        Community storage com = s_communityInfo[communityIndex];
        if (!com.registered) revert CollectionNotAllowed();
        if (com.minted >= com.amountAllowed) revert CommunityCapReached();
        if (IERC721(com.community).ownerOf(tokenId) != msg.sender) revert NotEligibleForCollection();
        if (s_totalMinted + 1 + s_thankAdamReserved > i_maxSupply) revert MaxSupplyReached();
        com.minted += 1;
        s_communityMintedTotal += 1;
        s_hasClaimedPhase2[msg.sender] = true;
        s_mintedPerWallet[msg.sender] += 1;
        _mintSnowmen(msg.sender, 1, s_createAccount, true);
        emit Claimed(msg.sender, 1);
        emit CommunityMinted(msg.sender, communityIndex, tokenId);
    }

    function mintRemainingToTreasury(uint256 amount) external nonReentrant onlyOwner {
        if (s_mintPhase != Phases.FINISHED) {
            revert NoMintAllowed();
        }

        _mintSnowmen(i_treasury, amount, false, false);

        emit TreasuryMinted(amount);
    }

    function mintOwner(address to, uint256 amount) external nonReentrant onlyOwner {
         _mintSnowmen(to, amount, false, false);
    }

    function mintSnowMan(uint256 amount) external nonReentrant {
        if (s_mintPhase != Phases.PHASE1) revert NoMintAllowed();
        _mintPhase1(amount);
    }

    /// @notice Phase 2: one community mint per wallet. The wallet proves it owns
    /// a token of a collection registered by the owner; ownerOf is checked on-chain.
    function mintCommunity(uint8 communityIndex, uint256 tokenId) external nonReentrant {
        if (s_mintPhase != Phases.PHASE2) revert NoMintAllowed();
        _mintPhase2(communityIndex, tokenId);
    }

    // --------------------------------------------------
    // White List Phase1 and Phase2
    // --------------------------------------------------

    function _checkCapacity() private view {
        if (
            s_totalMinted + s_thankAdamReserved + s_communityAllowedTotal - s_communityMintedTotal
                > i_maxSupply
        ) revert MaxSupplyReached();
    }

    function setWhiteListedAddressesPhase1(address[] calldata wlAddresses, bool status_) external onlyOwner {
        uint256 length = wlAddresses.length;
        if (length == 0) revert NoAddressesToRegister();
        if (length > 100) revert InvalidAmountOfAddresses();
        for (uint256 i; i < length;) {
            address participant = wlAddresses[i];
            if (participant == address(0)) revert InvalidAddress();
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
            emit EligibilityUpdated(participant, Phases.PHASE1, status_);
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
        if (community_ == address(0)) revert InvalidAddress();
        if (amountAllowed == 0) revert InvalidAmount();
        for (uint8 i; i < s_communityCounter; i++) {
            if (s_communityInfo[i].community == community_) revert CollectionAlreadyRegistered();
        }
        communityIndex = s_communityCounter;
        s_communityCounter += 1;
        s_communityInfo[communityIndex] = Community(true, community_, amountAllowed, 0);
        s_communityAllowedTotal += amountAllowed;
        _checkCapacity();
        emit CommunityRegistered(communityIndex, community_, amountAllowed);
    }

    /// @notice Updates a community allocation; it can never go below minted.
    function setCommunityAllowed(uint8 communityIndex, uint256 amountAllowed) external onlyOwner {
        Community storage community = s_communityInfo[communityIndex];
        if (!community.registered) revert CollectionNotAllowed();
        if (amountAllowed < community.minted) revert InvalidAmount();
        s_communityAllowedTotal = s_communityAllowedTotal - community.amountAllowed + amountAllowed;
        community.amountAllowed = amountAllowed;
        _checkCapacity();
    }

    function isWhitelisted(address participant, Phases phase) external view returns (bool) {
        if (phase == Phases.PHASE1) {
            return _isWhitelistedPhase1[participant];
        }

        return false;
    }

    // --------------------------------------------------
    // ARTWORK PREFERENCES
    // --------------------------------------------------

    function setAnimated(uint256 tokenId, bool animated) external {
        if (ownerOf(tokenId) != msg.sender) {
            revert NotTokenOwner();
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
        if (!i_tbaEnabled) revert TbaDisabled();
        // Changing the setting once minting starts would leave the collection
        // with a mix of tokens with and without accounts.
        if (s_totalMinted != 0) revert TbaConfigLocked();

        s_createAccount = enabled;

        emit AutoCreateAccountUpdated(enabled);
    }

    function startNftAccount(uint256 tokenId) external nonReentrant returns (address account) {
        if (!i_tbaEnabled) revert TbaDisabled();
        if (ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        return _createTokenAccount(tokenId);
    }

    function isAccountDeployed(uint256 tokenId) external view returns (bool) {
        if (!i_tbaEnabled) revert TbaDisabled();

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
            revert InvalidConfiguration();
        }

        emit TokenAccountCreated(tokenId, account);
    }

    function accountOf(uint256 tokenId) public view returns (address) {
        if (!i_tbaEnabled) revert TbaDisabled();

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
            revert OwnershipCycle();
        }

        super._beforeTokenTransfer(from, to, firstTokenId, batchSize);
    }

    // --------------------------------------------------
    // COLLECTION SEED & REVEAL
    // --------------------------------------------------

    function commitSeed(bytes32 commitment) external onlyOwner {
        if (s_mintPhase != Phases.CLOSED || s_totalMinted != 0) revert NoMintAllowed();

        if (s_seedCommitment != bytes32(0)) {
            revert SeedAlreadyCommitted();
        }

        if (commitment == bytes32(0)) {
            revert InvalidCommitment();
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

    function scheduleReveal() external nonReentrant {
        if (s_seedCommitment == bytes32(0)) {
            revert SeedNotCommitted();
        }

        if (s_totalMinted != i_maxSupply) {
            revert MintNotCompleted();
        }

        if (s_seedGenerated) {
            revert SeedAlreadyGenerated();
        }

        // If a previous target expired before the seed was generated, allow
        // scheduling again instead of permanently bricking the reveal.
        if (s_targetBlock != 0) {
            if (block.number <= s_targetBlock + historyWindow()) {
                revert RevealAlreadyScheduled();
            }
        }

        s_targetBlock = block.number + REVEAL_DELAY;

        emit RevealScheduled(s_targetBlock);
    }

    function _getTargetBlockHash(uint256 targetBlock) private view returns (bytes32 targetHash) {
        if (block.number <= targetBlock) {
            revert RevealTooEarly();
        }

        uint256 blockAge = block.number - targetBlock;

        if (blockAge > historyWindow()) {
            revert RevealBlockExpired();
        }

        // Standard EVM blockhash.
        if (blockAge <= BLOCKHASH_WINDOW) {
            targetHash = blockhash(targetBlock);
        } else {
            // EIP-2935 historical block hashes.
            (bool success, bytes memory data) = HISTORY_STORAGE.staticcall(abi.encode(targetBlock));

            if (!success || data.length != 32) {
                revert BlockHashUnavailable();
            }

            targetHash = abi.decode(data, (bytes32));
        }

        if (targetHash == bytes32(0)) {
            revert BlockHashUnavailable();
        }
    }

    function generateSeed() external nonReentrant {
        if (s_seedGenerated) {
            revert SeedAlreadyGenerated();
        }

        if (s_targetBlock == 0) {
            revert RevealNotScheduled();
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
            revert SeedNotGenerated();
        }

        if (s_artworkOrder.length != 0) {
            revert ArtworkAlreadyAssigned();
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
