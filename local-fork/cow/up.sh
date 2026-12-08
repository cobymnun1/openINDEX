#!/usr/bin/env bash
# Start the mock orderbook and the Composable CoW watch tower. Does not start anvil or the oracles.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${ROOT}"
export PATH="${HOME}/.foundry/bin:${PATH}"

RPC="${ANVIL_RPC:-http://127.0.0.1:8545}"
WATCH_TOWER="${WATCH_TOWER_ROOT:-/mnt/provenant_data/watch-tower}"
ORDERBOOK="${DUTCH_COW_ROOT:-/mnt/provenant_data/Dutch_Cow}/local/mock-orderbook.js"

if [[ ! -f cow-addresses.env ]]; then
  echo "run setup-cow.sh first" >&2
  exit 1
fi
# shellcheck disable=SC1091
source cow-addresses.env

if [[ -f orderbook.pid ]] && kill -0 "$(cat orderbook.pid)" 2>/dev/null; then
  echo "mock orderbook already running (pid $(cat orderbook.pid))" >&2
  exit 1
fi
if [[ -f watchtower.pid ]] && kill -0 "$(cat watchtower.pid)" 2>/dev/null; then
  echo "watch tower already running (pid $(cat watchtower.pid))" >&2
  exit 1
fi

cast chain-id --rpc-url "${RPC}" >/dev/null
block="${SETCODE_BLOCK:-$(cast block-number --rpc-url "${RPC}")}"

jq -n --argjson block "${block}" \
  '{networks:[{name:"base",rpc:"http://127.0.0.1:8545",deploymentBlock:$block,orderBookApi:"http://127.0.0.1:3001/api/v1",pageSize:0,filterPolicy:{defaultAction:"ACCEPT"}}]}' \
  > config.json

touch orders.jsonl
set -m
PORT=3001 ORDER_LOG="${ROOT}/orders.jsonl" \
  node "${ORDERBOOK}" > orderbook.log 2>&1 &
echo $! > orderbook.pid

rm -rf watchtower-database
(
  cd "${WATCH_TOWER}"
  LOG_LEVEL=INFO yarn cli run \
    --config-path "${ROOT}/config.json" \
    --database-path "${ROOT}/watchtower-database" \
    --api-port 8080 \
    --silent
) > watchtower.log 2>&1 &
echo $! > watchtower.pid
set +m

for _ in $(seq 1 30); do
  if grep -q "Mock orderbook listening" orderbook.log 2>/dev/null; then
    break
  fi
  sleep 0.2
done

echo "orderbook pid $(cat orderbook.pid) on :3001"
echo "watch tower pid $(cat watchtower.pid) on :8080 from block ${block}"
echo "logs: ${ROOT}/orderbook.log ${ROOT}/watchtower.log"
