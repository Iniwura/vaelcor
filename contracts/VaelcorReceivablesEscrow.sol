// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FHE, ebool, euint64, euint128, externalEuint64, externalEuint128} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// @dev ERC-7984 confidential transfer surface used for standalone withdrawals.
/// The token itself remains the only source of authenticated receipt callbacks.
interface IERC7984ConfidentialTransfer {
    function confidentialTransfer(address to, euint64 amount) external returns (euint64);
}

/// @notice Confidential receivables financing with authenticated ERC-7984 receipts.
/// @dev All financial quantities remain encrypted. The token-supplied `actual` handle
/// is the only amount admitted to financing or repayment accounting.
contract VaelcorReceivablesEscrow is ZamaBscConfig {
    error Unauthorized();
    error Replay();
    error InvalidRole();
    error WrongChain();
    error TokenUnavailable();
    error Reentrant();
    error Phase();

    address public constant token = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    address public immutable supplier;
    address public immutable debtor;

    struct Offer {
        euint64 face;
        euint64 price;
        ebool identityMatched;
        uint256 generation;
        bool prepared;
        bool processed;
    }

    euint128 private identityHi;
    euint128 private identityLo;
    euint64 private invoiceFace;
    euint64 private remainingCapacity;
    euint64 public fundedFace;
    euint64 public financingProceeds;
    euint64 public supplierResidual;
    euint64 public repaymentRefund;
    ebool public settlementEligible;
    ebool private debtorIdentityMatched;
    ebool private invoiceTermsValid;
    bool public enrolled;
    bool public debtorAuthenticationPrepared;
    bool public repaymentPrepared;
    bool public repaymentProcessed;
    bool public financingStarted;
    bool public financingClosed;
    uint256 public pendingOfferCount;
    bool private entered;

    mapping(address => bool) public registeredFinancier;
    mapping(address => Offer) private offers;
    mapping(address => euint64) private acceptedFace;
    mapping(address => euint64) private financingRefund;

    modifier nonReentrant() {
        if (entered) revert Reentrant();
        entered = true;
        _;
        entered = false;
    }

    constructor(address s, address d) {
        if (block.chainid != 31337 && block.chainid != 97) revert WrongChain();
        if (s == address(0) || d == address(0) || s == d || msg.sender != s) revert InvalidRole();
        if (token.code.length == 0) revert TokenUnavailable();
        supplier = s;
        debtor = d;
        fundedFace = FHE.asEuint64(0);
        financingProceeds = FHE.asEuint64(0);
        supplierResidual = FHE.asEuint64(0);
        repaymentRefund = FHE.asEuint64(0);
        settlementEligible = FHE.asEbool(false);
        debtorIdentityMatched = FHE.asEbool(false);
        invoiceTermsValid = FHE.asEbool(false);
        _allowSupplierState();
        FHE.allow(repaymentRefund, debtor);
        FHE.allow(settlementEligible, debtor);
        FHE.allowThis(debtorIdentityMatched);
    }

    function registerFinancier(address financier) external {
        if (msg.sender != supplier || financier == address(0) || registeredFinancier[financier]) revert Unauthorized();
        registeredFinancier[financier] = true;
    }

    function enroll(
        externalEuint128 hi,
        bytes calldata hiProof,
        externalEuint128 lo,
        bytes calldata loProof,
        externalEuint64 face,
        bytes calldata faceProof,
        externalEuint64 capacity,
        bytes calldata capacityProof
    ) external nonReentrant {
        if (msg.sender != supplier || enrolled) revert Unauthorized();
        enrolled = true;
        identityHi = FHE.fromExternal(hi, hiProof);
        identityLo = FHE.fromExternal(lo, loProof);
        invoiceFace = FHE.fromExternal(face, faceProof);
        remainingCapacity = FHE.fromExternal(capacity, capacityProof);
        FHE.allowThis(identityHi);
        FHE.allowThis(identityLo);
        FHE.allowThis(invoiceFace);
        FHE.allowThis(remainingCapacity);
        invoiceTermsValid = FHE.and(
            FHE.gt(invoiceFace, FHE.asEuint64(0)),
            FHE.and(FHE.gt(remainingCapacity, FHE.asEuint64(0)), FHE.le(remainingCapacity, invoiceFace))
        );
        FHE.allowThis(invoiceTermsValid);
        FHE.allow(invoiceFace, supplier);
        FHE.allow(remainingCapacity, supplier);
    }

    function authenticateDebtor(
        externalEuint128 hi,
        bytes calldata hiProof,
        externalEuint128 lo,
        bytes calldata loProof,
        externalEuint64 face,
        bytes calldata faceProof
    ) external nonReentrant {
        if (msg.sender != debtor || !enrolled || debtorAuthenticationPrepared || repaymentPrepared) revert Unauthorized();
        debtorAuthenticationPrepared = true;
        euint128 suppliedHi = FHE.fromExternal(hi, hiProof);
        euint128 suppliedLo = FHE.fromExternal(lo, loProof);
        euint64 suppliedFace = FHE.fromExternal(face, faceProof);
        debtorIdentityMatched = FHE.and(
            FHE.eq(identityHi, suppliedHi), FHE.and(FHE.eq(identityLo, suppliedLo), FHE.eq(invoiceFace, suppliedFace))
        );
        FHE.allowThis(debtorIdentityMatched);
    }

    function prepareFinancing(
        externalEuint128 hi,
        bytes calldata hiProof,
        externalEuint128 lo,
        bytes calldata loProof,
        externalEuint64 face,
        bytes calldata faceProof,
        externalEuint64 price,
        bytes calldata priceProof
    ) external nonReentrant {
        if (
            !registeredFinancier[msg.sender] || !enrolled || !debtorAuthenticationPrepared || repaymentPrepared
                || financingClosed
        ) {
            revert Unauthorized();
        }
        Offer storage offer = offers[msg.sender];
        if (offer.prepared && !offer.processed) revert Phase();
        if (!offer.prepared || offer.processed) pendingOfferCount += 1;
        offer.generation += 1;
        offer.prepared = true;
        offer.processed = false;
        offer.face = FHE.fromExternal(face, faceProof);
        offer.price = FHE.fromExternal(price, priceProof);
        offer.identityMatched = _matchIdentity(hi, hiProof, lo, loProof);
        FHE.allowThis(offer.face);
        FHE.allowThis(offer.price);
        FHE.allowThis(offer.identityMatched);
    }

    /// @notice Supplier closes financing after all prepared offers have been resolved.
    /// @dev This explicit lifecycle boundary prevents a rejected callback from making
    /// repayment available before a valid financing claim has been reviewed.
    function closeFinancing() external {
        if (msg.sender != supplier || !enrolled || !financingStarted || financingClosed || pendingOfferCount != 0) {
            revert Phase();
        }
        financingClosed = true;
    }

    /// @notice Supplier cancels a prepared offer that never received its token callback.
    /// @dev Cancellation resolves only the offer lifecycle state. It cannot alter funded
    /// claims or refund liabilities, and the processed flag makes any late callback replay.
    function cancelFinancingOffer(address financier) external {
        if (msg.sender != supplier) revert Unauthorized();
        Offer storage offer = offers[financier];
        if (financingClosed || !offer.prepared || offer.processed || pendingOfferCount == 0) revert Phase();
        offer.processed = true;
        pendingOfferCount -= 1;
    }

    function prepareRepayment() external {
        if (
            msg.sender != debtor || !enrolled || repaymentPrepared || !financingClosed || !hasFinancingActivity()
                || pendingOfferCount != 0
        ) {
            revert Phase();
        }
        repaymentPrepared = true;
    }

    function onConfidentialTransferReceived(address operator, address from, euint64 actual, bytes calldata data)
        external
        nonReentrant
        returns (ebool accepted)
    {
        if (msg.sender != token || operator != from) revert Unauthorized();
        if (data.length != 64) revert Replay();
        (uint256 action, uint256 generation) = abi.decode(data, (uint256, uint256));
        if (action == 1) {
            _receiveFinancing(from, actual, generation);
        } else if (action == 2) {
            _receiveRepayment(from, actual);
        } else {
            revert Phase();
        }
        accepted = FHE.asEbool(true);
        FHE.allowTransient(accepted, token);
    }

    function _receiveFinancing(address financier, euint64 actual, uint256 generation) private {
        if (!registeredFinancier[financier]) revert Unauthorized();
        if (financingClosed) revert Phase();
        Offer storage offer = offers[financier];
        if (!offer.prepared || offer.processed || offer.generation != generation) revert Replay();
        if (pendingOfferCount == 0) revert Replay();
        pendingOfferCount -= 1;
        offer.processed = true;
        financingStarted = true;
        euint64 zero = FHE.asEuint64(0);
        ebool valid = FHE.and(
            FHE.and(FHE.and(offer.identityMatched, debtorIdentityMatched), invoiceTermsValid),
            FHE.and(
                FHE.gt(offer.face, zero),
                FHE.and(
                    FHE.gt(offer.price, zero),
                    FHE.and(
                        FHE.le(offer.price, offer.face),
                        FHE.and(FHE.le(offer.face, remainingCapacity), FHE.eq(actual, offer.price))
                    )
                )
            )
        );
        euint64 accepted = FHE.select(valid, offer.face, zero);
        acceptedFace[financier] = _fresh(_add(acceptedFace[financier], accepted));
        financingRefund[financier] = _fresh(_add(financingRefund[financier], FHE.select(valid, zero, actual)));
        // Keep the aggregate operation graph distinct from each financier's tranche
        // graph. This prevents the local FHE ACL simulator from aliasing equal-valued
        // handles and carrying a beneficiary permission onto the global aggregate.
        fundedFace = _fresh(FHE.add(FHE.add(fundedFace, accepted), FHE.asEuint64(0)));
        remainingCapacity = _fresh(FHE.sub(remainingCapacity, accepted));
        financingProceeds = _fresh(FHE.add(financingProceeds, FHE.select(valid, actual, zero)));
        FHE.allowThis(acceptedFace[financier]);
        FHE.allow(acceptedFace[financier], financier);
        FHE.allowThis(financingRefund[financier]);
        FHE.allow(financingRefund[financier], financier);
        _allowUpdatedState();
    }

    function _receiveRepayment(address from, euint64 actual) private {
        if (from != debtor || !repaymentPrepared) revert Replay();
        repaymentProcessed = true;
        euint64 zero = FHE.asEuint64(0);
        ebool exact = FHE.and(FHE.eq(actual, invoiceFace), FHE.and(debtorIdentityMatched, FHE.ne(fundedFace, zero)));
        ebool firstExactSettlement = FHE.and(FHE.not(settlementEligible), exact);
        repaymentRefund = FHE.add(repaymentRefund, FHE.select(firstExactSettlement, zero, actual));
        supplierResidual = FHE.select(firstExactSettlement, FHE.sub(invoiceFace, fundedFace), supplierResidual);
        settlementEligible = FHE.or(settlementEligible, exact);
        FHE.allowThis(settlementEligible);
        _allowUpdatedState();
        FHE.allow(repaymentRefund, debtor);
        FHE.allow(settlementEligible, debtor);
    }

    function withdrawFinancingRefund() external nonReentrant {
        address financier = msg.sender;
        if (!registeredFinancier[financier]) revert Unauthorized();
        euint64 liability = financingRefund[financier];
        FHE.allowTransient(liability, token);
        euint64 actual = IERC7984ConfidentialTransfer(token).confidentialTransfer(financier, liability);
        financingRefund[financier] = FHE.sub(liability, actual);
        FHE.allowThis(financingRefund[financier]);
        FHE.allow(financingRefund[financier], financier);
    }

    function withdrawFinancingProceeds() external nonReentrant {
        if (msg.sender != supplier) revert Unauthorized();
        FHE.allowTransient(financingProceeds, token);
        euint64 actual = IERC7984ConfidentialTransfer(token).confidentialTransfer(supplier, financingProceeds);
        financingProceeds = FHE.sub(financingProceeds, actual);
        FHE.allowThis(financingProceeds);
        FHE.allow(financingProceeds, supplier);
    }

    function withdrawRepaymentRefund() external nonReentrant {
        if (msg.sender != debtor) revert Unauthorized();
        FHE.allowTransient(repaymentRefund, token);
        euint64 actual = IERC7984ConfidentialTransfer(token).confidentialTransfer(debtor, repaymentRefund);
        repaymentRefund = FHE.sub(repaymentRefund, actual);
        FHE.allowThis(repaymentRefund);
        FHE.allow(repaymentRefund, debtor);
    }

    function withdrawFinancierEntitlement() external nonReentrant {
        address financier = msg.sender;
        if (!registeredFinancier[financier] || !repaymentProcessed) revert Unauthorized();
        euint64 payableAmount = FHE.select(settlementEligible, acceptedFace[financier], FHE.asEuint64(0));
        FHE.allowThis(payableAmount);
        FHE.allow(payableAmount, financier);
        FHE.allowTransient(payableAmount, token);
        euint64 actual = IERC7984ConfidentialTransfer(token).confidentialTransfer(financier, payableAmount);
        acceptedFace[financier] = FHE.sub(acceptedFace[financier], actual);
        FHE.allowThis(acceptedFace[financier]);
        FHE.allow(acceptedFace[financier], financier);
    }

    function withdrawSupplierResidual() external nonReentrant {
        if (msg.sender != supplier || !repaymentProcessed) revert Unauthorized();
        euint64 payableAmount = FHE.select(settlementEligible, supplierResidual, FHE.asEuint64(0));
        FHE.allowThis(payableAmount);
        FHE.allow(payableAmount, supplier);
        FHE.allowTransient(payableAmount, token);
        euint64 actual = IERC7984ConfidentialTransfer(token).confidentialTransfer(supplier, payableAmount);
        supplierResidual = FHE.sub(supplierResidual, actual);
        FHE.allowThis(supplierResidual);
        FHE.allow(supplierResidual, supplier);
    }

    function financierAcceptedFace(address financier) external view returns (euint64) {
        return acceptedFace[financier];
    }

    function financierRefund(address financier) external view returns (euint64) {
        return financingRefund[financier];
    }

    function financingOfferGeneration(address financier) external view returns (uint256) {
        return offers[financier].generation;
    }

    function remainingCapacityValue() external view returns (euint64) {
        return remainingCapacity;
    }

    function _add(euint64 left, euint64 right) private returns (euint64 result) {
        result = FHE.add(left, right);
    }

    function _fresh(euint64 value) private returns (euint64 result) {
        result = FHE.select(FHE.asEbool(true), value, FHE.asEuint64(0));
    }

    function _matchIdentity(externalEuint128 hi, bytes calldata hiProof, externalEuint128 lo, bytes calldata loProof)
        private
        returns (ebool)
    {
        return
            FHE.and(
                FHE.eq(identityHi, FHE.fromExternal(hi, hiProof)), FHE.eq(identityLo, FHE.fromExternal(lo, loProof))
            );
    }

    function hasFinancingActivity() public view returns (bool) {
        return financingStarted;
    }

    function _allowSupplierState() private {
        FHE.allowThis(fundedFace);
        FHE.allowThis(financingProceeds);
        FHE.allowThis(supplierResidual);
        FHE.allow(fundedFace, supplier);
        FHE.allow(financingProceeds, supplier);
        FHE.allow(supplierResidual, supplier);
    }

    function _allowUpdatedState() private {
        FHE.allowThis(fundedFace);
        FHE.allowThis(financingProceeds);
        FHE.allowThis(remainingCapacity);
        FHE.allowThis(supplierResidual);
        FHE.allowThis(repaymentRefund);
        FHE.allow(fundedFace, supplier);
        FHE.allow(financingProceeds, supplier);
        FHE.allow(remainingCapacity, supplier);
        FHE.allow(supplierResidual, supplier);
    }
}
