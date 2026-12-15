import { secp256k1 } from "@noble/curves/secp256k1.js";
const bytesToHex = (u: Uint8Array) => Array.from(u, (b) => b.toString(16).padStart(2, "0")).join("");
import { deriveStealthAddress as kitDerive, encodeMetaAddress } from "@ephmoney/stealth-receive";
import { SCHEME_CANONICAL, deriveStealthAddress, resolveRecipient } from "@0xbow/privacy-pools-v2-sdk/stealth";

const h = (n: bigint) => "0x" + n.toString(16).padStart(64, "0");
const pk = (priv: string) => "0x" + bytesToHex(secp256k1.getPublicKey(Uint8Array.from(priv.slice(2).match(/../g)!.map((b) => parseInt(b, 16))), true));
const spend = h(0x5bn), view = h(0x7bn), eph = h(0x1e9n);
const PSpend = pk(spend), PView = pk(view), P_e = pk(eph);
const meta = encodeMetaAddress(PSpend, PView);
const kit = kitDerive(meta, eph);
const sdk = deriveStealthAddress(
  resolveRecipient({ kind: "canonical", spendingPubKey: PSpend, viewingPubKey: PView } as never),
  { privateKey: eph, publicKey: P_e } as never, SCHEME_CANONICAL);
console.log(JSON.stringify({ spend, view, eph, PSpend, PView, P_e, meta,
  kit: { address: kit.stealthAddress, viewTag: kit.viewTag },
  sdk: { address: sdk.stealthAddress, viewTag: sdk.announcement.viewTag } }, null, 1));
