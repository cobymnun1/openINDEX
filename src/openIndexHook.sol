// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "v4-periphery/src/utils/BaseHook.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, toBeforeSwapDelta} from "v4-core/src/types/BeforeSwapDelta.sol";
import {Currency} from "v4-core/src/types/Currency.sol";
import {IERC20} from "../../interfaces/IERC20.sol";
import {ReserveBand, fundBook} from "./types.sol";
import {IIndexToken} from "./interfaces.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {IIndexVault} from "./vault/indexVault.sol";


contract openIndexHook is BaseHook {
    using PoolIdLibrary for PoolKey;

    error notFactory();
    error InvalidInput();
    error exactOutputUnsupported();
    error alreadyRegistered();
    
    mapping(PoolId => address) public fundVaults;
    
    constructor(
        IPoolManager _poolManager, 
        address _factory, 
        uint256 _protocolFee,
        address _protocolFeeAddress
        ) BaseHook(_poolManager) {
            factory = _factory;
            protocolFee = _protocolFee;
            protocolFeeAddress = _protocolFeeAddress;
        }
    
    address public factory;
    address public protocolFeeAddress;
    uint256 public protocolFee;
    

    modifier onlyFactory() {
        if (msg.sender != factory) revert notFactory();
        _;
    }

    function registerFund(PoolKey calldata key, address fundVault) public onlyFactory {
        PoolId id = key.toId();
        if (fundVaults[id] != address(0)) revert alreadyRegistered();
        fundVaults[id] = fundVault;        
    }

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: true,
            afterAddLiquidity: false,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: true,
            afterSwapReturnDelta: true,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

// Add liquidity disabled since hook acts as its own AMM 

    function _beforeAddLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        bytes calldata hookData
    ) internal override returns (bytes4) {
        revert();
    }

//Pre and Post swap hooks
    
    function _beforeSwap(
        address, 
        PoolKey calldata key, 
        SwapParams calldata params,
        bytes calldata
        ) internal override returns (bytes4, BeforeSwapDelta, uint24) {
            PoolId poolId = key.toId();

            if (params.amountSpecified >= 0) revert exactOutputUnsupported();

            Currency reserve = Currency.wrap(IIndexVault(fundVaults[poolId])._reserveToken());
            Currency index = key.currency0 == reserve ? key.currency1 : key.currency0;
            Currency input = params.zeroForOne ? key.currency0 : key.currency1;
            uint256 amountIn = uint256(-params.amountSpecified);
            uint256 protocolfeeAmount = protocolFee * amountIn / 10_000;
            uint256 tokensOut;
            uint256 AUM;
            fundBook memory book;

            if (input == reserve) {
                
                uint256 postFeeAmt = amountIn - protocolFeeAmount;

                (tokensOut, AUM, book) = IIndexVault(fundVaults[poolId])._buyQuoter(postFeeAmt);
                poolManager.take(reserve, fundVaults[poolId], postFeeAmt);
                poolManager.take(reserve, protocolFeeAddress, protocolfeeAmount);
                poolManager.sync(index);
                IIndexVault(fundVaults[poolId])._buy(tokensOut);
                poolManager.settle();

                AUM += postFeeAmt * book.reservePrice;

                assembly {
                    tstore(0, AUM)

                    let tokens := mload(book)
                    let balances := mload(add(book, 0x20))
                    let prices := mload(add(book, 0x40))
                    let n := mload(tokens)

                    tstore(1, mload(add(book, 0x60))) 
                    tstore(2, mload(add(book, 0x80))) 
                    tstore(3, mload(add(book, 0xa0))) 
                    tstore(4, n)

                    for { let i := 0 } lt(i, n) { i := add(i, 1) } {
                        let word := mul(add(i, 1), 0x20)
                        tstore(add(5, i), mload(add(tokens, word)))
                        tstore(add(add(5, n), i), mload(add(balances, word)))
                        tstore(add(add(add(5, n), n), i), mload(add(prices, word)))
                    }
                }

            } else if (input == index) {
                uint256 postFeeAmt = amountIn - protocolFeeAmount;
                
                (tokensOut, AUM, book) = IIndexVault(fundVaults[poolId])._sellQuoter(postFeeAmt);
                
                poolManager.take(index, fundVaults[poolId], postFeeAmt);                
                poolManager.take(index, address(protocolFeeAddress), protocolfeeAmount);
                poolManager.sync(reserve);
                IIndexVault(fundVaults[poolId])._sell(postFeeAmt, tokensOut);
                poolManager.settle();

                uint256 supply = IIndexToken(Currency.unwrap(index)).totalSupply() + postFeeAmt;

                AUM -= Math.mulDiv(postFeeAmt, AUM, supply);

                assembly {
                    tstore(0, AUM)

                    let tokens := mload(book)
                    let balances := mload(add(book, 0x20))
                    let prices := mload(add(book, 0x40))
                    let n := mload(tokens)

                    tstore(1, mload(add(book, 0x60))) 
                    tstore(2, mload(add(book, 0x80))) 
                    tstore(3, mload(add(book, 0xa0))) 
                    tstore(4, n)

                    for { let i := 0 } lt(i, n) { i := add(i, 1) } {
                        let word := mul(add(i, 1), 0x20)
                        tstore(add(5, i), mload(add(tokens, word)))
                        tstore(add(add(5, n), i), mload(add(balances, word)))
                        tstore(add(add(add(5, n), n), i), mload(add(prices, word)))
                    }
                }

            } else {
                revert InvalidInput();
      ok now, so the band check has to be IERC20(book.reserve).balanceOf(vault).      }

            BeforeSwapDelta delta = toBeforeSwapDelta(
                int128(int256(amountIn)),
                -int128(int256(tokensOut))
            );

            return (this.beforeSwap.selector, delta, 0);
        }

    function _afterSwap(address, PoolKey calldata key, SwapParams calldata, BalanceDelta, bytes calldata)
        internal
        override
        returns (bytes4, int128)
    {
        PoolId poolId = key.toId();
        address vault = fundVaults[poolId];

        uint256 AUM;
        fundBook memory book;
    
        assembly {
            AUM := tload(0)
            let n := tload(4)
        
            let tokens := mload(0x40)
            mstore(tokens, n)
            let balances := add(tokens, mul(add(n, 1), 0x20))
            mstore(balances, n)
            let prices := add(balances, mul(add(n, 1), 0x20))
            mstore(prices, n)
            mstore(0x40, add(prices, mul(add(n, 1), 0x20)))
        
            for { let i := 0 } lt(i, n) { i := add(i, 1) } {
                let word := mul(add(i, 1), 0x20)
                mstore(add(tokens, word), tload(add(5, i)))
                mstore(add(balances, word), tload(add(add(5, n), i)))
                mstore(add(prices, word), tload(add(add(add(5, n), n), i)))
            }
            
            mstore(book, tokens)
            mstore(add(book, 0x20), balances)
            mstore(add(book, 0x40), prices)
            mstore(add(book, 0x60), tload(1))
            mstore(add(book, 0x80), tload(2))
            mstore(add(book, 0xa0), tload(3))
        }

        (ReserveBand memory band, uint256 targetReserve) = IIndexVault(vault).quoteBand(AUM, book.reservePrice);
        
        uint256 currentReserve = IERC20(book.reserve).balanceOf(vault);
        if (currentReserve > band.bandMax) {
            IIndexVault(vault)._burp(currentReserve - targetReserve, AUM, book);
        } else if (currentReserve < band.bandMin) {
            IIndexVault(vault)._replenish(targetReserve - currentReserve, AUM, book);
        }

        return (BaseHook.afterSwap.selector, 0);
    }
}