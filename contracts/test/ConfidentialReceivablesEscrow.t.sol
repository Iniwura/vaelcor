pragma solidity ^0.8.30;

import "../ConfidentialReceivablesEscrow.sol";

contract EscrowActor {
    function enroll(
        ConfidentialReceivablesEscrow escrow,
        bytes32 id,
        address supplier,
        address debtor,
        uint128 face,
        uint128 ceiling
    ) external {
        escrow.enroll(id, supplier, debtor, face, ceiling);
    }

    function commit(
        ConfidentialReceivablesEscrow escrow,
        bytes32 id,
        bytes32 offer,
        address financier,
        uint128 assigned,
        uint128 price,
        uint256 nonce
    ) external {
        escrow.commit(id, offer, financier, assigned, price, nonce);
    }

    function fund(ConfidentialReceivablesEscrow escrow, bytes32 id, bytes32 offer, uint128 actual) external {
        escrow.recordExactFunding(id, offer, actual);
    }

    function repay(ConfidentialReceivablesEscrow escrow, bytes32 id, uint128 actual) external {
        escrow.recordRepayment(id, actual);
    }

    function settle(
        ConfidentialReceivablesEscrow escrow,
        bytes32 id,
        address[] calldata financiers,
        uint128[] calldata claims
    ) external {
        escrow.settle(id, financiers, claims);
    }

    function payout(ConfidentialReceivablesEscrow escrow, bytes32 id, address recipient, uint128 actual, bytes32 key)
        external
    {
        escrow.recordActualPayout(id, recipient, actual, key);
    }
}

contract ConfidentialReceivablesEscrowTest {
    function testExactLifecycleAndRetrySafePayout() public {
        ConfidentialReceivablesEscrow escrow = new ConfidentialReceivablesEscrow();
        EscrowActor issuer = new EscrowActor();
        EscrowActor supplier = new EscrowActor();
        EscrowActor debtor = new EscrowActor();
        EscrowActor financier = new EscrowActor();
        bytes32 invoiceId = keccak256("invoice-1");
        bytes32 offerId = keccak256("offer-1");

        issuer.enroll(escrow, invoiceId, address(supplier), address(debtor), 1000, 800);
        issuer.commit(escrow, invoiceId, offerId, address(financier), 600, 570, 1);
        financier.fund(escrow, invoiceId, offerId, 600);
        debtor.repay(escrow, invoiceId, 1000);
        address[] memory financiers = new address[](1);
        uint128[] memory claims = new uint128[](1);
        financiers[0] = address(financier);
        claims[0] = 600;
        issuer.settle(escrow, invoiceId, financiers, claims);
        financier.payout(escrow, invoiceId, address(financier), 400, keccak256("payout-1"));
        financier.payout(escrow, invoiceId, address(financier), 200, keccak256("payout-2"));
        (,,,,,,,,, ConfidentialReceivablesEscrow.Status status) = escrow.invoices(invoiceId);
        require(status == ConfidentialReceivablesEscrow.Status.Settled, "not settled");
    }

    function testPartialRepaymentBecomesRefundable() public {
        ConfidentialReceivablesEscrow escrow = new ConfidentialReceivablesEscrow();
        EscrowActor issuer = new EscrowActor();
        EscrowActor supplier = new EscrowActor();
        EscrowActor debtor = new EscrowActor();
        bytes32 invoiceId = keccak256("invoice-2");
        issuer.enroll(escrow, invoiceId, address(supplier), address(debtor), 1000, 800);
        debtor.repay(escrow, invoiceId, 400);
        (,,,,,,,,, ConfidentialReceivablesEscrow.Status status) = escrow.invoices(invoiceId);
        require(status == ConfidentialReceivablesEscrow.Status.Refundable, "not refundable");
    }

    function testUnfundedClaimFailsClosed() public {
        ConfidentialReceivablesEscrow escrow = new ConfidentialReceivablesEscrow();
        EscrowActor issuer = new EscrowActor();
        EscrowActor supplier = new EscrowActor();
        EscrowActor debtor = new EscrowActor();
        EscrowActor financier = new EscrowActor();
        bytes32 invoiceId = keccak256("invoice-3");
        issuer.enroll(escrow, invoiceId, address(supplier), address(debtor), 1000, 800);
        debtor.repay(escrow, invoiceId, 1000);
        address[] memory financiers = new address[](1);
        uint128[] memory claims = new uint128[](1);
        financiers[0] = address(financier);
        claims[0] = 1;
        (bool ok,) = address(issuer).call(abi.encodeCall(EscrowActor.settle, (escrow, invoiceId, financiers, claims)));
        require(!ok, "unfunded claim accepted");
    }
}
