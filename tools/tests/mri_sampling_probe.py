"""Test-only, in-memory uint8 sampler for synthetic geometry experiments."""

import hashlib
from itertools import product
import math

import numpy as np


def keeps(model_m, plane, flipped):
    """One zero-plane clip, independent of the volume and sample lookup."""
    x, y, z = model_m
    # Signed MNI directions in model space. Only sagittal reverses sign.
    distance = {"sagittal": -x, "coronal": z, "axial": y}[plane]
    return distance >= 0 if flipped else distance <= 0


class Probe:
    """Validate the entire synthetic package before exposing any intensities."""

    def __init__(
        self,
        *,
        data,
        shape,
        affine,
        reference,
        expected_reference,
        sha256,
        coverage,
        byte_limit,
    ):
        if not isinstance(reference, str) or not reference or reference != expected_reference:
            raise ValueError("unexpected reference")
        if (
            not isinstance(shape, (tuple, list))
            or len(shape) != 3
            or any(type(n) is not int or n <= 0 for n in shape)
        ):
            raise ValueError("expected three positive integer dimensions")
        if not isinstance(data, bytes) or len(data) != math.prod(shape):
            raise ValueError("expected one byte per voxel")
        if type(byte_limit) is not int or len(data) > byte_limit:
            raise ValueError("byte budget exceeded")
        if hashlib.sha256(data).hexdigest() != sha256:
            raise ValueError("payload SHA-256 mismatch")

        forward = np.array(affine, dtype=float)
        if (
            forward.shape != (4, 4)
            or not np.isfinite(forward).all()
            or not np.array_equal(forward[3], (0, 0, 0, 1))
        ):
            raise ValueError("expected a finite homogeneous affine")
        try:
            inverse = np.linalg.inv(forward)
        except np.linalg.LinAlgError as error:
            raise ValueError("singular affine") from error
        if not np.isfinite(inverse).all():
            raise ValueError("nonfinite inverse")

        # The required MNI box must fit within the voxel centres. Under an
        # affine map, checking its eight corners suffices even for oblique grids.
        bounds = np.asarray(coverage, dtype=float)
        if (
            bounds.shape != (2, 3)
            or not np.isfinite(bounds).all()
            or np.any(bounds[0] > bounds[1])
        ):
            raise ValueError("invalid coverage bounds")
        last = np.subtract(shape, 1)
        for corner in product(*bounds.T):
            ijk = (inverse @ (*corner, 1))[:3]
            if not np.all((0 <= ijk) & (ijk <= last)):
                raise ValueError("incomplete coverage")

        self._forward = forward
        self._inverse = inverse
        self._shape = tuple(shape)
        self._data = data

    def mni_mm(self, ijk):
        return tuple((self._forward @ (*ijk, 1))[:3])

    def model_m(self, ijk):
        x, y, z = self.mni_mm(ijk)
        return -x / 1000, z / 1000, y / 1000

    def sample(self, model_m):
        """Return continuous indices even outside the half-open sample domain."""
        x, y, z = model_m
        mni = (-1000 * x, 1000 * z, 1000 * y, 1)
        indices = tuple((self._inverse @ mni)[:3])
        if not all(-0.5 <= q < n - 0.5 for q, n in zip(indices, self._shape)):
            return indices, None

        # Nearest centre with ties toward the larger index, i fastest.
        i, j, k = (math.floor(q + 0.5) for q in indices)
        width, height, _ = self._shape
        return indices, self._data[i + width * (j + height * k)]
