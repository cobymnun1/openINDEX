// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {stdJson} from "forge-std/StdJson.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {Constituent, FundConfig} from "../../src/types.sol";
import {indexVault} from "../../src/vaults/indexVault.sol";

/// @notice Sets StocksOnBase auctionValidFor to 900 blocks. Every other config field is the creation config.
///         The sender must hold management NFT 0. updateConfig replaces the whole struct and validates nothing,
///         so the script compares vault storage before and after and reverts, before broadcasting, if any
///         byte other than auctionValidFor would change.
contract UpdateAuctionWindow is Script {
    using stdJson for string;

    uint16 internal constant VALID_FOR = 900;

    indexVault internal constant VAULT = indexVault(0x3502dAde862A318945A40eE93796d8548b3aF324);
    IERC721 internal constant NFT = IERC721(0xba01D14001c51D44AB63199A89F712F5F3F6f760);
    address internal constant ORACLE = 0x34379042e32b55fBCA6a9502560148f8cA62d59d;
    address internal constant USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address internal constant AUCTIONEER = 0xE105d00b8E13Cb7f33Ea22cA2c2320f40A0E2c63;

    // fundConfig starts at slot 1: constituents length, then five packed slots.
    uint256 internal constant CONFIG_SLOT = 1;
    uint256 internal constant WINDOW_SLOT = 3;
    uint256 internal constant WINDOW_SHIFT = 192;
    uint256 internal constant N = 34;

    function run() external {
        require(block.chainid == 8453, "not Base");
        require(NFT.ownerOf(0) == msg.sender, "sender does not hold management NFT 0");

        FundConfig memory config = creationConfig();
        config.auctionValidFor = VALID_FOR;

        uint256 oldWindow = (uint256(vm.load(address(VAULT), bytes32(WINDOW_SLOT))) >> WINDOW_SHIFT) & 0xffff;
        require(oldWindow != VALID_FOR, "already set");
        bytes32[] memory before = snapshot();

        vm.startBroadcast();
        VAULT.updateConfig(config);
        vm.stopBroadcast();

        bytes32[] memory after_ = snapshot();
        uint256 windowIndex = WINDOW_SLOT - CONFIG_SLOT;
        for (uint256 i; i < before.length; ++i) {
            if (i == windowIndex) continue;
            require(before[i] == after_[i], "config differs from the live one");
        }
        uint256 mask = uint256(0xffff) << WINDOW_SHIFT;
        uint256 expected = (uint256(before[windowIndex]) & ~mask) | (uint256(VALID_FOR) << WINDOW_SHIFT);
        require(uint256(after_[windowIndex]) == expected, "window slot");

        console.log("auctionValidFor", oldWindow, "->", VALID_FOR);
    }

    function creationConfig() internal view returns (FundConfig memory config) {
        string memory json = vm.readFile("deploy/oracle/basestock.json");
        Constituent[] memory assets = new Constituent[](N);
        for (uint256 i; i < N; ++i) {
            string memory base = string.concat(".[", vm.toString(i), "]");
            string memory symbol = json.readString(string.concat(base, ".symbol"));
            require(bytes(symbol).length < 32, "long symbol");
            assets[i] = Constituent({
                token: json.readAddress(string.concat(base, ".token")),
                targetWeightBps: uint16(json.readUint(string.concat(base, ".weight"))),
                name: symbol,
                symbol: symbol
            });
        }
        config = FundConfig({
            constituents: assets,
            reserveToken: USDC,
            minimumLiquidity: 1000,
            maxDeviationBps: 3000,
            reserveRatioBps: 1000,
            fee: 0,
            tickSpacing: 60,
            indexOracle: ORACLE,
            auctionOppBPS: 500,
            auctionSlippageBps: 800,
            auctionValidFor: 75,
            minConstituentDeviationBps: 500,
            registered: false,
            routeProvider: AUCTIONEER,
            fundName: "StocksOnBase",
            fundSymbol: "STOK"
        });
    }

    /// Slots 1..6, then three slots per constituent at keccak256(1). Every string is under 32 bytes, so it is inline.
    function snapshot() internal view returns (bytes32[] memory out) {
        out = new bytes32[](6 + 3 * N);
        for (uint256 i; i < 6; ++i) {
            out[i] = vm.load(address(VAULT), bytes32(CONFIG_SLOT + i));
        }
        uint256 base = uint256(keccak256(abi.encode(CONFIG_SLOT)));
        for (uint256 i; i < 3 * N; ++i) {
            out[6 + i] = vm.load(address(VAULT), bytes32(base + i));
        }
    }
}
