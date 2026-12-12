#!/usr/bin/env python3
"""Headless builder for the NextBrain CC0 outer surface and optional internal structures.

Converts a single-hemisphere MNI152 RAS+ NIfTI segmentation (or NextBrain 3dAtlas.zip)
into a clean, watertight, low-poly RealityKit BrainSurface.usdz + manifest.json + qa_report.json.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import tempfile
import zipfile
from collections import defaultdict
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Any

import nibabel as nib
import numpy as np
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt
from scipy import ndimage, sparse
from skimage.measure import marching_cubes

if __package__:
    from .inner_masks import inner_masks, source_coverage
else:
    from inner_masks import inner_masks, source_coverage

REQUIRED_LICENSE = "CC0-1.0"
USDZ_FILENAME = "BrainSurface.usdz"
MANIFEST_FILENAME = "manifest.json"
QA_FILENAME = "qa_report.json"
SURFACE_SPEC = Path(__file__).with_name("surface_spec.json")
INNER_SPEC = Path(__file__).with_name("inner_spec.json")
# Keep the staging contract independent of tiers emitted by the builder.
SUPPORTED_INNER_TIERS = frozenset({
    "deep_forebrain", "ventricles", "brainstem_nucleus", "brainstem_tract", "cn_root",
})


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
    label_ids: tuple[int, ...] = ()

    @property
    def centroid_mni_mm(self) -> list[float]:
        """Volume centroid of the exported mesh, independent of triangle density."""
        a, b, c = self.vertices_rk.astype(np.float64)[self.faces].transpose(1, 0, 2)
        weights = np.einsum("ij,ij->i", a, np.cross(b, c))
        x, y, z = np.average(a + b + c, weights=weights, axis=0) / 4
        return [round(float(v) * 1000, 3) for v in (-x, z, y)]


def mirror_mesh(left: MeshData, entity_name: str, cfg: dict[str, Any]) -> MeshData:
    """Reflect across MNI X=0, reversing triangle winding to keep normals outward."""
    vertices = left.vertices_rk.copy()
    vertices[:, 0] *= -1
    faces = left.faces[:, [0, 2, 1]].copy()
    open_edges, non_manifold, volume = compute_topology_metrics(vertices.astype(np.float64), faces)
    return replace(
        left,
        entity_name=entity_name,
        display_name=cfg["displayName"],
        color_hex=cfg["colorHex"],
        roughness=cfg["roughness"],
        hemisphere="right",
        vertices_rk=vertices,
        faces=faces,
        normals=compute_vertex_normals(vertices, faces),
        open_edges=open_edges,
        non_manifold_edges=non_manifold,
        outward_winding=volume > 0,
        bounds_mni_min=[-left.bounds_mni_max[0], *left.bounds_mni_min[1:]],
        bounds_mni_max=[-left.bounds_mni_min[0], *left.bounds_mni_max[1:]],
    )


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
    # Build adjacency once. Sparse multiplication takes the per-vertex neighbor
    # averages in bulk, including when there are hundreds of internal meshes.
    src = faces.ravel()
    dst = faces[:, [1, 2, 0]].ravel()
    adj = sparse.csr_matrix((np.ones(len(src)), (src, dst)), shape=(len(verts), len(verts)))
    adj = adj.maximum(adj.T)
    adj.data.fill(1.0)
    degree = np.asarray(adj.sum(axis=1))
    v = verts.astype(np.float64, copy=True)
    for _ in range(iterations):
        for factor in (lam, mu):
            average = np.divide(adj @ v, degree, out=v.copy(), where=degree > 0)
            v += factor * (average - v)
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
    largest_only: bool = True,
    medial_limit_mm: float | None = None,
) -> MeshData:
    if not np.any(mask):
        raise ValueError(f"empty_roi: {entity_name} has no voxels")
    work = keep_largest_component(mask) if largest_only else mask
    if fill_holes:
        work = ndimage.binary_fill_holes(work)

    # Pad with 2 zero voxels on every side so marching_cubes always closes every boundary
    pad = 2
    padded = np.pad(work.astype(np.float32), pad_width=pad, mode="constant", constant_values=0.0)
    if gaussian_sigma > 0:
        padded = ndimage.gaussian_filter(padded, sigma=gaussian_sigma)

    if padded.max() <= 0.5:
        raise ValueError(f"empty_roi: {entity_name} lost during smoothing")
    verts_vox, faces, _, _ = marching_cubes(padded, level=0.5)
    verts_vox = verts_vox - float(pad)
    verts_mni_mm = verts_vox * spacing_mm[None, :] + origin_mni_mm[None, :]

    if taubin_iters > 0:
        verts_mni_mm = taubin_smooth(verts_mni_mm, faces, iterations=taubin_iters)

    # Marching cubes extends beyond the last voxel centre. Keep the cortical
    # hit surfaces apart after smoothing, before mirroring. Compress just the
    # medial band monotonically so distinct vertices never snap to one plane.
    if medial_limit_mm is not None:
        x = verts_mni_mm[:, 0]
        edge = float(x.max())
        if edge > medial_limit_mm:
            start = medial_limit_mm - spacing_mm[0]
            band = x > start
            x[band] = start + (x[band] - start) * (medial_limit_mm - start) / (edge - start)

    verts_rk = mni_mm_to_realitykit_m(verts_mni_mm)
    faces_i32 = faces.astype(np.int32, copy=True)

    open_edges, non_manifold, signed_vol = compute_topology_metrics(verts_rk, faces_i32)
    if signed_vol < 0:
        faces_i32 = faces_i32[:, [0, 2, 1]]
        open_edges, non_manifold, signed_vol = compute_topology_metrics(verts_rk, faces_i32)

    if not np.isfinite(signed_vol) or signed_vol <= 0:
        raise ValueError(f"winding: {entity_name} has no positive volume")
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
        label_ids=tuple(part_cfg.get("labelIds", [])),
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


def build_surface_atlas(
    source_path: Path,
    spec_path: Path,
    out_dir: Path,
    *,
    include_inner: bool = False,
) -> dict[str, Any]:
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    dataset_cfg = spec["dataset"]
    if dataset_cfg.get("license") != REQUIRED_LICENSE:
        raise ValueError(f"license_hygiene: expected {REQUIRED_LICENSE}, got {dataset_cfg.get('license')!r}")

    inner_spec = json.loads(INNER_SPEC.read_text(encoding="utf-8")) if include_inner else None
    source_sha = sha256_file(source_path)
    if (include_inner or source_path.suffix == ".zip") and source_sha != dataset_cfg.get("archiveSha256"):
        raise ValueError("source_checksum: expected the pinned NextBrain archive")

    if include_inner:
        pinned = json.loads(SURFACE_SPEC.read_text())["dataset"]
        if source_path.suffix != ".zip" or dataset_cfg != pinned:
            raise ValueError("source_checksum: expanded builds require the pinned NextBrain ZIP and provenance")

    img, tmp_nii = load_nifti_from_source(source_path)
    try:
        aff = np.asarray(img.affine, dtype=np.float64)
        vox_mm = np.abs(np.diag(aff[:3, :3]))
        if not np.isfinite(aff).all() or not np.allclose(aff[:3, :3], np.diag(vox_mm)) or np.any(vox_mm <= 0):
            raise ValueError("Expected positive-diagonal RAS+ affine")
        target_mm = float(spec.get("targetVoxelMm", 2.4))
        strides = np.maximum(1, np.round(target_mm / vox_mm).astype(int))
        # Only the expanded atlas needs source-resolution voxels. Read them once.
        if include_inner:
            full_labels = np.asarray(img.dataobj, dtype=np.uint16)
            if full_labels.ndim == 4:
                full_labels = full_labels[..., 0]
            raw = full_labels[::strides[0], ::strides[1], ::strides[2]]
        else:
            raw = np.asarray(img.dataobj[::strides[0], ::strides[1], ::strides[2]])
        if raw.ndim == 4:
            raw = raw[..., 0]
        labels = raw.astype(np.int32)

        spacing_mm = vox_mm * strides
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
        medial_limit_mm=-gap_mm,
        gaussian_sigma=sigma,
        taubin_iters=taubin_iters,
    )

    # 2. RightHemisphere (exact mirror of LeftHemisphere across MNI x = 0 -> RK x = 0, flipping winding)
    right_mesh = mirror_mesh(left_mesh, "RightHemisphere", parts_cfg["RightHemisphere"])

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
    exterior_triangles = sum(len(m.faces) for m in meshes)
    max_triangles = min(35000, int(spec["maxTotalTriangles"]))
    if exterior_triangles > max_triangles:
        raise ValueError("triangle_budget: outer surface exceeds its own budget")
    if include_inner:
        max_triangles = min(300000, int(inner_spec["maxTotalTriangles"]))
        boxes = ndimage.find_objects(full_labels.T)
        coverage = source_coverage(source_path, inner_spec, boxes)
        coverage["sampling"] = {}
        for name, cfg, mask, origin, spacing in inner_masks(full_labels, origin_mm, vox_mm, inner_spec, boxes=boxes):
            coverage["sampling"].update(cfg["sampling"])
            midline = cfg["hemisphere"] == "midline"
            part = extract_watertight_part(
                mask, origin, spacing, name if midline else "Left" + name,
                {**cfg, "displayName": cfg["displayName"] if midline else "Left " + cfg["displayName"]},
                gaussian_sigma=cfg["gaussianSigma"],
                taubin_iters=2,
                fill_holes=False,
                largest_only=False,
            )
            meshes.append(part)
            if not midline:
                meshes.append(mirror_mesh(part, "Right" + name, {**cfg, "displayName": "Right " + cfg["displayName"]}))
    out_dir.mkdir(parents=True, exist_ok=True)
    usdz_path = out_dir / USDZ_FILENAME
    write_usdz(meshes, usdz_path)

    all_min = [round(min(m.bounds_mni_min[i] for m in meshes), 3) for i in range(3)]
    all_max = [round(max(m.bounds_mni_max[i] for m in meshes), 3) for i in range(3)]
    total_tris = sum(len(m.faces) for m in meshes)

    manifest = {
        "schemaVersion": spec["schemaVersion"],
        "dataset": {
            "name": "NextBrain" if include_inner else dataset_cfg["name"],
            "doi": dataset_cfg["doi"],
            "license": dataset_cfg["license"],
            "archiveSha256": source_sha,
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
                "centroidMniMm": m.centroid_mni_mm,
                **({"sourceLabelIds": list(m.label_ids)} if m.label_ids else {}),
                "colorHex": m.color_hex,
                "license": REQUIRED_LICENSE,
            }
            for m in meshes
        ],
    }
    (out_dir / MANIFEST_FILENAME).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    qa_report = {
        "archiveSha256": source_sha,
        "exteriorTriangles": exterior_triangles,
        "manifestBytes": (out_dir / MANIFEST_FILENAME).stat().st_size,
        **({"sourceCoverage": coverage} if include_inner else {}),
        "usdzFile": USDZ_FILENAME,
        "usdzBytes": usdz_path.stat().st_size,
        "usdzSha256": sha256_file(usdz_path),
        "manifestSha256": sha256_file(out_dir / MANIFEST_FILENAME),
        "totalTriangles": total_tris,
        "maxTotalTriangles": max_triangles,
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
    validate_atlas_dir(out_dir, max_triangles=max_triangles)
    return qa_report


def _bounds(record: dict[str, Any]) -> np.ndarray:
    bounds = record.get("boundsMniMm", {})
    values = np.asarray([bounds.get("min"), bounds.get("max")])
    if (values.shape != (2, 3) or values.dtype.kind not in "iuf" or not np.isfinite(values).all()
            or np.any(values[0] >= values[1])):
        raise ValueError("bounds: expected finite, strictly ordered MNI coordinates")
    return values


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

    if not re.fullmatch(r"1\.\d+\.\d+", str(manifest.get("schemaVersion", ""))):
        raise ValueError(f"schema_version: unsupported {manifest.get('schemaVersion')!r}")

    if manifest.get("dataset", {}).get("license") != REQUIRED_LICENSE:
        raise ValueError(f"license_hygiene: dataset license must be {REQUIRED_LICENSE}")

    atlas_min, atlas_max = _bounds(manifest)
    structures = manifest.get("structures", [])
    if len(structures) < 4:
        raise ValueError(f"structure_count: expected >= 4 outer parts, found {len(structures)}")

    for s in structures:
        if s.get("license") != REQUIRED_LICENSE:
            raise ValueError(f"license_hygiene: structure {s.get('id')} has license {s.get('license')!r}")

        if (s.get("id") != s.get("entityName") or not s.get("entityName")
                or not s.get("displayName", "").strip() or not s.get("tier", "").strip()
                or s.get("hemisphere") not in ("left", "right", "midline")):
            raise ValueError("structure_names: invalid ID, name, tier or hemisphere")
        if type(s.get("triangleCount")) is not int or s["triangleCount"] <= 0:
            raise ValueError("triangle_count: each mesh must have triangles")

    total_tris = manifest.get("totalTriangles")
    if type(total_tris) is not int:
        raise ValueError("triangle_count: expected an integer")
    max_triangles = min(max_triangles, 300000)
    if total_tris <= 0 or total_tris > max_triangles:
        raise ValueError(f"triangle_budget: totalTriangles={total_tris} exceeds limit {max_triangles}")

    parts = qa.get("parts", [])
    part_by_name = {part["entityName"]: part for part in parts}
    names = {s["entityName"] for s in structures}
    if len(names) != len(structures) or len(parts) != len(names) or names != set(part_by_name):
        raise ValueError("structure_names: expected one unique QA record per entity")
    if total_tris != qa.get("totalTriangles") or total_tris != sum(s["triangleCount"] for s in structures):
        raise ValueError("triangle_count: manifest and QA totals disagree")

    surface = json.loads(SURFACE_SPEC.read_text())
    exterior = surface["parts"]
    if exterior.keys() - names:
        raise ValueError("structure_names: missing exterior mesh")
    outer_count = sum(s["triangleCount"] for s in structures if s["entityName"] in exterior)
    if outer_count > 35000 or outer_count != qa.get("exteriorTriangles", outer_count):
        raise ValueError("triangle_budget: invalid exterior triangle count")
    coverage = qa.get("sourceCoverage", {})
    if names - exterior.keys() or coverage:
        dataset = manifest["dataset"]
        if (dataset != {**surface["dataset"], "name": "NextBrain"}
                or dataset["archiveSha256"] != qa.get("archiveSha256")):
            raise ValueError("source_checksum: expected pinned provenance")
        actual = defaultdict(list)
        for s in structures:
            if s["entityName"] in exterior:
                continue
            if not isinstance(s.get("sourceLabelIds"), list) or not s["sourceLabelIds"]:
                raise ValueError("source_coverage: missing labels")
            for label in s["sourceLabelIds"]:
                if type(label) is not int or label <= 0:
                    raise ValueError("source_coverage: invalid source ID")
                actual[str(label)].append(s["entityName"])
        expected = {i: row["entities"] for i, row in coverage.get("labels", {}).items()}
        if not actual or actual != expected or len(actual) != coverage.get("sourceLabelCount"):
            raise ValueError("source_coverage: intended and exported labels disagree")
        sampling = coverage.get("sampling", {})
        if sampling.keys() != actual.keys() or any(
            not 0 < row["aboveThresholdVoxels"] <= row["retainedVoxels"] <= row["sampledVoxels"]
            for row in sampling.values()
        ):
            raise ValueError("source_coverage: missing sampled or retained source labels")

    for part in parts:
        if part["openEdges"] != 0 or part["nonManifoldEdges"] != 0:
            raise ValueError(
                f"watertightness: {part['entityName']} has openEdges={part['openEdges']}, "
                f"nonManifoldEdges={part['nonManifoldEdges']}"
            )
        if part["outwardWinding"] is not True:
            raise ValueError(f"winding: {part['entityName']} has inward face winding")

    records = {s["entityName"]: s for s in structures}
    for name, s in records.items():
        if name in exterior:
            if any(s[k] != exterior[name][k] for k in ("tier", "hemisphere")):
                raise ValueError(f"structure_names: incorrect exterior metadata for {name}")
        elif s["tier"] not in SUPPORTED_INNER_TIERS:
            raise ValueError(f"inner_tier: unsupported tier {s['tier']!r} for {name}")
        low, high = _bounds(part_by_name[name])
        if np.any(low < atlas_min) or np.any(high > atlas_max):
            raise ValueError(f"bounds: {name} extends outside atlas")
        # Older surface manifests omitted centroids.
        if "centroidMniMm" in s or len(structures) > 4:
            center = np.asarray(s.get("centroidMniMm"))
            if (center.shape != (3,) or center.dtype.kind not in "iuf" or not np.isfinite(center).all()
                    or np.any(center < low) or np.any(center > high)):
                raise ValueError(f"centroid: {name} is outside its MNI bounds")
            if name not in exterior:
                side = "left" if name.startswith("Left") else "right" if name.startswith("Right") else "midline"
                if s["hemisphere"] != side or (side == "midline" and not low[0] < 0 < high[0]):
                    raise ValueError(f"orientation: incorrect hemisphere or midline bounds for {name}")
                if side == "left":
                    right = records["Right" + name[4:]].get("centroidMniMm")
                    if center[0] >= 0 or right is None or not np.allclose(right, center * [-1, 1, 1], atol=0.001):
                        raise ValueError(f"centroid: {name} is not mirrored across MNI x=0")

    if sha256_file(usdz_path) != qa.get("usdzSha256") or sha256_file(manifest_path) != qa.get("manifestSha256"):
        raise ValueError("checksum: packaged atlas and QA hashes disagree")

    if (qa.get("usdzBytes") != usdz_path.stat().st_size
            or qa.get("manifestBytes", manifest_path.stat().st_size) != manifest_path.stat().st_size):
        raise ValueError("size: packaged atlas and QA sizes disagree")

    # Verify Pixar OpenUSD can open the packaged .usdz and find every entity mesh
    stage = Usd.Stage.Open(str(usdz_path))
    if stage is None:
        raise RuntimeError(f"usd_open: failed to open {usdz_path}")
    if UsdGeom.GetStageUpAxis(stage) != UsdGeom.Tokens.y or UsdGeom.GetStageMetersPerUnit(stage) != 1.0:
        raise ValueError("orientation: expected Y-up meters")
    paths = {str(p.GetPath()) for p in stage.Traverse() if p.IsA(UsdGeom.Mesh)}
    if paths != {f"/BrainAtlasRoot/{name}" for name in names}:
        raise ValueError("usd_hierarchy: unexpected or missing meshes")
    for s in structures:
        prim = stage.GetPrimAtPath(f"/BrainAtlasRoot/{s['entityName']}")
        if not prim.IsValid() or not prim.IsA(UsdGeom.Mesh):
            raise ValueError(f"usd_hierarchy: missing prim /BrainAtlasRoot/{s['entityName']}")
        mesh = UsdGeom.Mesh(prim)
        counts = np.asarray(mesh.GetFaceVertexCountsAttr().Get())
        if np.any(counts != 3) or mesh.GetOrientationAttr().Get() != UsdGeom.Tokens.rightHanded:
            raise ValueError("orientation: expected right-handed triangles")
        count = len(counts)
        if count != s["triangleCount"] or count != part_by_name[s["entityName"]]["triangles"]:
            raise ValueError(f"triangle_count: {s['entityName']} has {count} faces")

        vertices = np.asarray(mesh.GetPointsAttr().Get(), dtype=np.float64)
        faces = np.asarray(mesh.GetFaceVertexIndicesAttr().Get()).reshape(-1, 3)
        if len(faces) != count or np.any(faces < 0) or np.any(faces >= len(vertices)):
            raise ValueError("triangle_count: invalid face indices")
        opened, non_manifold, volume = compute_topology_metrics(vertices, faces)
        if opened or non_manifold or not volume > 0:
            raise ValueError(f"watertightness or winding: {s['entityName']} failed packaged geometry checks")
        mni = vertices[:, [0, 2, 1]] * [-1000, 1000, 1000]
        actual_bounds = [mni.min(axis=0), mni.max(axis=0)]
        # Verify actual exported points, not rounded QA bounds.
        if s["entityName"] in ("LeftHemisphere", "RightHemisphere"):
            side = -1 if s["entityName"] == "LeftHemisphere" else 1
            if np.min(side * mni[:, 0]) < float(surface["midlineGapMm"]) - 1e-5:
                raise ValueError(f"cortical_gap: {s['entityName']} crosses the medial limit")
        if not np.allclose(actual_bounds, _bounds(part_by_name[s["entityName"]]), atol=0.00051, rtol=0):
            raise ValueError(f"bounds: packaged points disagree for {s['entityName']}")

    return qa


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build the NextBrain CC0 USDZ atlas with optional interior structures.")
    parser.add_argument("--source", type=Path, required=True, help="Path to NextBrain 3dAtlas.zip or NIfTI .nii.gz")
    parser.add_argument(
        "--spec",
        type=Path,
        default=SURFACE_SPEC,
        help="Path to surface_spec.json",
    )
    parser.add_argument("--out", type=Path, required=True, help="Output directory (must stay gitignored)")
    parser.add_argument(
        "--include-inner", action="store_true",
        help="Include deep forebrain, ventricular, internal brainstem and cranial nerve structures from the pinned archive",
    )
    args = parser.parse_args(argv)

    qa = build_surface_atlas(args.source, args.spec, args.out, include_inner=args.include_inner)
    print(json.dumps(qa, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
