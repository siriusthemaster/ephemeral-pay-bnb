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
| Gasless claim contracts (`contracts/`): `StealthClaim` and `StealthClaimDelegate`, EIP-7702 or EIP-2612, tests and BNB Chain fork tests against real USDT and FDUSD | code and tests ready, **not deployed yet** |
| TypeScript claim builder (EIP-712 digest equal to the Solidity digest, calldata encoder) | works, tested |
| Gasless claim on BNB Chain mainnet | planned, after deployment |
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

## ECDH encoding note (ERC-5564 scheme 1)

ERC-5564 scheme 1 says `s = p_ephemeral * P_view` and `s_h = h(s)`, but it does not fix the byte encoding of the point `s` before hashing. Implementations differ:

| Implementation | Bytes hashed | Source |
|---|---|---|
| `@ephmoney/stealth-receive` 0.5.2 | 33 byte compressed point | tested here |
| Privacy Pools v2 SDK 1.1.0, canonical scheme | 65 byte uncompressed point including the 0x04 prefix | tested here |
| Privacy Pools v2 SDK 1.1.0, FluidKey variant | 64 bytes (x and y) | read from the SDK source |
| ScopeLift stealth-address-sdk | looks like the 33 byte compressed point (noble default); read from source, not run | read from the source |

Same meta-address and same ephemeral key give different one-time addresses and different view tags. Public vector (never fund these keys, see `test/ecdh-encoding.test.ts`):

| Field | Value |
|---|---|
| meta-address | `0x031624d84780732860ce1c78fcbfefe08b2b29823db913f6493975ba0ff484761003a598a8030da6d86c6bc7f2f5144ea549d28211ea58faa70ebf4c1e665c1fe9b5` |
| ephemeral private key | `0x00000000000000000000000000000000000000000000000000000000000001e9` |
| 33 byte encoding | address `0x0df3eafd2f13a95429085ddcecd111b6d16f7c78`, view tag `0x81` |
| 65 byte encoding | address `0x8157767b98b9b2b092c320e0ca8bbb941cc9ed48`, view tag `0x9f` |

What this means for a wallet: a recipient who scans with a 33 byte kit will silently miss payments announced by the Privacy Pools v2 stealth withdrawal, and the other way round. Funds are not lost, they are not found. For Privacy Pools payments this repo therefore derives and scans with the SDK, so the recipient finds exactly what `relayAndAnnounce` announced.

## Gasless claim contracts

`contracts/` holds a Foundry project with two small contracts and no admin of any kind:

- `StealthClaim`: the one-time key signs an EIP-712 Claim (token, amount, recipient, fee cap). Any relayer submits it and pays the gas. Tokens go straight from the one-time address to the recipient and the relayer. The contract never holds funds. The relayer fee is capped by the signature and by an immutable share of the amount.
- `StealthClaimDelegate`: EIP-7702 delegation target for the one-time address. One function, callable only by `StealthClaim`. This is what lets tokens without permit (BEP20 USDT, FDUSD) leave an address that has no BNB. BNB Chain has supported EIP-7702 since the Pascal hard fork (BEP-441).

Native BNB is out of scope: an address that holds BNB can pay its own gas. A Permit2 path is left out on purpose, because Permit2 needs an approval from the one-time address, and that needs gas.

```bash
cd contracts
forge install
FOUNDRY_PROFILE=test forge test                 # unit tests, fuzz, vector shared with the TypeScript builder
BSC_RPC_URL=<archive capable BNB Chain RPC> FOUNDRY_PROFILE=test forge test --match-contract Fork
```

`scripts/e2e-anvil.sh` rehearses the whole path on a local chain with id 56: deploy script, post-deploy check, then a real EIP-7702 (type 4) claim sent by a relayer for a one-time address with zero native balance (about 136k gas).

The fork tests run a delegated claim of real BEP20 USDT and FDUSD on a BNB Chain fork. No deployment exists yet, so there is no address to list in the table above. `script/DeployBnb.s.sol` deploys both contracts to BNB Chain mainnet (chainId 56) from a foundry keystore. This is new code and has had no independent security review.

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

The claim contracts are new code and have had no independent security review.

## License

MIT. Runtime dependencies keep their own licenses; `snarkjs` and `circomlibjs` (used by the Privacy Pools SDK) are GPL-3.0.

## Post-quantum spend on BNB Chain (Hooke)

Branch feat/hooke-pq-stealth adds pq/ and two contracts, PQStealthFactory and PQStealthAccount: stealth
receive with ERC-8441 and spend with an ML-DSA-65 or SLH-DSA-SHA2-128s signature checked by the Hooke
precompiles (BEP-736). Tested locally, not deployed. See pq/README.md.
