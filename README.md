# Vaelcor

Confidential receivables financing powered by Zama FHE and BNB Chain.

## Current milestone: smart-contract layer

`contracts/VaelcorReceivablesEscrow.sol` is the current un-deployed product candidate. It uses the pinned official FHEVM Solidity and Foundry libraries, authenticated ERC-7984 callback receipts with monotonic per-financier offer-generation binding, encrypted supplier/debtor invoice authentication, multi-financier capacity accounting, exact-price validation, an explicit supplier financing-close boundary, recoverable refunds, funded-claim-gated exact-repayment settlement, beneficiary-specific withdrawals and fail-closed replay/ACL guards.

The prior `web/` workspace is preserved from the migration history, but no frontend work is part of this contract milestone. No Vaelcor contract has been deployed. Historical test-wallet funding is external evidence and is not part of this source package; no credentials or live-operation capability are included.

## Local verification

Use Node `v24.18.0` in WSL or Linux and Solidity `0.8.30`. Run:

```text
npm ci --ignore-scripts
npm test
npm run check
node_modules/@foundry-rs/forge-linux-amd64/bin/forge fmt --check contracts/VaelcorReceivablesEscrow.sol contracts/test/VaelcorReceivablesEscrow.t.sol contracts/test/VaelcorReceivablesEscrowInvariant.t.sol
node_modules/@foundry-rs/forge-linux-amd64/bin/forge test --offline
```

The retained official Zama/Foundry fixtures provide local FHE runtime execution; this is not live BSC or live KMS evidence. The dedicated Vaelcor suite covers the 600/500-rejected/300 financing path, supplier close gating, retry after rejected financing, funded-claim settlement gating, debtor authentication binding, encrypted invoice bounds, pending-offer closure, invalid identity and price refunds, unsuccessful repayment recovery, encrypted conservation, withdrawal recovery, replay protection, ACL isolation, unauthorized decryption and a 256-run capacity fuzz property. A stateful invariant harness drives the ordered economic lifecycle through 8 runs × 8 calls and checks the encrypted accounting model after every call.

Latest local evidence at the corrected revision: 71 Foundry tests passed, 18 dedicated Vaelcor tests passed, the stateful invariant passed with 64 calls and zero reverts, 13 Node tests passed, changed-source formatting passed, source integrity passed, the official Zama SDK import passed and `npm audit --omit=dev --audit-level=high` reported zero vulnerabilities under WSL Node `v24.18.0`. The focused generation-binding tests cover cancellation, replacement offers, processed duplicates and legitimate current-generation funding. GitHub Actions reproduces the same Node 24, pinned dependency, source-integrity, build, formatting, complete Foundry and production-audit checks on `ubuntu-latest`.

## Known release blockers

Live BSC Testnet receipt corroboration, deployment artifact acceptance, live Zama KMS role-privacy verification and historical mock-mint fee reconciliation remain external release requirements. No deployment, signing, funding, spending or frontend work is included in this remediation.

### Dependency advisory assessment

The baseline audit reported five high-severity findings on the non-broadcast SDK/tooling path. The compatible remediation was verified with a clean Node 24 install: `viem` is pinned to official Zama-compatible `2.58.18`, `ws` is overridden to the first release covering all four advisory ranges (`8.23.4`), and `forge-std` is pinned to the official Zama-recommended `v1.11.0` source. The final `npm audit --omit=dev --audit-level=high` result is zero vulnerabilities.

| Finding | Path and applicability | Compatible remediation | Residual risk |
| --- | --- | --- | --- |
| `@zama-fhe/sdk` | Direct pinned `3.10.0`; official SDK remains the approved integration | No downgrade applied; `npm audit` is clean with the compatible graph | No current production dependency advisory; live KMS exposure still requires live validation |
| `@fhevm/sdk` | Transitive `0.13.9` required by the pinned Zama SDK | Retained; no unsupported upgrade introduced | No current production dependency advisory |
| `ethers` | Direct pinned `6.18.0` | Retained; no major downgrade | Its `ws` edge is covered by the tested `8.23.4` override |
| `viem` | Official Zama SDK dependency, explicitly pinned `2.58.18` | Satisfies Zama's `>=2.58.13` requirement and removes the prior stale lock version | No current audit finding |
| `ws` | Shared transitive WebSocket dependency | `8.23.4` override covers GHSA-rx28-c24h-x234, GHSA-w7p6-25gg-jppr, GHSA-8862-65x6-997w and GHSA-25qv-j4h4-x525 without changing public APIs | Revalidate when official consumers publish new exact pins |

The clean audit removes the reported package advisories for this reviewed dependency graph. It does not provide live SDK/KMS or network-facing evidence; those remain separate release requirements.

Any deployment, signing, funding, spending or other on-chain operation requires separate owner authorization.
