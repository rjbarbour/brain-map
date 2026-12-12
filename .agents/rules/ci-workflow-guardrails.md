---
trigger: glob
globs: ".github/workflows/**"
---

# CI & Release Workflow Guardrails

## Workflow Ownership & Authority Split
- [`.github/workflows/ios-ci.yml`](../../.github/workflows/ios-ci.yml) — **Authoritative PR check gate** (`macos-26`, Xcode 26.6): Tier 1 (default: XcodeGen + scheme drift + `100755` check + unsigned Release compile, no Simulator) and opt-in Tier 2 (`run-ui-tests` PR label or `workflow_dispatch` `run_simulator_tests=true`).
- [`.github/workflows/ios-regression.yml`](../../.github/workflows/ios-regression.yml) — Tier 3 full regression (`v*` tags, weekly cron, manual dispatch): compliance checks + `iPhone 17 Pro Max` and `iPad Pro 13-inch` Simulator matrix.
- **Xcode Cloud** — Reserved for **`main` → TestFlight** distribution (not PR checks).
- [`.github/workflows/testflight.yml`](../../.github/workflows/testflight.yml) — Dispatch-only (`workflow_dispatch`) 4-secret fallback for signed archive/upload + Linux ASC `VALID` polling. Never trigger on `push` or `pull_request`.
- [`.github/workflows/asc-testflight-setup.yml`](../../.github/workflows/asc-testflight-setup.yml) — Dispatch-only `ubuntu-latest` (0 macOS min) ASC IaC sync and read-only Xcode Cloud product/workflow inspection (plus optional cleanup input).
- [`.github/workflows/build-atlas-release.yml`](../../.github/workflows/build-atlas-release.yml) — Dispatch-only `ubuntu-latest` (0 macOS min) offline CC0 `.usdz` + `manifest.json` builder and GitHub Release publisher (uses `GITHUB_TOKEN` with `contents: write`; zero binaries committed to Git).

## Secret Custody & Public-Repo Logging
- Use only the 4 repository secrets: `APPLE_TEAM_ID`, `ASC_ISSUER_ID`, `ASC_KEY_ID`, `ASC_KEY_P8`.
- Never echo or leak secrets, raw tester emails, personal names, or unredacted credential identifiers in workflow logs or uploaded artifacts.
- Materialise temporary `.p8` keys with `umask 077` / `chmod 600`, redact identifiers from uploaded `export.log` artifacts, fail if `"PRIVATE KEY"` appears in logs, and delete all `.p8` keys and temporary `ExportOptions.plist` files in an `if: always()` step.

## Runner Speed, Pinning & Safety
- Keep macOS CI path-filtered (`ios/**` and workflow file) so Tier 0 docs/config PRs consume 0 macOS minutes.
- Set `concurrency: cancel-in-progress: true` on CI workflows (`ios-ci.yml`, `ios-regression.yml`) and `cancel-in-progress: false` on `testflight.yml`, `asc-testflight-setup.yml`, and `build-atlas-release.yml` so active uploads/ASC/release mutations are never cancelled mid-flight.
- Keep Tier 1 compile-only (no Simulator boot). Never remove or weaken the `BrainMap.xcscheme` drift check or `ci_post_clone.sh` mode `100755` check.
- Pin third-party GitHub Actions by full commit SHA and keep Xcode (`Xcode_26.6.app`) and XcodeGen (`2.49.0`, SHA-256 verified via `ios/ci_scripts/ci_post_clone.sh`) explicitly pinned.
