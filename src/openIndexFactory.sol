// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {OpenIndexLib} from "./openIndexLib.sol";
import {IndexManagerNFT} from "./nft/IndexManagerNFT.sol";
import {FundConfig, OpenIndex} from "./types.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {Constants} from "../lib/v4-core/test/utils/Constants.sol";
import {IOpenIndexHook} from "./interfaces.sol";

contract OpenIndexFactory {
    IPoolManager public immutable poolManager;
    IB20Factory public immutable b20Factory;
    IndexManagerNFT public immutable managerNFT;
    uint256 public nextIndexId;
    mapping(uint256 => address) public indexTokens;
    IOpenIndexHook public immutable hook;
    address public immutable auctioneer;

    constructor(
        address IndexOracle,
        IPoolManager _poolManager,
        IB20Factory _b20Factory,
        IOpenIndexHook _hook,
        address ManagementNFTAddress,
        address DutchCoWAuctioneer
    ) {
        poolManager = _poolManager;
        b20Factory = _b20Factory;
        managerNFT = IndexManagerNFT(ManagementNFTAddress);
        hook = _hook;
        auctioneer = DutchCoWAuctioneer;
    }

    function checkConfig(bytes calldata data) external view returns (bool) {
        FundConfig memory config = abi.decode(data, (FundConfig));
        return OpenIndexLib.checkConfig(config);
    }

    // createIndex validates config and checks oracle (see openIndexLib), makes the b20 fund token, mints managment nft, and deploys the vault for the fund 
    // The protocol enforces one managment token standard to ensure clear managment delegation
    // Custom management responsibility structures (Multisigs, Treasuries, etc..) should delegate NFT ownership to a custom wrapper 

    function createIndex(FundConfig calldata _config) external returns (OpenIndex memory index) {
        FundConfig memory config = _config;
        OpenIndexLib.checkConfig(config);

        uint256 indexId = nextIndexId++;
        managerNFT.mintManager(msg.sender, indexId, config.fundName);
        address token = OpenIndexLib.createFund(
            config, indexId, address(hook), address(poolManager), managerNFT, auctioneer, b20Factory
        );
        indexTokens[indexId] = token;

        index = OpenIndex({token: token, indexId: indexId});
        poolManager.initialize(OpenIndexLib.computeKey(config, token, IHooks(address(hook))), Constants.SQRT_PRICE_1_1);
    }
}
