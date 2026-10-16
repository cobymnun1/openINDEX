// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {OpenIndexFactory} from "../src/openIndexFactory.sol";
import {Constituent, FundConfig, OpenIndex} from "../src/types.sol";

contract MockB20Factory {
    address internal constant CREATED_TOKEN = address(0xB20);
    uint256 public createCalls;
    uint256 public lastInitCallCount;
    bytes public lastParams;
    bytes[] public lastInitCalls;

    function createB20(IB20Factory.B20Variant, bytes32, bytes calldata params, bytes[] calldata initCalls)
        external
        returns (address token)
    {
        createCalls++;
        lastInitCallCount = initCalls.length;
        lastParams = params;

        for (uint256 i = 0; i < initCalls.length; ++i) {
            lastInitCalls.push(initCalls[i]);
        }

        return CREATED_TOKEN;
    }
}

contract FactoryCreateTest is Test {
    address internal constant POOL_MANAGER = address(0x4001);
    MockB20Factory internal b20Factory;
    OpenIndexFactory internal factory;

    function setUp() public {
        b20Factory = new MockB20Factory();
        factory = new OpenIndexFactory(IPoolManager(POOL_MANAGER), IB20Factory(address(b20Factory)));
    }

    function testCreateIndexReturnsAndRecordsToken() public {
        OpenIndex memory created = factory.createIndex(_validConfig());

        assertEq(created.indexId, 0);
        assertEq(created.token, address(0xB20));
        assertEq(factory.indexTokens(0), address(0xB20));
        assertEq(b20Factory.createCalls(), 1);
        assertEq(b20Factory.lastInitCallCount(), 5);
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
