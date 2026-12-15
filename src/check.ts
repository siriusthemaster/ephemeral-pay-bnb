import { readStatus } from "./status.js";

const rpc = process.env.BSC_RPC_URL || undefined;
const s = await readStatus(rpc);
console.log(JSON.stringify(s, null, 2));
const missing = Object.entries(s.codePresent).filter(([, ok]) => !ok).map(([k]) => k);
if (s.chainId !== 56 || missing.length || !s.native.enabled) {
  console.error("FAILED: chain, missing code or BNB disabled", { missing });
  process.exit(1);
}
console.log("OK: Privacy Pools v2 contracts present on BNB Chain; native BNB deposits enabled; min deposit " + s.native.minAmountBnb + " BNB");
