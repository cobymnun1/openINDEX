// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {BaseHook} from "v4-periphery/src/utils/BaseHook.sol";
import {Hooks} from "v4-core/src/libraries/Hooks.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/src/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/src/types/PoolId.sol";
import {BalanceDelta} from "v4-core/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "v4-core/src/types/BeforeSwapDelta.sol";
import {IERC721} from "../../interfaces/IERC721.sol";
import {IERC20} from "../../interfaces/IERC20.sol";
import {AggregatorV3Interface as IReserveOracle} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {FundConfig} from "./types.sol";
import {ReserveBand} from "./types.sol";
import {OpenIndexLib} from "./openIndexLib.sol";
import {IIndexPricing, IIndexToken} from "./interfaces.sol";

contract openIndexHook is BaseHook {
    using PoolIdLibrary for PoolKey;

    error NAVTOOLOW();
    error BELOWMAXDEFICIT();
    error NoSupply();
    error onlyFactory();
    InvalidInput();

    mapping(PoolId => FundConfig) public fundConfigs;
    mapping(PoolId => uint256) public nftIds;

    constructor(
        IPoolManager _poolManager, 
        Factory calldata _factory, 
        uint256 calldata _protocolFee,
        address calldata _protocolFeeAddress,
        address calldata _managementNFT, 
        ) BaseHook(_poolManager) {
            address public factory = _factory;
            ManagementNFTAddress = _managementNFT;
            protocolFee = _protocolFee
            protocolFeeAddress = _protocolFeeAddress
        }

    /// @dev Set to true ONLY the callbacks you implement below.
    ///      Return-delta flags require their matching callback flag:
    ///        beforeSwapReturnDelta            -> needs beforeSwap
    ///        afterSwapReturnDelta             -> needs afterSwap
    ///        afterAddLiquidityReturnDelta     -> needs afterAddLiquidity
    ///        afterRemoveLiquidityReturnDelta  -> needs afterRemoveLiquidity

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

    
    /*//////////////////////////////////////////////////////////////
                          INITIALizeparamCALLBACKS
    //////////////////////////////////////////////////////////////*/

    function _beforeInitialize(address sender, PoolKey calldata key, uint160 sqrtPriceX96)
        internal
        override
        returns (bytes4)
    {
        
    }

    function _afterInitialize(address sender, PoolKey calldata key, uint160 sqrtPriceX96, int24 tick)
        internal
        override
        returns (bytes4)
    {
        return BaseHook.afterInitialize.selector;
    }

    function _beforeAddLiquidity(
        address sender,
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        bytes calldata hookData
    ) internal override returns (bytes4) {
        revert();
    }

    /*//////////////////////////////////////////////////////////////
                             SWAP CALLBACKS
    ////////
    
    function _beforeSwap(
        address, 
        PoolKey calldata key, 
        SwapParams calldata params,
        bytes calldata
        ) internal override returns (bytes4, BeforeSwapDelta, uint24) {
            
            PoolId poolId = key.toId();

            if (params.amountSpecified >= 0) revert Exif we get pricing actOutputUnsupported();

            Currency reserve = Currency.wrap(fundConfigs[poolId].reserveToken);
            Currency index = Currency.wrap(fundConfigs[poolId].tokenAddress);
            Currency input = params.zeroForOne ? key.currency0 : key.currency1;
            uint256 amountIn = uint256(-params.amountSpecified);
            uint256 protocolfeeAmount = protocolFee * amountIn / 10_000;
            uint256 tokensOut;

            if (input == reserve) {
                
                tokensOut = _buyQuoter(key.toId(), (amountIn - protocolfeeAmount));

                poolManager.take(reserve, address(this), amountIn - protocolfeeAmount);                
                poolManager.take(reserve, address(protocolFeeAddress), protocolfeeAmount);

                poolManager.sync(index);
                IIndexToken(Currency.unwrap(index)).mint(address(poolManager), tokensOut);
                poolManager.settle();

            } else if (input == index) {

                tokensOut = _sellQuoter(key.toId(), amountIn - protocolfeeAmount);
                
                poolManager.take(index, address(this), amountIn - protocolfeeAmount);                
                poolManager.take(index, address(protocolFeeAddress), protocolfeeAmount);
                
                IIndexToken(Currency.unwrap(index)).burn(amountIn - protocolfeeAmount);
                
                poolManager.sync(reserve);
                
                IERC20(Currency.unwrap(reserve)).transfer(address(poolManager), tokensOut);
                
                poolManager.settle();

            } else {
                revert InvalidInput();
            }

            BeforeSwapDelta delta = toBeforeSwapDelta(
                int128(int256(amountIn)),
                -int128(int256(tokensOut))
            );

            return (this.beforeSwap.selector, delta, 0);
        }
    }
        

    function _afterSwap(address, PoolKey calldata key, SwapParams calldata, BalanceDelta, bytes calldata)
        internal
        override
        returns (bytes4, int128)
    {
        ReserveBand band = quoteBand(poolId);
        
        bool moveReserves = reserveBalance >= band.bandMax || reserveBalance <= band.bandMin;        
        
        if ( moveReserves = true ) {
            if (_reserveBalance(poolId) > band.bandMax) {
                _burp(poolId)
            }
            else if (_reserveBalance(poolId) < band.bandMin) {
                _replenish(poolId)
            }
        }



        afterSwapCount[key.toId()]++;
        return (BaseHook.afterSwap.selector, 0);
    }


    /*//////////////////////////////////////////////////////////////
                         YOUR EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    
    function _reserveBalance(PoolId poolId) internal view returns (uint256) {
        return IERC20(fundConfigs[poolId].reserveToken).balanceOf(address(this));
    }
    
    function getBook(PoolId poolId, address constituent) {
        internal
        view
        returns (uint256 price, uint256 quantity)
    
        (address[] memory tokens,, uint256[] memory prices) =
            IIndexPricing(fundConfigs[poolId].constituentOracle).getBookWithPrices();
        for (uint256 i; i < tokens.length; ++i) {
            if (tokens[i] == constituent) {
                return (prices[i], IERC20(constituent).balanceOf(address(this)));
            }
        }
    }

    function getNAV(PoolId poolId) internal view returns (uint256 nav) {
        address[] memory constituents = fundConfigs[poolId].ConstituentAddresses;
        for (uint256 i; i < constituents.length; ++i) {
            (uint256 price, uint256 quantity) = getBook(poolId, constituents[i]);
            nav += quantity * price;
        }
    }

    function calculateSwapAmounts(
        PoolId poolId, 
        int256 flowAmount
        ) internal view returns (int256[] memory swapAmounts)
    {
        address[] memory constituents = fundConfigs[poolId].ConstituentAddresses;
        uint256 nav = getNAV(poolId);

        if (int256(nav) + flowAmount <= 0) revert NAVTOOLOW();

        uint256 newNAV = uint256(int256(nav) + flowAmount);
        swapAmounts = new int256[](constituents.length);

        for (uint256 i; i < constituents.length; ++i) {
            (uint256 price, uint256 quantity) = getBook(poolId, constituents[i]);

            uint256 targetValue = newNAV * fundConfigs[poolId].targetWeightsBps[i] / 10_000;
            uint256 targetQuantity = targetValue / price;
            swapAmounts[i] = int256(targetQuantity) - int256(quantity); 
        }        
    }

    function rebalance(PoolId poolId) external {
        if (_ReserveBalance > quoteBand.targetReserve) {
            int256 flowAmount = _ReserveBalance - quoteBand.targetReserve;
            
        } 

        
    }

    function _buyQuoter(PoolId poolId, uint256 amountIn) internal returns (uint256 _tokensOut) {
        uint256 valueIn = amountIn * getreservePrice(poolId);
        _tokensOut = valueIn / indexTokenPrice(poolId);
    } 

    function _sellQuoter(PoolId poolId, uint256 amountIn) internal returns (uint256 _tokensOut) {
        uint256 valueIn = amountIn * indexTokenPrice(poolId);
        uint256 reserveBalance = _reserveBalance(poolId);
        _tokensOut = valueIn / getReservePrice(poolId);
        require( _tokensOut <= reserveBalance, "impactTooHigh");
    }

    function getReservePrice(PoolID poolId) internal view returns (uint256) {
        IReserveOracle feed = IReserveOracle(ReserveOracle);
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();

        require(answer > 0, "invalid price");
        require(block.timestamp - updatedAt <= maxAge, "stale price");
        return uint256(answer) * 10 ** 18;
    }


    function indexTokenPrice(PoolID poolId) external view returns (uint256 tokenPrice) {
    
        address indexToken = fundConfigs[poolId].tokenAddress;
        uint256 supply = IIndexToken(indexToken).totalSupply();

        if (supply = 0) revert NoSupply();
        
        uint256 reserveQuantity = _reserveBalance(poolId);
        uint256 reservePrice = getReservePrice(poolId);
        uint256 reservePosition = reservePrice * reserveQuantity;
        uint256 nav = getNAV(poolId);

        indexTokenPrice = ((getNAV(poolId) * 1e18) + reservePosition) / supply;
    }

    function quoteBand(PoolId poolId) external view returns (ReserveBand memory band, targetReserve) {
        uint256 targetReserve = fundConfigs[poolId].reserveRatioBps * getNAV(poolId) / 10_000;        
        uint256 bandWidthDirectional = fundConfigs[poolId].maxDeviationBps * targetReserve / 10_000;

        uint256 bandMax = targetReserve + bandWidthDirectional;
        uint256 bandMin = targetReserve - bandWidthDirectional;

        band = ReserveBand({
            bandMin: bandMin,
            bandMax: bandMax
        });
    }

    function loadConfig(
        FundConfig calldata config, 
        PoolKey calldata key, 
        uint256 nftId
    ) external returns(bytes32 configHash) {
        
        if (msg.sender != factory) revert onlyFactory();
        
        poolId = key.toId();
        fundConfigs[poolId] = config;
        configHash = keccak256(abi.encode(fundConfigs[poolId]));
        nftIds[poolId] = nftId;
    }

    function updateConfig(FundConfig calldata config) external {
        require(IERC721(ManagementNFTAddress).ownerof(nftIds[poolId]) == msg.sender, "NotOwner");

        OpenIndexLib.checkConfig(config);
        fundConfigs[poolId] = config;
    }

    function _burp(FundConfig calldata config, uint256 calldata amount) 

        AuctionParams Aparams = config._auctionParams

        fundConfigs[poolId] = config;
        Aparams.startBlock = block.number;
        Aparams.maxAmount = amount * Aparams.oppBPS / 10_000;
        Aparams.sellToken = config.reserveToken
        
        int256[] memory swapAmounts = calculateSwapAmounts(poolId, amount);

        for (uint256 i: i = config.constituents.length; ++i){
            address _buyToken = config.constituents[i].address;
            Aparams.buyToken = _buyToken; 
            require(swapAmounts[i] > 0, "noSaleRequired" );
            uint256 _maxAmount = ((1 + aparams.oppBps) * swapAmounts[i]) / 10_000;
            Aparams.maxAmount = _maxAmount;

            address escrow = auctioneer.predictEscrow(Aparams);
            IERC20(_buyToken).approve(escrow, _maxAmount);
            auctioneer.placeOrder(Aparams);
        }
         
        
    }

    function _burp(FundConfig calldata config) {

    }