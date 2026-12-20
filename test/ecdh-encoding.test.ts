import test from "node:test";
import assert from "node:assert/strict";
import { secp256k1 } from "@noble/curves/secp256k1.js";
import { keccak256, toHex } from "viem";
import { publicKeyToAddress } from "viem/utils";
import { deriveStealthAddress as kitDerive } from "@ephmoney/stealth-receive";
import { SCHEME_CANONICAL, deriveStealthAddress, resolveRecipient } from "@0xbow/privacy-pools-v2-sdk/stealth";

// Public test vector, never fund these keys.
const V = {
  eph: "0x00000000000000000000000000000000000000000000000000000000000001e9",
  PSpend: "0x031624d84780732860ce1c78fcbfefe08b2b29823db913f6493975ba0ff4847610",
  PView: "0x03a598a8030da6d86c6bc7f2f5144ea549d28211ea58faa70ebf4c1e665c1fe9b5",
  P_e: "0x02d1d1360f37ed6e69d4f214c6323a53b7e57d759555904016654c49f04e02e21c",
  meta: "0x031624d84780732860ce1c78fcbfefe08b2b29823db913f6493975ba0ff484761003a598a8030da6d86c6bc7f2f5144ea549d28211ea58faa70ebf4c1e665c1fe9b5",
  addr33: "0x0df3eafd2f13a95429085ddcecd111b6d16f7c78",
  tag33: 0x81,
  addr65: "0x8157767b98b9b2b092c320e0ca8bbb941cc9ed48",
  tag65: 0x9f,
  addr64: "0xb3ddd763787eb2e2dafdb1b19056192bffe079c5",
  tag64: 0x8a,
};
const bytes = (h: string) => Uint8Array.from(h.slice(2).match(/../g)!.map((b) => parseInt(b, 16)));

/** Plain ERC-5564 scheme 1 with a chosen byte encoding of the ECDH point, written from the spec text. */
function plain(encoding: 33 | 64 | 65) {
  const full = secp256k1.getSharedSecret(bytes(V.eph), bytes(V.PView), encoding === 33);
  const shared = encoding === 64 ? full.slice(1) : full;
  const sh = bytes(keccak256(toHex(shared)));
  const scalar = BigInt("0x" + Buffer.from(sh).toString("hex")) % secp256k1.Point.CURVE().n;
  const point = secp256k1.Point.fromBytes(bytes(V.PSpend)).add(secp256k1.Point.BASE.multiply(scalar));
  return { address: publicKeyToAddress(toHex(point.toBytes(false))).toLowerCase(), tag: sh[0] };
}

test("stealth-receive equals the plain derivation that hashes the 33 byte compressed point", () => {
  const p = plain(33);
  const kit = kitDerive(V.meta, V.eph);
  assert.equal(kit.stealthAddress.toLowerCase(), p.address);
  assert.equal(kit.stealthAddress.toLowerCase(), V.addr33);
  assert.equal(p.tag, V.tag33);
});

test("Privacy Pools v2 SDK equals the plain derivation that hashes the 65 byte uncompressed point", () => {
  const p = plain(65);
  const d = deriveStealthAddress(
    resolveRecipient({ kind: "canonical", spendingPubKey: V.PSpend, viewingPubKey: V.PView } as never),
    { privateKey: V.eph, publicKey: V.P_e } as never,
    SCHEME_CANONICAL,
  );
  assert.equal(d.stealthAddress.toLowerCase(), p.address);
  assert.equal(d.stealthAddress.toLowerCase(), V.addr65);
  assert.equal(Number(d.announcement.viewTag), p.tag);
  assert.equal(p.tag, V.tag65);
});

test("plain derivation that hashes the 64 byte x || y point (no 0x04 prefix) gives the PoC vector", () => {
  const p = plain(64);
  assert.equal(p.address, V.addr64);
  assert.equal(p.tag, V.tag64);
});

test("the two encodings give different addresses for the same meta-address and ephemeral key", () => {
  assert.notEqual(V.addr33, V.addr65);
});

test("the three encodings give three distinct addresses and view tags", () => {
  assert.equal(new Set([V.addr33, V.addr64, V.addr65]).size, 3);
  assert.equal(new Set([V.tag33, V.tag64, V.tag65]).size, 3);
});
