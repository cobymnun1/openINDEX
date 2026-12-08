#!/usr/bin/env bash
# Deploy ComposableCoW against the forked settlement, copy it onto the Base address
# the watch tower polls, authorize anvil account 0, and deploy the Dutch auctioneer.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FORK="$(cd "${ROOT}/.." && pwd)"
DUTCH="${DUTCH_COW_ROOT:-/mnt/provenant_data/Dutch_Cow}"
export PATH="${HOME}/.foundry/bin:${PATH}"

RPC="${ANVIL_RPC:-http://127.0.0.1:8545}"
KEY="${ANVIL_PRIVATE_KEY:-0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80}"
SETTLEMENT="${SETTLEMENT:-0x9008D19f58AAbD9eD0D60971565AA8510560ab41}"
COMPOSABLE_COW="${COMPOSABLE_COW:-0xfdaFc9d1902f4e0b84f65F49f244b32b31013b74}"
AUTHENTICATOR="${AUTHENTICATOR:-0x2c4c28DDBdAc9C5E7055b4C863b72eA0149D8aFE}"
MANAGER="${AUTHENTICATOR_MANAGER:-0x6Fb5916c0f57f88004d5b5EB25f6f4D77353a1eD}"
SOLVER="${ANVIL_ADDRESS:-0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266}"

if [[ -f "${ROOT}/cow-addresses.env" && "${FORCE:-}" != "1" ]]; then
  echo "cow-addresses.env already exists. Re-run with FORCE=1 after a fresh fork." >&2
  exit 1
fi

cast chain-id --rpc-url "${RPC}" >/dev/null

onchain_manager="$(cast call "${AUTHENTICATOR}" "manager()(address)" --rpc-url "${RPC}")"
if [[ "${onchain_manager,,}" != "${MANAGER,,}" ]]; then
  echo "authenticator manager is ${onchain_manager}, expected ${MANAGER}" >&2
  exit 1
fi

log="$(mktemp)"
trap 'rm -f "${log}"' EXIT
(
  cd "${DUTCH}"
  SETTLEMENT="${SETTLEMENT}" forge script script/DeployAuctioneer.s.sol:DeployComposableCoW \
    --rpc-url "${RPC}" \
    --private-key "${KEY}" \
    --broadcast
) | tee "${log}"

deployed="$(grep -i 'composableCow' "${log}" | grep -oE '0x[0-9a-fA-F]{40}' | tail -n 1)"
if [[ -z "${deployed}" ]]; then
  echo "could not read the deployed ComposableCoW address" >&2
  exit 1
fi

code="$(cast code "${deployed}" --rpc-url "${RPC}")"
if [[ "${code}" == "0x" || -z "${code}" ]]; then
  echo "deployed ComposableCoW at ${deployed} has no code" >&2
  exit 1
fi
cast rpc anvil_setCode "${COMPOSABLE_COW}" "${code}" --rpc-url "${RPC}" >/dev/null

deployed_domain="$(cast call "${COMPOSABLE_COW}" "domainSeparator()(bytes32)" --rpc-url "${RPC}")"
settlement_domain="$(cast call "${SETTLEMENT}" "domainSeparator()(bytes32)" --rpc-url "${RPC}")"
if [[ "${deployed_domain}" != "${settlement_domain}" ]]; then
  echo "domain separator mismatch" >&2
  echo "composable ${deployed_domain}" >&2
  echo "settlement ${settlement_domain}" >&2
  exit 1
fi

solver_flag="$(cast call "${AUTHENTICATOR}" "isSolver(address)(bool)" "${SOLVER}" --rpc-url "${RPC}")"
if [[ "${solver_flag}" != "true" ]]; then
  cast rpc anvil_setBalance "${MANAGER}" 0x3635C9ADC5DEA00000 --rpc-url "${RPC}" >/dev/null
  cast rpc anvil_impersonateAccount "${MANAGER}" --rpc-url "${RPC}" >/dev/null
  cast send "${AUTHENTICATOR}" "addSolver(address)" "${SOLVER}" \
    --from "${MANAGER}" --unlocked --rpc-url "${RPC}" >/dev/null
fi

(
  cd "${DUTCH}"
  COMPOSABLE_COW="${COMPOSABLE_COW}" SETTLEMENT="${SETTLEMENT}" \
    forge script script/DeployAuctioneer.s.sol:DeployAuctioneer \
    --rpc-url "${RPC}" \
    --private-key "${KEY}" \
    --broadcast
) | tee "${log}"

handler="$(grep -E 'handler' "${log}" | grep -oE '0x[0-9a-fA-F]{40}' | tail -n 1)"
auctioneer="$(grep -E 'auctioneer' "${log}" | grep -oE '0x[0-9a-fA-F]{40}' | tail -n 1)"
implementation="$(grep -E 'implementation' "${log}" | grep -oE '0x[0-9a-fA-F]{40}' | tail -n 1)"
vault_relayer="$(grep -E 'vaultRelayer' "${log}" | grep -oE '0x[0-9a-fA-F]{40}' | tail -n 1)"
if [[ -z "${handler}" || -z "${auctioneer}" ]]; then
  echo "could not read handler and auctioneer addresses" >&2
  exit 1
fi

block="$(cast block-number --rpc-url "${RPC}")"
cat > "${ROOT}/cow-addresses.env" <<EOF
SETTLEMENT=${SETTLEMENT}
COMPOSABLE_COW=${COMPOSABLE_COW}
COMPOSABLE_COW_DEPLOYED=${deployed}
AUTHENTICATOR=${AUTHENTICATOR}
AUTHENTICATOR_MANAGER=${MANAGER}
SOLVER=${SOLVER}
HANDLER=${handler}
AUCTIONEER=${auctioneer}
IMPLEMENTATION=${implementation}
VAULT_RELAYER=${vault_relayer}
SETCODE_BLOCK=${block}
ANVIL_RPC=${RPC}
EOF

echo "ComposableCoW ${COMPOSABLE_COW}"
echo "handler ${handler}"
echo "auctioneer ${auctioneer}"
echo "setCode block ${block}"
echo "wrote ${ROOT}/cow-addresses.env"
