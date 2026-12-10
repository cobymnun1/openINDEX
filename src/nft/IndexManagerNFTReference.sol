// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Base64} from "openzeppelin-contracts/contracts/utils/Base64.sol";
import {ERC721} from "openzeppelin-contracts/contracts/token/ERC721/ERC721.sol";
import {Strings} from "openzeppelin-contracts/contracts/utils/Strings.sol";

// Reference for a management NFT for a fund that is not an index.
// openIndex deploys src/nft/IndexManagerNFT.sol. This file is the outline, same idea as IndexOracleReference.
// Your vault stores this address and checks ownerOf(indexId). The hook does not hold the NFT and does not check it.
// Do not invent a second admin shape. Transferring the token is what moves the manager.

// The factory imports this NFT, so this NFT cannot import the factory.
// One view is enough. openIndex reads indexTokens. Your factory can expose the address this metadata should show.

interface IIndexTokens {
    function indexTokens(uint256 indexId) external view returns (address);
}

contract IndexManagerNFT is ERC721 {
    // factory is set once, after the factory is deployed. It cannot be immutable.
    // An immutable factory needs the factory address in this constructor, and the factory constructor needs this address.
    // deployer is the address that deployed this NFT. That address is the only caller of setFactory.

    address public factory;
    address public immutable deployer;

    // indexId is the token id. Do not make the token id something other than indexId.
    // The vault and the oracle key admin off that id.
    // fundNameOf is written once at mint. The holder cannot change it.
    // titleOf and imageOf are display. The current holder writes them.
    // Another fund can store different fields next to these.

    mapping(uint256 => string) public fundNameOf;
    mapping(uint256 => string) public titleOf;
    mapping(uint256 => string) public imageOf;

    // Factory is the only minter. setFactory points this NFT at the factory that deploys your fund, not the hook.
    // A second factory cannot mint on this deployment. That is the point. One shared NFT per fund type.

    modifier onlyFactory() {
        require(msg.sender == factory, "OnlyFactory");
        _;
    }

    // Name and symbol are the collection. openIndex uses Index Management Token / IMT.
    // Developers are free to name their own. The vault never reads the name, it reads ownerOf.
    // Deploy this NFT first. deployer is msg.sender.

    constructor() ERC721("Index Management Token", "IMT") {
        deployer = msg.sender;
    }

    // Deploy the factory second, then call this once with its address.
    // The caller has to be deployer. A second call reverts. address(0) reverts.
    // After this, factory never changes. Mint stays closed until this is set.

    function setFactory(address factory_) external {
        require(msg.sender == deployer, "NotDeployer");
        require(factory == address(0), "FactorySet");
        require(factory_ != address(0), "ZeroAddress");
        factory = factory_;
    }

    // Mints indexId to the fund creator. The ERC721 token id is indexId.
    // fundName is whatever that fund calls itself. openIndex passes config.fundName and appends " Management".
    // ERC721 already has transferFrom and safeTransferFrom. A Safe or other wrapper holds this.
    // Do not write a second transfer. Do not burn it later. Admin moves by sending the token.

    function mintManager(address recipient, uint256 indexId, string calldata fundName)
        external
        onlyFactory
        returns (uint256)
    {
        fundNameOf[indexId] = string.concat(fundName, " Management");

        _safeMint(recipient, indexId);
        return indexId;
    }

    // Holder of this token id sets the display fields. ownerOf is the check.
    // An approved operator cannot call this. Transferring the token transfers the right to overwrite title and image.
    // A quote or a backslash in either string breaks the JSON in tokenURI. The fund name has the same limit.

    function setMetadata(uint256 indexId, string calldata title, string calldata image) external {
        require(ownerOf(indexId) == msg.sender, "NotManager");
        titleOf[indexId] = title;
        imageOf[indexId] = image;
    }

    // Wallet metadata. name and the index token are written by the contract.
    // title and image are whatever the holder last saved.
    // The index token is read from the factory when a wallet calls this. It is not stored on this NFT.
    // You just have to keep a data uri the wallet can read.
    // Another fund type adds its own mapping and concatenates it into this JSON. One field per fact a wallet should show.

    function tokenURI(uint256 indexId) public view override returns (string memory) {
        _requireOwned(indexId);

        string memory json = string.concat(
            '{"name":"',
            fundNameOf[indexId],
            '","image":"',
            imageOf[indexId],
            '","attributes":[{"trait_type":"Title","value":"',
            titleOf[indexId],
            '"},{"trait_type":"Index token","value":"',
            Strings.toHexString(IIndexTokens(factory).indexTokens(indexId)),
            '"}]}'
        );

        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }
}
