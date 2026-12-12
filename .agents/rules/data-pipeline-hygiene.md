---
trigger: model_decision
description: "Load ONLY when working on neuroimaging datasets, NIfTI/USDZ/mesh assets, dataset licensing or provenance, or offline atlas-building scripts under tools/. Do not load for routine SwiftUI, UI, CI, or documentation tasks."
---

# Data Pipeline & Neuroimaging Asset Hygiene

## Strict Binary & Licensing Boundaries
- **Zero committed binaries:** Never commit 3D meshes, volumes, or neuroimaging assets (`.glb`, `.usdz`, `.nii`, `.nii.gz`, `.mgz`, `.obj`, `.stl`, `.ply`, `.vtk`, `.trk`, or texture atlases) to this public Git repository.
- **Open-license backbone:** Public/App Store builds and public GitHub Release assets may only use redistributable open-license datasets (e.g., NextBrain CC0 1.0 in MNI152 space). Record exact source identifier, license (`CC0-1.0`), schema version, and SHA-256 checksums in `manifest.json`.
- **Restricted datasets stay out of Git:** Never commit non-redistributable, credential-gated, or restricted research datasets — or any meshes, segmentations, or textures derived from them. Any restricted data for personal TestFlight builds must live in private out-of-repo storage and be fetched only at build time via private secrets.

## Out-of-Repo Staging & iOS Fallback
- Host generated CC0 `.usdz` + `manifest.json` artifacts as pinned **GitHub Release assets** (verified by SHA-256 when staged during builds).
- Keep staged resource folders (e.g., `ios/BrainMap/StagedAtlas/`) gitignored with `.gitkeep` only in Git.
- Any iOS loader must handle missing staged binaries cleanly (e.g., procedural fallback) so clean public checkouts and unsigned `ios-ci.yml` builds pass without network downloads or binaries in Git.

## Linux VM Pipeline Verification
- Verify offline Python builders (`tools/`) locally in the Linux Remote Agent VM using `pytest` on synthetic 3D fixtures:
  - Watertightness (`open_edges == 0`), triangle budget compliance, and valid `manifest.json` schema.
  - Orientation-preserving coordinate transform (`det = +1`, outward winding preserved) from MNI152 RAS+ (mm) to RealityKit Y-up (meters): `RK.x = -MNI.x * 0.001`, `RK.y = +MNI.z * 0.001`, `RK.z = +MNI.y * 0.001`.
