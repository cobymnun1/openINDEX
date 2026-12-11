// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Constituent, FundConfig, OpenIndex} from "../../src/types.sol";
import {OpenIndexFactory} from "../../src/openIndexFactory.sol";
import {OpenIndexLib} from "../../src/openIndexLib.sol";
import {fundHook} from "../../src/fundHook.sol";

/// @notice StocksOnBase (STOK): the 34 registered stocks, weighted by token price times supply.
contract CreateBaseStock is Script {
    using stdJson for string;
    using PoolIdLibrary for PoolKey;

    OpenIndexFactory internal constant FACTORY = OpenIndexFactory(0x9107F0C94291b5014b4856A1D9661509A8Fb8f88);
    fundHook internal constant HOOK = fundHook(0x397cCd29dD6dDAeb1572CF1aE0a2Cd2B9819c8cc);
    address internal constant ORACLE = 0x34379042e32b55fBCA6a9502560148f8cA62d59d;
    address internal constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address internal constant AUCTIONEER = 0xE105d00b8E13Cb7f33Ea22cA2c2320f40A0E2c63;

    function run() external {
        require(FACTORY.nextIndexId() == 0, "index id already used");
        string memory json = vm.readFile("deploy/oracle/basestock.json");
        uint256 n = 34;
        Constituent[] memory assets = new Constituent[](n);
        uint256 sum;
        for (uint256 i; i < n; ++i) {
            string memory base = string.concat(".[", vm.toString(i), "]");
            uint16 weight = uint16(json.readUint(string.concat(base, ".weight")));
            string memory symbol = json.readString(string.concat(base, ".symbol"));
            assets[i] = Constituent({
                token: json.readAddress(string.concat(base, ".token")),
                targetWeightBps: weight,
                name: symbol,
                symbol: symbol
            });
            sum += weight;
        }
        require(sum == 9_000, "weights");

        FundConfig memory config = FundConfig({
            constituents: assets,
            reserveToken: USDC,
            minimumLiquidity: 1000,
            maxDeviationBps: 3000,
            reserveRatioBps: 1000,
            fee: 0,
            tickSpacing: 60,
            indexOracle: ORACLE,
            auctionOppBPS: 500,
            auctionSlippageBps: 800,
            auctionValidFor: 75,
            minConstituentDeviationBps: 500,
            registered: false,
            routeProvider: AUCTIONEER,
            fundName: "StocksOnBase",
            fundSymbol: "STOK"
        });

        vm.startBroadcast();
        OpenIndex memory index = FACTORY.createIndex(config);
        vm.stopBroadcast();

        PoolKey memory pool = OpenIndexLib.computeKey(config, index.token, IHooks(address(HOOK)));
        address vault = HOOK.fundVaults(pool.toId());
        console.log("INDEX_ID", index.indexId);
        console.log("INDEX_TOKEN", index.token);
        console.log("VAULT", vault);
    }
}
