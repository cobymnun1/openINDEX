// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {IndexOracle} from "../../src/oracles/IndexOracle.sol";

/// @notice Registers Base USDC on the index-0 oracle using the Chainlink USDC/USD feed.
contract RegisterUsdc is Script {
    IndexOracle internal constant ORACLE = IndexOracle(0x34379042e32b55fBCA6a9502560148f8cA62d59d);
    address internal constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address internal constant USDC_USD = 0x7e860098F58bBFC8648a4311b374B1D669a2bc6B;

    function run() external {
        (, address source,) = ORACLE.tokensPriced(USDC);
        if (source != address(0)) {
            console.log("skip USDC");
            return;
        }
        vm.startBroadcast();
        ORACLE._trackToken(
            USDC,
            IndexOracle.Route.CHAINLINK,
            USDC_USD,
            IndexOracle.RouteProperties({minUpdatedAt: 1 days, tokenDecimals: 0})
        );
        vm.stopBroadcast();
        console.log("registered USDC", USDC_USD);
    }
}
