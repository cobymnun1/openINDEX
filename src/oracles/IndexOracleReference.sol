// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {AggregatorV3Interface as IChainlinkFeed} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {PoolId} from "v4-core/types/PoolId.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

interface IfundOracle {
    function _getAUM(PoolId poolId) external view returns (uint256 AUM, uint256 reservePrice);

    function _priceBook(address[] calldata tokens, address reserve)
        external
        view
        returns (uint256[] memory prices, uint256 reservePrice);
}

interface IIndexHook {
    function getBook(PoolId poolId) external view returns (address[] memory tokens, address reserve);
}

contract IndexOracle {

    IIndexHook public immutable hook;
    IERC721 public immutable managementNft;
    uint256 public immutable nftId;
    address public immutable deployer;

    error NotIndexOwner();
    error TokenAlreadyRegistered();
    error BadRoute();

    // Defines fund owner for add/remove tracked token authority.
    // deployer is checked first so feeds can be registered before the management NFT is minted.
    // ownerOf reverts until that mint. After it, the holder is also the manager.

    modifier onlyManager() {
        if (msg.sender != deployer && managementNft.ownerOf(nftId) != msg.sender) revert NotIndexOwner();
        _;
    }

    // Constructor sets the associated hook contract, managment NFT contract, and the fund id.
    // deployer is msg.sender.

    constructor(address hook_, IERC721 managementNft_, uint256 IID) {
        hook = IIndexHook(hook_);
        managementNft = managementNft_;
        nftId = IID;
        deployer = msg.sender;
    }


    // The following enum defines a given token's pricing mechanism
    // Developers are free to name any route they wish and implement an adapter in _getPriceToken
    // Routes should generally be treated as immutable as enum itself is mutable but adapter logic is not

    enum Route {
        UNSET,
        CHAINLINK,
        OTHER
    }

    // Different routes need different data, this is an example for chainlink that only needs an updatedAt
    // I wrote it as a struct cause other pricing mechnisms may need multiple property value
    
    struct RouteProperties {
        uint256 minUpdatedAt;
        uint8 tokenDecimals;
    }

    struct TokenPricing {
        Route route;
        address source;
        RouteProperties properties;
    }

    // Defines trackedTokens list 
 
    mapping(address token => TokenPricing) public tokensPriced; 

    // Since assets can be added and removed from indexes, assets priced by your oracle should be manageable as well.
    // It is not recommended to use a static or immutable tracked tokens list 
    // Reserve Token is registered the same as a consituent, the distinction does not matter for pricing

    function _trackToken(address token, Route route, address source, RouteProperties calldata properties) external onlyManager {
        require(tokensPriced[token].source == address(0), "Already registered");
        require(source != address(0) && route != Route.UNSET, "bad route");

        tokensPriced[token] = TokenPricing({
            route: route,
            source: source,
            properties: RouteProperties({
                minUpdatedAt: properties.minUpdatedAt,
                tokenDecimals: IERC20Metadata(token).decimals()
            })
        });
    }

    // It is not recommended to allow your oracle to price assets not actively tracked by the fund and thus subsequently
    // recommended for developers to implement the following function to remove an asset from the tracked tokens list
    
    function _untrackToken(address token) external onlyManager {
        require(tokensPriced[token].source != address(0), "not registered");
        delete tokensPriced[token];
    }

    // get total assets under managment value in x currency - i.e. constiuent[i] * balance[i] + reserveBalance * reservePrice

    function _getAUM(PoolId poolId) public view returns (uint256 AUM, uint256 reservePrice) {
        (address[] memory tokens, address reserve) = hook.getBook(poolId);
        uint256 constituentTotalValue;
    
        for (uint256 i; i < tokens.length; ++i) {
            constituentTotalValue += _getPriceToken(tokens[i]) * IERC20(tokens[i]).balanceOf(address(hook));
        }

        reservePrice = _getPriceReserve(reserve);
        AUM = constituentTotalValue + IERC20(reserve).balanceOf(address(hook)) * reservePrice;
    }

    // Takes address array and returns prices for each token included 

    function _priceBook(address[] calldata tokens, address reserve) public view returns (uint256[] memory prices, uint256 reservePrice) {
        prices = new uint256[](tokens.length);

        for(uint256 i = 0; i < tokens.length; ++i) {
            prices[i] = _getPriceToken(tokens[i]);
        }
        reservePrice = _getPriceReserve(reserve);
    }

    // This is where you put all your quoting logic, whether it be chainlink, a quoter, or whatever you want
    // you just have to wrap the output as uint256 price 

    function _getPriceToken(address token) internal view returns(uint256 price) {
        require(tokensPriced[token].source != address(0), "not registered");
        if (tokensPriced[token].route == Route.CHAINLINK) {
            price = adapterChainlink(
                tokensPriced[token].source,
                tokensPriced[token].properties.minUpdatedAt,
                tokensPriced[token].properties.tokenDecimals
            );
        }
        if (tokensPriced[token].route == Route.OTHER) {
            // Youre other adapter functions go here, one if per adapter
        }
    } 

    // Pricing function for reserve just wraps _getPriceToken. It stays internal so _priceBook can call it.
    
    function _getPriceReserve(address reserve) internal view returns (uint256 reservePrice) {
        reservePrice = _getPriceToken(reserve);
    }

    // Chainlink quotes one whole token. The hook multiplies that price by raw balance.
    // Scale to 36 before dividing by token decimals or an 18 decimal token rounds to the nearest dollar.
    // AUM and reservePrice are the same scale, so the 36 is not a second unit. 
    
    function adapterChainlink(address dataFeed, uint256 minUpdatedAt, uint8 tokenDecimals) internal view returns (uint256 price) {
        (, int256 answer, , uint256 updatedAt, ) = IChainlinkFeed(dataFeed).latestRoundData();
        require(answer > 0 && block.timestamp - updatedAt <= minUpdatedAt, "Bad Quote");
        price = uint256(answer) * 10 ** (36 - uint256(IChainlinkFeed(dataFeed).decimals())) / 10 ** uint256(tokenDecimals);
    }
    
    // fetch price from quoter example (uniswap v3)

    function otherAdapter() internal view returns(uint256 price) {
        // your logic for other pricing mechanisms goes here  
    }
}
