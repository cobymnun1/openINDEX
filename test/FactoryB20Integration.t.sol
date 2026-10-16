// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IB20} from "base-std/interfaces/IB20.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {OpenIndexFactory} from "../src/openIndexFactory.sol";
import {Constituent, FundConfig, OpenIndex} from "../src/types.sol";

contract FactoryB20IntegrationTest is Test {
    address internal constant B20_FACTORY = 0xB20f000000000000000000000000000000000000;
    address internal constant POOL_MANAGER = 0x0000000000000000000000000000000000004001;

    OpenIndexFactory internal factory;

    function setUp() public {
        factory = new OpenIndexFactory(IPoolManager(POOL_MANAGER), IB20Factory(B20_FACTORY));
    }

    function testCreateIndexCreatesB20AndReturnsInfo() public {
        OpenIndex memory created = factory.createIndex(_validConfig());

        assertEq(created.indexId, 0);
        assertTrue(created.token != address(0));
        assertEq(factory.indexTokens(created.indexId), created.token);
        assertEq(IB20(created.token).name(), "Open Index");
        assertEq(IB20(created.token).symbol(), "OPI");
        assertEq(IB20(created.token).decimals(), 18);
        assertTrue(IB20(created.token).hasRole(IB20(created.token).MINT_ROLE(), POOL_MANAGER));
        assertTrue(IB20(created.token).hasRole(IB20(created.token).BURN_ROLE(), POOL_MANAGER));
        assertTrue(IB20(created.token).hasRole(IB20(created.token).PAUSE_ROLE(), POOL_MANAGER));
        assertTrue(IB20(created.token).hasRole(IB20(created.token).UNPAUSE_ROLE(), POOL_MANAGER));
        assertFalse(IB20(created.token).hasRole(IB20(created.token).DEFAULT_ADMIN_ROLE(), B20_FACTORY));
    }

    function _validConfig() internal pure returns (FundConfig memory config) {
        config.registered = true;
        config.constituents = new Constituent[](3);
        config.constituents[0] = _constituent(address(0x1001), address(0x2001), 3_000);
        config.constituents[1] = _constituent(address(0x1002), address(0x2002), 3_000);
        config.constituents[2] = _constituent(address(0x1003), address(0x2003), 3_000);
        config.maxDeviation = 10;
        config.reserveRatioBps = 1_000;
        config.reserveToken = address(0x3001);
        config.reserveOracle = address(0x3002);
        config.routeProvider = address(0x3003);
        config.indexName = "Open Index";
        config.indexSymbol = "OPI";
    }

    function _constituent(address token, address oracle, uint256 targetWeight)
        internal
        pure
        returns (Constituent memory constituent)
    {
        constituent.name = "Asset";
        constituent.symbol = "AST";
        constituent.token = token;
        constituent.oracle = oracle;
        constituent.targetWeight = targetWeight;
    }
}
