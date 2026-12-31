// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {FHE, ebool, euint64, euint128, externalEuint128, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaEthereumConfig} from "@fhevm/solidity/config/ZamaConfig.sol";

/// Local feasibility only; deliberately not a deployable product.
interface ITokenProbe {
    function confidentialTransfer(address to, euint64 amount) external returns (euint64);
    function confidentialTransferAndCall(address to, externalEuint64 amount, bytes calldata proof, bytes calldata data)
        external
        returns (euint64);
}

contract ReceiptProbe is ZamaEthereumConfig {
    error Unauthorized();
    error Replay();
    error NotLocal();
    address public immutable token;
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

    constructor(address t, address p, address s) {
        if (block.chainid != 31337) revert NotLocal();
        token = t;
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
    ) external {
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
    ) external {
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

    function withdrawRefund() external {
        if (msg.sender != payer) revert Unauthorized();
        FHE.allowTransient(refund, token);
        euint64 actual = ITokenProbe(token).confidentialTransfer(payer, refund);
        refund = FHE.sub(refund, actual);
        FHE.allowThis(refund);
        FHE.allow(refund, payer);
    }

    function withdrawProceeds() external {
        if (msg.sender != supplier) revert Unauthorized();
        FHE.allowTransient(proceeds, token);
        euint64 actual = ITokenProbe(token).confidentialTransfer(supplier, proceeds);
        proceeds = FHE.sub(proceeds, actual);
        FHE.allowThis(proceeds);
        FHE.allow(proceeds, supplier);
    }
}
