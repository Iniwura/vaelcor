import { DomainError } from './domain.mjs';

export const RELEASE_STATE = Object.freeze({ LOCKED: 'LOCKED', READY_FOR_OWNER_AUTHORIZATION: 'READY_FOR_OWNER_AUTHORIZATION' });

export function createExecutionBoundary({ chainId, contractAddress, planHash, walletProvider = 'Rabby', dispatchEnabled = false } = {}) {
  const state = { chainId, contractAddress, planHash, walletProvider, dispatchEnabled, release: RELEASE_STATE.LOCKED };
  return Object.freeze({
    inspect: () => ({ ...state }),
    prepare({ intent, authorization }) {
      if (state.release !== RELEASE_STATE.READY_FOR_OWNER_AUTHORIZATION) throw new DomainError('RELEASE_LOCKED', 'execution remains fail-closed');
      if (!authorization || authorization.planHash !== state.planHash || authorization.chainId !== state.chainId || authorization.walletProvider !== state.walletProvider) {
        throw new DomainError('AUTHORIZATION_MISMATCH', 'authorization is not bound to the reviewed execution boundary');
      }
      if (!intent || intent.chainId !== state.chainId || intent.contractAddress !== state.contractAddress) throw new DomainError('INTENT_MISMATCH', 'transaction intent does not match reviewed boundary');
      return { ready: state.dispatchEnabled === true, intentDigest: intent.digest, dispatch: 'EXPLICIT_OWNER_AUTHORIZATION_REQUIRED' };
    },
    releaseForOwnerAuthorization({ reviewedRevision, planHash }) {
      if (!reviewedRevision || planHash !== state.planHash) throw new DomainError('RELEASE_BINDING_REQUIRED', 'reviewed revision and plan hash are required');
      state.release = RELEASE_STATE.READY_FOR_OWNER_AUTHORIZATION;
      return { release: state.release, reviewedRevision, planHash };
    }
  });
}
