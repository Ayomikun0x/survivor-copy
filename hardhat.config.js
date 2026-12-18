require("@nomicfoundation/hardhat-ethers");
require("@fhevm/hardhat-plugin");
/** BSC testnet (chain 97) is where Zama Protocol is live for the BNB Privacy Hackathon.
 *  No keys in this repo: deploy script reads DEPLOYER_PRIVATE_KEY from env at run time. */
module.exports = {
  solidity: { version: "0.8.27", settings: { optimizer: { enabled: true, runs: 200 } } },
  networks: {
    hardhat: {},
    bscTestnet: {
      url: process.env.BSC_TESTNET_RPC || "https://data-seed-prebsc-1-s1.bnbchain.org:8545",
      chainId: 97,
      accounts: process.env.DEPLOYER_PRIVATE_KEY ? [process.env.DEPLOYER_PRIVATE_KEY] : [],
    },
  },
};
