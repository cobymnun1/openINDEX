// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IndexSwapRouter} from "./IndexSwapRouter.sol";

interface IV4Quoter {
    struct QuoteExactSingleParams {
        PoolKey poolKey;
        bool zeroForOne;
        uint128 exactAmount;
        bytes hookData;
    }

    function quoteExactInputSingle(QuoteExactSingleParams memory params)
        external
        returns (uint256 amountOut, uint256 gasEstimate);
}

/// @notice Buys STOK with BUY_USDC (raw, 6 decimals) of the sender's USDC through the shared router.
///         Approves exactly that amount. Minimum out is 99% of the V4Quoter quote.
contract BuyStok is Script {
    IndexSwapRouter internal constant ROUTER = IndexSwapRouter(0x254f6790A9632C2Ad1D4d624A2A9d49add49D1Ad);
    IV4Quoter internal constant QUOTER = IV4Quoter(0x0d5e0F971ED27FBfF6c2837bf31316121532048D);
    address internal constant HOOK = 0x397cCd29dD6dDAeb1572CF1aE0a2Cd2B9819c8cc;
    address internal constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address internal constant STOK = 0xb200000000000000000000e60Ed3D3087480e67a;

    function run() external {
        require(block.chainid == 8453, "not Base");
        uint256 amountIn = vm.envUint("BUY_USDC");
        address me = msg.sender;
        require(amountIn > 0, "amount");
        require(IERC20(USDC).balanceOf(me) >= amountIn, "not enough USDC");

        (uint256 quoted,) = QUOTER.quoteExactInputSingle(
            IV4Quoter.QuoteExactSingleParams({
                poolKey: PoolKey({
                    currency0: Currency.wrap(USDC),
                    currency1: Currency.wrap(STOK),
                    fee: 0,
                    tickSpacing: 60,
                    hooks: IHooks(HOOK)
                }),
                zeroForOne: true,
                exactAmount: uint128(amountIn),
                hookData: ""
            })
        );
        uint256 minOut = quoted * 99 / 100;
        console.log("USDC in", amountIn);
        console.log("quoted STOK", quoted);
        console.log("min STOK", minOut);

        uint256 before = IERC20(STOK).balanceOf(me);
        vm.startBroadcast();
        IERC20(USDC).approve(address(ROUTER), amountIn);
        ROUTER.swap(STOK, USDC, amountIn, true, minOut, block.timestamp + 600);
        vm.stopBroadcast();

        console.log("STOK received", IERC20(STOK).balanceOf(me) - before);
        console.log("STOK supply", IERC20(STOK).totalSupply());
    }
}
