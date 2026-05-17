# Explanation Playbook

## 1) Design Tradeoff Templates

Use these templates to explain decisions in beginner-friendly language.

### Readability vs Performance

- Choose readability first when performance impact is negligible and future edits are likely.
- Choose performance first when profiling or clear constraints show the path is hot.

Template:
- "I chose A because it keeps logic easier to read and maintain; B could be faster, but only matters when X scale is reached."

### Abstraction vs Simplicity

- Choose abstraction when the same logic appears in multiple places.
- Choose simplicity when reuse is uncertain and abstraction would hide intent.

Template:
- "I kept this explicit for now so the flow stays obvious; if we repeat this pattern in more than one module, extracting a shared helper becomes better."

### Flexibility vs Safety

- Choose flexibility when extension points are required soon.
- Choose safety when misuse risk is high and constraints are known.

Template:
- "I restricted inputs and states to reduce accidental misuse; we can relax constraints later if new use cases appear."

## 2) Test Explanation Templates

### Why Unit Tests

- Use for deterministic business rules and pure logic.
- Explain exactly which branch or rule each test protects.

Template:
- "This unit test targets one rule so failure points directly to one branch, which speeds up debugging."

### Why Integration Tests

- Use where component interactions are the real risk.
- Explain boundaries: data flow, APIs, persistence, and side effects.

Template:
- "This integration test verifies component boundaries because the bug risk is in how modules coordinate, not in one isolated function."

### Why Boundary and Failure Tests

- Validate edges: empty input, max limits, invalid state transitions, external failures.

Template:
- "I added this edge-case test because most production bugs happen near boundaries, where assumptions break."

## 3) Good vs Weak Explanation Examples

### Weak explanation

- "I wrote it this way because it works."
- "This design is better."

Why weak:
- No explicit constraint, no tradeoff, no validation reasoning.

### Good explanation

- "I used guard clauses first to fail fast on invalid inputs, so the main path stays short and easier to review. This also reduces hidden nested branches."
- "I split parsing from validation to isolate responsibilities; this makes test failures more local and prevents one large function from mixing concerns."

Why good:
- States the constraint, the tradeoff, and the maintenance impact.

## 4) Beginner-Friendly Language Rules

- Introduce jargon with plain language first, then terminology.
- Prefer short causal sentences: "Because X, we do Y, so Z improves."
- Avoid unexplained acronyms and deep theory unless requested.
- Explain one key idea per paragraph.

## 5) Quick Self-Check Before Sending

- Did I explain both code-level and design-level reasons?
- Did I include validation intent, not only command output?
- Did I provide at least one realistic alternative?
- Would a beginner understand the decision path without extra context?
