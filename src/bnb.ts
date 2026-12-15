// Privacy Pools v2 on BNB Chain (chainId 56). Source: https://docs.privacypools.com/deployments/bnb
// Re-verified on chain by `npm run check`. Nothing here is deployed by this repo.
export const BNB_CHAIN_ID = 56;

export const PP_BNB = {
  entrypoint: "0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3",
  poolVault: "0x0Eb42804BF897662aF851370eaeAdcDBEC1b97ed",
  keystore: "0x6E463391c79b7e1A88eF26E0B023f9A6C9938a71",
  aspRegistry: "0x259C0BEa1d783c202509BD3b2688d23b8AEf58B0",
  privacyPoolRelay: "0x01a8Fa4dbb60187aD8d3c3d08E7Fb8C14198A461",
  relaySwaps: "0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8",
} as const;

/** ERC-5564 canonical announcer (CREATE2 singleton, same address on every chain). */
export const CANONICAL_ANNOUNCER = "0x55649E01B5Df198D18D95b5cc5051630cfD45564";
export const NATIVE_BNB = "0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";

export const PP_ASP_URL = "https://api-v2.0xbow.io";
export const PP_RELAYER_URL = "https://relayer-v2-prod-149184580131.us-east1.run.app";
/** Public node: serves eth_call and eth_getCode. It does NOT serve eth_getLogs, so scanning needs an archive-capable RPC. */
export const DEFAULT_BSC_RPC = "https://bsc-dataseed.binance.org";

/** SDK `deployment` object for chain 56 (the SDK's built-in table only carries Sepolia). */
export const DEPLOYMENT_BNB = {
  poolAddress: PP_BNB.poolVault,
  entrypointAddress: PP_BNB.entrypoint,
  keystoreAddress: PP_BNB.keystore,
  aspRegistryAddress: PP_BNB.aspRegistry,
  relaySwapsAddress: PP_BNB.relaySwaps,
} as const;

export const ENTRYPOINT_ABI = [
  {
    type: "function", name: "assets", stateMutability: "view",
    inputs: [{ name: "asset", type: "address" }],
    outputs: [{ name: "", type: "tuple", components: [
      { name: "enabled", type: "bool" },
      { name: "minAmount", type: "uint256" },
      { name: "vettingFeeBPS", type: "uint256" },
      { name: "maxRelayFee", type: "uint256" },
    ]}],
  },
] as const;
