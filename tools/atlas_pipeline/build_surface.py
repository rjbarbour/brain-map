#!/usr/bin/env python3
"""Headless builder for the simplified 4-part NextBrain CC0 outer-surface USDZ.

Converts a single-hemisphere MNI152 RAS+ NIfTI segmentation (or NextBrain 3dAtlas.zip)
into a clean, watertight, low-poly RealityKit BrainSurface.usdz + manifest.json + qa_report.json.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import tempfile
import zipfile
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import nibabel as nib
import numpy as np
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt
from scipy import ndimage
from skimage.measure import marching_cubes

REQUIRED_LICENSE = "CC0-1.0"
USDZ_FILENAME = "BrainSurface.usdz"
MANIFEST_FILENAME = "manifest.json"
QA_FILENAME = "qa_report.json"


@dataclass
class MeshData:
    entity_name: str
    display_name: str
    tier: str
    hemisphere: str
    color_hex: str
    roughness: float
    vertices_rk: np.ndarray  # (N, 3) float32 in RealityKit Y-up meters
    faces: np.ndarray  # (M, 3) int32
    normals: np.ndarray  # (N, 3) float32
    open_edges: int
    non_manifold_edges: int
    outward_winding: bool
    bounds_mni_min: list[float]
    bounds_mni_max: list[float]


def mni_mm_to_realitykit_m(pts_mni_mm: np.ndarray) -> np.ndarray:
    """Orientation-preserving (det = +1) transform from MNI152 RAS+ (mm) to RealityKit Y-up (meters).

    RK.x = -MNI.x * 0.001 (Right -> -X, viewer left when facing anterior)
    RK.y = +MNI.z * 0.001 (Superior -> +Y)
    RK.z = +MNI.y * 0.001 (Anterior -> +Z, facing virtual camera)
    """
    pts = np.asarray(pts_mni_mm, dtype=np.float64)
    out = np.empty_like(pts, dtype=np.float64)
    out[..., 0] = -pts[..., 0] * 0.001
    out[..., 1] = pts[..., 2] * 0.001
    out[..., 2] = pts[..., 1] * 0.001
    return out


def hex_to_rgb_floats(color_hex: str) -> tuple[float, float, float]:
    h = color_hex.lstrip("#")
    if len(h) != 6:
        raise ValueError(f"Expected 6-digit hex color, got {color_hex!r}")
    return (int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0, int(h[4:6], 16) / 255.0)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def keep_largest_component(mask: np.ndarray) -> np.ndarray:
    labeled, num = ndimage.label(mask)
    if num <= 1:
        return mask.astype(bool)
    counts = np.bincount(labeled.ravel())
    counts[0] = 0
    largest = int(np.argmax(counts))
    return labeled == largest


def taubin_smooth(verts: np.ndarray, faces: np.ndarray, iterations: int = 8, lam: float = 0.5, mu: float = -0.53) -> np.ndarray:
    """Volume-preserving Taubin (lambda/mu) mesh smoothing."""
    if iterations <= 0 or len(verts) == 0:
        return verts.copy()
    n = len(verts)
    adj: list[set[int]] = [set() for _ in range(n)]
    for a, b, c in faces:
        ia, ib, ic = int(a), int(b), int(c)
        adj[ia].add(ib); adj[ia].add(ic)
        adj[ib].add(ia); adj[ib].add(ic)
        adj[ic].add(ia); adj[ic].add(ib)

    nbr_lists = [np.fromiter(s, dtype=np.int32) for s in adj]
    v = verts.astype(np.float64, copy=True)

    def laplacian_step(arr: np.ndarray, factor: float) -> np.ndarray:
        nxt = arr.copy()
        for i, nbrs in enumerate(nbr_lists):
            if len(nbrs) > 0:
                nxt[i] = arr[i] + factor * (arr[nbrs].mean(axis=0) - arr[i])
        return nxt

    for _ in range(iterations):
        v = laplacian_step(v, lam)
        v = laplacian_step(v, mu)
    return v


def compute_topology_metrics(verts: np.ndarray, faces: np.ndarray) -> tuple[int, int, float]:
    """Return (open_edges, non_manifold_edges, signed_volume)."""
    edge_counts: dict[tuple[int, int], int] = defaultdict(int)
    for a, b, c in faces:
        ia, ib, ic = int(a), int(b), int(c)
        for u, w in ((ia, ib), (ib, ic), (ic, ia)):
            edge_counts[(u, w) if u < w else (w, u)] += 1

    open_edges = sum(1 for cnt in edge_counts.values() if cnt == 1)
    non_manifold = sum(1 for cnt in edge_counts.values() if cnt > 2)

    v0 = verts[faces[:, 0]]
    v1 = verts[faces[:, 1]]
    v2 = verts[faces[:, 2]]
    signed_vol = float(np.sum(np.einsum("ij,ij->i", v0, np.cross(v1, v2))) / 6.0)
    return open_edges, non_manifold, signed_vol


def compute_vertex_normals(verts: np.ndarray, faces: np.ndarray) -> np.ndarray:
    normals = np.zeros_like(verts, dtype=np.float64)
    v0 = verts[faces[:, 0]]
    v1 = verts[faces[:, 1]]
    v2 = verts[faces[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    np.add.at(normals, faces[:, 0], fn)
    np.add.at(normals, faces[:, 1], fn)
    np.add.at(normals, faces[:, 2], fn)
    lens = np.linalg.norm(normals, axis=1, keepdims=True)
    safe = np.where(lens > 1e-12, lens, 1.0)
    normals = np.where(lens > 1e-12, normals / safe, np.array([0.0, 1.0, 0.0]))
    return normals.astype(np.float32)


def extract_watertight_part(
    mask: np.ndarray,
    origin_mni_mm: np.ndarray,
    spacing_mm: np.ndarray,
    entity_name: str,
    part_cfg: dict[str, Any],
    gaussian_sigma: float,
    taubin_iters: int,
    fill_holes: bool = True,
) -> MeshData:
    work = keep_largest_component(mask)
    if fill_holes:
        work = ndimage.binary_fill_holes(work)

    # Pad with 2 zero voxels on every side so marching_cubes always closes every boundary
    pad = 2
    padded = np.pad(work.astype(np.float32), pad_width=pad, mode="constant", constant_values=0.0)
    if gaussian_sigma > 0:
        padded = ndimage.gaussian_filter(padded, sigma=gaussian_sigma)

    verts_vox, faces, _, _ = marching_cubes(padded, level=0.5)
    verts_vox = verts_vox - float(pad)
    verts_mni_mm = verts_vox * spacing_mm[None, :] + origin_mni_mm[None, :]

    if taubin_iters > 0:
        verts_mni_mm = taubin_smooth(verts_mni_mm, faces, iterations=taubin_iters)

    verts_rk = mni_mm_to_realitykit_m(verts_mni_mm)
    faces_i32 = faces.astype(np.int32, copy=True)

    open_edges, non_manifold, signed_vol = compute_topology_metrics(verts_rk, faces_i32)
    if signed_vol < 0:
        faces_i32 = faces_i32[:, [0, 2, 1]]
        open_edges, non_manifold, signed_vol = compute_topology_metrics(verts_rk, faces_i32)

    normals = compute_vertex_normals(verts_rk, faces_i32)
    bmin = [round(float(x), 3) for x in verts_mni_mm.min(axis=0)]
    bmax = [round(float(x), 3) for x in verts_mni_mm.max(axis=0)]

    return MeshData(
        entity_name=entity_name,
        display_name=part_cfg["displayName"],
        tier=part_cfg["tier"],
        hemisphere=part_cfg["hemisphere"],
        color_hex=part_cfg["colorHex"],
        roughness=float(part_cfg["roughness"]),
        vertices_rk=verts_rk.astype(np.float32),
        faces=faces_i32,
        normals=normals,
        open_edges=open_edges,
        non_manifold_edges=non_manifold,
        outward_winding=signed_vol > 0,
        bounds_mni_min=bmin,
        bounds_mni_max=bmax,
    )


def mirror_single_hemisphere_to_bilateral(
    mask_hemi: np.ndarray,
    x_coords_mm: np.ndarray,
    dx_mm: float,
    bridge_midline: bool,
) -> tuple[np.ndarray, np.ndarray]:
    """Place a single-hemisphere mask onto a symmetric MNI X grid mirrored around x = 0."""
    max_abs_x = float(np.max(np.abs(x_coords_mm))) + dx_mm
    half_n = int(np.ceil(max_abs_x / dx_mm))
    sym_x = np.arange(-half_n, half_n + 1, dtype=np.float64) * dx_mm
    bilateral = np.zeros((len(sym_x), mask_hemi.shape[1], mask_hemi.shape[2]), dtype=bool)

    for src_i, x_val in enumerate(x_coords_mm):
        if not np.any(mask_hemi[src_i]):
            continue
        # Only take source voxels on the primary negative side (or <= 0) to mirror cleanly
        if x_val > dx_mm * 0.5:
            continue
        neg_idx = int(np.argmin(np.abs(sym_x - x_val)))
        pos_idx = int(np.argmin(np.abs(sym_x - (-x_val))))
        bilateral[neg_idx] |= mask_hemi[src_i]
        bilateral[pos_idx] |= mask_hemi[src_i]

    if bridge_midline:
        # Bridge tiny 1-2 mm histological midline gap cleanly across x = 0
        bilateral = ndimage.binary_closing(bilateral, iterations=2)

    return bilateral, sym_x


def write_usdz(meshes: list[MeshData], out_usdz_path: Path) -> None:
    """Export meshes to a binary .usdc packaged into a spec-compliant RealityKit .usdz."""
    out_usdz_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmpdir:
        usdc_path = Path(tmpdir) / "BrainSurface.usdc"
        stage = Usd.Stage.CreateNew(str(usdc_path))
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)

        root = UsdGeom.Xform.Define(stage, "/BrainAtlasRoot")
        stage.SetDefaultPrim(root.GetPrim())

        materials_scope = UsdGeom.Scope.Define(stage, "/BrainAtlasRoot/Materials")

        for m in meshes:
            mesh_path = f"/BrainAtlasRoot/{m.entity_name}"
            usd_mesh = UsdGeom.Mesh.Define(stage, mesh_path)
            usd_mesh.CreatePointsAttr(Vt.Vec3fArray([Gf.Vec3f(*map(float, p)) for p in m.vertices_rk]))
            usd_mesh.CreateNormalsAttr(Vt.Vec3fArray([Gf.Vec3f(*map(float, n)) for n in m.normals]))
            usd_mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
            usd_mesh.CreateFaceVertexCountsAttr(Vt.IntArray([3] * len(m.faces)))
            usd_mesh.CreateFaceVertexIndicesAttr(Vt.IntArray(m.faces.ravel().tolist()))
            usd_mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
            usd_mesh.CreateOrientationAttr(UsdGeom.Tokens.rightHanded)

            vmin = m.vertices_rk.min(axis=0)
            vmax = m.vertices_rk.max(axis=0)
            usd_mesh.CreateExtentAttr(
                Vt.Vec3fArray([Gf.Vec3f(*map(float, vmin)), Gf.Vec3f(*map(float, vmax))])
            )

            # Bind UsdPreviewSurface PBR material
            mat_path = f"{materials_scope.GetPath()}/{m.entity_name}Mat"
            material = UsdShade.Material.Define(stage, mat_path)
            shader = UsdShade.Shader.Define(stage, f"{mat_path}/PreviewSurface")
            shader.CreateIdAttr("UsdPreviewSurface")
            r, g, b = hex_to_rgb_floats(m.color_hex)
            shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(r, g, b))
            shader.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(float(m.roughness))
            shader.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(0.0)
            material.CreateSurfaceOutput().ConnectToSource(shader.ConnectableAPI(), "surface")
            UsdShade.MaterialBindingAPI.Apply(usd_mesh.GetPrim()).Bind(material)

        stage.GetRootLayer().Save()
        ok = UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(usdc_path)), str(out_usdz_path))
        if not ok:
            raise RuntimeError(f"UsdUtils.CreateNewUsdzPackage failed for {out_usdz_path}")


def load_nifti_from_source(source_path: Path) -> tuple[nib.Nifti1Image, str | None]:
    """Load NIfTI from either a .nii/.nii.gz file or NextBrain 3dAtlas.zip."""
    if source_path.suffix == ".zip":
        with zipfile.ZipFile(source_path) as zf:
            target = next(
                (n for n in zf.namelist() if n.endswith("atlas.labels.argmax.nii.gz")),
                None,
            )
            if target is None:
                raise FileNotFoundError(f"atlas.labels.argmax.nii.gz not found in {source_path}")
            tmp = tempfile.NamedTemporaryFile(suffix=".nii.gz", delete=False)
            with zf.open(target) as src:
                tmp.write(src.read())
            tmp.close()
            return nib.load(tmp.name), tmp.name
    return nib.load(str(source_path)), None


def build_surface_atlas(source_path: Path, spec_path: Path, out_dir: Path) -> dict[str, Any]:
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    dataset_cfg = spec["dataset"]
    if dataset_cfg.get("license") != REQUIRED_LICENSE:
        raise ValueError(f"license_hygiene: expected {REQUIRED_LICENSE}, got {dataset_cfg.get('license')!r}")

    img, tmp_nii = load_nifti_from_source(source_path)
    try:
        aff = np.asarray(img.affine, dtype=np.float64)
        vox_mm = np.abs(np.diag(aff[:3, :3]))
        target_mm = float(spec.get("targetVoxelMm", 2.4))
        strides = np.maximum(1, np.round(target_mm / vox_mm).astype(int))

        raw = np.asarray(img.dataobj[::strides[0], ::strides[1], ::strides[2]])
        if raw.ndim == 4:
            raw = raw[..., 0]
        labels = raw.astype(np.int32)

        spacing_mm = vox_mm * strides
        # Handle axis sign cleanly (NextBrain is positive diagonal RAS+)
        signs = np.sign(np.diag(aff[:3, :3]))
        if not np.all(signs > 0):
            raise ValueError(f"Expected positive-diagonal RAS+ affine, got diagonal {np.diag(aff[:3, :3])}")
        origin_mm = aff[:3, 3].copy()
    finally:
        if tmp_nii and os.path.exists(tmp_nii):
            os.unlink(tmp_nii)

    cerebellum_ids = set(int(x) for x in spec["cerebellumLabelIds"])
    brainstem_ids = set(int(x) for x in spec["brainstemLabelIds"])

    nonzero = labels > 0
    cereb_mask = np.isin(labels, list(cerebellum_ids))
    stem_mask = np.isin(labels, list(brainstem_ids))
    hemi_mask = nonzero & (~cereb_mask) & (~stem_mask)

    x_coords = origin_mm[0] + np.arange(labels.shape[0], dtype=np.float64) * spacing_mm[0]
    gap_mm = float(spec.get("midlineGapMm", 0.6))
    # Keep LeftHemisphere strictly on x <= -gap_mm to preserve a clean longitudinal fissure
    left_hemi_mask = hemi_mask.copy()
    left_hemi_mask[x_coords > -gap_mm, :, :] = False

    sigma = float(spec.get("gaussianSigma", 1.15))
    taubin_iters = int(spec.get("taubinIterations", 8))
    parts_cfg = spec["parts"]

    # 1. LeftHemisphere (direct MNI coordinates)
    left_mesh = extract_watertight_part(
        mask=left_hemi_mask,
        origin_mni_mm=origin_mm,
        spacing_mm=spacing_mm,
        entity_name="LeftHemisphere",
        part_cfg=parts_cfg["LeftHemisphere"],
        gaussian_sigma=sigma,
        taubin_iters=taubin_iters,
    )

    # 2. RightHemisphere (exact mirror of LeftHemisphere across MNI x = 0 -> RK x = 0, flipping winding)
    right_verts = left_mesh.vertices_rk.copy()
    right_verts[:, 0] = -right_verts[:, 0]
    right_faces = left_mesh.faces[:, [0, 2, 1]].copy()
    r_open, r_nonman, r_vol = compute_topology_metrics(right_verts, right_faces)
    right_normals = compute_vertex_normals(right_verts, right_faces)
    right_mesh = MeshData(
        entity_name="RightHemisphere",
        display_name=parts_cfg["RightHemisphere"]["displayName"],
        tier=parts_cfg["RightHemisphere"]["tier"],
        hemisphere=parts_cfg["RightHemisphere"]["hemisphere"],
        color_hex=parts_cfg["RightHemisphere"]["colorHex"],
        roughness=float(parts_cfg["RightHemisphere"]["roughness"]),
        vertices_rk=right_verts,
        faces=right_faces,
        normals=right_normals,
        open_edges=r_open,
        non_manifold_edges=r_nonman,
        outward_winding=r_vol > 0,
        bounds_mni_min=[-left_mesh.bounds_mni_max[0], left_mesh.bounds_mni_min[1], left_mesh.bounds_mni_min[2]],
        bounds_mni_max=[-left_mesh.bounds_mni_min[0], left_mesh.bounds_mni_max[1], left_mesh.bounds_mni_max[2]],
    )

    # 3. Cerebellum (mirrored bilaterally & fused across x = 0)
    cereb_bilat, sym_x = mirror_single_hemisphere_to_bilateral(cereb_mask, x_coords, spacing_mm[0], bridge_midline=True)
    bilat_origin = np.array([sym_x[0], origin_mm[1], origin_mm[2]], dtype=np.float64)
    cereb_mesh = extract_watertight_part(
        mask=cereb_bilat,
        origin_mni_mm=bilat_origin,
        spacing_mm=spacing_mm,
        entity_name="Cerebellum",
        part_cfg=parts_cfg["Cerebellum"],
        gaussian_sigma=sigma,
        taubin_iters=taubin_iters,
    )

    # 4. BrainstemShell (mirrored bilaterally & fused across x = 0)
    stem_bilat, _ = mirror_single_hemisphere_to_bilateral(stem_mask, x_coords, spacing_mm[0], bridge_midline=True)
    stem_mesh = extract_watertight_part(
        mask=stem_bilat,
        origin_mni_mm=bilat_origin,
        spacing_mm=spacing_mm,
        entity_name="BrainstemShell",
        part_cfg=parts_cfg["BrainstemShell"],
        gaussian_sigma=sigma,
        taubin_iters=taubin_iters,
    )

    meshes = [left_mesh, right_mesh, cereb_mesh, stem_mesh]
    out_dir.mkdir(parents=True, exist_ok=True)
    usdz_path = out_dir / USDZ_FILENAME
    write_usdz(meshes, usdz_path)

    all_min = [round(min(m.bounds_mni_min[i] for m in meshes), 3) for i in range(3)]
    all_max = [round(max(m.bounds_mni_max[i] for m in meshes), 3) for i in range(3)]
    total_tris = sum(len(m.faces) for m in meshes)

    manifest = {
        "schemaVersion": spec["schemaVersion"],
        "dataset": {
            "name": dataset_cfg["name"],
            "doi": dataset_cfg["doi"],
            "license": dataset_cfg["license"],
            "archiveSha256": dataset_cfg.get("archiveSha256", sha256_file(source_path)),
        },
        "boundsMniMm": {"min": all_min, "max": all_max},
        "totalTriangles": total_tris,
        "structures": [
            {
                "id": m.entity_name,
                "entityName": m.entity_name,
                "displayName": m.display_name,
                "tier": m.tier,
                "hemisphere": m.hemisphere,
                "triangleCount": int(len(m.faces)),
                "colorHex": m.color_hex,
                "license": REQUIRED_LICENSE,
            }
            for m in meshes
        ],
    }
    (out_dir / MANIFEST_FILENAME).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    qa_report = {
        "usdzFile": USDZ_FILENAME,
        "usdzBytes": usdz_path.stat().st_size,
        "usdzSha256": sha256_file(usdz_path),
        "manifestSha256": sha256_file(out_dir / MANIFEST_FILENAME),
        "totalTriangles": total_tris,
        "maxTotalTriangles": int(spec["maxTotalTriangles"]),
        "parts": [
            {
                "entityName": m.entity_name,
                "vertices": int(len(m.vertices_rk)),
                "triangles": int(len(m.faces)),
                "openEdges": int(m.open_edges),
                "nonManifoldEdges": int(m.non_manifold_edges),
                "outwardWinding": bool(m.outward_winding),
                "boundsMniMm": {"min": m.bounds_mni_min, "max": m.bounds_mni_max},
            }
            for m in meshes
        ],
    }
    (out_dir / QA_FILENAME).write_text(json.dumps(qa_report, indent=2) + "\n", encoding="utf-8")
    validate_atlas_dir(out_dir, max_triangles=int(spec["maxTotalTriangles"]))
    return qa_report


def validate_atlas_dir(dist_dir: Path, max_triangles: int = 35000) -> dict[str, Any]:
    """Validate built BrainSurface.usdz, manifest.json, and qa_report.json against all gates."""
    usdz_path = dist_dir / USDZ_FILENAME
    manifest_path = dist_dir / MANIFEST_FILENAME
    qa_path = dist_dir / QA_FILENAME

    for p in (usdz_path, manifest_path, qa_path):
        if not p.exists():
            raise FileNotFoundError(f"Missing required build artifact: {p}")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    qa = json.loads(qa_path.read_text(encoding="utf-8"))

    if not str(manifest.get("schemaVersion", "")).startswith("1."):
        raise ValueError(f"schema_version: unsupported {manifest.get('schemaVersion')!r}")

    if manifest.get("dataset", {}).get("license") != REQUIRED_LICENSE:
        raise ValueError(f"license_hygiene: dataset license must be {REQUIRED_LICENSE}")

    structures = manifest.get("structures", [])
    if len(structures) < 4:
        raise ValueError(f"structure_count: expected >= 4 outer parts, found {len(structures)}")

    for s in structures:
        if s.get("license") != REQUIRED_LICENSE:
            raise ValueError(f"license_hygiene: structure {s.get('id')} has license {s.get('license')!r}")

    total_tris = int(manifest.get("totalTriangles", 0))
    if total_tris <= 0 or total_tris > max_triangles:
        raise ValueError(f"triangle_budget: totalTriangles={total_tris} exceeds limit {max_triangles}")

    for part in qa.get("parts", []):
        if part["openEdges"] != 0 or part["nonManifoldEdges"] != 0:
            raise ValueError(
                f"watertightness: {part['entityName']} has openEdges={part['openEdges']}, "
                f"nonManifoldEdges={part['nonManifoldEdges']}"
            )
        if not part["outwardWinding"]:
            raise ValueError(f"winding: {part['entityName']} has inward face winding")

    # Verify Pixar OpenUSD can open the packaged .usdz and find every entity mesh
    stage = Usd.Stage.Open(str(usdz_path))
    if stage is None:
        raise RuntimeError(f"usd_open: failed to open {usdz_path}")
    for s in structures:
        prim = stage.GetPrimAtPath(f"/BrainAtlasRoot/{s['entityName']}")
        if not prim.IsValid():
            raise ValueError(f"usd_hierarchy: missing prim /BrainAtlasRoot/{s['entityName']}")

    return qa


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build simplified 4-part NextBrain CC0 USDZ surface atlas.")
    parser.add_argument("--source", type=Path, required=True, help="Path to NextBrain 3dAtlas.zip or NIfTI .nii.gz")
    parser.add_argument(
        "--spec",
        type=Path,
        default=Path(__file__).with_name("surface_spec.json"),
        help="Path to surface_spec.json",
    )
    parser.add_argument("--out", type=Path, required=True, help="Output directory (must stay gitignored)")
    args = parser.parse_args(argv)

    qa = build_surface_atlas(args.source, args.spec, args.out)
    print(json.dumps(qa, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
