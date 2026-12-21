// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Script, console2} from "forge-std/Script.sol";
import {Snowmans} from "../src/Snowmans.sol";
import {ISnowmanRenderer} from "../src/interfaces/ISnowmanRenderer.sol";

contract DeploySantAdam is Script {
    struct DeploymentConfig {
        string name;
        string symbol;
        address renderer;
        address treasury;
        address royaltyReceiver;
        uint96 royaltyBps;
        address transferValidator;
        address accountImplementation;
        bool tbaEnabled;
    }

    uint256 private constant MAX_SUPPLY = 900;
    address private constant ERC6551_REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    bytes32 private constant MANIFEST_HASH = 0x9c65e46bf502e6f3283ff41a64619ff07f7258a9fdda511ec0ab02fc75c576ce;

    Snowmans public counter;

    function setUp() public {}

    function run() public returns (Snowmans snowmans) {
        DeploymentConfig memory config = _loadConfig();

        _validateConfig(config);

        vm.startBroadcast();

        snowmans = new Snowmans(
            config.name,
            config.symbol,
            MAX_SUPPLY,
            config.renderer,
            config.treasury,
            config.royaltyReceiver,
            config.royaltyBps,
            config.transferValidator,
            config.tbaEnabled ? ERC6551_REGISTRY : address(0),
            config.tbaEnabled ? config.accountImplementation : address(0),
            config.tbaEnabled
        );

        vm.stopBroadcast();

        console2.log("Snowmans:", address(snowmans));
        console2.log("Owner:", snowmans.owner());
        console2.log("Supply:", snowmans.i_maxSupply());
        console2.log("TBA enabled:", snowmans.i_tbaEnabled());
        console2.log("Chain ID:", block.chainid);
    }

    function _loadConfig() private view returns (DeploymentConfig memory config) {
        config.name = vm.envString("NFT_NAME");
        config.symbol = vm.envString("NFT_SYMBOL");

        config.renderer = vm.envAddress("RENDERER");
        config.treasury = vm.envAddress("TREASURY");

        config.royaltyReceiver = vm.envAddress("ROYALTY_RECEIVER");

        uint256 royaltyBps = vm.envUint("ROYALTY_BPS");

        require(royaltyBps <= 10_000, "Invalid royalty BPS");

        config.royaltyBps = uint96(royaltyBps);

        config.transferValidator = vm.envAddress("TRANSFER_VALIDATOR");

        config.tbaEnabled = vm.envOr("TBA_ENABLED", false);
        config.accountImplementation = vm.envOr("ACCOUNT_IMPLEMENTATION", address(0));
    }

    function _validateConfig(DeploymentConfig memory config) private view {
        require(bytes(config.name).length != 0, "Invalid name");

        require(bytes(config.symbol).length != 0, "Invalid symbol");

        require(config.renderer.code.length > 0, "Invalid renderer");

        require(config.treasury != address(0), "Invalid treasury");

        require(config.royaltyReceiver != address(0), "Invalid royalty receiver");

        require(config.transferValidator.code.length > 0, "Invalid transfer validator");

        if (config.tbaEnabled) {
            require(ERC6551_REGISTRY.code.length > 0, "Registry not deployed");
            require(config.accountImplementation.code.length > 0, "Invalid account implementation");
        }

        require(ISnowmanRenderer(config.renderer).SUPPLY() == MAX_SUPPLY, "Renderer supply mismatch");

        require(ISnowmanRenderer(config.renderer).manifestHash() == MANIFEST_HASH, "Invalid artwork manifest");
    }
}
