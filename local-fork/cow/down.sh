#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${ROOT}"

stop_pid() {
  local name="$1"
  local file="$2"
  if [[ ! -f "${file}" ]]; then
    echo "${name} is not running"
    return
  fi
  local pid
  pid="$(cat "${file}")"
  if kill -0 "${pid}" 2>/dev/null; then
    kill -- "-${pid}" 2>/dev/null || kill "${pid}" 2>/dev/null || true
    for _ in $(seq 1 20); do
      kill -0 "${pid}" 2>/dev/null || break
      sleep 0.2
    done
    if kill -0 "${pid}" 2>/dev/null; then
      kill -9 -- "-${pid}" 2>/dev/null || kill -9 "${pid}" 2>/dev/null || true
    fi
    echo "stopped ${name} pid ${pid}"
  else
    echo "${name} pid ${pid} was not running"
  fi
  rm -f "${file}"
}

stop_pid "watch tower" watchtower.pid
stop_pid "mock orderbook" orderbook.pid
