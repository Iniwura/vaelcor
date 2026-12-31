// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;
import {TestFhevm} from "@fhevm/forge/TestFhevm.sol";
import {FhevmHCUMeter} from "@fhevm/forge/IFhevm.sol";
import {euint64, externalEuint128, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ITokenProbe} from "../src/ReceiptProbe.sol";
import {
    BscReceiptExperimentCore,
    BscTestnetReceiptExperiment,
    LocalBscReceiptExperiment
} from "../src/BscTestnetReceiptExperiment.sol";

import {IWrapper, LocalUnderlying} from "./ReceiptProbe.t.sol";

// Local-only fault injection: replacement runtime attempts a nested withdrawal.
contract ReentrantTokenStub {
    function confidentialTransfer(address, euint64) external returns (euint64) {
        BscReceiptExperimentCore(msg.sender).withdrawProceeds();
        revert("unexpected success");
    }
}

contract BscReceiptExperimentTest is TestFhevm {
    address constant TOKEN = 0xbD875FBC6048461f703691793049Da082CeF9e78;
    address constant IMPL = 0xc2200ccdB8900A7678F0223528536332c2496795;
    bytes32 constant SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
    address payer;
    address supplier;
    address stranger;
    LocalBscReceiptExperiment probe;
    IWrapper token;
    uint256 payerKey = 101;
    uint256 supplierKey = 102;
    uint256 strangerKey = 103;

    function setUp() public override {
        super.setUp();
        assertEq(block.chainid, 31337);
        payer = vm.addr(payerKey);
        supplier = vm.addr(supplierKey);
        stranger = vm.addr(strangerKey);
        bytes memory impl = vm.parseBytes(vm.readFile("fixtures/token-implementation.hex"));
        bytes memory proxy = vm.parseBytes(vm.readFile("fixtures/token-proxy.hex"));
        assertEq(keccak256(impl), 0x6d98842582269352d60edda8eb3537701b4efbbfcbbab4b4081e454d0a1908be);
        assertEq(keccak256(proxy), 0x4dd1ec8423d73471628d29a7581964d9133e1b2ba7922f242d2a7466fc61af83);
        // Local-only exact runtime bytes, fresh proxy storage and synthetic underlying.
        vm.etch(IMPL, impl);
        vm.etch(TOKEN, proxy);
        vm.store(TOKEN, SLOT, bytes32(uint256(uint160(IMPL))));
        token = IWrapper(TOKEN);
        LocalUnderlying asset = new LocalUnderlying();
        address[] memory empty = new address[](0);
        token.initialize("Local Test", "LOCAL", "", address(asset), address(this), empty, bytes4(0), empty, address(0));
        asset.mint(payer, 1000);
        resetHCU();
        vm.startPrank(payer);
        asset.approve(TOKEN, 1000);
        token.wrap(payer, 1000);
        vm.stopPrank();
        resetHCU();
        vm.prank(payer);
        probe = new LocalBscReceiptExperiment(payer, supplier);
        (externalEuint128 h, bytes memory hp) = encryptUint128(777, address(probe), supplier);
        (externalEuint128 l, bytes memory lp) = encryptUint128(888, address(probe), supplier);
        (externalEuint64 c, bytes memory cp) = encryptUint64(400, address(probe), supplier);
        resetHCU();
        vm.prank(supplier);
        probe.enroll(h, hp, l, lp, c, cp);
    }

    function prepare(uint128 hval, uint128 lval, uint64 a, uint64 p) internal {
        (externalEuint128 h, bytes memory hp) = encryptUint128(hval, address(probe), payer);
        (externalEuint128 l, bytes memory lp) = encryptUint128(lval, address(probe), payer);
        (externalEuint64 x, bytes memory xp) = encryptUint64(a, address(probe), payer);
        (externalEuint64 y, bytes memory yp) = encryptUint64(p, address(probe), payer);
        resetHCU();
        vm.prank(payer);
        probe.prepare(h, hp, l, lp, x, xp, y, yp);
    }

    function send(uint64 amount) internal {
        (externalEuint64 x, bytes memory proof) = encryptUint64(amount, TOKEN, payer);
        resetHCU();
        vm.prank(payer);
        token.confidentialTransferAndCall(address(probe), x, proof, abi.encode(uint256(1)));
        FhevmHCUMeter memory m = lastHCU();
        emit log_named_uint("callback tx HCU", m.transaction);
        emit log_named_uint("callback depth HCU", m.maxHandle);
        assertLt(m.transaction, 16_000_000);
        assertLt(m.maxHandle, 4_000_000);
    }

    function testExactFundingAndPull() public {
        prepare(777, 888, 400, 380);
        assertTrue(decrypt(probe.matched(), address(probe), payerKey));
        send(380);
        assertEq(decrypt(probe.claim(), address(probe), payerKey), 400);
        assertEq(decrypt(probe.proceeds(), address(probe), supplierKey), 380);
        assertEq(decrypt(probe.refund(), address(probe), payerKey), 0);
        resetHCU();
        vm.prank(supplier);
        probe.withdrawProceeds();
        FhevmHCUMeter memory m = lastHCU();
        emit log_named_uint("payout tx HCU", m.transaction);
        emit log_named_uint("payout depth HCU", m.maxHandle);
        assertEq(decrypt(token.confidentialBalanceOf(supplier), TOKEN, supplierKey), 380);
        assertEq(decrypt(probe.proceeds(), address(probe), supplierKey), 0);
        resetHCU();
        vm.prank(supplier);
        probe.withdrawProceeds();
        assertEq(decrypt(token.confidentialBalanceOf(supplier), TOKEN, supplierKey), 380);
    }

    function testOverCapacityRefundAndRetry() public {
        prepare(777, 888, 500, 475);
        send(475);
        assertEq(decrypt(probe.claim(), address(probe), payerKey), 0);
        assertEq(decrypt(probe.refund(), address(probe), payerKey), 475);
        resetHCU();
        vm.prank(payer);
        probe.withdrawRefund();
        assertEq(decrypt(token.confidentialBalanceOf(payer), TOKEN, payerKey), 1000);
        assertEq(decrypt(probe.refund(), address(probe), payerKey), 0);
        resetHCU();
        vm.prank(payer);
        probe.withdrawRefund();
        assertEq(decrypt(token.confidentialBalanceOf(payer), TOKEN, payerKey), 1000);
    }

    function testInsufficientBalanceActualZero() public {
        prepare(777, 888, 400, 380);
        send(1100);
        assertEq(decrypt(probe.claim(), address(probe), payerKey), 0);
        assertEq(decrypt(probe.refund(), address(probe), payerKey), 0);
        assertEq(decrypt(token.confidentialBalanceOf(payer), TOKEN, payerKey), 1000);
    }

    function testWrongIdentityAndNonExactActualRefund() public {
        prepare(777, 889, 400, 380);
        assertFalse(decrypt(probe.matched(), address(probe), payerKey));
        send(379);
        assertEq(decrypt(probe.claim(), address(probe), payerKey), 0);
        assertEq(decrypt(probe.refund(), address(probe), payerKey), 379);
    }

    function testUnauthorizedCallbackReverts() public {
        vm.prank(stranger);
        vm.expectRevert(BscReceiptExperimentCore.Unauthorized.selector);
        probe.onConfidentialTransferReceived(payer, payer, euint64.wrap(bytes32(0)), abi.encode(uint256(1)));
    }

    function decryptAsStranger(euint64 handle) external returns (uint64) {
        return decrypt(handle, address(probe), strangerKey);
    }

    function testWrongIdentityEvenWithExactPrice() public {
        prepare(777, 889, 400, 380);
        send(380);
        assertEq(decrypt(probe.claim(), address(probe), payerKey), 0);
        assertEq(decrypt(probe.refund(), address(probe), payerKey), 380);
    }

    function testCorrectIdentityNonExactPrice() public {
        prepare(777, 888, 400, 380);
        send(379);
        assertEq(decrypt(probe.claim(), address(probe), payerKey), 0);
        assertEq(decrypt(probe.refund(), address(probe), payerKey), 379);
    }

    function testWrongCallerProofRejected() public {
        (externalEuint128 h, bytes memory hp) = encryptUint128(777, address(probe), supplier);
        (externalEuint128 l, bytes memory lp) = encryptUint128(888, address(probe), payer);
        (externalEuint64 x, bytes memory xp) = encryptUint64(400, address(probe), payer);
        (externalEuint64 y, bytes memory yp) = encryptUint64(380, address(probe), payer);
        resetHCU();
        vm.prank(payer);
        vm.expectRevert();
        probe.prepare(h, hp, l, lp, x, xp, y, yp);
        assertFalse(probe.prepared());
    }

    function testWrongContractProofRejected() public {
        (externalEuint128 h, bytes memory hp) = encryptUint128(777, TOKEN, payer);
        (externalEuint128 l, bytes memory lp) = encryptUint128(888, address(probe), payer);
        (externalEuint64 x, bytes memory xp) = encryptUint64(400, address(probe), payer);
        (externalEuint64 y, bytes memory yp) = encryptUint64(380, address(probe), payer);
        resetHCU();
        vm.prank(payer);
        vm.expectRevert();
        probe.prepare(h, hp, l, lp, x, xp, y, yp);
        assertFalse(probe.prepared());
    }

    function testReplayRollsBackAndACL() public {
        prepare(777, 888, 400, 380);
        send(380);
        (externalEuint64 x, bytes memory proof) = encryptUint64(100, TOKEN, payer);
        resetHCU();
        vm.prank(payer);
        vm.expectRevert(BscReceiptExperimentCore.Replay.selector);
        token.confidentialTransferAndCall(address(probe), x, proof, abi.encode(uint256(1)));
        assertEq(decrypt(token.confidentialBalanceOf(payer), TOKEN, payerKey), 620);
        euint64 handle = probe.claim();
        vm.expectRevert(
            abi.encodeWithSignature(
                "CleartextErrorUserNotAuthorizedForDecrypt(bytes32,address)", euint64.unwrap(handle), stranger
            )
        );
        this.decryptAsStranger(handle);
        vm.prank(stranger);
        vm.expectRevert(BscReceiptExperimentCore.Unauthorized.selector);
        probe.withdrawProceeds();
    }

    function testLiveArtifactRejectsLocalAndMainnet() public {
        vm.startPrank(payer);
        vm.expectRevert(BscReceiptExperimentCore.WrongChain.selector);
        new BscTestnetReceiptExperiment(payer, supplier);
        vm.chainId(56);
        vm.expectRevert(BscReceiptExperimentCore.WrongChain.selector);
        new BscTestnetReceiptExperiment(payer, supplier);
        vm.expectRevert(BscReceiptExperimentCore.WrongChain.selector);
        new LocalBscReceiptExperiment(payer, supplier);
        vm.stopPrank();
    }

    function testInvalidRolesAndDeployerRejected() public {
        vm.startPrank(payer);
        vm.expectRevert(BscReceiptExperimentCore.InvalidRole.selector);
        new LocalBscReceiptExperiment(payer, payer);
        vm.expectRevert(BscReceiptExperimentCore.InvalidRole.selector);
        new LocalBscReceiptExperiment(payer, address(0));
        vm.expectRevert(BscReceiptExperimentCore.InvalidRole.selector);
        new LocalBscReceiptExperiment(payer, TOKEN);
        vm.stopPrank();
        vm.prank(stranger);
        vm.expectRevert(BscReceiptExperimentCore.InvalidRole.selector);
        new LocalBscReceiptExperiment(payer, supplier);
    }

    function testNoWithdrawBeforeProcessed() public {
        vm.prank(payer);
        vm.expectRevert(BscReceiptExperimentCore.NotProcessed.selector);
        probe.withdrawRefund();
        vm.prank(supplier);
        vm.expectRevert(BscReceiptExperimentCore.NotProcessed.selector);
        probe.withdrawProceeds();
    }

    function testDuplicatePreparationCannotChangeTerms() public {
        prepare(777, 888, 400, 380);
        (externalEuint128 h, bytes memory hp) = encryptUint128(777, address(probe), payer);
        (externalEuint128 l, bytes memory lp) = encryptUint128(888, address(probe), payer);
        (externalEuint64 x, bytes memory xp) = encryptUint64(500, address(probe), payer);
        (externalEuint64 y, bytes memory yp) = encryptUint64(475, address(probe), payer);
        vm.prank(payer);
        vm.expectRevert(BscReceiptExperimentCore.Unauthorized.selector);
        probe.prepare(h, hp, l, lp, x, xp, y, yp);
        send(380);
        assertEq(decrypt(probe.claim(), address(probe), payerKey), 400);
    }

    function testReentrantPayoutPreservesEntitlementAndRetry() public {
        prepare(777, 888, 400, 380);
        send(380);
        bytes memory original = TOKEN.code;
        ReentrantTokenStub stub = new ReentrantTokenStub();
        vm.etch(TOKEN, address(stub).code);
        vm.prank(supplier);
        vm.expectRevert(BscReceiptExperimentCore.Reentrant.selector);
        probe.withdrawProceeds();
        assertEq(decrypt(probe.proceeds(), address(probe), supplierKey), 380);
        vm.etch(TOKEN, original);
        vm.prank(supplier);
        probe.withdrawProceeds();
        assertEq(decrypt(probe.proceeds(), address(probe), supplierKey), 0);
        assertEq(decrypt(token.confidentialBalanceOf(supplier), TOKEN, supplierKey), 380);
    }

    function testWrongCallbackOperatorOrDataRejectedBeforeFHE() public {
        prepare(777, 888, 400, 380);
        vm.prank(TOKEN);
        vm.expectRevert(BscReceiptExperimentCore.Unauthorized.selector);
        probe.onConfidentialTransferReceived(stranger, payer, euint64.wrap(bytes32(0)), abi.encode(uint256(1)));
        vm.prank(TOKEN);
        vm.expectRevert(BscReceiptExperimentCore.Unauthorized.selector);
        probe.onConfidentialTransferReceived(payer, payer, euint64.wrap(bytes32(0)), abi.encode(uint256(2)));
        assertFalse(probe.processed());
    }
}
