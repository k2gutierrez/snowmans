// SPDX-License-Identifier: MIT
pragma solidity 0.8.39;

import {Test} from "forge-std/Test.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Snowmans} from "../src/Snowmans.sol";
import {ArtworkShuffle} from "../src/libraries/ArtworkShuffle.sol";
import {ISnowmanRenderer} from "../src/interfaces/ISnowmanRenderer.sol";

////////////////////////////////////////////////////////////
// Mocks
////////////////////////////////////////////////////////////

contract MockRenderer is ISnowmanRenderer {
    uint256 public immutable override SUPPLY;
    bytes32 public constant MANIFEST_HASH = keccak256("snowman-manifest");

    constructor(uint256 supply_) {
        SUPPLY = supply_;
    }

    function manifestHash() external pure override returns (bytes32) {
        return MANIFEST_HASH;
    }

    function tokenURI(uint256 tokenId, uint256 artworkId, bool animated)
        external
        pure
        override
        returns (string memory)
    {
        return string.concat(
            "token:",
            Strings.toString(tokenId),
            ":art:",
            Strings.toString(artworkId),
            animated ? ":animated" : ":static"
        );
    }
}

contract MockValidator {
    error TransferBlocked(address from, address to, uint256 tokenId);

    uint16 public tokenType;
    address public blocked;

    function setBlocked(address blocked_) external {
        blocked = blocked_;
    }

    function setTokenTypeOfCollection(address, uint16 tokenType_) external {
        tokenType = tokenType_;
    }

    function validateTransfer(address, address from, address to, uint256 tokenId) external view {
        if (to == blocked) revert TransferBlocked(from, to, tokenId);
    }
}

contract MockAccount {}

contract MockRegistry {
    function _salt(address implementation, bytes32 salt, uint256 chainId, address tokenContract, uint256 tokenId)
        internal
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(implementation, salt, chainId, tokenContract, tokenId));
    }

    function account(address implementation, bytes32 salt, uint256 chainId, address tokenContract, uint256 tokenId)
        public
        view
        returns (address)
    {
        bytes32 s = _salt(implementation, salt, chainId, tokenContract, tokenId);
        bytes memory initCode = type(MockAccount).creationCode;
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"ff", address(this), s, keccak256(initCode))))));
    }

    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address) {
        address account_ = account(implementation, salt, chainId, tokenContract, tokenId);
        if (account_.code.length != 0) return account_;

        bytes32 s = _salt(implementation, salt, chainId, tokenContract, tokenId);
        bytes memory initCode = type(MockAccount).creationCode;
        address deployed;
        assembly ("memory-safe") {
            deployed := create2(0, add(initCode, 0x20), mload(initCode), s)
        }
        require(deployed == account_, "mock registry: create2 mismatch");
        return account_;
    }
}

contract BadRegistry {
    function account(address, bytes32, uint256, address, uint256) external pure returns (address) {
        return address(0xBEEF);
    }

    function createAccount(address, bytes32, uint256, address, uint256) external pure returns (address) {
        return address(0xCAFE);
    }
}

contract NoCodeRegistry {
    function account(address, bytes32, uint256, address, uint256) external pure returns (address) {
        return address(0xBEEF);
    }

    function createAccount(address, bytes32, uint256, address, uint256) external pure returns (address) {
        return address(0xBEEF);
    }
}

contract MockTba {
    uint256 private immutable _chainId;
    address private immutable _tokenContract;
    uint256 private immutable _tokenId;

    constructor(uint256 chainId_, address tokenContract_, uint256 tokenId_) {
        _chainId = chainId_;
        _tokenContract = tokenContract_;
        _tokenId = tokenId_;
    }

    function token() external view returns (uint256, address, uint256) {
        return (_chainId, _tokenContract, _tokenId);
    }
}

contract MockCommunityNFT is ERC721 {
    constructor() ERC721("Mock Community", "MC") {}

    function mint(address to, uint256 tokenId) external {
        _mint(to, tokenId);
    }
}

contract PlainContract {}

contract NoReceiver {}

contract Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract ReentrantMinter {
    Snowmans private immutable _snowmans;

    constructor(Snowmans snowmans_) {
        _snowmans = snowmans_;
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        _snowmans.mintSnowMan(1);
        return IERC721Receiver.onERC721Received.selector;
    }
}

/// @dev Minimal EIP-2935 history storage mock: returns the 32-byte value in slot 0.
contract MockHistory {
    fallback(bytes calldata) external returns (bytes memory) {
        bytes32 stored;
        assembly ("memory-safe") {
            stored := sload(0)
        }
        return abi.encode(stored);
    }
}

////////////////////////////////////////////////////////////
// Tests
////////////////////////////////////////////////////////////

contract SnowmansTest is Test {
    uint256 internal constant SUPPLY = 20;
    string internal constant NAME = "XMAS 26";
    string internal constant SYMBOL = "XMAS26";
    string internal constant SEED_DOMAIN = "SANTADAM_SEED_COMMITMENT_V1";
    string internal constant SEED_GENERATION_DOMAIN = "SANTADAM_FINAL_SEED_V1";
    string internal constant SEED_SECRET = "test-secret";
    bytes32 internal constant SEED_NONCE = bytes32(uint256(0x1234));
    address internal constant HISTORY_STORAGE = 0x0000F90827F1C53a10cb7A02335B175320002935;

    address internal constant TREASURY = address(0x7DEA5);
    address internal constant ROYALTY_RECEIVER = address(0xFEE);
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);

    MockRenderer internal renderer;
    MockValidator internal validator;
    MockRegistry internal mockRegistry;
    MockAccount internal mockImplementation;
    Snowmans internal snowmans;
    MockCommunityNFT internal community;

    function setUp() public {
        renderer = new MockRenderer(SUPPLY);
        validator = new MockValidator();
        mockRegistry = new MockRegistry();
        mockImplementation = new MockAccount();
        snowmans = _deploy(address(0), address(0), false);
        community = new MockCommunityNFT();
        community.mint(BOB, 1);
        community.mint(ALICE, 2);
        community.mint(BOB, 3);
    }

    ////////////////////////////////////////////////////////////
    // Helpers
    ////////////////////////////////////////////////////////////

    function _deploy(address registry_, address implementation_, bool tbaEnabled_) internal returns (Snowmans) {
        return _deployWith(renderer, TREASURY, address(validator), registry_, implementation_, tbaEnabled_);
    }

    function _deployWith(
        MockRenderer renderer_,
        address treasury_,
        address validator_,
        address registry_,
        address implementation_,
        bool tbaEnabled_
    ) internal returns (Snowmans) {
        return new Snowmans(
            NAME,
            SYMBOL,
            SUPPLY,
            address(renderer_),
            treasury_,
            ROYALTY_RECEIVER,
            500,
            validator_,
            registry_,
            implementation_,
            tbaEnabled_
        );
    }

    function _deployTba(bool enabled_) internal returns (Snowmans) {
        return _deploy(
            enabled_ ? address(mockRegistry) : address(0), enabled_ ? address(mockImplementation) : address(0), enabled_
        );
    }

    function _commitment(address collection) internal view returns (bytes32) {
        return keccak256(abi.encode(SEED_DOMAIN, block.chainid, collection, SEED_SECRET, SEED_NONCE));
    }

    function _openPhase1(Snowmans s) internal {
        s.commitSeed(_commitment(address(s)));
    }

    function _toPhase2(Snowmans s) internal {
        _openPhase1(s);
    }

    function _toFinished(Snowmans s) internal {
        _openPhase1(s);
    }

    function _whitelist1(Snowmans s, address who) internal {
        address[] memory wl = new address[](1);
        wl[0] = who;
        s.setWhiteListedAddressesPhase1(wl, true);
    }

    function _registerCommunity(Snowmans s, uint256 cap_) internal returns (uint8) {
        return s.registerCommunity(address(community), cap_);
    }

    function _mintCommunity(Snowmans s, address who, uint8 communityIndex, uint256 tokenId) internal {
        vm.prank(who);
        s.mintCommunity(communityIndex, tokenId);
    }

    function _registerAllowlistCommunity(Snowmans s, string memory name_, uint256 cap_) internal returns (uint8) {
        return s.registerAllowlistCommunity(name_, cap_);
    }

    function _setCommunityAllowlist(Snowmans s, uint8 idx, address who, bool allowed) internal {
        address[] memory wallets = new address[](1);
        wallets[0] = who;
        s.setCommunityAllowlist(idx, wallets, allowed);
    }

    function _mintCommunityAllowlist(Snowmans s, address who, uint8 idx) internal {
        vm.prank(who);
        s.mintCommunityAllowlist(idx);
    }

    function _mint(Snowmans s, address who, uint256 amount) internal {
        vm.prank(who);
        s.mintSnowMan(amount);
    }

    function _sellOut(Snowmans s, address buyer) internal {
        _openPhase1(s);
        s.mintOwner(buyer, s.remainingSupply());
    }

    function _scheduleAndHash(Snowmans s, bytes32 hash) internal returns (uint256 target) {
        s.scheduleReveal();
        target = s.s_targetBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, hash);
    }

    function _reveal(Snowmans s, bytes32 hash) internal {
        _sellOut(s, ALICE);
        _scheduleAndHash(s, hash);
        s.generateSeed();
        s.assignArtwork();
    }

    function _expectedSeed(address collection, uint256 target, bytes32 targetHash) internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                SEED_GENERATION_DOMAIN,
                block.chainid,
                collection,
                renderer.manifestHash(),
                Snowmans(collection).s_seedCommitment(),
                target,
                targetHash
            )
        );
    }

    function _expectOnlyOwner(Snowmans s, bytes memory data) internal {
        vm.prank(ALICE);
        vm.expectRevert("Ownable: caller is not the owner");
        (bool success,) = address(s).call(data);
        require(success, "expected owner revert");
    }

    ////////////////////////////////////////////////////////////
    // Constructor
    ////////////////////////////////////////////////////////////

    function testConstructorConfiguration() public view {
        assertEq(snowmans.name(), NAME);
        assertEq(snowmans.symbol(), SYMBOL);
        assertEq(snowmans.i_maxSupply(), SUPPLY);
        assertEq(address(snowmans.i_renderer()), address(renderer));
        assertEq(snowmans.i_treasury(), TREASURY);
        assertEq(snowmans.owner(), address(this));
        assertFalse(snowmans.i_tbaEnabled());
        assertEq(snowmans.getTransferValidator(), address(validator));
        assertEq(validator.tokenType(), 721);
    }

    function testConstructorRevertsOnZeroSupply() public {
        vm.expectRevert(Snowmans.Snowmans__InvalidAmount.selector);
        new Snowmans(
            NAME,
            SYMBOL,
            0,
            address(renderer),
            TREASURY,
            ROYALTY_RECEIVER,
            500,
            address(validator),
            address(0),
            address(0),
            false
        );
    }

    function testConstructorRevertsOnZeroRenderer() public {
        vm.expectRevert(Snowmans.Snowmans__InvalidConfiguration.selector);
        new Snowmans(
            NAME,
            SYMBOL,
            SUPPLY,
            address(0),
            TREASURY,
            ROYALTY_RECEIVER,
            500,
            address(validator),
            address(0),
            address(0),
            false
        );
    }

    function testConstructorRevertsOnRendererSupplyMismatch() public {
        MockRenderer wrong = new MockRenderer(SUPPLY + 1);
        vm.expectRevert(Snowmans.Snowmans__InvalidConfiguration.selector);
        _deployWith(wrong, TREASURY, address(validator), address(0), address(0), false);
    }

    function testConstructorRevertsOnZeroTreasury() public {
        vm.expectRevert(Snowmans.Snowmans__InvalidConfiguration.selector);
        _deployWith(renderer, address(0), address(validator), address(0), address(0), false);
    }

    function testConstructorRevertsOnZeroRoyaltyReceiver() public {
        vm.expectRevert(Snowmans.Snowmans__InvalidConfiguration.selector);
        new Snowmans(
            NAME,
            SYMBOL,
            SUPPLY,
            address(renderer),
            TREASURY,
            address(0),
            500,
            address(validator),
            address(0),
            address(0),
            false
        );
    }

    function testConstructorRevertsOnRoyaltyAbove10000() public {
        vm.expectRevert("ERC2981: royalty fee will exceed salePrice");
        new Snowmans(
            NAME,
            SYMBOL,
            SUPPLY,
            address(renderer),
            TREASURY,
            ROYALTY_RECEIVER,
            10_001,
            address(validator),
            address(0),
            address(0),
            false
        );
    }

    function testConstructorRevertsOnInvalidValidator() public {
        vm.expectRevert(bytes4(keccak256("CreatorTokenBase__InvalidTransferValidatorContract()")));
        new Snowmans(
            NAME,
            SYMBOL,
            SUPPLY,
            address(renderer),
            TREASURY,
            ROYALTY_RECEIVER,
            500,
            address(0xE0A),
            address(0),
            address(0),
            false
        );
    }

    function testConstructorAllowsZeroValidator() public {
        Snowmans s = new Snowmans(
            NAME,
            SYMBOL,
            SUPPLY,
            address(renderer),
            TREASURY,
            ROYALTY_RECEIVER,
            500,
            address(0),
            address(0),
            address(0),
            false
        );
        assertEq(s.getTransferValidator(), address(0));
    }

    function testConstructorTbaEnabledRequiresRegistry() public {
        vm.expectRevert(Snowmans.Snowmans__InvalidRegistry.selector);
        _deploy(address(0), address(mockImplementation), true);
    }

    function testConstructorTbaEnabledRequiresImplementation() public {
        vm.expectRevert(Snowmans.Snowmans__InvalidImplementation.selector);
        _deploy(address(mockRegistry), address(0), true);
    }

    function testConstructorTbaDisabledIgnoresZeroAddresses() public view {
        assertEq(address(snowmans.i_registry()), address(0));
        assertEq(snowmans.i_accountImplementation(), address(0));
        assertFalse(snowmans.i_tbaEnabled());
    }

    function testSupportsInterface() public view {
        assertTrue(snowmans.supportsInterface(0x01ffc9a7)); // ERC165
        assertTrue(snowmans.supportsInterface(0x80ac58cd)); // ERC721
        assertTrue(snowmans.supportsInterface(0x2a55205a)); // ERC2981
        assertTrue(snowmans.supportsInterface(0x49064906)); // ERC4906
        assertFalse(snowmans.supportsInterface(0xffffffff));
        assertFalse(snowmans.supportsInterface(0x12345678));
    }

    function testRoyaltyInfo() public view {
        (address receiver, uint256 amount) = snowmans.royaltyInfo(1, 10_000);
        assertEq(receiver, ROYALTY_RECEIVER);
        assertEq(amount, 500);
    }

    ////////////////////////////////////////////////////////////
    // Access control
    ////////////////////////////////////////////////////////////

    function testOnlyOwnerFunctions() public {
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.commitSeed, (bytes32(uint256(1)))));
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.mintRemainingToTreasury, (1)));
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.mintOwner, (address(uint160(1)), 1)));
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.setCreateAccountStatus, (true)));
        _expectOnlyOwner(
            snowmans, abi.encodeWithSelector(bytes4(keccak256("setTransferValidator(address)")), address(validator))
        );

        address[] memory wl = new address[](1);
        wl[0] = ALICE;
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.setWhiteListedAddressesPhase1, (wl, true)));
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.registerCommunity, (address(community), 5)));
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.registerAllowlistCommunity, ("Mingles", 5)));
        _expectOnlyOwner(snowmans, abi.encodeCall(Snowmans.setCommunityAllowlist, (0, wl, true)));
    }

    ////////////////////////////////////////////////////////////
    // Phases
    ////////////////////////////////////////////////////////////

    function testWhitelistPhase1() public {
        address[] memory wl = new address[](1);
        wl[0] = ALICE;

        snowmans.setWhiteListedAddressesPhase1(wl, true);

        assertTrue(snowmans.isWhitelisted(ALICE));
        assertFalse(snowmans.isWhitelisted(BOB));

        snowmans.setWhiteListedAddressesPhase1(wl, false);
        assertFalse(snowmans.isWhitelisted(ALICE));
    }

    function testRegisterCommunity() public {
        assertEq(snowmans.s_communityCounter(), 0);
        uint8 idx = _registerCommunity(snowmans, 5);
        assertEq(idx, 0);
        assertEq(snowmans.s_communityCounter(), 1);

        Snowmans.Community memory info = snowmans.communityInfo(idx);
        assertTrue(info.registered);
        assertEq(info.community, address(community));
        assertEq(info.amountAllowed, 5);
        assertEq(info.minted, 0);

        vm.expectRevert(Snowmans.Snowmans__CollectionAlreadyRegistered.selector);
        snowmans.registerCommunity(address(community), 5);

        vm.expectRevert(Snowmans.Snowmans__InvalidAddress.selector);
        snowmans.registerCommunity(address(0), 5);

        vm.expectRevert(Snowmans.Snowmans__InvalidAmount.selector);
        snowmans.registerCommunity(address(0x1234), 0);
    }

    function testRegisterCommunityRespectsCapacity() public {
        _whitelist1(snowmans, ALICE); // reserves 2 of SUPPLY (20)
        vm.expectRevert(Snowmans.Snowmans__MaxSupplyReached.selector);
        _registerCommunity(snowmans, SUPPLY); // 2 + 20 > 20
    }

    function testRegisterAllowlistCommunity() public {
        assertEq(snowmans.s_communityCounter(), 0);
        uint8 idx = _registerAllowlistCommunity(snowmans, "Mingles", 5);

        Snowmans.Community memory info = snowmans.communityInfo(idx);
        assertEq(idx, 0);
        assertEq(snowmans.s_communityCounter(), 1);
        assertTrue(info.registered);
        assertEq(info.community, address(0));
        assertEq(info.amountAllowed, 5);
        assertEq(info.minted, 0);
        assertEq(snowmans.s_communityName(idx), "Mingles");
        assertEq(snowmans.communityRemaining(idx), 5);
        assertEq(snowmans.s_communityAllowedTotal(), 5);

        vm.expectRevert(Snowmans.Snowmans__InvalidName.selector);
        snowmans.registerAllowlistCommunity("", 5);
        vm.expectRevert(Snowmans.Snowmans__InvalidAmount.selector);
        snowmans.registerAllowlistCommunity("Gs on Ape", 0);

        _whitelist1(snowmans, ALICE); // reserves 2 of SUPPLY (20); current allowlist cap is 5
        vm.expectRevert(Snowmans.Snowmans__MaxSupplyReached.selector);
        snowmans.registerAllowlistCommunity("Gs on Ape", 14); // 5 + 2 + 14 > 20
    }

    function testSetCommunityAllowlist() public {
        uint8 idx = _registerAllowlistCommunity(snowmans, "Mingles", 5);
        address[] memory wallets = new address[](2);
        wallets[0] = ALICE;
        wallets[1] = BOB;
        snowmans.setCommunityAllowlist(idx, wallets, true);
        assertTrue(snowmans.s_communityAllowlisted(idx, ALICE));
        assertTrue(snowmans.s_communityAllowlisted(idx, BOB));
        _setCommunityAllowlist(snowmans, idx, ALICE, false);
        assertFalse(snowmans.s_communityAllowlisted(idx, ALICE));

        address[] memory none = new address[](0);
        vm.expectRevert(Snowmans.Snowmans__NoAddressesToRegister.selector);
        snowmans.setCommunityAllowlist(idx, none, true);
        address[] memory tooMany = new address[](101);
        vm.expectRevert(Snowmans.Snowmans__InvalidAmountOfAddresses.selector);
        snowmans.setCommunityAllowlist(idx, tooMany, true);
        address[] memory zero = new address[](1);
        vm.expectRevert(Snowmans.Snowmans__InvalidAddress.selector);
        snowmans.setCommunityAllowlist(idx, zero, true);

        uint8 nftIdx = _registerCommunity(snowmans, 5);
        vm.expectRevert(Snowmans.Snowmans__CollectionNotAllowed.selector);
        snowmans.setCommunityAllowlist(nftIdx, wallets, true);
    }

    function testMintAllowlistCommunity() public {
        _openPhase1(snowmans);
        uint8 idx = _registerAllowlistCommunity(snowmans, "Mingles", 5);
        _setCommunityAllowlist(snowmans, idx, ALICE, true);

        vm.expectEmit(true, false, false, true, address(snowmans));
        emit Snowmans.Claimed(ALICE, 1);
        _mintCommunityAllowlist(snowmans, ALICE, idx);

        assertEq(snowmans.ownerOf(1), ALICE);
        assertTrue(snowmans.s_hasClaimedWalletCollection(ALICE));
        assertEq(snowmans.s_totalMinted(), 1);
        assertEq(snowmans.communityInfo(idx).minted, 1);
        assertEq(snowmans.s_communityMintedTotal(), 1);
        assertEq(snowmans.s_communityAllowedTotal(), 5);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__AlreadyClaimed.selector);
        snowmans.mintCommunityAllowlist(idx);

        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__NotAllowlisted.selector);
        snowmans.mintCommunityAllowlist(idx);
    }

    function testAllowlistCommunityCapEnforced() public {
        _openPhase1(snowmans);
        uint8 idx = _registerAllowlistCommunity(snowmans, "Gs on Ape", 1);
        address[] memory wallets = new address[](2);
        wallets[0] = ALICE;
        wallets[1] = BOB;
        snowmans.setCommunityAllowlist(idx, wallets, true);
        _mintCommunityAllowlist(snowmans, ALICE, idx);

        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__CommunityCapReached.selector);
        snowmans.mintCommunityAllowlist(idx);
    }

    function testAllowlistAndNftCommunityShareGlobalClaim() public {
        _openPhase1(snowmans);
        uint8 allowIdx = _registerAllowlistCommunity(snowmans, "Mingles", 5);
        uint8 nftIdx = _registerCommunity(snowmans, 5);
        address[] memory wallets = new address[](2);
        wallets[0] = ALICE;
        wallets[1] = BOB;
        snowmans.setCommunityAllowlist(allowIdx, wallets, true);

        _mintCommunity(snowmans, BOB, nftIdx, 1);
        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__AlreadyClaimed.selector);
        snowmans.mintCommunityAllowlist(allowIdx);

        _mintCommunityAllowlist(snowmans, ALICE, allowIdx);
        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__AlreadyClaimed.selector);
        snowmans.mintCommunity(nftIdx, 2);
    }

    function testAllowlistAndNftCommunityTypesAreSeparate() public {
        _openPhase1(snowmans);
        uint8 allowIdx = _registerAllowlistCommunity(snowmans, "Mingles", 5);
        uint8 nftIdx = _registerCommunity(snowmans, 5);

        vm.expectRevert(Snowmans.Snowmans__CollectionNotAllowed.selector);
        snowmans.mintCommunity(allowIdx, 1);
        vm.expectRevert(Snowmans.Snowmans__CollectionNotAllowed.selector);
        snowmans.mintCommunityAllowlist(nftIdx);
    }

    function testWhitelistRejectsEmptyArray() public {
        address[] memory wl = new address[](0);
        vm.expectRevert(Snowmans.Snowmans__NoAddressesToRegister.selector);
        snowmans.setWhiteListedAddressesPhase1(wl, true);
    }

    function testWhitelistRejectsTooManyAddresses() public {
        address[] memory wl = new address[](101);
        for (uint256 i; i < 101; ++i) wl[i] = address(uint160(i + 1));

        vm.expectRevert(Snowmans.Snowmans__InvalidAmountOfAddresses.selector);
        snowmans.setWhiteListedAddressesPhase1(wl, true);
    }

    function testWhitelistRejectsZeroAddress() public {
        address[] memory wl = new address[](1);
        wl[0] = address(0);

        vm.expectRevert(Snowmans.Snowmans__InvalidAddress.selector);
        snowmans.setWhiteListedAddressesPhase1(wl, true);
    }

    function testMintBeforeSeedCommitmentReverts() public {
        _whitelist1(snowmans, ALICE);
        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__SeedNotCommitted.selector);
        snowmans.mintSnowMan(1);

        uint8 idx = _registerCommunity(snowmans, 5);
        uint8 allowIdx = _registerAllowlistCommunity(snowmans, "Mingles", 5);
        _setCommunityAllowlist(snowmans, allowIdx, ALICE, true);
        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__SeedNotCommitted.selector);
        snowmans.mintCommunityAllowlist(allowIdx);

        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__SeedNotCommitted.selector);
        snowmans.mintCommunity(idx, 1);
    }

    function testMintAmountTwoAtOnceAllowed() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 2);

        assertEq(snowmans.balanceOf(ALICE), 2);
        assertEq(snowmans.s_hasClaimedPhase1(ALICE), 2);
        assertEq(snowmans.s_thankAdamReserved(), 0);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__AlreadyClaimed.selector);
        snowmans.mintSnowMan(1);
    }

    function testMintPhase1NotWhitelisted() public {
        _openPhase1(snowmans);
        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__NotWhiteListed.selector);
        snowmans.mintSnowMan(1);
    }

    function testMintPhase1AmountZero() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__InvalidAmount.selector);
        snowmans.mintSnowMan(0);

        assertEq(snowmans.s_hasClaimedPhase1(ALICE), 0);
        assertEq(snowmans.s_totalMinted(), 0);
    }

    function testMintPhase1Success() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);

        vm.expectEmit(true, false, false, true, address(snowmans));
        emit Snowmans.Claimed(ALICE, 1);
        _mint(snowmans, ALICE, 1);

        assertEq(snowmans.ownerOf(1), ALICE);
        assertEq(snowmans.balanceOf(ALICE), 1);
        assertEq(snowmans.s_totalMinted(), 1);
        assertEq(snowmans.s_hasClaimedPhase1(ALICE), 1);
        assertEq(snowmans.s_thankAdamReserved(), 1);
        assertEq(snowmans.remainingSupply(), SUPPLY - 1);
    }

    function testMintPhase1TwoMintsThenReverts() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);
        _mint(snowmans, ALICE, 1);

        assertEq(snowmans.balanceOf(ALICE), 2);
        assertEq(snowmans.s_hasClaimedPhase1(ALICE), 2);
        assertEq(snowmans.s_thankAdamReserved(), 0);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__AlreadyClaimed.selector);
        snowmans.mintSnowMan(1);
    }

    function testOwnerMintAboveSupplyReverts() public {
        vm.expectRevert(Snowmans.Snowmans__MaxSupplyReached.selector);
        snowmans.mintOwner(ALICE, SUPPLY + 1);
    }

    function testMintSequentialTokenIds() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);
        _mint(snowmans, ALICE, 1);

        assertEq(snowmans.ownerOf(1), ALICE);
        assertEq(snowmans.ownerOf(2), ALICE);
        assertEq(snowmans.s_totalMinted(), 2);
    }

    function testMintCommunity() public {
        _toPhase2(snowmans);
        uint8 idx = _registerCommunity(snowmans, 5);

        vm.expectEmit(true, false, false, true, address(snowmans));
        emit Snowmans.Claimed(BOB, 1);
        _mintCommunity(snowmans, BOB, idx, 1);

        assertEq(snowmans.ownerOf(1), BOB);
        assertTrue(snowmans.s_hasClaimedPhase2(address(community), 1));
        assertTrue(snowmans.s_hasClaimedWalletCollection(BOB));
        assertEq(snowmans.communityInfo(idx).minted, 1);
        assertEq(snowmans.communityRemaining(idx), 4);
    }

    function testMintCommunityRequiresTokenOwnership() public {
        _toPhase2(snowmans);
        uint8 idx = _registerCommunity(snowmans, 5);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__NotEligibleForCollection.selector);
        snowmans.mintCommunity(idx, 1); // token 1 belongs to BOB
    }

    function testMintCommunityUnregisteredCollectionReverts() public {
        _toPhase2(snowmans);
        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__CollectionNotAllowed.selector);
        snowmans.mintCommunity(0, 1);
    }

    function testMintCommunityTwiceReverts() public {
        _toPhase2(snowmans);
        uint8 idx = _registerCommunity(snowmans, 5);
        _mintCommunity(snowmans, BOB, idx, 1);

        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__AlreadyClaimed.selector);
        snowmans.mintCommunity(idx, 3); // BOB also owns token 3
    }

    function testUsedCommunityTokenCannotBeReusedByAnotherWallet() public {
        _openPhase1(snowmans);
        uint8 idx = _registerCommunity(snowmans, 5);
        _mintCommunity(snowmans, BOB, idx, 1);

        address carol = address(0xCA401);
        vm.prank(BOB);
        community.transferFrom(BOB, carol, 1);
        assertEq(community.ownerOf(1), carol);

        vm.prank(carol);
        vm.expectRevert(
            abi.encodeWithSelector(Snowmans.Snowmans__TokenIdAlreadyClaimed.selector, address(community), 1)
        );
        snowmans.mintCommunity(idx, 1);
    }

    function testOtherValidCommunityTokenStillWorks() public {
        _openPhase1(snowmans);
        uint8 idx = _registerCommunity(snowmans, 5);

        _mintCommunity(snowmans, BOB, idx, 1);
        _mintCommunity(snowmans, ALICE, idx, 2);

        assertEq(snowmans.s_totalMinted(), 2);
        assertEq(snowmans.communityInfo(idx).minted, 2);
        assertTrue(snowmans.s_hasClaimedPhase2(address(community), 1));
        assertTrue(snowmans.s_hasClaimedPhase2(address(community), 2));
        assertTrue(snowmans.s_hasClaimedWalletCollection(BOB));
        assertTrue(snowmans.s_hasClaimedWalletCollection(ALICE));
    }

    function testMintCommunityCapEnforced() public {
        _toPhase2(snowmans);
        uint8 idx = _registerCommunity(snowmans, 1);
        _mintCommunity(snowmans, BOB, idx, 1);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__CommunityCapReached.selector);
        snowmans.mintCommunity(idx, 2);
    }

    function testDoubleEligibleCanMintThreeTotal() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);
        _mint(snowmans, ALICE, 1);

        uint8 idx = _registerCommunity(snowmans, 5);
        _mintCommunity(snowmans, ALICE, idx, 2);

        assertEq(snowmans.balanceOf(ALICE), 3);
        assertEq(snowmans.s_totalMinted(), 3);
        assertTrue(snowmans.s_hasClaimedPhase2(address(community), 2));
        assertTrue(snowmans.s_hasClaimedWalletCollection(ALICE));
    }

    function testCommunityMintCannotConsumeThankAdamReserve() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE); // reserves 2
        uint8 idx = _registerCommunity(snowmans, 18);

        _mintCommunity(snowmans, BOB, idx, 1);
        snowmans.mintOwner(address(0xABC), 17); // uses the remaining unreserved capacity
        assertEq(snowmans.remainingSupply(), 2);
        assertEq(snowmans.s_thankAdamReserved(), 2);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__MaxSupplyReached.selector);
        snowmans.mintCommunity(idx, 2);
    }

    function testFuzzMintAmount(uint8 amount) public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);

        uint256 mintAmount = bound(uint256(amount), 0, 2);
        if (mintAmount == 0) {
            vm.prank(ALICE);
            vm.expectRevert(Snowmans.Snowmans__InvalidAmount.selector);
            snowmans.mintSnowMan(0);
            return;
        }
        _mint(snowmans, ALICE, 1);
        if (mintAmount == 1) return;
        _mint(snowmans, ALICE, 1);
        assertEq(snowmans.balanceOf(ALICE), 2);
    }

    function testMintToNonReceiverContractReverts() public {
        NoReceiver receiver = new NoReceiver();
        _openPhase1(snowmans);
        _whitelist1(snowmans, address(receiver));

        vm.prank(address(receiver));
        vm.expectRevert("ERC721: transfer to non ERC721Receiver implementer");
        snowmans.mintSnowMan(1);
    }

    function testMintToReceiverContractSucceeds() public {
        Receiver receiver = new Receiver();
        _openPhase1(snowmans);
        _whitelist1(snowmans, address(receiver));

        vm.prank(address(receiver));
        snowmans.mintSnowMan(1);

        assertEq(snowmans.ownerOf(1), address(receiver));
    }

    function testMintReentrancyReverts() public {
        ReentrantMinter reentrant = new ReentrantMinter(snowmans);
        _openPhase1(snowmans);
        _whitelist1(snowmans, address(reentrant));

        vm.prank(address(reentrant));
        vm.expectRevert("ReentrancyGuard: reentrant call");
        snowmans.mintSnowMan(1);
    }

    ////////////////////////////////////////////////////////////
    // Treasury
    ////////////////////////////////////////////////////////////

    function testTreasuryMintAmountZero() public {
        _toFinished(snowmans);
        vm.expectRevert(Snowmans.Snowmans__InvalidAmount.selector);
        snowmans.mintRemainingToTreasury(0);
    }

    function testTreasuryMintAboveRemaining() public {
        _toFinished(snowmans);
        vm.expectRevert(Snowmans.Snowmans__MaxSupplyReached.selector);
        snowmans.mintRemainingToTreasury(SUPPLY + 1);
    }

    function testTreasuryMintToEoa() public {
        _toFinished(snowmans);

        vm.expectEmit(false, false, false, true, address(snowmans));
        emit Snowmans.TreasuryMinted(SUPPLY);
        snowmans.mintRemainingToTreasury(SUPPLY);

        assertEq(snowmans.ownerOf(1), TREASURY);
        assertEq(snowmans.ownerOf(SUPPLY), TREASURY);
        assertEq(snowmans.s_totalMinted(), SUPPLY);
        assertEq(snowmans.balanceOf(TREASURY), SUPPLY);
    }

    function testTreasuryMintPartialAfterSale() public {
        _openPhase1(snowmans);
        snowmans.mintOwner(ALICE, 5);

        snowmans.mintRemainingToTreasury(SUPPLY - 5);

        assertEq(snowmans.s_totalMinted(), SUPPLY);
        assertEq(snowmans.balanceOf(ALICE), 5);
        assertEq(snowmans.balanceOf(TREASURY), SUPPLY - 5);
        assertEq(snowmans.ownerOf(SUPPLY), TREASURY);
    }

    function testTreasuryMintToContractWithoutReceiverSucceeds() public {
        NoReceiver treasury = new NoReceiver();
        Snowmans s = _deployWith(renderer, address(treasury), address(validator), address(0), address(0), false);
        _toFinished(s);
        s.mintRemainingToTreasury(1);

        assertEq(s.ownerOf(1), address(treasury));
    }

    function testTreasuryMintDoesNotCreateAccounts() public {
        Snowmans s = _deployTba(true);
        s.setCreateAccountStatus(true);
        _toFinished(s);
        s.mintRemainingToTreasury(1);

        assertFalse(s.isAccountDeployed(1));
    }

    ////////////////////////////////////////////////////////////
    // Seed commitment
    ////////////////////////////////////////////////////////////

    function testCommitSeed() public {
        bytes32 commitment = _commitment(address(snowmans));

        vm.expectEmit(true, false, false, true, address(snowmans));
        emit Snowmans.SeedCommitted(commitment);
        snowmans.commitSeed(commitment);

        assertEq(snowmans.s_seedCommitment(), commitment);
    }

    function testCommitSeedZeroReverts() public {
        vm.expectRevert(Snowmans.Snowmans__InvalidCommitment.selector);
        snowmans.commitSeed(bytes32(0));
    }

    function testCommitSeedTwiceReverts() public {
        snowmans.commitSeed(_commitment(address(snowmans)));
        vm.expectRevert(Snowmans.Snowmans__SeedAlreadyCommitted.selector);
        snowmans.commitSeed(_commitment(address(snowmans)));
    }

    function testCommitSeedAfterMintReverts() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        vm.expectRevert(Snowmans.Snowmans__NoMintAllowed.selector);
        snowmans.commitSeed(_commitment(address(snowmans)));
    }

    function testVerifySeedSecret() public {
        assertFalse(snowmans.verifySeedSecret(SEED_SECRET, SEED_NONCE));

        _openPhase1(snowmans);

        assertTrue(snowmans.verifySeedSecret(SEED_SECRET, SEED_NONCE));
        assertFalse(snowmans.verifySeedSecret("wrong", SEED_NONCE));
        assertFalse(snowmans.verifySeedSecret(SEED_SECRET, bytes32(0)));
    }

    function testVerifySeedSecretIsChainBound() public {
        uint256 original = block.chainid;
        vm.chainId(original + 1);
        _openPhase1(snowmans);
        assertTrue(snowmans.verifySeedSecret(SEED_SECRET, SEED_NONCE));

        vm.chainId(original + 2);
        assertFalse(snowmans.verifySeedSecret(SEED_SECRET, SEED_NONCE));
    }

    ////////////////////////////////////////////////////////////
    // Reveal scheduling
    ////////////////////////////////////////////////////////////

    function testScheduleRevealRequiresCommitment() public {
        vm.expectRevert(Snowmans.Snowmans__SeedNotCommitted.selector);
        snowmans.scheduleReveal();
    }

    function testScheduleRevealAllowedBeforeSoldOut() public {
        _openPhase1(snowmans);
        uint256 expectedTarget = block.number + snowmans.REVEAL_DELAY();
        snowmans.scheduleReveal();
        assertEq(snowmans.s_targetBlock(), expectedTarget);
    }

    function testScheduleRevealIsOwnerOnly() public {
        vm.prank(ALICE);
        vm.expectRevert("Ownable: caller is not the owner");
        snowmans.scheduleReveal();
    }

    function testRevealBeforeMintMakesEveryNextTokenArtAvailable() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, keccak256("direct-reveal"));
        snowmans.generateSeed();
        snowmans.assignArtwork();
        assertTrue(snowmans.isRevealed());
        assertEq(snowmans.s_totalMinted(), 0);

        _mint(snowmans, ALICE, 1);
        assertGt(snowmans.artworkIdOf(1), 0);
        _mint(snowmans, ALICE, 1);
        assertGt(snowmans.artworkIdOf(2), 0);
    }

    function testMintDrawsArtworkWithPerMintRandomness() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, keccak256("per-mint-randomness"));
        snowmans.generateSeed();
        snowmans.assignArtwork();

        bytes32 collectionSeed = snowmans.s_collectionSeed();
        bytes memory initialOrder = ArtworkShuffle.generate(SUPPLY, collectionSeed);

        vm.prevrandao(bytes32(uint256(777)));
        vm.warp(1_700_000_000);
        _mint(snowmans, ALICE, 1);

        uint256 pick = uint256(
            keccak256(abi.encodePacked(block.prevrandao, block.timestamp, ALICE, uint256(1), collectionSeed))
        ) % SUPPLY;
        uint256 expected = (uint256(uint8(initialOrder[pick * 2])) << 8)
            | uint256(uint8(initialOrder[pick * 2 + 1]));
        assertEq(snowmans.artworkIdOf(1), expected);

        // Later random swaps only touch unassigned positions; token #1 stays.
        uint256 firstArtwork = snowmans.artworkIdOf(1);
        vm.prevrandao(bytes32(uint256(999)));
        _mint(snowmans, ALICE, 1);
        assertEq(snowmans.artworkIdOf(1), firstArtwork);
        assertGt(snowmans.artworkIdOf(2), 0);
    }

    function testRandomizedMintsPreserveArtworkPermutation() public {
        _openPhase1(snowmans);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, keccak256("randomness-permutation"));
        snowmans.generateSeed();
        snowmans.assignArtwork();

        snowmans.mintOwner(ALICE, SUPPLY);

        bool[] memory seen = new bool[](SUPPLY + 1);
        for (uint256 tokenId = 1; tokenId <= SUPPLY; ++tokenId) {
            uint256 artworkId = snowmans.artworkIdOf(tokenId);
            assertGe(artworkId, 1);
            assertLe(artworkId, SUPPLY);
            assertFalse(seen[artworkId]);
            seen[artworkId] = true;
        }
        for (uint256 artworkId = 1; artworkId <= SUPPLY; ++artworkId) {
            assertTrue(seen[artworkId]);
        }
    }

    function testScheduleReveal() public {
        _sellOut(snowmans, ALICE);
        uint256 expectedTarget = block.number + snowmans.REVEAL_DELAY();

        vm.expectEmit(true, false, false, true, address(snowmans));
        emit Snowmans.RevealScheduled(expectedTarget);
        snowmans.scheduleReveal();

        assertEq(snowmans.s_targetBlock(), expectedTarget);
    }

    function testScheduleRevealTwiceReverts() public {
        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();

        vm.expectRevert(Snowmans.Snowmans__RevealAlreadyScheduled.selector);
        snowmans.scheduleReveal();
    }

    function testScheduleRevealAfterExpiry() public {
        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 firstTarget = snowmans.s_targetBlock();

        // No EIP-2935 in the local test: 256-block window.
        vm.roll(firstTarget + 257);

        snowmans.scheduleReveal();
        uint256 secondTarget = snowmans.s_targetBlock();
        assertTrue(secondTarget != firstTarget);
        assertEq(secondTarget, block.number + snowmans.REVEAL_DELAY());
    }

    function testScheduleRevealAfterSeedReverts() public {
        _reveal(snowmans, keccak256("hash"));

        vm.expectRevert(Snowmans.Snowmans__SeedAlreadyGenerated.selector);
        snowmans.scheduleReveal();
    }

    ////////////////////////////////////////////////////////////
    // Seed generation
    ////////////////////////////////////////////////////////////

    function testGenerateSeedWithoutTargetReverts() public {
        _sellOut(snowmans, ALICE);
        vm.expectRevert(Snowmans.Snowmans__RevealNotScheduled.selector);
        snowmans.generateSeed();
    }

    function testGenerateSeedTooEarlyReverts() public {
        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();

        vm.expectRevert(Snowmans.Snowmans__RevealTooEarly.selector);
        snowmans.generateSeed();
    }

    function testGenerateSeedExpiredReverts() public {
        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();

        vm.roll(target + 257);

        vm.expectRevert(Snowmans.Snowmans__RevealBlockExpired.selector);
        snowmans.generateSeed();
    }

    function testGenerateSeedWithBlockhash() public {
        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        bytes32 targetHash = keccak256("block-hash");

        vm.roll(target + 1);
        vm.setBlockhash(target, targetHash);

        vm.expectEmit(true, true, false, true, address(snowmans));
        emit Snowmans.CollectionSeedGenerated(_expectedSeed(address(snowmans), target, targetHash), target, targetHash);
        snowmans.generateSeed();

        assertTrue(snowmans.s_seedGenerated());
        assertEq(snowmans.s_collectionSeed(), _expectedSeed(address(snowmans), target, targetHash));
    }

    function testGenerateSeedWithZeroBlockhashReverts() public {
        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();

        vm.roll(target + 1);
        vm.setBlockhash(target, bytes32(0));

        vm.expectRevert(Snowmans.Snowmans__BlockHashUnavailable.selector);
        snowmans.generateSeed();
    }

    function testHistoryWindowWithoutEip2935() public view {
        assertEq(snowmans.historyWindow(), 256);
    }

    function testHistoryWindowWithEip2935() public {
        vm.etch(HISTORY_STORAGE, address(new MockHistory()).code);
        assertEq(snowmans.historyWindow(), 8191);
    }

    function testGenerateSeedWithEip2935() public {
        vm.etch(HISTORY_STORAGE, address(new MockHistory()).code);
        bytes32 targetHash = keccak256("history-hash");
        vm.store(HISTORY_STORAGE, bytes32(0), targetHash);

        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 300);

        snowmans.generateSeed();

        assertEq(snowmans.s_collectionSeed(), _expectedSeed(address(snowmans), target, targetHash));
    }

    function testGenerateSeedWithEmptyHistoryReverts() public {
        vm.etch(HISTORY_STORAGE, hex"00");

        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 300);

        vm.expectRevert(Snowmans.Snowmans__BlockHashUnavailable.selector);
        snowmans.generateSeed();
    }

    function testGenerateSeedWithZeroHistoryReverts() public {
        vm.etch(HISTORY_STORAGE, address(new MockHistory()).code);
        vm.store(HISTORY_STORAGE, bytes32(0), bytes32(0));

        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 300);

        vm.expectRevert(Snowmans.Snowmans__BlockHashUnavailable.selector);
        snowmans.generateSeed();
    }

    function testGenerateSeedTwiceReverts() public {
        _reveal(snowmans, keccak256("hash"));

        vm.expectRevert(Snowmans.Snowmans__SeedAlreadyGenerated.selector);
        snowmans.generateSeed();
    }

    ////////////////////////////////////////////////////////////
    // Artwork
    ////////////////////////////////////////////////////////////

    function testAssignArtworkBeforeSeedReverts() public {
        _sellOut(snowmans, ALICE);
        vm.expectRevert(Snowmans.Snowmans__SeedNotGenerated.selector);
        snowmans.assignArtwork();
    }

    function testAssignArtwork() public {
        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, keccak256("hash"));
        snowmans.generateSeed();

        assertFalse(snowmans.isRevealed());

        vm.expectEmit(true, false, false, false, address(snowmans));
        emit Snowmans.ArtworkAssigned(snowmans.s_collectionSeed(), bytes32(0));

        vm.expectEmit(false, false, false, true, address(snowmans));
        emit Snowmans.BatchMetadataUpdate(1, SUPPLY);

        snowmans.assignArtwork();

        assertTrue(snowmans.isRevealed());
        assertGt(snowmans.artworkIdOf(1), 0);
    }

    function testAssignArtworkTwiceReverts() public {
        _reveal(snowmans, keccak256("hash"));

        vm.expectRevert(Snowmans.Snowmans__ArtworkAlreadyAssigned.selector);
        snowmans.assignArtwork();
    }

    function testArtworkIdBeforeRevealIsZero() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        assertEq(snowmans.artworkIdOf(1), 0);
    }

    function testArtworkIdOfUnmintedReverts() public {
        vm.expectRevert("ERC721: invalid token ID");
        snowmans.artworkIdOf(1);
    }

    function testArtworkIdsAreAPermutation() public {
        _reveal(snowmans, keccak256("hash"));

        bool[] memory seen = new bool[](SUPPLY + 1);
        for (uint256 tokenId = 1; tokenId <= SUPPLY; ++tokenId) {
            uint256 artworkId = snowmans.artworkIdOf(tokenId);
            assertGe(artworkId, 1);
            assertLe(artworkId, SUPPLY);
            assertFalse(seen[artworkId]);
            seen[artworkId] = true;
        }

        for (uint256 artworkId = 1; artworkId <= SUPPLY; ++artworkId) {
            assertTrue(seen[artworkId]);
        }
    }

    function testTokenUriAfterReveal() public {
        _reveal(snowmans, keccak256("hash"));
        uint256 artworkId = snowmans.artworkIdOf(1);

        assertEq(snowmans.tokenURI(1), string.concat("token:1:art:", Strings.toString(artworkId), ":animated"));
    }

    function testTokenUriUnrevealed() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        assertEq(snowmans.tokenURI(1), "token:1:art:0:animated");

        vm.prank(ALICE);
        snowmans.setAnimated(1, false);
        assertEq(snowmans.tokenURI(1), "token:1:art:0:static");
    }

    function testTokenUriUnmintedReverts() public {
        vm.expectRevert("ERC721: invalid token ID");
        snowmans.tokenURI(1);
    }

    ////////////////////////////////////////////////////////////
    // Artwork preference
    ////////////////////////////////////////////////////////////

    function testSetAnimated() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        assertTrue(snowmans.isAnimated(1));

        vm.expectEmit(true, false, false, true, address(snowmans));
        emit Snowmans.ArtworkModeUpdated(1, false);
        vm.expectEmit(false, false, false, true, address(snowmans));
        emit Snowmans.MetadataUpdate(1);
        vm.prank(ALICE);
        snowmans.setAnimated(1, false);

        assertFalse(snowmans.isAnimated(1));

        vm.recordLogs();
        vm.prank(ALICE);
        snowmans.setAnimated(1, false);
        assertEq(vm.getRecordedLogs().length, 0);
    }

    function testSetAnimatedNotTokenOwnerReverts() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__NotTokenOwner.selector);
        snowmans.setAnimated(1, false);
    }

    function testSetAnimatedUnmintedReverts() public {
        vm.expectRevert("ERC721: invalid token ID");
        snowmans.setAnimated(1, false);
    }

    function testIsAnimatedUnmintedReverts() public {
        vm.expectRevert("ERC721: invalid token ID");
        snowmans.isAnimated(1);
    }

    ////////////////////////////////////////////////////////////
    // ERC721C validator integration
    ////////////////////////////////////////////////////////////

    function testValidatorBlocksTransfer() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        validator.setBlocked(BOB);

        vm.prank(ALICE);
        vm.expectRevert(abi.encodeWithSelector(MockValidator.TransferBlocked.selector, ALICE, BOB, 1));
        snowmans.transferFrom(ALICE, BOB, 1);
    }

    function testSetTransferValidatorRejectsEoa() public {
        vm.expectRevert(bytes4(keccak256("CreatorTokenBase__InvalidTransferValidatorContract()")));
        snowmans.setTransferValidator(address(0xE0A));
    }

    function testSetTransferValidatorToZeroDisablesChecks() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        validator.setBlocked(BOB);
        snowmans.setTransferValidator(address(0));
        assertEq(snowmans.getTransferValidator(), address(0));

        vm.prank(ALICE);
        snowmans.transferFrom(ALICE, BOB, 1);
        assertEq(snowmans.ownerOf(1), BOB);
    }

    ////////////////////////////////////////////////////////////
    // ERC-6551 mode: disabled
    ////////////////////////////////////////////////////////////

    function testTbaDisabledAccountFunctionsRevert() public {
        assertFalse(snowmans.i_tbaEnabled());

        vm.expectRevert(Snowmans.Snowmans__TbaDisabled.selector);
        snowmans.accountOf(1);

        vm.expectRevert(Snowmans.Snowmans__TbaDisabled.selector);
        snowmans.isAccountDeployed(1);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__TbaDisabled.selector);
        snowmans.startNftAccount(1);

        vm.expectRevert(Snowmans.Snowmans__TbaDisabled.selector);
        snowmans.setCreateAccountStatus(true);
    }

    function testTbaDisabledNeverCreatesAccounts() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        assertFalse(snowmans.s_createAccount());
        assertEq(address(snowmans.i_registry()), address(0));
    }

    ////////////////////////////////////////////////////////////
    // ERC-6551 mode: enabled
    ////////////////////////////////////////////////////////////

    function testTbaEnabledAccountOfIsDeterministic() public {
        Snowmans s = _deployTba(true);
        assertTrue(s.i_tbaEnabled());

        _openPhase1(s);
        _whitelist1(s, ALICE);
        _mint(s, ALICE, 1);

        address expected = mockRegistry.account(address(mockImplementation), bytes32(0), block.chainid, address(s), 1);

        assertEq(s.accountOf(1), expected);
        assertFalse(s.isAccountDeployed(1));
    }

    function testTbaEnabledStartNftAccount() public {
        Snowmans s = _deployTba(true);
        _openPhase1(s);
        _whitelist1(s, ALICE);
        _mint(s, ALICE, 1);

        address expected = s.accountOf(1);

        vm.prank(BOB);
        vm.expectRevert(Snowmans.Snowmans__NotTokenOwner.selector);
        s.startNftAccount(1);

        vm.expectEmit(true, true, false, false, address(s));
        emit Snowmans.TokenAccountCreated(1, expected);
        vm.prank(ALICE);
        address account_ = s.startNftAccount(1);

        assertEq(account_, expected);
        assertTrue(s.isAccountDeployed(1));

        vm.prank(ALICE);
        assertEq(s.startNftAccount(1), expected);
    }

    function testTbaEnabledAutoCreateOnMint() public {
        Snowmans s = _deployTba(true);
        s.setCreateAccountStatus(true);
        _openPhase1(s);
        _whitelist1(s, ALICE);

        address expected = s.accountOf(1);
        vm.expectEmit(true, true, false, false, address(s));
        emit Snowmans.TokenAccountCreated(1, expected);
        _mint(s, ALICE, 1);

        assertTrue(s.s_createAccount());
        assertTrue(s.isAccountDeployed(1));
        assertEq(s.accountOf(1), expected);
    }

    function testTbaEnabledConfigIsLockedAfterMint() public {
        Snowmans s = _deployTba(true);
        _openPhase1(s);
        _whitelist1(s, ALICE);
        _mint(s, ALICE, 1);

        vm.expectRevert(Snowmans.Snowmans__TbaConfigLocked.selector);
        s.setCreateAccountStatus(true);
    }

    function testTbaEnabledSetCreateAccountStatusOnlyOwner() public {
        Snowmans s = _deployTba(true);

        vm.prank(ALICE);
        vm.expectRevert("Ownable: caller is not the owner");
        s.setCreateAccountStatus(true);
    }

    function testTbaEnabledBadRegistryReverts() public {
        Snowmans s = _deploy(address(new BadRegistry()), address(mockImplementation), true);
        _openPhase1(s);
        _whitelist1(s, ALICE);
        _mint(s, ALICE, 1);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__InvalidConfiguration.selector);
        s.startNftAccount(1);
    }

    function testTbaEnabledRegistryWithoutCodeReverts() public {
        Snowmans s = _deploy(address(new NoCodeRegistry()), address(mockImplementation), true);
        _openPhase1(s);
        _whitelist1(s, ALICE);
        _mint(s, ALICE, 1);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__InvalidConfiguration.selector);
        s.startNftAccount(1);
    }

    ////////////////////////////////////////////////////////////
    // ERC-6551 ownership cycle guard (always active)
    ////////////////////////////////////////////////////////////

    function testOwnershipCycleBlocksOwnAccount() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        MockTba account_ = new MockTba(block.chainid, address(snowmans), 1);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__OwnershipCycle.selector);
        snowmans.transferFrom(ALICE, address(account_), 1);
    }

    function testOwnershipCycleBlocksCrossCycle() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);
        _mint(snowmans, ALICE, 1);

        MockTba account1 = new MockTba(block.chainid, address(snowmans), 1);
        MockTba account2 = new MockTba(block.chainid, address(snowmans), 2);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__OwnershipCycle.selector);
        snowmans.transferFrom(ALICE, address(account2), 1);

        vm.prank(ALICE);
        vm.expectRevert(Snowmans.Snowmans__OwnershipCycle.selector);
        snowmans.transferFrom(ALICE, address(account1), 2);
    }

    function testMintToOwnCollectionAccountReverts() public {
        MockTba account_ = new MockTba(block.chainid, address(snowmans), 1);

        _openPhase1(snowmans);
        _whitelist1(snowmans, address(account_));

        vm.prank(address(account_));
        vm.expectRevert(Snowmans.Snowmans__OwnershipCycle.selector);
        snowmans.mintSnowMan(1);
    }

    function testTransferToOtherCollectionAccountIsAllowed() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        MockTba other = new MockTba(block.chainid, address(0xDEAD), 1);

        vm.prank(ALICE);
        snowmans.transferFrom(ALICE, address(other), 1);
        assertEq(snowmans.ownerOf(1), address(other));
    }

    function testTransferToPlainContractIsAllowed() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        PlainContract target = new PlainContract();

        vm.prank(ALICE);
        snowmans.transferFrom(ALICE, address(target), 1);
        assertEq(snowmans.ownerOf(1), address(target));
    }

    function testTransferToEoaIsAllowed() public {
        _openPhase1(snowmans);
        _whitelist1(snowmans, ALICE);
        _mint(snowmans, ALICE, 1);

        vm.prank(ALICE);
        snowmans.transferFrom(ALICE, BOB, 1);
        assertEq(snowmans.ownerOf(1), BOB);
    }

    ////////////////////////////////////////////////////////////
    // Fuzz: artwork permutation
    ////////////////////////////////////////////////////////////

    function testFuzzArtworkPermutation(bytes32 hash) public {
        hash = bytes32(uint256(hash) | 1);

        _sellOut(snowmans, ALICE);
        snowmans.scheduleReveal();
        uint256 target = snowmans.s_targetBlock();
        vm.roll(target + 1);
        vm.setBlockhash(target, hash);
        snowmans.generateSeed();
        snowmans.assignArtwork();

        bool[] memory seen = new bool[](SUPPLY + 1);
        for (uint256 tokenId = 1; tokenId <= SUPPLY; ++tokenId) {
            uint256 artworkId = snowmans.artworkIdOf(tokenId);
            assertGe(artworkId, 1);
            assertLe(artworkId, SUPPLY);
            assertFalse(seen[artworkId]);
            seen[artworkId] = true;
        }
    }
}

interface IValidatorPolicy {
    function setRulesetOfCollection(
        address collection,
        uint8 rulesetId,
        address customRuleset,
        uint8 globalOptions,
        uint16 rulesetOptions
    ) external;

    function getCollectionSecurityPolicy(address collection)
        external
        view
        returns (uint8, uint48, address, uint8, uint16, uint16);
}

////////////////////////////////////////////////////////////
// Ethereum mainnet fork smoke tests (opt-in: MAINNET_RPC_URL)
////////////////////////////////////////////////////////////

contract SnowmansMainnetForkTest is Test {
    uint256 internal constant FORK_SUPPLY = 20;
    address internal constant MAINNET_VALIDATOR = 0x721C008fdff27BF06E7E123956E2Fe03B63342e3;
    address internal constant ERC6551_REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    address internal constant TOKENBOUND_IMPLEMENTATION = 0x41C8f39463A868d3A88af00cd0fe7102F30E44eC;
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);

    function _selectMainnet() internal returns (bool) {
        string memory rpc = vm.envOr("MAINNET_RPC_URL", string(""));
        if (bytes(rpc).length == 0) rpc = vm.envOr("ETH_RPC_URL", string(""));
        if (bytes(rpc).length == 0) return false;

        vm.createSelectFork(rpc);
        return block.chainid == 1;
    }

    function _deployFork(bool tbaEnabled_) internal returns (Snowmans, MockRenderer) {
        MockRenderer renderer = new MockRenderer(FORK_SUPPLY);
        Snowmans s = new Snowmans(
            "XMAS 26",
            "SNOWMAN",
            FORK_SUPPLY,
            address(renderer),
            address(0x7DEA5),
            address(0xFEE),
            500,
            MAINNET_VALIDATOR,
            tbaEnabled_ ? ERC6551_REGISTRY : address(0),
            tbaEnabled_ ? TOKENBOUND_IMPLEMENTATION : address(0),
            tbaEnabled_
        );
        return (s, renderer);
    }

    function testForkMainnetLaunchConfig() public {
        if (!_selectMainnet()) {
            vm.skip(true, "MAINNET_RPC_URL not set or not Ethereum mainnet");
            return;
        }

        (Snowmans s,) = _deployFork(false);

        bytes32 commitment = keccak256(
            abi.encode(
                "SANTADAM_SEED_COMMITMENT_V1", block.chainid, address(s), "test-secret", bytes32(uint256(0x1234))
            )
        );
        s.commitSeed(commitment);

        address[] memory wl = new address[](1);
        wl[0] = ALICE;
        s.setWhiteListedAddressesPhase1(wl, true);

        vm.prank(ALICE);
        s.mintSnowMan(1);
        assertEq(s.ownerOf(1), ALICE);

        vm.prank(ALICE);
        s.transferFrom(ALICE, address(0xB0B), 1);
        assertEq(s.ownerOf(1), address(0xB0B));
    }

    function testForkMainnetTba() public {
        if (!_selectMainnet()) {
            vm.skip(true, "MAINNET_RPC_URL not set or not Ethereum mainnet");
            return;
        }

        (Snowmans s,) = _deployFork(true);
        s.setCreateAccountStatus(true);

        bytes32 commitment = keccak256(
            abi.encode(
                "SANTADAM_SEED_COMMITMENT_V1", block.chainid, address(s), "test-secret", bytes32(uint256(0x1234))
            )
        );
        s.commitSeed(commitment);

        address[] memory wl = new address[](1);
        wl[0] = ALICE;
        s.setWhiteListedAddressesPhase1(wl, true);

        vm.prank(ALICE);
        s.mintSnowMan(1);

        assertTrue(s.isAccountDeployed(1));
        assertEq(s.ownerOf(1), ALICE);

        address account_ = s.accountOf(1);
        vm.prank(ALICE);
        s.transferFrom(ALICE, address(0xB0B), 1);
        assertEq(s.ownerOf(1), address(0xB0B));
        assertEq(s.accountOf(1), account_);
    }

    function testForkMainnetRulesetVanillaAllowsOperator() public {
        if (!_selectMainnet()) {
            vm.skip(true, "MAINNET_RPC_URL not set or not Ethereum mainnet");
            return;
        }

        (Snowmans s,) = _deployFork(false);

        bytes32 commitment = keccak256(
            abi.encode(
                "SANTADAM_SEED_COMMITMENT_V1", block.chainid, address(s), "test-secret", bytes32(uint256(0x1234))
            )
        );
        s.commitSeed(commitment);

        address[] memory wl = new address[](1);
        wl[0] = ALICE;
        s.setWhiteListedAddressesPhase1(wl, true);

        vm.prank(ALICE);
        s.mintSnowMan(1);
        vm.prank(ALICE);
        s.approve(BOB, 1);

        // The validator defaults to rulesetId 0 (whitelist), so a marketplace
        // operator that is not whitelisted is rejected.
        vm.prank(BOB);
        vm.expectRevert(bytes4(keccak256("CreatorTokenTransferValidator__CallerOrFromMustBeWhitelisted()")));
        s.transferFrom(ALICE, address(0xC0FFEE), 1);

        // Vanilla ruleset allows every operator.
        IValidatorPolicy(MAINNET_VALIDATOR).setRulesetOfCollection(address(s), 1, address(0), 0, 0);

        (uint8 rulesetId,,,,,) = IValidatorPolicy(MAINNET_VALIDATOR).getCollectionSecurityPolicy(address(s));
        assertEq(rulesetId, 1);

        vm.prank(BOB);
        s.transferFrom(ALICE, address(0xC0FFEE), 1);
        assertEq(s.ownerOf(1), address(0xC0FFEE));
    }
}
