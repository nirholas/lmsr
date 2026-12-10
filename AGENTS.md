# AGENTS.md

Operating notes for AI coding agents (Claude Code, Codex, Cursor, Copilot and others) working in this repository. Everything here is derived from the files actually in the tree, so trust it over guesses, and update it when the facts change.

## What this repository is

A Uniswap v4 hook that prices one pool with Hanson's logarithmic market scoring rule (LMSR) curve instead of constant product, and publishes b * ln(2) on-chain as maxLoss(). Solidity, Foundry, Apache-2.0, unaudited.

- Source: https://github.com/nirholas/lmsr
- Primary language: Solidity
- License: Apache License 2.0 (see the LICENSE file)

## Repository layout

- `src/hooks/LMSRHook.sol`: the hook (the curve, quotes, `maxLoss()`, `spotPrice()`).
- `src/base/ForgeCurveHook.sol`: share token and deposit and withdrawal accounting on top of OpenZeppelin's `BaseCustomCurve`.
- `src/base/ForgeMetadata.sol`, `src/interfaces/IHookMetadata.sol`: on-chain `hookName()`, `specURI()` and friends.
- `src/libraries/Chains.sol`: `PoolManager` address per chain id.
- `src/demo/`: demo token and router used by the local demo only.
- `test/LMSRHook.t.sol`, `test/DeployScript.t.sol`: Foundry tests; `test/utils/ForgeTest.sol` is the shared harness.
- `script/Deploy.s.sol` (mines a CREATE2 salt, reads `LMSR_B`, `LMSR_SWAP_FEE_BPS`, `LMSR_SHARE_NAME`, `LMSR_SHARE_SYMBOL`), `script/DeployLocal.s.sol` (anvil demo).
- `hook.json`: manifest the contract's `specURI()` points at. `docs/`: deploying and integrating notes.
- `web/`: static site source (`node web/build.mjs` writes `web/dist`, which is gitignored). `lib/`: git submodules.

## Setup

```bash
git clone --recurse-submodules https://github.com/nirholas/lmsr
```

There is no npm install step: `package.json` only wraps the site build and `forge`.

## Commands

| Task | Command |
|---|---|
| build contracts | `forge build` |
| test | `forge test` (Foundry, solc 0.8.26, EVM `cancun`) |
| build the site | `node web/build.mjs` |

## Rules specific to this repo

- The curve maths in `LMSRHook.sol` is covered by tests that compare a quote against the spot price and the invariant on a pool away from parity. Change the maths only with those passing.
- Constructor arguments are part of the CREATE2 address. A script that deploys with zeros reverts with `InvalidB()`, so keep `termsFromEnv()` and `.env.example` in step with the constructor.
- The hook serves one pool and has no owner, pause or upgrade path. Do not add one.

Run `forge test` before you consider a change finished. If a command fails on code you did not touch, say so in your report instead of silently skipping it.

## Conventions

- `.env` files are gitignored; never commit credentials, and read configuration from environment variables.
- Read the surrounding code before adding to it, and match its naming, file organisation and error-handling style.
- Keep `README.md` accurate: if a change alters behaviour, commands or configuration, update the docs in the same commit.
- Do not leave TODO comments, stub functions, placeholder data or commented-out code behind. Finish what you start or leave it out.
- Small, focused commits with a subject line that describes the change, not the act of committing.

## Where to raise things

- Bugs and feature requests: https://github.com/nirholas/lmsr/issues
- Questions and ideas: https://github.com/nirholas/lmsr/discussions
- Security issues: report privately at https://github.com/nirholas/lmsr/security/advisories/new, never in a public issue.
