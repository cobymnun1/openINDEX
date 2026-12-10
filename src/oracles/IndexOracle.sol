// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {AggregatorV3Interface as IChainlinkFeed} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {PoolId} from "v4-core/types/PoolId.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

interface IIndexOracle {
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

    modifier onlyManager() {
        if (msg.sender != deployer && managementNft.ownerOf(nftId) != msg.sender) revert NotIndexOwner();
        _;
    }

    constructor(address hook_, IERC721 managementNft_, uint256 IID) {
        hook = IIndexHook(hook_);
        managementNft = managementNft_;
        nftId = IID;
        deployer = msg.sender;
    }

    enum Route {
        CHAINLINK
    }

    struct RouteProperties {
        uint256 minUpdatedAt;
        uint8 tokenDecimals;
    }

    struct TokenPricing {
        Route route;
        address source;
        RouteProperties properties;
    }

    mapping(address token => TokenPricing) public tokensPriced;

    function _trackToken(address token, Route route, address source, RouteProperties calldata properties) external onlyManager {
        require(tokensPriced[token].source == address(0), "Already registered");
        require(source != address(0), "bad route");
        tokensPriced[token] = TokenPricing({
            route: route, 
            source: source, 
            properties: RouteProperties({
                minUpdatedAt : properties.minUpdatedAt,
                tokenDecimals: IERC20Metadata(token).decimals()
                })
        });
    }

    function _untrackToken(address token) external onlyManager {
        require(tokensPriced[token].source != address(0), "not registered");
        delete tokensPriced[token];
    }

    function _priceBook(address[] calldata tokens, address reserve) public view returns (uint256[] memory prices, uint256 reservePrice) {
        prices = new uint256[](tokens.length);

        for(uint256 i = 0; i < tokens.length; ++i) {
            prices[i] = _getPriceToken(tokens[i]);
        }
        reservePrice = _getPriceReserve(reserve);
    }

    function _getPriceToken(address token) internal view returns(uint256 price) {
        require(tokensPriced[token].source != address(0), "not registered");
        price = adapterChainlink(
            tokensPriced[token].source, 
            tokensPriced[token].properties.minUpdatedAt, 
            tokensPriced[token].properties.tokenDecimals
        );
    } 

    function _getPriceReserve(address reserve) internal view returns (uint256 reservePrice) {
        reservePrice = _getPriceToken(reserve);
    }
    
    function adapterChainlink(address dataFeed, uint256 minUpdatedAt, uint8 tokenDecimals) internal view returns (uint256 price) {
        (, int256 answer, , uint256 updatedAt, ) = IChainlinkFeed(dataFeed).latestRoundData();
        require(answer > 0 && block.timestamp - updatedAt <= minUpdatedAt, "Bad Quote");
        price = uint256(answer) * 10 ** (36 - uint256(IChainlinkFeed(dataFeed).decimals())) / 10 ** uint256(tokenDecimals);
    }
}

