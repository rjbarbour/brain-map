# brain-map

`brain-map` (`Brain Map`, Bundle ID `ai.digitalmercenaries.brain-map`) is an offline-first native Universal iOS/iPadOS (**SwiftUI** + **RealityKit**, minimum **iOS 26.0**) 3D human brain anatomy explorer grounded in verified open neuroimaging data—covering macroscopic and deep forebrain/limbic structures and standalone internal 3D brainstem nuclei from **NextBrain (CC0 1.0)** in a single MNI152-native coordinate frame, distributed via personal TestFlight first with an App Store–clean licensing baseline.

## Start here

- Read [`INTENT.md`](INTENT.md) for enduring project scope, licensing boundaries, and constraints.
- Read [`AGENTS.md`](AGENTS.md) for the locked iOS baseline, public-repo hygiene rules, and agent routing.
- Read [`docs/DATA_RESEARCH.md`](docs/DATA_RESEARCH.md) for the verified open-dataset audit, single-source **NextBrain (CC0)** baseline, and headless RealityKit `.usdz` pipeline design.
- Track active work and milestones in [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) (sole live work tracker; explicit exception to `Backlog.md`).
- Generate the Xcode project from [`ios/project.yml`](ios/project.yml) on macOS (or in GitHub Actions `macos-26`) — `.xcodeproj` is intentionally omitted from Git:

```bash
cd ios
bash ci_scripts/ci_post_clone.sh
```

*(macOS / `macos-26` CI only: downloads pinned **XcodeGen 2.49.0** with SHA-256 verification and generates `ios/BrainMap.xcodeproj`.)*

## Project resources

| Need | Resource | Role | Authority |
| --- | --- | --- | --- |
| Enduring purpose and constraints | [`INTENT.md`](INTENT.md) | Decision framework | Canonical project intent |
| Locked baseline and agent routing | [`AGENTS.md`](AGENTS.md) | Repo rules & external SOP pointers | Canonical agent instructions |
| Open 3D dataset audit & pipeline | [`docs/DATA_RESEARCH.md`](docs/DATA_RESEARCH.md) | Verified data & `.usdz` architecture | Current research baseline |
| TestFlight & ASC secrets setup | [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md) | Operator setup checklist | Deployment runbook |
| Live backlog & milestones | [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) · [Milestones](https://github.com/rjbarbour/brain-map/milestones) | Feature backlog & delivery tracking | Sole work tracker |
| Xcode project specification | [`ios/project.yml`](ios/project.yml) · [`ios/ci_scripts/ci_post_clone.sh`](ios/ci_scripts/ci_post_clone.sh) | Declarative XcodeGen spec & generator | Single Xcode source of truth |
| Automated iOS CI build | [`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml) | Unsigned Release iOS build (`macos-26`, no Simulator) | CI verification workflow |
| Manual TestFlight upload | [`.github/workflows/testflight.yml`](.github/workflows/testflight.yml) | Signed Release archive & ASC upload (`macos-26`) | Release workflow |
| Internal beta group sync | [`.github/workflows/asc-testflight-setup.yml`](.github/workflows/asc-testflight-setup.yml) | Idempotent ASC Internal Testing sync (`ubuntu-latest`) | TestFlight admin workflow |

## CI & TestFlight workflows

- **iOS CI ([`ios-ci.yml`](.github/workflows/ios-ci.yml)):** Triggers on pushes to `main` and pull requests touching `ios/**` or `.github/workflows/ios-ci.yml` (plus `workflow_dispatch`) on `macos-26` (Xcode 26.6). Generates `ios/BrainMap.xcodeproj` via `ci_post_clone.sh`, verifies executable mode `100755`, and runs an unsigned `generic/platform=iOS` Release build (`Build Release (iOS, no Simulator)`; Simulator runs and unit tests are intentionally skipped in CI).
- **TestFlight ([`testflight.yml`](.github/workflows/testflight.yml)):** Manual `workflow_dispatch` on `macos-26` (Xcode 26.6). Validates 4 repository secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `ASC_KEY_P8`), generates the Xcode project, archives and signs Release with Apple cloud-managed signing for `ai.digitalmercenaries.brain-map`, uploads to TestFlight, and cleans up temporary key material.
- **ASC TestFlight Setup ([`asc-testflight-setup.yml`](.github/workflows/asc-testflight-setup.yml)):** Manual `workflow_dispatch` on `ubuntu-latest`. Validates 3 secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`) to ensure the Internal Testing beta group and eligible testers are synced and to report latest build status without logging secrets or personal data.

For operator setup instructions, see [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md).
