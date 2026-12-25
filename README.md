# Snowies — Snowman collection

Official collection name **Snowies**, token symbol **Snowies**. Activation: **THANK ADAM (TA) · thankadam.com**.

400 fully on-chain Christmas snowmen. The artwork, traits and metadata live in
immutable contracts; the collection contract only handles minting, royalties,
transfers (ERC721C) and the commit-reveal artwork shuffle.

## Layout

| Path | Purpose |
| --- | --- |
| `src/SnowmanTraits.sol` | Packed traits of all 400 artworks |
| `src/SnowmanArtData.sol` | Bytecode blob container |
| `src/SnowmanArt.sol` | Static SVG + animated HTML engine |
| `src/SnowmanRenderer.sol` | ERC-721 metadata |
| `src/Snowmans.sol` | ERC721C collection, open whitelist/community mint, reveal, optional ERC-6551 |
| `art-data/` | Blob files and manifest |
| `test/Snowmans.t.sol` | Collection tests (unit + fuzz + Ethereum mainnet fork) |

## Requirements

- [Foundry](https://book.getfoundry.sh/)
- A Foundry keystore account. The Makefile defaults to `k2-new`:

```shell
cast wallet list
```

## Configuration

```shell
cp .env.example .env
# edit .env
```

`RENDERER` is the address printed by `make deploy-art`. `TREASURY` and
`ROYALTY_RECEIVER` are plain wallets. `TBA_ENABLED=false` disables token-bound
accounts (recommended); in that mode the ERC-6551 registry and implementation
are not required at all.

## Typical flow (Ethereum mainnet)

```shell
make build
make test
make deploy-art                 # prints SnowmanTraits, blobs, SnowmanArt, SnowmanRenderer
# put the SnowmanRenderer address in RENDERER inside .env
make deploy                     # prints the Snowmans address
# put the Snowmans address in NFT_ADDRESS inside .env

make set-ruleset RULESET_ID=1   # ERC721C policy: vanilla (see below)
make ruleset-status

make whitelist1 WL=0xAddr1,0xAddr2
make seed-commitment            # prints the commitment for this chain + address
make commit-seed                # required before the first mint (no phases)

# Direct-reveal mode: the artwork order may be assigned BEFORE any mint.
make schedule-reveal            # owner-only; target block = current + 20
# wait until at least one block after the target block
make generate-seed
make assign-artwork             # every token, now and later, has its final art

make mint AMOUNT=1              # up to 2 per whitelisted wallet
make treasury-mint AMOUNT=...   # optional; the remainder to the treasury
make status
```

`make test-fork` runs the same flow against an Ethereum mainnet fork (requires network).

## Mainnet

Set `RPC`, `CHAIN_ID` and the addresses in `.env` to mainnet values and deploy
with the same targets. `RPC` can also be passed per command:

```shell
make deploy RPC=https://ethereum-rpc.publicnode.com
```

Ethereum mainnet has EIP-2935, so the reveal can be completed up to 8,191 blocks
after the target block. Chains without EIP-2935 only have the standard
256-block window. `scheduleReveal` is owner-only and can now be called before
sellout; after `assignArtwork()` every existing and future token has its final
shuffled artwork, so each mint goes straight into the artwork/trait reveal.
If the window expires before the seed is generated, `scheduleReveal` can be
called again so a missed window does not brick the collection.

## Validator policy (do this before minting)

ERC721C delegates transfer rules to the validator at
`TRANSFER_VALIDATOR`. The deployed validator is the V3 ruleset version, whose
ABI is different from the "security levels" version bundled in
`creator-token-standards` v5.

A fresh collection starts with `rulesetId = 0`, which is the **whitelist**
ruleset with list 0. That means:

- Transfers initiated by the token owner (OTC, EOA) are allowed.
- Transfers initiated by an operator/marketplace are **rejected** unless the
  operator is one of the four addresses in list 0. Mints are not affected
  (mints do not call the validator).

So do not leave the default policy if you want marketplace trading. Set one of:

| Ruleset | Id | Behaviour | Use |
| --- | --- | --- | --- |
| Vanilla | 1 | Allows every transfer | Normal launch, maximum compatibility |
| Blacklist | 3 | Allows all except blacklisted operators | Royalty/fee enforcement |
| Whitelist | 0/4 | Only approved operators | Closed allowlist |
| Soulbound | 2 | No transfers | Never for this collection |

Vanilla (recommended default):

```shell
make set-ruleset RULESET_ID=1
make ruleset-status
```

Blacklist with a custom list (operators that do not pay royalties):

```shell
make create-list LIST_NAME="No-fee operators"
make list-id                                # copy the returned id
make add-to-list LIST_ID=<id> LIST_TYPE=0 ADDRS=0xOp1,0xOp2
make apply-list LIST_ID=<id>
make set-ruleset RULESET_ID=3
```

`GLOBAL_OPTIONS=8` also applies LimitBreak's default managed list. The default
blacklist (list 0) is currently empty. Blacklists are easy to circumvent; the
validator's own source calls them a weak mechanism.

Whitelist (strict): create a list with `LIST_TYPE=1`, add the approved
marketplaces, `apply-list`, then `RULESET_ID=0`. For whitelist mode,
`RULESET_OPTIONS=6` allows OTC transfers from smart wallets and EIP-7702
delegates; the default (`0`) blocks those.

The owner can change the policy at any time. The policy is per collection and
does not affect minting, only transfers.

## Seed commitment (SECRET / NONCE)

The commitment is:

```text
keccak256(abi.encode(
  "SANTADAM_SEED_COMMITMENT_V1",
  block.chainid,
  address(snowmans),
  SECRET,
  NONCE
))
```

`SECRET` and `NONCE` live in `.env`; `make seed-commitment` computes the
hash and `make commit-seed` sends a single `commitSeed(bytes32)` transaction.
Nothing is deployed for this step and the secret/nonce never go on-chain: only
their hash is stored. The `SEED_COMMITMENT` variable that used to be in `.env`
is not used by the Makefile; it recomputes the hash from `SECRET`, `NONCE`,
`NFT_ADDRESS` and the RPC chain id.

Compute and commit **after** the collection is deployed (the commitment is
bound to the chain and the collection address) and **before the first mint**. The
contract has no phases: both the whitelist and collection mints are open, and
`_mintSnowmen` reverts with `SeedNotCommitted` until the seed is committed.

Important: the current `generateSeed()` does not use `SECRET` or `NONCE`. The
final seed is derived from the target block hash plus the stored commitment and
the manifest hash; the secret is only an audit artifact that anyone can check
with `make verify-seed`. If you want the secret to actually influence the
shuffle, `generateSeed` must be changed to accept and verify it.

## Make targets

```shell
make help
```

The signing account is passed to Foundry with `--account`; override it with
`ACCOUNT=...` or use `--password` / a hardware wallet by running `forge` directly.

## Per-mint randomness

Once `assignArtwork()` has populated `s_artworkOrder` (the direct-reveal flow calls
it before opening), every mint performs one online Fisher-Yates step with
`block.prevrandao`, `block.timestamp`, `msg.sender`, `tokenId` and the collection
seed: it swaps the token's slot with a random slot in the still-unassigned
suffix. All 400 artworks remain unique and artwork already assigned to earlier
tokens never changes.

This is native Solidity pseudo-randomness, not a VRF. A block proposer/validator
can influence `prevrandao` and users can simulate, so it is appropriate for a
free commemorative mint but not for high-value randomness. If the seed is never
assigned before minting, no per-mint swap happens (the old late-reveal path).

## Allowlist-backed communities

Some invited communities live on another chain, so their ERC-721 cannot be read
with `ownerOf` on Ethereum. The owner can register an owner-managed allowlist
instead:

1. `registerAllowlistCommunity("Mingles", 25)` — creates a community with
   `community == address(0)`, a display name and its own cap.
2. `setCommunityAllowlist(communityIndex, wallets, true)` — add one or many
   wallets (max 100 per call); use `false` to remove them.
3. Those wallets call `mintCommunityAllowlist(communityIndex)`.

It shares `s_hasClaimedWalletCollection[wallet]` with ERC-721 communities:
one community Snowie per wallet in total, regardless of collection or allowlist.
The cap, ThankAdam reserve and supply checks are the same as for NFT communities.

## Tests

```shell
make test        # 130 unit tests + 3 mainnet fork tests
make test-fork   # Ethereum mainnet fork tests
```

The suite covers every custom revert, access control, open whitelist/community/allowlist mint, whitelist
caps, treasury minting, seed commitment, both block-hash paths (EIP-2935 and the
256-block `blockhash`), reveal recovery, direct reveal before mint, per-mint randomized Fisher-Yates swaps and the shuffled artwork permutation,
ERC721C validation, optional ERC-6551 account creation and the ownership-cycle
guard.

## Notes

- The renderer and artwork contracts are immutable and have no owner.
- `mintRemainingToTreasury` uses `_mint` (not `_safeMint`), so a contract
  treasury without `onERC721Received` cannot brick the reveal.
- Transfers to a token-bound account of this same collection are rejected. That
  prevents ownership cycles such as token A held by token B's account and token
  B held by token A's account, which would lock both tokens forever.
- The ERC721C transfer validator policy is configured on the validator, not in
  this repository. The deployed validator at `0x721C...42e3` has a newer ABI
  than the copy bundled in `creator-token-standards` v5; check its ABI before
  calling the policy setter.
