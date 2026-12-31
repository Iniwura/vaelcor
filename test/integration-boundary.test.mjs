import test from 'node:test';
import assert from 'node:assert/strict';
import { createExecutionBoundary, RELEASE_STATE } from '../src/integration-boundary.mjs';
import { DomainError } from '../src/domain.mjs';

test('dispatch remains fail-closed until explicit reviewed release', () => {
  const boundary = createExecutionBoundary({ chainId: 97, contractAddress: '0xcontract', planHash: 'plan-1', walletProvider: 'Rabby' });
  assert.equal(boundary.inspect().release, RELEASE_STATE.LOCKED);
  assert.throws(() => boundary.prepare({ intent: { chainId: 97, contractAddress: '0xcontract', digest: 'd' }, authorization: { planHash: 'plan-1', chainId: 97, walletProvider: 'Rabby' } }), (error) => error.code === 'RELEASE_LOCKED');
  boundary.releaseForOwnerAuthorization({ reviewedRevision: 'rev-1', planHash: 'plan-1' });
  assert.throws(() => boundary.prepare({ intent: { chainId: 97, contractAddress: '0xcontract', digest: 'd' }, authorization: { planHash: 'wrong', chainId: 97, walletProvider: 'Rabby' } }), (error) => error.code === 'AUTHORIZATION_MISMATCH');
  assert.equal(boundary.prepare({ intent: { chainId: 97, contractAddress: '0xcontract', digest: 'd' }, authorization: { planHash: 'plan-1', chainId: 97, walletProvider: 'Rabby' } }).ready, false);
});
