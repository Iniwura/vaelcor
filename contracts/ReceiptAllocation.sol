// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FHE, ebool, euint64} from "@fhevm/solidity/lib/FHE.sol";

/// Internal arithmetic for authenticated ERC-7984 callback receipts.
/// The caller owns identity matching, token authentication, paid latch and ACL persistence.
library ReceiptAllocation {
    function split(euint64 received, euint64 expected, ebool eligible)
        internal
        returns (euint64 accepted, euint64 refundable)
    {
        ebool exact = FHE.and(eligible, FHE.eq(received, expected));
        accepted = FHE.select(exact, received, FHE.asEuint64(0));
        refundable = FHE.sub(received, accepted);
    }
}
