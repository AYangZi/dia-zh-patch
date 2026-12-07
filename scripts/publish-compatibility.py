"""Publish only data files from a successful, default-branch test matrix."""
import base64
import json
import os
from pathlib import Path
import re
import subprocess

from compatibility import CATALOG, REPO, identifier


def api(method, path, payload=None):
    command = ["gh", "api", "--method", method, f"repos/{REPO}/{path}"]
    if payload is not None:
        command += ["--input", "-"]
    response = subprocess.check_output(command, input=json.dumps(payload).encode() if payload else None)
    return json.loads(response)


def optional(path):
    result = subprocess.run(["gh", "api", "-i", f"repos/{REPO}/{path}"],
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode == 0:
        return True
    if b"HTTP 404" in result.stderr or re.search(rb"HTTP/\S+ 404\b", result.stdout):
        return False
    raise RuntimeError("GitHub repository lookup failed")


def main():
    if (os.environ["GITHUB_REPOSITORY"] != REPO or os.environ["GITHUB_REF"] != "refs/heads/main"
        or os.environ["GITHUB_EVENT_NAME"] not in ("schedule", "workflow_dispatch")):
        raise RuntimeError("Only a successful stable main workflow may publish")
    project = Path(os.environ["RUNNER_TEMP"]) / "accepted"
    files = sorted(project.rglob("*.json"))
    if len(files) != 2:
        raise ValueError("Both Apple Silicon desktop results are required")
    entries = {}
    targets = set()
    for path in files:
        raw = path.read_bytes()
        record = json.loads(raw)
        if (record["mode"] != "core" or record["arch"] != "arm64" or record["schema"] != 1 or
            record["run"] != int(os.environ["GITHUB_RUN_ID"]) or record["source"] != os.environ["GITHUB_SHA"]
            or (record["version"], record["build"]) != (os.environ["DIA_VERSION"], os.environ["DIA_BUILD"])
            or not re.fullmatch("[0-9a-f]{40}", record["cdhash"])):
            raise ValueError("Unexpected runtime result")
        key = identifier(record["version"], record["build"], record["macos"], record["engine"])
        entries[key] = base64.b64encode(raw).decode()
        targets.add(record["macos"])
    if targets != {"15", "26"}:
        raise ValueError("Missing tested macOS release")
    if not optional(f"git/ref/heads/{CATALOG}"):
        api("POST", "git/refs", {"ref": f"refs/heads/{CATALOG}", "sha": os.environ["GITHUB_SHA"]})
    for key, blob in entries.items():
        ref = f"contents/{key}?ref={CATALOG}"
        if optional(ref):
            existing = api("GET", ref)
            previous = json.loads(base64.b64decode(existing["content"]))
            # A completed successful prior acceptance for this exact file remains valid.
            if api("GET", f"actions/runs/{int(previous['run'])}").get("conclusion") == "success":
                continue
        payload = {"branch": CATALOG, "message": "Record verified Dia runtime compatibility", "content": blob}
        if optional(ref):
            payload["sha"] = api("GET", ref)["sha"]
        response = api("PUT", f"contents/{key}", payload)
        if not response["commit"]["verification"]["verified"]:
            raise RuntimeError("GitHub did not sign the catalog commit")
        print("Recorded", key)


if __name__ == "__main__":
    main()
