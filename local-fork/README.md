# Local Denim fork

A Base Sepolia fork for testing openIndex before a public testnet. The node mines a full block every 200ms under Foundry's `base:Denim` rules, with the chain id reported as `8453` so the unmodified Composable CoW watch tower treats it as Base.

This directory does not deploy the openIndex contracts. `src/` is still unfinished. The fork, the stock feeds, Uniswap v4, and the Dutch auction stack are the pieces a later deploy plugs into.

Stock Foundry `1.10.1` in `~/.foundry/bin` is the toolchain. The older `base-anvil` v1.1.0 build is Beryl and is not used here. Scripts put `~/.foundry/bin` first on `PATH` because `/usr/bin/forge` may be older.

## 1. Fork

```bash
cp .env.example .env   # already filled with the public Base Sepolia RPC
./start-fork.sh
./smoke-fork.sh
```

`start-fork.sh` forks the latest Base Sepolia head:

```bash
anvil --fork-url "$BASE_SEPOLIA_RPC_URL" --hardfork base:Denim --chain-id 8453 --block-time 0.2 --port 8545
```

`smoke-fork.sh` checks that the chain id is 8453, that about five blocks land per second, that Uniswap v4 and the CoW settlement have code, and that the B20 factory precompile answers `isB20`. The factory has no bytecode; Denim dispatches it. If `base.b20_asset` is inactive on the forked head, the smoke script activates it. Results land in `addresses.env`.

`./stop-fork.sh` stops only anvil.

Anvil does not insert the Denim BaseTime deposit, so `block.timestamp` stays a whole second while `block.number` advances five times a second. That matches what contracts see on Denim. Nothing here reads `timestamp_millis_part`.

## 2. Uniswap v4 and B20

These are already on Base Sepolia. Do not redeploy them. `addresses.env` records:

| Contract | Address |
| --- | --- |
| PoolManager | `0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408` |
| PositionManager | `0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80` |
| Quoter | `0x5e6B8B8AFA7e5CEF6C09dd2A67aBA9FB12C75623` |
| StateView | `0x571291b572ed32ce6751a2cb2486ebee8defb9b4` |
| Permit2 | `0x000000000022D473030F116dDEE9F6B43aC78BA3` |
| B20 factory | `0xB20f000000000000000000000000000000000000` |

A later protocol deploy should use that PoolManager and that factory. The index token is a real B20. The hundred stock constituents are plain ERC-20s.

## 3. Stock oracles

One Chainlink-shaped feed and one 18-decimal token per name. Feeds use 8 decimals, which is what `IndexOracle.adapterChainlink` scales from. The mover is its own process.

```bash
cd oracles
npm install
node oracles.mjs deploy
node oracles.mjs on
node oracles.mjs status
node oracles.mjs off
```

`on` and `off` do not start or stop the fork. Each second the process sends one Multicall3 transaction that updates all 100 feeds. Multicall3 is the caller, so `setRound` accepts the anvil owner as `tx.origin` as well as `msg.sender`. Every tick draws a fresh 32-byte seed. Each name takes `U` in `(0, 1]`, moves `-ln(U) * 3` basis points, and picks a sign with a coin flip. Then 2% of the gap to the starting price is pulled back, and the price is clamped to 0.25x–4x that anchor.

`deployed.json` lists `symbol`, `token`, `feed`, and `anchor`. Anvil account 0 holds 1,000,000 of each stock token. A new anvil process needs a new `deploy`.

## 4. Composable CoW and the watch tower

The auction contracts stay in `/mnt/provenant_data/Dutch_Cow`. The watch tower checkout stays in `/mnt/provenant_data/watch-tower`. This directory only wires them to the fork.

```bash
./cow/setup-cow.sh
./cow/up.sh
```

`setup-cow.sh` deploys ComposableCoW against settlement `0x9008D19f58AAbD9eD0D60971565AA8510560ab41`, copies that runtime onto `0xfdaFc9d1902f4e0b84f65F49f244b32b31013b74` with `anvil_setCode`, and checks the domain separator still matches the settlement. It impersonates authenticator manager `0x6Fb5916c0f57f88004d5b5EB25f6f4D77353a1eD` and calls `addSolver` for anvil account 0 on `0x2c4c28DDBdAc9C5E7055b4C863b72eA0149D8aFE`. Then it deploys `DutchAuction` and `DutchCoWAuctioneer`. Addresses go to `cow/cow-addresses.env`. Run it once per fork. `FORCE=1` repeats it.

`up.sh` starts the Dutch mock orderbook on port 3001 and the watch tower on port 8080. The tower's `deploymentBlock` is the setCode block, so it does not scan Sepolia history. `down.sh` stops those two processes and leaves anvil and the oracles alone.

```bash
./cow/solve.sh            # newest posted order
./cow/solve.sh 0xEscrow   # newest order for one escrow
```

`solve.sh` runs `Dutch_Cow/local/solve.js`, which broadcasts `script/SettlePostedOrder.s.sol`. Settlement of a buy token still goes through that script's `ZooToken.mint` path, so the buy token has to be a Zoo token from the Dutch_Cow tests unless that script is changed.

## What is not deployed

The openIndex factory, hook, vault, oracle, and manager NFT are not deployed. Point that deploy, when `src/` compiles, at the PoolManager and B20 factory in `addresses.env` and at the feeds in `oracles/deployed.json`.
