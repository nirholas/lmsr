# LMSR

LMSR is a Uniswap v4 hook that replaces a pool's constant-product swap maths with Robin Hanson's logarithmic market scoring rule (LMSR) curve, and exposes the figure that rule is chosen for, `maxLoss()` = `b * ln(2)`, as an on-chain view a liquidity provider can read before depositing. It is **unaudited**.

- **Site:** https://lmsr.pages.dev
- **Contract:** [`src/hooks/LMSRHook.sol`](src/hooks/LMSRHook.sol)
- **Catalogue:** the [HookForge](https://hookforge.pages.dev) collection this hook was spun out of
- **Licence:** Apache-2.0

## What it does

| | |
| --- | --- |
| Curve | `exp(-reserve0 / b) + exp(-reserve1 / b) = k`. The price of currency0 in currency1 is `exp((reserve1 - reserve0) / b)`: one at equal reserves, lower as the pool fills with currency0. |
| Callbacks | `beforeInitialize`, `beforeAddLiquidity`, `beforeRemoveLiquidity`, `beforeSwap`, `beforeSwapReturnsDelta`. Flag mask `0x2a88`. |
| Fee | `swapFeeBps`, set in the constructor and immutable. It is taken from the curve's gross output (or added to an exact-output input) and stays in the reserves, so it accrues to every share. There is no protocol fee. |
| Where funds sit | In the hook, as ERC-6909 claims on the `PoolManager`. Liquidity providers hold an ERC-20 share token issued by the hook. |
| Pools served | Exactly one: the first pool initialized with this hook. A second `initialize` is rejected with `AlreadyInitialized()`. Deploy one hook per pool. |
| Liquidity | Through `addLiquidity` and `removeLiquidity` on the hook, not on the `PoolManager` (that reverts with `LiquidityOnlyViaHook()`). There are no ticks or ranges. |
| Admin | None. No owner, pause or upgrade path. `b` and the fee are immutable. |

## What it does not do

- **It does not guarantee a loss figure in value terms.** `maxLoss()` is `b * ln(2)`, Hanson's bound for a two-outcome market. In this pool it is the most of one currency that a pool starting at parity can give up. A pool that already holds more of a currency can give up more of it: the bound on one trade is `b * ln(1 + exp((reserveOut - reserveIn) / b))`.
- **It does not quote at every price.** Past a reserve difference of `40 * b` the curve reverts with `OutOfRange()`, and a trade that asks for more than the pool can give reverts with `InsufficientReserves()`.
- **It does not keep the price steady when liquidity changes.** The price depends on the reserve difference, not their ratio. A proportional deposit or withdrawal on a pool that is away from parity still moves the spot price, while shares are minted as in a constant-product pair.
- **It does not read the pool's starting price.** The `sqrtPriceX96` passed to `initialize` is not used. The first deposit sets the price through its two amounts.
- **It does not compare token values.** The reserves are raw token units on both sides, and `b` is in raw units too. Parity means equal raw amounts, which is only equal value for two tokens with the same decimals.
- **The pool's own fee is not what charges.** The hook settles the whole swap, so the fee on the `PoolKey` does not apply. The tests initialize with fee 0, and the hook's `swapFeeBps` is the fee.

## How it works

A constant-product provider's exposure has no upper bound. As the price moves, the position converges on holding only the losing side, and the loss against simply having held the two tokens grows without limit. Everyone knows this and nobody can quote it, because the answer depends on where the price goes and the curve quotes at every price there is.

Hanson's logarithmic market scoring rule was built for prediction markets: a market maker that will always quote, and whose total loss is bounded by a constant chosen when the market opens. The bound is the reason it is used. A bounded-loss maker must also be a bounded-*range* maker, so a pool on this curve stops quoting past a price.

This pool holds the invariant `exp(-reserve0 / b) + exp(-reserve1 / b) = k`, which prices currency0 in currency1 at `exp((reserve1 - reserve0) / b)`. The parameter `b` is depth and it is also the bound: larger `b` is flatter near parity and a wider quoting range, smaller `b` is a tighter market that gives up sooner. For an exact-input trade the curve gives `amountOut = b * ln(1 + exp((reserveOut - reserveIn) / b) * (1 - exp(-amountIn / b)))`, finite for every input, and the exact-output path inverts the same formula. The fixed-point maths resolves a quote to `b / 1e18` wei, so every trade concedes `8 * b / 1e18` wei (400 wei at `b = 50e18`) on each side to the pool: exact input is priced for that much less input and pays that much less out, exact output is priced for that much more output and charges that much more in. Rounding therefore never pays a trader, and selling an amount and buying it straight back always costs something, at any size up to the edge of the range. Both paths are covered by tests that check the quote against the spot price and the invariant on a pool that has been moved away from parity, and by a stateful invariant suite in `test/LMSRHook.invariant.t.sol`.

## Prior art

The scoring rule is Robin Hanson's, from prediction markets, where it is used as an automated market maker with a bounded subsidy. Constant-product and StableSwap curves are unbounded-range makers. Applying a bounded-loss scoring rule to a two-sided token pool, with the bound published as a view, is what this hook adds.

## Where it does not help

The range is finite by construction, so a pool whose true price leaves the band stops quoting on that side and holds the losing asset until the price returns; that is the bounded loss being collected, not a malfunction. It is the right curve for pairs expected to stay near a ratio and the wrong one for anything that can genuinely revalue. The maths runs through fixed-point exponentials, so a swap costs meaningfully more gas than constant product, and `b` is fixed at deployment: a pool that wants a different depth is a different pool.

## Using it

The constructor is `LMSRHook(IPoolManager poolManager, uint256 b, uint256 swapFeeBps, string name, string symbol)`.

| Argument | Unit and limits |
| --- | --- |
| `b` | Depth, in raw token units (the unit the reserves are counted in). `50e18` is 50 whole tokens of an 18-decimal token. Must be above zero, otherwise `InvalidB()`. `maxLoss()` is `b * ln(2)`. |
| `swapFeeBps` | Fee in basis points, below 10000, otherwise `InvalidFee()`. `30` is 0.30%. |
| `name`, `symbol` | The ERC-20 share token liquidity providers receive. |

Deploy it with the script (see Deploy below), which mines a CREATE2 salt for the `0x2a88` address bits and reads the four terms from the environment. Then initialize one pool and add liquidity through the hook:

```solidity
PoolKey memory key = PoolKey({
    currency0: currency0,   // sorts below currency1
    currency1: currency1,
    fee: 0,                 // the hook settles the whole swap; its swapFeeBps is the fee
    tickSpacing: 60,
    hooks: IHooks(address(hook))
});
poolManager.initialize(key, 1 << 96);   // the starting price is not read

IERC20(Currency.unwrap(currency0)).approve(address(hook), type(uint256).max);
IERC20(Currency.unwrap(currency1)).approve(address(hook), type(uint256).max);
hook.addLiquidity(BaseCustomAccounting.AddLiquidityParams({
    amount0Desired: 100e18,
    amount1Desired: 100e18,
    amount0Min: 0,
    amount1Min: 0,
    deadline: block.timestamp + 1 hours,
    tickLower: 0,           // unused by this hook
    tickUpper: 0,
    userInputSalt: bytes32(0)
}));
```

The first deposit mints `sqrt(amount0 * amount1)` shares, of which 1000 are locked in the hook for good, and its two amounts set the starting price (`100e18` against `100e18` starts at one). Later deposits are trimmed to the reserve ratio, mint pro rata shares to `msg.sender` and pay their pro rata slice of each reserve rounded up, so a deposit never dilutes the shares already issued. Read it with `maxLoss()`, `spotPrice()` (wad, reverts `NoReserves()` on an empty side), `quoteGross(zeroForOne, amountIn)` (before the fee) and `reserves()`.

## What it reverts with

v4 wraps a hook's reverts, so the `PoolManager` surfaces these inside its own wrapper error.

| Error | Meaning |
| --- | --- |
| `AlreadyInitialized()` | Hook was already initialized. |
| `AmountTooSmall()` | A deposit was too small to mint any shares, or a withdrawal too small to return anything. |
| `ERC20InsufficientAllowance(address,uint256,uint256)` | Indicates a failure with the `spender`’s `allowance`. Used in transfers. |
| `ERC20InsufficientBalance(address,uint256,uint256)` | Indicates an error related to the current `balance` of a `sender`. Used in transfers. |
| `ERC20InvalidApprover(address)` | Indicates a failure with the `approver` of a token to be approved. Used in approvals. |
| `ERC20InvalidReceiver(address)` | Indicates a failure with the token `receiver`. Used in transfers. |
| `ERC20InvalidSender(address)` | Indicates a failure with the token `sender`. Used in transfers. |
| `ERC20InvalidSpender(address)` | Indicates a failure with the `spender` to be approved. Used in approvals. |
| `ExpiredPastDeadline()` | A liquidity modification order was attempted to be executed after the deadline. |
| `InsufficientInitialLiquidity()` | The first deposit must exceed the permanently locked minimum. |
| `InsufficientReserves()` | The trade wants more than the curve will give up at any price. |
| `InvalidB()` | A liquidity parameter of zero would make the curve a step function. |
| `InvalidFee()` | A fee at or above the whole trade is not a fee. |
| `InvalidNativePayer(address)` | The native currency was settled on behalf of a `payer` other than the contract paying it. |
| `InvalidNativeValue()` | Native currency was not sent with the correct amount. |
| `LiquidityOnlyViaHook()` | Liquidity was attempted to be added or removed via the `PoolManager` instead of the hook. |
| `NoReserves()` | The pool holds nothing on one side, so there is no curve to quote against. |
| `OutOfRange()` | The reserves are too lopsided for the curve to quote. The difference exceeds `40 * b`. |
| `PoolNotInitialized()` | Pool was not initialized. |
| `SafeCastOverflowedIntToUint(int256)` | An int value doesn't fit in a uint of `bits` size. |
| `SafeCastOverflowedUintToInt(uint256)` | A uint value doesn't fit in an int of `bits` size. |
| `SafeERC20FailedOperation(address)` | An operation with an ERC-20 token failed. |
| `TooMuchSlippage()` | Principal delta of liquidity modification resulted in too much slippage. |

## The callbacks it claims

Uniswap v4 reads a hook's permissions from the low fourteen bits of its own address, which is why deploying one means mining a CREATE2 salt. This hook claims 5 of the fourteen:

- `beforeInitialize`
- `beforeAddLiquidity`
- `beforeRemoveLiquidity`
- `beforeSwap`
- `beforeSwapReturnsDelta`

Mask: `0x2a88`, so every deployment of this hook has an address ending in those bits.

## It says what it is, on-chain

Every hook in this family implements `IHookMetadata`: four view functions that let an indexer, a wallet, a router or an agent identify a hook from its address alone, with no registry in the loop.

```bash
cast call $HOOK "hookName()(string)"    # LMSR
cast call $HOOK "hookVersion()(string)" # 1.0.0
cast call $HOOK "specURI()(string)"     # the machine-readable manifest
cast call $HOOK "hookTags()(string[])"  # curve, custom-curve, bounded-loss, scoring-rule, no-admin
```

The manifest this repository ships as [`hook.json`](hook.json) is what `specURI()` points at.

## Build and test

```bash
git clone --recurse-submodules https://github.com/nirholas/lmsr
cd lmsr
forge build
forge test
```

Foundry (the tests here run on 1.10.1), Solidity 0.8.26, EVM version `cancun` (Uniswap v4 requires transient storage).

## Deploy

The script reads the pool's terms from the environment (see [`.env.example`](.env.example)). They are constructor arguments, so they fix the hook's address.

```bash
export PRIVATE_KEY=0x...
export LMSR_B=50000000000000000000      # 50e18, raw token units
export LMSR_SWAP_FEE_BPS=30             # 0.30%
export LMSR_SHARE_NAME="LMSR LP"
export LMSR_SHARE_SYMBOL="LMSR-LP"

# Dry run: mines the salt and prints the address without sending anything.
forge script script/Deploy.s.sol --rpc-url $RPC_URL

# For real.
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
```

Needs a funded deployer on the target chain. See [`docs/deploying.md`](docs/deploying.md).

## Status

**Unaudited.** Tested against a real `PoolManager` (22 tests, plus the deploy script run end to end), but no third party has reviewed it. No deployment is recorded in this repository: `hook.json` lists none. Read "what it does not do" and "where it does not help" before putting money behind it.

Not affiliated with Uniswap Labs.

## FAQ

### What is the LMSR hook for Uniswap v4?

It is a custom-curve hook that prices swaps with the logarithmic market scoring rule instead of constant product, for a single pool. The invariant is `exp(-reserve0 / b) + exp(-reserve1 / b) = k`, and `b` is fixed when the hook is deployed.

### What does `maxLoss()` return, and is it a guarantee?

It returns `b * ln(2)`, in raw units of either token. It is Hanson's worst-case figure for a two-outcome market and it is the most one currency a pool that starts at parity can give up. It is not a guarantee in dollar terms, and a pool already holding more of a currency can give up more of it. The tests pin both cases.

### How is it different from a constant-product pool?

A constant-product pool quotes at every price, and a provider's loss against holding grows without limit as the price runs away. This curve quotes a finite output however large the input, but only inside a bounded range: past a reserve difference of `40 * b` it reverts with `OutOfRange()`.

### How do I add or remove liquidity?

Call `addLiquidity` and `removeLiquidity` on the hook itself, after approving the hook for both tokens. Calling them on the `PoolManager` reverts with `LiquidityOnlyViaHook()`. Liquidity is fungible ERC-20 shares, with no ticks or ranges, and shares go to `msg.sender`, so a router that adds liquidity for someone receives the shares.

### Can one deployment serve several pools?

No. The hook binds to the first pool that initializes with it and rejects any other with `AlreadyInitialized()`. Deploy one hook per pool.

### Who sets the starting price?

The first deposit does, through the ratio of its two amounts, because the price is `exp((reserve1 - reserve0) / b)` of the reserves the hook holds. The `sqrtPriceX96` given to `initialize` is not read.

### Does `b` mean the same thing for tokens with different decimals?

`b` and the reserves are raw token units, and the curve prices at parity when the raw reserves are equal. Two tokens with different decimals therefore do not start at equal value at equal raw amounts. Pick `b` and the first deposit with that in mind.

### How do I deploy it?

Set `PRIVATE_KEY`, `LMSR_B`, `LMSR_SWAP_FEE_BPS`, `LMSR_SHARE_NAME` and `LMSR_SHARE_SYMBOL`, then run `forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast`. The script mines a CREATE2 salt so the address ends in the `0x2a88` flag bits. [`docs/deploying.md`](docs/deploying.md) has the rest.

### Is it audited, and who controls it?

It is unaudited. There is no owner, pause switch or upgrade path in the contract, and the depth and fee cannot change after deployment.

<!-- three.ws:growth -->
## More from the same author

- [All repositories by nirholas](https://github.com/nirholas/nirholas#readme): the full catalog, grouped by topic
- [three.ws](https://three.ws): the platform for 3D AI agents with Solana wallets, a skill marketplace and x402 payments
- Questions or ideas: [open an issue](https://github.com/nirholas/lmsr/issues) or [start a discussion](https://github.com/nirholas/lmsr/discussions)

<!-- /three.ws:growth -->

<!-- nirholas:watermark -->

---

<p align="center">
  Built by <a href="https://github.com/nirholas"><b>nirholas</b></a> · <a href="https://x.com/nichxbt">@nichxbt</a> · <a href="https://github.com/nirholas">github.com/nirholas</a>
</p>

<!-- /nirholas:watermark -->
