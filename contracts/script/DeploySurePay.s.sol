// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {Checkout} from "../src/Checkout.sol";
import {InvoiceGate} from "../src/InvoiceGate.sol";
import {PayeeBook} from "../src/PayeeBook.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @notice Phase 3 deployment for SurePay Invoice on Aevum testnet (chain 44005).
/// Deploys Checkout (kit) + PayeeBook + InvoiceGate in one broadcast from the
/// deployer wallet. MERCHANT comes from env; the token is the real tUSD8.
///   MERCHANT=0x... forge script script/DeploySurePay.s.sol \
///     --rpc-url https://rpc-test.qday.info --broadcast --legacy --private-key <deployer>
contract DeploySurePay is Script {
    address internal constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;

    function run() external returns (Checkout checkout, PayeeBook payeeBook, InvoiceGate gate) {
        address merchant = vm.envAddress("MERCHANT");
        vm.startBroadcast();
        checkout = new Checkout(IERC20(TUSD8), merchant);
        payeeBook = new PayeeBook();
        gate = new InvoiceGate(checkout);
        vm.stopBroadcast();
        console.log("token (tUSD8)", TUSD8);
        console.log("merchant     ", merchant);
        console.log("Checkout     ", address(checkout));
        console.log("PayeeBook    ", address(payeeBook));
        console.log("InvoiceGate  ", address(gate));
    }
}
