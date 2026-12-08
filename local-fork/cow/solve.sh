#!/usr/bin/env bash
# Settle the newest posted order through Dutch_Cow/local/solve.js.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DUTCH="${DUTCH_COW_ROOT:-/mnt/provenant_data/Dutch_Cow}"
export PATH="${HOME}/.foundry/bin:${PATH}"

if [[ ! -f "${ROOT}/cow-addresses.env" ]]; then
  echo "run setup-cow.sh first" >&2
  exit 1
fi
# shellcheck disable=SC1091
source "${ROOT}/cow-addresses.env"

export ANVIL_RPC="${ANVIL_RPC:-http://127.0.0.1:8545}"
export ANVIL_PRIVATE_KEY="${ANVIL_PRIVATE_KEY:-0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80}"
export SETTLEMENT
export ORDER_LOG="${ORDER_LOG:-${ROOT}/orders.jsonl}"

exec node "${DUTCH}/local/solve.js" "$@"
