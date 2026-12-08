# Intent

`brain-map` (`Brain Map`, Bundle ID `ai.digitalmercenaries.brain-map`) is a native Universal iOS/iPadOS 3D brain anatomy explorer built with **SwiftUI** and **RealityKit**.

## Baseline Targets
- **Platform & OS:** Universal iOS/iPadOS (`TARGETED_DEVICE_FAMILY: "1,2"`), minimum **iOS 26.0**.
- **Initial Devices:** **iPhone 17 Pro Max** and **iPad Pro 13-inch**.
- **Distribution Scope:** Public GitHub repository for **personal use initially** (TestFlight Internal Testing; public App Store distribution requirements deferred).
- **CI/CD Path:** Headless GitHub Actions (`macos-26`) so builds and TestFlight uploads can be triggered from mobile without needing a Mac; Xcode Cloud remains optional for later.

## Current Milestone: Path to Production

This milestone is strictly scoped to proving an end-to-end cloud build and TestFlight deployment pipeline using a minimal Hello World iOS app before introducing any anatomy data pipelines, research datasets, or application functionality.

### In Scope
- Minimal SwiftUI + RealityKit Hello World app confirming RealityKit compiles, links, and tests cleanly on iOS 26.0+.
- Declarative Xcode project generation via **XcodeGen** (`ios/project.yml`) so `.xcodeproj` is generated reproducibly in CI without hand-editing project files.
- Automated unsigned iOS Simulator build and unit tests on GitHub Actions (`macos-26`).
- Manual (`workflow_dispatch`) signed archive and TestFlight upload workflow using an App Store Connect API key and GitHub Secrets.

### Out of Scope (Deferred Until Path to Production Is Proven)
- Brain anatomy models, atlases, parcellations, or research datasets.
- Interactive 3D exploration, search, or annotation features.
- Public App Store release metadata and external documentation/tracker integrations.
