import { createPublicClient, http, formatEther, type Address } from "viem";
import { bsc } from "viem/chains";
import { DEFAULT_BSC_RPC, ENTRYPOINT_ABI, NATIVE_BNB, PP_BNB, PP_RELAYER_URL } from "./bnb.js";

export interface BnbStatus {
  chainId: number;
  codePresent: Record<string, boolean>;
  native: { enabled: boolean; minAmountBnb: string; vettingFeeBps: string; maxRelayFeeBnb: string };
  relayer: { ok: boolean; note: string; bscListed?: boolean; assets?: string[] };
}

/** Read-only: contract code, live Entrypoint asset config for native BNB, relayer details. */
export async function readStatus(rpcUrl: string = DEFAULT_BSC_RPC): Promise<BnbStatus> {
  const client = createPublicClient({ chain: bsc, transport: http(rpcUrl) });
  const codePresent: Record<string, boolean> = {};
  await Promise.all(Object.entries(PP_BNB).map(async ([name, addr]) => {
    const code = await client.getCode({ address: addr as Address });
    codePresent[name] = !!code && code !== "0x";
  }));
  const cfg = await client.readContract({
    address: PP_BNB.entrypoint, abi: ENTRYPOINT_ABI, functionName: "assets", args: [NATIVE_BNB as Address],
  });
  const native = {
    enabled: cfg.enabled,
    minAmountBnb: formatEther(cfg.minAmount),
    vettingFeeBps: cfg.vettingFeeBPS.toString(),
    maxRelayFeeBnb: formatEther(cfg.maxRelayFee),
  };
  let relayer: BnbStatus["relayer"] = { ok: false, note: "not reached" };
  try {
    const r = await fetch(PP_RELAYER_URL + "/v1/details");
    const j = await r.json() as { chains?: { id: number; assets?: { ticker: string }[] }[] };
    const bscEntry = j.chains?.find((c) => c.id === 56);
    relayer = { ok: r.ok, note: "relayer /v1/details", bscListed: !!bscEntry, assets: bscEntry?.assets?.map((a) => a.ticker) };
  } catch (e) {
    relayer = { ok: false, note: "relayer details not readable from here: " + (e as Error).message };
  }
  return { chainId: await client.getChainId(), codePresent, native, relayer };
}
