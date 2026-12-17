#!/usr/bin/env python3
"""Simulate a post-quantum stealth spend on the real Hooke precompiles of a local bsc-geth v1.8.3 node.

The local node in this setup does not mine blocks, so nothing is deployed. Instead the factory and
implementation runtime code, a clone, and a token balance are placed with eth_call state overrides,
and execute() runs against the node's own precompiles 0x71 and 0x72.

Run from contracts/ after `forge build`:
  python3 ../pq/scripts/simulate-hooke.py [rpc_url]   (default http://127.0.0.1:8575)
"""
import json
import os
import subprocess
import sys
import urllib.request

RPC = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8575"
HERE = os.path.dirname(os.path.abspath(__file__))
OFFCHAIN = os.path.join(HERE, "..", "offchain")

# Runtime of a tiny helper whose deploy(bytes) CREATEs the given creation code and returns the address.
HELPER_RUNTIME = "0x608060405234801561000f575f5ffd5b5060043610610028575f3560e01c80627743601461002c575b5f5ffd5b6100466004803603810190610041919061011e565b61005c565b60405161005391906101a8565b60405180910390f35b5f5f83838080601f0160208091040260200160405190810160405280939291908181526020018383808284375f81840152601f19601f8201169050808301925050505050505090508051602082015ff091505092915050565b5f5ffd5b5f5ffd5b5f5ffd5b5f5ffd5b5f5ffd5b5f5f83601f8401126100de576100dd6100bd565b5b8235905067ffffffffffffffff8111156100fb576100fa6100c1565b5b602083019150836001820283011115610117576101166100c5565b5b9250929050565b5f5f60208385031215610134576101336100b5565b5b5f83013567ffffffffffffffff811115610151576101506100b9565b5b61015d858286016100c9565b92509250509250929050565b5f73ffffffffffffffffffffffffffffffffffffffff82169050919050565b5f61019282610169565b9050919050565b6101a281610188565b82525050565b5f6020820190506101bb5f830184610199565b9291505056fea2646970667358221220d70a1c16fcc88be937c6c74504e1b1128158208a04376844c022cff0073bb18164736f6c634300081c0033"

FROM = "0x000000000000000000000000000000000000a11c"
HELPER = "0x00000000000000000000000000000000deadbeef"
TOKEN = "0x00000000000000000000000000000000000070ce"
RECIPIENT = "0x000000000000000000000000000000000000beef"
RELAYER = "0x00000000000000000000000000000000000000b0"


def rpc(method, params):
    req = urllib.request.Request(
        RPC,
        data=json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode(),
        headers={"content-type": "application/json"},
    )
    return json.load(urllib.request.urlopen(req, timeout=60))


def artifact(path):
    with open(path) as f:
        return json.load(f)


def calldata(sig, args=None):
    return subprocess.check_output(["cast", "calldata", sig] + list(args or []), text=True).strip()


def deployed_address(creation):
    data = calldata("deploy(bytes)", [creation])
    r = rpc("eth_call", [{"from": FROM, "to": HELPER, "data": data, "gas": "0x5000000"}, "latest", {HELPER: {"code": HELPER_RUNTIME}}])
    if "error" in r:
        raise SystemExit(r["error"])
    return "0x" + r["result"][-40:]


def runtime_of(creation):
    r = rpc("eth_call", [{"from": FROM, "data": creation, "gas": "0x5000000"}, "latest"])
    if "error" in r:
        raise SystemExit(r["error"])
    return r["result"]


def clone_runtime(implementation, algorithm, owner_key_hash):
    args = bytes([algorithm]) + bytes.fromhex(owner_key_hash[2:])
    return "0x" + (
        bytes.fromhex("363d3d373d3d3d363d73")
        + bytes.fromhex(implementation[2:])
        + bytes.fromhex("5af43d82803e903d91602b57fd5bf3")
        + args
    ).hex()


def main():
    factory_creation = artifact("out/PQStealthFactory.sol/PQStealthFactory.json")["bytecode"]["object"]
    impl_creation = artifact("out/PQStealthAccount.sol/PQStealthAccount.json")["bytecode"]["object"]
    token_runtime = artifact("out/Mocks.sol/PlainToken.json")["deployedBytecode"]["object"]

    factory = deployed_address(factory_creation).lower()
    factory_runtime = runtime_of(factory_creation)
    impl_runtime = runtime_of(impl_creation)
    r = rpc("eth_call", [{"to": factory, "data": calldata("implementation()")}, "latest", {factory: {"code": factory_runtime}}])
    implementation = "0x" + r["result"][-40:]
    base = {factory: {"code": factory_runtime}, implementation: {"code": impl_runtime}}
    print(f"factory {factory}  implementation {implementation}")

    timestamp = int(rpc("eth_getBlockByNumber", ["latest", False])["result"]["timestamp"], 16)
    chain_id = int(rpc("eth_chainId", [])["result"], 16)
    subprocess.run(
        ["node", os.path.join(OFFCHAIN, "vectors.mjs"), factory, implementation, str(chain_id), str(timestamp), TOKEN],
        check=True, stdout=subprocess.DEVNULL,
    )
    with open(os.path.join(OFFCHAIN, "vectors.json")) as f:
        vectors = json.load(f)

    failures = 0
    for name in ["mldsa", "slhdsa"]:
        v = vectors[name]
        predicted = "0x" + rpc(
            "eth_call",
            [{"to": factory, "data": calldata("getAddress(uint8,bytes32,bytes32)", [str(v["algorithm"]), v["ownerKeyHash"], v["salt"]])}, "latest", base],
        )["result"][-40:]
        predicted_ok = predicted.lower() == v["account"].lower()

        slot = subprocess.check_output(["cast", "index", "address", predicted, "0"], text=True).strip()
        overrides = dict(base)
        overrides[predicted] = {"code": clone_runtime(implementation, v["algorithm"], v["ownerKeyHash"]), "balance": hex(10**18)}
        overrides[TOKEN] = {"code": token_runtime, "stateDiff": {slot: "0x" + (100 * 10**18).to_bytes(32, "big").hex()}}

        transfer_token = subprocess.check_output(
            ["cast", "calldata", "transferToken(address,address,uint256)", TOKEN, RECIPIENT, str(100 * 10**18)], text=True).strip()
        transfer_native = subprocess.check_output(
            ["cast", "calldata", "transferNative(address,uint256)", RECIPIENT, str(10**18)], text=True).strip()
        spend = f"([({predicted},0,{transfer_token}),({predicted},0,{transfer_native})],0,{timestamp + 3600})"
        digest = rpc("eth_call", [{"to": predicted, "data": calldata("spendDigest(((address,uint256,bytes)[],uint256,uint64))", [spend])}, "latest", overrides]).get("result")
        digest_ok = digest == v["digest"]

        execute = calldata("execute(((address,uint256,bytes)[],uint256,uint64),bytes)", [spend, v["signature"]])
        call = {"from": RELAYER, "to": predicted, "data": execute, "gas": "0x1000000"}
        executed = rpc("eth_call", [call, "latest", overrides])
        execute_ok = "result" in executed
        estimate = rpc("eth_estimateGas", [call, "latest", overrides])
        gas = int(estimate["result"], 16) if "result" in estimate else estimate.get("error")

        bad_sig = v["signature"][:-2] + ("00" if v["signature"][-2:] != "00" else "01")
        bad = dict(call)
        bad["data"] = calldata("execute(((address,uint256,bytes)[],uint256,uint64),bytes)", [spend, bad_sig])
        tampered = rpc("eth_call", [bad, "latest", overrides])
        tampered_rejected = tampered.get("error", {}).get("data", "")[:10] == "0x5cd5d233"

        trace = rpc("debug_traceCall", [call, "latest", {"tracer": "callTracer", "stateOverrides": overrides}])
        precompile = "0x71" if v["algorithm"] == 0 else "0x72"
        hits = []

        def walk(c):
            hits.append(c)
            for s in c.get("calls", []) or []:
                walk(s)

        if "result" in trace:
            walk(trace["result"])
        precompile_called = any((h.get("to") or "").endswith(precompile[2:].rjust(40, "0")) and h.get("type") == "STATICCALL" for h in hits)
        token_moved = any((h.get("to") or "").lower() == TOKEN and (h.get("input") or "").startswith("0xa9059cbb") and not h.get("error") for h in hits)
        native_moved = any((h.get("to") or "").lower() == RECIPIENT and int(h.get("value") or "0x0", 16) == 10**18 and not h.get("error") for h in hits)

        ok = predicted_ok and digest_ok and execute_ok and tampered_rejected and precompile_called and token_moved and native_moved
        failures += 0 if ok else 1
        print(
            f"{name}: {'OK' if ok else 'FAIL'} account {predicted} predicted={predicted_ok} digest={digest_ok} "
            f"execute={execute_ok} precompile{precompile}={precompile_called} token={token_moved} native={native_moved} "
            f"tamperedRejected={tampered_rejected} estimateGas={gas}"
        )
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
