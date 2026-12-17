#!/usr/bin/env bash
# Local BSC node with the Hooke precompiles active, from the official bsc v1.8.3 binary.
# Usage: pq/scripts/local-hooke-node.sh [workdir]   (RPC on http://127.0.0.1:8575, chainId 97)
# Needs: curl, python3, foundry cast (only to make a throwaway validator key).
# The node mines only when --miner.delayleftover 0 is set; this repo uses the node for eth_call with
# state overrides (pq/scripts/simulate-hooke.py), which needs no mined block.
set -euo pipefail
WORK="${1:-/tmp/hooke-local}"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$WORK" && cd "$WORK"
if [ ! -x geth_linux ]; then
  curl -sL -o geth_linux https://github.com/bnb-chain/bsc/releases/download/v1.8.3/geth_linux
  echo "d00197e25c924fe4f5a472e36b4e903d98c9fc427624f248de66c683abbd6195  geth_linux" | sha256sum -c -
  chmod +x geth_linux
fi
[ -d bsc-src ] || git clone -q --depth 1 --branch v1.8.3 https://github.com/bnb-chain/bsc.git bsc-src
./geth_linux dumpgenesis --chapel > chapel.json 2>/dev/null
[ -f validator.json ] || cast wallet new --json > validator.json
python3 - <<'PY'
import json
g = json.load(open('chapel.json'))
d = json.load(open('validator.json'))['data']
d = d[0] if isinstance(d, list) else d
v = d['address'][2:].lower()
# epoch block extra: 32 vanity | 1 count | count * (20 address + 48 BLS key) | 1 turnLength | 65 seal
g['extraData'] = '0x' + (bytes(32) + bytes([1]) + bytes.fromhex(v) + bytes(48) + bytes([1]) + bytes(65)).hex()
c = g['config']
for k in list(c):
    if (k.endswith('Block') or k.endswith('Time')) and isinstance(c[k], int):
        c[k] = 0
c['jennerTime'] = 1
c['hookeTime'] = 2
g['timestamp'] = '0x2'
g['gasLimit'] = hex(140_000_000)
g['alloc'][v] = {'balance': hex(10**24)}
# PaymentLane (0x2007) is deployed by the Jenner upgrade, so a fresh genesis must carry it.
code = open('bsc-src/core/systemcontracts/jenner/chapel/PaymentLaneContract').read().strip()
g['alloc']['0000000000000000000000000000000000002007'] = {'code': code if code.startswith('0x') else '0x' + code, 'balance': '0x0'}
json.dump(g, open('genesis.json', 'w'), indent=1)
print('validator', d['address'])
PY
rm -rf data
./geth_linux init --datadir data genesis.json >/dev/null 2>&1
echo "genesis ready in $WORK. Start the node with:"
echo "  $WORK/geth_linux --datadir $WORK/data --networkid 97 --http --http.addr 127.0.0.1 --http.port 8575 --http.api eth,net,web3,debug --maxpeers 0 --nodiscover"
