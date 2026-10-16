# openIndex smart contracts

A Foundry-based Solidity project for developing, testing, and deploying EVM
smart contracts.

## Project layout

- `src/` — production contracts
- `test/` — Forge tests
- `script/` — deployment and operational scripts
- `lib/` — dependencies, including `forge-std`
- `broadcast/` — generated deployment artifacts (ignored by default)

The generated `Counter` contract and test are included as a working smoke test
for the toolchain.

## Development

```shell
# Install dependencies
forge install

# Format, compile, and test
forge fmt
forge build
forge test

# Start a local node
anvil
```

To deploy the example script, provide an RPC URL and private key through your
shell environment rather than committing secrets:

```shell
forge script script/Counter.s.sol:CounterScript \
  --rpc-url "$RPC_URL" \
  --private-key "$PRIVATE_KEY" \
  --broadcast
```

See the [Foundry Book](https://book.getfoundry.sh/) for full documentation.
