"""Publish the tested companion alias data from this exact default-branch checkout."""
import base64
import json
import os
from pathlib import Path
import subprocess

REPO = "AYangZi/dia-zh-patch"
BRANCH = "companion-catalog"
FILE = "menu-catalog-v1.json"
REF = "git/ref/heads/" + BRANCH
CONTENTS = "contents/" + FILE


def api(path, method="GET", payload=None, missing=False):
    args = ["gh", "api", "--method", method, f"repos/{REPO}/{path}"]
    if payload is not None:
        args += ["--input", "-"]
    res = subprocess.run(args, input=json.dumps(payload).encode() if payload is not None else None,
                         capture_output=True, check=False)
    if res.returncode:
        if missing and res.stderr.rstrip().endswith(b"(HTTP 404)"):
            return None
        raise RuntimeError(f"GitHub API request failed: {method} {path}")
    return json.loads(res.stdout)


def trusted(commit):
    verified = commit["commit"]["verification"]
    return (verified["verified"] is True and verified["reason"] == "valid"
            and (commit.get("author") or {}).get("id") == 41898282
            and (commit.get("committer") or {}).get("id") in (41898282, 19864447))


def latest():
    commits = api(f"commits?sha={BRANCH}&path={FILE}&per_page=1")
    if not commits or not trusted(commits[0]):
        raise RuntimeError("Catalog commit was not signed by GitHub Actions")
    return commits[0]["sha"]


def main():
    if (os.environ.get("GITHUB_REPOSITORY") != REPO or os.environ.get("GITHUB_REF") != "refs/heads/main"
            or os.environ.get("GITHUB_EVENT_NAME") not in ("schedule", "workflow_dispatch")):
        raise RuntimeError("Only scheduled or manually dispatched main workflows may publish")
    source = os.environ["GITHUB_SHA"]
    if subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != source:
        raise RuntimeError("Wrong tested source")
    desired = subprocess.check_output(["git", "show", f"{source}:companion/{FILE}"])
    revision = json.loads(desired)["revision"]
    if not 1 <= len(desired) <= 16384 or type(revision) is not int or not 1 <= revision <= 1_000_000_000:
        raise ValueError("Invalid catalog file")
    ref = api(REF, missing=True)
    if ref is None:
        ref = api("git/refs", "POST", {"ref": f"refs/heads/{BRANCH}", "sha": source})
    head = ref["object"]["sha"]
    old = api(f"{CONTENTS}?ref={head}", missing=True)
    if old is not None:
        commit = latest()
        checked = api(f"{CONTENTS}?ref={commit}")
        if checked["sha"] != old["sha"]:
            raise RuntimeError("Catalog moved during verification")
        old_data = base64.b64decode(checked["content"])
        if old_data == desired:
            print(f"Catalog revision {revision} already published")
            return
        if revision <= json.loads(old_data)["revision"]:
            raise ValueError("Bump the catalog revision when editing alias data")
    mutation = """
      mutation ($input: CreateCommitOnBranchInput!) {
        createCommitOnBranch(input: $input) { commit { oid } }
      }
    """
    variables = {"input": {"branch": {"repositoryNameWithOwner": REPO, "branchName": BRANCH},
                           "expectedHeadOid": head,
                           "message": {"headline": f"Publish verified Dia menu catalog revision {revision}"},
                           "fileChanges": {"additions": [{"path": FILE, "contents": base64.b64encode(desired).decode()}]}}}
    out = subprocess.check_output(["gh", "api", "graphql", "--input", "-"],
                                  input=json.dumps({"query": mutation, "variables": variables}).encode())
    oid = json.loads(out)["data"]["createCommitOnBranch"]["commit"]["oid"]
    if latest() != oid:
        raise RuntimeError("Published catalog is not the latest verified entry")
    print(f"Published catalog revision {revision}")


if __name__ == "__main__":
    main()
