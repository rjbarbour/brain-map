# Intent

`brain-map` is a native iOS 3D brain anatomy explorer built with **SwiftUI** and **RealityKit**.

## Current Milestone: Path to Production

This milestone is strictly scoped to proving an end-to-end cloud build and TestFlight deployment pipeline using a minimal Hello World iOS app before introducing any anatomy data pipelines, research datasets, or application functionality.

### In Scope
- Minimal SwiftUI + RealityKit Hello World app confirming RealityKit compiles, links, and tests cleanly.
- Declarative Xcode project generation via **XcodeGen** (`ios/project.yml`) so `.xcodeproj` is generated reproducibly in CI without hand-editing project files.
- Automated unsigned iOS Simulator build and unit tests on GitHub Actions (`macos-26`).
- Manual (`workflow_dispatch`) signed archive and TestFlight upload workflow using an App Store Connect API key and GitHub Secrets.

### Out of Scope (Deferred Until Path to Production Is Proven)
- Brain anatomy models, atlases, parcellations, or research datasets.
- Interactive 3D exploration, search, or annotation features.
- External documentation or tracker integrations.
