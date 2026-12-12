---
name: issue-execution
description: "Execute a single status:ready brain-map GitHub Issue from branch creation through Linux VM checks, PR creation, ios-ci.yml verification, and Definition of Done (DoD v1.1) closeout. Use when implementing features, fixing bugs, running /swarm for a coupled multi-module issue, opening PRs, or closing out reviewed work."
---

# Issue Execution & PR Lifecycle (`brain-map`)

Use this skill to deliver one bounded **GitHub Issue**, verify via GitHub Actions [`ios-ci.yml`](../../../.github/workflows/ios-ci.yml), and close out against Definition of Done (DoD v1.1). For build delivery, load the [release skill](../ios-build-release/SKILL.md) at the start. For an already merged release, go directly to [post-merge verification](../ios-build-release/references/build-tiers-and-troubleshooting.md#deliver-to-internal-testers).

Read [references/dod-and-git-lifecycle.md](references/dod-and-git-lifecycle.md) for the DoD contract (`DD-01..DD-05`, overlays `DO-01..DO-05`), PR description template, and post-merge closeout rules.

## Stage 1: Orient & Claim

1. **Bind to one issue:** For a delegated issue still in shaping, [complete triage](../backlog-triage/SKILL.md) and advance it when ready. A directly authorised bounded Tier 0 chore may proceed without a Ready label. Never combine multiple issues in one PR.
2. **Read the issue contract completely:**
   ```bash
   gh issue view <ID> -R rjbarbour/brain-map --json title,body,labels,comments
   ```
   Trust the Ready contract; do not re-shape settled decisions. Only return to `status:shaping` if a material Ready assumption breaks (`RT-01..RT-04`).
3. **Use a dedicated branch.** In a clean checkout, branch from the latest remote main. Use an isolated worktree if the checkout is busy. Resume an existing issue branch in its own checkout.
   ```bash
   git fetch origin main
   git switch --no-track -c "${branch:?Set the issue branch name}" origin/main
   ```
4. **Update tracker state:** Transition the issue label from `status:ready` → `status:in-progress` (WIP limit: 1 primary issue per session lane) and note the branch name if helpful.

## Stage 2: Execute Within Bounded Autonomy

1. **Stay inside allowed paths & scope:** Make the smallest coherent change that satisfies the issue's acceptance criteria. If you discover unrelated work, file a separate `status:shaping` GitHub Issue instead of expanding the PR.
2. **Parallelism & `/swarm`:**
   - **Independent parallel issues:** Run in separate Remote Agent sessions with disjoint file paths and separate PRs merged serially.
   - **Coupled multi-module single issue:** Use `/swarm` only when one issue spans coupled modules (e.g., Python `tools/` + Swift loader + tests) inside the **same single branch/PR**.
3. **Linux VM vs. macOS boundary:**
   - Never assume `swift`, `xcodebuild`, `xcrun`, `plutil`, or macOS XcodeGen exist in the Linux VM.
   - If the task unexpectedly requires changing targets/schemes in `ios/project.yml`, use the [scheme regeneration procedure](../../rules/ios-project-conventions.md#scheme-regeneration).
4. **Never weaken tests or gates:** Add or strengthen unit tests (`BrainMapTests`, `pytest`) where appropriate; never delete or loosen assertions to pass CI.
5. **Checkpoint cleanly:** Keep commits focused and recoverable; ensure `git status` has zero stray/untracked artifacts before review.

## Stage 3: Pre-PR verification

Run applicable static checks before pushing. Use the existing remote Linux environment for pipeline tests. Follow the [build environment rules](../../../AGENTS.md#start-here-for-builds) on desktop.

```bash
git diff --check
# Public-repo binary/secret scan on staged/branch files:
git diff --name-only origin/main...HEAD | grep -E '\.(glb|usdz|nii|nii\.gz|obj|stl|ply|vtk|p8|p12|mobileprovision)$|ExportOptions\.plist$' && echo "BLOCKED: forbidden file" && exit 1 || echo "Hygiene OK"
# Executable bit on Xcode Cloud script:
[ "$(git ls-files -s ios/ci_scripts/ci_post_clone.sh | cut -d' ' -f1)" = "100755" ] && echo "100755 OK"
# Privacy manifest XML well-formedness (if ios/ touched):
python3 -c 'import plistlib; plistlib.load(open("ios/BrainMap/PrivacyInfo.xcprivacy","rb")); print("PrivacyInfo OK")'
```
- If Python `tools/` changed, run `pytest tools/` in the Linux environment.
- If `.agents/` changed: validate YAML frontmatter, trigger names, byte limits (< 24,000 B), and relative Markdown links via Python.

## Stage 4: Push, Open PR & Monitor `ios-ci.yml`

1. Push the branch and open a PR using the [PR template](references/dod-and-git-lifecycle.md). Use `Refs #<ID>` when TestFlight delivery or other post-merge acceptance remains pending. Use `Closes #<ID>` when merge completes the issue.
   ```bash
   git push -u origin <branch>
   gh pr create -R rjbarbour/brain-map --base main --head <branch> --title "<concise title> (#<ID>)" --body "..."
   ```
2. **Apply Tier 2 label if required:** For release cuts (including version-label changes) or when Simulator tests are required, add `run-ui-tests` to the PR:
   ```bash
   gh pr edit <PR#> -R rjbarbour/brain-map --add-label run-ui-tests
   ```
3. **Verify applicable CI.** Check the event and path filters in [`ios-ci.yml`](../../../.github/workflows/ios-ci.yml). For Tier 0, confirm the workflow is intentionally skipped and proceed. Investigate any missing expected run. Monitor active checks with `gh pr checks <PR#> -R rjbarbour/brain-map` or `gh run watch <run-id> -R rjbarbour/brain-map --exit-status`.
4. **Handle failures.** Follow [Handling blockers](../../../AGENTS.md#handling-blockers). Record redacted evidence and keep the affected merge pending until the required checks pass. A cancelled or superseded run requires checking the latest commit.
5. **Move issue to Review:** Once checks are green (or Tier 0 path-filtered as expected), update the issue label from `status:in-progress` → `status:review`.

For delegated work, follow [Worker handoffs](../../../AGENTS.md#worker-handoffs) at review and whenever blocked. Include the head SHA and distinguish passed, pending, failed and intentionally skipped checks. The assigned merge owner performs Stage 5. Other workers continue their assigned verification without asking to message the coordinator.

## Stage 5: Review, Merge & DoD Closeout

1. **Separate evidence claims:** Never mark an issue Done before the PR is merged into `main` and all required post-merge or TestFlight checks are verified (see [`.agents/skills/ios-build-release/SKILL.md`](../ios-build-release/SKILL.md) for TestFlight release steps).
2. **Merge when green.** Apply the [standing merge rule](../../../AGENTS.md#unattended-execution) after independent review and all applicable static and Tier 1/2 checks. Verify path filters for Tier 0. Mark your own draft ready when review is complete, squash-merge through the PR and report the resulting Git state.
3. **Deliver the build.** For TestFlight, use `Refs #<ID>` in the PR. Continue from the merge SHA through [Internal Testing verification](../ios-build-release/references/build-tiers-and-troubleshooting.md#deliver-to-internal-testers) in the same session. A green PR or successful archive alone leaves this work open.
4. **Closeout.** Confirm DoD (`DD-01..DD-05`), record evidence and residual risks, then close the issue when its criteria are met. Keep it in `status:review` if device acceptance is still required.
