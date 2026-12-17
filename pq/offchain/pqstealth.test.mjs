// Round trip: recipient keys, extended meta-address, sender, announcement, scan, PQ spend signature.
// Test keys only. Run: node --test pq/offchain/pqstealth.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeys } from 'erc8441-ts';
import { encodeFunctionData, toHex } from 'viem';
import {
  pqSigningKey, encodeExtendedMeta, decodeExtendedMeta, sendPqStealth, scanPqStealth, spendDigest, pqSign, ALGORITHMS,
} from './pqstealth.mjs';

const FACTORY = '0x5b73C5498c1E3b4dbA84de0F1833c4a029d90519';
const IMPL = '0xC7f2Cf4845C6db0e1a1e91ED41Bcd0FcC1b0E141';
const seed = (n) => Uint8Array.from({ length: 128 }, (_, i) => (i * 13 + n) & 0xff);
const pqSeed = (n) => Uint8Array.from({ length: 32 }, (_, i) => (i * 5 + n) & 0xff);

for (const algorithm of [0, 1]) {
  test(`${ALGORITHMS[algorithm].name}: send, announce, scan, sign`, () => {
    const keys = generateKeys(seed(algorithm + 1));
    const pq = pqSigningKey(pqSeed(algorithm + 1), algorithm);
    assert.equal(pq.publicKey.length, ALGORITHMS[algorithm].publicKeyLength);
    const ext = encodeExtendedMeta(keys.metaAddress, algorithm, pq.publicKey);
    const dec = decodeExtendedMeta(ext);
    assert.equal(toHex(dec.ownerKeyHash), toHex(pq.ownerKeyHash));

    const a = sendPqStealth(ext, FACTORY, IMPL);
    const b = sendPqStealth(ext, FACTORY, IMPL);
    assert.notEqual(a.account, b.account, 'fresh stealth account per payment');

    const match = scanPqStealth(keys, pq, { stealthAddress: a.account, ephemeralPubKey: a.ephemeralPubKey, metadata: a.metadata }, FACTORY, IMPL);
    assert.ok(match, 'recipient finds the payment');
    assert.equal(match.account, a.account);

    const other = pqSigningKey(pqSeed(99), algorithm);
    assert.equal(scanPqStealth(keys, other, { stealthAddress: a.account, ephemeralPubKey: a.ephemeralPubKey, metadata: a.metadata }, FACTORY, IMPL), null);
    const stranger = generateKeys(seed(42));
    assert.equal(scanPqStealth(stranger, pq, { stealthAddress: a.account, ephemeralPubKey: a.ephemeralPubKey, metadata: a.metadata }, FACTORY, IMPL), null);

    const data = encodeFunctionData({
      abi: [{ type: 'function', name: 'transferNative', stateMutability: 'nonpayable', inputs: [{ type: 'address' }, { type: 'uint256' }], outputs: [] }],
      functionName: 'transferNative', args: ['0x000000000000000000000000000000000000bEEF', 1n],
    });
    const d1 = spendDigest({ account: a.account, chainId: 97, nonce: 0, deadline: 1_800_000_000, calls: [{ target: a.account, value: 0n, data }] });
    const d2 = spendDigest({ account: a.account, chainId: 56, nonce: 0, deadline: 1_800_000_000, calls: [{ target: a.account, value: 0n, data }] });
    assert.notEqual(d1, d2, 'digest binds the chain');
    const sig = pqSign(pq, d1);
    assert.equal((sig.length - 2) / 2, ALGORITHMS[algorithm].publicKeyLength + ALGORITHMS[algorithm].signatureLength);
  });
}

test('deterministic PQ signing key from the master seed', () => {
  assert.equal(toHex(pqSigningKey(pqSeed(7), 0).publicKey), toHex(pqSigningKey(pqSeed(7), 0).publicKey));
  assert.equal(toHex(pqSigningKey(pqSeed(7), 1).publicKey), toHex(pqSigningKey(pqSeed(7), 1).publicKey));
});
