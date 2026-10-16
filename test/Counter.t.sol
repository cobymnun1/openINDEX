// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {OpenIndexFactory} from "../src/openIndexFactory.sol";
import {IB20Factory} from "base-std/interfaces/IB20Factory.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

contract ProjectSmokeTest is Test {
    OpenIndexFactory internal factory;

    function setUp() public {
        factory = new OpenIndexFactory(IPoolManager(address(0)), IB20Factory(address(0)));
    }

    function testFactoryDeploys() public {
        assertTrue(address(factory) != address(0));
    }
}
