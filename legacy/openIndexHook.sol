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
import {IERC721} from "../../interfaces/IERC721.sol";
import {IERC20} from "../../interfaces/IERC20.sol";
import {FundConfig, ReserveBand, indexBook, AuctionParams} from "./types.sol";
import {OpenIndexLib} from "./openIndexLib.sol";
import {IIndexToken} from "./interfaces.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";


contract openIndexHook is BaseHook {
    using PoolIdLibrary for PoolKey;

    error NAVTOOLOW();
    error BELOWMAXDEFICIT();
    error NoSupply();
    error onlyFactory();
    error InvalidInput();
    error exactOutputUnsupported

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

            if (params.amountSpecified >= 0) exactOutputUnsupported();

            Currency reserve = Currency.wrap(fundConfigs[poolId].reserveToken);
            Currency index = Currency.wrap(fundConfigs[poolId].tokenAddress);
            Currency input = params.zeroForOne ? key.currency0 : key.currency1;
            uint256 amountIn = uint256(-params.amountSpecified);
            uint256 protocolfeeAmount = protocolFee * amountIn / 10_000;
            uint256 tokensOut;

            if (input == reserve) {
                
                tokensOut = _buyQuoter(key.toId(), (amountIn - protocolfeeAmount));
                
                if (IIndexToken(Currency.unwrap(index)).totalSupply() == 0) {
                    IIndexToken(Currency.unwrap(index)).mint(address(0), fundConfigs[poolId].minimumLiquidity);
                }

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

    function _afterSwap(address, PoolKey calldata key, SwapParams calldata, BalanceDelta, bytes calldata)
        internal
        override
        returns (bytes4, int128)
    {
        PoolId poolId = key.toId();
        (ReserveBand memory band, uint256 targetReserve) = quoteBand(poolId);
        uint256 reserveBalance = _reserveBalance(poolId);

        if (reserveBalance > band.bandMax) {
            _burp(poolId, reserveBalance - targetReserve);
        } else if (reserveBalance < band.bandMin) {
            _replenish(poolId, targetReserve - reserveBalance);
        }

        return (BaseHook.afterSwap.selector, 0);
    }

// OpenIndexFunctions
    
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
    
    function _reserveBalance(PoolId poolId) public view returns (uint256 balance) {
        return IERC20(fundConfigs[poolId].reserveToken).balanceOf(address(this));
    }

    function fillBook(PoolId calldata poolId) public view returns(indexBook memory book) {
        
        (book.tokens,) = getBook(poolId);
        uint256 _length = book.tokens.length;
        book.balances = new uint256[](_length);
        book.reserve = fundConfigs[poolId].reserveToken;

        for (uint256 i = 0; i < _length; ++i) {
            book.balances[i] = IERC20(book.tokens[i]).balanceOf(address(this));
        }
        
        (book.prices, book.reservePrice) = IIndexOracle(fundConfigs[poolId].indexOracle)._priceBook(book.tokens, book.reserve);
        book.reserveBalance = _reserveBalance(poolId);
    }

    function getBook(PoolId calldata poolId) public view returns(address[] memory tokens, address reserve) {
        uint256 bookLength = fundConfigs[poolId].constituents.length;
        tokens = new address[](bookLength);
        for (uint256 i = 0; i < bookLength; ++i) {
            tokens[i] = fundConfigs[poolId].constituents[i].token;
        }
        reserve = fundConfigs[poolId].reserveToken;
    }

    function quoteBand(PoolId poolId) internal view returns (ReserveBand memory band, uint256 targetReserve) {
        (uint256 AUM, uint256 reservePrice) = IIndexOracle(fundConfigs[poolId].indexOracle)._getAUM(poolId);        
        targetReserve = Math.mulDiv(fundConfigs[poolId].reserveRatioBps, AUM, 10_000) / reservePrice;
        uint256 bandWidthDirectional = fundConfigs[poolId].maxDeviationBps * targetReserve / 10_000;

        uint256 bandMax = targetReserve + bandWidthDirectional;
        uint256 bandMin = targetReserve - bandWidthDirectional;

        band = ReserveBand({
            bandMin: bandMin,
            bandMax: bandMax
        });    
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
    
    function _reserveBalance(PoolId poolId) public view returns (uint256 balance) {
        return IERC20(fundConfigs[poolId].reserveToken).balanceOf(address(this));
    }

    function fillBook(PoolId calldata poolId) public view returns(indexBook memory book) {
        
        (book.tokens,) = getBook(poolId);
        uint256 _length = book.tokens.length;
        book.balances = new uint256[](_length);
        book.reserve = fundConfigs[poolId].reserveToken;

        for (uint256 i = 0; i < _length; ++i) {
            book.balances[i] = IERC20(book.tokens[i]).balanceOf(address(this));
        }
        
        (book.prices, book.reservePrice) = IIndexOracle(fundConfigs[poolId].indexOracle)._priceBook(book.tokens, book.reserve);
        book.reserveBalance = _reserveBalance(poolId);
    }

    function getBook(PoolId calldata poolId) public view returns(address[] memory tokens, address reserve) {
        uint256 bookLength = fundConfigs[poolId].constituents.length;
        tokens = new address[](bookLength);
        for (uint256 i = 0; i < bookLength; ++i) {
            tokens[i] = fundConfigs[poolId].constituents[i].token;
        }
        reserve = fundConfigs[poolId].reserveToken;
    }

    function quoteBand(PoolId poolId) internal view returns (ReserveBand memory band, uint256 targetReserve) {
        (uint256 AUM, uint256 reservePrice) = IIndexOracle(fundConfigs[poolId].indexOracle)._getAUM(poolId);        
        targetReserve = Math.mulDiv(fundConfigs[poolId].reserveRatioBps, AUM, 10_000) / reservePrice;
        uint256 bandWidthDirectional = fundConfigs[poolId].maxDeviationBps * targetReserve / 10_000;

        uint256 bandMax = targetReserve + bandWidthDirectional;
        uint256 bandMin = targetReserve - bandWidthDirectional;

        band = ReserveBand({
            bandMin: bandMin,
            bandMax: bandMax
        });
    }


    function calculateSwapAmounts(
        PoolId poolId, 
        int256 flowAmount
        ) internal view returns (int256[] memory swapAmounts)
    {
        indexBook memory book = fillBook(poolId);
        (uint256 AUM, ) = IIndexOracle(fundConfigs[poolId].indexOracle)._getAUM(poolId);

        int256 flowValue = flowAmount * int256(book.reservePrice);
        if (int256(AUM) + flowValue <= 0) revert AUMTOOLOW();

        uint256 newAUM = uint256(int256(AUM) + flowValue);
        swapAmounts = new int256[](book.tokens.length);

        for (uint256 i; i < book.tokens.length; ++i) {
            uint256 targetValue = newAUM * fundConfigs[poolId].constituents[i].targetWeightBps / 10_000;
            uint256 targetBalance = targetValue / book.prices[i];
            swapAmounts[i] = int256(targetBalance) - int256(book.balances[i]); 
        }        
    }

    function _quoteHelper(PoolId poolId) internal view returns (uint256 supply, uint256 AUM, uint256 reservePrice) {
        (AUM, reservePrice) = IIndexOracle(fundConfigs[poolId].indexOracle)._getAUM(poolId);
        supply = IIndexToken(indexToken).totalSupply();
    }

// Provides number of tokens to mint for specific amount of reserve currency provided.
// If else exists for seeding on first buy.

    function _buyQuoter(PoolId poolId, uint256 amountIn) internal returns (uint256 _tokensOut) {
        (supply, AUM, reservePrice) = _quoteHelper(poolId);
        if (supply == 0 ) _tokensOut = Math.mulDiv(amountIn, reservePrice, 1e18);
        else _tokensOut = Math.mulDiv(amountIn * reservePrice, supply, AUM);
        require(_tokensOut > 0, "ZERO_SHARES");
    } 

    function _sellQuoter(PoolId poolId, uint256 amountIn) internal returns (uint256 _tokensOut) {
        (supply, AUM, reservePrice) = _quoteHelper(poolId);
        _tokensOut = Math.mulDiv(amountIn, AUM, supply) / reservePrice;
        require( _tokensOut <= reserveBalance, "impactTooHigh");
    }

    function _burp(PoolId poolId, uint256 amount) {

        AuctionParams Aparams = config._auctionParams

        fundConfigs[poolId] = config;
        Aparams.startBlock = block.number;
        Aparams.sellToken = config.reserveToken;
        
        int256[] memory swapAmounts = calculateSwapAmounts(poolId, amount);

        for (uint256 i; i < config.constituents.length; ++i) {
            address _buyToken = config.constituents[i].address;
            Aparams.buyToken = _buyToken; 
            if (swapAmounts[i] <= 0) continue;
            Aparams.maxAmount = ((1 + aparams.oppBps) * swapAmounts[i]) / 10_000;
            
            address escrow = auctioneer.predictEscrow(Aparams);
            IERC20(_buyToken).approve(escrow, _maxAmount);
            auctioneer.placeOrder(Aparams);
        }
    }

    function _replenish(PoolId poolId, uint256 amount) {
        
        AuctionParams Aparams = config._auctionParams

        fundConfigs[poolId] = config;
        Aparams.startBlock = block.number;
        Aparams.buyToken = config.reserveToken;        
        
        int256[] memory swapAmounts = calculateSwapAmounts(poolId, int256(-amount));

        for (uint256 i; i < config.constituents.length; ++i) {
            
            Aparams.sellToken = config.constituents[i].address;
            if (swapAmounts[i] >= 0) continue;
                Aparams.maxAmount = ((1 + aparams.oppBps) * swapAmounts[i]) / 10_000;
                address escrow = auctioneer.predictEscrow(Aparams);
                IERC20(_buyToken).approve(escrow, _maxAmount);
                auctioneer.placeOrder(Aparams);
            }
    }
}
        int256 flowAmount
        ) internal view returns (int256[] memory swapAmounts)
    {
        indexBook memory book = fillBook(poolId);
        (uint256 AUM, ) = IIndexOracle(fundConfigs[poolId].indexOracle)._getAUM(poolId);

        int256 flowValue = flowAmount * int256(book.reservePrice);
        if (int256(AUM) + flowValue <= 0) revert AUMTOOLOW();

        uint256 newAUM = uint256(int256(AUM) + flowValue);
        swapAmounts = new int256[](book.tokens.length);

        for (uint256 i; i < book.tokens.length; ++i) {
            uint256 targetValue = newAUM * fundConfigs[poolId].constituents[i].targetWeightBps / 10_000;
            uint256 targetBalance = targetValue / book.prices[i];
            swapAmounts[i] = int256(targetBalance) - int256(book.balances[i]); 
        }        
    }

    function _quoteHelper(PoolId poolId) internal view returns (uint256 supply, uint256 AUM, uint256 reservePrice) {
        (AUM, reservePrice) = IIndexOracle(fundConfigs[poolId].indexOracle)._getAUM(poolId);
        supply = IIndexToken(indexToken).totalSupply();
    }

// Provides number of tokens to mint for specific amount of reserve currency provided.
// If else exists for seeding on first buy.

    function _buyQuoter(PoolId poolId, uint256 amountIn) internal returns (uint256 _tokensOut) {
        (supply, AUM, reservePrice) = _quoteHelper(poolId);
        if (supply == 0 ) _tokensOut = Math.mulDiv(amountIn, reservePrice, 1e18);
        else _tokensOut = Math.mulDiv(amountIn * reservePrice, supply, AUM);
        require(_tokensOut > 0, "ZERO_SHARES");
    } 

    function _sellQuoter(PoolId poolId, uint256 amountIn) internal returns (uint256 _tokensOut) {
        (supply, AUM, reservePrice) = _quoteHelper(poolId);
        _tokensOut = Math.mulDiv(amountIn, AUM, supply) / reservePrice;
        require( _tokensOut <= reserveBalance, "impactTooHigh");
    }

    function _burp(PoolId poolId, uint256 amount) {

        AuctionParams Aparams = config._auctionParams

        fundConfigs[poolId] = config;
        Aparams.startBlock = block.number;
        Aparams.sellToken = config.reserveToken;
        
        int256[] memory swapAmounts = calculateSwapAmounts(poolId, amount);

        for (uint256 i; i < config.constituents.length; ++i) {
            address _buyToken = config.constituents[i].address;
            Aparams.buyToken = _buyToken; 
            if (swapAmounts[i] <= 0) continue;
            Aparams.maxAmount = ((1 + aparams.oppBps) * swapAmounts[i]) / 10_000;
            
            address escrow = auctioneer.predictEscrow(Aparams);
            IERC20(_buyToken).approve(escrow, _maxAmount);
            auctioneer.placeOrder(Aparams);
        }
    }

    function _replenish(PoolId poolId, uint256 amount) {
        
        AuctionParams Aparams = config._auctionParams

        fundConfigs[poolId] = config;
        Aparams.startBlock = block.number;
        Aparams.buyToken = config.reserveToken;        
        
        int256[] memory swapAmounts = calculateSwapAmounts(poolId, int256(-amount));

        for (uint256 i; i < config.constituents.length; ++i) {
            
            Aparams.sellToken = config.constituents[i].address;
            if (swapAmounts[i] >= 0) continue;
                Aparams.maxAmount = ((1 + aparams.oppBps) * swapAmounts[i]) / 10_000;
                address escrow = auctioneer.predictEscrow(Aparams);
                IERC20(_buyToken).approve(escrow, _maxAmount);
                auctioneer.placeOrder(Aparams);
            }
    }
}