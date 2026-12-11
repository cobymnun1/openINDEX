#!/usr/bin/env bash
# Deploy openIndex to Base with a Foundry keystore. The key is never passed on the command line.
#   ./deploy.sh wallet     encrypt a key into ~/.foundry/keystores
#   ./deploy.sh hook       hook, index-0 oracle, manager NFT
#   ./deploy.sh factory    factory and setFactory
#   ./deploy.sh router     the shared IndexSwapRouter, appended to addresses.env as ROUTER
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"
export PATH="${HOME}/.foundry/bin:${PATH}"

ENV_FILE="${ROOT}/deploy/base.env"
if [[ ! -f "${ENV_FILE}" ]]; then
  echo "missing deploy/base.env" >&2
  exit 1
fi
set -a
# shellcheck disable=SC1090
source "${ENV_FILE}"
set +a

ACCOUNT="${ACCOUNT:-openindex}"
RPC="${BASE_RPC_URL:-}"

need_rpc() {
  if [[ -z "${RPC}" ]]; then
    echo "set BASE_RPC_URL in deploy/base.env" >&2
    exit 1
  fi
}

case "${1:-}" in
  wallet)
    echo "Foundry will ask for the private key once, then a password."
    echo "The encrypted key is stored in ~/.foundry/keystores/${ACCOUNT}."
    exec cast wallet import "${ACCOUNT}" --interactive
    ;;
  address)
    exec cast wallet address --account "${ACCOUNT}"
    ;;
  hook)
    need_rpc
    forge script deploy/Deploy.s.sol:DeployHookOracleNft \
      --rpc-url "${RPC}" \
      --account "${ACCOUNT}" \
      --broadcast \
      --slow
    ;;
  factory)
    need_rpc
    if [[ -z "${AUCTIONEER:-}" ]]; then
      echo "set AUCTIONEER in deploy/base.env to the mainnet Dutch Cow auctioneer" >&2
      exit 1
    fi
    if [[ ! -f deploy/addresses.env ]]; then
      echo "run ./deploy.sh hook first" >&2
      exit 1
    fi
    set -a
    # shellcheck disable=SC1091
    source deploy/addresses.env
    set +a
    forge script deploy/Deploy.s.sol:DeployFactory \
      --rpc-url "${RPC}" \
      --account "${ACCOUNT}" \
      --broadcast \
      --slow
    ;;
  router)
    need_rpc
    if [[ -f deploy/addresses.env ]]; then
      set -a
      # shellcheck disable=SC1091
      source deploy/addresses.env
      set +a
    fi
    forge script deploy/router/DeployRouter.s.sol:DeployRouter \
      --rpc-url "${RPC}" \
      --account "${ACCOUNT}" \
      --broadcast \
      --slow
    ;;
  *)
    echo "usage: ./deploy.sh wallet|address|hook|factory|router" >&2
    exit 1
    ;;
esac
