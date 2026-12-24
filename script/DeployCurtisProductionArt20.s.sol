// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {SnowmanTraits} from "../src/SnowmanTraits.sol";
import {SnowmanArtData} from "../src/SnowmanArtData.sol";
import {SnowmanArt} from "../src/SnowmanArt.sol";
import {SnowmanRenderer} from "../src/SnowmanRenderer.sol";
import {Snowmans} from "../src/Snowmans.sol";
import {CurtisProductionArtRenderer20} from "../src/CurtisProductionArtRenderer20.sol";
import {Xmas26TestCommunity} from "../src/Xmas26Test.sol";

/// @notice Deploys a fresh Curtis 20-token Snowmans collection that renders the
/// real 400-art production Snowie images/traits from block one (test adapter,
/// no shuffled reveal required). Reuses the production art-data stack.
///
///   make curtis-prodart-deploy
///
/// Reads TEST_THANK_WALLETS, SECRET, NONCE, NEW_OWNER, CURTIS_TEST_TREASURY,
/// CURTIS_TEST_ROYALTY_RECEIVER and NFT_NAME/NFT_SYMBOL from .env.
/// The contract has no phases: whitlist and collection mints are open at launch.
contract DeployCurtisProductionArt20 is Script {
    uint256 private constant SUPPLY = 20;

    function run() external returns (Snowmans snowmans, CurtisProductionArtRenderer20 renderer) {
        string memory name = vm.envOr("NFT_NAME", string("XMAS 26"));
        string memory symbol = vm.envOr("NFT_SYMBOL", string("XMAS26"));
        address sender = msg.sender;
        address treasury = _envAddressOr("CURTIS_TEST_TREASURY", sender);
        address royaltyReceiver = _envAddressOr("CURTIS_TEST_ROYALTY_RECEIVER", treasury);
        address[] memory thankWallets = vm.envOr("TEST_THANK_WALLETS", ",", new address[](0));
        string memory secret = vm.envOr("SECRET", string(""));
        bytes32 nonce = vm.envOr("NONCE", bytes32(0));
        address newOwner = vm.envOr("NEW_OWNER", address(0));
        address communityHolder = vm.envOr("TEST_COMMUNITY_HOLDER", address(0));
        uint256 communityCap = vm.envOr("TEST_COMMUNITY_CAP", uint256(5));

        bytes[6] memory payloads = _loadArtData();

        vm.startBroadcast();

        SnowmanTraits traits = new SnowmanTraits();
        address[6] memory blobs;
        for (uint256 i; i < 6; ++i) {
            blobs[i] = address(new SnowmanArtData(payloads[i]));
        }
        SnowmanArt art = new SnowmanArt(address(traits), blobs);
        SnowmanRenderer productionRenderer = new SnowmanRenderer(address(art));
        renderer = new CurtisProductionArtRenderer20(address(productionRenderer));

        snowmans = new Snowmans(
            name,
            symbol,
            SUPPLY,
            address(renderer),
            treasury,
            royaltyReceiver,
            0, // royalty: 0%
            address(0), // no transfer validator on the test collection
            address(0),
            address(0),
            false
        );

        if (thankWallets.length > 0) {
            snowmans.setWhiteListedAddressesPhase1(thankWallets, true);
        }

        address testCommunity = address(0);
        if (communityHolder != address(0)) {
            Xmas26TestCommunity community = new Xmas26TestCommunity();
            community.mintTo(communityHolder, 1);
            snowmans.registerCommunity(address(community), communityCap);
            testCommunity = address(community);
        }

        bool opened;
        if (bytes(secret).length > 0 && nonce != bytes32(0)) {
            bytes32 commitment = keccak256(
                abi.encode("SANTADAM_SEED_COMMITMENT_V1", block.chainid, address(snowmans), secret, nonce)
            );
            snowmans.commitSeed(commitment);
            opened = true;
        }

        if (newOwner != address(0)) {
            snowmans.transferOwnership(newOwner);
        }

        vm.stopBroadcast();

        console2.log("Snowmans (new XMAS26 curtis contract):", address(snowmans));
        console2.log("Production art renderer (400):", address(productionRenderer));
        console2.log("20-token wrapper renderer:", address(renderer));
        console2.log("SnowmanArt:", address(art));
        console2.log("SnowmanTraits:", address(traits));
        console2.log("Whitelisted ThankAdam wallets:", thankWallets.length);
        if (testCommunity != address(0)) console2.log("Test community (token 1 to holder):", testCommunity);
        console2.log("Seed committed (minting is open):", opened);
        console2.log("New owner:", newOwner);
        console2.log("");
        console2.log("Update adam/src/features/xmas26-test/network.ts:");
        console2.log("CURTIS_CONTRACT=%s", address(snowmans));
        console2.log("CURTIS_RENDERER=%s", address(renderer));
    }

    function _loadArtData() private view returns (bytes[6] memory payloads) {
        for (uint256 i; i < 6; ++i) {
            payloads[i] = vm.readFileBinary(string.concat("art-data/blob-0", vm.toString(i), ".bin"));
        }
    }

    function _envAddressOr(string memory key, address fallback_) private view returns (address) {
        string memory value = vm.envOr(key, string(""));
        if (bytes(value).length == 42 && bytes(value)[0] == "0" && bytes(value)[1] == "x") {
            return vm.parseAddress(value);
        }
        return fallback_;
    }
}
