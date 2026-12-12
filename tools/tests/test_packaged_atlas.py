"""Black-box tests for the offline audit. All payloads are synthetic."""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

import pytest


SCRIPT = Path(__file__).resolve().parents[1] / "audit_packaged_atlas.py"
MESH = "BrainSurface.usdz"
MANIFEST = "manifest.json"
MESH_BYTES = b"dummy mesh"
DOI = "10.1234/synthetic"
ARCHIVE_SHA = hashlib.sha256(b"dummy archive").hexdigest()


def metadata(count=4, version="1.0.0"):
    return {
        "schemaVersion": version,
        "dataset": {
            "name": "Synthetic",
            "doi": DOI,
            "archiveSha256": ARCHIVE_SHA,
            "license": "CC0-1.0",
        },
        "structures": [
            {"id": f"part{i}", "license": "CC0-1.0"} for i in range(count)
        ],
    }


def package(app, folder="", manifest=None):
    directory = app / folder
    directory.mkdir(parents=True, exist_ok=True)
    if manifest is None:
        manifest = json.dumps(metadata()).encode()
    (directory / MESH).write_bytes(MESH_BYTES)
    (directory / MANIFEST).write_bytes(manifest)
    # Pin these exact bytes, including deliberate metadata defects.
    return {
        "--usdz-sha256": hashlib.sha256(MESH_BYTES).hexdigest(),
        "--manifest-sha256": hashlib.sha256(manifest).hexdigest(),
        "--dataset-doi": DOI,
        "--archive-sha256": ARCHIVE_SHA,
    }


@pytest.fixture
def app(tmp_path):
    return tmp_path / "Private Candidate.app"


def audit(app, pins, *extra):
    args = [value for pair in pins.items() for value in pair]
    return subprocess.run(
        [sys.executable, str(SCRIPT), str(app), *args, *extra],
        capture_output=True, text=True, timeout=10,
    )


def rejected(result, code=1):
    assert result.returncode == code
    assert result.stdout == ""
    assert re.fullmatch(r"[A-Z][A-Z0-9_]*\n", result.stderr)


@pytest.mark.parametrize("folder,count,version", [("", 4, "1.0.0"), ("StagedAtlas", 8, "1.2.3")])
def test_accepts_one_pair_without_changing_bundle(app, folder, count, version):
    manifest = json.dumps(metadata(count, version)).encode()
    pins = package(app, folder, manifest)
    (app / "Info.plist").write_bytes(b"unrelated")
    expected = {path: path.read_bytes() for path in app.rglob("*") if path.is_file()}
    result = audit(app, pins)
    assert (result.returncode, result.stdout, result.stderr) == (0, "OK\n", "")
    assert {path: path.read_bytes() for path in app.rglob("*") if path.is_file()} == expected


@pytest.mark.parametrize("name", [MESH, MANIFEST])
def test_one_byte_change(app, name):
    pins = package(app)
    path = app / name
    path.write_bytes(path.read_bytes() + b" ")  # Still valid JSON for the manifest.
    rejected(audit(app, pins))


@pytest.mark.parametrize("flag", ["--usdz-sha256", "--manifest-sha256", "--archive-sha256"])
def test_wrong_independent_pin(app, flag):
    pins = package(app)
    pins[flag] = "0" * 64
    rejected(audit(app, pins))


@pytest.mark.parametrize("field,value", [
    ("doi", "10.1234/private-candidate"),
    ("archiveSha256", "f" * 64),
    ("license", "unknown"),
])
def test_dataset_mismatch(app, field, value):
    data = metadata()
    data["dataset"][field] = value
    rejected(audit(app, package(app, manifest=json.dumps(data).encode())))


@pytest.mark.parametrize("field,value", [
    ("schemaVersion", "2.0.0"),
    ("schemaVersion", "1.bad"),
    ("schemaVersion", 1.0),
    ("dataset", []),
    ("structures", []),
    ("structures", {"license": "CC0-1.0"}),
    ("structures", [None]),
])
def test_malformed_fields(app, field, value):
    data = metadata()
    data[field] = value
    rejected(audit(app, package(app, manifest=json.dumps(data).encode())))


@pytest.mark.parametrize("missing", ["structures", "dataset_license", "record_license"])
def test_missing_evidence(app, missing):
    data = metadata()
    if missing == "structures":
        del data["structures"]
    elif missing == "dataset_license":
        del data["dataset"]["license"]
    else:
        del data["structures"][-1]["license"]
    rejected(audit(app, package(app, manifest=json.dumps(data).encode())))


def test_unknown_license_on_last_expanded_record(app):
    data = metadata(8)
    data["structures"][-1]["license"] = "unknown"
    rejected(audit(app, package(app, manifest=json.dumps(data).encode())))


@pytest.mark.parametrize("raw", [
    b'{"private-identity":',
    b"\xff",
    b"null",
    b"[]",
    b'{"private": NaN,' + json.dumps(metadata()).encode()[1:],
    b'{"schemaVersion": "2.0.0",' + json.dumps(metadata()).encode()[1:],
])
def test_malformed_or_ambiguous_json(app, raw):
    rejected(audit(app, package(app, manifest=raw)))


@pytest.mark.parametrize("name", [MESH, MANIFEST])
def test_missing_or_split(app, name):
    pins = package(app)
    (app / "StagedAtlas").mkdir()
    moved = (app / name).rename(app / "StagedAtlas" / name)
    rejected(audit(app, pins))
    moved.unlink()
    rejected(audit(app, pins))


def test_shadows_even_when_bytes_agree(app):
    pins = package(app)
    package(app, "StagedAtlas")
    rejected(audit(app, pins))
    (app / "StagedAtlas" / MESH).unlink()
    rejected(audit(app, pins))


@pytest.mark.parametrize("relative", ["", "StagedAtlas", MESH, MANIFEST])
def test_external_symlink_to_matching_evidence(app, relative):
    pins = package(app, "StagedAtlas" if relative == "StagedAtlas" else "")
    path = app / relative
    outside = path.rename(app.parent / "private-target")
    path.symlink_to(outside, target_is_directory=outside.is_dir())
    rejected(audit(app, pins))


@pytest.mark.parametrize("suffix", [".USDZ", ".glb", ".nii.gz", ".mgz", ".trk"])
def test_extra_nested_payload_is_redacted_and_deterministic(app, suffix):
    pins = package(app)
    private = app / "private-identity"
    private.mkdir()
    (private / ("sensitive" + suffix)).write_bytes(b"private contents")
    result = audit(app, pins)
    rejected(result)
    assert audit(app, pins).stderr == result.stderr


def test_usage_error_does_not_echo_arguments(app):
    rejected(audit(app, package(app), "--unknown=private-value"), code=2)
