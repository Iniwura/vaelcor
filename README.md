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

The retained official Zama/Foundry fixtures provide local FHE runtime execution; this is not live BSC or live KMS evidence. The dedicated Vaelcor suite covers the 600/500-rejected/300 financing path, debtor authentication binding, invalid identity and price refunds, encrypted conservation, withdrawal recovery, replay protection, ACL isolation, unauthorized decryption and a 256-run capacity fuzz property.

Latest local evidence: 41 Foundry tests passed, 13 Node tests passed, formatting passed, source integrity passed and the official Zama SDK import passed under WSL Node `v24.18.0`.

## Known release blockers

Live BSC Testnet receipt corroboration, deployment artifact acceptance, live Zama KMS role-privacy verification and historical mock-mint fee reconciliation remain external release requirements. `npm audit --omit=dev` reports five high-severity `ws` advisories through the pinned official SDK/ethers/viem dependency path. The advisories are retained in the risk register: no compatible non-breaking remediation was available without changing the approved official dependency set, and no network-facing runtime was introduced by this milestone.

Any deployment, signing, funding, spending or other on-chain operation requires separate owner authorization.
