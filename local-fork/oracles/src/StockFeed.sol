// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @notice Chainlink AggregatorV3-shaped feed. Eight decimals, one owner, answers stay positive.
contract StockFeed {
    uint8 public constant decimals = 8;
    string public description;
    uint256 public constant version = 1;

    address public owner;
    uint80 public roundId = 1;
    int256 public answer;
    uint256 public updatedAt;

    error NotOwner();
    error BadAnswer();

    constructor(string memory description_, int256 answer_) {
        if (answer_ <= 0) revert BadAnswer();
        owner = msg.sender;
        description = description_;
        answer = answer_;
        updatedAt = block.timestamp;
    }

    /// @dev Multicall3 calls this contract, so `msg.sender` is the multicall.
    ///      The anvil owner is still `tx.origin` for that one transaction.
    function setRound(int256 answer_) external {
        if (msg.sender != owner && tx.origin != owner) revert NotOwner();
        if (answer_ <= 0) revert BadAnswer();
        answer = answer_;
        updatedAt = block.timestamp;
        unchecked {
            roundId += 1;
        }
    }

    function latestRoundData()
        external
        view
        returns (uint80 roundId_, int256 answer_, uint256 startedAt_, uint256 updatedAt_, uint80 answeredInRound_)
    {
        return (roundId, answer, updatedAt, updatedAt, roundId);
    }

    function getRoundData(uint80 id)
        external
        view
        returns (uint80 roundId_, int256 answer_, uint256 startedAt_, uint256 updatedAt_, uint80 answeredInRound_)
    {
        require(id == roundId, "round");
        return (roundId, answer, updatedAt, updatedAt, roundId);
    }
}
