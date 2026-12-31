// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/// @notice Un-deployed pilot candidate. Amount fields are placeholders for the
/// official Zama encrypted types and are intentionally not presented as live.
/// The release gate remains outside this source until bytecode and FHE semantics
/// are independently verified in the approved environment.
contract ConfidentialReceivablesEscrow {
    enum Status {
        Enrolled,
        Funded,
        Refundable,
        RepaidPendingSettlement,
        Settled
    }

    struct Invoice {
        address issuer;
        address supplier;
        address debtor;
        uint128 face;
        uint128 assignableCeiling;
        uint128 committedFace;
        uint128 fundedFace;
        uint128 repaid;
        uint128 refundableLiability;
        Status status;
    }

    struct Offer {
        address financier;
        uint128 assignedFace;
        uint128 consideration;
        bool funded;
    }

    struct Payout {
        uint128 entitlement;
        uint128 paid;
    }

    mapping(bytes32 => Invoice) public invoices;
    mapping(bytes32 => mapping(bytes32 => Offer)) public offers;
    mapping(bytes32 => mapping(address => uint128)) public fundedClaims;
    mapping(bytes32 => mapping(address => Payout)) public payouts;
    mapping(address => mapping(uint256 => bool)) public usedAuthorizationNonce;
    mapping(bytes32 => bool) public usedIdempotency;
    bool private entered;

    modifier nonReentrant() {
        require(!entered, "REENTRANCY");
        entered = true;
        _;
        entered = false;
    }

    function enroll(bytes32 invoiceId, address supplier, address debtor, uint128 face, uint128 assignableCeiling)
        external
    {
        require(invoices[invoiceId].issuer == address(0), "EXISTS");
        require(face > 0 && assignableCeiling > 0 && assignableCeiling <= face, "BAD_CAPACITY");
        invoices[invoiceId] =
            Invoice(msg.sender, supplier, debtor, face, assignableCeiling, 0, 0, 0, 0, Status.Enrolled);
    }

    function commit(
        bytes32 invoiceId,
        bytes32 offerId,
        address financier,
        uint128 assignedFace,
        uint128 consideration,
        uint256 nonce
    ) external {
        Invoice storage invoice = invoices[invoiceId];
        require(msg.sender == invoice.issuer || msg.sender == invoice.supplier, "UNAUTHORIZED");
        require(!usedAuthorizationNonce[financier][nonce], "REPLAY");
        require(assignedFace > 0 && invoice.committedFace + assignedFace <= invoice.assignableCeiling, "BAD_CAPACITY");
        usedAuthorizationNonce[financier][nonce] = true;
        invoice.committedFace += assignedFace;
        offers[invoiceId][offerId] = Offer(financier, assignedFace, consideration, false);
    }

    function recordExactFunding(bytes32 invoiceId, bytes32 offerId, uint128 actual) external {
        Invoice storage invoice = invoices[invoiceId];
        Offer storage offer = offers[invoiceId][offerId];
        require(msg.sender == invoice.issuer || msg.sender == offer.financier, "UNAUTHORIZED");
        require(!offer.funded && actual == offer.assignedFace, "EXACT_FUNDING_REQUIRED");
        offer.funded = true;
        invoice.fundedFace += actual;
        fundedClaims[invoiceId][offer.financier] += actual;
        invoice.status = Status.Funded;
    }

    function recordRepayment(bytes32 invoiceId, uint128 actual) external {
        Invoice storage invoice = invoices[invoiceId];
        require(msg.sender == invoice.debtor, "UNAUTHORIZED");
        require(actual > 0, "ZERO_REPAYMENT");
        if (actual < invoice.face || actual > invoice.face) {
            invoice.refundableLiability += actual;
            invoice.status = Status.Refundable;
            return;
        }
        invoice.repaid = actual;
        invoice.status = Status.RepaidPendingSettlement;
    }

    function settle(bytes32 invoiceId, address[] calldata financiers, uint128[] calldata claims) external {
        Invoice storage invoice = invoices[invoiceId];
        require(
            invoice.status == Status.RepaidPendingSettlement && invoice.repaid == invoice.face,
            "FULL_REPAYMENT_REQUIRED"
        );
        require(financiers.length == claims.length, "LENGTH_MISMATCH");
        uint128 total;
        for (uint256 i; i < financiers.length; i++) {
            require(claims[i] > 0 && claims[i] <= fundedClaims[invoiceId][financiers[i]], "UNFUNDED_CLAIM");
            total += claims[i];
            payouts[invoiceId][financiers[i]] = Payout(claims[i], 0);
        }
        require(total == invoice.fundedFace && total <= invoice.face, "CONSERVATION_FAILURE");
        payouts[invoiceId][invoice.supplier] = Payout(uint128(invoice.face - total), 0);
        invoice.status = Status.Settled;
    }

    function recordActualPayout(bytes32 invoiceId, address recipient, uint128 actual, bytes32 idempotencyKey)
        external
        nonReentrant
    {
        require(invoices[invoiceId].status == Status.Settled, "NOT_SETTLED");
        require(msg.sender == recipient, "RECIPIENT_ONLY");
        require(!usedIdempotency[idempotencyKey], "DUPLICATE_PAYOUT");
        Payout storage payout = payouts[invoiceId][recipient];
        require(actual > 0 && actual <= payout.entitlement - payout.paid, "PAYOUT_EXCEEDS_REMAINING");
        usedIdempotency[idempotencyKey] = true;
        payout.paid += actual;
    }
}
