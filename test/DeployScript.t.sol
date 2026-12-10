// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {HookMiner} from "@uniswap/v4-periphery/test/shared/HookMiner.sol";

import {Chains} from "src/libraries/Chains.sol";
import {LMSRHook} from "src/hooks/LMSRHook.sol";
import {DeployLMSR} from "script/Deploy.s.sol";

/// @dev The deploy script must carry the pool's terms into the constructor. A script that deploys with zeros reverts
/// with `InvalidB()`, so nobody could ship this hook from the command in the README.
contract DeployScriptTest is Test {
    uint160 internal constant FLAGS = uint160(
        Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
            | Hooks.BEFORE_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG
    );

    function test_theScriptDeploysWithTheTermsFromTheEnvironment() public {
        // Mining a salt is a long view loop; the script's own run is not what this test measures.
        vm.pauseGasMetering();
        vm.chainId(Chains.BASE);
        vm.setEnv("LMSR_B", "50000000000000000000");
        vm.setEnv("LMSR_SWAP_FEE_BPS", "30");
        vm.setEnv("LMSR_SHARE_NAME", "LMSR LP");
        vm.setEnv("LMSR_SHARE_SYMBOL", "LMSR-LP");

        IPoolManager manager = Chains.poolManager(Chains.BASE);
        bytes memory args = abi.encode(manager, uint256(50e18), uint256(30), "LMSR LP", "LMSR-LP");
        (address predicted,) = HookMiner.find(Chains.CREATE2_DEPLOYER, FLAGS, type(LMSRHook).creationCode, args);

        new DeployLMSR().run();

        LMSRHook hook = LMSRHook(predicted);
        assertGt(predicted.code.length, 0, "the hook exists at the mined address");
        assertEq(hook.b(), 50e18, "with the depth parameter from LMSR_B");
        assertEq(hook.swapFeeBps(), 30, "and the fee from LMSR_SWAP_FEE_BPS");
        assertEq(hook.name(), "LMSR LP", "and the share token named from LMSR_SHARE_NAME");
        assertEq(hook.symbol(), "LMSR-LP", "and the share symbol from LMSR_SHARE_SYMBOL");
    }
}
