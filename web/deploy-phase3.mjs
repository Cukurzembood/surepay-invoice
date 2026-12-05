// Phase 3 deployment for SurePay Invoice on Aevum testnet (chain 44005).
// Runs from web/ so `viem` resolves from web/node_modules. Talks to the public
// RPC directly via Node fetch (forge/cast TLS fails through this VM's egress).
// Checkpointed: progress is saved to deployments-testnet.json after every
// step and re-runs skip finished steps, so a retry wrapper can resume safely.
// Keys are read from ~/.aevum/*.key and never printed.
import { createPublicClient, createWalletClient, http, parseEther, defineChain } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { homedir } from "node:os";
import path from "node:path";

const RPC = "https://rpc-test.qday.info";
const TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483";
const MERCHANT = "0xeD1Afc53CecA2651c77e2B1A7d3fd7986444bd8f";
const PAYER = "0x2Dc7B134b99B8eBcD670225Ebe40638CDf06f3Bd";
const PAYEE_NAME = "SurePay Demo Store";
const STATE = path.join(homedir(), "workspace/aevum/deployments-testnet.json");
const OUT = path.join(homedir(), "workspace/aevum/contracts/out");

const chain = defineChain({
  id: 44005,
  name: "Aevum Testnet",
  nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 },
  rpcUrls: { default: { http: [RPC] } },
});

const transport = http(RPC, { timeout: 120_000, retryCount: 8, retryDelay: 4_000 });
const pub = createPublicClient({ chain, transport });

function keyOf(name) {
  const raw = readFileSync(path.join(homedir(), `.aevum/${name}.key`), "utf8").trim();
  return raw.startsWith("0x") ? raw : `0x${raw}`;
}
const deployer = privateKeyToAccount(keyOf("deployer"));
const merchantAcc = privateKeyToAccount(keyOf("merchant"));
const deployerWallet = createWalletClient({ account: deployer, chain, transport });
const merchantWallet = createWalletClient({ account: merchantAcc, chain, transport });

function artifact(name) {
  const j = JSON.parse(readFileSync(path.join(OUT, `${name}.sol/${name}.json`), "utf8"));
  return { abi: j.abi, bytecode: typeof j.bytecode === "string" ? j.bytecode : j.bytecode.object };
}

const state = existsSync(STATE) ? JSON.parse(readFileSync(STATE, "utf8")) : {};
function save() {
  writeFileSync(STATE, JSON.stringify(state, null, 2));
  console.log("[state]", JSON.stringify(state));
}
async function deployed(addr) {
  if (!addr) return false;
  const code = await pub.getCode({ address: addr });
  return !!code && code !== "0x";
}

const ERC20 = [
  { type: "function", name: "transfer", stateMutability: "nonpayable", inputs: [{ name: "to", type: "address" }, { name: "amount", type: "uint256" }], outputs: [{ type: "bool" }] },
];

async function main() {
  console.log("deployer", deployer.address);

  if (!(await deployed(state.checkout))) {
    const a = artifact("Checkout");
    const hash = await deployerWallet.deployContract({ abi: a.abi, bytecode: a.bytecode, args: [TUSD8, MERCHANT] });
    const rc = await pub.waitForTransactionReceipt({ hash, timeout: 600_000 });
    state.checkout = rc.contractAddress; state.checkoutTx = hash; save();
  }
  console.log("Checkout", state.checkout);

  if (!(await deployed(state.payeeBook))) {
    const a = artifact("PayeeBook");
    const hash = await deployerWallet.deployContract({ abi: a.abi, bytecode: a.bytecode, args: [] });
    const rc = await pub.waitForTransactionReceipt({ hash, timeout: 600_000 });
    state.payeeBook = rc.contractAddress; state.payeeBookTx = hash; save();
  }
  console.log("PayeeBook", state.payeeBook);

  if (!(await deployed(state.invoiceGate))) {
    const a = artifact("InvoiceGate");
    const hash = await deployerWallet.deployContract({ abi: a.abi, bytecode: a.bytecode, args: [state.checkout] });
    const rc = await pub.waitForTransactionReceipt({ hash, timeout: 600_000 });
    state.invoiceGate = rc.contractAddress; state.invoiceGateTx = hash; save();
  }
  console.log("InvoiceGate", state.invoiceGate);

  if (!state.merchantFunded) {
    const hash = await deployerWallet.sendTransaction({ to: MERCHANT, value: parseEther("0.05") });
    await pub.waitForTransactionReceipt({ hash, timeout: 600_000 });
    state.merchantFunded = hash; save();
  }
  console.log("merchant funded", state.merchantFunded);

  if (!state.payeeRegistered) {
    const pb = artifact("PayeeBook");
    const hash = await merchantWallet.writeContract({ address: state.payeeBook, abi: pb.abi, functionName: "register", args: [PAYEE_NAME] });
    await pub.waitForTransactionReceipt({ hash, timeout: 600_000 });
    state.payeeRegistered = hash; save();
  }
  console.log("payee registered", state.payeeRegistered);

  if (!state.payerFunded) {
    const hash = await deployerWallet.writeContract({ address: TUSD8, abi: ERC20, functionName: "transfer", args: [PAYER, 4_000_000n] });
    await pub.waitForTransactionReceipt({ hash, timeout: 600_000 });
    state.payerFunded = hash; save();
  }
  console.log("payer funded", state.payerFunded);
  console.log("PHASE3-DEPLOY-DONE");
}

main().catch((e) => {
  console.error("FAILED:", e.message);
  process.exit(1);
});
