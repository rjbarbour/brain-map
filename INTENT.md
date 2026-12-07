# brain-map intent

## 1. Objective

Provide an offline-first, native iOS (SwiftUI + RealityKit) interactive 3D human neuroanatomy explorer grounded strictly in verified open anatomical and neuroimaging datasets—bridging macroscopic cortical/forebrain anatomy, 3D cranial nerve trajectories (CN I–XII), and standalone internal 3D brainstem nuclei (midbrain, pons, and medulla) in a single navigable, sliceable scene.

## 2. Desired outcomes

- Interactive 3D exploration across three anatomical tiers: macroscopic & deep forebrain/limbic structures, cranial nerves I–XII, and standalone internal 3D brainstem nuclei.
- Continuous 3-axis clipping planes (sagittal, coronal, axial) over clean watertight meshes in a coherent stereotactic reference frame (MNI152 preferred), with optional co-registered MRI slice textures.
- Fully offline on-device rendering at smooth mobile frame rates using named RealityKit `.usdz` assets and a structured anatomical metadata manifest (canonical naming, side, hierarchy, and source provenance).
- Clear, enforceable licensing separation between a personal TestFlight/sideload build and an App Store-publishable distribution.

## 3. Health metrics

- **Anatomical provenance:** Every bundled mesh maps to a documented open source dataset and explicit license; no fabricated or unverified geometry.
- **License hygiene:** Zero non-commercial (NC) or non-redistributable assets enter any App Store-targeted build pipeline.
- **Mobile viability:** Decimated `.usdz` bundles remain within offline iOS storage and real-time RealityKit triangle/memory budgets.
- **Repository hygiene:** Raw external binary datasets (`.nii.gz`, `.blend`, `.glb`, `.obj`, `.usdz`) stay outside version control; geometry builds remain reproducible from pinned upstream manifests.

## 4. Strategic context

`brain-map` is a personal neuroanatomy learning and reference project built for iOS. Current dataset discovery and licensing analysis live in [`docs/DATA_RESEARCH.md`](docs/DATA_RESEARCH.md). Because no single open dataset spans all three anatomical tiers, the project composes an MNI152 volumetric backbone (for forebrain, deep subcortex, internal brainstem nuclei, and MRI slicing) with registered 3D cranial nerve meshes.

## 5. Constraints

### 5.1 Steering constraints

- Prefer MNI152-native CC0 / CC BY 4.0 datasets (e.g., NextBrain `3dAtlas` + Univ. of Dundee CAHID CNs) over ShareAlike or bespoke-space stacks where anatomical fidelity is equivalent, to keep licensing simple and MRI slicing exact.
- Prefer reproducible headless asset generation (Python + OpenUSD / Blender CLI) over manual 3D editing so upstream atlas updates can be rebuilt cleanly.
- Clearly surface registration accuracy caveats (educational vs. clinical/stereotactic precision) wherever cross-space landmark registration is used.

### 5.2 Hard constraints

- **Educational scope only:** Not a medical device; never present registered or atlas-averaged anatomy as suitable for clinical diagnosis or surgical planning.
- **Redistribution compliance:** Datasets restricted to non-commercial or internal research use (e.g., Brainstem Navigator, Duke CIVM, SUIT, Julich-Brain, Z-Anatomy NC sub-assets) must never be bundled in an App Store build.
- **Attribution & ShareAlike integrity:** Preserve required upstream attributions per structure; if CC BY-SA 4.0 meshes (e.g., Z-Anatomy / BodyParts3D) are included, keep derived 3D assets cleanly separated from proprietary app code and publish derived assets under CC BY-SA 4.0.
- **Offline-first execution:** Core 3D inspection, search, layer toggling, and 3-axis slicing must work without network access.

## 6. Decision autonomy

- **May decide:** Research methodology, coordinate-registration techniques, mesh smoothing/decimation parameters, USD scene hierarchy naming, and iOS UI/rendering architecture choices that preserve the constraints above.
- **Must escalate:** Switching between Option A (personal-only TestFlight) and Option B (App Store publishable) licensing profiles, adopting any CC BY-SA 4.0 ShareAlike dependency for public distribution, committing large binary assets, or expanding scope beyond educational neuroanatomy.

## 7. Stop rules

- **Halt:** Any discovery that an upstream dataset selected for App Store distribution carries an undisclosed NonCommercial, NoDerivatives, or no-redistribution restriction.
- **Escalate:** When choosing between higher anatomical coverage under ShareAlike (Z-Anatomy) vs. attribution-only licensing (CC0 + CC BY 4.0), or when registration error at brainstem CN exit zones exceeds educational fidelity.
- **Complete:** Not applicable for ongoing exploration; individual milestones complete when verified assets, provenance manifests, and native iOS rendering/slicing meet their acceptance criteria.
