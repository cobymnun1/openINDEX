#!/usr/bin/env bash
# Fork the latest Base Sepolia head and mine Denim full blocks every 200ms.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
export PATH="${HOME}/.foundry/bin:${PATH}"

if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

: "${BASE_SEPOLIA_RPC_URL:?Set BASE_SEPOLIA_RPC_URL in local-fork/.env}"

PORT="${PORT:-8545}"
RPC="http://127.0.0.1:${PORT}"

if [[ -f anvil.pid ]] && kill -0 "$(cat anvil.pid)" 2>/dev/null; then
  echo "fork already running (pid $(cat anvil.pid))" >&2
  exit 1
fi

if ss -ltn | awk '{print $4}' | grep -Eq ":${PORT}$"; then
  echo "port ${PORT} is already in use" >&2
  exit 1
fi

nohup anvil \
  --fork-url "${BASE_SEPOLIA_RPC_URL}" \
  --hardfork base:Denim \
  --chain-id 8453 \
  --block-time 0.2 \
  --port "${PORT}" \
  --host 127.0.0.1 \
  > anvil.log 2>&1 &
echo $! > anvil.pid

for _ in $(seq 1 180); do
  if cast chain-id --rpc-url "${RPC}" >/dev/null 2>&1; then
    echo "fork up pid $(cat anvil.pid) rpc ${RPC} chain $(cast chain-id --rpc-url "${RPC}")"
    exit 0
  fi
  if ! kill -0 "$(cat anvil.pid)" 2>/dev/null; then
    echo "anvil exited. last log lines:" >&2
    tail -n 40 anvil.log >&2 || true
    exit 1
  fi
  sleep 1
done

echo "anvil did not answer on ${RPC} within 180s. see anvil.log" >&2
exit 1
