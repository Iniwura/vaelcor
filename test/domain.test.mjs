import test from 'node:test';
import assert from 'node:assert/strict';
import { SettlementLedger, ROLES, STATUS, authorizationDigest, DomainError } from '../src/domain.mjs';

const auth = (overrides = {}) => {
  const intent = { chainId: 97, contract: '0xcontract', invoiceId: 'INV-001', offerId: 'OFFER-001', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-1', assignedFace: '600', consideration: '570', nonce: '1', expiry: Date.now() + 60_000, policyVersion: 'pilot-v1' };
  return { ...intent, scheme: 'EIP-712', signatureVerified: true, digest: authorizationDigest(intent), ...overrides };
};

function seeded() {
  const ledger = new SettlementLedger();
  ledger.createInvoice({ invoiceId: 'INV-001', issuer: 'issuer-1', supplier: 'supplier-1', debtor: 'debtor-1', face: '1000', assignableCeiling: '800', expiresAt: Date.now() + 60_000 });
  ledger.commitOffer({ invoiceId: 'INV-001', offerId: 'OFFER-001', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-1', assignedFace: '600', consideration: '570', authorization: auth() });
  return ledger;
}

test('enforces exact funded claims and capacity', () => {
  const ledger = seeded();
  assert.equal(ledger.recordFunding({ invoiceId: 'INV-001', offerId: 'OFFER-001', actualAmount: '600', receiptId: 'fund-1' }).status, STATUS.FUNDED);
  assert.equal(ledger.assertInvariants('INV-001'), true);
  const secondIntent = { chainId: 97, contract: '0xcontract', invoiceId: 'INV-001', offerId: 'OFFER-002', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-2', assignedFace: '300', consideration: '280', nonce: '2', expiry: Date.now() + 60_000, policyVersion: 'pilot-v1' };
  assert.throws(() => ledger.commitOffer({ invoiceId: 'INV-001', offerId: 'OFFER-002', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-2', assignedFace: '300', consideration: '280', authorization: { ...secondIntent, scheme: 'EIP-712', signatureVerified: true, digest: authorizationDigest(secondIntent) } }), (error) => error.code === 'CAPACITY_EXCEEDED');
});

test('partial repayment becomes refundable and never an installment', () => {
  const ledger = seeded();
  ledger.recordFunding({ invoiceId: 'INV-001', offerId: 'OFFER-001', actualAmount: '600', receiptId: 'fund-1' });
  const view = ledger.recordRepayment({ invoiceId: 'INV-001', actualAmount: '400', receiptId: 'repay-1' });
  assert.equal(view.status, STATUS.REFUNDABLE);
  assert.throws(() => ledger.settle('INV-001'), (error) => error.code === 'FULL_REPAYMENT_REQUIRED');
  assert.equal(ledger.claimRefund({ invoiceId: 'INV-001', receiptId: 'repay-1', actualAmount: '400' }).refundableLiability, '0');
});

test('short funding is refundable and does not create a funded claim', () => {
  const ledger = seeded();
  const view = ledger.recordFunding({ invoiceId: 'INV-001', offerId: 'OFFER-001', actualAmount: '599', receiptId: 'fund-short' });
  assert.equal(view.status, STATUS.REFUNDABLE);
  assert.equal(view.refundableLiability, '599');
  assert.equal(ledger.assertInvariants('INV-001'), true);
});

test('exact full repayment unlocks conservation-preserving settlement', () => {
  const ledger = seeded();
  ledger.recordFunding({ invoiceId: 'INV-001', offerId: 'OFFER-001', actualAmount: '600', receiptId: 'fund-1' });
  ledger.recordRepayment({ invoiceId: 'INV-001', actualAmount: '1000', receiptId: 'repay-1' });
  const view = ledger.settle('INV-001');
  assert.equal(view.status, STATUS.SETTLED);
  assert.equal(ledger.assertInvariants('INV-001'), true);
  assert.equal(ledger.recordPayout({ invoiceId: 'INV-001', recipient: 'financier-1', actualAmount: '400', idempotencyKey: 'payout-1' }).payouts[0].outstanding, '200');
  assert.equal(ledger.recordPayout({ invoiceId: 'INV-001', recipient: 'financier-1', actualAmount: '200', idempotencyKey: 'payout-2' }).payouts[0].outstanding, '0');
  assert.throws(() => ledger.recordPayout({ invoiceId: 'INV-001', recipient: 'financier-1', actualAmount: '1', idempotencyKey: 'payout-1' }), (error) => error.code === 'DUPLICATE_PAYOUT');
});

test('overpayment is quarantined for refund and does not settle', () => {
  const ledger = seeded();
  ledger.recordFunding({ invoiceId: 'INV-001', offerId: 'OFFER-001', actualAmount: '600', receiptId: 'fund-1' });
  assert.throws(() => ledger.recordRepayment({ invoiceId: 'INV-001', actualAmount: '1001', receiptId: 'repay-over' }), (error) => error.code === 'OVERPAYMENT_REFUNDABLE');
  assert.throws(() => ledger.settle('INV-001'), (error) => error.code === 'FULL_REPAYMENT_REQUIRED');
});

test('unverified, modified and replayed authorization is rejected', () => {
  const ledger = new SettlementLedger();
  ledger.createInvoice({ invoiceId: 'INV-001', issuer: 'issuer-1', supplier: 'supplier-1', debtor: 'debtor-1', face: '1000', assignableCeiling: '800', expiresAt: Date.now() + 60_000 });
  assert.throws(() => ledger.commitOffer({ invoiceId: 'INV-001', offerId: 'OFFER-001', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-1', assignedFace: '600', consideration: '570', authorization: auth({ signatureVerified: false }) }), (error) => error.code === 'AUTHORIZATION_REQUIRED');
  const modified = auth({ consideration: '571' });
  assert.throws(() => ledger.commitOffer({ invoiceId: 'INV-001', offerId: 'OFFER-001', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-1', assignedFace: '600', consideration: '571', authorization: modified }), (error) => error.code === 'AUTHORIZATION_MISMATCH');
  const first = auth();
  ledger.commitOffer({ invoiceId: 'INV-001', offerId: 'OFFER-001', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-1', assignedFace: '600', consideration: '570', authorization: first });
  const replayIntent = { chainId: 97, contract: '0xcontract', invoiceId: 'INV-001', offerId: 'OFFER-002', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-1', assignedFace: '100', consideration: '90', nonce: first.nonce, expiry: first.expiry, policyVersion: 'pilot-v1' };
  assert.throws(() => ledger.commitOffer({ invoiceId: 'INV-001', offerId: 'OFFER-002', issuer: 'issuer-1', supplier: 'supplier-1', financier: 'financier-1', assignedFace: '100', consideration: '90', authorization: { ...first, ...replayIntent, digest: authorizationDigest(replayIntent) } }), (error) => error.code === 'REPLAY');
});

test('role views do not disclose unrelated offers or private amounts', () => {
  const ledger = seeded();
  const supplier = ledger.viewFor('INV-001', ROLES.SUPPLIER);
  assert.equal('face' in supplier, false);
  assert.equal('offers' in supplier, false);
  assert.equal('supplier-1', supplier.supplier);
  assert.throws(() => ledger.viewFor('INV-001', 'outsider'), (error) => error.code === 'INVALID_ROLE');
});
