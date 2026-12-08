// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {StockFeed} from "../src/StockFeed.sol";
import {StockToken} from "../src/StockToken.sol";

/// @notice Deploys one ERC-20 and one 8-decimal feed per row in universe.json.
contract DeployStocks is Script {
    uint256 internal constant SUPPLY = 1_000_000 ether;

    function run() external {
        string memory raw = vm.readFile("universe.json");
        string[] memory symbols = vm.parseJsonStringArray(raw, ".symbols");
        uint256[] memory prices = vm.parseJsonUintArray(raw, ".priceUsd");
        require(symbols.length == 100 && prices.length == 100, "universe length");

        address[] memory tokens = new address[](100);
        address[] memory feeds = new address[](100);
        int256[] memory anchors = new int256[](100);

        vm.startBroadcast();
        for (uint256 i = 0; i < 100; ++i) {
            int256 answer = int256(prices[i]) * 1e8;
            tokens[i] = address(new StockToken(string.concat(symbols[i], " Stock"), symbols[i], SUPPLY));
            feeds[i] = address(new StockFeed(string.concat(symbols[i], " / USD"), answer));
            anchors[i] = answer;
        }
        vm.stopBroadcast();

        string memory out = "{\"holder\":\"0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266\",\"stocks\":[";
        for (uint256 i = 0; i < 100; ++i) {
            if (i != 0) out = string.concat(out, ",");
            out = string.concat(
                out,
                "{\"symbol\":\"",
                symbols[i],
                "\",\"token\":\"",
                vm.toString(tokens[i]),
                "\",\"feed\":\"",
                vm.toString(feeds[i]),
                "\",\"anchor\":\"",
                vm.toString(anchors[i]),
                "\"}"
            );
        }
        out = string.concat(out, "]}");
        vm.writeFile("deployed.json", out);
    }
}
