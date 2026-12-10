# Integrating LMSR

## From Solidity

```solidity
import {LMSRHook} from "lmsr/src/hooks/LMSRHook.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";

// Constructor: LMSRHook(poolManager, b, swapFeeBps, shareName, shareSymbol). Deploy it with script/Deploy.s.sol,
// which mines the CREATE2 salt for the 0x2a88 address bits and reads the four terms from the environment.
PoolKey memory key = PoolKey({
    currency0: currencyA,          // must sort below currency1
    currency1: currencyB,
    fee: 0,                        // the hook settles the whole swap; its swapFeeBps is the fee
    tickSpacing: 60,
    hooks: IHooks(address(hook))
});

poolManager.initialize(key, 1 << 96);   // the starting price is not read; the first deposit sets it

// Liquidity goes through the hook, not the PoolManager. Approve the hook for both tokens first.
hook.addLiquidity(BaseCustomAccounting.AddLiquidityParams({
    amount0Desired: 100e18, amount1Desired: 100e18, amount0Min: 0, amount1Min: 0,
    deadline: block.timestamp + 1 hours, tickLower: 0, tickUpper: 0, userInputSalt: bytes32(0)
}));
```

## From TypeScript

`@hookforge/sdk` is not published to npm. Build it from a clone of [HookForge](https://github.com/nirholas/hookforge) (`npm run build -w @hookforge/registry -w @hookforge/sdk`).

```ts
import {getHook, hookAddress, poolKeyFor, poolId} from "@hookforge/sdk";

const hook = getHook("lmsr");
const address = hookAddress("lmsr", 8453);              // Base
const key = poolKeyFor({
  hook: address,
  currencyA: USDC,
  currencyB: WETH,
  tickSpacing: 60,
});
console.log(poolId(key));
```

## Identifying the hook from an address

Any caller holding only a hook address can find out what it is, without a registry:

```solidity
IHookMetadata(hookAddress).hookName();   // "LMSR"
IHookMetadata(hookAddress).specURI();    // points at hook.json
```

The permission bits are in the address itself, so a caller can also decode what the hook participates in with no call at all:

```ts
import {permissionsOf} from "@hookforge/sdk";
permissionsOf(address);
```

## Things that will bite you

- **Deterministic addresses are not deployments.** An address published before a deploy is where the hook *will* be. There is no code at it until the deploy runs.

More at https://lmsr.pages.dev.
