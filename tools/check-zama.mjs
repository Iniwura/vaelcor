import * as sdk from '@zama-fhe/sdk';

const packageJson = await import('@zama-fhe/sdk/package.json', { with: { type: 'json' } });
const version = packageJson.default.version;
if (version !== '3.10.0') throw new Error(`unexpected Zama SDK version: ${version}`);
if (Object.keys(sdk).length === 0) throw new Error('Zama SDK exported no symbols');
console.log(`official Zama SDK import: PASS (${version}; ${Object.keys(sdk).length} exports)`);
