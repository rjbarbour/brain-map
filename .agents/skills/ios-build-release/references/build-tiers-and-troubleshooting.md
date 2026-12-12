# Build Tiers (Linux VM vs. macOS CI) & Troubleshooting

Distilled from Notion *SOP: iOS Build and TestFlight Deployment v2.0* for `rjbarbour/brain-map`. Notion remains the cross-project human reference.

## Verification Tiers: Linux VM vs. Cloud macOS Split

| Tier | Scope | (a) Linux Remote Agent VM (Local) | (b) Cloud macOS (`ios-ci.yml` / `ios-regression.yml` / Xcode Cloud) |
| --- | --- | --- | --- |
| **Tier 0** (Docs, `.agents/`, config) | Non-iOS changes (always via branch + PR) | `git diff --check`; YAML/frontmatter validation (`python3`); relative Markdown link check; binary/secret scan; `100755` check on `ios/ci_scripts/ci_post_clone.sh`. | Skipped via path filter (`0` macOS min). |
| **Tier 1** (Standard Dev PR) | Normal `ios/**` or `tools/**` changes | All Tier 0 checks + `pytest tools/` (when Python pipeline exists) + `PrivacyInfo.xcprivacy` XML check (`plistlib`) + `ITSAppUsesNonExemptEncryption: NO` check + flag if `ios/project.yml` targets/schemes changed. | **`ios-ci.yml` `build` job** (`macos-26`, Xcode 26.6): `ci_post_clone.sh` (XcodeGen 2.49.0), `BrainMap.xcscheme` drift check, `100755` check, unsigned Release compile (`generic/platform=iOS`, ~1 min, no Simulator). |
| **Tier 2** (Beta / UI / Milestone) | UI, camera/rendering, or release-cut changes | All Tier 0/1 Linux checks + apply `run-ui-tests` PR label (or dispatch `ios-ci.yml` / `testflight.yml`) + monitor via `gh`. | **`ios-ci.yml` `simulator-tests` job:** `iPhone 17 Pro Max` Simulator `xcodebuild test` + 7-day `.xcresult` artifact. Post-merge on `main`: **Xcode Cloud** TestFlight archive/upload (or `testflight.yml` fallback + Linux ASC `VALID` poll). |
| **Tier 3** (Full Regression / Pre-Release) | `v*` release tags, weekly Sunday 02:00 UTC, or manual dispatch | Dispatch/tag and record run URLs and residual risk on the GitHub Issue. | **`ios-regression.yml`:** `plutil -lint` on `PrivacyInfo.xcprivacy`, export-compliance check, scheme drift check, Release compile, and parallel Simulator matrix (**iPhone 17 Pro Max** + **iPad Pro 13-inch**) + 14-day `.xcresult` artifacts. |

## `testflight.yml` Fallback Modes (`workflow_dispatch` only)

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
| Build number already exists in ASC | Reused `CURRENT_PROJECT_VERSION`. | Re-running Actions increments `GITHUB_RUN_NUMBER` automatically. Do not bump `MARKETING_VERSION` solely to make a build unique. |
| Xcode Cloud cannot find project or scheme | `ios/ci_scripts/ci_post_clone.sh` missing/`!100755`, or `BrainMap.xcscheme` untracked. | Verify both files on `main` and inspect Xcode Cloud state via `asc-testflight-setup.yml`. |
