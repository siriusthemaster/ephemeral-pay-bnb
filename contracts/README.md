# contracts

Gasless claim for one-time stealth addresses on BNB Chain. See the main README for the idea.

- `src/StealthClaim.sol`: signed claim, relayer pays gas, no owner, no upgrade, no oracle
- `src/StealthClaimDelegate.sol`: EIP-7702 delegation target, only callable by StealthClaim
- `script/DeployBnb.s.sol`: deploy both to BNB Chain mainnet (chainId 56), two transactions, signer from a foundry keystore
- `scripts/10-dry-run.sh`: simulation against live BNB Chain state, sends nothing
- `scripts/40-post-deploy-check.sh`: read-only checks after deployment

Tests: `FOUNDRY_PROFILE=test forge test`. Fork tests need `BSC_RPC_URL`.

New code, no independent security review.
