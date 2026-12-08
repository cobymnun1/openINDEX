// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Base64} from "openzeppelin-contracts/contracts/utils/Base64.sol";
import {ERC721} from "openzeppelin-contracts/contracts/token/ERC721/ERC721.sol";
import {Strings} from "openzeppelin-contracts/contracts/utils/Strings.sol";

contract IndexManagerNFT is ERC721 {
    address public immutable factory;

    mapping(uint256 => uint256) public indexIdOf;
    mapping(uint256 => string) public indexNameOf;

    modifier onlyFactory() {
        require(msg.sender == factory, "OnlyFactory");
        _;
    }

    constructor(address factory_) ERC721("Index Management Token", "IMT") {
        factory = factory_;
    }

    function mintManager(address recipient, uint256 indexId, string calldata indexName)
        external
        onlyFactory
        returns (uint256 NFTid)
    {
        NFTid = indexId;
        indexIdOf[NFTid] = indexId;
        indexNameOf[NFTid] = string.concat(indexName, " Management");

        _safeMint(recipient, NFTid);
        return NFTid;
    }

    function tokenURI(uint256 NFTid) public view override returns (string memory) {
        _requireOwned(NFTid);

        string memory json = string.concat(
            '{"name":"',
            indexNameOf[NFTid],
            '","attributes":[{"trait_type":"Index ID","value":"',
            Strings.toString(indexIdOf[NFTid]),
            '"}]}'
        );

        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }
}
