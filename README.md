# brain-map

Native iOS 3D brain anatomy explorer built with **SwiftUI** and **RealityKit**.

See [INTENT.md](INTENT.md) for current milestone scope (**Path to Production**).

## Repository Structure

```text
.
├── .github/
│   └── workflows/
│       ├── ios-ci.yml        # Automated unsigned iOS Simulator build, unit tests & scheme drift check
│       └── testflight.yml    # Manual signed archive & TestFlight upload (fallback to Xcode Cloud)
├── docs/
│   └── ios-testflight.md     # Xcode Cloud & GitHub Actions TestFlight setup guide
├── ios/
│   ├── BrainMap/             # SwiftUI + RealityKit iOS app source, assets & PrivacyInfo.xcprivacy
│   ├── BrainMap.xcodeproj/   # Only xcshareddata/xcschemes/BrainMap.xcscheme is committed (for Xcode Cloud)
│   ├── BrainMapTests/        # Unit test target
│   ├── ci_scripts/
│   │   └── ci_post_clone.sh  # Pinned XcodeGen 2.49.0 post-clone generator (Xcode Cloud & CI)
│   ├── ExportOptions.plist   # App Store Connect export options (teamID injected at upload time)
│   └── project.yml           # XcodeGen project specification (source of truth)
├── INTENT.md                 # Project context and current milestone scope
└── README.md
```

## Xcode Project Generation (XcodeGen)

The `.xcodeproj` bundle is not committed to Git—only the generated shared scheme (`ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme`) is tracked so Xcode Cloud can discover the `BrainMap` scheme. [`ios/project.yml`](ios/project.yml) is the single source of truth, and [`ios/ci_scripts/ci_post_clone.sh`](ios/ci_scripts/ci_post_clone.sh) downloads pinned **XcodeGen 2.49.0** (SHA-256 verified) and generates `ios/BrainMap.xcodeproj` in both Xcode Cloud and GitHub Actions.

Locally on macOS:

```bash
cd ios
bash ci_scripts/ci_post_clone.sh
```

## CI & TestFlight Workflows

### 1. Continuous Integration ([`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml))
- **Trigger:** Pushes to `main`, pull requests touching `ios/**` or `.github/workflows/ios-ci.yml`, and manual `workflow_dispatch`.
- **Runner:** `macos-26` (Xcode 26.6).
- **Steps:** Runs `ios/ci_scripts/ci_post_clone.sh`, verifies the committed shared scheme has not drifted and `ci_post_clone.sh` stays executable (`100755`), runs unsigned `xcodebuild test` for the `BrainMap` scheme, and verifies an unsigned Release Simulator build.

### 2. TestFlight Deployment (Xcode Cloud + [`.github/workflows/testflight.yml`](.github/workflows/testflight.yml))
- **Xcode Cloud (normal route):** Builds `main` automatically using `ios/ci_scripts/ci_post_clone.sh` and the committed `BrainMap.xcscheme`.
- **GitHub Actions (manual fallback):** Dispatched via `workflow_dispatch` on `macos-26` (Xcode 26.6). Validates the 4 required repository secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `ASC_KEY_P8`), generates `ios/BrainMap.xcodeproj`, archives and signs Release with automatic cloud signing, exports and uploads via `ios/ExportOptions.plist`, and uploads redacted export logs + dSYMs as a 14-day artifact.

For full setup instructions, see [`docs/ios-testflight.md`](docs/ios-testflight.md).
