// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FHE, ebool, euint64, euint128, externalEuint128, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {ITokenProbe} from "./ReceiptProbe.sol";

/// Product settlement candidate. Amounts are encrypted and can enter accounting only
/// through the authenticated ERC-7984 callback's `actual` handle.
contract VaelcorConfidentialSettlement is ZamaBscConfig {
    error Unauthorized();
    error Replay();
    error WrongChain();
    error InvalidRole();
    error TokenUnavailable();
    error Reentrant();
    error Phase();
    error Conservation();
    error DuplicateEntitlement();
    address public constant token = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    address public immutable payer;
    address public immutable supplier;
    address public immutable debtor;
    euint128 private identityHi;
    euint128 private identityLo;
    euint64 public capacity;
    euint64 public face;
    euint64 private invoiceFace;
    euint64 public price;
    ebool public identityMatched;
    euint64 public funded;
    euint64 public refund;
    euint64 public proceeds;
    mapping(address => euint64) private financierEntitlement;
    euint64 public supplierResidual;
    ebool public settlementEligible;
    bool public enrolled;
    bool public financingPrepared;
    bool public financingProcessed;
    bool public repaymentPrepared;
    bool public repaymentProcessed;
    bool public settled;
    mapping(address => bool) public financierEntitlementUsed;
    mapping(address => bool) public registeredFinancier;
    address[] public financiers;
    bool public supplierEntitlementUsed;
    bool private entered;

    modifier nonReentrant() {
        if (entered) revert Reentrant();
        entered = true;
        _;
        entered = false;
    }

    constructor(address p, address s, address d) {
        if (
            (block.chainid != 31337 && block.chainid != 97) || p == address(0) || s == address(0) || d == address(0)
                || p == s || p == d || s == d || msg.sender != p
        ) revert InvalidRole();
        if (token.code.length == 0) revert TokenUnavailable();
        payer = p;
        supplier = s;
        debtor = d;
        funded = FHE.asEuint64(0);
        refund = FHE.asEuint64(0);
        proceeds = FHE.asEuint64(0);
        supplierResidual = FHE.asEuint64(0);
        settlementEligible = FHE.asEbool(false);
        FHE.allowThis(funded);
        FHE.allow(funded, payer);
        FHE.allow(funded, payer);
        FHE.allowThis(refund);
        FHE.allowThis(proceeds);
        FHE.allow(proceeds, supplier);
        FHE.allowThis(supplierResidual);
        FHE.allowThis(settlementEligible);
        FHE.allow(settlementEligible, debtor);
        FHE.allow(settlementEligible, debtor);
        FHE.allow(settlementEligible, debtor);
        FHE.allow(settlementEligible, debtor);
        FHE.allow(settlementEligible, debtor);
        FHE.allow(settlementEligible, debtor);
        FHE.allow(refund, p);
        FHE.allow(proceeds, s);
        FHE.allow(supplierResidual, s);
    }

    function registerFinancier(address f) external {
        if (msg.sender != supplier || f == address(0) || registeredFinancier[f]) revert Unauthorized();
        registeredFinancier[f] = true;
        financiers.push(f);
    }

    function setFinancierEntitlement(address f, euint64 amount) external {
        if (msg.sender != supplier || !registeredFinancier[f] || financierEntitlementUsed[f]) revert Unauthorized();
        financierEntitlement[f] = amount;
        FHE.allowThis(amount);
        FHE.allow(amount, f);
    }

    function enroll(
        externalEuint128 h,
        bytes calldata hp,
        externalEuint128 l,
        bytes calldata lp,
        externalEuint64 cap,
        bytes calldata cp
    ) external nonReentrant {
        if (msg.sender != supplier || enrolled) revert Unauthorized();
        enrolled = true;
        identityHi = FHE.fromExternal(h, hp);
        identityLo = FHE.fromExternal(l, lp);
        capacity = FHE.fromExternal(cap, cp);
        invoiceFace = capacity;
        FHE.allowThis(invoiceFace);
        FHE.allowThis(identityHi);
        FHE.allowThis(identityLo);
        FHE.allowThis(capacity);
        FHE.allow(capacity, payer);
    }

    function prepareFinancing(
        externalEuint128 h,
        bytes calldata hp,
        externalEuint128 l,
        bytes calldata lp,
        externalEuint64 requested,
        bytes calldata rp,
        externalEuint64 expected,
        bytes calldata ep
    ) external nonReentrant {
        if (msg.sender != payer || !enrolled || repaymentPrepared) {
            revert Phase();
        }
        financingPrepared = true;
        identityMatched = _matches(h, hp, l, lp);
        face = FHE.fromExternal(requested, rp);
        price = FHE.fromExternal(expected, ep);
        FHE.allowThis(identityMatched);
        FHE.allow(identityMatched, payer);
        FHE.allowThis(face);
        FHE.allowThis(price);
        FHE.allow(face, payer);
        FHE.allow(price, payer);
    }

    function _matches(externalEuint128 h, bytes calldata hp, externalEuint128 l, bytes calldata lp)
        internal
        returns (ebool)
    {
        return FHE.and(FHE.eq(identityHi, FHE.fromExternal(h, hp)), FHE.eq(identityLo, FHE.fromExternal(l, lp)));
    }

    function prepareRepayment() external nonReentrant {
        if (msg.sender != debtor || !financingProcessed || repaymentPrepared) revert Phase();
        repaymentPrepared = true;
    }

    function onConfidentialTransferReceived(address operator, address from, euint64 actual, bytes calldata data)
        external
        nonReentrant
        returns (ebool accepted)
    {
        if (msg.sender != token || operator != from) revert Unauthorized();
        uint256 action = abi.decode(data, (uint256));
        euint64 zero = FHE.asEuint64(0);
        if (action == 1) {
            if (from != payer && !registeredFinancier[from]) revert Unauthorized();
            if (!financingPrepared) revert Phase();
            financingProcessed = true;
            ebool valid = FHE.and(FHE.and(FHE.gt(price, zero), FHE.le(face, capacity)), FHE.eq(actual, price));
            euint64 acceptedFace = FHE.select(valid, face, zero);
            funded = FHE.add(funded, acceptedFace);
            capacity = FHE.sub(capacity, acceptedFace);
            refund = FHE.add(refund, FHE.select(valid, zero, actual));
            proceeds = FHE.add(proceeds, FHE.select(valid, actual, zero));
        } else if (action == 2) {
            if (from != debtor) revert Unauthorized();
            if (!repaymentPrepared || repaymentProcessed) revert Replay();
            repaymentProcessed = true;
            ebool exact = FHE.eq(actual, invoiceFace);
            supplierResidual = FHE.select(exact, FHE.sub(invoiceFace, funded), zero);
            refund = FHE.select(exact, refund, actual);
            for (uint256 i; i < financiers.length; i++) {
                address f = financiers[i];
                financierEntitlement[f] = FHE.select(exact, financierEntitlement[f], zero);
                FHE.allowThis(financierEntitlement[f]);
                FHE.allow(financierEntitlement[f], f);
            }
            settlementEligible = exact;
            settled = true;
        } else {
            revert Phase();
        }
        FHE.allowThis(funded);
        FHE.allowThis(capacity);
        FHE.allow(capacity, payer);
        FHE.allowThis(refund);
        FHE.allowThis(proceeds);
        FHE.allowThis(supplierResidual);
        FHE.allowThis(settlementEligible);
        FHE.allow(settlementEligible, debtor);
        FHE.allow(funded, payer);
        FHE.allow(refund, payer);
        FHE.allow(proceeds, supplier);
        FHE.allow(supplierResidual, supplier);
        accepted = FHE.asEbool(true);
        FHE.allowTransient(accepted, token);
    }

    function withdrawRefund() external nonReentrant {
        if (msg.sender != payer) revert Unauthorized();
        FHE.allowTransient(refund, token);
        euint64 a = ITokenProbe(token).confidentialTransfer(payer, refund);
        refund = FHE.sub(refund, a);
        FHE.allowThis(refund);
        FHE.allow(refund, payer);
    }

    function withdrawProceeds() external nonReentrant {
        if (msg.sender != supplier) revert Unauthorized();
        FHE.allowTransient(proceeds, token);
        euint64 a = ITokenProbe(token).confidentialTransfer(supplier, proceeds);
        proceeds = FHE.sub(proceeds, a);
        FHE.allowThis(proceeds);
        FHE.allow(proceeds, supplier);
    }

    function withdrawFinancierEntitlement() external nonReentrant {
        if (!registeredFinancier[msg.sender] || !settled || financierEntitlementUsed[msg.sender]) {
            revert Unauthorized();
        }
        financierEntitlementUsed[msg.sender] = true;
        euint64 entitlement = financierEntitlement[msg.sender];
        FHE.allowTransient(entitlement, token);
        euint64 a = ITokenProbe(token).confidentialTransfer(msg.sender, entitlement);
        financierEntitlement[msg.sender] = FHE.sub(entitlement, a);
        FHE.allowThis(financierEntitlement[msg.sender]);
        FHE.allow(financierEntitlement[msg.sender], msg.sender);
    }

    function withdrawSupplierResidual() external nonReentrant {
        if (msg.sender != supplier || !settled || supplierEntitlementUsed) revert Unauthorized();
        supplierEntitlementUsed = true;
        FHE.allowTransient(supplierResidual, token);
        euint64 a = ITokenProbe(token).confidentialTransfer(supplier, supplierResidual);
        supplierResidual = FHE.sub(supplierResidual, a);
        FHE.allowThis(supplierResidual);
        FHE.allow(supplierResidual, supplier);
    }
}
