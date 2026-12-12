# brain-map Agent Routing

Concise, tool-agnostic instructions for agents working in `rjbarbour/brain-map` (Antigravity, Claude Code, Codex).

## Project Identity & Locked Baseline

| Setting | Value |
| --- | --- |
| **Repository** | `rjbarbour/brain-map` (public GitHub repo; personal use initially — App Store distribution deferred) |
| **App / Stack** | `Brain Map` — Universal iOS/iPadOS 3D brain anatomy explorer (**SwiftUI** + **RealityKit**) |
| **Bundle ID** | `ai.digitalmercenaries.brain-map` (tests: `ai.digitalmercenaries.brain-map.tests`) |
| **Minimum OS** | **iOS 26.0** |
| **Target Devices** | Universal iPhone + iPad (`TARGETED_DEVICE_FAMILY: "1,2"`), targeting **iPhone 17 Pro Max** and **iPad Pro 13-inch** initially |
| **Project Spec** | [`ios/project.yml`](ios/project.yml) via **XcodeGen** (`.xcodeproj` is generated and ignored, except the narrow exception permitting only the XcodeGen-generated shared scheme [`ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme`](ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme) to be committed for Xcode Cloud) |
| **CI & TestFlight** | GitHub Actions on `macos-26` ([`ios-ci.yml`](.github/workflows/ios-ci.yml), [`testflight.yml`](.github/workflows/testflight.yml)) and **Xcode Cloud** (automated TestFlight on `main`, with `testflight.yml` retained as manual 4-secret fallback) |
| **Governance Profile** | Minimal repository (`PF-01`: `README.md`, `INTENT.md`, `AGENTS.md`). Loading this file does not initiate AXON bootstrap; use AXON only when explicitly requested |

## Public-Repo & Dataset Hygiene (Strict)

This repository is **public**. Treat every commit as permanently public:

- **Never commit binary 3D or neuroimaging assets** (`.glb`, `.usdz`, `.nii.gz`, `.obj`, `.stl`, `.ply`, `.vtk`, etc.) to Git.
- **Never commit non-redistributable, credential-gated, or restricted research datasets** — or meshes, segmentations, or textures derived from them.
- **Out-of-repo storage for personal builds:** Any restricted datasets used for personal TestFlight builds must remain outside Git and be fetched only at build time from private storage using GitHub Secrets / private credentials.
- **Never commit secrets or signing artefacts** (`.p8`, `.p12`, `.mobileprovision`, `ExportOptions.plist`, API keys, tokens, or Team credentials).

## Branch, Build & Scope Discipline

- **Branch isolation:** Parallel tracks work on isolated branches. Never force-push `main`, and do not modify other active branches (such as `research/data-audit`) unless explicitly tasked.
- **Strict scope:** Do not add anatomy features, dataset downloaders, third-party SDKs, or extra documentation files unless explicitly requested.
- **Single Xcode spec:** Edit [`ios/project.yml`](ios/project.yml) rather than hand-editing `.xcodeproj` bundles. Narrow exception: only the XcodeGen-generated shared scheme [`ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme`](ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme) may be committed (for Xcode Cloud); never hand-edit it, and keep everything else in `BrainMap.xcodeproj` ignored.
- **Verification:** Keep commits focused to one coherent boundary. After pushing to `main` (or opening a PR), verify [`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml) passes.

## Source of Truth & External Pointers

**GitHub Markdown in this repository** ([`AGENTS.md`](AGENTS.md), [`INTENT.md`](INTENT.md), [`README.md`](README.md), [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md)) is the primary source of truth for `brain-map`.

**Notion and `rjbarbour/agentic-eng` are secondary references** consulted **only when triggered** by the task. Do not load them speculatively at session start and do not duplicate canonical SOPs into this repository.

### `rjbarbour/agentic-eng` References

| Reference | When to Consult |
| --- | --- |
| [`AGENTS.md`](https://github.com/rjbarbour/agentic-eng/blob/main/AGENTS.md) | Consequential Git/PR boundaries, multi-repo changes, or explicit AXON adoption |
| [`CONTEXT.md`](https://github.com/rjbarbour/agentic-eng/blob/main/CONTEXT.md) | Authority conflicts, retrieval states, or escalating beyond minimal repo routing |
| [`templates/project-control-plane/README.md`](https://github.com/rjbarbour/agentic-eng/blob/main/templates/project-control-plane/README.md) & [`AGENTS.template.md`](https://github.com/rjbarbour/agentic-eng/blob/main/templates/project-control-plane/AGENTS.template.md) | Promoting `brain-map` from minimal (`PF-01`) to AXON-managed (`PF-02`) or adding a runtime adapter (`CLAUDE.md`) |

### Notion References ([AXON Tier 2 Knowledge Base](https://app.notion.com/p/344a4c502b17808384f7f9644bc84018))

| Standard / SOP | When to Consult |
| --- | --- |
| [SOP: iOS Build and TestFlight Deployment v2.0](https://app.notion.com/p/434a4c502b17811794cdc128923e3052) | Archiving, uploading, verifying TestFlight processing, or troubleshooting Xcode / Apple signing |
| [Xcode App Store Connect API Key Runtime Handling v1.0](https://app.notion.com/p/3b4a4c502b1781d5addefb4f28e5fa8e) | Handling `.p8` App Store Connect API keys in CI or local macOS CLI workflows |
| [Secret Management in Agentic AI Development v3.1](https://app.notion.com/p/320a4c502b1781d9ab34c4abf6d44152) | Adding, rotating, or auditing GitHub Secrets, tokens, or build-time private dataset credentials |
| [SOP: Tracked Work and Git Change Integration v1.4](https://app.notion.com/p/3b5a4c502b17815ea525d3c91dc65cf0) | Non-trivial PRs, worktree/branch isolation, concurrent tracks, or Git integration edge cases |
| [SOP: Adaptive Agentic Software Delivery v1.11](https://app.notion.com/p/3aea4c502b1781a888b1f8e851697813) | Moving past Path to Production into tracked feature increments, review gates, and milestones |
| [Standard: AXON Project Control-Plane Artefact Model v1.1](https://app.notion.com/p/3c3a4c502b17815081d0d6276b08c635) & [SOP: Adopt Backlog.md CLI v1.4](https://app.notion.com/p/3baa4c502b1781fe8c22c0059ee5b966) | Adopting Backlog.md or evolving repository control-plane files |
| [GH-01 — GitHub Credential Identifier Selection and PAT Use](https://app.notion.com/p/3baa4c502b1781c4a645c975b0393dd5) | Local macOS authenticated GitHub/PAT operations outside managed cloud credentials |
