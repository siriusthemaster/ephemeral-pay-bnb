import test from "node:test";
import assert from "node:assert/strict";
import { privateKeyToAccount } from "viem/accounts";
import { recoverTypedDataAddress, decodeFunctionData } from "viem";
import { CLAIM_ABI, encodeDelegateClaim, hashClaim, signClaim, claimDomain, CLAIM_TYPES, type Claim } from "../src/claim.js";

// Same vector as contracts/test/Vector.t.sol (digest produced by the Solidity contract)
const CLAIM_AT = "0x1111111111111111111111111111111111111111" as const;
const vector: Claim = {
  stealth: "0x2222222222222222222222222222222222222222",
  token: "0x55d398326f99059fF775485246999027B3197955",
  amount: 1_000_000_000_000_000_000_000n,
  recipient: "0x3333333333333333333333333333333333333333",
  maxFee: 20_000_000_000_000_000_000n,
  nonce: 7n,
  notBefore: 1_765_000_000n,
  deadline: 1_765_003_600n,
  exclusiveRelayer: "0x4444444444444444444444444444444444444444",
  exclusiveUntil: 1_765_000_300n,
};

test("TypeScript EIP-712 digest equals the Solidity hashClaim digest", () => {
  assert.equal(hashClaim(vector, 56, CLAIM_AT), "0x828b94d2ec0f9de050ae156557d4108f723c57e9d773f4106a2de85afb7b9510");
});

test("signature recovers to the one-time address", async () => {
  const acct = privateKeyToAccount("0x00000000000000000000000000000000000000000000000000000000000a11ce");
  const claim = { ...vector, stealth: acct.address };
  const sig = await signClaim(acct, claim, 56, CLAIM_AT);
  const who = await recoverTypedDataAddress({ domain: claimDomain(56, CLAIM_AT), types: CLAIM_TYPES, primaryType: "Claim", message: claim, signature: sig });
  assert.equal(who, acct.address);
});

test("encodeDelegateClaim round trips through the ABI", async () => {
  const acct = privateKeyToAccount("0x00000000000000000000000000000000000000000000000000000000000a11ce");
  const claim = { ...vector, stealth: acct.address };
  const sig = await signClaim(acct, claim, 56, CLAIM_AT);
  const data = encodeDelegateClaim(claim, sig, 5n);
  const d = decodeFunctionData({ abi: CLAIM_ABI, data });
  assert.equal(d.functionName, "claim");
  assert.equal(d.args![3], 5n);
  assert.equal((d.args![2] as { mode: number }).mode, 1);
});
