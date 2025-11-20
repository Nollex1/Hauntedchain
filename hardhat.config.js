require("@nomicfoundation/hardhat-toolbox");
require("dotenv").config();

module.exports = {
  solidity: "0.8.20",
  networks: {
    somnia: {
      url: "https://rpc-testnet.somnia.network", // use real Somnia RPC
      chainId: 50312,
      accounts: [process.env.DEPLOYER_PRIVATE_KEY] // put your private key in .env
    }
  }
};

