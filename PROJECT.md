# SurePay Invoice — merchant-signed tUSD8 invoice payments on Aevum

> Built for the **Aevum Builder Challenge #1** (DoraHacks `qday`) on top of the
> Aevum Starter Kit (MIT, © 2026 PQA Labs — see `LICENSE` / `NOTICE.md`).
> Everything runs on **Aevum testnet (chain 44005)** with test tokens only.

## The problem

The starter kit's `Checkout` is deliberately price-blind: it records *that* an
order was paid, not *what should have been paid*. The kit's own docs warn:
anyone can call `pay(orderId, 1)`, mark an order "paid" for 0.000001 tUSD8,
and front-run the real buyer — "never ship on `isPaid` alone." A merchant who
sends a customer a payment link today has no on-chain guarantee that the
amount, the payee, and the deadline are the ones they quoted.

## The flow (one end-to-end payment)

1. **Quote.** The merchant creates an invoice and signs an EIP-712 `Quote`
   binding `(invoiceId, merchant, amount, expiry)` — off-chain, no gas
   (`examples/src/create-invoice.ts`).
2. **Register.** The quote + signature are registered on `InvoiceGate`, which
   recovers the signer and only accepts quotes from the merchant that the
   bound `Checkout` pays out to.
3. **Confirm the payee.** Before paying, the payer's app resolves the
   merchant's human-readable name in `PayeeBook` (our own registry — QDay's
   ERC-8004 registry is not open for this challenge) and shows
   *"Paying Acme Store — 0x…"*. A mismatch aborts the payment.
4. **Pay.** The payer settles through the kit's `Checkout`, gasless via
   EIP-3009 + relayer (payer needs no tQDAY), or standard approve + pay.
5. **Receipt.** Anyone calls `InvoiceGate.finalize()`: the gate checks
   `Checkout.paymentOf` — payer set, **amount exactly equal to the quote**,
   paid before expiry — then marks the invoice `SETTLED` and emits
   `InvoiceSettled`. `examples/src/verify-invoice.ts` re-checks all of it and
   prints explorer links.

An autonomous variant ships in the same repo: `examples/src/pay-invoice.ts`
is a script payer (the seed of an AI purchasing agent) that settles invoices
inside hard guardrails — spend cap, expiry check, payee-name allowlist — and
refuses loudly when any check fails.

## What we added to the kit

| Piece | File | Purpose |
|---|---|---|
| `InvoiceGate` | `contracts/src/InvoiceGate.sol` | Merchant-signed quotes + verified settlement receipts on top of `Checkout` |
| `PayeeBook` | `contracts/src/PayeeBook.sol` | Confirmation-of-payee name → address registry |
| create-invoice | `examples/src/create-invoice.ts` | Merchant signs + registers an invoice |
| pay-invoice | `examples/src/pay-invoice.ts` | Guard-railed agent payer (gasless) + finalize |
| verify-invoice | `examples/src/verify-invoice.ts` | Read-only receipt verification with explorer links |

Everything else (Checkout, tUSD8 wiring, relayer, web checkout, fork tooling)
is the starter kit, used as designed.

## Tracks this speaks to

Invoice Payments (primary) · Confirmation of Payee · Decentralized Payments
(gasless) · Native AI Assistants (guard-railed script payer).

## Status

Phase 3 complete (5 Dec 2026): deployed and demoed end-to-end on Aevum
testnet. Phase 4 (public repo + DoraHacks submission) is the remaining step.

### Deployment (Aevum testnet, chain 44005, 5 Dec 2026)

| Contract | Address | Deploy tx |
|---|---|---|
| Checkout | `0x98bDA19db4690233e7C0c62537d184645cC87447` | `0x6ab7c2b566d55d4ca182fad593b6d70fca12bd5c8f9ad7cdaa82277672706374` |
| PayeeBook | `0x44b807ECc4c90F4097ea55A8180619B0F342e5E5` | `0x3e2113c6be1b85d9c6b9d170c49f8e102a62c5be7db899859c1e5b8426b2bc53` |
| InvoiceGate | `0x5eFe2Df08dA4689b452Ad275deb96b16e91b76B0` | `0x5b9a251678c8a1c5103a95734e984b04b04ef40c321d1e8eebd64aec4cbe3515` |

Wallets (testnet only): deployer/relayer `0x014B57ceafb7117E9F0a3d63aC5dF4732BD8A2fe`,
merchant `0xeD1Afc53CecA2651c77e2B1A7d3fd7986444bd8f`, payer
`0x2Dc7B134b99B8eBcD670225Ebe40638CDf06f3Bd`. Explorer:
https://explorer-test.qday.info

### Live demo run (5 Dec 2026)

Setup: deployer funded payer with 5 tUSD8
(`0x030afc0212e968d594377346769d27ab7da401bb98e1ba1f6ef951c4f780a2a7`) and
merchant with 0.05 tQDAY gas
(`0xd408d3d91d93ed34a01ae0da97be692196b0cccb3cc6f681a86ea3e400e5874a`).
Merchant registered the payee name **"Acme Store"** in PayeeBook
(`0xff3cf9cbaa5fe88ea05fbf6fab1f31a5fc95207e0681d70d980aa559042ee95d`).

Invoice #1 — `0x03563581acebf2ed01f1f211ddf271aeefeb69f10ea79779b6dea11897bfc90a`, 2.5 tUSD8:
registered (`0x132f7433ef35e3811911806a26c647cf3fa7a4c90682dd438609fc9f45c89642`),
paid gasless via EIP-3009 + relayer
(`0x01cb79a91297e01bc1ca56d4cab39cfa23105a96a0bddd5bb9abde51d10b5241`),
finalized/settled
(`0xe4cda98184d548e2f9747a6eab04baef887b03076ec53524165a366a5ae7e846`).
`verify-invoice` reports PASS on all four checks (registered · payment
exists · amount matches quote · SETTLED).

Invoice #2 — `0x7573e94b1e0192cb09ab806d13bf450e1658d35033f14d7ffff3e04fb6887bab`, 2.5 tUSD8:
registered (`0xfae40c1f492bd5c121fd2154c0e1eddf879c7f429df3e16d15b7a6fb5c42d794`),
then the guard-railed payer was run with `MAX_AMOUNT=1` and refused before
signing anything: `REFUSED: amount 2.5 exceeds cap 1 tUSD8` — the spend-cap
guardrail working as designed, no transaction sent.

Note: the first live `pay-invoice` run exposed a race (finalize submitted
before the payment was mined → gate read unpaid state). `pay-invoice.ts` now
waits for the payment receipt before finalizing.
