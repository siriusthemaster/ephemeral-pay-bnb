# ephemeral Pay for BNB Chain

Private payments on BNB Chain with Privacy Pools v2 and ERC-5564 stealth addresses.

Built for the BNB Chain Privacy Hackathon, Privacy Pools track (Private Payments, Swaps, and Yield).

Status: **early skeleton, built in public**. What works today is listed below. What is planned is labelled as planned.

## The problem

Privacy Pools v2 hides who paid. Its stealth withdrawal sends the money to a one-time ERC-5564 address, so the recipient is not linked to the payment either. What is left is the part after the payment: the recipient has to find the payment, and to move it they need gas at an address that has never held any. Funding that address from a known wallet links it back to them.

ephemeral Pay is a payment layer around that last step: pay links, a recipient who can find payments with a viewing key, a view-only auditor key for treasuries and payroll, and (planned) a gasless claim and a re-shield back into the pool.

## What works today

| Piece | State |
|---|---|
| Live read of Privacy Pools v2 on BNB Chain (code at each address, native BNB asset config, relayer details) | works, `npm run check` |
| One-time stealth address and announcement fields for a recipient meta-address, using the Privacy Pools v2 SDK stealth module | works, tested |
| Recipient scan, spend key recovery and a view-only auditor key | works, tested |
| Receiver keys and meta-address format from `@ephmoney/stealth-receive` 0.5.2 | works, tested |
| Browser demo (read-only, no signing) | works, see Demo |
| Deposit, ASP wait, `prepareWithdraw` and `relayWithAnnounce` to the one-time address | skeleton in `src/withdraw.ts`, **not run yet**, needs an ASP attested deposit and a wallet signature |
| Gasless claim of a one-time address that holds only ERC-20 assets | planned |
| Re-shield into a new deposit | planned |

## Privacy Pools v2 SDK use

Package: [`@0xbow/privacy-pools-v2-sdk`](https://www.npmjs.com/package/@0xbow/privacy-pools-v2-sdk) 1.1.0.

| SDK call | Where |
|---|---|
| `resolveRecipient`, `generateEphemeralKeyPair`, `deriveStealthAddress`, `toStealthAnnouncementFields` (stealth subpath) | `src/stealth.ts` |
| `scanAnnouncement`, `deriveStealthPrivateKey` (stealth subpath) | `src/stealth.ts` |
| `PoolSessionBuilder`, `session.prepareWithdraw` | `src/withdraw.ts` (not run yet) |

Deployment values come from [docs.privacypools.com/deployments/bnb](https://docs.privacypools.com/deployments/bnb) and are re-checked on chain by `npm run check`.

## Contract addresses

This project deploys no contracts yet. It uses the Privacy Pools v2 deployment on BNB Chain (chainId 56):

| Contract | Address |
|---|---|
| Entrypoint | `0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3` |
| PoolVault | `0x0Eb42804BF897662aF851370eaeAdcDBEC1b97ed` |
| PrivacyPoolRelay | `0x01a8Fa4dbb60187aD8d3c3d08E7Fb8C14198A461` |
| Keystore | `0x6E463391c79b7e1A88eF26E0B023f9A6C9938a71` |
| ASPRegistry | `0x259C0BEa1d783c202509BD3b2688d23b8AEf58B0` |
| RelaySwaps | `0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8` |
| ERC-5564 Announcer | `0x55649E01B5Df198D18D95b5cc5051630cfD45564` |

## Run it

```bash
npm install
npm test          # stealth derive, scan, spend key and auditor key tests, no network
npm run check     # read-only check of Privacy Pools v2 on BNB Chain
npm run dev       # browser demo on localhost
npm run build     # static site in dist/
```

Optional: set `BSC_RPC_URL` (see `.env.example`). The public node serves calls but not `eth_getLogs`, so scanning real announcements needs an archive-capable RPC.

Safety: nothing in this repo reads or stores a private key. Anything that signs does so in the user's own wallet.

## Interop note

While wiring the two stealth kits together we found that the Privacy Pools v2 SDK hashes the 65 byte uncompressed ECDH point to get the shared hash, while `@ephmoney/stealth-receive` hashes the 33 byte compressed point. ERC-5564 does not fix the byte encoding of the shared secret, so the two produce different one-time addresses for the same meta-address. For Privacy Pools payments this repo derives and scans with the SDK, so the recipient finds exactly what `relayAndAnnounce` announced. A test pins this behaviour.

## Threat model

| What | Visible to |
|---|---|
| Who paid whom | hidden by the pool, and the recipient is behind a one-time address |
| That a stealth payment happened | public (ERC-5564 announcement on the canonical announcer) |
| Withdrawal amount and asset | public on chain |
| Link between a one-time address and the recipient's main wallet | hidden as long as the recipient does not fund or sweep it to a known wallet |
| Deposit link to the depositor wallet | public, the pool breaks the link on the way out |
| Relayer | sees the request and the requester's IP |
| Auditor with a view-only key | sees incoming payments, cannot spend |

The relay contracts of the planned gasless claim are new code and have had no independent security review.

## License

MIT. Runtime dependencies keep their own licenses; `snarkjs` and `circomlibjs` (used by the Privacy Pools SDK) are GPL-3.0.
