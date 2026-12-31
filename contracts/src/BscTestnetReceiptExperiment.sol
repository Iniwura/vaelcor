// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {FHE, ebool, euint64, euint128, externalEuint128, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

import {ITokenProbe} from "./ReceiptProbe.sol";

/// Single-use synthetic receipt experiment only. No production or real funds.
abstract contract BscReceiptExperimentCore is ZamaBscConfig {
    error Unauthorized();
    error Replay();
    error WrongChain();
    error InvalidRole();
    error TokenUnavailable();
    error Reentrant();
    error NotProcessed();
    address public constant token = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    address public immutable payer;
    address public immutable supplier;
    euint128 private hi;
    euint128 private lo;
    euint64 private remaining;
    euint64 public claim;
    euint64 public refund;
    euint64 public proceeds;
    ebool public matched;
    bool public enrolled;
    bool public prepared;
    bool public processed;
    euint64 private requestedFace;
    euint64 private expectedPrice;

    bool private entered;

    modifier nonReentrant() {
        if (entered) revert Reentrant();
        entered = true;
        _;
        entered = false;
    }

    constructor(address p, address s, uint256 expectedChain) {
        if (block.chainid != expectedChain) revert WrongChain();
        if (
            p == address(0) || s == address(0) || p == s || p == token || s == token || p == address(this)
                || s == address(this) || msg.sender != p
        ) revert InvalidRole();
        if (token.code.length == 0) revert TokenUnavailable();
        payer = p;
        supplier = s;
        claim = FHE.asEuint64(0);
        refund = FHE.asEuint64(0);
        proceeds = FHE.asEuint64(0);
        FHE.allowThis(claim);
        FHE.allowThis(refund);
        FHE.allowThis(proceeds);
        FHE.allow(claim, p);
        FHE.allow(refund, p);
        FHE.allow(proceeds, s);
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
        hi = FHE.fromExternal(h, hp);
        lo = FHE.fromExternal(l, lp);
        remaining = FHE.fromExternal(cap, cp);
        FHE.allowThis(hi);
        FHE.allowThis(lo);
        FHE.allowThis(remaining);
    }

    function prepare(
        externalEuint128 h,
        bytes calldata hp,
        externalEuint128 l,
        bytes calldata lp,
        externalEuint64 a,
        bytes calldata ap,
        externalEuint64 p,
        bytes calldata pp
    ) external nonReentrant {
        if (msg.sender != payer || !enrolled || prepared) revert Unauthorized();
        prepared = true;
        matched = FHE.and(FHE.eq(hi, FHE.fromExternal(h, hp)), FHE.eq(lo, FHE.fromExternal(l, lp)));
        FHE.allowThis(matched);
        FHE.allow(matched, payer);
        requestedFace = FHE.fromExternal(a, ap);
        expectedPrice = FHE.fromExternal(p, pp);
        FHE.allowThis(requestedFace);
        FHE.allowThis(expectedPrice);
    }

    function onConfidentialTransferReceived(address operator, address from, euint64 actual, bytes calldata data)
        external
        nonReentrant
        returns (ebool accepted)
    {
        if (
            msg.sender != token || from != payer || operator != payer || !prepared
                || keccak256(data) != keccak256(abi.encode(uint256(1)))
        ) revert Unauthorized();
        if (processed) revert Replay();
        processed = true;
        euint64 zero = FHE.asEuint64(0);
        ebool valid = FHE.and(
            matched,
            FHE.and(
                FHE.gt(expectedPrice, zero),
                FHE.and(
                    FHE.le(expectedPrice, requestedFace),
                    FHE.and(FHE.le(requestedFace, remaining), FHE.eq(actual, expectedPrice))
                )
            )
        );
        claim = FHE.select(valid, requestedFace, zero);
        remaining = FHE.sub(remaining, claim);
        refund = FHE.select(valid, zero, actual);
        proceeds = FHE.select(valid, actual, zero);
        FHE.allowThis(remaining);
        FHE.allowThis(claim);
        FHE.allowThis(refund);
        FHE.allowThis(proceeds);
        FHE.allow(claim, payer);
        FHE.allow(refund, payer);
        FHE.allow(proceeds, supplier);
        accepted = FHE.asEbool(true);
        FHE.allowTransient(accepted, token);
    }

    function withdrawRefund() external nonReentrant {
        if (msg.sender != payer) revert Unauthorized();
        if (!processed) revert NotProcessed();
        FHE.allowTransient(refund, token);
        euint64 actual = ITokenProbe(token).confidentialTransfer(payer, refund);
        refund = FHE.sub(refund, actual);
        FHE.allowThis(refund);
        FHE.allow(refund, payer);
    }

    function withdrawProceeds() external nonReentrant {
        if (msg.sender != supplier) revert Unauthorized();
        if (!processed) revert NotProcessed();
        FHE.allowTransient(proceeds, token);
        euint64 actual = ITokenProbe(token).confidentialTransfer(supplier, proceeds);
        proceeds = FHE.sub(proceeds, actual);
        FHE.allowThis(proceeds);
        FHE.allow(proceeds, supplier);
    }
}

// Only this separately reviewed experimental artifact is eligible for a future authorized pilot.
contract BscTestnetReceiptExperiment is BscReceiptExperimentCore {
    constructor(address p, address s) BscReceiptExperimentCore(p, s, 97) {}
}

// This twin cannot be deployed on a public chain; same core and BSC config routing.
contract LocalBscReceiptExperiment is BscReceiptExperimentCore {
    constructor(address p, address s) BscReceiptExperimentCore(p, s, 31337) {}
}
