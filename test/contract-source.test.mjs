import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

test('un-deployed contract candidate contains the critical fail-closed guards', async () => {
  const source = await readFile(new URL('../contracts/ConfidentialReceivablesEscrow.sol', import.meta.url), 'utf8');
  const normalized = source.replace(/\s+/g, ' ');
  for (const guard of [
    'require(msg.sender == invoice.issuer || msg.sender == offer.financier, "UNAUTHORIZED")',
    'require(actual > 0, "ZERO_REPAYMENT")',
    'require( invoice.status == Status.RepaidPendingSettlement && invoice.repaid == invoice.face, "FULL_REPAYMENT_REQUIRED" )',
    'require(financiers.length == claims.length, "LENGTH_MISMATCH")',
    'require(invoices[invoiceId].status == Status.Settled, "NOT_SETTLED")',
    'require(msg.sender == recipient, "RECIPIENT_ONLY")',
    'require(!usedIdempotency[idempotencyKey], "DUPLICATE_PAYOUT")'
  ]) assert.match(normalized, new RegExp(guard.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')));
});
