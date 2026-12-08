// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {OpenIndexLib} from "./openIndexLib.sol";
import {IndexManagerNFT} from "./IndexManagerNFT.sol";
import {FundConfig, OpenIndex} from "./types.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Constants} from "v4-core/test/utils/Constants.sol";
import {IOpenIndexHook} from "./interfaces.sol";

contract OpenIndexFactory {
    IPoolManager public immutable poolManager;
    IB20Factory public immutable b20Factory;
    IndexManagerNFT public immutable managerNFT;
    uint256 public nextIndexId;
    mapping(uint256 => address) public indexTokens;
    IOpenIndexHook public immutable hook;

    constructor(
        address IndexOracle,
        IPoolManager _poolManager,
        IB20Factory _b20Factory,
        IOpenIndexHook _hook,
        address ManagementNFTAddress
    ) {
        poolManager = _poolManager;
        b20Factory = _b20Factory;
        managerNFT = IndexManagerNFT(ManagementNFTAddress);
        hook = _hook;
    }

    function checkConfig(bytes calldata data) external pure returns (bool) {
        FundConfig memory config = abi.decode(data, (FundConfig));
        return OpenIndexLib.checkConfig(config);
    }

    function createIndexToken(FundConfig memory config) internal returns (address token) {
        uint256 indexId = nextIndexId++;

        token = OpenIndexLib.createToken(config, indexId, address(hook), b20Factory);

        indexTokens[indexId] = token;
    }

    function checkOracle

    function createIndex(FundConfig calldata _config) external returns (OpenIndex memory index) {
        FundConfig memory config = _config;
        OpenIndexLib.checkConfig(config);

        
        uint256 indexId = nextIndexId;
        address token = createIndexToken(config);
        // The protocol enforces one managment token standard to ensure clear managment delegation
        // Custom manamgnet responsibility strucutres (Multisigs, Treasuries, etc..) should delegate NFT ownership to a custom wrapper 
        uint256 nftId = managerNFT.mintManager(msg.sender, indexId, config.indexName);

        index = OpenIndex({token: token, indexId: indexId});

        PoolKey memory key = OpenIndexLib.computeKey(config, token, IHooks(address(hook)));
        bytes32 configHash = hook.loadConfig(config, key, nftId);

        require(
            configHash == keccak256(abi.encode(config)), "load failed" );

        poolManager.initialize(key, Constants.SQRT_PRICE_1_1);
    }
}
