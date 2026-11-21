// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

struct Constituent {
    string name;
    string symbol;
    address token;
    address oracle;
    uint256 targetWeight;
}

struct AuctionParams {
    sellToken: sellToken,
    buyToken: buyToken,
    sellAmount: sellAmount,
    maxAmount: maxAmount,
    receiver: address(this),
    startBlock: block.number,
    validFor: validFor,
    slippageBps: slippageBps
    
    // overPricePercentBPS
    uint256 oppBps;
}

struct FundConfig {
    bool registered;
    Constituent[] constituents;
    uint256 maxDeviationBps;
    uint256 reserveRatioBps;
    address reserveToken;
    address reserveOracle;
    address routeProvider;
    string indexName;
    string indexSymbol;
    uint24 fee;
    int24 tickSpacing;
    AuctionParams _auctionParams;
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