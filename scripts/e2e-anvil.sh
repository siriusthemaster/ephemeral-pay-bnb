#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../contracts"
PORT="${ANVIL_PORT:-8546}"
KEY=0x00000000000000000000000000000000000000000000000000000000000000b1
anvil --chain-id 56 --hardfork prague --port "$PORT" --silent &
ANVIL=$!
trap 'kill $ANVIL 2>/dev/null || true' EXIT
sleep 2
ADDR=$(cast wallet address --private-key $KEY)
cast rpc anvil_setBalance $ADDR 0x56BC75E2D63100000 --rpc-url "http://127.0.0.1:$PORT" >/dev/null
export ANVIL_RPC="http://127.0.0.1:$PORT"
OUT_FILE=deployments/anvil.json forge script script/DeployBnb.s.sol:DeployBnb --rpc-url "$ANVIL_RPC" --private-key $KEY --broadcast >/dev/null
export CLAIM=$(python3 -c "import json;print(json.load(open('deployments/anvil.json'))['stealthClaim'])")
export DELEGATE=$(python3 -c "import json;print(json.load(open('deployments/anvil.json'))['stealthClaimDelegate'])")
export TOKEN=$(FOUNDRY_PROFILE=test forge create test/Mocks.sol:PlainToken --rpc-url "$ANVIL_RPC" --private-key $KEY --broadcast --json | python3 -c "import json,sys;print(json.load(sys.stdin)['deployedTo'])")
BSC_RPC_URL="$ANVIL_RPC" scripts/40-post-deploy-check.sh deployments/anvil.json
cd ..
npx tsx scripts/e2e-anvil.ts
