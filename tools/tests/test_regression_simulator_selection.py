"""Exercise the Tier 3 workflow's Python selector with synthetic simctl output."""

import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
from textwrap import dedent

import pytest


WORKFLOW = Path(__file__).resolve().parents[2] / ".github/workflows/ios-regression.yml"
OLDER = "com.apple.CoreSimulator.SimRuntime.iOS-26-2"
NEWER = "com.apple.CoreSimulator.SimRuntime.iOS-26-10"
PHONE = "iPhone 17 Pro Max"
PAD = "iPad Pro 13-inch"


@pytest.fixture(scope="module")
def selector():
    # Strip the literal block's indentation before applying POSIX shell quoting.
    match = re.search(
        r"^ +run: \|\n( +SIMULATOR_ID=\$\(xcrun simctl .*?^ +')\)$",
        WORKFLOW.read_text(encoding="utf-8"),
        re.MULTILINE | re.DOTALL,
    )
    assert match, "Cannot find the Tier 3 simulator selector in ios-regression.yml"
    command = dedent(match.group(1)).partition(" | ")[2]
    args = shlex.split(command)
    assert args[:2] == ["python3", "-c"] and len(args) == 3, command
    return args[2]


def device(udid, name, available=True):
    return {"udid": udid, "name": name, "isAvailable": available}


def select(selector, preferred, prefix, devices):
    return subprocess.run(
        [sys.executable, "-c", selector],
        input=json.dumps({"devices": devices}),
        env={"PREFERRED_NAME": preferred, "FALLBACK_PREFIX": prefix},
        capture_output=True,
        text=True,
    )


@pytest.mark.parametrize(
    "preferred, prefix, expected",
    [
        (PHONE, "iPhone", "phone-id|iPhone 17 Pro Max"),
        (PAD, "iPad", "pad-id|iPad Pro 13-inch (M4)"),
    ],
)
def test_matrix_reports_actual_name(selector, preferred, prefix, expected):
    devices = {NEWER: [device("phone-id", PHONE), device("pad-id", PAD + " (M4)")]}
    result = select(selector, preferred, prefix, devices)
    assert result.returncode == 0, result.stderr
    assert result.stdout == expected + "\n"


@pytest.mark.parametrize(
    "newer_model, expected",
    [("iPhone 16", "old|iPhone 17 Pro Max"), (PHONE, "new|iPhone 17 Pro Max")],
)
def test_preference_precedes_runtime_then_newest_wins(selector, newer_model, expected):
    devices = {OLDER: [device("old", PHONE)], NEWER: [device("new", newer_model)]}
    result = select(selector, PHONE, "iPhone", devices)
    assert result.returncode == 0, result.stderr
    assert result.stdout == expected + "\n"


def test_fallback_requires_available_device_in_same_family(selector):
    devices = {
        NEWER: [
            device("unavailable", PAD, available=False),
            device("wrong-family", PHONE),
            device("fallback", "iPad Air"),
        ]
    }
    result = select(selector, PAD, "iPad", devices)
    assert result.returncode == 0, result.stderr
    assert result.stdout == "fallback|iPad Air\n"


def test_missing_family_fails_without_destination(selector):
    result = select(selector, PHONE, "iPhone", {NEWER: [device("pad-id", PAD)]})
    assert result.returncode == 1
    assert result.stdout == ""
    assert result.stderr == ""
