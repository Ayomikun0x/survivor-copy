// One-command BSC testnet deploy + verify for SurvivorCopy.
// Key: ~/.config/survivor-copy/deployer.json (testnet-only, never committed).
// Keeper = deployer unless KEEPER_ADDRESS set. Writes deployment.json.
const fs = require("fs");
const os = require("os");
const path = require("path");
const { ethers } = require("ethers");

const RPC = process.env.BSC_TESTNET_RPC || "https://bsc-testnet-dataseed.bnbchain.org";

async function main() {
  const keyFile = path.join(os.homedir(), ".config/survivor-copy/deployer.json");
  const { privateKey } = JSON.parse(fs.readFileSync(keyFile, "utf8"));
  const provider = new ethers.JsonRpcProvider(RPC);
  const net = await provider.getNetwork();
  if (net.chainId !== 97n) throw new Error(`wrong chain ${net.chainId}, expected 97`);
  const wallet = new ethers.Wallet(privateKey, provider);
  const keeper = process.env.KEEPER_ADDRESS || wallet.address;
  const balance = await provider.getBalance(wallet.address);
  console.log("deployer", wallet.address, "keeper", keeper, "balance", ethers.formatEther(balance), "tBNB");
  if (balance === 0n) {
    console.log("NO_TBNB: claim free tBNB to", wallet.address, "then rerun: node scripts/deploy-testnet.js");
    process.exit(2);
  }
  const artifact = require("../artifacts/contracts/SurvivorCopy.sol/SurvivorCopy.json");
  const factory = new ethers.ContractFactory(artifact.abi, artifact.bytecode, wallet);
  const contract = await factory.deploy(keeper);
  const deployTx = contract.deploymentTransaction();
  console.log("deploy tx", deployTx.hash);
  await contract.waitForDeployment();
  const address = await contract.getAddress();
  const receipt = await provider.getTransactionReceipt(deployTx.hash);
  // Verify on-chain: code exists, keeper + constants read back.
  const code = await provider.getCode(address);
  const onchainKeeper = await contract.keeper();
  const maxSizeBps = await contract.MAX_SIZE_BPS();
  const minAliveBars = await contract.MIN_ALIVE_BARS();
  if (code === "0x" || onchainKeeper !== keeper) throw new Error("verification failed");
  const deployment = {
    network: "BSC testnet",
    chainId: 97,
    contract: address,
    deployer: wallet.address,
    keeper,
    txHash: deployTx.hash,
    blockNumber: receipt.blockNumber,
    gasUsed: receipt.gasUsed.toString(),
    deployedBytecodeBytes: (code.length - 2) / 2,
    explorer: `https://testnet.bscscan.com/address/${address}`,
    txExplorer: `https://testnet.bscscan.com/tx/${deployTx.hash}`,
    verified: { keeper: onchainKeeper, MAX_SIZE_BPS: maxSizeBps.toString(), MIN_ALIVE_BARS: minAliveBars.toString() },
    deployedAt: new Date().toISOString(),
  };
  fs.writeFileSync(path.join(__dirname, "..", "deployment.json"), JSON.stringify(deployment, null, 2) + "\n");
  console.log(JSON.stringify(deployment, null, 2));
}
main().catch((e) => { console.error(e); process.exit(1); });
