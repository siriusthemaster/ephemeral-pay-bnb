// Gasless claim of a one-time stealth address on BNB Chain.
//   1. the recipient signs a Claim (EIP-712) with the one-time key, and an EIP-7702 authorization for StealthClaimDelegate
//   2. any relayer sends one type 4 transaction: StealthClaim.claim(...) and pays the gas
// Tokens move from the one-time address to the recipient (and the relayer fee). The one-time address never needs BNB.
// Nothing here reads a key from the environment: the caller passes a viem account.
import { encodeFunctionData, hashTypedData, type Address, type Hex } from "viem";

export const CLAIM_TYPES = {
  Claim: [
    { name: "stealth", type: "address" },
    { name: "token", type: "address" },
    { name: "amount", type: "uint256" },
    { name: "recipient", type: "address" },
    { name: "maxFee", type: "uint256" },
    { name: "nonce", type: "uint256" },
    { name: "notBefore", type: "uint64" },
    { name: "deadline", type: "uint64" },
    { name: "exclusiveRelayer", type: "address" },
    { name: "exclusiveUntil", type: "uint64" },
  ],
} as const;

export interface Claim {
  stealth: Address;
  token: Address;
  amount: bigint;
  recipient: Address;
  maxFee: bigint;
  nonce: bigint;
  notBefore: bigint;
  deadline: bigint;
  exclusiveRelayer: Address;
  exclusiveUntil: bigint;
}

export const claimDomain = (chainId: number, verifyingContract: Address) =>
  ({ name: "ephemeral StealthClaim", version: "1", chainId, verifyingContract }) as const;

export function hashClaim(claim: Claim, chainId: number, claimContract: Address): Hex {
  return hashTypedData({ domain: claimDomain(chainId, claimContract), types: CLAIM_TYPES, primaryType: "Claim", message: claim });
}

export interface ClaimSigner {
  signTypedData: (args: {
    domain: ReturnType<typeof claimDomain>;
    types: typeof CLAIM_TYPES;
    primaryType: "Claim";
    message: Claim;
  }) => Promise<Hex>;
}

/** The one-time key signs the exact token, amount, recipient and fee cap. */
export function signClaim(signer: ClaimSigner, claim: Claim, chainId: number, claimContract: Address): Promise<Hex> {
  return signer.signTypedData({ domain: claimDomain(chainId, claimContract), types: CLAIM_TYPES, primaryType: "Claim", message: claim });
}

export const CLAIM_ABI = [
  {
    type: "function",
    name: "claim",
    stateMutability: "nonpayable",
    inputs: [
      { name: "c", type: "tuple", components: CLAIM_TYPES.Claim.map((f) => ({ name: f.name, type: f.type })) },
      { name: "stealthSig", type: "bytes" },
      {
        name: "p",
        type: "tuple",
        components: [
          { name: "mode", type: "uint8" },
          { name: "permitDeadline", type: "uint256" },
          { name: "v", type: "uint8" },
          { name: "r", type: "bytes32" },
          { name: "s", type: "bytes32" },
        ],
      },
      { name: "fee", type: "uint256" },
    ],
    outputs: [{ name: "digest", type: "bytes32" }],
  },
] as const;

/** Calldata for the delegate mode (mode 1): the one-time address is 7702 delegated to StealthClaimDelegate. */
export function encodeDelegateClaim(claim: Claim, stealthSig: Hex, fee: bigint): Hex {
  const zero = "0x0000000000000000000000000000000000000000000000000000000000000000" as Hex;
  return encodeFunctionData({
    abi: CLAIM_ABI,
    functionName: "claim",
    args: [claim, stealthSig, { mode: 1, permitDeadline: 0n, v: 0, r: zero, s: zero }, fee],
  });
}
