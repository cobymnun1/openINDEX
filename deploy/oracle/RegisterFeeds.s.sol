// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {IndexOracle} from "../../src/oracles/IndexOracle.sol";

/// @notice Registers deploy/oracle/base-feeds.csv on the index-0 oracle.
///         Does not deploy a new oracle. Skips a token that already has a feed.
contract RegisterFeeds is Script {
    IndexOracle internal constant ORACLE = IndexOracle(0x34379042e32b55fBCA6a9502560148f8cA62d59d);

    function run() external {
        string memory file = vm.readFile("deploy/oracle/base-feeds.csv");
        string[] memory lines = vm.split(file, "\n");
        uint256 registered;

        vm.startBroadcast();
        for (uint256 i; i < lines.length; ++i) {
            if (bytes(lines[i]).length == 0) continue;
            string[] memory col = vm.split(lines[i], ",");
            if (keccak256(bytes(col[0])) != keccak256("8453")) continue;
            address token = vm.parseAddress(col[2]);
            address feed = vm.parseAddress(col[3]);
            address oracle = vm.parseAddress(col[5]);
            require(oracle == address(ORACLE), "oracle");
            require(vm.parseUint(col[6]) == 0, "route");
            (, address source,) = ORACLE.tokensPriced(token);
            if (source != address(0)) {
                console.log("skip", col[1]);
                continue;
            }
            ORACLE._trackToken(
                token,
                IndexOracle.Route.CHAINLINK,
                feed,
                IndexOracle.RouteProperties({minUpdatedAt: vm.parseUint(col[7]), tokenDecimals: 0})
            );
            console.log("registered", col[1]);
            registered++;
        }
        vm.stopBroadcast();
        console.log("count", registered);
    }
}
