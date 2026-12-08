#!/usr/bin/env bash
# Confirm chain id, 200ms blocks, Uniswap v4, and the B20 factory. Writes addresses.env.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
export PATH="${HOME}/.foundry/bin:${PATH}"

RPC="${ANVIL_RPC:-http://127.0.0.1:8545}"

chain="$(cast chain-id --rpc-url "${RPC}")"
if [[ "${chain}" != "8453" ]]; then
  echo "expected chain id 8453, got ${chain}" >&2
  exit 1
fi

block_a="$(cast block-number --rpc-url "${RPC}")"
sleep 1
block_b="$(cast block-number --rpc-url "${RPC}")"
delta=$((block_b - block_a))
if [[ "${delta}" -lt 3 || "${delta}" -gt 8 ]]; then
  echo "expected about 5 blocks per second, saw ${delta} (from ${block_a} to ${block_b})" >&2
  exit 1
fi

check_code() {
  local name="$1"
  local addr="$2"
  local size
  size="$(cast codesize "${addr}" --rpc-url "${RPC}")"
  if [[ "${size}" == "0" ]]; then
    echo "${name} at ${addr} has no code" >&2
    exit 1
  fi
  echo "${name} ${addr} bytes ${size}"
}

check_code POOL_MANAGER 0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408
check_code POSITION_MANAGER 0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80
check_code QUOTER 0x5e6B8B8AFA7e5CEF6C09dd2A67aBA9FB12C75623
check_code STATE_VIEW 0x571291b572ed32ce6751a2cb2486ebee8defb9b4
check_code PERMIT2 0x000000000022D473030F116dDEE9F6B43aC78BA3
check_code SETTLEMENT 0x9008D19f58AAbD9eD0D60971565AA8510560ab41
check_code AUTHENTICATOR 0x2c4c28DDBdAc9C5E7055b4C863b72eA0149D8aFE
check_code MULTICALL3 0xcA11bde05977b3631167028862bE2a173976CA11

# The factory is a precompile, so codesize stays 0. A decoded bool means Denim dispatched the call.
if ! cast call 0xB20f000000000000000000000000000000000000 "isB20(address)(bool)" \
  0x0000000000000000000000000000000000000001 --rpc-url "${RPC}" >/dev/null; then
  echo "B20 factory did not answer isB20" >&2
  exit 1
fi

feature="$(cast keccak "base.b20_asset")"
activated="$(cast call 0x8453000000000000000000000000000000000001 "isActivated(bytes32)(bool)" "${feature}" --rpc-url "${RPC}")"
if [[ "${activated}" != "true" ]]; then
  admin="$(cast call 0x8453000000000000000000000000000000000001 "admin()(address)" --rpc-url "${RPC}")"
  echo "activating base.b20_asset via ${admin}"
  cast rpc anvil_setBalance "${admin}" 0x3635C9ADC5DEA00000 --rpc-url "${RPC}" >/dev/null
  cast rpc anvil_impersonateAccount "${admin}" --rpc-url "${RPC}" >/dev/null
  cast send 0x8453000000000000000000000000000000000001 "activate(bytes32)" "${feature}" \
    --from "${admin}" --unlocked --rpc-url "${RPC}" >/dev/null
  activated="$(cast call 0x8453000000000000000000000000000000000001 "isActivated(bytes32)(bool)" "${feature}" --rpc-url "${RPC}")"
fi
if [[ "${activated}" != "true" ]]; then
  echo "base.b20_asset is not active" >&2
  exit 1
fi

cat > addresses.env <<EOF
# Written by smoke-fork.sh against ${RPC}
CHAIN_ID=8453
BLOCKS_IN_ONE_SECOND=${delta}
POOL_MANAGER=0x05E73354cFDd6745C338b50BcFDfA3Aa6fA03408
POSITION_MANAGER=0x4b2c77d209d3405f41a037ec6c77f7f5b8e2ca80
QUOTER=0x5e6B8B8AFA7e5CEF6C09dd2A67aBA9FB12C75623
STATE_VIEW=0x571291b572ed32ce6751a2cb2486ebee8defb9b4
PERMIT2=0x000000000022D473030F116dDEE9F6B43aC78BA3
B20_FACTORY=0xB20f000000000000000000000000000000000000
B20_ASSET_ACTIVE=true
SETTLEMENT=0x9008D19f58AAbD9eD0D60971565AA8510560ab41
VAULT_RELAYER=0xC92E8bdf79f0507f65a392b0ab4667716BFE0110
AUTHENTICATOR=0x2c4c28DDBdAc9C5E7055b4C863b72eA0149D8aFE
AUTHENTICATOR_MANAGER=0x6Fb5916c0f57f88004d5b5EB25f6f4D77353a1eD
COMPOSABLE_COW=0xfdaFc9d1902f4e0b84f65F49f244b32b31013b74
MULTICALL3=0xcA11bde05977b3631167028862bE2a173976CA11
ANVIL_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
SMOKE_BLOCK=${block_b}
EOF

echo "smoke ok: chain 8453, ${delta} blocks/s, v4 and B20 factory answered"
echo "wrote ${ROOT}/addresses.env"
