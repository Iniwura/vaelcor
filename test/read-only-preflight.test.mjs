import test from 'node:test';
import assert from 'node:assert/strict';
import { dualRpcReadOnlyPreflight } from '../src/read-only-preflight.mjs';

const provider = (chainId, blockHash = '0xabc') => ({
  getNetwork: async () => ({ chainId }),
  getBlock: async () => ({ number: 100, hash: blockHash }),
  getFeeData: async () => ({ gasPrice: 100000000n })
});

test('dual-RPC preflight corroborates chain and head without dispatch capability', async () => {
  const result = await dualRpcReadOnlyPreflight({
    primaryUrl: 'https://primary.example', secondaryUrl: 'https://secondary.example',
    providerFactory: (url) => provider(97)
  });
  assert.equal(result.status, 'READ_ONLY_PREPARED');
  assert.equal(result.dispatchEnabled, false);
  assert.equal(result.commonBlock, 100);
});

test('preflight rejects wrong chain and divergent heads', async () => {
  await assert.rejects(() => dualRpcReadOnlyPreflight({ primaryUrl: 'https://a.example', secondaryUrl: 'https://b.example', providerFactory: (url) => provider(url.includes('a.example') ? 97 : 56) }), (error) => error.code === 'PREFLIGHT_CHAIN_MISMATCH');
  await assert.rejects(() => dualRpcReadOnlyPreflight({ primaryUrl: 'https://a.example', secondaryUrl: 'https://b.example', providerFactory: (url) => provider(97, url.includes('a.example') ? '0x1' : '0x2') }), (error) => error.code === 'PREFLIGHT_HEAD_MISMATCH');
});
