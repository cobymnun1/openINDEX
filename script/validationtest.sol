// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {OpenIndexFactory} from "../src/openIndexFactory.sol";
import {Constituent, FundConfig} from "../src/types.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

contract ValidationTestScript is Script {
    address internal constant TOKEN_A = address(0x1001);
    address internal constant TOKEN_B = address(0x1002);
    address internal constant TOKEN_C = address(0x1003);
    address internal constant ORACLE_A = address(0x2001);
    address internal constant ORACLE_B = address(0x2002);
    address internal constant ORACLE_C = address(0x2003);

    function run() external {
        vm.startBroadcast();
        OpenIndexFactory factory = new OpenIndexFactory(IPoolManager(address(0)), IB20Factory(address(0)));
        vm.stopBroadcast();

        FundConfig memory valid = _validConfig();
        require(factory.checkConfig(abi.encode(valid)), "Valid config rejected");
        console2.log("Valid config accepted");

        FundConfig memory invalidWeights = _validConfig();
        invalidWeights.constituents[0].targetWeight = 3_001;
        _expectRevert(factory, invalidWeights, "InvalidWeights");

        FundConfig memory invalidAsset = _validConfig();
        invalidAsset.constituents[1].token = address(0);
        _expectRevert(factory, invalidAsset, "InvalidIndexAsset");

        FundConfig memory invalidName = _validConfig();
        invalidName.indexName = "";
        _expectRevert(factory, invalidName, "invalidIndexName");
    }

    function _expectRevert(OpenIndexFactory factory, FundConfig memory config, string memory expectedReason)
        internal
        pure
    {
        try factory.checkConfig(abi.encode(config)) returns (bool) {
            revert("Expected validation to revert");
        } catch Error(string memory reason) {
            require(keccak256(bytes(reason)) == keccak256(bytes(expectedReason)), "Unexpected revert reason");
            console2.log(string.concat("Rejected as expected: ", expectedReason));
        } catch {
            revert("Validation reverted without a reason string");
        }
    }

    function _validConfig() internal pure returns (FundConfig memory config) {
        config.registered = true;
        config.constituents = new Constituent[](3);
        config.constituents[0] = _constituent(TOKEN_A, ORACLE_A, 3_000);
        config.constituents[1] = _constituent(TOKEN_B, ORACLE_B, 3_000);
        config.constituents[2] = _constituent(TOKEN_C, ORACLE_C, 3_000);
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
