---
name: issue-execution
description: "Execute a single status:ready brain-map GitHub Issue from branch creation through Linux VM checks, PR creation, ios-ci.yml verification, and Definition of Done (DoD v1.1) closeout. Use when implementing features, fixing bugs, running /swarm for a coupled multi-module issue, opening PRs, or closing out reviewed work."
---

# Issue Execution & PR Lifecycle (`brain-map`)

Use this skill to deliver one bounded **GitHub Issue** cleanly inside a Linux Remote Agent VM, verify via GitHub Actions [`ios-ci.yml`](../../../.github/workflows/ios-ci.yml), and close out against Definition of Done (DoD v1.1).

Read [references/dod-and-git-lifecycle.md](references/dod-and-git-lifecycle.md) for the DoD contract (`DD-01..DD-05`, overlays `DO-01..DO-05`), PR description template, and post-merge closeout rules.

## Stage 1: Orient & Claim

1. **Bind to one issue:** Confirm the target GitHub Issue is `status:ready` (or that Rob explicitly authorised a bounded Tier 0/chore PR). Never combine multiple issues in one PR.
2. **Read the issue contract completely:**
   ```bash
   gh issue view <ID> -R rjbarbour/brain-map --json title,body,labels,comments
   ```
   Trust the Ready contract; do not re-shape settled decisions. Only return to `status:shaping` if a material Ready assumption breaks (`RT-01..RT-04`).
3. **Sync `main` and cut a dedicated branch (never push directly to `main`):**
   ```bash
   git fetch origin && git checkout main && git pull --ff-only
   git checkout -b <feat|fix|chore>/issue-<ID>-<short-slug>
   ```
4. **Update tracker state:** Transition the issue label from `status:ready` → `status:in-progress` (WIP limit: 1 primary issue per session lane) and note the branch name if helpful.

## Stage 2: Execute Within Bounded Autonomy

1. **Stay inside allowed paths & scope:** Make the smallest coherent change that satisfies the issue's acceptance criteria. If you discover unrelated work, file a separate `status:shaping` GitHub Issue instead of expanding the PR.
2. **Parallelism & `/swarm`:**
   - **Independent parallel issues:** Run in separate Remote Agent sessions with disjoint file paths and separate PRs merged serially.
   - **Coupled multi-module single issue:** Use `/swarm` only when one issue spans coupled modules (e.g., Python `tools/` + Swift loader + tests) inside the **same single branch/PR**.
3. **Linux VM vs. macOS boundary:**
   - Never assume `swift`, `xcodebuild`, `xcrun`, `plutil`, or macOS XcodeGen exist in the Linux VM.
   - If the task unexpectedly requires changing targets/schemes in `ios/project.yml`, **stop and flag** — macOS XcodeGen regeneration of `BrainMap.xcscheme` is needed before `ios-ci.yml` can pass.
4. **Never weaken tests or gates:** Add or strengthen unit tests (`BrainMapTests`, `pytest`) where appropriate; never delete or loosen assertions to pass CI.
5. **Checkpoint cleanly:** Keep commits focused and recoverable; ensure `git status` has zero stray/untracked artifacts before review.

## Stage 3: Local Linux VM Pre-PR Verification

Run every applicable check locally before pushing:

```bash
git diff --check
# Public-repo binary/secret scan on staged/branch files:
git diff --name-only origin/main...HEAD | grep -E '\.(glb|usdz|nii|nii\.gz|obj|stl|ply|vtk|p8|p12|mobileprovision)$|ExportOptions\.plist$' && echo "BLOCKED: forbidden file" && exit 1 || echo "Hygiene OK"
# Executable bit on Xcode Cloud script:
[ "$(git ls-files -s ios/ci_scripts/ci_post_clone.sh | cut -d' ' -f1)" = "100755" ] && echo "100755 OK"
# Privacy manifest XML well-formedness (if ios/ touched):
python3 -c 'import plistlib; plistlib.load(open("ios/BrainMap/PrivacyInfo.xcprivacy","rb")); print("PrivacyInfo OK")'
```
- If Python `tools/` changed: run `pytest tools/` locally.
- If `.agents/` changed: validate YAML frontmatter, trigger names, byte limits (< 24,000 B), and relative Markdown links via Python.

## Stage 4: Push, Open PR & Monitor `ios-ci.yml`

1. Push the branch and open a PR referencing `Closes #<ID>` using the template in [references/dod-and-git-lifecycle.md](references/dod-and-git-lifecycle.md):
   ```bash
   git push -u origin <branch>
   gh pr create -R rjbarbour/brain-map --base main --head <branch> --title "<concise title> (#<ID>)" --body "..."
   ```
2. **Apply Tier 2 label if required:** If the issue's acceptance criteria require Simulator unit tests (`BrainMapTests`), add `run-ui-tests` to the PR:
   ```bash
   gh pr edit <PR#> -R rjbarbour/brain-map --add-label run-ui-tests
   ```
3. **Wait for GitHub Actions `ios-ci.yml`:** Monitor with `gh pr checks <PR#> -R rjbarbour/brain-map` or `gh run watch <run-id> -R rjbarbour/brain-map --exit-status`.
4. **Circuit-Breaker Stop Rule:** If the same CI/build failure repeats **twice** without a clear root-cause fix — or if a missing secret, macOS-only step, or changed DoR assumption blocks progress — **stop**, document the exact failure/logs on the PR/issue, and escalate to Rob.
5. **Move issue to Review:** Once checks are green (or Tier 0 path-filtered as expected), update the issue label from `status:in-progress` → `status:review`.

## Stage 5: Review, Merge & DoD Closeout

1. **Separate evidence claims:** Never mark an issue Done before the PR is merged into `main` and all required post-merge or TestFlight checks are verified (see [`.agents/skills/ios-build-release/SKILL.md`](../ios-build-release/SKILL.md) for TestFlight release steps).
2. **Merge-when-green (POC standing rule):** Because `brain-map` is a personal POC/exploration app prioritising velocity, agents may squash-merge their PR cleanly into `main` once all required Linux VM checks and `ios-ci.yml` Tier 1/2 checks pass (no manual PR approval wait required unless a circuit-breaker stop rule triggers). Report exact git state (`pushed`, `PR open`, `merged`, or `fully synchronised`).
3. **Closeout:** Confirm DoD (`DD-01..DD-05`), record residual risks or follow-up issues in the PR/issue comment, and verify the issue closes cleanly on merge (or stays `status:review` if awaiting Rob's manual TestFlight visual approval).
