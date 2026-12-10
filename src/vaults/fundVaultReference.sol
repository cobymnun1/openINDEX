// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {fundBook, ReserveBand} from "../types.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

// Reference for a vault for a fund that is not an index.
// openIndex deploys src/vaults/indexVault.sol. This file is the outline, same idea as IndexOracleReference.
// The hook calls FundVault on the vault registered for the pool. It does not know what kind of fund this is.
// Your quote, your mint, and your rebalance go inside these functions. Do not change the signatures.

// These are the calls. The hook has no second callback.
// _minimumLiquidity and anything else you add stay off this interface. The hook does not call them.

interface FundVault {
    function _buyQuoter(uint256 amountIn) external returns (uint256 tokensOut, uint256 AUM, fundBook memory book);
    function _sellQuoter(uint256 amountIn) external returns (uint256 tokensOut, uint256 AUM, fundBook memory book);
    function _burp(uint256 amount, uint256 AUM, fundBook memory book) external;
    function _refill(uint256 amount, uint256 AUM, fundBook memory book) external;
    function _quoteReserveBand(uint256 AUM, uint256 reservePrice) external view returns (ReserveBand memory band, uint256 targetReserve);
    function _reserveToken() external view returns (address);
    function _buy(uint256 tokensOut) external;
    function _sell(uint256 tokensIn, uint256 reserveOut) external;
}

// The other currency in the pool. _buy mints it to poolManager. _sell burns it off this vault.
// After a sell the hook reads totalSupply on the token itself, so the token has to have that function.

interface IFundToken {
    function mint(address to, uint256 amount) external;
    function burn(uint256 amount) external;
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
}

contract fundVault is FundVault, ReentrancyGuard {

    address public immutable hook;
    address public immutable poolManager;
    IERC721 public immutable managementNft;
    uint256 public immutable fundId;
    IFundToken public immutable fundToken;
    address public immutable reserveToken;

    error NotManager();
    error NotHook();

    // Holder of this NFT id is the manager. The hook does not read the NFT and does not check it.
    // Transferring the token is what moves the manager. Do not invent a second admin shape.

    modifier onlyManager() {
        if (managementNft.ownerOf(fundId) != msg.sender) revert NotManager();
        _;
    }

    // The hook is the caller of every function on FundVault.

    modifier onlyHook() {
        if (msg.sender != hook) revert NotHook();
        _;
    }

    // Sets the hook that calls this vault, the poolManager the shares settle against, the management NFT, and the fund id.
    // Your factory calls registerFund on the hook with this vault. This vault does not register itself.
    // That call only succeeds for the factory the hook was deployed with.

    constructor(
        address _hook,
        address _poolManager,
        IERC721 _managementNft,
        uint256 _fundId,
        IFundToken _fundToken,
        address _reserveToken
    ) {
        hook = _hook;
        poolManager = _poolManager;
        managementNft = _managementNft;
        fundId = _fundId;
        fundToken = _fundToken;
        reserveToken = _reserveToken;
    }

    // Your settings live behind onlyManager. The hook never calls them.

    function updateConfig() external onlyManager {
        // your fund's config goes here
    }

    // The pool currency that is not the shares. The hook uses this to tell a buy from a sell.
    // Buy means the swapper paid this token. Sell means the swapper paid the shares.

    function _reserveToken() external view onlyHook returns (address) {
        return reserveToken;
    }

    // Both quoters return this. The hook does not call it.
    // tokens, balances, and prices are whatever this fund holds. Empty arrays are fine if it holds nothing else.
    // The arrays have to be real arrays. An unset array is a zero pointer and the hook's stash will read the wrong memory.
    // reserve is the reserve token. reservePrice is value per raw reserve token, same unit as AUM.
    // The hook reads reserve and reservePrice. It passes the arrays back to you on _burp and _refill.
    // Field order is fixed. The hook stores the book by word offset. Do not reorder it.
    // Build it once per quote. The band is handed the AUM the hook already adjusted. Do not price the assets again in there.

    function buildBook() internal view returns (fundBook memory book, uint256 AUM) {
        book.tokens = new address[](0);
        book.balances = new uint256[](0);
        book.prices = new uint256[](0);
        book.reserve = reserveToken;
        book.reserveBalance = IERC20(reserveToken).balanceOf(address(this));
        // your prices, reservePrice, and AUM go here
    }

    // Called before the hook takes reserve. amountIn is reserve after the protocol fee. The fee never lands here.
    // Return the shares that reserve buys, AUM before this swap, and the book.
    // The hook adds amountIn * book.reservePrice to your AUM after settle. Leave the deposit out of this quote.
    // The reserve from this swap is not in the balance yet.

    function _buyQuoter(uint256 amountIn) external onlyHook returns (uint256 tokensOut, uint256 AUM, fundBook memory book) {
        (book, AUM) = buildBook();
        // tokensOut is your share count for amountIn
    }

    // The reserve is already on this vault. Mint tokensOut to poolManager. The hook settles that mint.
    // The shares have to land on poolManager. That balance is what the swapper receives.
    // A first-mint lock or any extra mint is your fund. The hook only settles the poolManager balance.
    // nonReentrant because this moves tokens.

    function _buy(uint256 tokensOut) external onlyHook nonReentrant {
        fundToken.mint(poolManager, tokensOut);
    }

    // Called before the hook takes shares. amountIn is shares after the protocol fee.
    // Return the reserve you will pay, AUM before this swap, and the book.
    // The hook does its own AUM subtraction after you burn. This quote stays the pre-swap number.
    // The shares from this swap are not on the vault yet.

    function _sellQuoter(uint256 amountIn) external onlyHook returns (uint256 tokensOut, uint256 AUM, fundBook memory book) {
        (book, AUM) = buildBook();
        // tokensOut is the reserve you pay for amountIn shares
    }

    // The shares are already on this vault. tokensIn is the amount the hook took, after the protocol fee.
    // Burn tokensIn. The hook adds that same amount back onto totalSupply for its AUM math.
    // Burn a different amount and the band gets the wrong AUM.
    // Transfer reserveOut of the reserve token to poolManager. The hook settles that transfer.
    // A transfer to the user instead of poolManager breaks the swap.

    function _sell(uint256 tokensIn, uint256 reserveOut) external onlyHook nonReentrant {
        require(fundToken.balanceOf(address(this)) >= tokensIn, "sellNotRecieved");
        fundToken.burn(tokensIn);
        IERC20(reserveToken).transfer(poolManager, reserveOut);
    }

    // Called on every swap with the post-swap AUM and the reserve price from your book.
    // Return the reserve balance you want, and the band around it, in reserve tokens.
    // The hook reads the live reserve with balanceOf(this). It does not use book.reserveBalance for the check.
    // Inside the band, including the ends, it does nothing.
    // Over bandMax it calls _burp with currentReserve - targetReserve. Under bandMin it calls _refill with targetReserve - currentReserve.
    // That amount is the gap to your target, not the gap to the band edge. One balance cannot be both. It never calls both.
    // Keep targetReserve inside the band or the subtraction underflows.
    // If this fund does not rebalance, return a band the live balance is always inside and leave _burp and _refill empty.
    // An empty band is 0, 0. Any reserve above zero will call _burp.

    function _quoteReserveBand(uint256 AUM, uint256 reservePrice) external view onlyHook returns (ReserveBand memory band, uint256 targetReserve) {
        // your target reserve and the band around it go here
    }

    // amount is reserve tokens above your target. AUM and book are the post-swap stash.
    // This is the rebalance when the vault holds too much reserve.
    // The index sells reserve for its other assets. You do whatever this fund does.

    function _burp(uint256 amount, uint256 AUM, fundBook memory book) external onlyHook nonReentrant {
        // your long-reserve rebalance goes here
    }

    // amount is reserve tokens you are short of your target.
    // This is the rebalance when the vault holds too little reserve.
    // The index sells its other assets for reserve. You do whatever this fund does.

    function _refill(uint256 amount, uint256 AUM, fundBook memory book) external onlyHook nonReentrant {
        // your short-reserve rebalance goes here
    }
}
