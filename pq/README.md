# Post-quantum spendable stealth addresses on BNB Chain (Hooke, BEP-736)

Status: **built and tested locally, not deployed anywhere**. Branch `feat/hooke-pq-stealth`.
New code with no independent security review.

## What this is

A stealth payment on BNB Chain where both sides are post-quantum:

- **Receive:** [ERC-8441](https://eips.ethereum.org/EIPS/eip-8441) `schemeId` 3, hybrid ML-KEM-768 and secp256k1,
  through [`erc8441-ts`](https://github.com/siriusthemaster/erc8441-ts) 0.2.0. The announcement uses the canonical
  ERC-5564 announcer, which has code on BSC testnet.
- **Spend:** the stealth address is not an EOA. It is the CREATE2 address of a minimal proxy (clone) of
  `PQStealthAccount`. The clone carries `algorithm || keccak256(pqPublicKey)` as immutable args, so its address
  commits to the recipient's post-quantum signing key. Funds move only with an ML-DSA-65 signature checked by
  precompile `0x71`, or an SLH-DSA-SHA2-128s signature checked by precompile `0x72` (BEP-736, active on BSC
  testnet from 2026-12-21 06:30 UTC).

Anyone, a relayer included, can deploy the clone and submit a signed spend, and pays the gas. The stealth
account never needs BNB, so it is never funded from a known wallet. No ERC-4337 bundler is needed.

## Flow

1. The recipient publishes an extended meta-address: ERC-8441 meta-address (1250 bytes) `||` algorithm (1 byte)
   `||` PQ public key (1952 bytes for ML-DSA-65, 32 bytes for SLH-DSA-SHA2-128s). The PQ signing key is derived
   from a 32-byte master seed, see `pqSigningKey`.
2. The sender runs ERC-8441 `generateStealthAddress`, takes its one-time address `stealth_eoa`, and computes
   `salt = keccak256(keccak256("ephemeral-pay-bnb/hooke-pq-stealth/salt/v1") || stealth_eoa)`.
   The stealth account is `CREATE2(factory, salt, clone(implementation, algorithm || ownerKeyHash))`.
3. The sender pays the stealth account (native BNB or any BEP-20) and announces on the ERC-5564 announcer with
   `schemeId` 3, `stealthAddress` = the stealth account, `ephemeralPubKey` = `epk || ct`, `metadata` = view tag.
4. The recipient scans: recomputes the ERC-8441 payment secret, derives `stealth_eoa`, the salt and the account,
   and keeps the announcement if the account equals the announced address.
5. To spend, the recipient signs `spendDigest` with the PQ key. The digest binds the clone, chain id, nonce,
   deadline and the list of calls. Anyone submits `execute(spend, publicKey || signature)`. The clone can also be
   deployed in the same flow by the submitter through `createAccount`, which is idempotent.

## Contracts

| Contract | Role |
|---|---|
| `contracts/src/PQStealthAccount.sol` | Implementation. `execute` verifies the PQ signature through the precompile, checks nonce and deadline, then runs the signed calls. `transferNative` and `transferToken` can only be called by the clone itself. Before Hooke, a call to `0x71` or `0x72` returns empty data and `execute` reverts with `PrecompileUnavailable`. |
| `contracts/src/PQStealthFactory.sol` | Deploys the implementation and the clones (Solady "clone with immutable args" layout). `getAddress` predicts the stealth account. |

No owner, no admin, no upgrade.

## Known limitation

The recipient uses one PQ signing key for all payments. Spending reveals that public key in calldata, so spends
by the same recipient can be linked to each other, and to the extended meta-address if it is public. Payments
stay unlinkable to the recipient until they are spent. Per-payment PQ keys would need the sender to know a
one-time PQ public key without knowing its secret, which ML-DSA and SLH-DSA do not offer by key tweaking the
way secp256k1 does. Also, the bundler or relayer that submits the outer transaction signs with ECDSA, which
does not affect who can authorize the spend.

## Tests

```bash
# Go helper that verifies BEP-736 inputs with cloudflare/circl v1.6.5, the library bsc v1.8.3 uses
(cd pq/bin && go build -o pqverify .)

cd pq/offchain && npm ci && node --test pqstealth.test.mjs && cd ../..

cd contracts
FOUNDRY_PROFILE=test forge test --ffi
```

`contracts/test/PQStealth.t.sol` etches a mock of `0x71` and `0x72` that takes the exact Hooke input
`publicKey || message(32) || signature` and returns a 32-byte 1 or 0. The mock sends the input to `pqverify`.
The vectors come from `pq/offchain/vectors.mjs`: real ERC-8441 derivation, real ML-DSA-65 and SLH-DSA signatures.
Covered: off-chain CREATE2 prediction and digest match the chain, receive and spend for both algorithms, replay,
tampered signature, changed recipient, another recipient's PQ key, expiry, the pre-Hooke revert, and that only
the clone can move its funds.

Real precompiles, locally:

```bash
pq/scripts/local-hooke-node.sh /tmp/hooke-local
/tmp/hooke-local/geth_linux --datadir /tmp/hooke-local/data --networkid 97 --http --http.addr 127.0.0.1 \
  --http.port 8575 --http.api eth,net,web3,debug --maxpeers 0 --nodiscover &
cd contracts && forge build && python3 ../pq/scripts/simulate-hooke.py
```

`simulate-hooke.py` places the contracts with `eth_call` state overrides and runs the spend against the node's
own precompiles, for both algorithms.

## BSC testnet deploy (from 2026-12-21)

Use a fresh keystore that is only used on testnet. Nothing here targets mainnet, and the script refuses any
chain other than 97.

```bash
cast wallet new ~/.foundry/testnet-only        # fresh testnet-only key, fund it from the BSC testnet faucet
cd contracts
forge script script/DeployPQStealthTestnet.s.sol --rpc-url https://bsc-testnet-dataseed.bnbchain.org \
  --account <testnet-only-keystore> --broadcast
```

The factory can be deployed before activation. Spends work only after Hooke is active.
