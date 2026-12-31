import { createHash } from 'node:crypto';

export const ROLES = Object.freeze({
  ISSUER: 'issuer',
  SUPPLIER: 'supplier',
  FINANCIER: 'financier',
  DEBTOR: 'debtor'
});

export const STATUS = Object.freeze({
  ENROLLED: 'ENROLLED',
  FUNDED: 'FUNDED',
  REFUNDABLE: 'REFUNDABLE',
  REPAID_PENDING_SETTLEMENT: 'REPAID_PENDING_SETTLEMENT',
  SETTLED: 'SETTLED'
});

export class DomainError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'DomainError';
    this.code = code;
  }
}

const integer = (value, field) => {
  if (typeof value === 'bigint') return value;
  if (typeof value !== 'string' || !/^\d+$/.test(value)) {
    throw new DomainError('INVALID_AMOUNT', `${field} must be a non-negative integer string`);
  }
  return BigInt(value);
};

const positive = (value, field) => {
  const n = integer(value, field);
  if (n <= 0n) throw new DomainError('INVALID_AMOUNT', `${field} must be positive`);
  return n;
};

const text = (value, field) => {
  if (typeof value !== 'string' || value.length === 0 || value.length > 256) {
    throw new DomainError('INVALID_INPUT', `${field} must be a non-empty bounded string`);
  }
  return value;
};

const canonical = (value) => JSON.stringify(value, Object.keys(value).sort());

export function authorizationDigest(intent) {
  const normalized = {
    domain: 'BNB-PRIVATE-CAPITAL-AUTH-V1',
    chainId: Number(intent.chainId),
    contract: text(intent.contract, 'contract'),
    invoiceId: text(intent.invoiceId, 'invoiceId'),
    offerId: text(intent.offerId, 'offerId'),
    issuer: text(intent.issuer, 'issuer'),
    supplier: text(intent.supplier, 'supplier'),
    financier: text(intent.financier, 'financier'),
    assignedFace: integer(intent.assignedFace, 'assignedFace').toString(),
    consideration: integer(intent.consideration, 'consideration').toString(),
    nonce: integer(intent.nonce, 'nonce').toString(),
    expiry: Number(intent.expiry),
    policyVersion: text(intent.policyVersion, 'policyVersion')
  };
  return `0x${createHash('sha256').update(canonical(normalized)).digest('hex')}`;
}

function clone(value) {
  return JSON.parse(JSON.stringify(value, (_, item) => typeof item === 'bigint' ? item.toString() : item));
}

export class SettlementLedger {
  #invoices = new Map();
  #consumedNonces = new Set();
  #idempotency = new Set();

  createInvoice({ invoiceId, issuer, supplier, debtor, face, assignableCeiling, expiresAt }) {
    invoiceId = text(invoiceId, 'invoiceId');
    if (this.#invoices.has(invoiceId)) throw new DomainError('DUPLICATE_INVOICE', 'invoice already exists');
    face = positive(face, 'face');
    assignableCeiling = positive(assignableCeiling, 'assignableCeiling');
    if (assignableCeiling > face) throw new DomainError('CAPACITY_EXCEEDED', 'assignable ceiling exceeds invoice face');
    const invoice = {
      invoiceId, issuer: text(issuer, 'issuer'), supplier: text(supplier, 'supplier'),
      debtor: text(debtor, 'debtor'), face: face.toString(), assignableCeiling: assignableCeiling.toString(),
      committedFace: '0', fundedFace: '0', repaid: '0', refundableLiability: '0',
      status: STATUS.ENROLLED, expiresAt: Number(expiresAt), offers: [], payouts: [], refunds: []
    };
    if (!Number.isSafeInteger(invoice.expiresAt) || invoice.expiresAt <= 0) {
      throw new DomainError('INVALID_EXPIRY', 'expiresAt must be a positive timestamp');
    }
    this.#invoices.set(invoiceId, invoice);
    return this.viewFor(invoiceId, ROLES.ISSUER);
  }

  commitOffer({ invoiceId, offerId, issuer, supplier, financier, assignedFace, consideration, authorization, now = Date.now() }) {
    const invoice = this.#require(invoiceId);
    if (invoice.status === STATUS.SETTLED) throw new DomainError('CLOSED', 'invoice is settled');
    if (invoice.issuer !== issuer || invoice.supplier !== supplier) throw new DomainError('UNAUTHORIZED', 'issuer/supplier mismatch');
    if (now > invoice.expiresAt) throw new DomainError('EXPIRED', 'invoice authorization expired');
    if (invoice.offers.some((offer) => offer.offerId === offerId)) throw new DomainError('DUPLICATE_OFFER', 'offer already exists');
    const face = positive(assignedFace, 'assignedFace');
    const price = positive(consideration, 'consideration');
    const expected = {
      chainId: authorization?.chainId, contract: authorization?.contract, invoiceId, offerId,
      issuer, supplier, financier, assignedFace: face, consideration: price,
      nonce: authorization?.nonce, expiry: authorization?.expiry, policyVersion: authorization?.policyVersion
    };
    if (!authorization || authorization.scheme !== 'EIP-712' || authorization.signatureVerified !== true) {
      throw new DomainError('AUTHORIZATION_REQUIRED', 'only an externally verified exact authorization is accepted');
    }
    if (authorization.digest !== authorizationDigest(expected)) throw new DomainError('AUTHORIZATION_MISMATCH', 'authorization digest does not match intent');
    const nonceKey = `${financier}:${authorization.nonce}`;
    if (this.#consumedNonces.has(nonceKey)) throw new DomainError('REPLAY', 'authorization nonce already consumed');
    if (Number(authorization.expiry) < now) throw new DomainError('EXPIRED', 'authorization expired');
    const committed = BigInt(invoice.committedFace) + face;
    if (committed > BigInt(invoice.assignableCeiling)) throw new DomainError('CAPACITY_EXCEEDED', 'financing would exceed invoice capacity');
    this.#consumedNonces.add(nonceKey);
    invoice.committedFace = committed.toString();
    invoice.offers.push({ offerId, financier: text(financier, 'financier'), assignedFace: face.toString(), consideration: price.toString(), funded: false });
    return this.viewFor(invoiceId, ROLES.FINANCIER, financier);
  }

  recordFunding({ invoiceId, offerId, actualAmount, receiptId }) {
    const invoice = this.#require(invoiceId);
    const offer = this.#offer(invoice, offerId);
    if (offer.funded) throw new DomainError('DUPLICATE_FUNDING', 'funding already recorded');
    const actual = positive(actualAmount, 'actualAmount');
    const expected = BigInt(offer.assignedFace);
    if (actual !== expected) {
      invoice.refundableLiability = (BigInt(invoice.refundableLiability) + actual).toString();
      invoice.status = STATUS.REFUNDABLE;
      invoice.refunds.push({ receiptId: text(receiptId, 'receiptId'), amount: actual.toString(), claimed: false, reason: 'SHORT_FUNDING' });
      return this.viewFor(invoiceId, ROLES.SUPPLIER);
    }
    offer.funded = true;
    invoice.fundedFace = (BigInt(invoice.fundedFace) + actual).toString();
    invoice.status = STATUS.FUNDED;
    return this.viewFor(invoiceId, ROLES.FINANCIER, offer.financier);
  }

  recordRepayment({ invoiceId, actualAmount, receiptId }) {
    const invoice = this.#require(invoiceId);
    const actual = positive(actualAmount, 'actualAmount');
    const face = BigInt(invoice.face);
    if (actual > face) {
      invoice.refundableLiability = (BigInt(invoice.refundableLiability) + actual).toString();
      invoice.status = STATUS.REFUNDABLE;
      invoice.refunds.push({ receiptId: text(receiptId, 'receiptId'), amount: actual.toString(), claimed: false, reason: 'OVERPAYMENT' });
      throw new DomainError('OVERPAYMENT_REFUNDABLE', 'overpayment quarantined for refund; settlement not advanced');
    }
    if (actual < face) {
      invoice.refundableLiability = (BigInt(invoice.refundableLiability) + actual).toString();
      invoice.status = STATUS.REFUNDABLE;
      invoice.refunds.push({ receiptId: text(receiptId, 'receiptId'), amount: actual.toString(), claimed: false, reason: 'PARTIAL_REPAYMENT' });
      return this.viewFor(invoiceId, ROLES.DEBTOR);
    }
    invoice.repaid = actual.toString();
    invoice.status = STATUS.REPAID_PENDING_SETTLEMENT;
    return this.viewFor(invoiceId, ROLES.DEBTOR);
  }

  settle(invoiceId) {
    const invoice = this.#require(invoiceId);
    if (invoice.status !== STATUS.REPAID_PENDING_SETTLEMENT || BigInt(invoice.repaid) !== BigInt(invoice.face)) {
      throw new DomainError('FULL_REPAYMENT_REQUIRED', 'settlement requires exact full repayment');
    }
    const funded = invoice.offers.filter((offer) => offer.funded);
    const lenderTotal = funded.reduce((total, offer) => total + BigInt(offer.assignedFace), 0n);
    const residual = BigInt(invoice.face) - lenderTotal;
    if (residual < 0n) throw new DomainError('CONSERVATION_FAILURE', 'lender claims exceed invoice face');
    invoice.payouts = funded.map((offer) => ({ recipient: offer.financier, entitlement: offer.assignedFace, paid: '0', outstanding: offer.assignedFace }));
    invoice.payouts.push({ recipient: invoice.supplier, entitlement: residual.toString(), paid: '0', outstanding: residual.toString() });
    invoice.status = STATUS.SETTLED;
    return this.viewFor(invoiceId, ROLES.ISSUER);
  }

  recordPayout({ invoiceId, recipient, actualAmount, idempotencyKey }) {
    const invoice = this.#require(invoiceId);
    if (invoice.status !== STATUS.SETTLED) throw new DomainError('NOT_SETTLED', 'payouts require settled invoice');
    if (this.#idempotency.has(idempotencyKey)) throw new DomainError('DUPLICATE_PAYOUT', 'idempotency key already used');
    const payout = invoice.payouts.find((entry) => entry.recipient === recipient);
    if (!payout) throw new DomainError('UNAUTHORIZED', 'recipient has no entitlement');
    const actual = positive(actualAmount, 'actualAmount');
    if (actual > BigInt(payout.outstanding)) throw new DomainError('PAYOUT_EXCEEDS_REMAINING', 'actual payout exceeds remaining obligation');
    this.#idempotency.add(text(idempotencyKey, 'idempotencyKey'));
    payout.paid = (BigInt(payout.paid) + actual).toString();
    payout.outstanding = (BigInt(payout.outstanding) - actual).toString();
    return this.viewFor(invoiceId, recipient === invoice.supplier ? ROLES.SUPPLIER : ROLES.FINANCIER, recipient);
  }

  claimRefund({ invoiceId, receiptId, actualAmount }) {
    const invoice = this.#require(invoiceId);
    const refund = invoice.refunds.find((entry) => entry.receiptId === receiptId);
    if (!refund || refund.claimed) throw new DomainError('REFUND_UNAVAILABLE', 'refund is missing or already claimed');
    const actual = positive(actualAmount, 'actualAmount');
    if (actual > BigInt(refund.amount)) throw new DomainError('REFUND_EXCEEDS_LIABILITY', 'refund exceeds held liability');
    refund.claimed = true;
    invoice.refundableLiability = (BigInt(invoice.refundableLiability) - actual).toString();
    return this.viewFor(invoiceId, ROLES.DEBTOR);
  }

  viewFor(invoiceId, role, principal = null) {
    const invoice = this.#require(invoiceId);
    if (![...Object.values(ROLES)].includes(role)) throw new DomainError('INVALID_ROLE', 'unknown role');
    const view = { invoiceId: invoice.invoiceId, status: invoice.status, expiresAt: invoice.expiresAt };
    if (role === ROLES.ISSUER) Object.assign(view, { issuer: invoice.issuer, supplier: invoice.supplier, debtor: invoice.debtor, face: invoice.face, assignableCeiling: invoice.assignableCeiling, committedFace: invoice.committedFace, fundedFace: invoice.fundedFace });
    if (role === ROLES.SUPPLIER) Object.assign(view, { supplier: invoice.supplier, committedFace: invoice.committedFace, refundableLiability: invoice.refundableLiability, payouts: invoice.payouts.filter((payout) => payout.recipient === invoice.supplier) });
    if (role === ROLES.DEBTOR) Object.assign(view, { debtor: invoice.debtor, face: invoice.face, repaymentStatus: invoice.status, refundableLiability: invoice.refundableLiability });
    if (role === ROLES.FINANCIER) Object.assign(view, { offers: invoice.offers.filter((offer) => offer.financier === principal), payouts: invoice.payouts.filter((payout) => payout.recipient === principal) });
    return clone(view);
  }

  assertInvariants(invoiceId) {
    const invoice = this.#require(invoiceId);
    const face = BigInt(invoice.face);
    const ceiling = BigInt(invoice.assignableCeiling);
    const committed = BigInt(invoice.committedFace);
    const funded = BigInt(invoice.fundedFace);
    if (face <= 0n || ceiling <= 0n || ceiling > face || committed < 0n || committed > ceiling || funded < 0n || funded > committed) {
      throw new DomainError('INVARIANT_FAILURE', 'capacity or funding conservation invariant failed');
    }
    if (BigInt(invoice.repaid) > face || BigInt(invoice.refundableLiability) < 0n) throw new DomainError('INVARIANT_FAILURE', 'repayment/refund invariant failed');
    if (invoice.status === STATUS.SETTLED) {
      const entitlement = invoice.payouts.reduce((total, payout) => total + BigInt(payout.entitlement), 0n);
      if (entitlement !== face) throw new DomainError('INVARIANT_FAILURE', 'settlement conservation invariant failed');
    }
    return true;
  }

  #require(invoiceId) {
    const invoice = this.#invoices.get(invoiceId);
    if (!invoice) throw new DomainError('NOT_FOUND', 'invoice not found');
    return invoice;
  }

  #offer(invoice, offerId) {
    const offer = invoice.offers.find((item) => item.offerId === offerId);
    if (!offer) throw new DomainError('NOT_FOUND', 'offer not found');
    return offer;
  }
}
