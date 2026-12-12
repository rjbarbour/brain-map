# Definition of Ready (v1.3) & GitHub Issue Reference

Distilled from Notion *Standard: Definition of Ready v1.3* and *Draft: Product Owner role* for `rjbarbour/brain-map` (GitHub Issues sole tracker). Notion remains the canonical cross-project human reference.

## Shared Ready Contract (`RD-01` – `RD-07`)

| ID | Requirement | What Must Be Explicit in the GitHub Issue |
| --- | --- | --- |
| **RD-01** | Outcome & value | Concrete capability, decision, or evidence to exist and who benefits. |
| **RD-02** | Boundaries | Included scope, explicit non-goals, and stop/escalation condition. |
| **RD-03** | Evidence | Observable acceptance criteria (BDD scenarios where helpful), explicit inputs/fixtures, and split between Linux VM checks, `ios-ci.yml` Tier 1/2 checks, and manual TestFlight visual checks. |
| **RD-04** | Dependencies & decisions | Prerequisites (linked `#issue` or PR), source material, and any unresolved product/architecture decisions. |
| **RD-05** | Risk & commitment | Blast radius, reversibility, licensing/privacy sensitivity, and commitment label (`stance:probe`, `stance:build`, or `stance:harden`). |
| **RD-06** | Delivery path | Expected writable file paths, whether `ios/project.yml` targets/schemes change (triggers macOS `.xcscheme` flag), required CI tier (`Tier 0/1/2/3`), and review gate. |
| **RD-07** | Decision & stop boundaries | Reserved owner decisions, limits on autonomous assumptions/experiments, and when to stop and ask Rob. |

## Quality Checks & Spikes

- **SMART:** Specific, Measurable, Achievable, Relevant, Time-bound.
- **INVEST:** Independent, Negotiable, Valuable, Estimable, Small, Testable.
- **Spikes (`stance:probe`):** May be Ready without a fixed product outcome only if they state the learning question, timebox, deliverable/decision, boundaries, and stop condition. A spike does not authorise production implementation.

## Return-to-Shaping Triggers (`RT-01` – `RT-04`)

Once admitted `status:ready`, executors trust the contract. Return an issue to `status:shaping` **only** when a material admission assumption breaks:
- **RT-01 (Outcome/boundary):** Required result, non-goal, or acceptance boundary changed materially.
- **RT-02 (Dependency/decision):** A prerequisite failed or an unresolved decision blocks safe execution.
- **RT-03 (Risk/commitment):** Blast radius, reversibility, licensing/privacy risk, or coupling is materially higher than admitted.
- **RT-04 (Evidence path):** Stated acceptance evidence cannot prove the outcome or the verification route is unavailable.

## GitHub Label Taxonomy (`rjbarbour/brain-map`)

- **Lifecycle (mutually exclusive):** `status:shaping`, `status:ready`, `status:in-progress`, `status:review`, `status:blocked`
- **Commitment (mutually exclusive):** `stance:probe`, `stance:build`, `stance:harden`
- **Domain:** `ios`, `rendering`, `ui`, `data-pipeline`, `documentation`, `bug`, `enhancement`, `accessibility`
- **CI Trigger (PR label):** `run-ui-tests` (opts PR into `ios-ci.yml` Tier 2 Simulator unit tests)
- **Disposition:** `superseded` (closed issue replaced by smaller incremental issues)

## Issue Template (Pragmatic BDD)

```markdown
**Milestone / Step:** `<milestone>` · Commitment: `Build` · State: `Shaping`

## Goal
<1–2 sentences: capability + beneficiary>

## Scope & Boundaries
- **Included:** <bullet list with expected file paths>
- **Not included:** <explicit non-goals>
- **Stop boundary:** <when to stop improving or escalate>

## Acceptance Criteria (BDD)
```gherkin
Feature: <concise feature name>

  Scenario: <observable behaviour>
    Given <reproducible starting state / fixture>
    When <single trigger>
    Then <observable expected result>
```

## Dependencies & Risks
- Depends on: `<#issue or None>`
- `ios/project.yml` target/scheme change?: `No` | `Yes (requires macOS XcodeGen regen)`

## Verification Plan
- **Linux VM:** `<exact commands>`
- **GitHub Actions (`ios-ci.yml`):** `Tier 1` | `Tier 1 + Tier 2 (run-ui-tests)`
- **Manual / TestFlight (Rob):** `<if applicable, or N/A>`

## Done Checklist
- [ ] Linux VM checks pass; zero binaries or secrets in diff
- [ ] PR opened (`Closes #<ID>`) and `ios-ci.yml` green
- [ ] Reviewed, merged to `main`, and post-merge / TestFlight verification recorded (if applicable)
```
