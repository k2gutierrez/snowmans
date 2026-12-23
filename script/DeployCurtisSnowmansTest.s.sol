// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {Snowmans} from "../src/Snowmans.sol";
import {CurtisTestRenderer} from "../src/CurtisTestRenderer.sol";
import {Xmas26TestCommunity} from "../src/Xmas26Test.sol";

/// @notice Deploys the *main* Snowmans contract to Curtis with a small test
/// supply (20 by default), a minimal test renderer, and optionally a test
/// community NFT + the ThankAdam whitelist from the .env file. If SECRET and
/// NONCE are present it also commits the seed and opens PHASE1 so the page can
/// mint immediately.
///
///   make curtis-test-deploy
///
/// Env read from .env: NFT_NAME, NFT_SYMBOL, CURTIS_TEST_SUPPLY (20),
/// TEST_THANK_WALLETS, TEST_COMMUNITY_HOLDER, TEST_COMMUNITY_CAP (5),
/// SECRET, NONCE, CURTIS_TEST_TREASURY (fallback: broadcaster),
/// CURTIS_TEST_ROYALTY_RECEIVER (fallback: treasury).
contract DeployCurtisSnowmansTest is Script {
    uint256 private constant TEST_ROYALTY_BPS = 0;

    function run() external returns (Snowmans snowmans) {
        uint256 supply = vm.envOr("CURTIS_TEST_SUPPLY", uint256(20));
        string memory name = vm.envOr("NFT_NAME", string("XMAS 26"));
        string memory symbol = vm.envOr("NFT_SYMBOL", string("XMAS26"));
        address sender = msg.sender;
        address treasury = _envAddressOr("CURTIS_TEST_TREASURY", sender);
        address royaltyReceiver = _envAddressOr("CURTIS_TEST_ROYALTY_RECEIVER", treasury);
        address[] memory thankWallets = vm.envOr("TEST_THANK_WALLETS", ",", new address[](0));
        address communityHolder = vm.envOr("TEST_COMMUNITY_HOLDER", address(0));
        uint256 communityCap = vm.envOr("TEST_COMMUNITY_CAP", uint256(5));
        string memory secret = vm.envOr("SECRET", string(""));
        bytes32 nonce = vm.envOr("NONCE", bytes32(0));

        vm.startBroadcast();

        CurtisTestRenderer renderer = new CurtisTestRenderer(supply);
        snowmans = new Snowmans(
            name,
            symbol,
            supply,
            address(renderer),
            treasury,
            royaltyReceiver,
            uint96(TEST_ROYALTY_BPS),
            address(0), // no transfer validator on the test collection
            address(0),
            address(0),
            false
        );

        address testCommunity = address(0);
        if (communityHolder != address(0)) {
            Xmas26TestCommunity community = new Xmas26TestCommunity();
            community.mintTo(communityHolder, 1);
            snowmans.registerCommunity(address(community), communityCap);
            testCommunity = address(community);
        }

        if (thankWallets.length > 0) {
            snowmans.setWhiteListedAddressesPhase1(thankWallets, true);
        }

        bool opened = false;
        if (bytes(secret).length > 0 && nonce != bytes32(0)) {
            bytes32 commitment = keccak256(
                abi.encode("SANTADAM_SEED_COMMITMENT_V1", block.chainid, address(snowmans), secret, nonce)
            );
            snowmans.commitSeed(commitment);
            snowmans.changeMintPhase(); // CLOSED -> PHASE1
            opened = true;
        }

        vm.stopBroadcast();

        console2.log("Snowmans (NFT_ADDRESS):", address(snowmans));
        console2.log("CurtisTestRenderer:", address(renderer));
        console2.log("Supply:", supply);
        console2.log("Treasury:", treasury);
        console2.log("ThankAdam wallets whitelisted:", thankWallets.length);
        if (testCommunity != address(0)) console2.log("Test community NFT:", testCommunity);
        console2.log("Seed committed + PHASE1 open (bool):", opened);
        console2.log("");
        console2.log("Add to snowman/.env:");
        console2.log("NFT_ADDRESS=%s", address(snowmans));
        console2.log("RENDERER=%s", address(renderer));
        console2.log("");
        console2.log("Set in Amplify and redeploy:");
        console2.log("XMAS26_TEST_CONTRACT=%s", address(snowmans));
    }

    function _envAddressOr(string memory key, address fallback_) private view returns (address) {
        string memory value = vm.envOr(key, string(""));
        if (bytes(value).length == 42 && bytes(value)[0] == "0" && bytes(value)[1] == "x") {
            return vm.parseAddress(value);
        }
        return fallback_;
    }
}
