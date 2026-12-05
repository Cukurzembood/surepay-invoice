// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Checkout} from "../src/Checkout.sol";
import {InvoiceGate} from "../src/InvoiceGate.sol";
import {MockUSD8} from "../src/mocks/MockUSD8.sol";

/// @notice InvoiceGate: merchant-signed quotes + verified settlement receipts.
///         The centrepiece is the underpayment test: the kit's Checkout is
///         price-blind and happily records a 1-unit payment, but the gate
///         refuses to settle the invoice against it.
contract InvoiceGateTest is Test {
    uint256 internal constant MERCHANT_PK = 0xA11CE;
    uint256 internal constant STRANGER_PK = 0xBAD;

    MockUSD8 internal token;
    Checkout internal checkout;
    InvoiceGate internal gate;

    address internal merchant;
    address internal payer = address(0x9A9E12);
    bytes32 internal invoiceId = keccak256("invoice-1");
    uint256 internal amount = 2.5e6; // 2.50 tUSD8
    uint64 internal expiry;

    function setUp() public {
        merchant = vm.addr(MERCHANT_PK);
        token = new MockUSD8();
        checkout = new Checkout(token, merchant);
        gate = new InvoiceGate(checkout);
        expiry = uint64(block.timestamp) + 1 hours;
        token.mint(payer, 100e6);
    }

    function _quote(uint256 amt, uint64 exp) internal view returns (InvoiceGate.Quote memory) {
        return InvoiceGate.Quote({invoiceId: invoiceId, merchant: merchant, amount: amt, expiry: exp});
    }

    function _sign(InvoiceGate.Quote memory q, uint256 pk) internal view returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, gate.quoteDigest(q));
        return abi.encodePacked(r, s, v);
    }

    function _register() internal {
        InvoiceGate.Quote memory q = _quote(amount, expiry);
        gate.registerInvoice(q, _sign(q, MERCHANT_PK));
    }

    function _pay(uint256 amt) internal {
        vm.startPrank(payer);
        token.approve(address(checkout), amt);
        checkout.pay(invoiceId, amt);
        vm.stopPrank();
    }

    // --- happy path -------------------------------------------------------

    function test_validInvoice_settlesAndEmitsReceipt() public {
        _register();
        _pay(amount);

        vm.expectEmit(true, true, false, true, address(gate));
        emit InvoiceGate.InvoiceSettled(invoiceId, payer, amount, uint64(block.timestamp));
        gate.finalize(invoiceId);

        InvoiceGate.Invoice memory inv = gate.invoiceOf(invoiceId);
        assertTrue(inv.settled);
        assertEq(inv.payer, payer);
        assertEq(inv.amount, amount);
        assertEq(token.balanceOf(merchant), amount);
    }

    // --- the kit's price-blind hole, closed -------------------------------

    function test_finalize_rejectsUnderpayment() public {
        _register();
        _pay(amount - 1); // Checkout records it; it must NOT settle the invoice.
        vm.expectRevert(
            abi.encodeWithSelector(InvoiceGate.AmountMismatch.selector, invoiceId, amount, amount - 1)
        );
        gate.finalize(invoiceId);
    }

    // --- expiry -----------------------------------------------------------

    function test_finalize_rejectsPaymentAfterExpiry() public {
        _register();
        vm.warp(uint256(expiry) + 1);
        _pay(amount); // paidAt lands after the quote's expiry
        vm.expectRevert(abi.encodeWithSelector(InvoiceGate.PaidAfterExpiry.selector, invoiceId));
        gate.finalize(invoiceId);
    }

    // --- merchant / signature gating --------------------------------------

    function test_register_rejectsWrongMerchant() public {
        InvoiceGate.Quote memory q = _quote(amount, expiry);
        q.merchant = address(0xDEAD); // not the Checkout's merchant (the payee)
        bytes memory sig = _sign(q, MERCHANT_PK);
        vm.expectRevert(abi.encodeWithSelector(InvoiceGate.WrongMerchant.selector, address(0xDEAD)));
        gate.registerInvoice(q, sig);
    }

    function test_register_rejectsNonMerchantSignature() public {
        InvoiceGate.Quote memory q = _quote(amount, expiry);
        bytes memory sig = _sign(q, STRANGER_PK); // right merchant field, wrong signer
        vm.expectRevert(InvoiceGate.BadSignature.selector);
        gate.registerInvoice(q, sig);
    }

    // --- replay / double-settle -------------------------------------------

    function test_register_rejectsReplayedInvoice() public {
        _register();
        InvoiceGate.Quote memory q = _quote(amount, expiry);
        bytes memory sig = _sign(q, MERCHANT_PK);
        vm.expectRevert(abi.encodeWithSelector(InvoiceGate.AlreadyRegistered.selector, invoiceId));
        gate.registerInvoice(q, sig);
    }

    function test_finalize_rejectsSecondSettle() public {
        _register();
        _pay(amount);
        gate.finalize(invoiceId);
        vm.expectRevert(abi.encodeWithSelector(InvoiceGate.AlreadySettled.selector, invoiceId));
        gate.finalize(invoiceId);
    }

    // --- unpaid / unknown ---------------------------------------------------

    function test_finalize_rejectsUnpaid() public {
        _register();
        vm.expectRevert(abi.encodeWithSelector(InvoiceGate.NotPaid.selector, invoiceId));
        gate.finalize(invoiceId);
    }

    function test_finalize_rejectsUnknownInvoice() public {
        vm.expectRevert(abi.encodeWithSelector(InvoiceGate.UnknownInvoice.selector, invoiceId));
        gate.finalize(invoiceId);
    }
}
