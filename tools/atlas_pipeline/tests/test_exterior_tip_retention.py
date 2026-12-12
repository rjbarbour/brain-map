"""Measure sampling and smoothing separately on a synthetic inferior tip (#101)."""

import numpy as np
import pytest

from tools.atlas_pipeline.build_surface import extract_watertight_part, keep_largest_component


PART = {
    "displayName": "Synthetic tip",
    "tier": "cortex",
    "hemisphere": "left",
    "colorHex": "#808080",
    "roughness": 0.5,
}


def _check_tail(mask, step, expected_count):
    # Z starts at zero on every grid. Exclude the body at native Z >= 32 mm.
    count = np.count_nonzero(mask[:, :, :32 // step])
    assert count == expected_count
    return count


# At 1 mm the tail has 3 x 16 x 24 centres. At 4 mm only phase 1
# hits X=29 (1 x 4 x 6). At 2 mm X=30 or X=29,31 hits 8 x 12 YZ centres.
# The unfiltered 0.5 surface extends half a step beyond the extreme centres.
@pytest.mark.parametrize(
    "step, phase, tail_count, lowest_z, z_bounds, x_bounds",
    [
        (1, 0, 1152, 8, (7.5, 55.5), (7.5, 55.5)),
        (4, 0, 0, 32, (30, 54), (6, 54)),
        (4, 1, 24, 8, (6, 54), (7, 55)),
        (2, 0, 96, 8, (7, 55), (7, 55)),
        (2, 1, 192, 8, (7, 55), (8, 56)),
    ],
)
def test_exterior_tip_retention(step, phase, tail_count, lowest_z, z_bounds, x_bounds, capsys):
    native = np.zeros((64, 64, 64), dtype=bool)
    native[8:56, 8:56, 32:56] = True
    native[29:32, 24:40, 8:32] = True
    sampled = native[phase::step, ::step, ::step]

    if (step, phase) == (2, 1):
        # Negative control: using phase 0's count must fail on this grid.
        with pytest.raises(AssertionError):
            _check_tail(sampled, step, 96)
    sampled_count = _check_tail(sampled, step, tail_count)
    assert np.flatnonzero(sampled.any(axis=(0, 1)))[0] * step == lowest_z
    retained = keep_largest_component(sampled)
    retained_count = _check_tail(retained, step, tail_count)
    np.testing.assert_array_equal(retained, sampled)

    # Match the Gaussian width in mm. Taubin iterations are mesh dependent.
    settings = [(0.0, 0)]
    if step > 1:
        sigma = 4.6 / step
        settings.extend([(0.0, 8), (sigma, 0), (sigma, 8)])
    for sigma_vox, iterations in settings:
        mesh = extract_watertight_part(
            sampled,
            origin_mni_mm=np.array([phase, 0, 0], dtype=float),
            spacing_mm=np.full(3, step, dtype=float),
            entity_name="SyntheticTip",
            part_cfg=PART,
            gaussian_sigma=sigma_vox,
            taubin_iters=iterations,
        )
        lo, hi = mesh.bounds_mni_min, mesh.bounds_mni_max
        assert np.isfinite([lo, hi]).all()
        assert np.isfinite(mesh.vertices_rk).all()
        assert np.isfinite(mesh.normals).all()
        assert len(mesh.faces) > 0
        assert mesh.open_edges == mesh.non_manifold_edges == 0
        assert mesh.outward_winding
        if sigma_vox == 0 and iterations == 0:
            assert (lo[2], hi[2]) == z_bounds
            assert (lo[0], hi[0]) == x_bounds
            baseline_z = lo[2]

        # Preserve the measurements in quiet Tools CI logs even on success.
        with capsys.disabled():
            print(
                f"tip s={step} p={phase} sigma_vox={sigma_vox:.2f} taubin={iterations} "
                f"sampled={sampled_count} retained={retained_count} "
                f"z_mm={lo[2]:.3f}..{hi[2]:.3f} dz_min_mm={lo[2] - baseline_z:+.3f} "
                f"triangles={len(mesh.faces)} open={mesh.open_edges} "
                f"non_manifold={mesh.non_manifold_edges} outward={mesh.outward_winding}"
            )
