// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {StdCheats} from "forge-std/StdCheats.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IndexSwapRouter} from "./IndexSwapRouter.sol";

/// @notice Simulation only. Run against a Base fork without --broadcast:
///         forge script deploy/router/RouterForkCheck.s.sol --fork-url $BASE_RPC_URL
contract RouterForkCheck is Script, StdCheats {
    IPoolManager internal constant POOL_MANAGER = IPoolManager(0x498581fF718922c3f8e6A244956aF099B2652b2b);
    address internal constant HOOK = 0x397cCd29dD6dDAeb1572CF1aE0a2Cd2B9819c8cc;
    address internal constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address internal constant STOK = 0xb200000000000000000000e60Ed3D3087480e67a;
    address internal constant VAULT = 0x3502dAde862A318945A40eE93796d8548b3aF324;

    function run() external {
        require(!vm.isContext(VmSafe.ForgeContext.ScriptBroadcast), "simulation only");
        IndexSwapRouter router = new IndexSwapRouter(POOL_MANAGER, HOOK);
        address user = makeAddr("user");
        uint256 amountIn = vm.envOr("CHECK_USDC", uint256(10e6));
        deal(USDC, user, amountIn);

        vm.startPrank(user);
        IERC20(USDC).approve(address(router), amountIn);

        try router.swap(STOK, USDC, amountIn, true, type(uint256).max, block.timestamp) {
            revert("minAmountOut ignored");
        } catch {}
        try router.swap(STOK, USDC, amountIn, true, 0, block.timestamp - 1) {
            revert("deadline ignored");
        } catch {}

        uint256 supplyBefore = IERC20(STOK).totalSupply();
        uint256 g = gasleft();
        uint256 bought = router.swap(STOK, USDC, amountIn, true, 1, block.timestamp);
        console.log("buy gas", g - gasleft());
        require(bought > 0 && IERC20(STOK).balanceOf(user) == bought, "buy out");
        require(IERC20(USDC).balanceOf(user) == 0, "buy in");
        console.log("supply before", supplyBefore);
        console.log("STOK out", bought);
        console.log("vault USDC after buy", IERC20(USDC).balanceOf(VAULT));

        vm.stopPrank();

        // Same block as the buy, before any auction fills.
        uint256 snap = vm.snapshotState();
        address second = makeAddr("second");
        deal(USDC, second, amountIn);
        vm.startPrank(second);
        IERC20(USDC).approve(address(router), amountIn);
        try router.swap(STOK, USDC, amountIn, true, 0, block.timestamp) returns (uint256 secondOut) {
            console.log("second buyer STOK out, same USDC in", secondOut);
        } catch (bytes memory err) {
            console.log("second buy reverted");
            console.logBytes(err);
        }
        vm.stopPrank();
        vm.revertToState(snap);

        uint256 sellIn = bought / 10;
        vm.startPrank(user);
        IERC20(STOK).approve(address(router), sellIn);
        g = gasleft();
        try router.swap(STOK, USDC, sellIn, false, 0, block.timestamp) returns (uint256 got) {
            console.log("sell gas", g - gasleft());
            require(got > 0 && IERC20(USDC).balanceOf(user) == got, "sell out");
            require(IERC20(STOK).balanceOf(user) == bought - sellIn, "sell in");
            console.log("USDC out for a tenth", got);
        } catch (bytes memory err) {
            console.log("sell reverted");
            console.logBytes(err);
        }
        vm.stopPrank();

        try router.unlockCallback("") {
            revert("callback open");
        } catch {}
        require(IERC20(USDC).balanceOf(address(router)) == 0 && IERC20(STOK).balanceOf(address(router)) == 0, "router holds funds");
        console.log("ok");
    }
}
