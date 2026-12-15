#!/usr/bin/env bash
set -euo pipefail
: "${BSC_RPC_URL:?set BSC_RPC_URL}"
: "${DEPLOYER_ADDRESS:?set DEPLOYER_ADDRESS}"
CHAIN=$(cast chain-id --rpc-url "$BSC_RPC_URL")
[ "$CHAIN" = "56" ] || { echo "RPC is not BNB Chain mainnet (chain id $CHAIN)"; exit 1; }
echo "deployer:      $DEPLOYER_ADDRESS"
echo "BNB balance:   $(cast balance "$DEPLOYER_ADDRESS" --ether --rpc-url "$BSC_RPC_URL")"
echo "nonce:         $(cast nonce "$DEPLOYER_ADDRESS" --rpc-url "$BSC_RPC_URL")"
GP=$(cast gas-price --rpc-url "$BSC_RPC_URL")
echo "gas price:     $GP wei"
OUT_FILE=deployments/bnb-dryrun.json forge script script/DeployBnb.s.sol:DeployBnb --rpc-url "$BSC_RPC_URL" --sender "$DEPLOYER_ADDRESS"
python3 - <<'PY'
import json, os
d = json.load(open('broadcast/DeployBnb.s.sol/56/dry-run/run-latest.json'))
limits = [int(t['transaction'].get('gas', '0x0'), 16) for t in d['transactions']]
gp = int(os.popen('cast gas-price --rpc-url ' + os.environ['BSC_RPC_URL']).read().split()[0])
tot = sum(limits)
print("transactions:", len(limits), "gas limits sum:", tot)
for label, g in (("now", gp), ("1 gwei", 10**9), ("5 gwei", 5 * 10**9)):
    print("  at %-7s worst case %.6f BNB" % (label, tot * g / 1e18))
PY
echo "Dry run finished. Nothing was sent."
