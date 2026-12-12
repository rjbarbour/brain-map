# Build Tiers (Linux VM vs. macOS CI) & Troubleshooting

Distilled from Notion *SOP: iOS Build and TestFlight Deployment v2.0* for `rjbarbour/brain-map`. Notion remains the cross-project human reference.

## Deliver to Internal testers

Follow the [scope of Internal delivery](../SKILL.md#scope-of-internal-delivery). Resume at the first missing piece of evidence. Use the same authorised GitHub session for the examples below.

### Prepare and merge

1. Check the issue, open PRs, current `main` and recent uploads. If the requested version already shipped, verify it first. A fresh build can keep the same marketing version.
2. For a version bump, update `MARKETING_VERSION` in [project.yml](../../../../ios/project.yml), `BrainMapScene.versionLabel` in [ProceduralBrainScene.swift](../../../../ios/BrainMap/Scene/ProceduralBrainScene.swift) and the exact assertion in [BrainMapTests.swift](../../../../ios/BrainMapTests/BrainMapTests.swift). Use `X.Y.Z` in the project and `vX.Y.Z` in the label and test. Locate the symbols again if files moved. Leave the build counter, targets and scheme alone.
3. Follow [issue execution](../../issue-execution/SKILL.md). Use `Refs #<ID>` pending verification. Apply `run-ui-tests` for a release cut. Wait for Tier 1 and Tier 2 on the reviewed head. Adding the label can supersede an earlier run. Resolve findings, mark your draft ready and squash-merge through the PR once all required checks pass. Pin the reviewed head with `--match-head-commit` or the connector's expected head SHA. If it changes, review and check the new head.

### Follow the merge commit

Set `pr` to the release PR number. Pin the actual merge SHA even if another change has since landed. Record the version from that commit and the Apple status URL.

```bash
repo=rjbarbour/brain-map
sha=$(gh pr view "${pr:?Set the release PR number}" -R "$repo" \
  --json state,baseRefName,mergeCommit \
  --jq 'select(.state=="MERGED" and .baseRefName=="main") | .mergeCommit.oid')
gh api "repos/$repo/contents/ios/project.yml?ref=${sha:?No merge to main found}" \
  -H 'Accept: application/vnd.github.raw+json' | grep MARKETING_VERSION
gh run list -R "$repo" -w ios-ci.yml --event push --commit "$sha" \
  --json status,conclusion,url
gh api "repos/$repo/commits/$sha/status" \
  --jq '.statuses[] | select(.context | contains("TestFlight")) | [.context,.state,.description,.target_url]'
gh api "repos/$repo/commits/$sha/check-runs" \
  --jq '.check_runs[] | select(.app.slug=="xcode-cloud") | [.name,.status,.conclusion,.details_url]'
```

Repeat the status reads about once a minute while queued or running. Check the archive action and the overall **Release – TestFlight (main)** status separately from iOS CI. If the Apple status is absent, check the trigger, merge SHA and recent Apple runs before considering a fallback. A failed post-action can follow a successful upload.

### Verify the Apple build

First look for a successful report taken after upload or a pending sync to follow. Set `repo=rjbarbour/brain-map` if resuming here.

```bash
gh run list -R "$repo" -w asc-testflight-setup.yml -b main --limit 5 \
  --json databaseId,createdAt,status,conclusion,url
```

The [ASC sync](../../../../.github/workflows/asc-testflight-setup.yml) selects the **first internal group** returned by Apple. It creates `Internal` if none exists. Check the previous report for the expected group. If there is evidence of multiple groups or a different audience, resolve the target before syncing.

For authorised Internal delivery with no current report, dispatch on `main` with no cleanup input. This uses the ASC API on Ubuntu without building or uploading the app. If a command needs approval review, describe the delegated release and [sync effects](../SKILL.md#scope-of-internal-delivery) accurately, including enrolment and compliance updates.

```bash
gh workflow run asc-testflight-setup.yml -R "$repo" --ref main
```

Set `run` to the ID from the dispatch URL or matching report. If the CLI omits the ID, match workflow, branch, event and start time. The sync's head SHA identifies its workflow code. The report covers builds across releases.

```bash
gh run watch "${run:?Set the ASC run ID}" -R "$repo" --exit-status
gh run view "$run" -R "$repo" --log | grep -E \
  'build=[0-9.]+ state=|Sync complete\. Newly enrolled: [0-9]+|build #[0-9]+ progress=|hasAccessToAllBuilds=(True|False)|Created internal beta group .Internal.'
```

Read the actual rows even when the job is green.

- Match the Apple build number to the intended release using the merge status, upload sequence and available Xcode Cloud details or the fallback upload log. ASC returns up to five entries per list and omits marketing versions and commit IDs from the build rows. Lists can differ in order and coverage. If concurrent uploads, reused numbers or missing rows prevent a reliable match, report the uncertainty and seek version-specific evidence. Never substitute the PR run number.
- Require `state=VALID`, `expired=False` and resolved compliance (`usesNonExemptEncryption=False` under the current declaration).
- Confirm the reported group is `Internal`, the same number appears in `Builds in internal group` and at least one tester is enrolled. A count cannot identify a particular tester. Automatic group access alone is insufficient. Record sync changes and the [release evidence](../SKILL.md#release-evidence-record).
- Allow time for Apple processing. If pending or newly updated, wait a few minutes and refresh the authorised report. The sync prints compliance before any fix. Investigate prolonged delays, failed processing or missing assignment before another upload. Never dispatch overlapping uploads or loop on an unchanged failure.

**Worked example.** [PR #25](https://github.com/rjbarbour/brain-map/pull/25) set version `0.3.1`. [PR CI #33](https://github.com/rjbarbour/brain-map/actions/runs/49019860112) tested it. The [merge](https://github.com/rjbarbour/brain-map/commit/29e16a8959a3c52d3ad97fd8520c80a1b52a3abe) triggered Xcode Cloud. The subsequent [ASC report](https://github.com/rjbarbour/brain-map/actions/runs/49022648232) showed build **14** valid, unexpired and assigned to Internal. The version came from the merge and the build number from Apple.

## Verification Tiers: Linux VM vs. Cloud macOS Split

| Tier | Scope | (a) Linux Remote Agent VM (Local) | (b) Cloud macOS (`ios-ci.yml` / `ios-regression.yml` / Xcode Cloud) |
| --- | --- | --- | --- |
| **Tier 0** (Docs, `.agents/`, config) | Non-iOS changes (always via branch + PR) | `git diff --check`; YAML/frontmatter validation (`python3`); relative Markdown link check; binary/secret scan; `100755` check on `ios/ci_scripts/ci_post_clone.sh`. | Skipped via path filter (`0` macOS min). |
| **Tier 1** (Standard Dev PR) | Normal `ios/**` or `tools/**` changes | All Tier 0 checks + `pytest tools/` for Python pipeline changes + `PrivacyInfo.xcprivacy` XML check (`plistlib`) + `ITSAppUsesNonExemptEncryption: NO` check + flag if `ios/project.yml` targets/schemes changed. | **`ios-ci.yml` `build` job** for `ios/**` or the workflow itself (`macos-26`, Xcode 26.6): `ci_post_clone.sh` (XcodeGen 2.49.0), `BrainMap.xcscheme` drift check, `100755` check, unsigned Release compile (`generic/platform=iOS`, ~1 min, no Simulator). |
| **Tier 2** (Beta / UI / Milestone) | UI, camera/rendering, or release-cut changes | All Tier 0/1 Linux checks + apply `run-ui-tests` PR label (or dispatch `ios-ci.yml` with Simulator tests enabled) + monitor via `gh`. | **`ios-ci.yml` `simulator-tests` job:** `iPhone 17 Pro Max` Simulator `xcodebuild test` + 7-day `.xcresult` artifact. Post-merge on `main`: **Xcode Cloud** TestFlight archive/upload (or `testflight.yml` fallback + Linux ASC `VALID` poll). |
| **Tier 3** (Full Regression / Pre-Release) | `v*` release tags, weekly Sunday 02:00 UTC, or manual dispatch | Dispatch/tag and record run URLs and residual risk on the GitHub Issue. | **`ios-regression.yml`:** `plutil -lint` on `PrivacyInfo.xcprivacy`, export-compliance check, scheme drift check, Release compile, and parallel Simulator matrix (**iPhone 17 Pro Max** + **iPad Pro 13-inch**) + 14-day `.xcresult` artifacts. |

## `testflight.yml` Fallback Modes (`workflow_dispatch` only)

Use the [manual upload](../SKILL.md#common-operational-commands-via-gh) only for an authorised release when the primary route is unavailable or a fresh same-version build is required. First confirm no equivalent upload is in flight and `main` still points to the intended source. Check the resulting run's SHA, upload job and Linux processing poll, then [verify Internal assignment](#verify-the-apple-build). Never run this workflow just to query status.

| `test_mode` | Behaviour | When to Use |
| --- | --- | --- |
| `none` (default) | Fast-track Release archive + signed IPA export + `altool` upload + Linux ASC `VALID` poll. | Personal TestFlight iteration when `ios-ci.yml` already verified the commit. |
| `parallel` | Runs `simulator-tests-parallel` concurrently with `upload` (TestFlight velocity pattern; never for App Store Production). | Rapid visual/3D personal TestFlight cuts when you want device feedback without waiting on Simulator boot. |
| `gate` | Sequential: `simulator-tests-gate` must succeed before `upload` starts. | Higher-confidence beta cuts or pre-release TestFlight validation. |

## Troubleshooting Playbook

| Symptom / Error | Likely Cause | Action |
| --- | --- | --- |
| `BrainMap.xcscheme is stale` in `ios-ci.yml` | `ios/project.yml` targets/scheme changed without regenerating the committed `.xcscheme` via pinned XcodeGen 2.49.0. | Follow the [scheme regeneration procedure](../../../rules/ios-project-conventions.md#scheme-regeneration) and rerun the drift check. |
| `ci_post_clone.sh must be executable in git (mode 100755)` | Script lost executable bit. | Run `git update-index --chmod=+x ios/ci_scripts/ci_post_clone.sh` and commit. |
| `CryptoKitASN1Error.invalidPEMDocument` (exit 78) | `ASC_KEY_P8` secret has collapsed newlines or smart dashes (`—`). | Escalate to Rob to reset `ASC_KEY_P8` with raw plain-text PEM (`gh secret set ASC_KEY_P8 < AuthKey_<ID>.p8`). |
| HTTP `401` on `listTeams.action` (exit 65) | ASC JWT rejected (Individual key instead of Team key, revoked key, or whitespace in `ASC_KEY_ID`/`ASC_ISSUER_ID`). | Pause the affected upload and report the required Team Key verification. Continue independent work. Never print secret values. |
| Upload succeeded, build absent in TestFlight app | Apple still processing, missing export compliance (`usesNonExemptEncryption`), or user not enrolled in `Internal` group. | Wait for `wait-for-testflight` (`VALID`) or run `asc-testflight-setup.yml` (0 macOS min) rather than re-uploading. |
| `409 STATE_ERROR: Tester(s) cannot be assigned` | Existing `betaTester` record from another app cannot be linked directly via group relationship endpoint. | `asc-testflight-setup.yml` handles this via `POST /v1/betaTesters` with the `betaGroups` relationship; check workflow logs (no PII printed). |
| Build number already exists in ASC | Reused `CURRENT_PROJECT_VERSION`. | A re-run keeps `GITHUB_RUN_NUMBER`. A fresh fallback dispatch gets a new number for that workflow. Xcode Cloud has its own sequence. Check for collisions before retrying and keep the requested marketing version. |
| Xcode Cloud cannot find project or scheme | `ios/ci_scripts/ci_post_clone.sh` missing/`!100755`, or `BrainMap.xcscheme` untracked. | Verify both files on `main` and inspect Xcode Cloud state via `asc-testflight-setup.yml`. |
