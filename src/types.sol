// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

struct Constituent {
    address token;
    uint16 targetWeightBps;
    string name;
    string symbol;
}

    struct AuctionParams {
        address sellToken;
        address buyToken;
        uint256 sellAmount;
        uint256 maxAmount;
        address reciever;
        uint256 startBlock;
        uint32 validFor;
        uint32 slippageBPS;
    }

struct FundConfig {
    Constituent[] constituents;
    address reserveToken;
    uint16 minimumLiquidity;
    uint16 maxDeviationBps;
    uint16 reserveRatioBps;
    uint24 fee;
    int24 tickSpacing;
    address indexOracle;
    uint16 auctionOppBPS;
    uint16 auctionSlippageBps;
    uint16 auctionValidFor;
    uint16 minConstituentDeviationBps;
    bool registered;
    address routeProvider;
    string fundName;
    string fundSymbol;
}

struct fundBook {
    address[] tokens;
    uint256[] balances;
    uint256[] prices;
    address reserve;
    uint256 reserveBalance;
    uint256 reservePrice;
}

struct OpenIndex {
    address token;
    uint256 indexId;
}

struct openIndex {
    address token;
    uint256 indexId;
}

struct ReserveBand {
    uint256 bandMin;
    uint256 bandMax;
}

enum quoterRoute {
    UNSET,
    CHAINLINK,
    QUOTER
}

struct TokenPricing {
    quoterRoute route;
    address source;

}