// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {VaelcorReceivablesEscrowTest} from "./VaelcorReceivablesEscrow.t.sol";

interface IVaelcorInvariantHarness {
    function actionFundA() external;
    function actionRejectB() external;
    function actionAcceptB() external;
    function actionCloseFinancing() external;
    function actionUnsuccessfulRepayment() external;
    function actionSettle() external;
    function actionRepeatRepayment() external;
}

contract VaelcorReceivablesEscrowInvariantHandler {
    address private immutable harness;

    constructor(address h) {
        harness = h;
    }

    function actionFundA() external {
        IVaelcorInvariantHarness(harness).actionFundA();
    }

    function actionRejectB() external {
        IVaelcorInvariantHarness(harness).actionRejectB();
    }

    function actionAcceptB() external {
        IVaelcorInvariantHarness(harness).actionAcceptB();
    }

    function actionCloseFinancing() external {
        IVaelcorInvariantHarness(harness).actionCloseFinancing();
    }

    function actionUnsuccessfulRepayment() external {
        IVaelcorInvariantHarness(harness).actionUnsuccessfulRepayment();
    }

    function actionSettle() external {
        IVaelcorInvariantHarness(harness).actionSettle();
    }

    function actionRepeatRepayment() external {
        IVaelcorInvariantHarness(harness).actionRepeatRepayment();
    }
}

contract VaelcorReceivablesEscrowInvariantTest is VaelcorReceivablesEscrowTest {
    VaelcorReceivablesEscrowInvariantHandler handler;
    uint256 private modelStage;

    function setUp() public override(VaelcorReceivablesEscrowTest) {
        super.setUp();
        handler = new VaelcorReceivablesEscrowInvariantHandler(address(this));
        targetContract(address(handler));
    }

    modifier onlyHandler() {
        require(msg.sender == address(handler), "handler only");
        _;
    }

    function actionFundA() external onlyHandler {
        if (modelStage != 0) return;
        authenticateDebtor();
        prepare(financierA, 600, 570);
        send(financierA, 570, 1);
        modelStage = 1;
    }

    function actionRejectB() external onlyHandler {
        if (modelStage != 1) return;
        prepare(financierB, 500, 475);
        send(financierB, 475, 1);
        modelStage = 2;
    }

    function actionAcceptB() external onlyHandler {
        if (modelStage != 2) return;
        prepare(financierB, 300, 285);
        send(financierB, 285, 1);
        modelStage = 3;
    }

    function actionUnsuccessfulRepayment() external onlyHandler {
        if (modelStage != 4) return;
        vm.prank(debtor);
        escrow.prepareRepayment();
        send(debtor, 900, 2);
        modelStage = 5;
    }

    function actionSettle() external onlyHandler {
        if (modelStage != 5) return;
        asset.mint(debtor, 1000);
        vm.startPrank(debtor);
        asset.approve(TOKEN, 1000);
        token.wrap(debtor, 1000);
        vm.stopPrank();
        send(debtor, 1000, 2);
        modelStage = 6;
    }

    function actionRepeatRepayment() external onlyHandler {
        if (modelStage != 6) return;
        asset.mint(debtor, 1000);
        vm.startPrank(debtor);
        asset.approve(TOKEN, 1000);
        token.wrap(debtor, 1000);
        vm.stopPrank();
        send(debtor, 1000, 2);
        modelStage = 7;
    }

    function actionCloseFinancing() external onlyHandler {
        if (modelStage != 3) return;
        vm.prank(supplier);
        escrow.closeFinancing();
        modelStage = 4;
    }

    function invariantEncryptedAccountingMatchesStatefulModel() public {
        uint64 expectedFunded;
        uint64 expectedProceeds;
        uint64 expectedCapacity = 1000;
        uint64 expectedResidual;
        uint64 expectedRepaymentRefund;
        if (modelStage >= 1) {
            expectedFunded = 600;
            expectedProceeds = 570;
            expectedCapacity = 400;
        }
        if (modelStage >= 2) expectedRepaymentRefund = 0;
        if (modelStage >= 3) {
            expectedFunded = 900;
            expectedProceeds = 855;
            expectedCapacity = 100;
        }
        if (modelStage >= 5) expectedRepaymentRefund = 900;
        if (modelStage >= 6) {
            expectedResidual = 100;
            expectedRepaymentRefund = 900;
        }
        if (modelStage >= 7) expectedRepaymentRefund = 1900;

        assertEq(decrypt(escrow.fundedFace(), address(escrow), supplierKey), expectedFunded);
        assertEq(decrypt(escrow.financingProceeds(), address(escrow), supplierKey), expectedProceeds);
        assertEq(decrypt(escrow.remainingCapacityValue(), address(escrow), supplierKey), expectedCapacity);
        assertEq(decrypt(escrow.supplierResidual(), address(escrow), supplierKey), expectedResidual);
        assertEq(decrypt(escrow.repaymentRefund(), address(escrow), debtorKey), expectedRepaymentRefund);
        assertEq(escrow.pendingOfferCount(), 0);
        if (modelStage >= 6) assertTrue(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
        if (modelStage < 6) assertFalse(decrypt(escrow.settlementEligible(), address(escrow), debtorKey));
    }
}
