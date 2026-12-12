---
name: backlog-triage
description: "Shape, refine, prioritize, and triage brain-map GitHub Issues against Definition of Ready (DoR v1.3), pragmatic BDD scenarios, and file-level parallel-lane planning. Use when creating or refining GitHub Issues, admitting items to status:ready, splitting oversized work, or recommending single-session vs. parallel disjoint sessions vs. /swarm execution."
---

# Backlog Triage & Parallel-Lane Planning (`brain-map`)

Use this skill to turn ideas and open backlog items into small, independently verifiable **GitHub Issues** (the sole live work tracker for `rjbarbour/brain-map`, superseding `Backlog.md`) and plan safe execution lanes for Antigravity Remote Agents.

Read [references/dor-checklist.md](references/dor-checklist.md) when evaluating `RD-01..RD-07`, return-to-Shaping triggers (`RT-01..RT-04`), label taxonomy, or the BDD issue template.

## Operating Rhythm & Authority Boundaries

1. **Follow the handoff.** For triage alone, stay within the requested planning or tracker work. For delegated delivery, use [the unattended execution rules](../../../AGENTS.md#unattended-execution) and continue from triage into execution within the agreed scope.
2. **Replenish continuously.** Aim for 1–3 unclaimed Ready issues when useful work exists. This is a planning buffer. Admit and dispatch qualified items immediately even when more workers can start. Follow [continuous dispatch](../../../AGENTS.md#continuous-dispatch).
3. **Prefer the smallest valuable slice:** Challenge premature architecture, speculative tooling, or bundled multi-feature issues. Split any item that cannot be reviewed and verified in a single PR.
4. **Refine one decision at a time:** Do the repository research first (`gh issue list`, `gh pr list`, file inspection) so Rob only makes concrete, high-signal product or priority calls.
5. **Respect active writers:** Check open PRs (`gh pr list --state open`) and `status:in-progress` / `status:review` issues before modifying shared scopes or labels.

## Step 1: Inventory Current Board State

Run a quick read-only snapshot before proposing changes:

```bash
gh api --paginate 'repos/rjbarbour/brain-map/issues?state=open&per_page=100' --jq '.[] | select(.pull_request == null) | [.number,.title,[.labels[].name],.milestone.title]'
gh api --paginate 'repos/rjbarbour/brain-map/pulls?state=open&per_page=100' --jq '.[] | [.number,.title,.head.ref]'
# For each potentially overlapping PR, set pr to its number and inspect all changed paths.
gh api --paginate "repos/rjbarbour/brain-map/pulls/${pr:?Set PR number}/files?per_page=100" --jq '.[].filename'
```

Check:
- Are any issues stale, superseded, or blocked on a named dependency?
- Does any open PR already touch files that candidate issues would edit?

## Step 2: Shape Against DoR v1.3 & Pragmatic BDD

Before proposing `status:ready`, verify every applicable requirement from [references/dor-checklist.md](references/dor-checklist.md):

- **Outcome & value (`RD-01`)** and **explicit boundaries / non-goals / stop condition (`RD-02`)**.
- **Concrete, assessable evidence (`RD-03`):**
  - Write pragmatic **BDD scenarios** (reproducible starting state, explicit inputs/versions, single trigger, observable expected result, key boundary/failure cases).
  - Separate **Linux VM checks** (`pytest`, static/plist/YAML/link checks) from **macOS PR checks** (`ios-ci.yml` Tier 1 Release compile, Tier 2 `run-ui-tests` Simulator tests) and **manual TestFlight visual verification**.
  - For a [TestFlight delivery](../ios-build-release/SKILL.md#scope-of-internal-delivery), record the requested version or unchanged version, source, and Internal audience. Require an unexpired `VALID` build with compliance resolved and Internal assignment. Track any requested device check separately. Reuse the release issue for verification.
  - Flag upfront if the issue modifies targets/schemes in `ios/project.yml` (Linux Remote Agents cannot regenerate `BrainMap.xcscheme`).
- **Dependencies & decisions (`RD-04`)**, **risk & commitment stance (`RD-05`: `stance:probe` | `stance:build` | `stance:harden`)**, **affected file surfaces (`RD-06`)**, and **reserved decisions / stop boundaries (`RD-07`)**.
- **SMART & INVEST check:** If an issue fails INVEST or spans unrelated subsystems, split it into smaller ordered issues and mark any replaced mega-issue `superseded`.

Apply labels cleanly via `gh issue edit`:
- Exactly one `status:*` label (`status:shaping`, `status:ready`, `status:in-progress`, `status:review`, `status:blocked`).
- Exactly one `stance:*` label (`stance:probe`, `stance:build`, `stance:harden`).
- Domain labels as applicable (`ios`, `rendering`, `ui`, `data-pipeline`, `documentation`, `bug`, `enhancement`).

For delegated work, move `status:shaping` → `status:ready` when the checklist is satisfied. Document any unresolved dependency and which steps it affects. Leave a decision reserved to the owner open and continue other authorised work.

## Step 3: File-Level Blast-Radius & Parallel-Lane Triage

For each candidate, map **expected writable file paths**, unresolved inputs and independent verification. Assign disjoint work immediately. Sequence only the parts that need another result or share a writer.

| Topology | When to Recommend | Hard Constraints |
| --- | --- | --- |
| **Single Session** | A single indivisible task, a sequential dependency or overlapping file ownership. | 1 issue → 1 branch → 1 PR. |
| **Parallel Disjoint Sessions** | Two or more `status:ready` issues with **zero unresolved outcome dependency**, **strictly disjoint file paths**, and **independent verification**. | Never assign two parallel lanes to the same shared file (e.g., `ios/project.yml`, `BrainMap.xcscheme`, `ContentView.swift`, `BrainCameraState.swift`, `AGENTS.md`). Specify serial PR merge order. |
| **`/swarm`** | A **single** tightly coupled multi-module issue (e.g., `tools/atlas_pipeline/` + `manifest.json` schema + `ios/BrainMap/Atlas/` + tests) requiring coordinated contract handoffs inside one PR. | Still binds to **1 GitHub Issue and 1 PR**; never use `/swarm` to combine multiple issues into one PR. |

### Contention Hotspots (Always Check Before Parallelising)
- `ios/project.yml` & `ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme` (shared build/scheme surface)
- `ios/BrainMap/ContentView.swift` & `ios/BrainMap/BrainCameraState.swift` (root view & camera state)
- `AGENTS.md`, `INTENT.md`, `README.md` (control-plane docs)
- `.github/workflows/*.yml` (shared CI/CD pipelines)

## Step 4: Output Copy-Pasteable Session Briefs

For every recommended execution lane, output a concise, copy-pasteable brief in this exact format:

```markdown
### Lane <N> — Issue #<ID>: <Short Title>
- **Delegation** — Use standard speed and choose model and effort per task for every session and subagent. Follow [Worker handoffs](../../../AGENTS.md#worker-handoffs) and pass this guidance downstream.
- **Execution Mode:** Single session | Parallel disjoint session (<N> of <M>, merge order #<K>) | `/swarm` (single PR)
- **Issue:** `#<ID>` (`status:ready`, `stance:<probe|build|harden>`)
- **Branch:** `<feat|fix|chore>/issue-<ID>-<short-slug>` (cut from latest `origin/main`)
- **Handoff:** Coordinator `<role>`, merge owner `<role>`. The owner authorises routine coordination between Brain Map sessions, subject to tool permissions. Record the PR, SHA, checks and dependencies on the authorised tracker or in your own thread. The coordinator reads them. Skip optional messages without permission and never prompt for a routine update.
- **Allowed File Paths:** `<explicit glob/path list>`
- **Forbidden File Paths:** `<shared hotspots or other lanes' paths; never commit binaries/secrets>`
- **Linux VM Checks:** `<exact pytest / static / plist / diff commands>`
- **macOS CI & Verification:** `ios-ci.yml` Tier 1 [<+ apply `run-ui-tests` for Tier 2 if required>]
- **Done Criteria:** `<1-3 observable acceptance bullets + PR closes #<ID>>`
```
