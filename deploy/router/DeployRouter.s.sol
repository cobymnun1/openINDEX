// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IndexSwapRouter} from "./IndexSwapRouter.sol";

/// @notice The one shared IndexSwapRouter for the Base hook. Appends ROUTER to deploy/addresses.env after a broadcast.
contract DeployRouter is Script {
    IPoolManager internal constant POOL_MANAGER = IPoolManager(0x498581fF718922c3f8e6A244956aF099B2652b2b);
    address internal constant HOOK = 0x397cCd29dD6dDAeb1572CF1aE0a2Cd2B9819c8cc;
    string internal constant ADDRESSES = "deploy/addresses.env";

    function run() external {
        require(block.chainid == 8453, "not Base");
        require(address(POOL_MANAGER).code.length > 0, "no PoolManager");
        require(HOOK.code.length > 0, "no hook");
        require(bytes(vm.envOr("ROUTER", string(""))).length == 0, "ROUTER already in addresses.env");

        vm.startBroadcast();
        IndexSwapRouter router = new IndexSwapRouter(POOL_MANAGER, HOOK);
        vm.stopBroadcast();

        require(address(router.manager()) == address(POOL_MANAGER), "manager");
        require(router.hook() == HOOK, "hook");
        console.log("ROUTER", address(router));

        if (vm.isContext(VmSafe.ForgeContext.ScriptBroadcast)) {
            vm.writeLine(ADDRESSES, string.concat("ROUTER=", vm.toString(address(router))));
        }
    }
}
