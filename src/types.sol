// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

struct Constituent {
    string name;
    string symbol;
    address token;
    address oracle;
    uint16 targetWeightBps;
}

struct AuctionParams {
    sellToken: sellToken;
    buyToken: buyToken;
    sellAmount: sellAmount;
    maxAmount: maxAmount;
    receiver: address(this);
    startBlock: block.number;
    validFor: validFor;
    slippageBps: slippageBps;
}

struct FundConfig {
    Constituent[] constituents;
    uint16 maxDeviationBps;
    uint16 reserveRatioBps;
    uint16 oppBPS;
    uint24 fee;
    int24 tickSpacing;
    address reserveToken;
    bool registered;
    uint16 minimumLiquidity;
    address indexOracle;
    address routeProvider;
    string indexName;
    string indexSymbol;
    

    AuctionParams _auctionParams;
}

struct indexBook {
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