// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Base64} from "openzeppelin-contracts/contracts/utils/Base64.sol";
import {ERC721} from "openzeppelin-contracts/contracts/token/ERC721/ERC721.sol";
import {Strings} from "openzeppelin-contracts/contracts/utils/Strings.sol";

interface IIndexTokens {
    function indexTokens(uint256 indexId) external view returns (address);
}

contract IndexManagerNFT is ERC721 {
    address public factory;
    address public immutable deployer;

    mapping(uint256 => string) public fundNameOf;
    mapping(uint256 => string) public titleOf;
    mapping(uint256 => string) public imageOf;

    modifier onlyFactory() {
        require(msg.sender == factory, "OnlyFactory");
        _;
    }

    constructor() ERC721("Index Management Token", "IMT") {
        deployer = msg.sender;
    }

    // Deploy the factory second, then call this once with its address.
    function setFactory(address factory_) external {
        require(msg.sender == deployer, "NotDeployer");
        require(factory == address(0), "FactorySet");
        require(factory_ != address(0), "ZeroAddress");
        factory = factory_;
    }

    function mintManager(address recipient, uint256 indexId, string calldata fundName)
        external
        onlyFactory
        returns (uint256)
    {
        fundNameOf[indexId] = string.concat(fundName, " Management");

        _safeMint(recipient, indexId);
        return indexId;
    }

    function setMetadata(uint256 indexId, string calldata title, string calldata image) external {
        require(ownerOf(indexId) == msg.sender, "NotManager");
        titleOf[indexId] = title;
        imageOf[indexId] = image;
    }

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
