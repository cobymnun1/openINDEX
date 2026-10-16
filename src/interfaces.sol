// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {FundConfig} from "./types.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";

interface IB20FactoryMin {
    enum B20Variant {
        ASSET,
        STABLECOIN
    }

    function createB20(B20Variant variant, bytes32 salt, bytes calldata params, bytes[] calldata initCalls)
        external
        payable
        returns (address token);
}

interface IIndexPricing {
    function getBookWithPrices()
        external
        view
        returns (address[] memory, uint256[] memory, uint256[] memory);
}

interface IIndexToken {
    function mint(address to, uint256 amount) external;
    function burn(uint256 amount) external;
    function totalSupply() external view returns (uint256);
    function name() external view returns (string memory);
    function symbol() external view returns (string memory);
}

interface IOpenIndexHook is IHooks {
    function loadConfig(FundConfig calldata config, PoolKey calldata key, uint256 nftId)
        external
        returns (bytes32 configHash);
}
