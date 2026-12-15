// Skeleton of the private payment flow with the Privacy Pools v2 SDK. NOT run by default.
// It needs a connected wallet (signed by the user in the browser), an ACTIVE note (ASP attested deposit),
// the SDK circuit artifacts and an archive-capable BNB RPC for note discovery. No key is read from the environment here.
import { PoolSessionBuilder } from "@0xbow/privacy-pools-v2-sdk";
import type { PlannedPayment } from "./stealth.js";
import { BNB_CHAIN_ID, DEFAULT_BSC_RPC, DEPLOYMENT_BNB, NATIVE_BNB, PP_ASP_URL, PP_BNB, PP_RELAYER_URL } from "./bnb.js";

export const RELAYER_BNB = {
  url: PP_RELAYER_URL,
  name: "0xBow Relayer",
  chainId: BNB_CHAIN_ID,
  chainType: "evm",
  status: "active" as const,
  // relayer signer EOA, from the deployment docs (read /v1/details at runtime in the real flow)
  address: "0x9e2f1B234953F46c6091636290E9035618EA3C07" as `0x${string}`,
  processorAddress: PP_BNB.privacyPoolRelay as `0x${string}`,
};

export interface SessionInput {
  ownerAddress: `0x${string}`;
  walletClient: unknown;      // viem WalletClient from the user's wallet; the user signs, we never see a key
  protocolKeys: unknown;      // derived from one EIP-712 signature (see docs.privacypools.com/introduction/quickstart)
  rpcUrl?: string;            // archive-capable RPC for note discovery
  circuitArtifactsDir?: string;
}

export async function openBnbSession(i: SessionInput) {
  return PoolSessionBuilder.create({
    chainId: BNB_CHAIN_ID,
    rpcUrl: i.rpcUrl ?? DEFAULT_BSC_RPC,
    ownerAddress: i.ownerAddress,
    protocolKeys: i.protocolKeys as never,
    aspUrl: PP_ASP_URL,
    relayers: [RELAYER_BNB],
    deployment: DEPLOYMENT_BNB as never,
    walletInteractor: { type: "viem", walletClient: i.walletClient } as never,
    circuitArtifactsDir: i.circuitArtifactsDir,
  } as never);
}

/**
 * Withdraw from a Privacy Pools note to a fresh one-time address and announce it in the same transaction.
 * Steps (see docs.privacypools.com/operations/stealth-withdraw):
 *   1. plan = planPayment(recipientMeta)                       src/stealth.ts
 *   2. prepared = session.prepareWithdraw({ recipientAddress: plan.stealthAddress, ... })
 *   3. relayer.relayWithAnnounce(relayerInfo, { ...relayParams, announcement: plan.announcement })
 */
export async function withdrawToStealth(
  session: Awaited<ReturnType<typeof openBnbSession>>,
  plan: PlannedPayment,
  noteCommitment: string,
  amountHex: string,
) {
  const s = session as unknown as {
    prepareWithdraw(p: unknown): Promise<{ relayerOptions: unknown[] }>;
  };
  const prepared = await s.prepareWithdraw({
    inputCommitments: [noteCommitment],
    amount: amountHex,
    tokenId: NATIVE_BNB,
    recipientAddress: plan.stealthAddress,
  });
  return { prepared, announcement: plan.announcement };
}
