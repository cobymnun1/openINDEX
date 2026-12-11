# Base mainnet deploy

The wallet is Foundry's encrypted keystore. `cast wallet import` asks for the key once and writes it to `~/.foundry/keystores`. Later commands ask for the password in the terminal. The key is not put in a browser extension, a web page, or this repo.

From the repo root:

```bash
./deploy/deploy.sh wallet
./deploy/deploy.sh address
```

Put a Base RPC URL in `deploy/base.env`. The fee recipient is fixed in the deploy script as `0x785fAA8D709D7CaAD63d5FbDB750D4a22600d30d`. The fee rate is 0. The hook has no function to change either value later, so a non-zero rate would need a different hook.

Do not send any other transaction from this account between the two steps. The factory address is predicted from the nonce.

## Order

1. `./deploy/deploy.sh hook`

   Deploys the hook, the oracle for index id 0, and the manager NFT. The hook is mined so its address matches the Uniswap v4 hook flags, and it is constructed with the factory address the next step will land on.

2. Fill `AUCTIONEER` in `deploy/base.env` with the Dutch Cow auctioneer already on Base. This script does not deploy CoW or the auctioneer.

3. `./deploy/deploy.sh factory`

   Deploys the factory with the PoolManager, the B20 factory, the hook, the NFT, and that auctioneer, then calls `setFactory` once.

4. `./deploy/deploy.sh router`, or "deploy swap router" on the page.

   Deploys the one shared `IndexSwapRouter` (`deploy/router/`) with the PoolManager and the hook, and appends `ROUTER` to `deploy/addresses.env`. The script refuses if `ROUTER` is already set. Users approve the router for the input token and call `swap(indexToken, reserve, amountIn, buyIndex, minAmountOut, deadline)`. `deploy/router/RouterForkCheck.s.sol` is a no-broadcast fork check of a buy and a sell.

Feeds are registered after the oracle exists, by this same account. Each later fund needs its own oracle deployed at that fund's id before `createIndex`. The factory's oracle argument is not the one the fund uses.

This account can still register feeds on an oracle it deployed, and it is the only account that can call `setFactory`, which can happen once. It is not an owner of the hook or the factory.
