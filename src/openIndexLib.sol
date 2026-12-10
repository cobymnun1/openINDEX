// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Constituent, FundConfig} from "./types.sol";
import {IIndexOracle} from "./oracles/IndexOracle.sol";
import {IB20} from "base-std/interfaces/IB20.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {indexVault, IDutchCoWAuctioneer} from "./vaults/indexVault.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";

interface IFundHook {
    function registerFund(PoolKey calldata key, address fundVault) external;
}

library OpenIndexLib {
    // Shared structs, errors, and helper functions can be added here.

    function checkConstituents(Constituent memory c) internal pure {
        require(
            bytes(c.name).length != 0 && c.token != address(0) && c.targetWeightBps > 0 && c.targetWeightBps < 10_000,
            "InvalidIndexAsset"
        );
    }

    function checkSettings(FundConfig memory c) internal view {
        require(c.constituents.length >= 3, "tooFewAssets");

        require(c.reserveRatioBps >= 1_000 && c.reserveRatioBps < 10_000, "invalidReserveRatio");

        require(bytes(c.fundName).length > 0 && bytes(c.fundName).length < 64, "invalidFundName");

        require(bytes(c.fundSymbol).length >= 3 && bytes(c.fundSymbol).length <= 4, "invalidFundSymbol");
        require(c.maxDeviationBps > 0 && c.maxDeviationBps < 10_000, "invalidMaxDeviation");
        require(c.minimumLiquidity > 0, "invalidMinimumLiquidity");
        require(c.reserveToken != address(0), "invalidReserveToken");
        require(c.indexOracle != address(0), "invalidIndexOracle");
        checkOracle(c);
        require(c.auctionSlippageBps >= 51 && c.auctionSlippageBps <= 9998, "invalidAuctionSlippage");
        require(c.auctionValidFor >= 25, "invalidAuctionValidFor");
        require(c.routeProvider != address(0), "invalidRouter");
        require(c.tickSpacing == 60, "customSpacingNA");
        require(c.fee == 0, "feeNA");
    }

    function checkConfig(FundConfig memory Config) internal view returns (bool) {
        uint256 totalWeight;

        for (uint256 i = 0; i < Config.constituents.length; ++i) {
            checkConstituents(Config.constituents[i]);
            totalWeight += Config.constituents[i].targetWeightBps;
        }

        require(totalWeight == 10_000 - Config.reserveRatioBps, "InvalidWeights");

        checkSettings(Config);
        return true;
    }

    function checkOracle(FundConfig memory config) internal view returns (bool) {
        uint256 bookLength = config.constituents.length;
        address[] memory tokens = new address[](bookLength);

        for (uint256 i; i < bookLength; ++i) tokens[i] = config.constituents[i].token;
        (uint256[] memory prices, uint256 reservePrice) = IIndexOracle(config.indexOracle)._priceBook(tokens, config.reserveToken);
        
        require(prices.length == bookLength && reservePrice > 0, "badOracle");
        
        for (uint256 i; i < bookLength; ++i) require(prices[i] > 0, "badOracle");
        
        return true;
    }

    function createFund(
        FundConfig memory config,
        uint256 indexId,
        address hook,
        address poolManager,
        IERC721 managementNft,
        address auctioneer,
        IB20Factory b20Factory
    ) internal returns (address token) {
        bytes32 salt = keccak256(abi.encode(config.fundName, config.fundSymbol, indexId));
        bytes memory params = abi.encode(
            IB20Factory.B20AssetCreateParams({
                version: 1,
                name: config.fundName,
                symbol: config.fundSymbol,
                initialAdmin: address(this),
                decimals: 18
            })
        );
        token = b20Factory.createB20(IB20Factory.B20Variant.ASSET, salt, params, new bytes[](0));

        indexVault vault = new indexVault(
            hook, poolManager, address(this), managementNft, indexId, config, IB20(token), IDutchCoWAuctioneer(auctioneer)
        );
        IFundHook(hook).registerFund(computeKey(config, token, IHooks(hook)), address(vault));
        IB20(token).grantRole(keccak256("MINT_ROLE"), address(vault));
        IB20(token).grantRole(keccak256("BURN_ROLE"), address(vault));
        IB20(token).renounceLastAdmin();
    }

    function computeKey(FundConfig memory config, address indexToken, IHooks hook)
        internal
        pure
        returns (PoolKey memory poolKey)
    {
        Currency reserve = Currency.wrap(config.reserveToken);
        Currency index = Currency.wrap(indexToken);
        (Currency currency0, Currency currency1) =
            reserve < index ? (reserve, index) : (index, reserve);

        poolKey = PoolKey({
            currency0: currency0,
            currency1: currency1,
            fee: config.fee,
            tickSpacing: config.tickSpacing,
            hooks: hook
        });
    }    
}
