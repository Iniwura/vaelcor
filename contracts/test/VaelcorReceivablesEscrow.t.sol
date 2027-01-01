// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {euint64, externalEuint64, externalEuint128} from "@fhevm/solidity/lib/FHE.sol";
import {VaelcorReceivablesEscrow} from "../VaelcorReceivablesEscrow.sol";
import {IWrapper, LocalUnderlying} from "./ReceiptProbe.t.sol";

contract VaelcorReceivablesEscrowTest is TestFhevm {
    address constant TOKEN = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    address supplier;
    address debtor;
    address financierA;
    address financierB;
    uint256 supplierKey = 301;
    uint256 debtorKey = 302;
    uint256 aKey = 303;
    uint256 bKey = 304;
    IWrapper token;
    LocalUnderlying asset;
    VaelcorReceivablesEscrow escrow;

    function setUp() public virtual override {
        super.setUp();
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
        asset = new LocalUnderlying();
        address[] memory empty = new address[](0);
        token.initialize("Local Test", "LOCAL", "", address(asset), address(this), empty, bytes4(0), empty, address(0));
        asset.mint(debtor, 1000);
        asset.mint(financierA, 1000);
        asset.mint(financierB, 1000);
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
        vm.prank(supplier);
        escrow = new VaelcorReceivablesEscrow(supplier, debtor);
        (externalEuint128 hi, bytes memory hp) = encryptUint128(777, address(escrow), supplier);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(escrow), supplier);
        (externalEuint64 face, bytes memory fp) = encryptUint64(1000, address(escrow), supplier);
        (externalEuint64 cap, bytes memory cp) = encryptUint64(1000, address(escrow), supplier);
        vm.prank(supplier);
        escrow.enroll(hi, hp, lo, lp, face, fp, cap, cp);
        vm.prank(supplier);
        escrow.registerFinancier(financierA);
        vm.prank(supplier);
        escrow.registerFinancier(financierB);
    }

    function prepare(address financier, uint64 face, uint64 price) internal {
        (externalEuint128 hi, bytes memory hp) = encryptUint128(777, address(escrow), financier);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(escrow), financier);
        (externalEuint64 f, bytes memory fp) = encryptUint64(face, address(escrow), financier);
        (externalEuint64 p, bytes memory pp) = encryptUint64(price, address(escrow), financier);
        vm.prank(financier);
        escrow.prepareFinancing(hi, hp, lo, lp, f, fp, p, pp);
    }

    function authenticateDebtor() internal {
        authenticateDebtorWith(777, 888, 1000);
    }

    function authenticateDebtorWith(uint128 hiValue, uint128 loValue, uint64 faceValue) internal {
        (externalEuint128 hi, bytes memory hp) = encryptUint128(hiValue, address(escrow), debtor);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(loValue, address(escrow), debtor);
        (externalEuint64 face, bytes memory fp) = encryptUint64(faceValue, address(escrow), debtor);
        vm.prank(debtor);
        escrow.authenticateDebtor(hi, hp, lo, lp, face, fp);
    }

    function send(address from, uint64 amount, uint256 action) internal {
        (externalEuint64 x, bytes memory proof) = encryptUint64(amount, TOKEN, from);
        uint256 generation = action == 1 ? escrow.financingOfferGeneration(from) : 0;
        vm.prank(from);
        token.confidentialTransferAndCall(address(escrow), x, proof, abi.encode(action, generation));
    }

    function sendTo(VaelcorReceivablesEscrow target, address from, uint64 amount, uint256 action) internal {
        (externalEuint64 x, bytes memory proof) = encryptUint64(amount, TOKEN, from);
        uint256 generation = action == 1 ? target.financingOfferGeneration(from) : 0;
        vm.prank(from);
        token.confidentialTransferAndCall(address(target), x, proof, abi.encode(action, generation));
    }

    function closeFinancing() internal {
        vm.prank(supplier);
        escrow.closeFinancing();
    }

    function prepareFor(VaelcorReceivablesEscrow target, address financier, uint64 face, uint64 price) internal {
        (externalEuint128 hi, bytes memory hp) = encryptUint128(777, address(target), financier);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(target), financier);
        (externalEuint64 f, bytes memory fp) = encryptUint64(face, address(target), financier);
        (externalEuint64 p, bytes memory pp) = encryptUint64(price, address(target), financier);
        vm.prank(financier);
        target.prepareFinancing(hi, hp, lo, lp, f, fp, p, pp);
    }

    function enrollAndAuthenticate(uint64 faceValue, uint64 capacityValue)
        internal
        returns (VaelcorReceivablesEscrow target)
    {
        vm.prank(supplier);
        target = new VaelcorReceivablesEscrow(supplier, debtor);
        enrollTarget(target, faceValue, capacityValue);
        authenticateTarget(target, faceValue);
        vm.prank(supplier);
        target.registerFinancier(financierA);
    }

    function enrollTarget(VaelcorReceivablesEscrow target, uint64 faceValue, uint64 capacityValue) internal {
        (externalEuint128 hi, bytes memory hp) = encryptUint128(777, address(target), supplier);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(target), supplier);
        (externalEuint64 face, bytes memory fp) = encryptUint64(faceValue, address(target), supplier);
        (externalEuint64 cap, bytes memory cp) = encryptUint64(capacityValue, address(target), supplier);
        vm.prank(supplier);
        target.enroll(hi, hp, lo, lp, face, fp, cap, cp);
    }

    function authenticateTarget(VaelcorReceivablesEscrow target, uint64 faceValue) internal {
        (externalEuint128 dhi, bytes memory dhp) = encryptUint128(777, address(target), debtor);
        (externalEuint128 dlo, bytes memory dlp) = encryptUint128(888, address(target), debtor);
        (externalEuint64 dface, bytes memory dfp) = encryptUint64(faceValue, address(target), debtor);
        vm.prank(debtor);
        target.authenticateDebtor(dhi, dhp, dlo, dlp, dface, dfp);
    }

    function testMultiFinancierExactLifecycleAndRefundRecovery() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 600);
        prepare(financierB, 500, 475);
        send(financierB, 475, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 600);
        prepare(financierB, 300, 285);
        send(financierB, 285, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 900);
        assertEq(decrypt(escrow.financingProceeds(), address(escrow), supplierKey), 855);
        assertEq(decrypt(escrow.financierRefund(financierB), address(escrow), bKey), 475);
        vm.prank(financierB);
        escrow.withdrawFinancingRefund();
        assertEq(decrypt(escrow.financierRefund(financierB), address(escrow), bKey), 0);
        closeFinancing();
        vm.prank(debtor);
        escrow.prepareRepayment();
        send(debtor, 1000, 2);
        assertTrue(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
        assertEq(decrypt(escrow.financierAcceptedFace(financierA), address(escrow), aKey), 600);
        assertEq(decrypt(escrow.financierAcceptedFace(financierB), address(escrow), bKey), 300);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 100);

        vm.prank(financierA);
        escrow.withdrawFinancierEntitlement();
        vm.prank(financierB);
        escrow.withdrawFinancierEntitlement();
        vm.prank(supplier);
        escrow.withdrawFinancingProceeds();
        vm.prank(supplier);
        escrow.withdrawSupplierResidual();

        assertEq(decrypt(escrow.financierAcceptedFace(financierA), address(escrow), aKey), 0);
        assertEq(decrypt(escrow.financierAcceptedFace(financierB), address(escrow), bKey), 0);
        assertEq(decrypt(escrow.financingProceeds(), address(escrow), supplierKey), 0);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 0);
        assertEq(decrypt(token.confidentialBalanceOf(financierA), TOKEN, aKey), 1030);
        assertEq(decrypt(token.confidentialBalanceOf(financierB), TOKEN, bKey), 1015);
        assertEq(decrypt(token.confidentialBalanceOf(debtor), TOKEN, debtorKey), 0);
        assertEq(decrypt(token.confidentialBalanceOf(supplier), TOKEN, supplierKey), 955);

        vm.prank(financierA);
        escrow.withdrawFinancierEntitlement();
        vm.prank(supplier);
        escrow.withdrawSupplierResidual();
        assertEq(decrypt(escrow.financierAcceptedFace(financierA), address(escrow), aKey), 0);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 0);
    }

    function testUnauthorizedCallbackAndDecryptionFailClosed() public {
        vm.prank(debtor);
        vm.expectRevert();
        escrow.onConfidentialTransferReceived(debtor, debtor, euint64.wrap(bytes32(0)), abi.encode(1));
        vm.prank(financierA);
        vm.expectRevert();
        escrow.withdrawSupplierResidual();
    }

    function testFundedHandleAcl() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 600);
    }

    function testInvalidIdentityAndPriceAreRefundedWithoutCapacityConsumption() public {
        authenticateDebtor();
        (externalEuint128 hi, bytes memory hp) = encryptUint128(999, address(escrow), financierA);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(escrow), financierA);
        (externalEuint64 face, bytes memory fp) = encryptUint64(600, address(escrow), financierA);
        (externalEuint64 price, bytes memory pp) = encryptUint64(570, address(escrow), financierA);
        vm.prank(financierA);
        escrow.prepareFinancing(hi, hp, lo, lp, face, fp, price, pp);
        send(financierA, 570, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 0);
        assertEq(decrypt(escrow.financierRefund(financierA), address(escrow), aKey), 570);
        vm.prank(financierA);
        escrow.withdrawFinancingRefund();

        prepare(financierA, 600, 601);
        send(financierA, 601, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 0);
        assertEq(decrypt(escrow.financierRefund(financierA), address(escrow), aKey), 601);
        vm.prank(financierA);
        escrow.withdrawFinancingRefund();

        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 600);
        assertEq(decrypt(escrow.remainingCapacityValue(), address(escrow), supplierKey), 400);
    }

    function testUnauthorizedDecryptionAndCallbackReplayFailClosed() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        euint64 funded = escrow.fundedFace();
        vm.expectRevert(
            abi.encodeWithSignature(
                "CleartextErrorUserNotAuthorizedForDecrypt(bytes32,address)", euint64.unwrap(funded), financierA
            )
        );
        this.decryptAsFinancier(funded);
        vm.expectRevert(
            abi.encodeWithSignature(
                "CleartextErrorUserNotAuthorizedForDecrypt(bytes32,address)", euint64.unwrap(funded), debtor
            )
        );
        this.decryptAsDebtor(funded);
        uint256 generation = escrow.financingOfferGeneration(financierA);
        vm.prank(TOKEN);
        vm.expectRevert(VaelcorReceivablesEscrow.Replay.selector);
        escrow.onConfidentialTransferReceived(
            financierA, financierA, euint64.wrap(bytes32(0)), abi.encode(uint256(1), generation)
        );
    }

    function testOfferGenerationRejectsCancelledStaleCallbackAndAcceptsReplacement() public {
        authenticateDebtor();
        prepare(financierB, 500, 475);
        uint256 cancelledGeneration = escrow.financingOfferGeneration(financierB);

        vm.prank(supplier);
        escrow.cancelFinancingOffer(financierB);

        prepare(financierB, 300, 285);
        uint256 replacementGeneration = escrow.financingOfferGeneration(financierB);
        assertEq(replacementGeneration, cancelledGeneration + 1);

        vm.prank(TOKEN);
        vm.expectRevert(VaelcorReceivablesEscrow.Replay.selector);
        escrow.onConfidentialTransferReceived(
            financierB, financierB, euint64.wrap(bytes32(0)), abi.encode(uint256(1), cancelledGeneration)
        );

        send(financierB, 285, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 300);
        assertEq(decrypt(escrow.financingProceeds(), address(escrow), supplierKey), 285);
    }

    function testOfferGenerationRejectsProcessedDuplicateAndOldReplacementCallback() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        uint256 firstGeneration = escrow.financingOfferGeneration(financierA);
        send(financierA, 570, 1);

        vm.prank(TOKEN);
        vm.expectRevert(VaelcorReceivablesEscrow.Replay.selector);
        escrow.onConfidentialTransferReceived(
            financierA, financierA, euint64.wrap(bytes32(0)), abi.encode(uint256(1), firstGeneration)
        );

        prepare(financierA, 300, 285);
        uint256 replacementGeneration = escrow.financingOfferGeneration(financierA);
        assertEq(replacementGeneration, firstGeneration + 1);

        vm.prank(TOKEN);
        vm.expectRevert(VaelcorReceivablesEscrow.Replay.selector);
        escrow.onConfidentialTransferReceived(
            financierA, financierA, euint64.wrap(bytes32(0)), abi.encode(uint256(1), firstGeneration)
        );

        send(financierA, 285, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 900);
        assertEq(decrypt(escrow.financingProceeds(), address(escrow), supplierKey), 855);
    }

    function decryptAsFinancier(euint64 handle) external returns (uint64) {
        return decrypt(handle, address(escrow), aKey);
    }

    function decryptAsDebtor(euint64 handle) external returns (uint64) {
        return decrypt(handle, address(escrow), debtorKey);
    }

    function testFuzzFaceAboveCapacityIsRejected(uint16 extra) public {
        extra = uint16(bound(extra, 1, 1000));
        authenticateDebtor();
        prepare(financierA, uint64(1000 + extra), 1);
        send(financierA, 1, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 0);
        assertEq(decrypt(escrow.remainingCapacityValue(), address(escrow), supplierKey), 1000);
        assertEq(decrypt(escrow.financierRefund(financierA), address(escrow), aKey), 1);
    }

    function testDebtorAuthenticationIsRequiredAndBound() public {
        (externalEuint128 hi, bytes memory hp) = encryptUint128(777, address(escrow), financierA);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(escrow), financierA);
        (externalEuint64 face, bytes memory fp) = encryptUint64(600, address(escrow), financierA);
        (externalEuint64 price, bytes memory pp) = encryptUint64(570, address(escrow), financierA);
        vm.expectRevert(VaelcorReceivablesEscrow.Unauthorized.selector);
        vm.prank(financierA);
        escrow.prepareFinancing(hi, hp, lo, lp, face, fp, price, pp);

        authenticateDebtorWith(999, 888, 1000);
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 0);
        assertEq(decrypt(escrow.financierRefund(financierA), address(escrow), aKey), 570);
    }

    function testUnsuccessfulRepaymentIsRefundableAndCanRetrySettlement() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        closeFinancing();
        vm.prank(debtor);
        escrow.prepareRepayment();

        send(debtor, 900, 2);
        assertFalse(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), 900);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 0);

        vm.prank(debtor);
        escrow.withdrawRepaymentRefund();
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), 0);

        asset.mint(debtor, 1000);
        vm.startPrank(debtor);
        asset.approve(TOKEN, 1000);
        token.wrap(debtor, 1000);
        vm.stopPrank();
        send(debtor, 1000, 2);
        assertTrue(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 400);
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), 0);

        asset.mint(debtor, 1000);
        vm.startPrank(debtor);
        asset.approve(TOKEN, 1000);
        token.wrap(debtor, 1000);
        vm.stopPrank();
        send(debtor, 1000, 2);
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), 1000);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 400);
        assertEq(decrypt(escrow.financierAcceptedFace(financierA), address(escrow), aKey), 600);
    }

    function testPendingOfferBlocksRepaymentClosure() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        vm.prank(debtor);
        vm.expectRevert(VaelcorReceivablesEscrow.Phase.selector);
        escrow.prepareRepayment();
        send(financierA, 570, 1);
        closeFinancing();
        vm.prank(debtor);
        escrow.prepareRepayment();
    }

    function testSupplierCanCancelAbandonedOfferAndRejectLateFunding() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        prepare(financierB, 500, 475);
        send(financierB, 475, 1);
        prepare(financierB, 300, 285);

        vm.prank(supplier);
        vm.expectRevert(VaelcorReceivablesEscrow.Phase.selector);
        escrow.closeFinancing();

        vm.prank(supplier);
        escrow.cancelFinancingOffer(financierB);
        assertEq(escrow.pendingOfferCount(), 0);
        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), 600);
        assertEq(decrypt(escrow.financingProceeds(), address(escrow), supplierKey), 570);
        assertEq(decrypt(escrow.remainingCapacityValue(), address(escrow), supplierKey), 400);
        assertEq(decrypt(escrow.financierRefund(financierB), address(escrow), bKey), 475);

        uint256 generation = escrow.financingOfferGeneration(financierB);
        vm.prank(TOKEN);
        vm.expectRevert(VaelcorReceivablesEscrow.Replay.selector);
        escrow.onConfidentialTransferReceived(
            financierB, financierB, euint64.wrap(bytes32(0)), abi.encode(uint256(1), generation)
        );

        closeFinancing();
        vm.prank(debtor);
        escrow.prepareRepayment();
    }

    function testOnlySupplierCanCancelPreparedOffer() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        vm.prank(financierB);
        vm.expectRevert(VaelcorReceivablesEscrow.Unauthorized.selector);
        escrow.cancelFinancingOffer(financierA);
        assertEq(escrow.pendingOfferCount(), 1);
    }

    function testExcessRepaymentIsRefundableBeforeLaterExactSettlement() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        closeFinancing();
        vm.prank(debtor);
        escrow.prepareRepayment();

        asset.mint(debtor, 1000);
        vm.startPrank(debtor);
        asset.approve(TOKEN, 1000);
        token.wrap(debtor, 1000);
        vm.stopPrank();
        send(debtor, 1100, 2);
        assertFalse(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), 1100);

        asset.mint(debtor, 1000);
        vm.startPrank(debtor);
        asset.approve(TOKEN, 1000);
        token.wrap(debtor, 1000);
        vm.stopPrank();
        send(debtor, 1000, 2);
        assertTrue(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), 1100);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 400);
    }

    function testInvalidInvoiceTermsFailClosed() public {
        VaelcorReceivablesEscrow invalid = enrollAndAuthenticate(1000, 0);
        prepareFor(invalid, financierA, 600, 570);
        sendTo(invalid, financierA, 570, 1);
        assertEq(decrypt(invalid.fundedFace(), address(invalid), supplierKey), 0);
        assertEq(decrypt(invalid.remainingCapacityValue(), address(invalid), supplierKey), 0);
        assertEq(decrypt(invalid.financierRefund(financierA), address(invalid), aKey), 570);
    }

    function testRejectedFinancingCannotCloseBeforeValidRetry() public {
        authenticateDebtor();
        (externalEuint128 hi, bytes memory hp) = encryptUint128(999, address(escrow), financierA);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(escrow), financierA);
        (externalEuint64 face, bytes memory fp) = encryptUint64(600, address(escrow), financierA);
        (externalEuint64 price, bytes memory pp) = encryptUint64(570, address(escrow), financierA);
        vm.prank(financierA);
        escrow.prepareFinancing(hi, hp, lo, lp, face, fp, price, pp);
        send(financierA, 570, 1);

        vm.prank(debtor);
        vm.expectRevert(VaelcorReceivablesEscrow.Phase.selector);
        escrow.prepareRepayment();

        vm.prank(financierA);
        escrow.withdrawFinancingRefund();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        closeFinancing();
        vm.prank(debtor);
        escrow.prepareRepayment();
        send(debtor, 1000, 2);
        assertTrue(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
    }

    function testSettlementCannotUnlockWithoutFundedClaim() public {
        authenticateDebtor();
        (externalEuint128 hi, bytes memory hp) = encryptUint128(999, address(escrow), financierA);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(escrow), financierA);
        (externalEuint64 face, bytes memory fp) = encryptUint64(600, address(escrow), financierA);
        (externalEuint64 price, bytes memory pp) = encryptUint64(570, address(escrow), financierA);
        vm.prank(financierA);
        escrow.prepareFinancing(hi, hp, lo, lp, face, fp, price, pp);
        send(financierA, 570, 1);
        closeFinancing();
        vm.prank(debtor);
        escrow.prepareRepayment();
        send(debtor, 1000, 2);
        assertFalse(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), 1000);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), 0);
    }

    function testFinancingCloseIsOneWayAndRejectsLateCallbacks() public {
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        closeFinancing();

        (externalEuint128 hi, bytes memory hp) = encryptUint128(777, address(escrow), financierA);
        (externalEuint128 lo, bytes memory lp) = encryptUint128(888, address(escrow), financierA);
        (externalEuint64 face, bytes memory fp) = encryptUint64(300, address(escrow), financierA);
        (externalEuint64 price, bytes memory pp) = encryptUint64(285, address(escrow), financierA);
        vm.prank(financierA);
        vm.expectRevert(VaelcorReceivablesEscrow.Unauthorized.selector);
        escrow.prepareFinancing(hi, hp, lo, lp, face, fp, price, pp);

        uint256 generation = escrow.financingOfferGeneration(financierA);
        vm.prank(TOKEN);
        vm.expectRevert(VaelcorReceivablesEscrow.Phase.selector);
        escrow.onConfidentialTransferReceived(
            financierA, financierA, euint64.wrap(bytes32(0)), abi.encode(uint256(1), generation)
        );
    }
}
