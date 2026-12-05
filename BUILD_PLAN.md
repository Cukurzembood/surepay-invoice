# BUILD PLAN — Aevum Builder Challenge #1 ("SurePay Invoice")

_Last updated: 24 Nov 2026 (Phase 1: research + scaffold)._
_Deadline: **11 Dec 2026, 16:00 HKT = 08:00 UTC = 15:00 WIB**. Judging 12–14 Dec.
Demo Day 15 Dec 14:00 HKT — Top 5 present live, 3–5 min._

## 1. Verified requirements (with sources)

Sources: DoraHacks challenge page https://dorahacks.io/hackathon/qday/detail
(crawled copy dated 13 Nov 2026; re-verify once in Phase 2) and the live
starter-kit docs https://aevum-starter-kit.vercel.app/docs (read 24 Nov 2026).
Where they differ, DoraHacks wins (kit docs say so themselves).

- [x] **Prize**: $1,500 USDT total — 1st $800 / 2nd $500 / 3rd $200. Only top 3 paid.
- [x] **Eligibility**: free, fully online, worldwide; solo or teams of 2–4
      (team formed before the event). All code built during the build window
      (16 Nov – 11 Dec 2026). All contracts on **Aevum testnet, test tokens only**.
- [x] **Submission package** (via the DoraHacks submission page):
  - Public **GitHub repository**, clean/readable code, open-source license.
  - **Aevum integration evidence**: contracts / QDay dapp usage on chain 44005.
  - **Live deployment**: working demo, prototype interface, or Docker image.
  - **Documentation**: problem, architecture, core workflows, tech used;
    README with testnet contract addresses + explorer links, a link to the
    exact deployed commit, and sample tx hashes (explorer source verification
    is NOT working yet, so addresses + commit link substitute for it).
  - **Demo**: no pre-recorded video is required at submission; the **Top 5**
    present a **3–5 min live walkthrough on a video call** on Demo Day
    (15 Dec) — i.e. Demo Day is remote. (Resolves the earlier "remote format
    unconfirmed" question, per the DoraHacks page's "Video Pitch & Demo".)
  - No malicious code.
- [x] **Judging criteria** (DoraHacks, 8 areas; kit docs mirror 7): UX &
      presentation · demo clarity (reliable end-to-end run, **verifiable
      on-chain activity: tx hashes, explorer links, state changes**) ·
      documentation · innovation/originality (**creative agentic mechanics**
      called out) · technical quality & platform integration (smart accounts,
      scoped session keys, **spending limits**, identity primitives; retries /
      idempotency / async handling) · real-world utility & market path ·
      safety/trust/controls (least-privilege, session expiry, **spend caps**,
      revocation, audit trail) · ecosystem contribution (reusable open source).

## 2. Network & kit facts (verified from the kit itself)

- **Aevum testnet**: chain ID **44005**, RPC `https://rpc-test.qday.info`
  (HTTPS only, no WebSocket), explorer https://explorer-test.qday.info,
  gas token **tQDAY** (18 dp, ~1 gwei; deploying Checkout < 0.01 tQDAY).
  EVM = **Shanghai** (Cancun opcodes revert; keep `evm_version = "shanghai"`).
  Legacy (type-0) transactions. `eth_getLogs` capped at 1,000 blocks — use
  `getLogsChunked` from `@aevum-kit/aevum`. Multicall3
  `0xcA11bde05977b3631167028862bE2a173976CA11`.
- **tUSD8**: `0x456569838f1d43009A91ebA4263147Afd7233483`, 6 decimals,
  USDC-style: EIP-2612 permit + EIP-3009 signed transfers; EIP-712 domain
  `name: "tUSD8", version: "2"`.
- **Starter kit**: public, MIT (© 2026 PQA Labs) —
  https://github.com/qday-io/aevum-starter-kit. Cloned (with submodules) into
  this repo at upstream commit `e87bcff` on 24 Nov 2026. Contents: Foundry
  contracts (`Checkout.sol`, `MockUSD8`), Next.js web app (checkout UI with
  standard + gasless modes, receipts/activity pages, relayer API route with
  rate limits + daily cap), `packages/aevum` (`@aevum-kit/aevum`: chain
  config, ABIs, EIP-3009 helpers, chunked log reader), TypeScript examples
  (`check-setup`, `pay-gasless`, `read-payments`), Makefile flows
  (`install / build / test / test-fork / fork / deploy-fork / deploy-aevum /
  deal / mint / dev`). Tooling needed: **Node 22+, pnpm, Foundry** — this VM
  has Node 24 but NOT pnpm/Foundry yet (Phase 2 installs them).
- **Test tokens**:
  - Discord faucet (recommended): join QDay Discord → ✅ in `#verify` →
    `/faucet <address>` → **1 tQDAY + 5 tUSD8**, once per Discord account AND
    once per address; Discord account must not be brand new.
  - Web faucet https://faucet.qday.info — only pays addresses holding some
    ETH/USDT/USDC on Ethereum mainnet (fresh test wallets are ineligible).
  - Local fork (`make fork`, chain 440050): `make deal` = 100 tUSD8 + 10 tQDAY,
    unlimited, offline — enough for all development; only final demo activity
    must be on the real testnet.
- **Checkout mechanics** (kit): `Checkout(token, merchant)`; `pay(orderId,
  amount)` (approve + pay, 2 tx) or `payWithAuthorization(...)` (EIP-3009
  `receiveWithAuthorization`, nonce = `authorizationNonce(orderId)`, 1
  signature, relayer pays gas). `Paid(orderId, payer, amount)` is the receipt;
  `paymentOf(orderId)` returns `{payer, paidAt, amount}`. The contract is
  price-blind by design — see the design below.
- **Tracks**: Invoice Payments (order id = invoice id) is our primary;
  Confirmation of Payee (ERC-8004 registry still internal → keep the
  name→address mapping in our own contract, per kit docs); Decentralized
  Payments (gasless works today); Native AI Assistants (script payer).

## 3. Chosen design — "SurePay Invoice" (see PROJECT.md)

ONE flow, end to end: **merchant-signed invoice → payee confirmation →
gasless tUSD8 payment → on-chain verified receipt.**

1. Merchant signs an EIP-712 quote `(invoiceId, merchant, amount, expiry)`
   off-chain (`create-invoice.ts`) and registers it on **InvoiceGate**
   (signature recovered on-chain; merchant must equal `Checkout.merchant()`).
   This closes the kit's documented hole: nobody can mark an invoice paid
   with the wrong amount, because settlement is checked against the quote.
2. Payer confirms the payee: **PayeeBook** resolves the merchant's name →
   address; the UI/script shows it before signing; mismatch aborts.
3. Payer pays through the kit `Checkout` — gasless EIP-3009 via the kit
   relayer (standard approve+pay as fallback).
4. `InvoiceGate.finalize()` checks `paymentOf` (payer set, amount == quote,
   `paidAt <= expiry`), marks SETTLED, emits `InvoiceSettled` — the
   verifiable receipt. `verify-invoice.ts` re-checks and prints explorer links.
5. Agent variant: `pay-invoice.ts` settles invoices autonomously inside hard
   guardrails (spend cap `MAX_AMOUNT`, expiry, payee allowlist by name) —
   the innovation/agentic + safety story for the judges.

Deliberately NOT doing: account abstraction (unsupported by the team),
multi-invoice batching, web-UI redesign beyond wiring the invoice flow into
the kit's existing checkout/receipt pages.

## 4. Ordered remaining steps

**Phase 2 — make it run locally (fork)**
1. Install Foundry (`foundryup`) + pnpm on this VM; `make install`; `make check`
   must pass on the pristine kit before touching anything.
2. Foundry unit tests for `InvoiceGate` (signature recovery, wrong-merchant,
   amount mismatch, paid-after-expiry, double-settle) and `PayeeBook`
   (register/resolve/release, name-taken). Keep Shanghai opcode check green.
3. Generate ABIs from `forge build`; replace the hand-written ABI fragments
   in the three new examples; finish the TODOs (event scan in verify-invoice).
4. Fork rehearsal: `make fork` + `make deploy-fork` + deploy PayeeBook +
   InvoiceGate against the fork's real tUSD8; run create → pay (gasless) →
   finalize → verify end to end; also run the standard approve+pay fallback.
5. Wire the web UI minimally: invoice page that renders a quote, resolves the
   payee name via PayeeBook, pays via the existing checkout components, and
   links the receipt page. (Keep the kit UI; add, don't redesign.)

**Phase 3 — testnet deployment + evidence**
6. Create test wallets (deployer/merchant, payer, relayer) — keys in a local
   keystore / `.env` OUTSIDE git; only addresses go in the repo.
7. Fund the deployer/merchant address via the Discord faucet (BLOCKER, §5).
   Use ONE address carefully: faucet is once per Discord account + address.
8. `make deploy-aevum` (Checkout) + deploy PayeeBook + InvoiceGate; register
   the merchant's payee name; record addresses + deploy tx hashes.
9. Run the full flow on testnet with the payer wallet: create invoice → pay
   gasless → finalize → verify. Collect tx hashes for the README/submission.
   Also demo one refusal (over-cap or wrong-amount) for the safety story.
10. Rewrite README (problem, architecture diagram, env vars, addresses,
    commit link, tx hashes, reproduction steps, "Based on Aevum Starter Kit
    (MIT, PQA Labs)" credit, license). Sanity: repo public, no keys/.env in
    history, a stranger can run it from the README.

**Phase 4 — submission (user-gated, §5)**
11. Push to a public GitHub repo under the user's account.
12. Submit the BUIDL on DoraHacks before 11 Dec 08:00 UTC — submit days
    early; the portal slows near the deadline.
13. If Top 5: 3–5 min live video-call demo on 15 Dec 14:00 HKT (06:00 UTC /
    13:00 WIB) — user presents or joins; keep the testnet demo runnable.

## 5. BLOCKERS (user-only)

- **DoraHacks registration + BUIDL submission**: the user must register for
  the hackathon and the project must be submitted from their DoraHacks
  account (teammates, if any, must also be registered/listed). Agent cannot
  do this.
- **Discord faucet = the practical funding route**: requires the user's
  Discord account (not brand-new) to join the QDay Discord, verify in
  `#verify`, and run `/faucet` once for the build address (1 tQDAY + 5 tUSD8;
  once per account AND per address — pick the deployer/merchant address).
  The web faucet won't fund a fresh wallet (mainnet-balance check). Without
  this, no testnet deployment is possible. (Support hours: Mon–Fri
  10:00–18:00 HKT.)
- **Public GitHub repo creation** under the user's GitHub account (agent can
  prepare everything; creating/pushing to the user's account is user-gated —
  or the user grants a token/repo).
- **Demo Day presence (only if Top 5)**: live video call 15 Dec 14:00 HKT —
  a human must present; agent can prepare script, slides, and a rehearsed
  demo environment.
- **Test wallet keys**: generating test-only wallets is fine for the agent,
  but keys must be created/stored by whoever runs Phase 3 and never committed;
  if the user wants custody of the demo wallets, they create them and share
  only the addresses.

## 6. Riskiest unknowns

1. **Faucet dependency (highest risk).** All testnet activity hinges on one
   Discord faucet claim (once per account + address, needs a not-brand-new
   Discord account, team support only Mon–Fri HKT). If the claim fails or 5
   tUSD8 / 1 tQDAY proves too little (it should be plenty: deploy < 0.01
   tQDAY), the fallback is asking in the help channel — slow. Mitigation:
   do ALL development on the local fork (unlimited `make deal`) and spend
   the real-testnet budget only on final deployment + demo transactions.
2. **DoraHacks page staleness.** The detail page text available today is a
   crawl dated 13 Nov 2026 (before registration opened 16 Nov). Prize,
   deadline, and demo format are corroborated by the live kit docs, but
   Phase 2 should re-verify the live page once (esp. any added submission
   fields or team-registration rules).
3. **Thin margin for error at the top.** Only 3 paid places and judging
   weights presentation/UX/documentation heavily; a bare contract demo will
   not place. The plan's UI wiring (step 5) and README quality (step 10) are
   not optional extras — they are where the prize is won or lost.

## Phase 2 status (24 Nov 2026, main thread)
- Final testnet addresses generated (see DEPLOYER.txt): deployer 0x014B57ceafb7117E9F0a3d63aC5dF4732BD8A2fe, merchant 0xeD1Afc53CecA2651c77e2B1A7d3fd7986444bd8f, payer 0x2Dc7B134b99B8eBcD670225Ebe40638CDf06f3Bd. Keys in ~/.aevum/ (mode 600, outside repo).
- Local unit tests: **26/26 pass** (`make test`) — InvoiceGate 9/9 (valid settle + InvoiceSettled receipt; underpayment, post-expiry payment, replay, unknown invoice, unpaid, non-merchant signature, wrong merchant all rejected), Checkout 11/11, PayeeBook suite included in the 26.
- Fork flow (make test-fork / deploy-fork) NOT completed: the public testnet RPC (rpc-test.qday.info) is extremely slow from this VM (~250 s per request via relay, intermittent 403). The real-testnet deployment in Phase 3 supersedes the fork rehearsal; revisit only if Phase 3 hits problems.
- Next: Phase 3 — user claims the Discord faucet ONCE for the DEPLOYER address, then deploy + demo flow on real testnet.
