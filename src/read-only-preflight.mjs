import { JsonRpcProvider } from 'ethers';
import { DomainError } from './domain.mjs';

const CHAIN_ID = 97;

export async function dualRpcReadOnlyPreflight({ primaryUrl, secondaryUrl, providerFactory = (url) => new JsonRpcProvider(url), expectedChainId = CHAIN_ID } = {}) {
  if (typeof primaryUrl !== 'string' || typeof secondaryUrl !== 'string' || primaryUrl === secondaryUrl) {
    throw new DomainError('RPC_CONFIGURATION_INVALID', 'two distinct RPC URLs are required');
  }
  if (![primaryUrl, secondaryUrl].every((url) => /^https:\/\//.test(url))) {
    throw new DomainError('RPC_CONFIGURATION_INVALID', 'only HTTPS RPC endpoints are accepted');
  }
  const providers = [providerFactory(primaryUrl), providerFactory(secondaryUrl)];
  const observations = await Promise.all(providers.map(async (provider) => {
    const [network, block, feeData] = await Promise.all([
      provider.getNetwork(), provider.getBlock('latest'), provider.getFeeData()
    ]);
    return {
      chainId: Number(network.chainId),
      blockNumber: Number(block?.number),
      blockHash: block?.hash ?? null,
      gasPriceWei: feeData.gasPrice == null ? null : feeData.gasPrice.toString()
    };
  }));
  if (observations.some((item) => item.chainId !== expectedChainId)) throw new DomainError('PREFLIGHT_CHAIN_MISMATCH', 'RPC chain is not the approved BSC testnet');
  if (observations[0].blockHash === null || observations[0].blockHash !== observations[1].blockHash) throw new DomainError('PREFLIGHT_HEAD_MISMATCH', 'RPC heads do not corroborate');
  return {
    status: 'READ_ONLY_PREPARED', dispatchEnabled: false, chainId: expectedChainId,
    commonBlock: observations[0].blockNumber, observations
  };
}
