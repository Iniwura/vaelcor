// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {FHE, ebool, euint128, externalEuint128} from "@fhevm/solidity/lib/FHE.sol";

/// @notice The official-Zama integration seam for VeilLedger.
/// @dev This candidate deliberately stores only encrypted claim values. It is
/// compile-tested against the pinned FHEVM Solidity library, but it is not a
/// deployment or live-coprocessor proof until the approved BSC environment is
/// independently verified.
contract ZamaConfidentialAllocation {
    mapping(bytes32 => euint128) private acceptedClaims;
    mapping(bytes32 => address) public claimants;
    mapping(bytes32 => bool) public initialized;

    error ClaimAlreadyInitialized();
    error UnauthorizedClaimant();
    error InvalidEncryptedInput();

    function submitBoundedClaim(
        bytes32 invoiceId,
        externalEuint128 encryptedInput,
        bytes calldata inputProof,
        uint128 assignableCeiling
    ) external returns (euint128 accepted) {
        if (initialized[invoiceId]) revert ClaimAlreadyInitialized();
        if (assignableCeiling == 0) revert InvalidEncryptedInput();

        euint128 candidate = FHE.fromExternal(encryptedInput, inputProof);
        euint128 ceiling = FHE.asEuint128(assignableCeiling);
        ebool withinCapacity = FHE.le(candidate, ceiling);
        accepted = FHE.select(withinCapacity, candidate, FHE.asEuint128(0));

        acceptedClaims[invoiceId] = accepted;
        claimants[invoiceId] = msg.sender;
        initialized[invoiceId] = true;
        FHE.allowThis(accepted);
        FHE.allow(accepted, msg.sender);
    }

    function encryptedClaim(bytes32 invoiceId) external view returns (euint128) {
        if (claimants[invoiceId] != msg.sender) revert UnauthorizedClaimant();
        return acceptedClaims[invoiceId];
    }
}
