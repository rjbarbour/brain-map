"""Offline contracts for candidate evidence, using fictional identities only."""

import json
from pathlib import Path
import subprocess
import sys

import pytest

from tools.check_candidate_evidence import check_evidence


SCRIPT = Path(__file__).resolve().parents[1] / "check_candidate_evidence.py"
KINDS = ["simulator", "assignment", "installation", "device", "archive"]
IDENTITY = {
    "mainSha": "a" * 40,
    "version": "0.4.0",
    "appleBuild": "14",
    "atlasTag": "fixture-v1",
    "usdzSha256": "b" * 64,
    "manifestSha256": "c" * 64,
    "mri": "included",
    "mriSha256": "d" * 64,
}


def record(*kinds):
    return {
        "candidate": IDENTITY.copy(),
        "observations": [{"candidate": IDENTITY.copy(), "kind": kind} for kind in kinds],
    }


def excluded_record(*kinds):
    data = record(*kinds)
    for owner in [data, *data["observations"]]:
        identity = owner["candidate"]
        identity["mri"] = "excluded"
        del identity["mriSha256"]
    return data


def run_cli(path):
    return subprocess.run(
        [sys.executable, str(SCRIPT), str(path)], capture_output=True, text=True
    )


@pytest.mark.parametrize(
    "kinds, observed, pending",
    [
        ([], [], KINDS),
        (["assignment", "simulator"], KINDS[:2], KINDS[2:]),
        (["assignment", "simulator", "device"], KINDS[:2] + ["device"], ["installation", "archive"]),
        (["device", "device"], ["device"], ["simulator", "assignment", "installation", "archive"]),
        (KINDS[::-1], KINDS, []),
    ],
)
def test_only_explicit_categories_count(kinds, observed, pending):
    assert check_evidence(record(*kinds)) == (observed, pending, [])


@pytest.mark.parametrize(
    "field, different",
    [
        ("mainSha", "e" * 40),
        ("version", "0.4.1"),
        ("appleBuild", "15"),
        ("atlasTag", "fixture-v2"),
        ("usdzSha256", "e" * 64),
        ("manifestSha256", "e" * 64),
        ("mri", "excluded"),
        ("mriSha256", "e" * 64),
    ],
)
def test_a_single_difference_disqualifies_only_that_row(field, different):
    data = record("simulator", "device")
    data["observations"][1]["candidate"][field] = different
    observed, pending, errors = check_evidence(data)
    assert observed == ["simulator"]
    assert pending == KINDS[1:]
    assert f"observations[1].candidate.{field}" in errors


@pytest.mark.parametrize("field", IDENTITY)
@pytest.mark.parametrize("where", ["candidate", "observations[0].candidate"])
def test_each_identity_must_be_complete(field, where):
    data = record("device")
    owner = data if where == "candidate" else data["observations"][0]
    del owner["candidate"][field]
    observed, pending, errors = check_evidence(data)
    assert observed == []
    assert pending == KINDS
    assert f"{where}.{field}" in errors


@pytest.mark.parametrize(
    "field, invalid",
    [
        ("mainSha", "a" * 39),
        ("mainSha", "x" * 40),
        ("version", "  "),
        ("appleBuild", 14),
        ("appleBuild", ""),
        ("atlasTag", None),
        ("usdzSha256", "b" * 63),
        ("manifestSha256", "c" * 65),
        ("mri", "unspecified"),
        ("mriSha256", "g" * 64),
    ],
)
def test_invalid_identity_fails_even_without_observations(field, invalid):
    data = record()
    data["candidate"][field] = invalid
    assert f"candidate.{field}" in check_evidence(data)[2]


def test_excluded_mri_needs_no_digest_and_hex_is_case_insensitive():
    data = excluded_record("archive")
    row = data["observations"][0]["candidate"]
    for field in ("mainSha", "usdzSha256", "manifestSha256"):
        row[field] = row[field].upper()
    assert check_evidence(data) == (["archive"], KINDS[:-1], [])


def test_included_mri_digest_is_case_insensitive():
    data = record("archive")
    data["observations"][0]["candidate"]["mriSha256"] = IDENTITY["mriSha256"].upper()
    assert check_evidence(data) == (["archive"], KINDS[:-1], [])


@pytest.mark.parametrize("value", ["e" * 64, "", None], ids=["digest", "empty", "null"])
@pytest.mark.parametrize(
    "where, errors",
    [
        ("device", ["observations[1].candidate.mriSha256"]),
        ("reference", ["candidate.mriSha256"]),
        ("both", ["candidate.mriSha256", "observations[1].candidate.mriSha256"]),
    ],
)
def test_excluded_mri_forbids_digest_key(tmp_path, where, errors, value):
    data = excluded_record("simulator", "device")
    if where in ("reference", "both"):
        data["candidate"]["mriSha256"] = value
    if where in ("device", "both"):
        data["observations"][1]["candidate"]["mriSha256"] = value

    observed, pending = (["simulator"], KINDS[1:]) if where == "device" else ([], KINDS)
    path = tmp_path / "CONFIDENTIAL.json"
    path.write_text(json.dumps(data), encoding="utf-8")
    result = run_cli(path)
    assert result.returncode == 1
    assert result.stdout.splitlines() == [
        " ".join(["observed:", *observed]),
        " ".join(["pending:", *pending]),
        *errors,
    ]
    assert result.stderr == ""
    assert check_evidence(data) == (observed, pending, errors)


def test_cli_incomplete_consistent_evidence_succeeds(tmp_path):
    path = tmp_path / "evidence.json"
    path.write_text(json.dumps(record("simulator", "assignment")), encoding="utf-8")
    result = run_cli(path)
    assert result.returncode == 0
    assert result.stdout.splitlines() == [
        "observed: simulator assignment",
        "pending: installation device archive",
    ]
    assert result.stderr == ""


@pytest.mark.parametrize(
    "field, value, diagnostic",
    [
        ("appleBuild", "15", "observations[0].candidate.appleBuild"),
        ("mainSha", "CONFIDENTIAL", "observations[0].candidate.mainSha"),
        ("kind", "CONFIDENTIAL", "observations[0].kind"),
    ],
)
def test_cli_errors_are_redacted_and_deterministic(tmp_path, field, value, diagnostic):
    path = tmp_path / "CONFIDENTIAL.json"
    data = record("device")
    row = data["observations"][0]
    row["notes"] = "CONFIDENTIAL"
    target = row if field == "kind" else row["candidate"]
    target[field] = value
    path.write_text(json.dumps(data), encoding="utf-8")
    for _ in range(2):
        result = run_cli(path)
        assert result.returncode != 0
        assert result.stdout.splitlines() == [
            "observed:",
            "pending: simulator assignment installation device archive",
            diagnostic,
        ]
        assert result.stderr == ""


@pytest.mark.parametrize("payload", [None, b'{"CONFIDENTIAL":', b"\xffCONFIDENTIAL"])
def test_cli_read_errors_are_redacted(tmp_path, payload):
    path = tmp_path / "CONFIDENTIAL.json"
    if payload is not None:
        path.write_bytes(payload)
    result = run_cli(path)
    assert result.returncode != 0
    assert result.stdout.splitlines()[-1] == "input"
    assert "CONFIDENTIAL" not in result.stdout
    assert result.stderr == ""


@pytest.mark.parametrize(
    "data",
    [
        None,
        [],
        {"candidate": IDENTITY},
        {"observations": []},
        {"candidate": IDENTITY, "observations": {}},
        {"candidate": IDENTITY, "observations": [None]},
        {"candidate": IDENTITY, "observations": [{"kind": "device"}]},
        record(["device"]),
    ],
)
def test_malformed_records_do_not_count_as_observations(data):
    observed, pending, errors = check_evidence(data)
    assert observed == []
    assert pending == KINDS
    assert errors


@pytest.mark.parametrize(
    "extra", ['"candidate": "CONFIDENTIAL"', '"CONFIDENTIAL": NaN']
)
def test_cli_rejects_ambiguous_or_nonstandard_json(tmp_path, extra):
    # A permissive decoder would discard the first candidate or accept NaN.
    payload = "{" + extra + ", " + json.dumps(record("device"))[1:]
    path = tmp_path / "evidence.json"
    path.write_text(payload, encoding="utf-8")
    result = run_cli(path)
    assert result.returncode != 0
    assert result.stdout.splitlines() == ["input"]
    assert result.stderr == ""


def test_help_shows_offline_invocation():
    result = run_cli("--help")
    assert result.returncode == 0
    assert "python3 tools/check_candidate_evidence.py evidence.json" in result.stdout
    assert result.stderr == ""
