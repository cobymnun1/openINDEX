#!/usr/bin/env node
// Local deploy page. The key stays in the Foundry keystore. The password is used once and not stored.
import http from "node:http";
import { spawn } from "node:child_process";
import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, "..", "..");
const deployDir = join(root, "deploy");
const port = Number(process.env.DEPLOY_UI_PORT || 8790);
const account = process.env.ACCOUNT || "openindex";
const deployer = "0xbf67b0b985033423dff44a26991544e842ce41d4";
const fee = "0x785fAA8D709D7CaAD63d5FbDB750D4a22600d30d";

const usdcAddress = "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913";
const stokAddress = "0xb200000000000000000000e60Ed3D3087480e67a";
const vaultAddress = "0x3502dAde862A318945A40eE93796d8548b3aF324";

function units(raw, decimals) {
  const base = 10n ** BigInt(decimals);
  const frac = (raw % base).toString().padStart(decimals, "0").slice(0, 6);
  return `${raw / base}.${frac}`;
}

function usdcToRaw(text) {
  const m = /^(\d+)(?:\.(\d{1,6}))?$/.exec(String(text || "").trim());
  if (!m) throw new Error("enter a USDC amount like 25 or 25.5");
  const raw = BigInt(m[1]) * 1_000_000n + BigInt((m[2] || "").padEnd(6, "0") || "0");
  if (raw === 0n) throw new Error("amount must be above 0");
  return raw.toString();
}

function envFile(path) {
  if (!existsSync(path)) return {};
  const out = {};
  for (const line of readFileSync(path, "utf8").split("\n")) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const i = trimmed.indexOf("=");
    if (i === -1) continue;
    out[trimmed.slice(0, i)] = trimmed.slice(i + 1);
  }
  return out;
}

function rpc() {
  return envFile(join(deployDir, "base.env")).BASE_RPC_URL || "https://mainnet.base.org";
}

async function rpcCall(method, params) {
  const res = await fetch(rpc(), {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }),
  });
  const body = await res.json();
  if (body.error) throw new Error(body.error.message || "rpc");
  return body.result;
}

async function state() {
  const base = envFile(join(deployDir, "base.env"));
  const deployed = envFile(join(deployDir, "addresses.env"));
  let balance = null;
  let error = null;
  try {
    const wei = BigInt(await rpcCall("eth_getBalance", [deployer, "latest"]));
    const whole = wei / 10n ** 18n;
    const frac = (wei % 10n ** 18n).toString().padStart(18, "0").slice(0, 6);
    balance = `${whole}.${frac}`;
  } catch (err) {
    error = String(err.message || err);
  }
  const out = {
    deployer,
    fee,
    balance,
    error,
    auctioneer: base.AUCTIONEER || "",
    poolManager: base.POOL_MANAGER || "",
    deployed,
    rpcSet: Boolean(base.BASE_RPC_URL),
    usdcRegistered: false,
    nextIndexId: null,
    nftOwner: null,
    routerCode: null,
    usdcBalance: null,
    stokBalance: null,
    auctionValidFor: null,
  };
  try {
    const usdc = "833589fcd6edb6e08f4c7c32d4f71b54bda02913";
    const priced = await rpcCall("eth_call", [{
      to: "0x34379042e32b55fBCA6a9502560148f8cA62d59d",
      data: "0xe31d325e" + usdc.padStart(64, "0"),
    }, "latest"]);
    const source = "0x" + priced.slice(2).slice(64, 128).slice(24);
    out.usdcRegistered = source !== "0x" + "0".repeat(40);
    const next = await rpcCall("eth_call", [{
      to: "0x9107F0C94291b5014b4856A1D9661509A8Fb8f88",
      data: "0x4d71fd28",
    }, "latest"]);
    out.nextIndexId = Number(BigInt(next));
    if (out.nextIndexId > 0) {
      const owner = await rpcCall("eth_call", [{
        to: "0xba01D14001c51D44AB63199A89F712F5F3F6f760",
        data: "0x6352211e" + "0".repeat(64),
      }, "latest"]);
      out.nftOwner = "0x" + owner.slice(-40);
    }
  } catch (err) {
    out.error = out.error || String(err.message || err);
  }
  try {
    const balanceOf = "0x70a08231" + deployer.slice(2).padStart(64, "0");
    const usdcRaw = BigInt(await rpcCall("eth_call", [{ to: usdcAddress, data: balanceOf }, "latest"]));
    const stokRaw = BigInt(await rpcCall("eth_call", [{ to: stokAddress, data: balanceOf }, "latest"]));
    out.usdcBalance = units(usdcRaw, 6);
    out.stokBalance = units(stokRaw, 18);
    out.usdcRaw = usdcRaw.toString();
    out.stokRaw = stokRaw.toString();
  } catch (err) {
    out.error = out.error || String(err.message || err);
  }
  try {
    const slot3 = BigInt(await rpcCall("eth_getStorageAt", [vaultAddress, "0x3", "latest"]));
    out.auctionValidFor = Number((slot3 >> 192n) & 0xffffn);
  } catch (err) {
    out.error = out.error || String(err.message || err);
  }
  if (deployed.ROUTER) {
    try {
      const code = await rpcCall("eth_getCode", [deployed.ROUTER, "latest"]);
      out.routerCode = (code.length - 2) / 2;
    } catch (err) {
      out.error = out.error || String(err.message || err);
    }
  }
  return out;
}

function runForge(step, password, extra = {}) {
  const base = envFile(join(deployDir, "base.env"));
  const deployed = envFile(join(deployDir, "addresses.env"));
  if (!base.BASE_RPC_URL) return Promise.reject(new Error("set BASE_RPC_URL in deploy/base.env"));
  if (step === "factory" && !base.AUCTIONEER) return Promise.reject(new Error("set AUCTIONEER in deploy/base.env first"));
  if (step === "hook" && deployed.HOOK) return Promise.reject(new Error("hook is already deployed"));
  if (step === "router" && deployed.ROUTER) return Promise.reject(new Error("router is already deployed"));
  const scripts = {
    hook: "deploy/Deploy.s.sol:DeployHookOracleNft",
    factory: "deploy/Deploy.s.sol:DeployFactory",
    feeds: "deploy/oracle/RegisterFeeds.s.sol:RegisterFeeds",
    usdc: "deploy/oracle/RegisterUsdc.s.sol:RegisterUsdc",
    basestock: "deploy/oracle/CreateBaseStock.s.sol:CreateBaseStock",
    nft: "deploy/oracle/SendManagerNft.s.sol:SendManagerNft",
    router: "deploy/router/DeployRouter.s.sol:DeployRouter",
    buy: "deploy/router/BuyStok.s.sol:BuyStok",
    sendstok: "deploy/router/SendStok.s.sol:SendStok",
    window: "deploy/vault/UpdateAuctionWindow.s.sol:UpdateAuctionWindow",
  };
  const script = scripts[step];
  const dir = mkdtempSync(join(tmpdir(), "openindex-"));
  const passPath = join(dir, "pass");
  writeFileSync(passPath, password, { mode: 0o600 });
  chmodSync(passPath, 0o600);
  const childEnv = {
    ...process.env,
    PATH: `${process.env.HOME}/.foundry/bin:${process.env.PATH || ""}`,
    ...base,
    ...deployed,
    ...extra,
  };
  delete childEnv.ETH_PASSWORD;
  return new Promise((resolve) => {
    const child = spawn(
      "forge",
      [
        "script",
        script,
        "--rpc-url",
        base.BASE_RPC_URL,
        "--account",
        account,
        "--password-file",
        passPath,
        "--broadcast",
        "--slow",
      ],
      { cwd: root, env: childEnv }
    );
    let out = "";
    child.stdout.on("data", (chunk) => { out += chunk; });
    child.stderr.on("data", (chunk) => { out += chunk; });
    child.on("close", (code) => {
      rmSync(dir, { recursive: true, force: true });
      const text = out.replace(password, "••••");
      resolve({ ok: code === 0, code, log: text.split("\n").slice(-40).join("\n"), deployed: envFile(join(deployDir, "addresses.env")) });
    });
  });
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on("data", (chunk) => chunks.push(chunk));
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    req.on("error", reject);
  });
}

const page = `<!doctype html>
<meta charset="utf-8">
<title>openIndex deploy</title>
<style>
  body { font: 15px/1.45 ui-monospace, monospace; margin: 24px; background: #111; color: #e8e8e8; max-width: 760px; }
  h1 { font-size: 18px; margin: 0 0 8px; }
  .label { color: #888; font-size: 11px; text-transform: uppercase; margin-top: 16px; }
  .addr { word-break: break-all; }
  button { background: #243024; color: #e8e8e8; border: 1px solid #3a5a3a; padding: 8px 14px; font: inherit; cursor: pointer; }
  button:disabled { opacity: 0.45; cursor: default; }
  input { background: #1c1c1c; color: #e8e8e8; border: 1px solid #333; padding: 8px; font: inherit; width: 280px; }
  pre { white-space: pre-wrap; background: #1c1c1c; padding: 12px; min-height: 80px; }
  .bad { color: #f88; } .ok { color: #8d8; }
  ol { padding-left: 18px; }
</style>
<h1>openIndex on Base</h1>
<p>The key stays in the Foundry keystore. This page only sends the password to this computer, for the one deploy you click.</p>
<div class="label">deployer</div>
<div class="addr" id="deployer"></div>
<div class="label">balance</div>
<div id="balance">…</div>
<div class="label">fee recipient</div>
<div class="addr">${fee}</div>
<div class="label">order</div>
<ol>
  <li>Deploy the hook, the index-0 oracle, and the manager NFT.</li>
  <li>Put the Dutch Cow auctioneer in deploy/base.env.</li>
  <li>Deploy the factory. Do not send anything else from this account between the two steps.</li>
  <li>Register the 34 stock feeds on the index-0 oracle.</li>
  <li>Register USDC with the Chainlink USDC/USD feed.</li>
  <li>Deploy StocksOnBase (STOK). Thirty percent reserve band, 75 block auctions.</li>
  <li>Send the management NFT to the fee recipient.</li>
  <li>Deploy the shared swap router. Users approve it and call swap. It is deployed once.</li>
  <li>Seed buy: send USDC to the deployer, enter an amount, buy STOK through the router.</li>
  <li>Send the deployer's STOK to the fee recipient.</li>
  <li>Auction window: send management NFT 0 to the deployer, set auctionValidFor to 900 blocks, then send the NFT back with "send management NFT".</li>
</ol>
<div class="label">auction window / NFT 0 holder</div>
<div class="addr" id="window-state">…</div>
<div class="label">deployer USDC / STOK</div>
<div id="tokens">…</div>
<form id="go">
  <input id="password" type="password" placeholder="keystore password" autocomplete="current-password">
  <button id="hook" type="submit" value="hook">deploy hook</button>
  <button id="factory" type="submit" value="factory">deploy factory</button>
  <button id="feeds" type="submit" value="feeds">register feeds</button>
  <button id="usdc" type="submit" value="usdc">register usdc</button>
  <button id="basestock" type="submit" value="basestock">deploy StocksOnBase</button>
  <button id="nft" type="submit" value="nft">send management NFT</button>
  <button id="router" type="submit" value="router">deploy swap router</button>
  <div class="label">seed buy, USDC</div>
  <input id="amount" type="text" inputmode="decimal" placeholder="USDC amount, e.g. 25">
  <button id="buy" type="submit" value="buy">buy STOK</button>
  <button id="window" type="submit" value="window">set auctions to 900 blocks</button>
  <button id="sendstok" type="submit" value="sendstok">send STOK to ${fee.slice(0, 6)}…${fee.slice(-4)}</button>
</form>
<div class="label">swap router</div>
<div class="addr" id="router-state">not deployed</div>
<pre id="log"></pre>
<script>
async function refresh() {
  const res = await fetch('/api/state');
  const s = await res.json();
  document.getElementById('deployer').textContent = s.deployer;
  document.getElementById('balance').textContent = s.balance == null ? s.error : (s.balance + ' ETH');
  document.getElementById('hook').disabled = Boolean(s.deployed && s.deployed.HOOK);
  document.getElementById('factory').disabled = !s.auctioneer || !(s.deployed && s.deployed.HOOK);
  document.getElementById('feeds').disabled = !(s.deployed && s.deployed.HOOK);
  document.getElementById('usdc').disabled = !(s.deployed && s.deployed.HOOK) || s.usdcRegistered;
  document.getElementById('basestock').disabled = s.usdcRegistered !== true || s.nextIndexId !== 0;
  document.getElementById('nft').disabled = !s.nftOwner || s.nftOwner.toLowerCase() !== s.deployer.toLowerCase();
  document.getElementById('tokens').textContent = s.usdcBalance == null ? '…' : (s.usdcBalance + ' USDC / ' + s.stokBalance + ' STOK');
  document.getElementById('buy').disabled = !(s.deployed && s.deployed.ROUTER) || !s.usdcRaw || s.usdcRaw === '0';
  document.getElementById('sendstok').disabled = !s.stokRaw || s.stokRaw === '0';
  const holdsNft = Boolean(s.nftOwner) && s.nftOwner.toLowerCase() === s.deployer.toLowerCase();
  document.getElementById('window-state').textContent = (s.auctionValidFor == null ? '…' : s.auctionValidFor + ' blocks') + ' / ' + (s.nftOwner || '…') + (holdsNft ? ' (deployer)' : '');
  document.querySelector('button#window').disabled = !holdsNft || s.auctionValidFor === 900;
  const router = s.deployed && s.deployed.ROUTER;
  document.getElementById('router').disabled = !(s.deployed && s.deployed.HOOK) || Boolean(router);
  document.getElementById('router-state').textContent = !router ? 'not deployed'
    : router + (s.routerCode ? ' (' + s.routerCode + ' bytes of code)' : ' (no code at this address)');
  if (s.deployed && s.deployed.HOOK) {
    document.getElementById('log').textContent = Object.entries(s.deployed).map(([k,v]) => k + '=' + v).join('\\n');
  }
}
document.getElementById('go').addEventListener('submit', async (event) => {
  event.preventDefault();
  const step = event.submitter.value;
  const password = document.getElementById('password').value;
  const log = document.getElementById('log');
  if (!password) { log.textContent = 'enter the keystore password'; log.className = 'bad'; return; }
  log.className = '';
  log.textContent = 'deploying ' + step + '… this can take a few minutes';
  document.getElementById('hook').disabled = true;
  document.getElementById('factory').disabled = true;
  document.getElementById('feeds').disabled = true;
  document.getElementById('usdc').disabled = true;
  document.getElementById('basestock').disabled = true;
  document.getElementById('nft').disabled = true;
  document.getElementById('router').disabled = true;
  document.getElementById('buy').disabled = true;
  document.getElementById('sendstok').disabled = true;
  document.querySelector('button#window').disabled = true;
  const res = await fetch('/api/deploy', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ step, password, amount: document.getElementById('amount').value }),
  });
  const body = await res.json();
  log.className = body.ok ? 'ok' : 'bad';
  log.textContent = body.error || body.log || 'done';
  document.getElementById('password').value = '';
  refresh();
});
refresh();
setInterval(refresh, 15000);
</script>
`;

const server = http.createServer(async (req, res) => {
  if (req.url.startsWith("/api/state")) {
    const body = JSON.stringify(await state());
    res.writeHead(200, { "content-type": "application/json", "cache-control": "no-store" });
    res.end(body);
    return;
  }
  if (req.method === "POST" && req.url.startsWith("/api/deploy")) {
    try {
      const body = JSON.parse(await readBody(req));
      if (!["hook", "factory", "feeds", "usdc", "basestock", "nft", "router", "buy", "sendstok", "window"].includes(body.step)) throw new Error("unknown step");
      if (!body.password) throw new Error("password");
      const extra = body.step === "buy" ? { BUY_USDC: usdcToRaw(body.amount) } : {};
      const result = await runForge(body.step, String(body.password), extra);
      res.writeHead(200, { "content-type": "application/json", "cache-control": "no-store" });
      res.end(JSON.stringify(result));
    } catch (err) {
      res.writeHead(200, { "content-type": "application/json", "cache-control": "no-store" });
      res.end(JSON.stringify({ ok: false, error: String(err.message || err) }));
    }
    return;
  }
  res.writeHead(200, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
  res.end(page);
});

server.listen(port, "127.0.0.1", () => {
  console.log(`deploy ui http://127.0.0.1:${port}`);
});
