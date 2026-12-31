# vaelcor
Confidential receivables financing powered by Zama FHE and BNB Chain.

The G3 web workspace uses synthetic data and local workflow state. Open `web/` through a local static server rooted at the repository. The landing page links to issuer, supplier, financier and debtor views.

## Local verification

Use Node 24 in WSL or Linux. Run `npm ci`, `npm test` and `npm run check`. Restore forge-std v1.11.0 at `node_modules/forge-std`, then run `node_modules/@foundry-rs/forge-linux-amd64/bin/forge test --offline -vv`. Token runtime fixtures are retained for Foundry tests. The cleartext escrow and receipt probes are regression references.

Migration commit `da7ff85` passed 13 Node tests and 34 Foundry tests, including all five dedicated settlement tests, under WSL with Node 24.18.0 and Solidity 0.8.30. Verification used the retained local dependencies after the fresh installation stalled.

## Release blockers

Independent deployment artifact acceptance, live BSC Testnet receipts and settlement conservation, official Zama KMS role privacy, historical mock-mint fee reconciliation, and disposition of the pinned SDK's transitive WebSocket advisories remain open. Any on-chain operation requires separate owner authorization.
