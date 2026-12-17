// Post-quantum spendable stealth addresses on BNB Chain (Hooke, BEP-736), off-chain side.
//
// Receive: ERC-8441 schemeId 3 (hybrid ML-KEM-768 + secp256k1), via erc8441-ts.
// Spend:   the stealth address is a CREATE2 clone of PQStealthAccount whose immutable args are
//          algorithm || keccak256(pqPublicKey). Only an ML-DSA-65 or SLH-DSA-SHA2-128s signature
//          checked by precompile 0x71 or 0x72 can move its funds.
//
// A recipient publishes an extended meta-address: erc8441 meta-address (1250 bytes) || algorithm (1) || pqPublicKey.
import { keccak_256 } from '@noble/hashes/sha3.js';
import { ml_dsa65 } from '@noble/post-quantum/ml-dsa.js';
import { slh_dsa_sha2_128s } from '@noble/post-quantum/slh-dsa.js';
import {
  generateStealthAddress,
  createScanner,
  deriveStealthAddress,
  decodeMetaAddress,
  viewTag,
} from 'erc8441-ts';
import { encodeAbiParameters, concatHex, toHex, hexToBytes, getAddress, keccak256 as vkeccak } from 'viem';

// sharedSecretOf is not in the package exports; a relative path reaches it without copying spec code.
const { sharedSecretOf } = await import('./node_modules/erc8441-ts/dist/scanner.js');

export const ALGORITHMS = {
  0: { name: 'ml-dsa-65', scheme: ml_dsa65, publicKeyLength: 1952, signatureLength: 3309, precompile: '0x71' },
  1: { name: 'slh-dsa-sha2-128s', scheme: slh_dsa_sha2_128s, publicKeyLength: 32, signatureLength: 7856, precompile: '0x72' },
};

export const ERC8441_META_LENGTH = 1250;
export const SALT_DOMAIN = 'ephemeral-pay-bnb/hooke-pq-stealth/salt/v1';
export const SEED_DOMAIN = 'ephemeral-pay-bnb/hooke-pq-stealth/sign-seed/v1';

const DOMAIN_TYPEHASH = keccak_256(new TextEncoder().encode(SALT_DOMAIN));

export const hex = (b) => toHex(b);
export const bytes = (h) => hexToBytes(h);
export const keccak = (b) => keccak_256(b);

function concatBytes(...arrs) {
  const n = arrs.reduce((a, b) => a + b.length, 0);
  const out = new Uint8Array(n);
  let o = 0;
  for (const a of arrs) { out.set(a, o); o += a.length; }
  return out;
}

/** Deterministic post-quantum signing key from a 32-byte master seed. The secret key never leaves the owner. */
export function pqSigningKey(masterSeed, algorithm) {
  const a = ALGORITHMS[algorithm];
  if (!a) throw new Error('unknown algorithm');
  const base = keccak_256(concatBytes(new TextEncoder().encode(SEED_DOMAIN), masterSeed, Uint8Array.of(algorithm)));
  // ML-DSA keygen takes a 32-byte seed, SLH-DSA-SHA2-128s a 48-byte seed (3 * n, n = 16).
  const seed = algorithm === 0 ? base : concatBytes(base, keccak_256(concatBytes(base, Uint8Array.of(1))).slice(0, 16));
  const { publicKey, secretKey } = a.scheme.keygen(seed);
  return { algorithm, publicKey, secretKey, ownerKeyHash: keccak_256(publicKey) };
}

export function encodeExtendedMeta(erc8441Meta, algorithm, pqPublicKey) {
  if (erc8441Meta.length !== ERC8441_META_LENGTH) throw new Error('bad ERC-8441 meta-address length');
  if (pqPublicKey.length !== ALGORITHMS[algorithm].publicKeyLength) throw new Error('bad PQ public key length');
  return concatBytes(erc8441Meta, Uint8Array.of(algorithm), pqPublicKey);
}

export function decodeExtendedMeta(ext) {
  if (ext.length < ERC8441_META_LENGTH + 1) throw new Error('extended meta-address too short');
  const erc8441Meta = ext.slice(0, ERC8441_META_LENGTH);
  const algorithm = ext[ERC8441_META_LENGTH];
  const pqPublicKey = ext.slice(ERC8441_META_LENGTH + 1);
  const a = ALGORITHMS[algorithm];
  if (!a) throw new Error('unknown algorithm');
  if (pqPublicKey.length !== a.publicKeyLength) throw new Error('bad PQ public key length');
  decodeMetaAddress(erc8441Meta);
  return { erc8441Meta, algorithm, pqPublicKey, ownerKeyHash: keccak_256(pqPublicKey) };
}

/** salt = keccak256(domain || stealth_eoa), where stealth_eoa is the ERC-8441 one-time address of the payment. */
export function saltFromStealthEoa(stealthEoa) {
  return keccak_256(concatBytes(DOMAIN_TYPEHASH, hexToBytes(stealthEoa)));
}

/** Solady "clone with immutable args" creation code, identical to PQStealthFactory._initCode. */
export function cloneInitCode(implementation, args) {
  const n = args.length;
  const runSize = (0x2d + n).toString(16).padStart(4, '0');
  return hexToBytes(
    concatHex([
      '0x61',
      `0x${runSize}`,
      '0x3d81600a3d39f3363d3d373d3d3d363d73',
      implementation,
      '0x5af43d82803e903d91602b57fd5bf3',
      toHex(args),
    ]),
  );
}

export function predictCloneAddress(factory, implementation, algorithm, ownerKeyHash, salt) {
  const args = concatBytes(Uint8Array.of(algorithm), ownerKeyHash);
  const initHash = keccak_256(cloneInitCode(implementation, args));
  const data = concatBytes(Uint8Array.of(0xff), hexToBytes(factory), salt, initHash);
  return getAddress(toHex(keccak_256(data).slice(12)));
}

/** Sender side. Returns the stealth account to pay and the ERC-5564 announcement fields. */
export function sendPqStealth(extendedMeta, factory, implementation, testing) {
  const m = decodeExtendedMeta(extendedMeta);
  const g = testing ? generateStealthAddress(m.erc8441Meta, testing) : generateStealthAddress(m.erc8441Meta);
  const salt = saltFromStealthEoa(g.stealthAddress);
  const account = predictCloneAddress(factory, implementation, m.algorithm, m.ownerKeyHash, salt);
  return {
    account,
    salt,
    algorithm: m.algorithm,
    ownerKeyHash: toHex(m.ownerKeyHash),
    erc8441StealthAddress: g.stealthAddress,
    ephemeralPubKey: toHex(g.ephemeralPubKey),
    metadata: toHex(Uint8Array.of(g.viewTag)),
    schemeId: 3,
  };
}

/** Recipient side. keys: ERC-8441 key output (trackingKey, metaAddress). Returns the match or null. */
export function scanPqStealth(keys, pqKey, announcement, factory, implementation) {
  const meta = decodeMetaAddress(keys.metaAddress);
  const scanner = createScanner(keys.trackingKey, meta.spendingPublicKey);
  const epk = typeof announcement.ephemeralPubKey === 'string' ? hexToBytes(announcement.ephemeralPubKey) : announcement.ephemeralPubKey;
  const md = typeof announcement.metadata === 'string' ? hexToBytes(announcement.metadata) : announcement.metadata;
  if (md.length === 0) return null;
  const ss = sharedSecretOf(scanner, epk);
  if (ss === null || viewTag(ss) !== md[0]) return null;
  const eoa = deriveStealthAddress(meta.spendingPublicKey, ss);
  if (eoa === null) return null;
  const salt = saltFromStealthEoa(eoa);
  const account = predictCloneAddress(factory, implementation, pqKey.algorithm, pqKey.ownerKeyHash, salt);
  if (account.toLowerCase() !== announcement.stealthAddress.toLowerCase()) return null;
  return { account, salt };
}

// ---- spend digest, identical to PQStealthAccount.spendDigest ----

export const SPEND_TYPEHASH = vkeccak(toHex(new TextEncoder().encode('PQStealthSpend(address account,uint256 chainId,uint256 nonce,uint64 deadline,Call[] calls)')));
export const CALL_TYPEHASH = vkeccak(toHex(new TextEncoder().encode('Call(address target,uint256 value,bytes data)')));

export function spendDigest({ account, chainId, nonce, deadline, calls }) {
  const hashes = calls.map((c) =>
    vkeccak(
      encodeAbiParameters(
        [{ type: 'bytes32' }, { type: 'address' }, { type: 'uint256' }, { type: 'bytes32' }],
        [CALL_TYPEHASH, c.target, BigInt(c.value), vkeccak(c.data)],
      ),
    ),
  );
  const callsHash = vkeccak(concatHex(hashes.length ? hashes : ['0x']));
  return vkeccak(
    encodeAbiParameters(
      [{ type: 'bytes32' }, { type: 'address' }, { type: 'uint256' }, { type: 'uint256' }, { type: 'uint64' }, { type: 'bytes32' }],
      [SPEND_TYPEHASH, account, BigInt(chainId), BigInt(nonce), Number(deadline), callsHash],
    ),
  );
}

/** signature field = publicKey || signature over the 32-byte digest (pure, empty context). */
export function pqSign(pqKey, digest) {
  const sig = ALGORITHMS[pqKey.algorithm].scheme.sign(hexToBytes(digest), pqKey.secretKey);
  return concatHex([toHex(pqKey.publicKey), toHex(sig)]);
}
