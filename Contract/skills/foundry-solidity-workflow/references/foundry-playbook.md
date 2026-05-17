# Foundry Playbook

## Core Commands

- Build: `forge build`
- Run all tests: `forge test`
- Run one test by name: `forge test --match-test <pattern>`
- Run one test contract: `forge test --match-contract <pattern>`
- Increase logs: `forge test -vvv`
- Maximum verbosity: `forge test -vvvv`
- Format check: `forge fmt --check`
- Gas snapshot: `forge snapshot`
- Coverage (if configured): `forge coverage`

## Fast Debug Loop

1. Reproduce with the narrowest possible `--match-test` selector.
2. Add `-vvv` and inspect call traces and revert reasons.
3. Compare fixture setup against the contract preconditions.
4. Confirm expected events, custom errors, and state transitions.
5. Add a regression test for the exact failing scenario.

## Common Failure Categories

- Setup mismatch:
  - Wrong actor (`vm.prank`) or missing setup call.
  - Incorrect initial balances, approvals, or ownership.
- Assertion mismatch:
  - Expected revert selector differs from actual custom error.
  - Event fields or indexed topics mismatch.
- Logic defect:
  - Missing input validation.
  - Incorrect math/order of operations.
  - Missing authorization guard.

## Security Checklist

- Access control
  - Validate each privileged function has intended guard.
  - Add negative tests for unauthorized callers.
- External interactions
  - Check reentrancy exposure around external calls.
  - Confirm pull over push payout pattern when applicable.
- Accounting
  - Verify totals remain conserved across mint or burn flows.
  - Ensure debt or collateral invariants are test-covered.
- Oracle and pricing
  - Handle stale or invalid oracle data where relevant.
  - Protect against unsafe decimals assumptions.

## Test Hygiene

- Prefer explicit test names that describe behavior.
- Keep each test focused on one behavior or edge case.
- Use shared helpers for repetitive setup.
- Avoid hidden global state coupling across tests.
- Add fuzz tests for arithmetic and boundary-heavy code paths.

## Completion Gate

Before handoff, run:

1. `forge fmt --check`
2. `forge build`
3. `forge test`
4. `forge snapshot` (if project tracks gas snapshots)

If the suite is large, run focused checks during iteration and full checks before final delivery.
