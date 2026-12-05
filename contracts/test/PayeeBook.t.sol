// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {PayeeBook} from "../src/PayeeBook.sol";

/// @notice PayeeBook: confirmation-of-payee name registry. A payer resolves a
///         name BEFORE paying; an unregistered name resolves to address(0)
///         and the payer script aborts.
contract PayeeBookTest is Test {
    PayeeBook internal book;
    address internal merchant = address(0xA11CE);
    address internal other = address(0xB0B);

    function setUp() public {
        book = new PayeeBook();
    }

    function test_register_resolvesNameToPayee() public {
        vm.prank(merchant);
        book.register("Acme Store");
        assertEq(book.addressOf("Acme Store"), merchant);
        assertEq(book.nameOf(merchant), "Acme Store");
    }

    function test_unregisteredName_resolvesToZero() public view {
        assertEq(book.addressOf("Nobody"), address(0));
    }

    function test_register_rejectsNameTakenByAnotherPayee() public {
        vm.prank(merchant);
        book.register("Acme Store");
        vm.prank(other);
        vm.expectRevert(
            abi.encodeWithSelector(PayeeBook.NameTaken.selector, keccak256(bytes("Acme Store")))
        );
        book.register("Acme Store");
    }

    function test_release_freesNameForAnotherPayee() public {
        vm.prank(merchant);
        book.register("Acme Store");
        vm.prank(merchant);
        book.release();
        assertEq(book.addressOf("Acme Store"), address(0));
        vm.prank(other);
        book.register("Acme Store");
        assertEq(book.addressOf("Acme Store"), other);
    }

    function test_register_newNameReleasesOldName() public {
        vm.prank(merchant);
        book.register("Acme Store");
        vm.prank(merchant);
        book.register("Acme Shop");
        assertEq(book.addressOf("Acme Store"), address(0));
        assertEq(book.addressOf("Acme Shop"), merchant);
        assertEq(book.nameOf(merchant), "Acme Shop");
    }

    function test_release_withoutNameReverts() public {
        vm.prank(other);
        vm.expectRevert(abi.encodeWithSelector(PayeeBook.NotYourName.selector, bytes32(0)));
        book.release();
    }
}
