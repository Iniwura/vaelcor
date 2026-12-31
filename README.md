# Vaelcor

Confidential receivables financing powered by Zama FHE and BNB Chain.

## Current milestone: smart-contract layer

`contracts/VaelcorReceivablesEscrow.sol` is the current un-deployed product candidate. It uses the pinned official FHEVM Solidity and Foundry libraries, authenticated ERC-7984 callback receipts, encrypted supplier/debtor invoice authentication, multi-financier capacity accounting, exact-price validation, recoverable refunds, exact-repayment settlement, beneficiary-specific withdrawals and fail-closed replay/ACL guards.

The prior `web/` workspace is preserved from the migration history, but no frontend work is part of this contract milestone. No contract has been deployed and no transaction, funding or spending operation was initiated.

## Local verification

Use Node `v24.18.0` in WSL or Linux and Solidity `0.8.30`. Run:

```text
npm ci
npm test
npm run check
node_modules/@foundry-rs/forge-linux-amd64/bin/forge fmt --check
node_modules/@foundry-rs/forge-linux-amd64/bin/forge test --offline
```

The retained official Zama/Foundry fixtures provide local FHE runtime execution; this is not live BSC or live KMS evidence. The dedicated Vaelcor suite covers the 600/500-rejected/300 financing path, debtor authentication binding, encrypted invoice bounds, pending-offer closure, invalid identity and price refunds, unsuccessful repayment recovery, encrypted conservation, withdrawal recovery, replay protection, ACL isolation, unauthorized decryption and a 256-run capacity fuzz property. A stateful invariant harness drives the ordered economic lifecycle through 8 runs × 8 calls and checks the encrypted accounting model after every call.

Latest local evidence: 57 Foundry tests passed, 11 dedicated Vaelcor tests passed, the stateful invariant passed with 64 calls and zero reverts, 13 Node tests passed, new-source formatting passed, source integrity passed and the official Zama SDK import passed under WSL Node `v24.18.0`.

## Known release blockers

Live BSC Testnet receipt corroboration, deployment artifact acceptance, live Zama KMS role-privacy verification and historical mock-mint fee reconciliation remain external release requirements. No GitHub Actions workflow existed in the baseline repository; reproducibility is established with the pinned npm/Foundry commands above rather than by inventing a CI system in this remediation.

### Dependency advisory assessment

`npm audit --omit=dev` reports five high-severity package findings, all on the non-broadcast SDK/tooling path:

| Finding | Path and applicability | Compatible remediation | Residual risk |
| --- | --- | --- | --- |
| `@zama-fhe/sdk` | Direct pinned `3.10.0`; audit path through `@fhevm/sdk`/`ethers` and `ws` | Audit suggests `3.3.0`, a major downgrade incompatible with the approved pin | SDK consumers retain the advisory path; no network-facing runtime is shipped here |
| `@fhevm/sdk` | Transitive `0.13.9` under the pinned Zama SDK | No compatible upgrade identified without changing the approved SDK graph | Same transitive exposure during SDK tooling use |
| `ethers` | Direct pinned `6.18.0`, exact dependency on `ws@8.23.1` | Audit suggests ethers 5.8.0, a major downgrade; rejected | Exact pinned ethers path retains the four `ws` advisories |
| `viem` | Transitive `2.58.16` under Zama SDK, exact `ws@8.23.1` | npm reports a fix, but replacing the exact SDK dependency graph was not justified | Same non-broadcast tooling exposure |
| `ws` | Transitive exact `8.23.1`; affected by GHSA-rx28-c24h-x234, GHSA-w7p6-25gg-jppr, GHSA-8862-65x6-997w and GHSA-25qv-j4h4-x525 | Required fixed ranges begin at `8.23.2`/`8.23.4`, but current consumers pin `8.23.1`; no forced override applied | Four high DoS/parser advisories remain until the official dependency graph is released compatibly |

No advisory affects encrypted contract state transitions demonstrated by the local Foundry runtime, but live SDK/KMS or network-facing use remains blocked pending a compatible official dependency release and independent review.

Any deployment, signing, funding, spending or other on-chain operation requires separate owner authorization.
