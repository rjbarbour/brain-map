# brain-map

Native iOS 3D brain anatomy explorer built with **SwiftUI** and **RealityKit**.

See [INTENT.md](INTENT.md) for current milestone scope (**Path to Production**).

## Repository Structure

```text
.
├── .github/
│   └── workflows/
│       ├── ios-ci.yml        # Automated unsigned iOS Simulator build & unit tests
│       └── testflight.yml    # Manual signed archive & TestFlight upload
├── docs/
│   └── TESTFLIGHT_SETUP.md   # App Store Connect & GitHub Secrets checklist
├── ios/
│   ├── project.yml           # XcodeGen project specification (source of truth)
│   ├── BrainMap/             # SwiftUI + RealityKit iOS app source & assets
│   └── BrainMapTests/        # Unit test target
├── INTENT.md                 # Project context and current milestone scope
└── README.md
```

## Xcode Project Generation (XcodeGen)

The `.xcodeproj` bundle is intentionally not committed to Git. Instead, [`ios/project.yml`](ios/project.yml) is the single source of truth, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) generates `ios/BrainMap.xcodeproj` on demand in CI (or locally on macOS):

```bash
brew install xcodegen
xcodegen generate --spec ios/project.yml
```

## CI & TestFlight Workflows

### 1. Continuous Integration ([`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml))
- **Trigger:** Automatic on pushes to `main` (and manual `workflow_dispatch`).
- **Runner:** `macos-26`.
- **Steps:** Installs `xcodegen`, generates `ios/BrainMap.xcodeproj`, selects an available iOS Simulator, and runs an unsigned `xcodebuild test` (`CODE_SIGNING_ALLOWED=NO`) for the `BrainMap` scheme (app + `BrainMapTests`).

### 2. TestFlight Deployment ([`.github/workflows/testflight.yml`](.github/workflows/testflight.yml))
- **Trigger:** Manual (`workflow_dispatch`) from the GitHub Actions tab.
- **Runner:** `macos-26`.
- **Steps:** Validates required GitHub Secrets, generates `ios/BrainMap.xcodeproj`, creates a Release `.xcarchive` parameterized by `IOS_BUNDLE_ID`, `APPLE_TEAM_ID`, and `GITHUB_RUN_NUMBER`, then signs and uploads directly to App Store Connect / TestFlight via `xcodebuild -exportArchive` using Apple Cloud Managed Distribution Signing and an App Store Connect API key (no `.p12` certificate required).

For exact setup instructions, see [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md).
