// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Checkout} from "./Checkout.sol";

/// @title InvoiceGate — merchant-signed invoices on top of the kit's Checkout.
/// @notice The starter kit's Checkout deliberately does not know prices: anyone
///         can pay any orderId with any amount, so `isPaid` alone is unsafe to
///         ship on (kit docs: "Never ship on isPaid alone: compare the amount").
///         InvoiceGate fixes that for invoice payments:
///           1. The merchant signs an EIP-712 quote binding (invoiceId,
///              merchant, amount, expiry). Only the merchant of the bound
///              Checkout can register an invoice, and only with that signature.
///           2. The payer pays through Checkout as usual (standard or gasless).
///           3. Anyone calls finalize(): the gate checks Checkout.paymentOf —
///              payer set, amount == quoted amount, paidAt <= expiry — then
///              marks the invoice SETTLED and emits the verifiable receipt.
/// @dev Bound to one Checkout (whose immutable merchant receives all payments),
///      so a registered invoice's merchant must equal Checkout.merchant().
contract InvoiceGate {
    struct Quote {
        bytes32 invoiceId;
        address merchant;
        uint256 amount;
        uint64 expiry;
    }

    struct Invoice {
        address merchant;
        uint256 amount;
        uint64 expiry;
        bool settled;
        address payer;
        uint64 paidAt;
    }

    bytes32 private constant _QUOTE_TYPEHASH =
        keccak256("Quote(bytes32 invoiceId,address merchant,uint256 amount,uint64 expiry)");

    Checkout public immutable checkout;
    bytes32 private immutable _domainSeparator;

    mapping(bytes32 invoiceId => Invoice) private _invoices;

    event InvoiceRegistered(bytes32 indexed invoiceId, address indexed merchant, uint256 amount, uint64 expiry);
    event InvoiceSettled(bytes32 indexed invoiceId, address indexed payer, uint256 amount, uint64 paidAt);

    error BadSignature();
    error WrongMerchant(address merchant);
    error AlreadyRegistered(bytes32 invoiceId);
    error UnknownInvoice(bytes32 invoiceId);
    error AlreadySettled(bytes32 invoiceId);
    error NotPaid(bytes32 invoiceId);
    error AmountMismatch(bytes32 invoiceId, uint256 expected, uint256 actual);
    error PaidAfterExpiry(bytes32 invoiceId);

    constructor(Checkout checkout_) {
        checkout = checkout_;
        _domainSeparator = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes("SurePay InvoiceGate")),
                keccak256(bytes("1")),
                block.chainid,
                address(this)
            )
        );
    }

    /// @notice Register an invoice from a merchant-signed quote.
    /// @param quote The quote the merchant signed off-chain.
    /// @param signature 65-byte EIP-712 signature by quote.merchant.
    function registerInvoice(Quote calldata quote, bytes calldata signature) external {
        if (quote.merchant != checkout.merchant()) revert WrongMerchant(quote.merchant);
        if (_invoices[quote.invoiceId].merchant != address(0)) revert AlreadyRegistered(quote.invoiceId);
        if (_recover(quote, signature) != quote.merchant) revert BadSignature();

        _invoices[quote.invoiceId] = Invoice({
            merchant: quote.merchant,
            amount: quote.amount,
            expiry: quote.expiry,
            settled: false,
            payer: address(0),
            paidAt: 0
        });
        emit InvoiceRegistered(quote.invoiceId, quote.merchant, quote.amount, quote.expiry);
    }

    /// @notice Verify the Checkout payment for a registered invoice and, if it
    ///         matches the quote exactly, mark the invoice SETTLED (the receipt).
    function finalize(bytes32 invoiceId) external {
        Invoice storage inv = _invoices[invoiceId];
        if (inv.merchant == address(0)) revert UnknownInvoice(invoiceId);
        if (inv.settled) revert AlreadySettled(invoiceId);

        Checkout.Payment memory p = checkout.paymentOf(invoiceId);
        if (p.payer == address(0)) revert NotPaid(invoiceId);
        if (p.amount != inv.amount) revert AmountMismatch(invoiceId, inv.amount, p.amount);
        if (p.paidAt > inv.expiry) revert PaidAfterExpiry(invoiceId);

        inv.settled = true;
        inv.payer = p.payer;
        inv.paidAt = p.paidAt;
        emit InvoiceSettled(invoiceId, p.payer, p.amount, p.paidAt);
    }

    /// @notice Full invoice state. settled=false + merchant=0 means unknown id.
    function invoiceOf(bytes32 invoiceId) external view returns (Invoice memory) {
        return _invoices[invoiceId];
    }

    /// @notice The EIP-712 digest a merchant must sign for a quote. Exposed so
    ///         off-chain tools (create-invoice) and tests share one definition.
    function quoteDigest(Quote calldata quote) external view returns (bytes32) {
        return _digest(quote);
    }

    function _digest(Quote calldata quote) private view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(_QUOTE_TYPEHASH, quote.invoiceId, quote.merchant, quote.amount, quote.expiry)
        );
        return keccak256(abi.encodePacked("\x19\x01", _domainSeparator, structHash));
    }

    function _recover(Quote calldata quote, bytes calldata signature) private view returns (address) {
        if (signature.length != 65) return address(0);
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }
        if (v < 27) v += 27;
        return ecrecover(_digest(quote), v, r, s);
    }
}
