// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {OpenIndexFactory} from "../src/openIndexFactory.sol";
import {Constituent, FundConfig} from "../src/types.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

contract ValidationTest is Test {
    OpenIndexFactory internal factory;

    address internal constant TOKEN_A = address(0x1001);
    address internal constant TOKEN_B = address(0x1002);
    address internal constant TOKEN_C = address(0x1003);
    address internal constant ORACLE_A = address(0x2001);
    address internal constant ORACLE_B = address(0x2002);
    address internal constant ORACLE_C = address(0x2003);
    address internal constant RESERVE_TOKEN = address(0x3001);
    address internal constant RESERVE_ORACLE = address(0x3002);
    address internal constant ROUTER = address(0x3003);

    function setUp() public {
        factory = new OpenIndexFactory(IPoolManager(address(0)), IB20Factory(address(0)));
    }

    function testValidConfig() public view {
        FundConfig memory config = _validConfig();

        assertTrue(factory.checkConfig(abi.encode(config)));
    }

    function testRevertsForTooFewConstituents() public {
        FundConfig memory config = _validConfig();
        config.constituents = new Constituent[](2);
        config.constituents[0] = _constituent(TOKEN_A, ORACLE_A, 4_500);
        config.constituents[1] = _constituent(TOKEN_B, ORACLE_B, 4_500);

        vm.expectRevert("tooFewAssets");
        factory.checkConfig(abi.encode(config));
    }

    function testRevertsForInvalidConstituent() public {
        FundConfig memory config = _validConfig();
        config.constituents[1].token = address(0);

        vm.expectRevert("InvalidIndexAsset");
        factory.checkConfig(abi.encode(config));
    }

    function testRevertsForInvalidWeights() public {
        FundConfig memory config = _validConfig();
        config.constituents[0].targetWeight = 3_001;

        vm.expectRevert("InvalidWeights");
        factory.checkConfig(abi.encode(config));
    }

    function testRevertsForInvalidReserveRatio() public {
        FundConfig memory config = _validConfig();
        config.reserveRatioBps = 0;
        config.constituents[0].targetWeight = 3_333;
        config.constituents[1].targetWeight = 3_333;
        config.constituents[2].targetWeight = 3_334;

        vm.expectRevert("invalidReserveRatio");
        factory.checkConfig(abi.encode(config));
    }

    function testRevertsForInvalidIndexName() public {
        FundConfig memory config = _validConfig();
        config.indexName = "";

        vm.expectRevert("invalidIndexName");
        factory.checkConfig(abi.encode(config));
    }

    function _validConfig() internal pure returns (FundConfig memory config) {
        config.registered = true;
        config.constituents = new Constituent[](3);
        config.constituents[0] = _constituent(TOKEN_A, ORACLE_A, 3_000);
        config.constituents[1] = _constituent(TOKEN_B, ORACLE_B, 3_000);
        config.constituents[2] = _constituent(TOKEN_C, ORACLE_C, 3_000);
        config.maxDeviation = 10;
        config.reserveRatioBps = 1_000;
        config.reserveToken = RESERVE_TOKEN;
        config.reserveOracle = RESERVE_ORACLE;
        config.routeProvider = ROUTER;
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
