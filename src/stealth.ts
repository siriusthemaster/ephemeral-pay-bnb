// ERC-5564 scheme 1 glue for Privacy Pools v2 on BNB Chain.
//  - @ephmoney/stealth-receive: receiver key generation, meta-address encoding, recipient safety check
//  - Privacy Pools v2 SDK stealth subpath: the one-time address and announcement the PrivacyPoolRelay accepts,
//    and the matching scan and spend key.
//
// Interop note (found while integrating, covered by test/stealth.test.ts): the v2 SDK hashes the 65 byte
// uncompressed ECDH point (with the 0x04 prefix) to get s_h, while stealth-receive hashes the 33 byte
// compressed point. ERC-5564 does not pin the byte encoding of s, so the two give different addresses.
// For Privacy Pools payments we therefore derive AND scan with the SDK, so the recipient finds exactly
// what PrivacyPoolRelay.relayAndAnnounce announced. The meta-address format is shared.
import { generateStealthKeys, parseMetaAddress, type StealthKeys } from "@ephmoney/stealth-receive";
import {
  SCHEME_CANONICAL, deriveStealthAddress, deriveStealthPrivateKey, generateEphemeralKeyPair,
  resolveRecipient, scanAnnouncement, toStealthAnnouncementFields,
} from "@0xbow/privacy-pools-v2-sdk/stealth";

export type Hex = `0x${string}`;
const strip = (h: string) => (h.startsWith("0x") ? h.slice(2) : h);
const hex = (h: string) => (`0x${strip(h)}`) as Hex;

export type Receiver = StealthKeys;

/** Fresh receiver keys. They stay in the caller's memory; nothing is stored or sent. */
export function newReceiver(): Receiver {
  return generateStealthKeys();
}

/** Auditor key: view private key plus the spending PUBLIC key. Can scan, cannot spend. */
export function auditorKeyOf(keys: Pick<StealthKeys, "pView" | "PSpend">): string {
  return "0x" + strip(keys.pView) + strip(keys.PSpend);
}

export function splitAuditorKey(key: string): { pView: Hex; PSpend: Hex } {
  const s = strip(key);
  if (s.length !== 64 + 66) throw new Error("auditor key must be 32 byte view key plus 33 byte spending public key");
  return { pView: hex(s.slice(0, 64)), PSpend: hex(s.slice(64)) };
}

export interface PlannedPayment {
  /** one-time address the withdrawal pays */
  stealthAddress: Hex;
  /** the fields PrivacyPoolRelay.relayAndAnnounce publishes to the canonical announcer */
  announcement: { schemeId: Hex; stealthAddress: Hex; ephemeralPubKey: Hex; metadata: Hex };
  viewTag: number;
}

/** Sender: one-time address plus announcement fields, from a recipient meta-address. Fresh CSPRNG ephemeral key every call. */
export function planPayment(metaAddress: string): PlannedPayment {
  const m = parseMetaAddress(metaAddress);
  const meta = resolveRecipient({
    kind: "canonical",
    spendingPubKey: hex(m.PSpend),
    viewingPubKey: hex(m.PView),
  } as unknown as Parameters<typeof resolveRecipient>[0]);
  const eph = generateEphemeralKeyPair(SCHEME_CANONICAL);
  const d = deriveStealthAddress(meta, eph, SCHEME_CANONICAL);
  const f = toStealthAnnouncementFields(d) as { schemeId: Hex; stealthAddress: Hex; ephemeralPubKey: Hex; metadata: Hex };
  return { stealthAddress: f.stealthAddress, announcement: f, viewTag: Number(d.announcement.viewTag) };
}

export interface FoundPayment { stealthAddress: Hex; spendPrivateKey?: Hex }

/**
 * Recipient or auditor: does this announcement belong to these keys?
 * Pass pSpend to also recover the spend key (receiver only). An auditor key has no pSpend.
 */
export function scanPayment(
  keys: { pView: string; PSpend: string; pSpend?: string },
  a: PlannedPayment["announcement"],
): FoundPayment | null {
  const announcement = {
    schemeId: SCHEME_CANONICAL,
    stealthAddress: a.stealthAddress,
    ephemeralPubKey: a.ephemeralPubKey,
    viewTag: parseInt(strip(a.metadata).slice(0, 2), 16),
  } as unknown as Parameters<typeof scanAnnouncement>[0];
  const found = scanAnnouncement(announcement, {
    scheme: SCHEME_CANONICAL, viewingPrivateKey: hex(keys.pView), spendingPublicKey: hex(keys.PSpend),
  } as unknown as Parameters<typeof scanAnnouncement>[1]);
  if (!found) return null;
  const out: FoundPayment = { stealthAddress: found as unknown as Hex };
  if (keys.pSpend) {
    out.spendPrivateKey = deriveStealthPrivateKey(announcement, {
      scheme: SCHEME_CANONICAL, viewingPrivateKey: hex(keys.pView), spendingPrivateKey: hex(keys.pSpend),
    } as unknown as Parameters<typeof deriveStealthPrivateKey>[1]) as unknown as Hex;
  }
  return out;
}
