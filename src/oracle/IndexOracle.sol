// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Constituent} from "./types.sol";

interface IndexOracle {
    function _getAUM
    function _getPriceConstituent
    funciton _getPriceReserve
}


contract IndexOracle is 

    struct Token {
        address tokenAddress;
        string pricingFunction;
        bool active;    
    }
    
    Token[] public trackedTokens;     

    constructor(
        address hook,
        address managementNFT
    )
//register an asset for pricing 
function _trackToken(Constituent calldata token) external {
    (address tokenAddress, address tokenOracle) = token.token, token.oracle;
}

//remove an asset from pricing
function removeConstituent 





// get total assets under managment value in x currency - i.e. constiuent[i] * balance[i] + reserveBalance * reservePrice
function _getAUM(PoolId poolId) public view returns (uint256 AUM, unit256 reservePrice) {
    (address[] memory tokens, address reserve) = hook.getBook(poolId);
    uint256 constituentTotalValue;
    
    for (uint256 i; i < tokens.length; ++i) {
        constituentTotalValue += _getPriceConstituent(tokens[i]) * IERC20(tokens[i]).balanceOf(address(hook));
    }

    reservePrice = _getPriceReserve(book.reserve);
    AUM = constituentTotalValue + IERC20(reserve).balanceOf(address(hook)) * reservePrice;
}


function _priceBook(address[] tokens, address reserve) public view returns (uint256[] prices, uint256 reservePrice) {
    uint256[] prices = new uint256[](tokens.length);

    for(uint256 i = 0; i < tokens.length; ++i) {
        prices[i] = _getPriceConstituent(tokens[i]);
    }
    reservePrice = _getPriceReserve(reserve);
}

// price per token in currency x for a given constiuent
function _getPriceConstituent external view



// price per token in currency x for reserve token
function _getPriceReserve(address reserve) external view returns (uint256 reservePrice) {

}

    // Per token pricing functions //

    // fetch price from a chainlink oracle 
    function adapterChainlink(address calldata) internal view returns (int256) {
        (, int256 answer, , , ) = dataFeed.latestRoundData(); 
        return answer;
    }

// fetch price from an arbitrary quoter 
function adapterQuoter internal 


