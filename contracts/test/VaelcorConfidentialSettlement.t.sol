// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {euint64, externalEuint128, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ITokenProbe} from "../ReceiptProbe.sol";
import {VaelcorConfidentialSettlement} from "../VaelcorConfidentialSettlement.sol";
import {IWrapper, LocalUnderlying} from "./ReceiptProbe.t.sol";

contract VaelcorConfidentialSettlementTest is TestFhevm {
    address constant TOKEN = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    address payer;
    address supplier;
    address debtor;
    address financierA;
    address financierB;
    IWrapper token;
    VaelcorConfidentialSettlement settlement;
    uint256 payerKey = 201;
    uint256 supplierKey = 202;
    uint256 debtorKey = 203;
    uint256 aKey = 204;
    uint256 bKey = 205;

    function setUp() public override {
        super.setUp();
        payer = vm.addr(payerKey);
        supplier = vm.addr(supplierKey);
        debtor = vm.addr(debtorKey);
        financierA = vm.addr(aKey);
        financierB = vm.addr(bKey);
        bytes memory impl = vm.parseBytes(vm.readFile("fixtures/token-implementation.hex"));
        bytes memory proxy = vm.parseBytes(vm.readFile("fixtures/token-proxy.hex"));
        vm.etch(0xc2200ccdB8900A7678F0223528536332c2496795, impl);
        vm.etch(TOKEN, proxy);
        vm.store(
            TOKEN,
            0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc,
            bytes32(uint256(uint160(0xc2200ccdB8900A7678F0223528536332c2496795)))
        );
        token = IWrapper(TOKEN);
        LocalUnderlying asset = new LocalUnderlying();
        address[] memory empty = new address[](0);
        token.initialize("Local Test", "LOCAL", "", address(asset), address(this), empty, bytes4(0), empty, address(0));
        asset.mint(payer, 1000);
        asset.mint(debtor, 1000);
        asset.mint(financierA, 1000);
        asset.mint(financierB, 1000);
        vm.startPrank(payer);
        asset.approve(TOKEN, 1000);
        token.wrap(payer, 1000);
        vm.stopPrank();
        vm.startPrank(debtor);
        asset.approve(TOKEN, 1000);
        token.wrap(debtor, 1000);
        vm.stopPrank();
        vm.startPrank(financierA);
        asset.approve(TOKEN, 1000);
        token.wrap(financierA, 1000);
        vm.stopPrank();
        vm.startPrank(financierB);
        asset.approve(TOKEN, 1000);
        token.wrap(financierB, 1000);
        vm.stopPrank();
        vm.prank(payer);
        settlement = new VaelcorConfidentialSettlement(payer, supplier, debtor);
        (externalEuint128 h, bytes memory hp) = encryptUint128(777, address(settlement), supplier);
        (externalEuint128 l, bytes memory lp) = encryptUint128(888, address(settlement), supplier);
        (externalEuint64 c, bytes memory cp) = encryptUint64(1000, address(settlement), supplier);
        vm.prank(supplier);
        settlement.enroll(h, hp, l, lp, c, cp);
        vm.prank(supplier);
        settlement.registerFinancier(financierA);
        vm.prank(supplier);
        settlement.registerFinancier(financierB);
    }

    function prepare(uint64 face, uint64 price, uint128 hi, uint128 lo) internal {
        (externalEuint128 h, bytes memory hp) = encryptUint128(hi, address(settlement), payer);
        (externalEuint128 l, bytes memory lp) = encryptUint128(lo, address(settlement), payer);
        (externalEuint64 f, bytes memory fp) = encryptUint64(face, address(settlement), payer);
        (externalEuint64 p, bytes memory pp) = encryptUint64(price, address(settlement), payer);
        vm.prank(payer);
        settlement.prepareFinancing(h, hp, l, lp, f, fp, p, pp);
    }

    function send(address from, uint256 key, uint64 amount, uint256 action) internal {
        (externalEuint64 x, bytes memory proof) = encryptUint64(amount, TOKEN, address(vm.addr(key)));
        vm.prank(from);
        token.confidentialTransferAndCall(address(settlement), x, proof, abi.encode(action));
    }

    function testAuthenticatedTermsCapacityAndRefund() public {
        prepare(400, 380, 777, 888);
        send(payer, payerKey, 380, 1);
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 400);
        assertEq(decrypt(settlement.proceeds(), address(settlement), supplierKey), 380);
        (externalEuint128 h, bytes memory hp) = encryptUint128(999, address(settlement), payer);
        (externalEuint128 l, bytes memory lp) = encryptUint128(888, address(settlement), payer);
        (externalEuint64 f, bytes memory fp) = encryptUint64(400, address(settlement), payer);
        (externalEuint64 p, bytes memory pp) = encryptUint64(380, address(settlement), payer);
        vm.prank(payer);
        settlement.prepareFinancing(h, hp, l, lp, f, fp, p, pp);
    }

    function testExactRepaymentGatesSettlementAndRejectsReplay() public {
        prepare(400, 380, 777, 888);
        send(payer, payerKey, 380, 1);
        vm.prank(debtor);
        settlement.prepareRepayment();
        send(debtor, debtorKey, 399, 2);
        assertFalse(decrypt(settlement.settlementEligible(), address(settlement), debtorKey));
        (externalEuint64 x, bytes memory proof) = encryptUint64(400, TOKEN, debtor);
        vm.prank(debtor);
        vm.expectRevert();
        token.confidentialTransferAndCall(address(settlement), x, proof, abi.encode(2));
    }

    function testUnauthorizedCallbackAndDecryptRejected() public {
        vm.prank(financierA);
        vm.expectRevert();
        settlement.withdrawFinancierEntitlement();
        vm.prank(financierB);
        vm.expectRevert();
        settlement.onConfidentialTransferReceived(payer, payer, euint64.wrap(bytes32(0)), abi.encode(1));
    }

    function decryptAsStranger() external returns (uint64) {
        return decrypt(settlement.funded(), address(settlement), 999);
    }

    function testUnauthorizedDecryptionIsRejected() public {
        prepare(400, 380, 777, 888);
        send(payer, payerKey, 380, 1);
        vm.expectRevert();
        this.decryptAsStranger();
    }

    function testMultiFinancierCapacityRefundAndConservation() public {
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 0);
        prepare(600, 570, 777, 888);
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 0);
        assertTrue(decrypt(settlement.identityMatched(), address(settlement), payerKey));
        assertEq(decrypt(settlement.face(), address(settlement), payerKey), 600);
        assertEq(decrypt(settlement.price(), address(settlement), payerKey), 570);
        assertEq(decrypt(settlement.capacity(), address(settlement), payerKey), 1000);
        send(financierA, aKey, 570, 1);
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 600);
        prepare(500, 475, 777, 888);
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 600);
        send(financierB, bKey, 475, 1);
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 600);
        prepare(300, 285, 777, 888);
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 600);
        send(financierB, bKey, 285, 1);
        emit log_named_uint("funded", decrypt(settlement.funded(), address(settlement), payerKey));
        emit log_named_uint("refund", decrypt(settlement.refund(), address(settlement), payerKey));
        emit log_named_uint("proceeds", decrypt(settlement.proceeds(), address(settlement), supplierKey));
        assertEq(decrypt(settlement.funded(), address(settlement), payerKey), 900);
        assertEq(decrypt(settlement.refund(), address(settlement), payerKey), 475);
        assertEq(decrypt(settlement.proceeds(), address(settlement), supplierKey), 855);
        vm.prank(payer);
        settlement.withdrawRefund();
        vm.prank(debtor);
        settlement.prepareRepayment();
        send(debtor, debtorKey, 1000, 2);
        assertTrue(decrypt(settlement.settlementEligible(), address(settlement), debtorKey));
        assertEq(decrypt(settlement.supplierResidual(), address(settlement), supplierKey), 100);
    }
}
