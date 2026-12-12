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

## Exploring and staging the atlas

Drag to rotate, pinch to zoom or choose a preset under **View**. Double-tap to reset the camera. **Reset** also clears selection and cuts and restores all layers.

- **Tap** a structure to see its name, side, layer, source and MNI152 centroid when available. Solid structures take priority over faded ones. Tap empty space to clear the selection.
- **Search** works offline. Try `hippocampus LEFT` with the expanded atlas. Choosing a result resets framing, clears cuts and restores its layer to full opacity. For an inner structure, visible outer layers fade and hidden ones stay hidden.
- **Isolate** fits the selected structure alone. **Show context** restores the previous camera and surrounding layers.
- **Layers** lets you hide or fade individual tiers. **Slice** cuts the model along one or more axes in millimetres. Flip reverses the retained side. Opening either panel closes the inspector.
- **About** shows the source and educational limits of the loaded model, or explains the procedural preview.

**Hide exterior** reveals the inner structures by hiding both cerebral hemispheres, the cerebellum and the brainstem shell. **Show exterior** restores them while keeping your view and cuts. The [NextBrain atlas](https://doi.org/10.5522/04/24243835) mirrors one hemisphere across the midline. These simplified structures are for education and do not represent an individual.

The app loads its bundled atlas offline. The four-part surface still works without the exterior toggle. Clean PR builds and missing or mismatched bundles show **Procedural Preview**.

1. Run [Build CC0 Atlas Release](.github/workflows/build-atlas-release.yml) on the reviewed commit with `include_inner=true` and `publish=false` (the defaults). Download the successful run’s `atlas-inner-<attempt>` artifact. Review the mesh, manifest, source coverage, geometry and checksums. Record the producer commit, run ID and SHA-256 of `qa_report.json`.
2. Once authorised, dispatch the same workflow on that exact commit with `include_inner=true`, `publish=true`, the reviewed `qa_run_id` and `qa_report_sha256`, and a fresh `release_tag` of the form `atlas-inner-vX.Y.Z`. Publication uses the reviewed files without rebuilding. Stop on a tag, draft or release collision. If publication fails after reserving a tag, leave it intact and investigate before choosing a new tag.
3. Verify the tag's commit and independently compute SHA-256 for the released `BrainSurface.usdz` and `manifest.json`. Compare both with the reviewed QA report, then update `ATLAS_RELEASE_TAG`, `ATLAS_USDZ_SHA256` and `ATLAS_MANIFEST_SHA256` together in [ci_post_clone.sh](ios/ci_scripts/ci_post_clone.sh). Xcode Cloud validates both files before generating the project. Keep generated data out of Git.

## Project resources

| Need | Resource | Role | Authority |
| --- | --- | --- | --- |
| Enduring purpose and constraints | [`INTENT.md`](INTENT.md) | Decision framework | Canonical project intent |
| Agent invariants, rules & skills | [`AGENTS.md`](AGENTS.md) · [`.agents/rules/`](.agents/rules/) · [`.agents/skills/`](.agents/skills/) | Non-negotiable laws, scoped rules & on-demand skills | Canonical agent instructions |
| Open 3D dataset audit & pipeline | [`docs/DATA_RESEARCH.md`](docs/DATA_RESEARCH.md) | Verified data & `.usdz` architecture | Current research baseline |
| Xcode Cloud & TestFlight setup | [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md) | Onboarding & fallback secrets checklist | Deployment runbook |
| Live backlog & board | [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) · [Milestones](https://github.com/rjbarbour/brain-map/milestones) · [Project Board](https://github.com/users/rjbarbour/projects/1) | Feature backlog & Kanban tracking | Sole work tracker |
| Xcode project specification | [`ios/project.yml`](ios/project.yml) · [`ios/ci_scripts/ci_post_clone.sh`](ios/ci_scripts/ci_post_clone.sh) | Declarative XcodeGen spec, pinned generator & CC0 staging | Single Xcode source of truth |
| Offline CC0 `.usdz` pipeline | [`tools/atlas_pipeline/build_surface.py`](tools/atlas_pipeline/build_surface.py) · [`surface_spec.json`](tools/atlas_pipeline/surface_spec.json) | Reproducible NextBrain CC0 mesh builder & `pytest` suite | Offline asset builder |
| Tier 0–2 iOS CI | [`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml) | Fast unsigned Release build + scheme drift check + opt-in Simulator tests (`macos-26`) | PR & `main` CI workflow |
| Tier 3 Full Regression | [`.github/workflows/ios-regression.yml`](.github/workflows/ios-regression.yml) | Compliance checks + iPhone 17 Pro Max & iPad Pro 13-inch Simulator matrix (`macos-26`) | Release / nightly regression |
| CC0 Atlas Release builder | [`.github/workflows/build-atlas-release.yml`](.github/workflows/build-atlas-release.yml) | Builds & publishes pinned CC0 `.usdz` + `manifest.json` Release assets (`ubuntu-latest`) | Out-of-Git asset publisher |
| Manual TestFlight upload | [`.github/workflows/testflight.yml`](.github/workflows/testflight.yml) | Signed Release archive (`STAGE_BRAIN_ATLAS=1`), `none`/`parallel`/`gate` modes, ASC poll (`macos-26`) | TestFlight fallback workflow |
| Internal beta group sync | [`.github/workflows/asc-testflight-setup.yml`](.github/workflows/asc-testflight-setup.yml) | Idempotent ASC Internal Testing sync & Xcode Cloud inspection (`ubuntu-latest`) | TestFlight admin workflow |

## CI & TestFlight workflows (SOP v2.0 Tiered Model)

- **iOS CI ([`ios-ci.yml`](.github/workflows/ios-ci.yml)):** Path-filtered so docs-only changes skip macOS (**Tier 0**, 0 min). On pushes to `main` and PRs touching `ios/**` or `.github/workflows/ios-ci.yml`, runs **Tier 1** (`macos-26`, Xcode 26.6): `ci_post_clone.sh`, committed `BrainMap.xcscheme` drift check, `100755` executable check, and fast unsigned `generic/platform=iOS` Release compile. Adding the `run-ui-tests` PR label (or `workflow_dispatch` with `run_simulator_tests=true`) runs **Tier 2** iPhone Simulator unit/UI tests and uploads `.xcresult` artifacts.
- **iOS Full Regression ([`ios-regression.yml`](.github/workflows/ios-regression.yml)):** Runs **Tier 3** on `v*` release tags, weekly schedule, or manual `workflow_dispatch`: validates `PrivacyInfo.xcprivacy` and non-exempt encryption flags, compiles unsigned Release, and runs the full test suite across both **iPhone 17 Pro Max** and **iPad Pro 13-inch** Simulators.
- **CC0 Atlas Release ([`build-atlas-release.yml`](.github/workflows/build-atlas-release.yml))** runs on demand on `ubuntu-latest`. It tests the pipeline, verifies the pinned NextBrain `3dAtlas.zip` SHA-256 and builds the atlas. Publication is opt-in.
- **TestFlight Deployment — Xcode Cloud (Primary) & GitHub Actions Fallback ([`testflight.yml`](.github/workflows/testflight.yml)):** **Xcode Cloud** automatically runs `ci_post_clone.sh` (`CI_XCODE_CLOUD=TRUE`, staging SHA-256-verified CC0 `.usdz` assets), builds from `main` using the committed `BrainMap.xcscheme`, and distributes to TestFlight Internal Testing. `testflight.yml` remains available via manual `workflow_dispatch` with `STAGE_BRAIN_ATLAS=1`, `test_mode` (`none`, `parallel`, or `gate`), 4 ASC secrets (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `ASC_KEY_P8`), ModuleCache caching, split IPA export + `altool` upload, and a zero-macOS-minute Linux poll until `processingState == VALID`.
- **ASC TestFlight Setup ([`asc-testflight-setup.yml`](.github/workflows/asc-testflight-setup.yml)):** Manual `workflow_dispatch` on `ubuntu-latest` (3 secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`) to sync the Internal Testing beta group, inspect Xcode Cloud products/workflows/builds, and report latest build status without logging secrets or personal data.

For onboarding and operator steps, see [`docs/TESTFLIGHT_SETUP.md`](docs/TESTFLIGHT_SETUP.md).
