// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @notice Sends the sender's whole STOK balance to the fee recipient.
contract SendStok is Script {
    IERC20 internal constant STOK = IERC20(0xb200000000000000000000e60Ed3D3087480e67a);
    address internal constant TO = 0x785fAA8D709D7CaAD63d5FbDB750D4a22600d30d;

    function run() external {
        require(block.chainid == 8453, "not Base");
        uint256 amount = STOK.balanceOf(msg.sender);
        require(amount > 0, "no STOK");
        vm.startBroadcast();
        require(STOK.transfer(TO, amount), "transfer");
        vm.stopBroadcast();
        console.log("sent STOK", amount);
        console.log("to", TO);
    }
}
