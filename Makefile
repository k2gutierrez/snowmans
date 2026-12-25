# Snowman collection - Foundry operations
#
# Everything runs through Foundry. The signing account is the one registered in
# ~/.foundry/keystores (default: k2-new). Override with ACCOUNT=... or RPC=...
#
# Usage: make help

SHELL := /bin/bash

-include .env

ACCOUNT   ?= k2-new
RPC       ?= https://ethereum-rpc.publicnode.com
NFT       ?= $(NFT_ADDRESS)
AMOUNT    ?= 1
TOKEN     ?= 1
WL        ?=
MAINNET_RPC_URL ?= https://ethereum-rpc.publicnode.com

# ERC721C validator policy (see README)
VALIDATOR      ?= $(TRANSFER_VALIDATOR)
RULESET_ID     ?= 1
CUSTOM_RULESET ?= 0x0000000000000000000000000000000000000000
GAS_PRICE     ?= 100000000000
GLOBAL_OPTIONS ?= 0
RULESET_OPTIONS ?= 0
LIST_NAME      ?= snowman-list
LIST_ID        ?= 0
LIST_TYPE      ?= 0
ADDRS          ?=

SEED_DOMAIN := SANTADAM_SEED_COMMITMENT_V1
CHAIN_ID    = $(shell cast chain-id --rpc-url $(RPC) 2>/dev/null)
COMMITMENT  = $(shell cast keccak $$(cast abi-encode "f(string,uint256,address,string,bytes32)" "$(SEED_DOMAIN)" $(CHAIN_ID) $(NFT) "$(SECRET)" "$(NONCE)"))

FORGE_ARGS = --rpc-url $(RPC) --account $(ACCOUNT)

.PHONY: help build test test-fork fmt clean snapshot \
	deploy-art deploy-renderer deploy seed-commitment commit-seed verify-seed \
	whitelist1 \
	mint treasury-mint schedule-reveal generate-seed assign-artwork \
	tba-enable create-account account status \
	set-ruleset ruleset-status create-list list-id add-to-list apply-list \
	xmas26-test-deploy xmas26-test-configure xmas26-test-status \
	curtis-test-deploy curtis-test-whitelist curtis-test-community curtis-test-status \
	curtis-test-community-deploy curtis-test-transfer-owner curtis-test-community-nft curtis-prodart-deploy \
	snowies-transfer-owner

help: ## Show this help
	@grep -h -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

# ---------------------------------------------------------------
# Build / test
# ---------------------------------------------------------------

build: ## Compile and show contract sizes
	forge build --sizes

test: ## Run unit tests
	forge test -vv

test-fork: ## Run the Ethereum mainnet fork tests
	MAINNET_RPC_URL=$(MAINNET_RPC_URL) forge test --match-contract SnowmansMainnetForkTest -vvv

fmt: ## Format Solidity
	forge fmt

snapshot: ## Write a gas snapshot
	forge snapshot

clean: ## Remove build artifacts
	forge clean

# ---------------------------------------------------------------
# Deployment
# ---------------------------------------------------------------

deploy-renderer: ## Deploy only a new SnowmanRenderer using existing SNOWMAN_ART
	forge script script/DeploySnowmanRenderer.s.sol $(FORGE_ARGS) --broadcast -vv

deploy-art: ## Deploy traits, blobs, art and renderer
	forge script script/DeploySantAdamArt.s.sol $(FORGE_ARGS) --broadcast -vv

deploy: ## Deploy Snowmans (RENDERER must be set in .env)
	forge script script/DeploySantAdam.s.sol $(FORGE_ARGS) --broadcast -vv

# ---------------------------------------------------------------
# Curtis test on the MAIN Snowmans contract (20-token test supply)
# Reads TEST_THANK_WALLETS, TEST_COMMUNITY_HOLDER, TEST_COMMUNITY_CAP,
# CURTIS_TEST_SUPPLY, SECRET, NONCE from .env.
# ---------------------------------------------------------------

curtis-test-deploy: ## Deploy main Snowmans + test renderer to Blue; commits seed (whitelist mint is open)
	forge script script/DeployCurtisSnowmansTest.s.sol $(FORGE_ARGS) --broadcast -vv

curtis-prodart-deploy: ## Deploy the Blue 20 collection with real production art (legacy gas price caps the upfront balance)
	forge script script/DeployCurtisProductionArt20.s.sol $(FORGE_ARGS) --legacy --gas-price $(GAS_PRICE) --broadcast -vv

curtis-test-whitelist: ## Apply TEST_THANK_WALLETS (2 reserved mints each) to the main contract
	@test -n "$(TEST_THANK_WALLETS)" || (echo "Set TEST_THANK_WALLETS in .env"; exit 1)
	cast send $(NFT) "setWhiteListedAddressesPhase1(address[],bool)" "[$(TEST_THANK_WALLETS)]" true $(FORGE_ARGS)

curtis-test-community: ## Register TEST_COMMUNITY_CONTRACT with TEST_COMMUNITY_CAP
	@test -n "$(TEST_COMMUNITY_CONTRACT)" || (echo "Set TEST_COMMUNITY_CONTRACT in .env"; exit 1)
	cast send $(NFT) "registerCommunity(address,uint256)" $(TEST_COMMUNITY_CONTRACT) $(TEST_COMMUNITY_CAP) $(FORGE_ARGS)

curtis-test-community-nft: ## Deploy ONLY a test community NFT (no owner needed); register it later in /admin
	@test -n "$(TEST_COMMUNITY_HOLDER)" || (echo "Set TEST_COMMUNITY_HOLDER in .env"; exit 1)
	forge script script/DeployCurtisCommunityNFT.s.sol $(FORGE_ARGS) --broadcast -vv

curtis-test-community-deploy: ## Deploy + register a test community NFT (token 1 -> TEST_COMMUNITY_HOLDER)
	@test -n "$(TEST_COMMUNITY_HOLDER)" || (echo "Set TEST_COMMUNITY_HOLDER in .env"; exit 1)
	forge script script/DeployCurtisCommunityTest.s.sol $(FORGE_ARGS) --broadcast -vv

curtis-test-transfer-owner: ## Transfer Snowmans ownership to NEW_OWNER from .env (current owner signs)
	@test -n "$(NEW_OWNER)" || (echo "Set NEW_OWNER in .env"; exit 1)
	forge script script/TransferCurtisOwnership.s.sol $(FORGE_ARGS) --broadcast -vv

curtis-test-status: ## Print the main Curtis test collection state
	@test -n "$(NFT)" || (echo "Set NFT_ADDRESS in .env"; exit 1)
	@echo "NFT: $(NFT)"
	@cast call $(NFT) "i_maxSupply()(uint256)" --rpc-url $(RPC)
	@cast call $(NFT) "s_totalMinted()(uint256)" --rpc-url $(RPC)
	@cast call $(NFT) "s_thankAdamReserved()(uint256)" --rpc-url $(RPC)
	@cast call $(NFT) "s_communityCounter()(uint8)" --rpc-url $(RPC)

# ---------------------------------------------------------------
# XMAS 26 Curtis test collection (small test supply; see docs guide)
# Reads TEST_MAX_SUPPLY, TEST_THANK_WALLETS, TEST_THANK_ALLOWANCE,
# TEST_COMMUNITY_HOLDER, TEST_COMMUNITY_CAP, XMAS26_TEST_ADDRESS,
# TEST_COMMUNITY_CONTRACT from .env.
# ---------------------------------------------------------------

XMAS26_TEST_ADDRESS ?= $(XMAS26_TEST_ADDR)

xmas26-test-deploy: ## Deploy the XMAS 26 Curtis test collection (20 tokens by default)
	forge script script/DeployXmas26Test.s.sol $(FORGE_ARGS) --broadcast -vv

xmas26-test-configure: ## Apply .env whitelist + community collection to the test contract
	@test -n "$(XMAS26_TEST_ADDRESS)" || (echo "Set XMAS26_TEST_ADDRESS in .env"; exit 1)
	forge script script/ConfigureXmas26Test.s.sol $(FORGE_ARGS) --broadcast -vv

xmas26-test-status: ## Print the XMAS 26 test collection state
	@test -n "$(XMAS26_TEST_ADDRESS)" || (echo "Set XMAS26_TEST_ADDRESS in .env"; exit 1)
	@echo "address:        $(XMAS26_TEST_ADDRESS)"
	@cast call $(XMAS26_TEST_ADDRESS) "maxSupply()(uint256)" --rpc-url $(RPC)
	@cast call $(XMAS26_TEST_ADDRESS) "totalMinted()(uint256)" --rpc-url $(RPC)
	@cast call $(XMAS26_TEST_ADDRESS) "thankAllowanceRemaining()(uint256)" --rpc-url $(RPC)
	@cast call $(XMAS26_TEST_ADDRESS) "owner()(address)" --rpc-url $(RPC)

# ---------------------------------------------------------------
# Seed commitment
# ---------------------------------------------------------------

seed-commitment: ## Print the seed commitment for this chain and NFT
	@test -n "$(NFT)" -a "$(NFT)" != "0x.." || (echo "Set NFT_ADDRESS in .env"; exit 1)
	@test -n "$(CHAIN_ID)" || (echo "Could not read the chain id from RPC"; exit 1)
	@test -n "$(SECRET)" || (echo "SECRET is not set"; exit 1)
	@test -n "$(NONCE)" || (echo "NONCE is not set"; exit 1)
	@echo "$(COMMITMENT)"

commit-seed: seed-commitment ## Commit the seed hash (required before the first mint)
	cast send $(NFT) "commitSeed(bytes32)" $(COMMITMENT) $(FORGE_ARGS)

verify-seed: ## Verify SECRET/NONCE against the on-chain commitment
	cast call $(NFT) "verifySeedSecret(string,bytes32)(bool)" "$(SECRET)" $(NONCE) --rpc-url $(RPC)

# ---------------------------------------------------------------
# Minting
# ---------------------------------------------------------------

whitelist1: ## Add ThankAdam whitelist addresses (WL=0xAddr1,0xAddr2)
	@test -n "$(WL)" || (echo "WL is empty"; exit 1)
	cast send $(NFT) "setWhiteListedAddressesPhase1(address[],bool)" "[$(WL)]" true $(FORGE_ARGS)

mint: ## Mint ThankAdam whitelist tokens (AMOUNT=1 or 2)
	cast send $(NFT) "mintSnowMan(uint256)" $(AMOUNT) $(FORGE_ARGS)

treasury-mint: ## Mint remaining supply to the treasury (AMOUNT=1)
	cast send $(NFT) "mintRemainingToTreasury(uint256)" $(AMOUNT) $(FORGE_ARGS)

# ---------------------------------------------------------------
# Reveal
# ---------------------------------------------------------------

schedule-reveal: ## Schedule the reveal (+20 blocks)
	cast send $(NFT) "scheduleReveal()" $(FORGE_ARGS)

generate-seed: ## Generate the seed after the target block
	cast send $(NFT) "generateSeed()" $(FORGE_ARGS)

assign-artwork: ## Assign the shuffled artwork (after generate-seed)
	cast send $(NFT) "assignArtwork()" $(FORGE_ARGS)

# ---------------------------------------------------------------
# ERC-6551 (only if the collection was deployed with TBA_ENABLED=true)
# ---------------------------------------------------------------

tba-enable: ## Enable account creation for mints (before first mint)
	cast send $(NFT) "setCreateAccountStatus(bool)" true $(FORGE_ARGS)

create-account: ## Create the token-bound account for TOKEN
	cast send $(NFT) "startNftAccount(uint256)" $(TOKEN) $(FORGE_ARGS)

account: ## Print the token-bound account address for TOKEN
	cast call $(NFT) "accountOf(uint256)(address)" $(TOKEN) --rpc-url $(RPC)

# ---------------------------------------------------------------
# ERC721C validator policy
# ---------------------------------------------------------------

set-ruleset: ## Set the validator ruleset (RULESET_ID=1 vanilla, 3 blacklist, 0/4 whitelist)
	@test -n "$(NFT)" -a "$(NFT)" != "0x.." || (echo "Set NFT_ADDRESS in .env"; exit 1)
	@test -n "$(VALIDATOR)" -a "$(VALIDATOR)" != "0x.." || (echo "Set TRANSFER_VALIDATOR in .env"; exit 1)
	cast send $(VALIDATOR) "setRulesetOfCollection(address,uint8,address,uint8,uint16)" $(NFT) $(RULESET_ID) $(CUSTOM_RULESET) $(GLOBAL_OPTIONS) $(RULESET_OPTIONS) $(FORGE_ARGS)

ruleset-status: ## Read the validator policy for this collection
	cast call $(VALIDATOR) "getCollectionSecurityPolicy(address)((uint8,uint48,address,uint8,uint16,uint16))" $(NFT) --rpc-url $(RPC)

create-list: ## Create a validator list (LIST_NAME=...)
	cast send $(VALIDATOR) "createList(string)" "$(LIST_NAME)" $(FORGE_ARGS)

list-id: ## Print the last created list id
	cast call $(VALIDATOR) "lastListId()(uint48)" --rpc-url $(RPC)

add-to-list: ## Add operators to a list (LIST_ID=... LIST_TYPE=0 blacklist/1 whitelist ADDRS=0x..,0x..)
	@test -n "$(LIST_ID)" -a "$(LIST_ID)" != "0" || (echo "Set LIST_ID"; exit 1)
	@test -n "$(ADDRS)" || (echo "ADDRS is empty"; exit 1)
	cast send $(VALIDATOR) "addAccountsToList(uint48,uint8,address[])" $(LIST_ID) $(LIST_TYPE) "[$(ADDRS)]" $(FORGE_ARGS)

apply-list: ## Apply a list to the collection (LIST_ID=...)
	@test -n "$(LIST_ID)" -a "$(LIST_ID)" != "0" || (echo "Set LIST_ID"; exit 1)
	cast send $(VALIDATOR) "applyListToCollection(address,uint48)" $(NFT) $(LIST_ID) $(FORGE_ARGS)

snowies-transfer-owner: ## Transfer Snowies ownership to NEW_OWNER (requires CONFIRM_OWNER_TRANSFER=YES)
	@test "$(CONFIRM_OWNER_TRANSFER)" = "YES" || (echo "Set CONFIRM_OWNER_TRANSFER=YES only after confirming NEW_OWNER with Memo"; exit 1)
	@test -n "$(NEW_OWNER)" || (echo "Set NEW_OWNER in .env"; exit 1)
	forge script script/TransferSnowiesOwnership.s.sol $(FORGE_ARGS) --broadcast -vv

# ---------------------------------------------------------------
# Status
# ---------------------------------------------------------------

status: ## Read the on-chain collection status
	@echo "rpc:            $(RPC)"
	@echo "chainId:        $$(cast chain-id --rpc-url $(RPC))"
	@echo "totalMinted:    $$(cast call $(NFT) 's_totalMinted()(uint256)' --rpc-url $(RPC))"
	@echo "thankAdamReserved: $$(cast call $(NFT) 's_thankAdamReserved()(uint256)' --rpc-url $(RPC))"
	@echo "communityCount: $$(cast call $(NFT) 's_communityCounter()(uint8)' --rpc-url $(RPC))"
	@echo "maxSupply:      $$(cast call $(NFT) 'i_maxSupply()(uint256)' --rpc-url $(RPC))"
	@echo "remaining:      $$(cast call $(NFT) 'remainingSupply()(uint256)' --rpc-url $(RPC))"
	@echo "seedGenerated:  $$(cast call $(NFT) 's_seedGenerated()(bool)' --rpc-url $(RPC))"
	@echo "revealed:       $$(cast call $(NFT) 'isRevealed()(bool)' --rpc-url $(RPC))"
	@echo "targetBlock:    $$(cast call $(NFT) 's_targetBlock()(uint256)' --rpc-url $(RPC))"
	@echo "historyWindow:  $$(cast call $(NFT) 'historyWindow()(uint256)' --rpc-url $(RPC))"
	@echo "tbaEnabled:     $$(cast call $(NFT) 'i_tbaEnabled()(bool)' --rpc-url $(RPC))"
	@echo "createAccount:  $$(cast call $(NFT) 's_createAccount()(bool)' --rpc-url $(RPC))"
