# brain-map

Native Universal iOS/iPadOS 3D brain anatomy explorer built with **SwiftUI** and **RealityKit** (`ai.digitalmercenaries.brain-map`, minimum iOS 26.0).

See [INTENT.md](INTENT.md) for current milestone scope (**Path to Production**) and [AGENTS.md](AGENTS.md) for project rules and baseline targets.

## Repository Structure

```text
.
├── .github/
│   └── workflows/
│       ├── ios-ci.yml        # Automated unsigned iOS Release build & scheme drift check (Xcode 26.6)
│       └── testflight.yml    # Manual signed archive & TestFlight fallback (4 ASC secrets)
├── docs/
│   └── TESTFLIGHT_SETUP.md   # Xcode Cloud onboarding & GitHub Actions TestFlight fallback checklist
├── ios/
│   ├── BrainMap/             # SwiftUI + RealityKit iOS app source, assets & PrivacyInfo.xcprivacy
│   ├── BrainMapTests/        # Unit test target
│   ├── BrainMap.xcodeproj/
│   │   └── xcshareddata/
│   │       └── xcschemes/
│   │           └── BrainMap.xcscheme  # Committed XcodeGen-generated shared scheme (for Xcode Cloud)
│   ├── ci_scripts/
│   │   └── ci_post_clone.sh  # Pinned XcodeGen 2.49.0 generator (SHA-256 verified)
│   ├── .gitignore            # Narrow negation allowing only BrainMap.xcscheme inside BrainMap.xcodeproj
│   └── project.yml           # XcodeGen project specification (source of truth)
├── AGENTS.md                 # Project identity, locked baseline & agent routing
├── INTENT.md                 # Project context and current milestone scope
└── README.md
```

## Xcode Project Generation (XcodeGen)

[`ios/project.yml`](ios/project.yml) is the single source of truth, and [`ios/ci_scripts/ci_post_clone.sh`](ios/ci_scripts/ci_post_clone.sh) downloads pinned **XcodeGen 2.49.0** (SHA-256 verified) and generates `ios/BrainMap.xcodeproj` in CI / Xcode Cloud (or locally on macOS):

```bash
cd ios
bash ci_scripts/ci_post_clone.sh
```

The generated `.xcodeproj` bundle stays out of Git, with one narrow exception: [`ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme`](ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme) is committed so **Xcode Cloud** can discover the `BrainMap` scheme. Never hand-edit it — regenerate via `xcodegen generate` whenever `ios/project.yml` changes.

## CI & TestFlight Workflows

### 1. Continuous Integration ([`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml))
- **Trigger:** Pushes to `main`, pull requests touching `ios/**` or `.github/workflows/ios-ci.yml`, and manual `workflow_dispatch`.
- **Runner:** `macos-26` (Xcode 26.6).
- **Steps:** Runs `ios/ci_scripts/ci_post_clone.sh`, verifies the committed `BrainMap.xcscheme` has zero drift and no unexpected files exist in `xcshareddata`, verifies `ci_post_clone.sh` stays executable (`100755`), and runs a fast unsigned Release build (`generic/platform=iOS`, no Simulator).

### 2. TestFlight Deployment — Xcode Cloud (Primary) & GitHub Actions Fallback
- **Xcode Cloud (recommended):** Automatically runs `ios/ci_scripts/ci_post_clone.sh` on clone, archives the committed `BrainMap` scheme on `main`, and distributes to TestFlight Internal Testing with Apple-managed signing (no `.p8` key or GitHub Secrets required).
- **GitHub Actions Fallback ([`.github/workflows/testflight.yml`](.github/workflows/testflight.yml)):** Manual `workflow_dispatch` on `macos-26` (Xcode 26.6) using the 4 repository secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `ASC_KEY_P8`), automatic cloud signing, temporary `ExportOptions.plist`, 14-day redacted `export.log` + `dSYMs` artifact retention, and guaranteed cleanup of the `.p8` key and temporary plist.

For exact Xcode Cloud onboarding and fallback setup instructions, see [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md).
