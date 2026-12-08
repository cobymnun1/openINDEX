#!/usr/bin/env node
/**
 * Turn the 100 stock feeds on or off.
 *
 *   node oracles.mjs deploy
 *   node oracles.mjs on
 *   node oracles.mjs off
 *   node oracles.mjs status
 *
 * Each second, one Multicall3 transaction writes every live feed. The move is a
 * Laplace shock: magnitude -ln(U) * 3 bps, fair coin-flip sign, then a 2% pull
 * back toward the deploy anchor. Prices stay inside 0.25x to 4x that anchor.
 */
import { spawn } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import { existsSync, openSync, readFileSync, unlinkSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  createPublicClient,
  createWalletClient,
  http,
  encodeFunctionData,
} from "viem";
import { privateKeyToAccount } from "viem/accounts";

const root = dirname(fileURLToPath(import.meta.url));
const rpc = process.env.ANVIL_RPC || "http://127.0.0.1:8545";
const privateKey =
  process.env.ANVIL_PRIVATE_KEY ||
  "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80";
const multicall = process.env.MULTICALL3 || "0xcA11bde05977b3631167028862bE2a173976CA11";
const pidPath = join(root, "oracles.pid");
const statePath = join(root, "oracles-state.json");
const logPath = join(root, "oracles.log");
const deployedPath = join(root, "deployed.json");

const chain = {
  id: 8453,
  name: "openIndex fork",
  nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
  rpcUrls: { default: { http: [rpc] } },
};

const setRoundAbi = [
  {
    type: "function",
    name: "setRound",
    stateMutability: "nonpayable",
    inputs: [{ name: "answer_", type: "int256" }],
    outputs: [],
  },
];

const aggregateAbi = [
  {
    type: "function",
    name: "aggregate3",
    stateMutability: "payable",
    inputs: [
      {
        name: "calls",
        type: "tuple[]",
        components: [
          { name: "target", type: "address" },
          { name: "allowFailure", type: "bool" },
          { name: "callData", type: "bytes" },
        ],
      },
    ],
    outputs: [
      {
        name: "returnData",
        type: "tuple[]",
        components: [
          { name: "success", type: "bool" },
          { name: "returnData", type: "bytes" },
        ],
      },
    ],
  },
];

function loadDeployed() {
  if (!existsSync(deployedPath)) {
    throw new Error("deployed.json is missing. Run: node oracles.mjs deploy");
  }
  const data = JSON.parse(readFileSync(deployedPath, "utf8"));
  if (!data.stocks || data.stocks.length !== 100) {
    throw new Error("deployed.json does not contain 100 stocks");
  }
  return data.stocks.map((row) => ({
    symbol: row.symbol,
    feed: row.feed,
    anchor: BigInt(row.anchor),
    price: BigInt(row.anchor),
  }));
}

function unit(seed, index, salt) {
  const digest = createHash("sha256")
    .update(seed)
    .update(`${index}:${salt}`)
    .digest();
  const n = digest.readUIntBE(0, 6);
  return (n + 1) / 2 ** 48;
}

function step(stocks, seed) {
  return stocks.map((row, index) => {
    const u = unit(seed, index, "mag");
    const sign = unit(seed, index, "sgn") < 0.5 ? -1 : 1;
    const bps = -Math.log(u) * 3;
    let price = Number(row.price);
    price += (price * bps * sign) / 10_000;
    const anchor = Number(row.anchor);
    price += (anchor - price) * 0.02;
    const lo = anchor * 0.25;
    const hi = anchor * 4;
    price = Math.min(hi, Math.max(lo, price));
    price = Math.max(1, Math.round(price));
    return { ...row, price: BigInt(price) };
  });
}

async function tick(wallet, publicClient, stocks) {
  const seed = randomBytes(32);
  const next = step(stocks, seed);
  const calls = next.map((row) => ({
    target: row.feed,
    allowFailure: false,
    callData: encodeFunctionData({
      abi: setRoundAbi,
      functionName: "setRound",
      args: [row.price],
    }),
  }));
  const hash = await wallet.writeContract({
    address: multicall,
    abi: aggregateAbi,
    functionName: "aggregate3",
    args: [calls],
  });
  const receipt = await publicClient.waitForTransactionReceipt({ hash });
  if (receipt.status !== "success") {
    throw new Error(`price tick reverted: ${hash}`);
  }
  const prices = {};
  for (const row of next) {
    prices[row.symbol] = Number(row.price) / 1e8;
  }
  writeFileSync(
    statePath,
    JSON.stringify(
      {
        updatedAt: new Date().toISOString(),
        tx: hash,
        prices,
      },
      null,
      2
    )
  );
  return next;
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function loop() {
  const account = privateKeyToAccount(privateKey);
  const transport = http(rpc);
  const wallet = createWalletClient({ account, chain, transport });
  const publicClient = createPublicClient({ chain, transport });
  let stocks = loadDeployed();
  process.on("SIGTERM", () => process.exit(0));
  process.on("SIGINT", () => process.exit(0));
  console.log(`oracles on, ${stocks.length} feeds, rpc ${rpc}`);
  while (true) {
    const started = Date.now();
    try {
      stocks = await tick(wallet, publicClient, stocks);
    } catch (error) {
      console.error(error instanceof Error ? error.message : error);
    }
    const wait = Math.max(0, 1000 - (Date.now() - started));
    await sleep(wait);
  }
}

function deploy() {
  const env = {
    ...process.env,
    PATH: `${process.env.HOME}/.foundry/bin:${process.env.PATH}`,
  };
  const result = spawn(
    "forge",
    [
      "script",
      "script/DeployStocks.s.sol:DeployStocks",
      "--rpc-url",
      rpc,
      "--private-key",
      privateKey,
      "--broadcast",
    ],
    { cwd: root, env, stdio: "inherit" }
  );
  result.on("exit", (code) => process.exit(code ?? 1));
}

function readPid() {
  if (!existsSync(pidPath)) return null;
  const pid = Number(readFileSync(pidPath, "utf8"));
  if (!Number.isInteger(pid) || pid <= 0) return null;
  return pid;
}

function alive(pid) {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

function on() {
  if (process.env.ORACLES_CHILD === "1") {
    loop();
    return;
  }
  const existing = readPid();
  if (existing && alive(existing)) {
    console.error(`oracles already running (pid ${existing})`);
    process.exit(1);
  }
  loadDeployed();
  const logFd = openSync(logPath, "w");
  const child = spawn(process.execPath, [fileURLToPath(import.meta.url), "on"], {
    cwd: root,
    detached: true,
    stdio: ["ignore", logFd, logFd],
    env: { ...process.env, ORACLES_CHILD: "1" },
  });
  child.unref();
  writeFileSync(pidPath, `${child.pid}\n`);
  console.log(`oracles started pid ${child.pid}`);
}

function off() {
  const pid = readPid();
  if (!pid || !alive(pid)) {
    if (existsSync(pidPath)) unlinkSync(pidPath);
    console.log("oracles are off");
    return;
  }
  process.kill(pid, "SIGTERM");
  unlinkSync(pidPath);
  console.log(`oracles stopped pid ${pid}`);
}

function status() {
  const pid = readPid();
  const running = pid ? alive(pid) : false;
  console.log(running ? `on pid ${pid}` : "off");
  if (!existsSync(statePath)) {
    console.log("no ticks yet");
    return;
  }
  const state = JSON.parse(readFileSync(statePath, "utf8"));
  const names = Object.keys(state.prices);
  console.log(`last tick ${state.updatedAt} tx ${state.tx} feeds ${names.length}`);
  for (const name of names.slice(0, 8)) {
    console.log(`  ${name} ${state.prices[name]}`);
  }
}

const command = process.argv[2];
if (command === "deploy") deploy();
else if (command === "on") on();
else if (command === "off") off();
else if (command === "status") status();
else {
  console.error("usage: node oracles.mjs deploy|on|off|status");
  process.exit(1);
}
