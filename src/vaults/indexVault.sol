// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {AuctionParams, FundConfig, fundBook, ReserveBand, Auction} from "../types.sol";
import {IB20} from "base-std/interfaces/IB20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IIndexOracle} from "../oracles/IndexOracle.sol";

interface IDutchCoWAuctioneer {
    function predictEscrow(AuctionParams calldata params) external view returns (address escrow);
    function placeOrder(AuctionParams calldata params) external returns (bytes32 orderId);
}

interface FundVault {
    function _buyQuoter(uint256 amountIn) external returns (uint256 tokensOut, uint256 AUM, fundBook memory book);
    function _sellQuoter(uint256 amountIn) external returns (uint256 tokensOut, uint256 AUM, fundBook memory book);
    function _burp(uint256 amount, uint256 AUM, fundBook memory book) external;
    function _refill(uint256 amount, uint256 AUM, fundBook memory book) external;
    function _quoteReserveBand(uint256 AUM, uint256 reservePrice) external view returns (ReserveBand memory band, uint256 targetReserve);
    function _reserveToken() external view returns(address);
    function _buy(uint256 tokensOut) external;
    function _sell(uint256 tokensIn, uint256 reserveOut) external;
}

contract indexVault is ReentrancyGuard {

    address public immutable hook;
    address public immutable poolManager;
    address public immutable factory;
    IERC721 public immutable managementNft;
    uint256 public immutable fundID;
    IB20 public immutable fundToken;
    IDutchCoWAuctioneer public immutable auctioneer;
    FundConfig fundConfig;

    error NotManager();
    modifier onlyFactory() {
        if (msg.sender != factory) revert NotFactory();
        _;
    }

    modifier onlyHook() {
        if (msg.sender != hook) revert NotHook();
        _;
    }

    constructor(
        address _hook,
        address _poolManager,
        address _factory, 
        IERC721 _managementNft, 
        uint256 FID, 
        FundConfig memory _fundConfig,
        IB20 _fundToken,
        IDutchCoWAuctioneer _auctioneer) {
            hook = _hook;
            poolManager = _poolManager;
            factory = _factory;
            managementNft = _managementNft;
            fundID = FID;
            fundConfig = _fundConfig;
            fundToken = _fundToken;
            auctioneer = _auctioneer;
        }

    function updateConfig(FundConfig calldata config) external onlyManager {
        fundConfig = config; 
    }
    
    function _reserveToken() external view onlyHook returns (address) {
        return fundConfig.reserveToken;
    }

    function _minimumLiquidity() external view returns (uint256 minimum) {
        minimum = fundConfig.minimumLiquidity; 
    }

    mapping(address token => Auction) public escrowOf;

    //gets complete book and calculates Assets Under Managment value 

    function _getAUM() insternal returns (uint256 AUM, fundBook memory book) {
        book = writeBook();
        uint256 constituentTotalValue;
        uint256 reserveValue = book.reserveBalance * book.reservePrice;

        for (uint256 i; i < book.tokens.length; ++i) {
            Auction memory auction = escrowOf[book.tokens[i]];
            address held = auction.sellsReserve ? book.reserve : book.tokens[i];
            uint256 auctionBalance = auction.escrow == address(0) ? 0 : IERC20(held).balanceOf(auction.escrow);
        
            if (auction.escrow != address(0) && auctionBalance == 0) delete escrowOf[book.tokens[i]];
            else if (auction.sellsReserve) reserveValue += auction.sellAmount * book.reservePrice;

            uint256 balance = book.balances[i];
            if (!auction.sellsReserve && auctionBalance != 0) balance += auction.sellAmount;
            constituentTotalValue += balance * book.prices[i];
        }

        AUM = constituentTotalValue + reserveValue;
    }

    //Writes balances array internally and prices array via oracle to produce complete fund book

    function writeBook() internal view returns(fundBook memory book) {
        (book.tokens,) = getBook();
        uint256 _length = book.tokens.length;
        book.balances = new uint256[](_length);
        book.reserve = fundConfig.reserveToken;

        for (uint256 i = 0; i < _length; ++i) {
            book.balances[i] = IERC20(book.tokens[i]).balanceOf(address(this));
        }
        
        (book.prices, book.reservePrice) = IIndexOracle(fundConfig.indexOracle)._priceBook(book.tokens, book.reserve);
        book.reserveBalance = IERC20(fundConfig.reserveToken).balanceOf(address(this));
    }

    //Gets 'tokens' address array to seed fund book

    function getBook() public view returns(address[] memory tokens, address reserve) {
        uint256 bookLength = fundConfig.constituents.length;
        tokens = new address[](bookLength);
        for (uint256 i = 0; i < bookLength; ++i) {
            tokens[i] = fundConfig.constituents[i].token;
        }
        reserve = fundConfig.reserveToken;
    }

    function _quoteReserveBand(uint256 AUM, uint256 reservePrice) public view onlyHook returns (ReserveBand memory band, uint256 targetReserve) {   
        targetReserve = Math.mulDiv(fundConfig.reserveRatioBps, AUM, 10_000) / reservePrice;
        uint256 bandWidthDirectional = fundConfig.maxDeviationBps * targetReserve / 10_000;

        uint256 bandMax = targetReserve + bandWidthDirectional;
        uint256 bandMin = targetReserve - bandWidthDirectional;

        band = ReserveBand({
            bandMin: bandMin,
            bandMax: bandMax
        });   
    }

    // calculates target balance at currentAUM for each consitutuent base on book and returns an array of per token deltas for auctioneer to executes
    // treats deltas below minConstituentDeviationBps(currentBalance) as dust and fills 0 in their array entry 
     
    function calculateSwapAmounts(uint256 AUM, fundBook memory book) internal view returns (int256[] memory swapAmounts)
    {
        swapAmounts = new int256[](book.tokens.length);

        for (uint256 i; i < book.tokens.length; ++i) {
            uint256 targetValue = Math.mulDiv(AUM, fundConfig.constituents[i].targetWeightBps, 10_000);
            uint256 targetBalance = targetValue / book.prices[i];
            swapAmounts[i] = int256(targetBalance) - int256(book.balances[i]);
            uint256 current = book.balances[i];
            uint256 gap = targetBalance > current ? targetBalance - current : current - targetBalance;
            if (current != 0 && Math.mulDiv(gap, 10_000, current) < fundConfig.minConstituentDeviationBps) swapAmounts[i] = 0; 
        }
    }

    // Provides number of tokens to mint for specific amount of reserve currency provided.
    // If else exists for seeding on first buy.

    function _buyQuoter(uint256 amountIn) external onlyHook returns (uint256 _tokensOut, uint256 AUM, fundBook memory book) {
        (AUM, book) = _getAUM();
        uint256 supply = IB20(fundToken).totalSupply();
        if (supply == 0 ) _tokensOut = Math.mulDiv(amountIn, book.reservePrice, 1e18);
        else _tokensOut = Math.mulDiv(Math.mulDiv(amountIn, book.reservePrice, 1), supply, AUM);
        require(_tokensOut > 0, "ZERO_SHARES");
    } 

    function _buy(uint256 tokensOut) external onlyHook nonReentrant {
        if (fundToken.totalSupply() == 0) fundToken.mint(address(1), fundConfig.minimumLiquidity);
        fundToken.mint(poolManager, tokensOut);
    }

    function _sellQuoter(uint256 amountIn) public onlyHook returns (uint256 _tokensOut, uint256 AUM, fundBook memory book) {
        (AUM, book) = _getAUM();
        uint256 supply = IB20(fundToken).totalSupply();
        _tokensOut = Math.mulDiv(amountIn, AUM, supply) / book.reservePrice;
        require(_tokensOut > 0, "ZERO_SHARES");
        require(_tokensOut <= book.reserveBalance, "impactTooHigh");
    }

    function _sell(uint256 tokensIn, uint256 reserveOut) external onlyHook nonReentrant {
        require(IB20(fundToken).balanceOf(address(this)) >= tokensIn, "sellNotRecieved");
        fundToken.burn(tokensIn);
        IERC20(fundConfig.reserveToken).transfer(poolManager, reserveOut);
    }

    // Burp is called during a rebalance event in which reserves have exceeded target band
    // This executes via DutchCows, which places orders as Dutch auctions on CoW protocol via composable CoW
    // visit dutchcows.fyi for more info

    function _burp(uint256 amount, uint256 AUM, fundBook memory book) public onlyHook nonReentrant {
        int256[] memory swapAmounts = calculateSwapAmounts(AUM, book);

        uint256 overPriceBps = fundConfig.auctionOppBPS;
        AuctionParams memory _params = AuctionParams({
            sellToken: fundConfig.reserveToken,
            buyToken: address(0),
            sellAmount: 0,
            maxAmount: 0,
            reciever: address(this),
            startBlock: block.number,
            validFor: fundConfig.auctionValidFor,
            slippageBPS: fundConfig.auctionSlippageBps
        });

        for (uint256 i; i < book.tokens.length; ++i) {
            if (escrowOf[book.tokens[i]].sellAmount != 0 || swapAmounts[i] <= 0) continue;
            
            uint256 buy = uint256(swapAmounts[i]);
            _params.buyToken = book.tokens[i];
            _params.sellAmount = Math.mulDiv(buy, book.prices[i], book.reservePrice);
            _params.maxAmount = Math.mulDiv(buy, 10_000 + overPriceBps, 10_000);

            address escrow = auctioneer.predictEscrow(_params);
            IERC20(_params.sellToken).approve(escrow, _params.sellAmount);
            auctioneer.placeOrder(_params);
            escrowOf[book.tokens[i]] = Auction(escrow, _params.sellAmount, true);
        }
    }

    function _refill(uint256 amount, uint256 AUM, fundBook memory book) public onlyHook nonReentrant {
        int256[] memory swapAmounts = calculateSwapAmounts(AUM, book);

        uint256 overPriceBps = fundConfig.auctionOppBPS;
        AuctionParams memory _params = AuctionParams({
            sellToken: address(0),
            buyToken: fundConfig.reserveToken,
            sellAmount: 0,
            maxAmount: 0,
            reciever: address(this),
            startBlock: block.number,
            validFor: fundConfig.auctionValidFor,
            slippageBPS: fundConfig.auctionSlippageBps
        });

        for (uint256 i; i < book.tokens.length; ++i) {
            if (escrowOf[book.tokens[i]].sellAmount != 0 || swapAmounts[i] >= 0) continue;

            uint256 sell = uint256(-swapAmounts[i]);
            _params.sellToken = book.tokens[i];
            _params.sellAmount = sell;
            uint256 fairReserve = Math.mulDiv(sell, book.prices[i], book.reservePrice);
            _params.maxAmount = Math.mulDiv(fairReserve, 10_000 + overPriceBps, 10_000);

            address escrow = auctioneer.predictEscrow(_params);
            IERC20(_params.sellToken).approve(escrow, _params.sellAmount);
            auctioneer.placeOrder(_params);
            escrowOf[book.tokens[i]] = Auction(escrow, _params.sellAmount, false);
        }
    }
}