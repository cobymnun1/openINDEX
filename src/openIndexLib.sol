// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Constituent, FundConfig} from "./types.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";

library OpenIndexLib {
    // Shared structs, errors, and helper functions can be added here.

    function checkConstituents(Constituent memory c) internal pure {
        require(
            bytes(c.name).length != 0 && c.token != address(0) && c.oracle != address(0) && c.targetWeightBps > 0
                && c.targetWeightBps < 10_000,
            "InvalidIndexAsset"
        );
    }

    function checkSettings(FundConfig memory c) internal pure {
        require(c.constituents.length >= 3, "tooFewAssets");

        require(c.reserveRatioBps >= 1_000 && c.reserveRatioBps < 10_000, "invalidReserveRatio");

        require(bytes(c.indexName).length > 0 && bytes(c.indexName).length < 64, "invalidIndexName");

        require(bytes(c.indexSymbol).length >= 3 && bytes(c.indexSymbol).length <= 4, "invalidIndexSymbol");
        require(c.maxDeviationBps > 0 && c.maxDeviationBps < 10_000, "invalidMaxDeviation");
        require(c.reserveToken != address(0), "invalidReserveToken");
        require(c.reserveOracle != address(0), "invalidReserveOracle");
        require(c.routeProvider != address(0), "invalidRouter");
        require(c.tickSpacing == 60, "customSpacingNA");
        require(c.fee == 0, "feeNA");
    }

    function checkConfig(FundConfig memory Config) internal pure returns (bool) {
        uint256 totalWeight;

        for (uint256 i = 0; i < Config.constituents.length; ++i) {
            checkConstituents(Config.constituents[i]);
            totalWeight += Config.constituents[i].targetWeightBps;
        }

        require(totalWeight == 10_000 - Config.reserveRatioBps, "InvalidWeights");

        checkSettings(Config);
        return true;
    }

    function createToken(FundConfig memory config, uint256 indexId, address hook, IB20Factory b20Factory)
        internal
        returns (address token)
    {
        bytes32 salt = keccak256(abi.encode(config.indexName, config.indexSymbol, indexId));

        bytes memory params = abi.encode(
            IB20Factory.B20AssetCreateParams({
                version: 1,
                name: config.indexName,
                symbol: config.indexSymbol,
                initialAdmin: address(b20Factory),
                decimals: 18
            })
        );

        bytes32 mintRole = keccak256("MINT_ROLE");
        bytes32 burnRole = keccak256("BURN_ROLE");
        bytes32 pauseRole = keccak256("PAUSE_ROLE");
        bytes32 unpauseRole = keccak256("UNPAUSE_ROLE");

        bytes[] memory initCalls = new bytes[](5);

        initCalls[0] = abi.encodeWithSignature("grantRole(bytes32,address)", mintRole, hook);

        initCalls[1] = abi.encodeWithSignature("grantRole(bytes32,address)", burnRole, hook);

        initCalls[2] = abi.encodeWithSignature("grantRole(bytes32,address)", pauseRole, hook);

        initCalls[3] = abi.encodeWithSignature("grantRole(bytes32,address)", unpauseRole, hook);

        initCalls[4] = abi.encodeWithSignature("renounceLastAdmin()");

        token = b20Factory.createB20(IB20Factory.B20Variant.ASSET, salt, params, initCalls);
    }

    function computeKey(FundConfig memory config, address indexToken, IHooks hook)
        internal
        pure
        returns (PoolKey memory poolKey)
    {
        Currency reserve = Currency.wrap(config.reserveToken);
        Currency index = Currency.wrap(indexToken);
        (Currency currency0, Currency currency1) =
            reserve < index ? (reserve, index) : (index, reserve);

        poolKey = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: config.fee,
            tickSpacing: config.tickSpacing,
            hooks: hook
        });
    }    
}
