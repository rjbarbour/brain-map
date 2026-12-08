# brain-map

Native Universal iOS/iPadOS 3D brain anatomy explorer built with **SwiftUI** and **RealityKit** (`ai.digitalmercenaries.brain-map`, minimum iOS 26.0).

See [INTENT.md](INTENT.md) for current milestone scope (**Path to Production**) and [AGENTS.md](AGENTS.md) for project rules and baseline targets.

## Repository Structure

```text
.
├── .github/
│   └── workflows/
│       ├── ios-ci.yml        # Automated unsigned iOS Simulator build & unit tests (Xcode 26.6)
│       └── testflight.yml    # Manual signed archive & TestFlight upload (4 ASC secrets)
├── docs/
│   └── TESTFLIGHT_SETUP.md   # App Store Connect & GitHub Secrets checklist
├── ios/
│   ├── BrainMap/             # SwiftUI + RealityKit iOS app source, assets & PrivacyInfo.xcprivacy
│   ├── BrainMapTests/        # Unit test target
│   ├── ci_scripts/
│   │   └── ci_post_clone.sh  # Pinned XcodeGen 2.49.0 generator (SHA-256 verified)
│   └── project.yml           # XcodeGen project specification (source of truth)
├── AGENTS.md                 # Project identity, locked baseline & agent routing
├── INTENT.md                 # Project context and current milestone scope
└── README.md
```

## Xcode Project Generation (XcodeGen)

The `.xcodeproj` bundle is intentionally not committed to Git. [`ios/project.yml`](ios/project.yml) is the single source of truth, and [`ios/ci_scripts/ci_post_clone.sh`](ios/ci_scripts/ci_post_clone.sh) downloads pinned **XcodeGen 2.49.0** (SHA-256 verified) and generates `ios/BrainMap.xcodeproj` in CI (or locally on macOS):

```bash
cd ios
bash ci_scripts/ci_post_clone.sh
```

## CI & TestFlight Workflows

### 1. Continuous Integration ([`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml))
- **Trigger:** Pushes to `main`, pull requests touching `ios/**` or `.github/workflows/ios-ci.yml`, and manual `workflow_dispatch`.
- **Runner:** `macos-26` (Xcode 26.6).
- **Steps:** Runs `ios/ci_scripts/ci_post_clone.sh`, verifies `ci_post_clone.sh` stays executable (`100755`), runs unsigned `xcodebuild test` for the `BrainMap` scheme (`BrainMapTests`), and verifies an unsigned Release Simulator build.

### 2. TestFlight Deployment ([`.github/workflows/testflight.yml`](.github/workflows/testflight.yml))
- **Trigger:** Manual (`workflow_dispatch`) from the GitHub Actions tab.
- **Runner:** `macos-26` (Xcode 26.6).
- **Steps:** Validates the 4 required repository secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `ASC_KEY_P8`), generates `ios/BrainMap.xcodeproj` via `ci_post_clone.sh`, archives and signs Release with automatic cloud signing for `ai.digitalmercenaries.brain-map`, generates a temporary `ExportOptions.plist` to upload to App Store Connect, uploads redacted `export.log` + `dSYMs` for 14 days, and always cleans up the `.p8` key and temporary plist.

For exact setup instructions, see [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md).
