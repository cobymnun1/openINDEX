// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// @notice Sends StocksOnBase management NFT id 0 to the fee recipient.
contract SendManagerNft is Script {
    IERC721 internal constant NFT = IERC721(0xba01D14001c51D44AB63199A89F712F5F3F6f760);
    address internal constant TO = 0x785fAA8D709D7CaAD63d5FbDB750D4a22600d30d;

    function run() external {
        address from = msg.sender;
        require(NFT.ownerOf(0) == from, "not holder");
        vm.startBroadcast();
        NFT.safeTransferFrom(from, TO, 0);
        vm.stopBroadcast();
        console.log("sent NFT 0 to", TO);
    }
}
