import { readStatus } from "../src/status.js";
import { auditorKeyOf, newReceiver, planPayment, scanPayment, splitAuditorKey, type Receiver } from "../src/stealth.js";

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const show = (el: HTMLElement, text: string) => { el.hidden = false; el.textContent = text; };

async function refresh() {
  const out = $("status-out");
  out.textContent = "loading";
  try {
    const s = await readStatus();
    const lines = [
      "chain id: " + s.chainId,
      "contracts with code: " + Object.entries(s.codePresent).map(([k, v]) => k + (v ? " ok" : " MISSING")).join(", "),
      "native BNB deposits enabled: " + s.native.enabled,
      "minimum deposit: " + s.native.minAmountBnb + " BNB",
      "vetting fee: " + s.native.vettingFeeBps + " bps",
      "relayer: " + (s.relayer.ok ? "reachable, BNB Chain listed: " + s.relayer.bscListed + (s.relayer.assets ? " (" + s.relayer.assets.join(", ") + ")" : "") : s.relayer.note),
    ];
    out.textContent = lines.join("\n");
  } catch (e) {
    out.textContent = "could not read the chain: " + (e as Error).message;
  }
}
$("status-btn").addEventListener("click", refresh);
refresh();

let receiver: Receiver | null = null;
$("gen-btn").addEventListener("click", () => {
  receiver = newReceiver();
  $("receive-out").hidden = false;
  ($("meta") as HTMLTextAreaElement).value = receiver.metaAddress;
  ($("auditor") as HTMLTextAreaElement).value = auditorKeyOf(receiver);
  ($("secret") as HTMLTextAreaElement).value = "spend " + receiver.pSpend + "\nview " + receiver.pView + "\nspendPub " + receiver.PSpend;
});

$("pay-btn").addEventListener("click", () => {
  const out = $("pay-out");
  try {
    const meta = ($("pay-meta") as HTMLTextAreaElement).value.trim();
    const p = planPayment(meta);
    show(out, JSON.stringify({ oneTimeAddress: p.stealthAddress, announcement: p.announcement }, null, 2));
    ($("ann") as HTMLTextAreaElement).value = JSON.stringify(p.announcement, null, 2);
  } catch (e) { show(out, "could not derive: " + (e as Error).message); }
});

$("scan-btn").addEventListener("click", () => {
  const out = $("scan-out");
  try {
    const ann = JSON.parse(($("ann") as HTMLTextAreaElement).value);
    const raw = ($("keys") as HTMLTextAreaElement).value.trim();
    let keys: { pView: string; PSpend: string; pSpend?: string };
    if (raw.includes("spend ")) {
      const get = (n: string) => new RegExp("^" + n + " (0x[0-9a-fA-F]+)", "m").exec(raw)?.[1];
      keys = { pSpend: get("spend")!, pView: get("view")!, PSpend: get("spendPub")! };
    } else if (raw) keys = splitAuditorKey(raw);
    else if (receiver) keys = receiver;
    else throw new Error("paste a key first");
    const hit = scanPayment(keys, ann);
    show(out, hit ? "match: " + hit.stealthAddress + (hit.spendPrivateKey ? "\nspend key recovered (receiver)" : "\nview only: no spend key") : "no match for these keys");
  } catch (e) { show(out, "error: " + (e as Error).message); }
});
