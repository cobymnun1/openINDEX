// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "v4-core/interfaces/callback/IUnlockCallback.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {BalanceDelta} from "v4-core/types/BalanceDelta.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @notice Pays the pool before the swap, because the hook takes input tokens that are already there.
///         One shared deployment. Holds no balances and has no owner. Exact input only.
contract IndexSwapRouter is IUnlockCallback {
    using SafeERC20 for IERC20;

    IPoolManager public immutable manager;
    address public immutable hook;

    uint24 public constant FEE = 0;
    int24 public constant TICK_SPACING = 60;
    uint160 internal constant MIN_SQRT = 4295128739 + 1;
    uint160 internal constant MAX_SQRT = 1461446703485210103287273052203988822378723970341;

    error NotManager();
    error ZeroAddress();
    error SameToken();
    error BadAmount();
    error Expired();
    error TooLittleOut(uint256 amountOut, uint256 minAmountOut);

    struct Job {
        PoolKey key;
        address payer;
        address input;
        uint256 amountIn;
    }

    constructor(IPoolManager manager_, address hook_) {
        if (address(manager_) == address(0) || hook_ == address(0)) revert ZeroAddress();
        manager = manager_;
        hook = hook_;
    }

    /// @param minAmountOut Reverts below this. Pass 0 to accept any output.
    /// @param deadline Unix time after which the call reverts.
    function swap(
        address indexToken,
        address reserve,
        uint256 amountIn,
        bool buyIndex,
        uint256 minAmountOut,
        uint256 deadline
    ) external returns (uint256 amountOut) {
        if (block.timestamp > deadline) revert Expired();
        if (indexToken == address(0) || reserve == address(0)) revert ZeroAddress();
        if (indexToken == reserve) revert SameToken();
        // The hook casts amountIn to int128.
        if (amountIn == 0 || amountIn > uint256(uint128(type(int128).max))) revert BadAmount();

        address input = buyIndex ? reserve : indexToken;
        address output = buyIndex ? indexToken : reserve;
        (Currency c0, Currency c1) = reserve < indexToken
            ? (Currency.wrap(reserve), Currency.wrap(indexToken))
            : (Currency.wrap(indexToken), Currency.wrap(reserve));
        PoolKey memory key = PoolKey({
            currency0: c0,
            currency1: c1,
            fee: FEE,
            tickSpacing: TICK_SPACING,
            hooks: IHooks(hook)
        });

        bytes memory ret = manager.unlock(abi.encode(Job({key: key, payer: msg.sender, input: input, amountIn: amountIn})));
        (uint256 out0, uint256 out1) = abi.decode(ret, (uint256, uint256));
        amountOut = output == Currency.unwrap(c0) ? out0 : out1;
        if (amountOut < minAmountOut) revert TooLittleOut(amountOut, minAmountOut);
    }

    function unlockCallback(bytes calldata raw) external returns (bytes memory) {
        if (msg.sender != address(manager)) revert NotManager();
        Job memory job = abi.decode(raw, (Job));

        manager.sync(Currency.wrap(job.input));
        IERC20(job.input).safeTransferFrom(job.payer, address(manager), job.amountIn);
        manager.settle();

        bool zeroForOne = job.input == Currency.unwrap(job.key.currency0);
        BalanceDelta delta = manager.swap(
            job.key,
            IPoolManager.SwapParams({
                zeroForOne: zeroForOne,
                amountSpecified: -int256(job.amountIn),
                sqrtPriceLimitX96: zeroForOne ? MIN_SQRT : MAX_SQRT
            }),
            ""
        );

        int128 a0 = delta.amount0();
        int128 a1 = delta.amount1();
        uint256 out0 = a0 > 0 ? uint256(int256(a0)) : 0;
        uint256 out1 = a1 > 0 ? uint256(int256(a1)) : 0;
        if (out0 > 0) manager.take(job.key.currency0, job.payer, out0);
        if (out1 > 0) manager.take(job.key.currency1, job.payer, out1);
        return abi.encode(out0, out1);
    }
}
