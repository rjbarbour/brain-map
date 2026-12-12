---
name: ios-build-release
description: "Run and verify brain-map iOS CI tiers (Tier 0-3), GitHub Actions TestFlight uploads, App Store Connect IaC sync, and Xcode Cloud main releases. Use when triggering ios-ci.yml, ios-regression.yml, testflight.yml, or asc-testflight-setup.yml, verifying TestFlight VALID status, or troubleshooting iOS builds, scheme drift, and signing."
---

# iOS Build, CI Tiers & TestFlight Release (`brain-map`)

Use this skill to select the right verification tier, split checks cleanly between the **Linux Remote Agent VM** and **Cloud macOS**, dispatch or inspect TestFlight releases, and troubleshoot build/signing failures.

Read [references/build-tiers-and-troubleshooting.md](references/build-tiers-and-troubleshooting.md) for the complete Tier 0–3 Linux vs. macOS matrix, `testflight.yml` modes, and ASC troubleshooting playbook. For one-time human Apple Developer / Xcode Cloud onboarding, refer to [`docs/TESTFLIGHT_SETUP.md`](../../../docs/TESTFLIGHT_SETUP.md).

## Platform & Authority Split

| Surface | Role in `brain-map` | Runner / Cost |
| --- | --- | --- |
| **Linux Remote Agent VM** | Local Tier 0/1 static checks, `pytest` (`tools/`), git/PR/workflow orchestration via `gh`. Cannot run `swift`, `xcodebuild`, `xcrun`, `plutil`, or macOS XcodeGen. | Local VM (0 macOS min) |
| **GitHub Actions [`ios-ci.yml`](../../../.github/workflows/ios-ci.yml)** | **Authoritative PR check gate:** Tier 1 (XcodeGen 2.49.0 + scheme drift + `100755` + unsigned Release compile, no Simulator) and opt-in Tier 2 (`run-ui-tests` PR label or `workflow_dispatch`). | `macos-26` (Xcode 26.6) |
| **GitHub Actions [`ios-regression.yml`](../../../.github/workflows/ios-regression.yml)** | **Tier 3 full regression:** compliance checks + Release compile + `iPhone 17 Pro Max` & `iPad Pro 13-inch` Simulator matrix (`v*` tags, Sunday 02:00 UTC, or manual dispatch). | `macos-26` (Xcode 26.6) |
| **Xcode Cloud** | **Reserved for `main` → TestFlight** automated archive & Internal Testing distribution (not PR checks). Uses `ios/ci_scripts/ci_post_clone.sh` + committed `BrainMap.xcscheme`. | Apple Xcode Cloud |
| **GitHub Actions [`testflight.yml`](../../../.github/workflows/testflight.yml)** | **Dispatch-only 4-secret TestFlight fallback** (`workflow_dispatch`, never `push`/`pull_request`) + zero-macOS-min Linux ASC `VALID` polling job. | `macos-26` + `ubuntu-latest` |
| **GitHub Actions [`asc-testflight-setup.yml`](../../../.github/workflows/asc-testflight-setup.yml)** | **Dispatch-only ASC IaC & Xcode Cloud inspector:** syncs Bundle ID, `Internal` group, tester enrollment, export compliance, and inspects Xcode Cloud products/workflows/builds (optional `delete_workflow_name` cleanup). | `ubuntu-latest` (0 macOS min) |

## Non-Negotiable Release Invariants

1. **Separate evidence claims:** Keep **compiled**, **archived**, **uploaded**, **processed (`VALID`)**, **assigned**, **installed**, and **physically verified** as distinct states. Upload success is never TestFlight readiness.
2. **Never speculatively mutate signing credentials:** Do not recreate, delete, or rename certificates, profiles, or Xcode Cloud workflows as a speculative fix. If Apple requires human authentication, 2FA or an unapproved signing change, pause that operation and follow [Handling blockers](../../../AGENTS.md#handling-blockers).
3. **Scheme drift.** Follow the [scheme regeneration procedure](../../rules/ios-project-conventions.md#scheme-regeneration). Never hand-edit `.xcscheme` or weaken `ios-ci.yml`.
4. **Public-repo secret & PII hygiene:** Never commit `.p8`/`.p12`/`.mobileprovision`/`ExportOptions.plist` or print secrets, raw tester emails, or personal names in logs or PR comments.

## Common Operational Commands (via `gh`)

### Inspect PR Checks or Workflow Runs
```bash
gh pr checks <PR#> -R rjbarbour/brain-map
gh run list -R rjbarbour/brain-map --limit 10 --json databaseId,workflowName,headBranch,status,conclusion,url
gh run watch <run-id> -R rjbarbour/brain-map --exit-status
gh run view <run-id> -R rjbarbour/brain-map --log-failed | tail -200
```

### Opt a PR into Tier 2 Simulator Tests
```bash
gh pr edit <PR#> -R rjbarbour/brain-map --add-label run-ui-tests
```

### Trigger Workflows Explicitly (Only When Authorised / Requested)
- **Tier 2 Simulator run on a branch:**
  ```bash
  gh workflow run ios-ci.yml -R rjbarbour/brain-map --ref <branch> -f run_simulator_tests=true
  ```
- **Tier 3 multi-device regression (`iPhone 17 Pro Max` + `iPad Pro 13-inch`):**
  ```bash
  gh workflow run ios-regression.yml -R rjbarbour/brain-map --ref main
  ```
- **GitHub Actions TestFlight fallback (`test_mode`: `none` | `parallel` | `gate`):**
  ```bash
  gh workflow run testflight.yml -R rjbarbour/brain-map --ref main -f test_mode=parallel
  ```
  *(Use `parallel` or `none` only for personal TestFlight velocity; production/App Store cuts must gate sequentially behind Tier 3.)*
- **ASC Internal Testing sync & Xcode Cloud status inspection (0 macOS min):**
  ```bash
  gh workflow run asc-testflight-setup.yml -R rjbarbour/brain-map --ref main
  ```

## Release Evidence Record

Record these facts in the governing GitHub Issue / PR comment before closing a release item:
- Source branch + commit SHA, `MARKETING_VERSION`, and build number (`CURRENT_PROJECT_VERSION` / `GITHUB_RUN_NUMBER`).
- `ios-ci.yml` (and `ios-regression.yml` if Tier 3) run URL + conclusion.
- Xcode Cloud build status or `testflight.yml` run URL + ASC `processingState == VALID` confirmation.
- Internal group assignment and Rob's physical-device installation / visual sign-off (never assume installed until confirmed).
