#!/usr/bin/env bash
set -euo pipefail
: "${BSC_RPC_URL:?set BSC_RPC_URL}"
F=${1:-deployments/bnb-mainnet.json}
CLAIM=$(python3 -c "import json;print(json.load(open('$F'))['stealthClaim'])")
DELEGATE=$(python3 -c "import json;print(json.load(open('$F'))['stealthClaimDelegate'])")
[ "$(cast chain-id --rpc-url "$BSC_RPC_URL")" = "56" ] || { echo "not BNB Chain mainnet"; exit 1; }
for a in "$CLAIM" "$DELEGATE"; do
  [ "$(cast code "$a" --rpc-url "$BSC_RPC_URL")" != "0x" ] || { echo "no code at $a"; exit 1; }
done
echo "ok code at $CLAIM and $DELEGATE"
[ "$(cast call "$DELEGATE" 'claimContract()(address)' --rpc-url "$BSC_RPC_URL")" = "$(cast to-check-sum-address "$CLAIM")" ] || { echo "delegate points elsewhere"; exit 1; }
echo "ok delegate points at the claim contract"
echo "max fee bps: $(cast call "$CLAIM" 'MAX_FEE_BPS()(uint256)' --rpc-url "$BSC_RPC_URL")"
echo "domain separator: $(cast call "$CLAIM" 'DOMAIN_SEPARATOR()(bytes32)' --rpc-url "$BSC_RPC_URL")"
echo "ALL CHECKS PASSED"
