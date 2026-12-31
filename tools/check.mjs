import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(fileURLToPath(new URL('..', import.meta.url)));
const required = [
  'src/domain.mjs', 'src/integration-boundary.mjs', 'src/workflows.mjs', 'src/read-only-preflight.mjs', 'test/domain.test.mjs',
  'test/integration-boundary.test.mjs', 'test/workflows.test.mjs', 'test/read-only-preflight.test.mjs', 'contracts/ConfidentialReceivablesEscrow.sol',
  'contracts/ZamaConfidentialAllocation.sol', 'contracts/VaelcorReceivablesEscrow.sol', 'contracts/test/VaelcorReceivablesEscrow.t.sol',
  'contracts/test/VaelcorReceivablesEscrowInvariant.t.sol',
  'foundry.toml', 'web/index.html', 'web/styles.css', 'web/app.js'
];
for (const file of required) await readFile(resolve(root, file));
const source = await readFile(resolve(root, 'src/domain.mjs'), 'utf8');
for (const token of ['CAPACITY_EXCEEDED', 'REFUNDABLE', 'FULL_REPAYMENT_REQUIRED', 'DUPLICATE_PAYOUT', 'signatureVerified']) {
  if (!source.includes(token)) throw new Error(`missing security/domain guard: ${token}`);
}
console.log(`source integrity: PASS (${required.length} required files)`);
