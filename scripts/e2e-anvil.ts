// End to end rehearsal on a local anvil (chain id 56, prague): a real type 4 transaction, a relayer pays the gas,
// the one-time address holds no native coin. Uses a throwaway local test key only. Run through scripts/e2e-anvil.sh.
import { createPublicClient, createWalletClient, defineChain, http, parseAbi, type Address, type Hex } from "viem";
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
import { encodeDelegateClaim, signClaim, type Claim } from "../src/claim.js";

const rpc = process.env.ANVIL_RPC ?? "http://127.0.0.1:8545";
const claimAddr = process.env.CLAIM as Address;
const delegateAddr = process.env.DELEGATE as Address;
const tokenAddr = process.env.TOKEN as Address;
const chain = defineChain({ id: 56, name: "anvil56", nativeCurrency: { name: "BNB", symbol: "BNB", decimals: 18 }, rpcUrls: { default: { http: [rpc] } } });
const pub = createPublicClient({ chain, transport: http(rpc) });

// local test key, funded by the shell script with anvil_setBalance. Never use on a real chain.
const relayer = privateKeyToAccount("0x00000000000000000000000000000000000000000000000000000000000000b1" as Hex);
const relayerWallet = createWalletClient({ account: relayer, chain, transport: http(rpc) });
const stealth = privateKeyToAccount(generatePrivateKey());
const stealthWallet = createWalletClient({ account: stealth, chain, transport: http(rpc) });
const recipient = privateKeyToAccount(generatePrivateKey()).address;

const erc20 = parseAbi(["function balanceOf(address) view returns (uint256)", "function mint(address,uint256)"]);
const bal = (a: Address) => pub.readContract({ address: tokenAddr, abi: erc20, functionName: "balanceOf", args: [a] });

const mint = await relayerWallet.writeContract({ address: tokenAddr, abi: erc20, functionName: "mint", args: [stealth.address, 1000n * 10n ** 18n] });
await pub.waitForTransactionReceipt({ hash: mint });
console.log("one-time address", stealth.address, "native balance", await pub.getBalance({ address: stealth.address }), "token balance", await bal(stealth.address));

const now = BigInt((await pub.getBlock()).timestamp);
const claim: Claim = {
  stealth: stealth.address, token: tokenAddr, amount: 1000n * 10n ** 18n, recipient, maxFee: 20n * 10n ** 18n, nonce: 1n,
  notBefore: 0n, deadline: now + 3600n, exclusiveRelayer: "0x0000000000000000000000000000000000000000", exclusiveUntil: 0n,
};
const sig = await signClaim(stealth, claim, 56, claimAddr);
const authorization = await stealthWallet.signAuthorization({ contractAddress: delegateAddr });
const hash = await relayerWallet.sendTransaction({ to: claimAddr, data: encodeDelegateClaim(claim, sig, 15n * 10n ** 18n), authorizationList: [authorization] });
const rc = await pub.waitForTransactionReceipt({ hash });
console.log("claim tx", hash, rc.status, "type", (await pub.getTransaction({ hash })).type, "gas used", rc.gasUsed);
console.log("recipient", await bal(recipient), "relayer fee", await bal(relayer.address) , "one-time address token", await bal(stealth.address), "native", await pub.getBalance({ address: stealth.address }));
if (rc.status !== "success" || (await bal(recipient)) !== 985n * 10n ** 18n) { console.error("E2E FAILED"); process.exit(1); }
console.log("E2E OK");
