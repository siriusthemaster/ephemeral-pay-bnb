# Gas Measurements: ephemeral Pay for BNB Chain

Author: Sirius (@siriusthemaster)

All numbers below were measured directly with Foundry (Solc 0.8.28, `FOUNDRY_PROFILE=test`) and a local BSC chain (chainId 56, Prague/Pascal hardfork) running `scripts/e2e-anvil.sh`, plus live BSC mainnet fork tests against real BEP20 USDT and FDUSD.

## 1. Contract deployment (BNB Chain, chainId 56)

Measured from `DeployBnb.s.sol` broadcast receipts:

| Contract | Bytecode size | Measured gas used | Script gas limit | Cost at 0.1 gwei | Cost at 1 gwei | Cost at 3 gwei |
|---|---:|---:|---:|---:|---:|---:|
| `StealthClaim` (`MAX_FEE_BPS = 500`) | 4,785 bytes | 988,836 | 1,285,486 | 0.000099 BNB | 0.000989 BNB | 0.002967 BNB |
| `StealthClaimDelegate` | 629 bytes | 230,303 | 299,393 | 0.000023 BNB | 0.000230 BNB | 0.000691 BNB |
| **Total deployment (2 txs)** | **5,414 bytes** | **1,219,139** | **1,584,879** | **0.000122 BNB** | **0.001219 BNB** | **0.003657 BNB** |

## 2. Gasless claim execution (`StealthClaim.claim`)

| Scenario | Token / path | Measured gas | Cost at 0.1 gwei | Cost at 1 gwei | Notes |
|---|---|---:|---:|---:|---|
| Full EIP-7702 (type 4) E2E tx (`scripts/e2e-anvil.sh`) | Plain ERC-20, 0 BNB at stealth | **136,487** | 0.000014 BNB | 0.000136 BNB | Includes EIP-7702 authorization list + `claim()` + recipient & relayer transfers |
| BSC mainnet fork: `claim()` | Real BEP20 USDT (`0x55d398...7955`) | **123,373** | 0.000012 BNB | 0.000123 BNB | Measured via `StealthClaimForkTest.test_fork_usdt` |
| BSC mainnet fork: `claim()` | Real BEP20 FDUSD (`0xc5f0f7...e80`) | **140,484** | 0.000014 BNB | 0.000140 BNB | Measured via `StealthClaimForkTest.test_fork_fdusd` |
| Unit + fuzz suite (275 calls, 512 fuzz runs) | Permit + Delegate paths | min 32,050 / median 118,632 / max 163,171 | - | - | `StealthClaimTest` |

## 3. Reproducing these numbers

```bash
# Unit + fuzz tests with gas report
cd contracts
FOUNDRY_PROFILE=test forge test --no-match-contract Fork --gas-report

# Live BSC mainnet fork tests (real BEP20 USDT and FDUSD)
BSC_RPC_URL="https://bsc-dataseed.binance.org" FOUNDRY_PROFILE=test forge test --match-contract Fork --gas-report

# End-to-end EIP-7702 type-4 rehearsal on local chainId 56
cd ..
bash scripts/e2e-anvil.sh
```
