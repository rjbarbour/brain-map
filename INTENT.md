# brain-map intent

## 1. Objective

Provide an offline-first, native Universal iOS/iPadOS (`Brain Map`, Bundle ID `ai.digitalmercenaries.brain-map`, minimum **iOS 26.0**) interactive 3D human neuroanatomy explorer built with **SwiftUI** and **RealityKit**, grounded strictly in verified open neuroimaging data—bridging macroscopic & deep forebrain/limbic anatomy and standalone internal 3D brainstem nuclei (midbrain, pons, and medulla, including CN III–XII nuclear origins) in a single MNI152-native, sliceable scene.

## 2. Desired outcomes

- Interactive 3D exploration across macroscopic & deep forebrain/limbic structures and standalone internal 3D brainstem nuclei (including CN nuclear origins and short brainstem roots; full peripheral CN I–XII trajectories are out of scope).
- Continuous 3-axis clipping planes (sagittal, coronal, axial) over clean watertight triangle meshes in a single stereotactic reference frame (MNI152), with optional 1:1 co-registered MRI slice textures.
- Fully offline on-device rendering at smooth mobile frame rates across Universal iPhone and iPad targets (`TARGETED_DEVICE_FAMILY: "1,2"`, targeting **iPhone 17 Pro Max** and **iPad Pro 13-inch** initially) using named RealityKit `.usdz` assets and a structured anatomical metadata manifest (canonical naming, side, hierarchy, MNI centroid, and source provenance).
- Headless GitHub Actions (`macos-26`) CI and TestFlight upload workflows triggered from mobile without needing a local Mac, using **XcodeGen** (`ios/project.yml`) as the single Xcode project specification (Xcode Cloud optional for later).
- Pure Public Domain / permissive licensing (**CC0 1.0** via NextBrain `3dAtlas`) enabling a clean transition from personal TestFlight Internal Testing to App Store distribution, with explicit isolation if non-commercial atlases (e.g., Brainstem Navigator v1.0) are ever added to personal TestFlight builds.

## 3. Health metrics

- **Anatomical provenance:** Every bundled mesh maps to a documented open neuroimaging dataset and explicit license; no fabricated or unverified geometry.
- **Coordinate integrity:** Single MNI152 volumetric reference frame with zero cross-space mesh-to-MRI registration drift.
- **License hygiene:** Zero non-commercial (NC), ShareAlike-tainted, or non-redistributable assets enter any App Store-targeted build pipeline.
- **Mobile viability:** Decimated `.usdz` bundles remain within offline iOS storage and real-time RealityKit triangle/memory budgets.
- **Repository hygiene:** Raw external binary datasets (`.nii.gz`, `.blend`, `.glb`, `.obj`, `.usdz`), generated `.xcodeproj` bundles, and signing secrets stay outside version control; geometry and Xcode builds remain reproducible from pinned manifests.

## 4. Strategic context

`brain-map` is a personal neuroanatomy learning and reference project built for Universal iOS/iPadOS, distributed first via personal TestFlight Internal Testing with a clear path to App Store publication. Dataset discovery, sample brainstem slice verification, triangle-surface validation, and licensing analysis live in [`docs/DATA_RESEARCH.md`](docs/DATA_RESEARCH.md). Dropping full peripheral CN trajectories allows the entire App Store–publishable stack to run from a single MNI152-native **CC0** dataset (**NextBrain `3dAtlas`**).

Live feature milestones, release roadmap, and tracked work items live in [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) (the sole work tracker for this repository, by explicit exception to `Backlog.md`).

## 5. Constraints

### 5.1 Steering constraints

- Keep the App Store build strictly **CC0 1.0 Public Domain** (NextBrain `3dAtlas` + CC0 MNI152 MRI slices) rather than introducing ShareAlike (`CC BY-SA`) dependencies or cross-space mesh warps.
- Prefer reproducible headless triangle-mesh generation (Gaussian-smoothed Surface Nets / Marching Cubes + Taubin smoothing → `.usdz`) over manual 3D editing or voxel-only rendering so upstream atlas updates can be rebuilt cleanly.
- If CN surface exit markers beyond NextBrain's built-in optic/III/IV/VII stubs are needed later, prefer lightweight MNI152 coordinate pins over external bespoke-space nerve meshes.
- Maintain [`ios/project.yml`](ios/project.yml) via XcodeGen rather than committing `.xcodeproj` bundles (narrow exception: only the XcodeGen-generated `BrainMap.xcscheme` is committed for Xcode Cloud).

### 5.2 Hard constraints

- **Educational scope only:** Not a medical device; never present atlas-averaged or ex-vivo histological anatomy as suitable for clinical diagnosis or surgical planning.
- **Redistribution compliance:** Datasets restricted to non-commercial or internal research use (e.g., Brainstem Navigator, Duke CIVM, SUIT, Julich-Brain) must never be bundled in an App Store build or committed to this public repository.
- **Attribution & template clearance:** Retain clear scientific citations; for App Store MRI slice textures, use a CC0 MNI152-aligned MRI volume rather than redistributing legacy copyrighted MNI/BIC template binaries without permission.
- **Offline-first execution:** Core 3D inspection, search, layer toggling, and 3-axis slicing must work without network access.
- **Public-repo hygiene:** Never commit binary 3D/neuroimaging datasets, `.xcodeproj` project internals, or Apple signing secrets (`.p8`, `.p12`, `.mobileprovision`, `ExportOptions.plist`).

## 6. Decision autonomy

- **May decide:** Volumetric resampling/mirroring strategies, midline fusion for unpaired nuclei, mesh smoothing/decimation parameters, USD scene hierarchy naming, and SwiftUI/RealityKit UI and rendering architecture choices that preserve the constraints above.
- **Must escalate:** Re-introducing full peripheral CN I–XII trajectories or any non-CC0 / ShareAlike (`CC BY-SA`) dependency, switching between Option A (personal-only TestFlight) and Option B (App Store publishable) licensing profiles, committing large binary assets, or expanding scope beyond educational neuroanatomy.

## 7. Stop rules

- **Halt:** Any discovery that an upstream dataset selected for App Store distribution carries an undisclosed NonCommercial, NoDerivatives, or no-redistribution restriction.
- **Escalate:** If bilateral mirroring or midline fusion of NextBrain hemispheres produces anatomical artifacts that require a second dataset, or if scope expands back to peripheral cranial nerve trajectories.
- **Complete:** Not applicable for ongoing exploration; individual milestones complete in [GitHub Issues](https://github.com/rjbarbour/brain-map/issues) when verified assets, provenance manifests, and native iOS rendering/slicing meet their acceptance criteria.
