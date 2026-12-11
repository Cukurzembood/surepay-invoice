# SurePay Invoice — merchant-signed tUSD8 invoice payments on Aevum

> Built for the **Aevum Builder Challenge #1** (DoraHacks `qday`) on top of the
> Aevum Starter Kit (MIT, © 2026 PQA Labs — see `LICENSE` / `NOTICE.md`).
> Everything runs on **Aevum testnet (chain 44005)** with test tokens only.
> Full design notes and the complete live-demo record: [`PROJECT.md`](PROJECT.md).

![SurePay Invoice](docs/hero.png)

**▶ Demo video (2 min):** https://www.youtube.com/watch?v=DXGY4CGDHFI

## For judges — verify it yourself in 2 minutes

No keys, no funds, read-only. This re-checks the live settled invoice on
Aevum testnet (merchant signature, payee, exact amount, expiry) and prints
explorer links:

```bash
cd examples && pnpm install
RPC_URL=https://rpc-test.qday.info \
CHECKOUT_ADDRESS=0x98bDA19db4690233e7C0c62537d184645cC87447 \
INVOICE_GATE_ADDRESS=0x5eFe2Df08dA4689b452Ad275deb96b16e91b76B0 \
INVOICE_ID=0x03563581acebf2ed01f1f211ddf271aeefeb69f10ea79779b6dea11897bfc90a \
pnpm run verify-invoice
```

**Proof, not promises:** invoice #1 (2.5 tUSD8 to "Acme Store") is
registered, paid gasless, and `SETTLED` on-chain; a second invoice above the
payer's spend cap was **refused before signing**. 26 contract tests pass
(`forge test` in `contracts/`). Full tx record below and in
[`PROJECT.md`](PROJECT.md#status).

## The problem

The starter kit's `Checkout` is deliberately price-blind: it records *that* an
order was paid, not *what should have been paid*. Anyone can call
`pay(orderId, 1)`, mark an order "paid" for 0.000001 tUSD8, and front-run the
real buyer — the kit's own docs warn: "never ship on `isPaid` alone." A
merchant who sends a customer a payment link today has no on-chain guarantee
that the amount, the payee, and the deadline are the ones they quoted.

## What SurePay adds

1. **Signed quotes.** The merchant signs an EIP-712 `Quote` binding
   `(invoiceId, merchant, amount, expiry)` off-chain, no gas
   (`examples/src/create-invoice.ts`).
2. **On-chain registration.** `InvoiceGate` registers the quote and recovers
   the signer — only quotes from the merchant that the bound `Checkout` pays
   out to are accepted.
3. **Confirmation of payee.** Before paying, the payer resolves the merchant's
   human-readable name in `PayeeBook` (our own registry — QDay's ERC-8004
   registry is not open for this challenge) and sees *"Paying Acme Store —
   0x…"*. A mismatch aborts the payment.
4. **Gasless payment.** The payer settles through the kit's `Checkout` via
   EIP-3009 + relayer (the payer needs no tQDAY), or standard approve + pay.
5. **Verifiable receipt.** Anyone calls `InvoiceGate.finalize()`: the gate
   checks `Checkout.paymentOf` — payer set, **amount exactly equal to the
   quote**, paid before expiry — then marks the invoice `SETTLED` and emits
   `InvoiceSettled`. `examples/src/verify-invoice.ts` re-checks all of it and
   prints explorer links.

An autonomous variant ships in the same repo: `examples/src/pay-invoice.ts`
is a script payer (the seed of an AI purchasing agent) that settles invoices
inside hard guardrails — spend cap, expiry check, payee-name allowlist — and
refuses loudly when any check fails.

```
merchant ──signs EIP-712 Quote──► InvoiceGate.registerInvoice
payer ──resolves name──► PayeeBook.addressOf("Acme Store") == merchant ?
payer ──signs EIP-3009──► relayer ──► Checkout.payWithAuthorization ──► merchant
anyone ──► InvoiceGate.finalize ──► checks Checkout.paymentOf ──► SETTLED + InvoiceSettled
```

| Piece | File | Purpose |
|---|---|---|
| `InvoiceGate` | `contracts/src/InvoiceGate.sol` | Merchant-signed quotes + verified settlement receipts on top of `Checkout` |
| `PayeeBook` | `contracts/src/PayeeBook.sol` | Confirmation-of-payee name → address registry |
| create-invoice | `examples/src/create-invoice.ts` | Merchant signs + registers an invoice |
| pay-invoice | `examples/src/pay-invoice.ts` | Guard-railed agent payer (gasless) + finalize |
| verify-invoice | `examples/src/verify-invoice.ts` | Read-only receipt verification with explorer links |

Everything else (Checkout, tUSD8 wiring, relayer, web checkout, fork tooling)
is the starter kit, used as designed.

## Deployed on Aevum testnet (chain 44005)

| Contract | Address | Deploy tx |
|---|---|---|
| Checkout | `0x98bDA19db4690233e7C0c62537d184645cC87447` | `0x6ab7c2b566d55d4ca182fad593b6d70fca12bd5c8f9ad7cdaa82277672706374` |
| PayeeBook | `0x44b807ECc4c90F4097ea55A8180619B0F342e5E5` | `0x3e2113c6be1b85d9c6b9d170c49f8e102a62c5be7db899859c1e5b8426b2bc53` |
| InvoiceGate | `0x5eFe2Df08dA4689b452Ad275deb96b16e91b76B0` | `0x5b9a251678c8a1c5103a95734e984b04b04ef40c321d1e8eebd64aec4cbe3515` |

Explorer: https://explorer-test.qday.info

**Live demo (5 Dec 2026).** Invoice
`0x03563581acebf2ed01f1f211ddf271aeefeb69f10ea79779b6dea11897bfc90a` for
2.5 tUSD8 to "Acme Store": registered
(`0x132f7433ef35e3811911806a26c647cf3fa7a4c90682dd438609fc9f45c89642`),
paid gasless (`0x01cb79a91297e01bc1ca56d4cab39cfa23105a96a0bddd5bb9abde51d10b5241`),
settled (`0xe4cda98184d548e2f9747a6eab04baef887b03076ec53524165a366a5ae7e846`) —
`verify-invoice` passes all checks. A second invoice paid with
`MAX_AMOUNT=1` was **refused** by the payer script before signing
(`REFUSED: amount 2.5 exceeds cap 1 tUSD8`). Full tx record in
[`PROJECT.md`](PROJECT.md#status).

## Run it

Local fork (no funds needed):

```bash
pnpm install
make fork            # local copy of Aevum with the real tUSD8
make deploy-fork     # deploy Checkout to the fork
make deal TO=<your address>   # 100 tUSD8 + 10 tQDAY on the fork only
```

Verify the live testnet demo (read-only, no keys needed):

```bash
cd examples
RPC_URL=https://rpc-test.qday.info \
CHECKOUT_ADDRESS=0x98bDA19db4690233e7C0c62537d184645cC87447 \
INVOICE_GATE_ADDRESS=0x5eFe2Df08dA4689b452Ad275deb96b16e91b76B0 \
INVOICE_ID=0x03563581acebf2ed01f1f211ddf271aeefeb69f10ea79779b6dea11897bfc90a \
pnpm run verify-invoice
```

### Environment variables (examples)

| Var | Used by | Meaning |
|---|---|---|
| `RPC_URL` | all | RPC endpoint (default: Aevum testnet) |
| `CHECKOUT_ADDRESS` | all | Deployed Checkout |
| `INVOICE_GATE_ADDRESS` | create / pay / verify | Deployed InvoiceGate |
| `PAYEE_BOOK_ADDRESS` | pay-invoice | Deployed PayeeBook |
| `MERCHANT_KEY` | create-invoice | Merchant signer (test wallet only) |
| `PAYER_KEY` | pay-invoice | Payer signer — holds tUSD8, needs no gas |
| `RELAYER_KEY` | pay-invoice | Submits the gasless payment + finalize (needs tQDAY) |
| `INVOICE_ID` | pay / verify | Invoice to act on |
| `PAYEE_NAME` | pay-invoice | Expected payee name in PayeeBook (confirmation of payee) |
| `AMOUNT` / `EXPIRY_MIN` | create-invoice | Invoice amount in tUSD8 (default 2.5) / expiry in minutes (default 60) |
| `MAX_AMOUNT` | pay-invoice | Spend cap in tUSD8 (default 5); anything above is refused |

Contracts: `forge build` / `forge test` in `contracts/` (26 tests, incl.
InvoiceGate + PayeeBook suites). Keep `evm_version = "shanghai"` — Aevum
reverts on Cancun opcodes. Testnet transactions are legacy (type-0).

## Tracks

Invoice Payments (primary) · Confirmation of Payee · Decentralized Payments
(gasless) · Native AI Assistants (guard-railed script payer).

## License & credit

MIT. Based on the **Aevum Starter Kit** (MIT, © 2026 PQA Labs) — see
`LICENSE` and `NOTICE.md`. Testnet only: every address, token and balance in
this repo is a test asset with no real-world value.
