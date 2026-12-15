import test from "node:test";
import assert from "node:assert/strict";
import { privateKeyToAddress } from "viem/accounts";
import { scanAnnouncement as kitScan } from "@ephmoney/stealth-receive";
import { newReceiver, planPayment, scanPayment, auditorKeyOf, splitAuditorKey } from "../src/stealth.js";

test("receiver finds a payment planned with the v2 SDK and can spend from the one-time address", () => {
  const rx = newReceiver();
  const pay = planPayment(rx.metaAddress);
  assert.match(pay.stealthAddress, /^0x[0-9a-fA-F]{40}$/);
  assert.equal(BigInt(pay.announcement.schemeId), 1n);
  const hit = scanPayment(rx, pay.announcement);
  assert.ok(hit);
  assert.equal(hit!.stealthAddress.toLowerCase(), pay.stealthAddress.toLowerCase());
  assert.equal(privateKeyToAddress(hit!.spendPrivateKey as `0x${string}`).toLowerCase(), pay.stealthAddress.toLowerCase());
});

test("another receiver does not find it", () => {
  const rx = newReceiver(), other = newReceiver();
  const pay = planPayment(rx.metaAddress);
  assert.equal(scanPayment(other, pay.announcement), null);
});

test("two payments to one receiver land on two different one-time addresses", () => {
  const rx = newReceiver();
  assert.notEqual(planPayment(rx.metaAddress).stealthAddress, planPayment(rx.metaAddress).stealthAddress);
});

test("auditor key finds the payment but yields no spend key", () => {
  const rx = newReceiver();
  const pay = planPayment(rx.metaAddress);
  const ak = splitAuditorKey(auditorKeyOf(rx));
  assert.ok(!auditorKeyOf(rx).includes(rx.pSpend.replace(/^0x/, "")));
  const hit = scanPayment(ak, pay.announcement);
  assert.ok(hit);
  assert.equal(hit!.spendPrivateKey, undefined);
});

test("interop note: stealth-receive hashes the compressed ECDH point, the v2 SDK the uncompressed one", () => {
  const rx = newReceiver();
  const pay = planPayment(rx.metaAddress);
  const kit = kitScan({ pView: rx.pView, pSpend: rx.pSpend, PSpend: rx.PSpend, ephemeralPublicKey: pay.announcement.ephemeralPubKey });
  // if this ever flips to the same address, the two kits converged and the note in src/stealth.ts can go
  assert.ok(!(kit.match && kit.stealthAddress?.toLowerCase() === pay.stealthAddress.toLowerCase()));
});
