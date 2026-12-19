# Threat Model: ephemeral Pay for BNB Chain

Author: Sirius (@siriusthemaster)

This document states what ephemeral Pay hides, what remains public on chain, what assumptions the relayer and scanning paths rely on, and what risks apply to the new claim contracts.

## 1. Visibility matrix

| Data point | Visible to | Notes |
|---|---|---|
| Who paid whom | Hidden | Privacy Pools v2 breaks the deposit-to-withdrawal link with a ZK proof, and the withdrawal lands on a fresh one-time ERC-5564 address derived for the recipient. |
| That a stealth payment happened | Public | An ERC-5564 `Announcement` event is emitted on the canonical announcer (`0x55649E01B5Df198D18D95b5cc5051630cfD45564`). |
| Withdrawal asset and amount | Public | Visible in the withdrawal transaction and token transfer logs. |
| Link between one-time address and recipient main wallet | Hidden (with discipline) | Stays hidden only if the recipient never funds the one-time address from a known wallet and does not sweep straight into a publicly linked wallet without separation. Gasless claim removes the need to fund the one-time address with BNB. |
| Deposit transaction to Privacy Pools | Public | Depositor address and deposit amount are public. Privacy starts at withdrawal after ASP approval. |
| Relayer metadata | Relayer | Both the Privacy Pools relayer and any `StealthClaim` relayer see the request payload and the caller's IP address unless routed over a mixnet or Tor/VPN. |
| View-only auditor key | Holder of viewing key | Can scan and detect all incoming stealth payments for that meta-address. Cannot derive stealth spending keys and cannot move funds. |

## 2. Operational and timing leaks

- **Amount correlation:** If a payer deposits an unusual amount (for example 1.3742 BNB) and withdraws the exact same amount minutes later, an observer can correlate deposit and withdrawal by amount and timing. Use common denominations and wait between deposit and withdrawal.
- **Claim timing:** Sweeping a stealth address in the next block after withdrawal can link the claim timing to the payment. `StealthClaim` supports a signed `notBefore` timestamp so wallets can schedule a randomized delay before any relayer may execute the claim.
- **RPC provider leaks:** Scanning announcements via a third-party RPC reveals which block ranges are queried and the caller's IP. Using a self-hosted node or filtering locally over broad block windows reduces this leak.
- **Browser and key hygiene:** Keys are derived or generated client-side. Nothing in this repo transmits private keys to a server. Compromised browser extensions or malware on the user's machine remain out of scope.

## 3. Protocol and interoperability risks

### ERC-5564 scheme 1 ECDH encoding mismatch
ERC-5564 scheme 1 specifies `s = p_ephemeral * P_view` and `s_h = h(s)` without fixing whether `s` is serialized as a 33-byte compressed secp256k1 point or a 65-byte uncompressed point (`0x04 || x || y`).
- `@0xbow/privacy-pools-v2-sdk` 1.1.0 (canonical scheme) hashes the **65-byte uncompressed point**.
- `@ephmoney/stealth-receive` 0.5.2 hashes the **33-byte compressed point**.

If a recipient scans Privacy Pools v2 announcements with a 33-byte scanner, they silently miss payments (funds are not lost, but they are not detected). This repo tests this exact vector in `test/ecdh-encoding.test.ts` and always uses the Privacy Pools v2 SDK stealth module for deriving and scanning Privacy Pools withdrawals.

### ASP attestation latency and ragequit
Deposits into Privacy Pools v2 start in `PENDING` state until the Association Set Provider (ASP) attests them to `ACTIVE`. Attestation typically takes under an hour but can take up to 7 days. If a deposit is rejected by the ASP, the depositor can always recover funds publicly via `ragequit`.

## 4. Gasless claim contract security boundaries

`StealthClaim` and `StealthClaimDelegate` are new code and have had **no independent security review**.

Design invariants verified by Foundry unit, fuzz (512 runs), and BSC mainnet fork tests:
- **No custody:** `StealthClaim` never holds user tokens, not even transiently across calls. Tokens move directly from the stealth address to `recipient` and `relayer`.
- **No admin or upgrades:** No owner, no pause switch, no upgradeability, no external price oracle. `MAX_FEE_BPS` is immutable at deployment (500 bps, bounded in constructor to `1..1000`).
- **Signature binding:** The stealth key signs an EIP-712 `Claim` binding `stealth`, `token`, `amount`, `recipient`, `maxFee`, `nonce`, `notBefore`, `deadline`, `exclusiveRelayer`, and `exclusiveUntil`. Malleable signatures (`s > secp256k1n/2`) are rejected.
- **Replay and batching protection:** Each claim hash is recorded in `executions[claimHash]` and cannot be replayed. A transient storage slot (`ONCE_SLOT`) enforces at most one claim per transaction to prevent cross-claim linking inside a single relayer bundle.
- **Delegation confinement:** `StealthClaimDelegate.pull` can only be called by the immutable `StealthClaim` address. If the stealth EOA has not delegated to `StealthClaimDelegate` via EIP-7702 (or provided a valid EIP-2612 permit), no tokens can move.
- **Signer code check:** `StealthClaim` rejects EOAs that hold arbitrary contract code or an ECDSA-disabled delegation prefix (`0xef0101`), preventing signature bypass edge cases.
- **Out of scope:** Native BNB claims (an address holding BNB can pay its own gas). Permit2 is intentionally omitted because approving Permit2 from a fresh stealth address requires gas.
