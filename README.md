# brain-map

`brain-map` (`Brain Map`, Bundle ID `ai.digitalmercenaries.brain-map`) is an offline-first native Universal iOS/iPadOS (**SwiftUI** + **RealityKit**, minimum **iOS 26.0**) 3D human brain anatomy explorer grounded in verified open neuroimaging data—covering macroscopic and deep forebrain/limbic structures and standalone internal 3D brainstem nuclei from **NextBrain (CC0 1.0)** in a single MNI152-native coordinate frame, distributed via personal TestFlight first with an App Store–clean licensing baseline.

## Start here

- Read [`INTENT.md`](INTENT.md) for enduring project scope, licensing boundaries, and constraints.
- Read [`AGENTS.md`](AGENTS.md) for the locked iOS baseline, public-repo hygiene rules, and agent routing.
- Read [`docs/DATA_RESEARCH.md`](docs/DATA_RESEARCH.md) for the verified open-dataset audit, single-source **NextBrain (CC0)** baseline, and headless RealityKit `.usdz` pipeline design.
- Track active work and milestones in [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) and the [Brain Map 3D Project Board](https://github.com/users/rjbarbour/projects/1) (sole live work tracker; explicit exception to `Backlog.md`).
- Generate the Xcode project locally on macOS (or in CI / Xcode Cloud) from [`ios/project.yml`](ios/project.yml):

```bash
cd ios
bash ci_scripts/ci_post_clone.sh
```

*(macOS / `macos-26` CI only: downloads pinned **XcodeGen 2.49.0** with SHA-256 verification and generates `ios/BrainMap.xcodeproj`. Only [`ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme`](ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme) is committed for Xcode Cloud; never hand-edit it.)*

## Project resources

| Need | Resource | Role | Authority |
| --- | --- | --- | --- |
| Enduring purpose and constraints | [`INTENT.md`](INTENT.md) | Decision framework | Canonical project intent |
| Agent invariants, rules & skills | [`AGENTS.md`](AGENTS.md) · [`.agents/rules/`](.agents/rules/) · [`.agents/skills/`](.agents/skills/) | Non-negotiable laws, scoped rules & on-demand skills | Canonical agent instructions |
| Open 3D dataset audit & pipeline | [`docs/DATA_RESEARCH.md`](docs/DATA_RESEARCH.md) | Verified data & `.usdz` architecture | Current research baseline |
| Xcode Cloud & TestFlight setup | [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md) | Onboarding & fallback secrets checklist | Deployment runbook |
| Live backlog & board | [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) · [Milestones](https://github.com/rjbarbour/brain-map/milestones) · [Project Board](https://github.com/users/rjbarbour/projects/1) | Feature backlog & Kanban tracking | Sole work tracker |
| Xcode project specification | [`ios/project.yml`](ios/project.yml) · [`ios/ci_scripts/ci_post_clone.sh`](ios/ci_scripts/ci_post_clone.sh) | Declarative XcodeGen spec & generator | Single Xcode source of truth |
| Tier 0–2 iOS CI | [`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml) | Fast unsigned Release build + scheme drift check + opt-in Simulator tests (`macos-26`) | PR & `main` CI workflow |
| Tier 3 Full Regression | [`.github/workflows/ios-regression.yml`](.github/workflows/ios-regression.yml) | Compliance checks + iPhone 17 Pro Max & iPad Pro 13-inch Simulator matrix (`macos-26`) | Release / nightly regression |
| Manual TestFlight upload | [`.github/workflows/testflight.yml`](.github/workflows/testflight.yml) | Signed Release archive, `none`/`parallel`/`gate` test modes, ASC poll (`macos-26`) | TestFlight fallback workflow |
| Internal beta group sync | [`.github/workflows/asc-testflight-setup.yml`](.github/workflows/asc-testflight-setup.yml) | Idempotent ASC Internal Testing sync & Xcode Cloud inspection (`ubuntu-latest`) | TestFlight admin workflow |

## CI & TestFlight workflows (SOP v2.0 Tiered Model)

- **iOS CI ([`ios-ci.yml`](.github/workflows/ios-ci.yml)):** Path-filtered so docs-only changes skip macOS (**Tier 0**, 0 min). On pushes to `main` and PRs touching `ios/**` or `.github/workflows/ios-ci.yml`, runs **Tier 1** (`macos-26`, Xcode 26.6): `ci_post_clone.sh`, committed `BrainMap.xcscheme` drift check, `100755` executable check, and fast unsigned `generic/platform=iOS` Release compile. Adding the `run-ui-tests` PR label (or `workflow_dispatch` with `run_simulator_tests=true`) runs **Tier 2** iPhone Simulator unit/UI tests and uploads `.xcresult` artifacts.
- **iOS Full Regression ([`ios-regression.yml`](.github/workflows/ios-regression.yml)):** Runs **Tier 3** on `v*` release tags, weekly schedule, or manual `workflow_dispatch`: validates `PrivacyInfo.xcprivacy` and non-exempt encryption flags, compiles unsigned Release, and runs the full test suite across both **iPhone 17 Pro Max** and **iPad Pro 13-inch** Simulators.
- **TestFlight Deployment — Xcode Cloud (Primary) & GitHub Actions Fallback ([`testflight.yml`](.github/workflows/testflight.yml)):** **Xcode Cloud** automatically builds and distributes from `main` to TestFlight Internal Testing using `ci_post_clone.sh` and the committed `BrainMap.xcscheme`. `testflight.yml` remains available via manual `workflow_dispatch` with `test_mode` (`none`, `parallel`, or `gate`), 4 ASC secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `ASC_KEY_P8`), ModuleCache caching, split IPA export + `altool` upload, and a zero-macOS-minute Linux poll until `processingState == VALID`.
- **ASC TestFlight Setup ([`asc-testflight-setup.yml`](.github/workflows/asc-testflight-setup.yml)):** Manual `workflow_dispatch` on `ubuntu-latest` (3 secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`) to sync the Internal Testing beta group, inspect Xcode Cloud products/workflows/builds, and report latest build status without logging secrets or personal data.

For onboarding and operator steps, see [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md).
