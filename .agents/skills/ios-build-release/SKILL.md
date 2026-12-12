---
name: ios-build-release
description: "Deliver a Brain Map version bump or device build through TestFlight Internal Testing. Use for iOS CI tiers 0-3, PR checks, Xcode Cloud, GitHub Actions fallback uploads, App Store Connect sync, VALID and group verification, scheme drift and signing failures."
---

# iOS Build, CI Tiers & TestFlight Release (`brain-map`)

## Scope of Internal delivery

For a requested TestFlight build, follow [Deliver to Internal testers](references/build-tiers-and-troubleshooting.md#deliver-to-internal-testers) through the final evidence check. Resume existing work by commit and build number. Keep monitoring in the current task while the services are working.

- **Internal delivery.** The owner delegates review and merge after checks, the configured Xcode Cloud release and the normal GitHub ASC sync for Brain Map. The sync can register the bundle ID, create an Internal group with automatic access, enrol eligible ASC team users and set missing non-exempt encryption declarations to false on recent valid builds. Check that the audience and encryption declaration still match the project. Leave `delete_workflow_name` empty. A change of audience, signing assets, workflow deletion or App Store submission requires separate authority.
- **Status or preflight only.** Inspect existing runs and reports. The sync can write to Apple. Do not dispatch it for a read-only request. For an unsigned compile alone, use `ios-ci.yml` and stop at the requested result.
- **Access.** Use the existing authorised GitHub integration or authenticated `gh` for `rjbarbour/brain-map`. If a connector lacks dispatch, use the CLI. GitHub authentication and the ASC key held by Actions serve different purposes. Keep secrets in their configured stores. Avoid credential discovery, account switching, browser sign-in and unrelated account searches. If a specific PAT is required, follow its approved identity check and fail closed on a mismatch.
- **Blocked step.** Reuse the authorisation already given within scope. Name the actual failure and apply [Handling blockers](../../../AGENTS.md#handling-blockers). Distinguish a tool denial from a user decision. Respect enforced reviews, continue safe independent checks and request only the specific missing action if still necessary.

Read [references/build-tiers-and-troubleshooting.md](references/build-tiers-and-troubleshooting.md) for the complete Tier 0–3 Linux vs. macOS matrix, `testflight.yml` modes, and ASC troubleshooting playbook. For one-time human Apple Developer / Xcode Cloud onboarding, refer to [`docs/TESTFLIGHT_SETUP.md`](../../../docs/TESTFLIGHT_SETUP.md).

## Platform & Authority Split

| Surface | Role in `brain-map` | Runner / Cost |
| --- | --- | --- |
| **Existing Linux remote environment** | Static checks and applicable Python pipeline tests. On desktop, follow [Start here for builds](../../../AGENTS.md#start-here-for-builds). | 0 macOS min |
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

Set `pr`, `branch` and `run` from the issue's actual PR and workflow as needed. If `gh run watch` lacks permission, poll `gh run view` or the GitHub connector for the same run.

```bash
gh pr checks "${pr:?Set the PR number}" -R rjbarbour/brain-map
gh run list -R rjbarbour/brain-map --limit 10 --json databaseId,workflowName,headBranch,status,conclusion,url
gh run watch "${run:?Set the run ID}" -R rjbarbour/brain-map --exit-status
gh run view "$run" -R rjbarbour/brain-map --json jobs,conclusion,url
```

### Opt a PR into Tier 2 Simulator Tests
```bash
gh pr edit "${pr:?Set the PR number}" -R rjbarbour/brain-map --add-label run-ui-tests
```

### Trigger Workflows Explicitly (Only When Authorised / Requested)
- **Tier 2 Simulator run on a branch:**
  ```bash
  gh workflow run ios-ci.yml -R rjbarbour/brain-map --ref "${branch:?Set the PR branch}" -f run_simulator_tests=true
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
- **ASC Internal Testing sync** uses the [dispatch and verification steps](references/build-tiers-and-troubleshooting.md#verify-the-apple-build). Run the upload fallback only after checking for an existing upload.

## Release Evidence Record

Record the source branch, merge SHA, marketing version, Apple build number and how they were matched in the issue or PR. Link applicable CI, Xcode Cloud or fallback, and the ASC report. Record processing, expiry, compliance, Internal assignment and any outstanding acceptance.

Lead the user update with the version, build number and whether Internal testers can install it. Link the evidence. If the match is uncertain, state exactly what Apple confirmed and what remains unknown. Only claim installation or visual sign-off on direct confirmation.
