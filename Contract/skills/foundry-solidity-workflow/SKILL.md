---
name: foundry-solidity-workflow
description: Build, test, debug, and harden Solidity smart contract projects with Foundry. Use when Codex is working in a Foundry repository or receives requests about contract implementation, forge tests, deployment scripts, fuzz or invariant testing, gas snapshots, or security-focused review.
---

# Foundry Solidity Workflow

## Overview

Execute Solidity tasks in Foundry repositories with a repeatable workflow that prioritizes correctness, minimal diffs, and fast verification.

## Quick Triage

1. Detect task type: feature or bugfix, failing tests, deployment script, or security review.
2. Map scope quickly: inspect `foundry.toml`, then locate related files in `src/`, `test/`, and `script/`.
3. Select a path:
- Use "Implementation Path" for new logic or behavior changes.
- Use "Debug Path" when tests fail or behavior regresses.
- Use "Deployment Path" for script or network tasks.
- Use "Security Path" for audits and risk checks.

## Implementation Path

1. Define expected behavior first from user requirements and existing tests.
2. Add or update tests before changing contract logic when feasible.
3. Implement the smallest safe contract change.
4. Preserve project patterns for naming, modifiers, custom errors, and events.
5. Re-run targeted tests, then the broader suite.

## Debug Path

1. Reproduce with the narrowest command first (`--match-test` or `--match-contract`).
2. Increase verbosity (`-vvv` or `-vvvv`) only when needed.
3. Separate root causes:
- setup or fixture issues,
- incorrect test expectations,
- contract logic defects.
4. Convert regressions into stable test coverage.
5. Re-run full tests before finishing.

## Deployment Path

1. Confirm required env vars, RPC URL, chain id, and account source.
2. Prefer simulation or dry-run before broadcast whenever available.
3. Keep deployment scripts explicit about target network and dependencies.
4. Verify deployed addresses and post-deploy checks according to project conventions.

## Security Path

1. Review authority boundaries (`onlyOwner`, roles, privileged calls).
2. Check external call surfaces for reentrancy and callback assumptions.
3. Validate accounting invariants (mint, burn, transfer, debt flows).
4. Check oracle or pricing assumptions and stale-data handling where relevant.
5. Ensure access-control changes have dedicated negative tests.

## Validation

1. Run fast checks during iteration:
- `scripts/run_checks.sh --fast`
- `scripts/run_checks.sh --fast --match-test <pattern>`
2. Run full checks before handoff:
- `scripts/run_checks.sh --full`
3. If checks fail, inspect output, fix root cause, and rerun the same command.

## Resources

- Use `references/foundry-playbook.md` for command patterns, debugging tactics, and test hygiene.
- Use `scripts/run_checks.sh` to standardize build, test, and snapshot checks.

## Output Expectations

1. Provide changed file list and behavior impact.
2. Note commands run and verification results.
3. Flag residual risks or missing data clearly.
