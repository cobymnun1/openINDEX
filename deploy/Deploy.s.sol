// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {HookMiner} from "../lib/v4-periphery/test/shared/HookMiner.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {fundHook} from "../src/fundHook.sol";
import {IndexOracle} from "../src/oracles/IndexOracle.sol";
import {IndexManagerNFT} from "../src/nft/IndexManagerNFT.sol";
import {OpenIndexFactory} from "../src/openIndexFactory.sol";
import {IOpenIndexHook} from "../src/interfaces.sol";

/// @notice Hook, the index-0 oracle, and the manager NFT.
///         Signs with the Foundry keystore account (`forge script --account`), not a raw key.
contract DeployHookOracleNft is Script {
    address internal constant FEE = 0x785fAA8D709D7CaAD63d5FbDB750D4a22600d30d;

    function run() external {
        address me = msg.sender;
        address poolManager = vm.envAddress("POOL_MANAGER");
        uint256 nonce = vm.getNonce(me);

        // CREATE2 still spends an EOA nonce. Oracle is the next create. NFT is the one after that.
        // Factory is the first create of the next script.
        address predictedNft = vm.computeCreateAddress(me, nonce + 2);
        address predictedFactory = vm.computeCreateAddress(me, nonce + 3);

        uint160 flags = uint160(
            Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_SWAP_FLAG | Hooks.AFTER_SWAP_FLAG
                | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG
        );
        bytes memory args = abi.encode(IPoolManager(poolManager), predictedFactory, uint256(0), FEE);
        address create2Deployer = 0x4e59b44847b379578588920cA78FbF26c0B4956C;
        (address mined, bytes32 salt) = HookMiner.find(create2Deployer, flags, type(fundHook).creationCode, args);

        vm.startBroadcast();
        fundHook hook = new fundHook{salt: salt}(IPoolManager(poolManager), predictedFactory, 0, FEE);
        require(address(hook) == mined, "hook address");
        IndexOracle oracle = new IndexOracle(address(hook), IERC721(predictedNft), 0);
        IndexManagerNFT nft = new IndexManagerNFT();
        vm.stopBroadcast();

        require(address(nft) == predictedNft, "nft address");
        require(hook.factory() == predictedFactory, "factory pointer");
        require(hook.protocolFeeAddress() == FEE, "fee address");
        require(hook.protocolFee() == 0, "fee rate");

        console.log("HOOK", address(hook));
        console.log("INDEX_ORACLE", address(oracle));
        console.log("MANAGER_NFT", address(nft));
        console.log("PREDICTED_FACTORY", predictedFactory);
        console.log("FACTORY_NONCE", vm.getNonce(me));
        console.log("FEE_ADDRESS", FEE);

        vm.writeFile(
            "deploy/addresses.env",
            string.concat(
                "HOOK=", vm.toString(address(hook)),
                "\nINDEX_ORACLE=", vm.toString(address(oracle)),
                "\nMANAGER_NFT=", vm.toString(address(nft)),
                "\nPREDICTED_FACTORY=", vm.toString(predictedFactory),
                "\nFACTORY_NONCE=", vm.toString(vm.getNonce(me)),
                "\nFEE_ADDRESS=", vm.toString(FEE),
                "\n"
            )
        );
    }
}

/// @notice Factory, then the one-time setFactory on the NFT.
///         Do not send any other transaction from this account between the two scripts.
contract DeployFactory is Script {
    function run() external {
        address me = msg.sender;
        uint256 nonce = vm.getNonce(me);
        uint256 expected = vm.envUint("FACTORY_NONCE");
        require(nonce == expected, "account nonce moved");

        vm.startBroadcast();
        OpenIndexFactory factory = new OpenIndexFactory(
            vm.envAddress("INDEX_ORACLE"),
            IPoolManager(vm.envAddress("POOL_MANAGER")),
            IB20Factory(vm.envAddress("B20_FACTORY")),
            IOpenIndexHook(vm.envAddress("HOOK")),
            vm.envAddress("MANAGER_NFT"),
            vm.envAddress("AUCTIONEER")
        );
        IndexManagerNFT(vm.envAddress("MANAGER_NFT")).setFactory(address(factory));
        vm.stopBroadcast();

        require(address(factory) == vm.envAddress("PREDICTED_FACTORY"), "factory address");
        require(fundHook(vm.envAddress("HOOK")).factory() == address(factory), "hook factory");
        require(IndexManagerNFT(vm.envAddress("MANAGER_NFT")).factory() == address(factory), "nft factory");
        console.log("FACTORY", address(factory));
    }
}
