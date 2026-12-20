# ephemeral Pay for BNB Chain

Private payments on BNB Chain combining Privacy Pools v2 and ERC-5564 stealth addresses, plus a gasless EIP-7702 claim layer for one-time addresses that hold zero BNB.

Built by Sirius (@siriusthemaster) for the BNB Chain Privacy Hackathon, Privacy Pools track (Private Payments, Swaps, and Yield).

Live read-only demo: https://ephemeral-pay-bnb.pages.dev

## The problem

Privacy Pools v2 hides who paid. Its stealth withdrawal sends funds to a one-time ERC-5564 address so the recipient is not linked to the payment either. One hard usability and privacy gap remains after the payment arrives:

1. The recipient must discover the payment without exposing their spending key (and treasuries or payroll teams need a view-only auditor key).
2. To sweep BEP-20 tokens like USDT or FDUSD out of a fresh one-time address, the address needs BNB for gas. Funding that stealth address from a known wallet immediately links the one-time address back to the recipient.

ephemeral Pay solves that last mile: Privacy Pools v2 stealth derivation and scanning, a view-only auditor key, a live BNB Chain status checker, and gasless EIP-7702 / EIP-2612 claim contracts (`StealthClaim` and `StealthClaimDelegate`) that sweep tokens from a zero-BNB stealth address.

## What is working today

| Component | Status | Verification |
|---|---|---|
| Live read of Privacy Pools v2 on BNB Chain (code at all 6 contracts, native BNB config, relayer details) | Works | `npm run check` |
| One-time stealth address derivation and ERC-5564 announcement fields via Privacy Pools v2 SDK | Works | `npm test` (11 tests) |
| Recipient scan, spend key recovery, and view-only auditor key | Works | `npm test` |
| Receiver keys and meta-address format from `@ephmoney/stealth-receive` 0.5.2 | Works | `npm test` |
| ECDH encoding interop test vector (33-byte compressed vs 65-byte uncompressed) | Works | `test/ecdh-encoding.test.ts` |
| Browser demo (live status, key generation, payment planning, receiver & auditor scanning) | Live | https://ephemeral-pay-bnb.pages.dev |
| Gasless claim contracts (`StealthClaim` + `StealthClaimDelegate`), EIP-7702 and EIP-2612 | Tested (unit, 512 fuzz runs, BSC mainnet fork for USDT & FDUSD, local EIP-7702 type-4 E2E) | `forge test`, `scripts/e2e-anvil.sh` (136,487 gas) |
| TypeScript EIP-712 claim builder (digest parity with Solidity `hashClaim`) | Works | `npm test` + `VectorTest` |
| Deposit, ASP wait, `prepareWithdraw` and `relayWithAnnounce` wiring | Live on BNB Chain mainnet | Deposit and stealth withdrawal txs below |
| Mainnet deployment of `StealthClaim` + `StealthClaimDelegate` | Live on BNB Chain mainnet (chainId 56) | `contracts/deployments/bnb-mainnet.json` |

## Verified mainnet deposit and stealth withdrawal (BNB Chain, chainId 56)

- Deposit tx: [`0x6cd4eeea3da7ca7385795b11b93efc4b789e5c7ca8f45bb271d13a2aafc60e7d`](https://bscscan.com/tx/0x6cd4eeea3da7ca7385795b11b93efc4b789e5c7ca8f45bb271d13a2aafc60e7d)
- Stealth withdrawal tx: [`0x69b8210e3a094e727f1c5543efc495efd9fe079b525f4a0b5690d05ee4d56680`](https://bscscan.com/tx/0x69b8210e3a094e727f1c5543efc495efd9fe079b525f4a0b5690d05ee4d56680) (status success `0x1`, block 140,481,537, gasUsed 755,380, 4 logs)

## Privacy Pools v2 SDK usage

Package: `@0xbow/privacy-pools-v2-sdk` 1.1.0.

| SDK call | Location |
|---|---|
| `resolveRecipient`, `generateEphemeralKeyPair`, `deriveStealthAddress`, `toStealthAnnouncementFields` (stealth subpath) | `src/stealth.ts` |
| `scanAnnouncement`, `deriveStealthPrivateKey` (stealth subpath) | `src/stealth.ts` |
| `PoolSessionBuilder`, `session.prepareWithdraw` | `src/withdraw.ts` |

BNB Chain deployment addresses come from [docs.privacypools.com/deployments/bnb](https://docs.privacypools.com/deployments/bnb) and are verified on chain by `npm run check`.

## Contract addresses (BNB Chain mainnet, chainId 56)

### Privacy Pools v2 & ERC-5564 (existing mainnet deployments)

| Contract | Address |
|---|---|
| Entrypoint | `0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3` |
| PoolVault | `0x0Eb42804BF897662aF851370eaeAdcDBEC1b97ed` |
| PrivacyPoolRelay | `0x01a8Fa4dbb60187aD8d3c3d08E7Fb8C14198A461` |
| Keystore | `0x6E463391c79b7e1A88eF26E0B023f9A6C9938a71` |
| ASPRegistry | `0x259C0BEa1d783c202509BD3b2688d23b8AEf58B0` |
| RelaySwaps | `0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8` |
| ERC-5564 Announcer | `0x55649E01B5Df198D18D95b5cc5051630cfD45564` |

### ephemeral Pay gasless claim contracts (live on BNB Chain mainnet, chainId 56)

Deployed via `contracts/script/DeployBnb.s.sol` (no admin, `maxFeeBps = 500`), recorded in `contracts/deployments/bnb-mainnet.json`:

| Contract | Address |
|---|---|
| StealthClaim | `0xD955e49a1d3287E8dc49F6a2DBF3F6Bd26193f18` |
| StealthClaimDelegate | `0xe98A7ACA33716f25a0C066fE76869A041E705C4F` |
| Privacy Pools v2 Entrypoint | `0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3` |

## Quick start

```bash
npm install
npm run typecheck   # TypeScript strict check
npm test            # 11 tests: stealth derive/scan, auditor key, ECDH interop, EIP-712 claim parity
npm run check       # read-only verification of Privacy Pools v2 contracts & relayer on BNB Chain
npm run dev         # browser demo on localhost
npm run build       # static production bundle in dist/
```

Foundry tests and EIP-7702 E2E rehearsal:

```bash
cd contracts
FOUNDRY_PROFILE=test forge test --no-match-contract Fork
BSC_RPC_URL="https://bsc-dataseed.binance.org" FOUNDRY_PROFILE=test forge test --match-contract Fork
cd ..
bash scripts/e2e-anvil.sh
```

Optional: set `BSC_RPC_URL` (see `.env.example`). The public BNB node serves `eth_call` and `eth_getCode` but not historical `eth_getLogs`, so scanning on-chain announcements needs an archive-capable RPC.

## ECDH encoding note (ERC-5564 scheme 1)

ERC-5564 scheme 1 says `s = p_ephemeral * P_view` and `s_h = h(s)`, without fixing the byte encoding of `s`:

| Implementation | Bytes hashed | Verified |
|---|---|---|
| `@ephmoney/stealth-receive` 0.5.2 | 33-byte compressed point | Tested in `test/ecdh-encoding.test.ts` |
| Privacy Pools v2 SDK 1.1.0 (canonical scheme) | 65-byte uncompressed point (`0x04` prefix) | Tested in `test/ecdh-encoding.test.ts` |
| Privacy Pools v2 SDK 1.1.0 (FluidKey variant) | 64 bytes (`x || y`) | Read from SDK source |

For Privacy Pools payments, this repo derives and scans exclusively with the Privacy Pools v2 SDK stealth module so recipients find exactly what `relayAndAnnounce` emits.

## Gasless claim, threat model, and gas numbers

- Threat model: [docs/THREAT_MODEL.md](docs/THREAT_MODEL.md)
- Measured gas table: [docs/GAS.md](docs/GAS.md)
- Contract notes: [contracts/README.md](contracts/README.md)

The claim contracts are new code and have had no independent security review.

## License

MIT. Runtime dependencies keep their own licenses; `snarkjs` and `circomlibjs` (used by the Privacy Pools SDK) are GPL-3.0.
