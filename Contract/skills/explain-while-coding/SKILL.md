---
name: explain-while-coding
description: Teach while implementing code by explaining why each coding and design decision is made. Use when Codex is asked to implement, refactor, debug, test, or review code and the user wants beginner-friendly Chinese-first explanations that cover code choices, architecture tradeoffs, and validation strategy.
---

# Explain While Coding

## Overview

Implement code and teach at the same time. Explain not only what changed, but also why the implementation and design choices are reasonable for the current task.

## Operating Rules

1. Explain after every meaningful code change, not only when the user asks follow-up questions.
2. Prioritize Chinese explanations and keep key technical terms in English in parentheses.
3. Assume beginner context first, then layer in intermediate details if helpful.
4. Explain intent and tradeoffs, not line-by-line paraphrases.
5. Keep explanations concrete and tied to the actual diff, test behavior, and constraints.

## Required Output Structure

Use exactly these five sections whenever this skill is active:

1. `改了什么`
2. `为什么这么写`
3. `为什么这么设计`
4. `如何验证`
5. `可替代方案`

## Section Expectations

### 改了什么

- Summarize concrete changes in behavior and files.
- State whether the change is implementation, refactor, bugfix, test, or review.

### 为什么这么写

- Explain local coding choices: function shape, control flow, naming, validation, and error handling.
- Connect each choice to readability, correctness, or maintainability.

### 为什么这么设计

- Explain architecture-level decisions and tradeoffs.
- Compare at least one rejected approach and why it is less suitable here.
- For bugfixes, include root cause and why the chosen fix reduces risk.

### 如何验证

- Explain test strategy, not just test commands.
- Clarify why specific unit, integration, or boundary tests are selected.
- Include what failure would indicate if tests break.

### 可替代方案

- Provide at least one viable alternative.
- State when the alternative would be better and its main cost.

## Task-Specific Guidance

### Implementation and Refactor

- Explain why this structure is easier to evolve.
- Mention compatibility with existing project patterns.

### Debug and Bugfix

- Present the symptom, root cause, and safer fix rationale.
- Explain how regression tests prevent recurrence.

### Test Creation

- Explain boundary selection, failure paths, and expected invariants.
- Distinguish between confidence-building tests and minimal smoke checks.

### Review-Only Requests

- Keep the same five-section format.
- In `改了什么`, clearly state no code was modified and focus on findings.

## References

- Read `references/explanation-playbook.md` when deeper templates or examples are needed.
- Keep this file concise and load references only when they improve the response quality.
