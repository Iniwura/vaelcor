# vaelcor
Confidential receivables financing powered by Zama FHE and BNB Chain.

The G3 web workspace uses synthetic data and local workflow state. Open `web/` through a local static server rooted at the repository. The landing page links to issuer, supplier, financier and debtor views.

## Local verification

Use Node 24 in WSL or Linux. Run `npm ci`, `npm test` and `npm run check`. Restore the existing forge-std v1.11.0 fixture dependency at `node_modules/forge-std` and run `npm run forge:test` with the pinned Forge 1.7.1 binary. Token runtime fixtures are retained for Foundry tests. The cleartext escrow and receipt probes are regression references.

## Release blockers

Independent deployment artifact acceptance, live BSC Testnet receipts and settlement conservation, official Zama KMS role privacy, historical mock-mint fee reconciliation, and disposition of the pinned SDK's transitive WebSocket advisories remain open. Any on-chain operation requires separate owner authorization.
