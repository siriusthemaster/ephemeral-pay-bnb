// Writes contracts vector file for test/PQStealth.t.sol.
// usage: node vectors.mjs <factory> <implementation> <chainId> <timestamp>
// Test keys only, derived from fixed public seeds. Never fund them.
import { writeFileSync } from 'node:fs';
import { generateRandomKeys, generateKeys } from 'erc8441-ts';
import { encodeFunctionData, toHex } from 'viem';
import {
  pqSigningKey, encodeExtendedMeta, sendPqStealth, scanPqStealth, spendDigest, pqSign,
} from './pqstealth.mjs';

const [factory, implementation, chainIdS, tsS] = process.argv.slice(2);
const chainId = BigInt(chainIdS);
const timestamp = BigInt(tsS);
const recipient = '0x000000000000000000000000000000000000bEEF';

const transferTokenAbi = [{
  type: 'function', name: 'transferToken', stateMutability: 'nonpayable',
  inputs: [{ name: 'token', type: 'address' }, { name: 'to', type: 'address' }, { name: 'amount', type: 'uint256' }], outputs: [],
}];
const transferNativeAbi = [{
  type: 'function', name: 'transferNative', stateMutability: 'nonpayable',
  inputs: [{ name: 'to', type: 'address' }, { name: 'amount', type: 'uint256' }], outputs: [],
}];

const seed = (n) => Uint8Array.from({ length: 128 }, (_, i) => (i * 7 + n) & 0xff);
const pqSeed = (n) => Uint8Array.from({ length: 32 }, (_, i) => (i * 11 + n) & 0xff);

function build(name, algorithm, n, token) {
  const keys = generateKeys(seed(n));
  const pq = pqSigningKey(pqSeed(n), algorithm);
  const ext = encodeExtendedMeta(keys.metaAddress, algorithm, pq.publicKey);
  const sent = sendPqStealth(ext, factory, implementation);
  const scan = scanPqStealth(keys, pq, { stealthAddress: sent.account, ephemeralPubKey: sent.ephemeralPubKey, metadata: sent.metadata }, factory, implementation);
  if (!scan || scan.account !== sent.account) throw new Error('scan did not find the payment ' + name);

  const calls = [
    { target: sent.account, value: 0n, data: encodeFunctionData({ abi: transferTokenAbi, functionName: 'transferToken', args: [token, recipient, 100n * 10n ** 18n] }) },
    { target: sent.account, value: 0n, data: encodeFunctionData({ abi: transferNativeAbi, functionName: 'transferNative', args: [recipient, 10n ** 18n] }) },
  ];
  const deadline = timestamp + 3600n;
  const digest = spendDigest({ account: sent.account, chainId, nonce: 0n, deadline, calls });
  const signature = pqSign(pq, digest);
  return {
    algorithm,
    ownerKeyHash: sent.ownerKeyHash,
    salt: toHex(sent.salt),
    account: sent.account,
    erc8441StealthAddress: sent.erc8441StealthAddress,
    ephemeralPubKey: sent.ephemeralPubKey,
    metadata: sent.metadata,
    deadline: deadline.toString(),
    digest,
    signature,
  };
}

// token address is fixed by the test: the PlainToken deployed right after the factory and implementation.
// It is passed in argv to keep this script independent.
const token = process.argv[6];
const out = {
  mldsa: build('mldsa', 0, 1, token),
  mldsa2: build('mldsa2', 0, 2, token),
  slhdsa: build('slhdsa', 1, 3, token),
};
writeFileSync(new URL('../offchain/vectors.json', import.meta.url), JSON.stringify(out, null, 2));
console.log(JSON.stringify({ mldsa: out.mldsa.account, slhdsa: out.slhdsa.account }));
