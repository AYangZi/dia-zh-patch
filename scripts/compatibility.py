#!/usr/bin/env python3
"""Fetch compatibility evidence; remote records are declarative data only."""
import argparse
import hashlib
import json
import os
import platform
import plistlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = "AYangZi/dia-zh-patch"
API = "https://api.github.com/repos/" + REPO
CATALOG = "compatibility-data"
WORKFLOW = ".github/workflows/compatibility.yml"
SCHEMA = 1


def engine_id(root=ROOT):
    digest = hashlib.sha256()
    paths = ["dia-zh.command", "native/DiaZhMenu.m", "scripts/sign-app.zsh",
             "scripts/build-menu.zsh", "scripts/follow.py", "scripts/language-preference.jxa",
             "translations/zh-Hans.strings",
             "translations/menu-keys.txt"]
    paths += sorted(str(p.relative_to(root)) for p in (root / "native/entitlements").glob("*.plist"))
    for name in paths:
        blob = (root / name).read_bytes()
        digest.update(name.encode() + b"\0" + hashlib.sha256(blob).digest())
    return digest.hexdigest()


def identifier(version, build, major, engine):
    if not (re.fullmatch(r"\d+(?:\.\d+){1,3}", version) and re.fullmatch(r"\d+", build)
            and re.fullmatch(r"\d+", major) and re.fullmatch("[0-9a-f]{64}", engine)):
        raise ValueError("Invalid compatibility key")
    return f"records/{version}-{build}-macos{major}-arm64-{engine}.json"


def installed(app):
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise ValueError("Checking an installed app requires macOS on Apple Silicon")
    p = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if p.get("CFBundleIdentifier") != "company.thebrowser.dia":
        raise ValueError("Unexpected application identity")
    requirement = 'anchor apple generic and identifier "company.thebrowser.dia" and certificate leaf[subject.OU] = "S6N382Y83G"'
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", "-R=" + requirement, str(app)], check=True)
    description = subprocess.check_output(["/usr/bin/codesign", "-dv", "--verbose=4", str(app)],
                                          stderr=subprocess.STDOUT, text=True)
    cdhash = re.search(r"^CDHash=([0-9a-f]{40})$", description, re.M)
    if cdhash is None:
        raise ValueError("Missing official code signature hash")
    return dict(version=p["CFBundleShortVersionString"], build=p["CFBundleVersion"],
                macos=platform.mac_ver()[0].split(".")[0], arch="arm64", cdhash=cdhash[1], engine=engine_id())


def gh(path):
    raw = subprocess.check_output(["curl", "--fail", "--silent", "--show-error", "--max-time",
                                  "25", "--max-filesize", "2000000", API + path])
    return json.loads(raw)


def validate(record, expected, run):
    if not isinstance(record, dict) or record.get("schema") != SCHEMA or record.get("mode") != "core":
        raise ValueError("Unknown compatibility record")
    if any(record.get(k) != v for k, v in expected.items()):
        raise ValueError("Wrong app, OS or engine")
    if (run.get("id") != record.get("run") or run.get("head_sha") != record.get("source")
        or run.get("head_branch") != "main" or run.get("path") != WORKFLOW
        or run.get("repository", {}).get("full_name") != REPO
        or run.get("event") not in ("workflow_dispatch", "schedule")
        or run.get("conclusion") != "success"):
        raise ValueError("No successful trusted runtime acceptance")
    automatic = record.get("automatic")
    if automatic not in (None, "apple-language"):
        raise ValueError("Unexpected automatic update mechanism")
    return {**expected, "mode": "core", "automatic": automatic, "run": run["html_url"], "schema": SCHEMA}


def verified(expected):
    import base64
    key = identifier(expected["version"], expected["build"], expected["macos"], expected["engine"])
    entries = gh(f"/commits?sha={CATALOG}&path={key}&per_page=1")
    if not entries:
        raise ValueError("No verified record for this exact configuration")
    commit = entries[0]
    if not (commit["commit"]["verification"]["verified"] and
            (commit.get("author") or {}).get("id") == 41898282 and
            (commit.get("committer") or {}).get("id") in (41898282, 19864447) and
            re.fullmatch("[0-9a-f]{40}", commit["sha"])):
        raise ValueError("Catalog entry lacks a verified GitHub Actions commit")
    entry = gh(f"/contents/{key}?ref={commit['sha']}")
    blob = base64.b64decode(entry["content"])
    if len(blob) > 4096 or hashlib.sha1(b"blob " + str(len(blob)).encode() + b"\0" + blob).hexdigest() != entry["sha"]:
        raise ValueError("Invalid catalog blob")
    record = json.loads(blob)
    if type(record.get("run")) is not int:
        raise ValueError("Invalid workflow reference")
    return validate(record, expected, gh(f"/actions/runs/{record['run']}"))


def save(path, record):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as out:
        try:
            json.dump(record, out, sort_keys=True)
            out.flush()
            os.fsync(out.fileno())
        except BaseException:
            os.unlink(out.name)
            raise
    os.replace(out.name, path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["match", "record"])
    parser.add_argument("--app", type=Path, default=Path("/Applications/Dia.app"))
    parser.add_argument("--cache", type=Path)
    args = parser.parse_args()
    info = installed(args.app)
    if args.command == "record":
        record = {**info, "schema": SCHEMA, "mode": "core", "source": os.environ["GITHUB_SHA"],
                  "run": int(os.environ["GITHUB_RUN_ID"]),
                  "automatic": "apple-language" if os.environ.get("DIA_NATIVE_LANGUAGE_PASSED") == "1" else None}
        key = identifier(info["version"], info["build"], info["macos"], info["engine"])
        save(Path(os.environ["RUNNER_TEMP"]) / "dia-catalog" / key, record)
    else:
        record = verified(info)
        if args.cache:
            save(args.cache, record)
    print(json.dumps(record, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        sys.exit(f"No installation authorized: {error}")
