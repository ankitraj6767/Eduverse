"""One-use QA-only mobile dependency lock guard; requires exact successful prior target receipt."""
import argparse
import json
import os
import re
from pathlib import Path
import subprocess
import sys
import urllib.request

BASE = '56743e89c1b78c203823d4b81c53f51f78ced2d8'
BASE_TREE = 'b3b3bc319d8c1ba448c00b2ef49d980733502832'
CANDIDATE = '4011286ba726fc323850af43815f64328ad9d576'
TREE = '5ca4e31d3a5208fac66a9cc3c4d91fe782119a13'
REPO = 'ankitraj6767/Eduverse'
ORIGIN = 'https://github.com/' + REPO
WORKFLOW = '.github/workflows/offline-sqlcipher-mobile-resolution.yml'
MANIFEST = '.github/qa/offline-sqlcipher-mobile-resolution.json'
CONTROL_PATHS = [".github/workflows/offline-sqlcipher-mobile-resolution.yml","scripts/qa/offline_sqlcipher_mobile_resolution.py"]
PINS = {"qa/offline_sqlcipher_mobile_resolution/README.md":"d05e591674714494ead5b0fb1ea857f134b0f7ce","qa/offline_sqlcipher_mobile_resolution/verify_lock.py":"c41f12ab538b29d229fb39973c666a8f6c2760a1"}
PRODUCT = {"apps/mobile/pubspec.yaml":"abae1c342e05c9e14c8f65eaa7736f1086dbcf39","apps/mobile/pubspec.lock":"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57","qa/offline_sqlcipher_host_probe/pubspec.lock":"516d116b860df35253d0951fa3937765a3533af5"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"56743e89c1b78c203823d4b81c53f51f78ced2d8\",\"baseTree\":\"b3b3bc319d8c1ba448c00b2ef49d980733502832\",\"candidate\":\"4011286ba726fc323850af43815f64328ad9d576\",\"tree\":\"5ca4e31d3a5208fac66a9cc3c4d91fe782119a13\",\"paths\":[\"qa/offline_sqlcipher_mobile_resolution/README.md\",\"qa/offline_sqlcipher_mobile_resolution/verify_lock.py\"],\"productPins\":{\"apps/mobile/pubspec.yaml\":\"abae1c342e05c9e14c8f65eaa7736f1086dbcf39\",\"apps/mobile/pubspec.lock\":\"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57\",\"qa/offline_sqlcipher_host_probe/pubspec.lock\":\"516d116b860df35253d0951fa3937765a3533af5\"},\"flutterArchiveSha256\":\"4ad17fc8462fbcef2ba19ff4a78c0a16b7147fde1add8578e267ea62cdb92678\",\"priorTargetQualification\":{\"run\":51779708026,\"job\":160076055451,\"workflow\":467978778,\"head\":\"dfbbcc06fb688ab92dddbcd771ea22c065f6f177\",\"steps\":[[1,\"Set up job\"],[2,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[3,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[4,\"Verify one-use trigger, exact selected QA source and unchanged product pins\"],[5,\"Verify four public target artifacts and prepare disposable input copy only\"],[9,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[10,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[11,\"Complete job\"]],\"candidate\":\"d453ded91f30bdbff2875c3269388f317eeafbda\",\"tree\":\"446d7feb7d75c4773f4ba094b37735f72356d3c6\",\"actual\":\"69a655f4144a5b4688ac829c0776dcbba3cd3ddf\",\"pins\":{\"qa/offline_sqlcipher_mobile_preflight/README.md\":\"6b79585de50c96b29b612111b87d123330dad589\",\"qa/offline_sqlcipher_mobile_preflight/verify_target_artifacts.py\":\"2cc10c57282478beef2412424f5f1dc79a2b7ebe\",\".github/workflows/offline-sqlcipher-mobile-preflight.yml\":\"286ef0d46534f87f83584bd38129a6b1a197bee2\",\"scripts/qa/offline_sqlcipher_mobile_preflight.py\":\"b110033ce1483440c1633a7fb396518f8715f50d\",\".github/qa/offline-sqlcipher-mobile-preflight.json\":\"7554cb2f9c5ee63d133850909e157e73fb2268d4\"}},\"scope\":\"disposable dependency resolution only; no target execution or build\"}\n".encode("ascii")


# Exact independently observed terminal target provenance receipt.
PRIOR_TARGET = {"run":51779708026,"job":160076055451,"workflow":467978778,"head":"dfbbcc06fb688ab92dddbcd771ea22c065f6f177","steps":[[1,"Set up job"],[2,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[3,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[4,"Verify one-use trigger, exact selected QA source and unchanged product pins"],[5,"Verify four public target artifacts and prepare disposable input copy only"],[9,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[10,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[11,"Complete job"]],"candidate":"d453ded91f30bdbff2875c3269388f317eeafbda","tree":"446d7feb7d75c4773f4ba094b37735f72356d3c6","actual":"69a655f4144a5b4688ac829c0776dcbba3cd3ddf","pins":{"qa/offline_sqlcipher_mobile_preflight/README.md":"6b79585de50c96b29b612111b87d123330dad589","qa/offline_sqlcipher_mobile_preflight/verify_target_artifacts.py":"2cc10c57282478beef2412424f5f1dc79a2b7ebe",".github/workflows/offline-sqlcipher-mobile-preflight.yml":"286ef0d46534f87f83584bd38129a6b1a197bee2","scripts/qa/offline_sqlcipher_mobile_preflight.py":"b110033ce1483440c1633a7fb396518f8715f50d",".github/qa/offline-sqlcipher-mobile-preflight.json":"7554cb2f9c5ee63d133850909e157e73fb2268d4"}}


def require(condition):
    if not condition:
        raise ValueError("resolution literal guard rejected")


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result)
        result[key] = value
    return result


def git(root, *args):
    return subprocess.check_output(
        ["/usr/bin/git", "-C", str(root), "-c", "core.hooksPath=/dev/null", *args],
        stderr=subprocess.DEVNULL,
        env={"PATH": "/usr/bin:/bin", "LANG": "C", "GIT_CONFIG_NOSYSTEM": "1",
             "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_NO_REPLACE_OBJECTS": "1",
             "GIT_TERMINAL_PROMPT": "0"}, timeout=20)


def revision(root, ref):
    value = git(root, "rev-parse", "--verify", ref).decode("ascii").strip()
    require(re.fullmatch(r"[0-9a-f]{40}", value) is not None and value != "0" * 40)
    return value


def additions(root, parent, child):
    raw = git(root, "diff-tree", "--no-commit-id", "--raw", "--no-abbrev", "-r",
              "--no-renames", "-z", parent, child)
    require(0 < len(raw) <= 32768 and raw.endswith(b"\0"))
    parts = raw[:-1].split(b"\0")
    require(len(parts) % 2 == 0 and 1 <= len(parts) // 2 <= 2)
    paths = {}
    for i in range(0, len(parts), 2):
        old, new, before, after, status = parts[i].decode("ascii").split(" ")
        path = parts[i + 1].decode("ascii")
        require(path not in paths and old == ":000000" and new == "100644"
                and before == "0" * 40 and status == "A"
                and re.fullmatch(r"[0-9a-f]{40}", after) and after != "0" * 40)
        paths[path] = after
    return sorted(paths)


def single_parent(root, child, parent):
    require(git(root, "rev-list", "--parents", "-n", "1", child).decode("ascii")
            .strip().split() == [child, parent])


def exact_blob(root, commit, path, pin, worktree=False):
    require(git(root, "ls-tree", commit, "--", path).decode("ascii")
            == f"100644 blob {pin}\t{path}\n")
    if worktree:
        file = root / path
        require(file.is_file() and not file.is_symlink()
                and file.resolve(strict=True) == file)
        require(git(root, "hash-object", "--no-filters", path).decode("ascii").strip() == pin)


def check_root(root):
    require(root.is_absolute() and root.is_dir() and root.resolve(strict=True) == root)
    gitdir = root / ".git"
    require(gitdir.is_dir() and not gitdir.is_symlink() and gitdir.resolve(strict=True) == gitdir)
    require(git(root, "rev-parse", "--show-toplevel").decode().strip() == str(root))
    origin = git(root, "config", "--local", "--get-all", "remote.origin.url").decode().splitlines()
    require(origin in ([ORIGIN], [ORIGIN + ".git"]))
    names = git(root, "config", "--local", "--name-only", "--list").decode().lower().splitlines()
    require(not any(name.startswith(("credential.", "include.", "includeif.", "url.",
                                     "filter.", "extensions."))
                    or name in ("core.sshcommand", "core.worktree", "core.hookspath",
                                "core.alternaterefscommand", "core.alternaterefsprefixes",
                                "remote.origin.pushurl", "http.extraheader")
                    or (name.startswith("http.") and name.endswith(".extraheader"))
                    for name in names))
    require(not git(root, "for-each-ref", "--format=%(refname)", "refs/replace/"))
    for path in ("info/grafts", "objects/info/alternates", "objects/info/http-alternates"):
        require(not os.path.lexists(gitdir / path))
    require(not git(root, "branch", "--show-current").strip())
    require(not git(root, "status", "--porcelain=v1", "--untracked-files=all"))


def verify_context(head):
    require(os.environ.get("GITHUB_ACTIONS") == "true")
    require(os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted")
    require(os.environ.get("RUNNER_OS") == "Linux" and os.environ.get("RUNNER_ARCH") == "X64")
    require(sys.platform == "linux" and os.uname().machine == "x86_64" and os.getuid() != 0)
    require(os.environ.get("GITHUB_WORKFLOW_REF") == REPO + "/" + WORKFLOW + "@refs/heads/main")
    require(os.environ.get("GITHUB_WORKFLOW_SHA") == head)
    require(os.environ.get("GITHUB_SHA") == head)
    require(os.environ.get("GITHUB_RUN_ATTEMPT") == "1")
    require(os.environ.get("GITHUB_EVENT_NAME") == "push")
    require(os.environ.get("GITHUB_REPOSITORY") == REPO)
    require(os.environ.get("GITHUB_REF") == "refs/heads/main")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise ValueError("unexpected redirect")


def api_read(opener, token, suffix):
    request = urllib.request.Request(
        "https://api.github.com/repos/" + REPO + suffix,
        headers={"Authorization": "Bearer " + token,
                 "Accept": "application/vnd.github+json",
                 "X-GitHub-Api-Version": "2022-11-28",
                 "User-Agent": "eduverse-lock-target-prerequisite"})
    with opener.open(request, timeout=20) as response:
        require(response.status == 200 and response.geturl() == request.full_url)
        require(response.headers.get_content_type() == "application/json")
        data = response.read(1024 * 1024 + 1)
    require(0 < len(data) <= 1024 * 1024)
    return json.loads(data.decode("utf-8"), object_pairs_hook=unique_object)


def verify_prior_target(control, source, head):
    # Refuse if the exact prior target qualification is missing.
    require(PRIOR_TARGET is not None)
    receipt = PRIOR_TARGET
    require(json.loads(MANIFEST_BYTES)["priorTargetQualification"] == receipt)
    require(set(receipt) == {"run", "job", "workflow", "head", "steps",
                            "candidate", "tree", "actual", "pins"})
    require(all(type(receipt[key]) is int and receipt[key] > 0
                for key in ("run", "job", "workflow")))
    for key in ("head", "candidate", "tree", "actual"):
        require(re.fullmatch(r"[0-9a-f]{40}", receipt[key]) is not None)
    required_paths = {
        ".github/workflows/offline-sqlcipher-mobile-preflight.yml",
        "scripts/qa/offline_sqlcipher_mobile_preflight.py",
        ".github/qa/offline-sqlcipher-mobile-preflight.json",
        "qa/offline_sqlcipher_mobile_preflight/README.md",
        "qa/offline_sqlcipher_mobile_preflight/verify_target_artifacts.py",
    }
    require(set(receipt["pins"]) == required_paths)
    for path, pin in receipt["pins"].items():
        require(re.fullmatch(r"[0-9a-f]{40}", pin) is not None)
        exact_blob(control, BASE, path, pin)
        exact_blob(control, head, path, pin, worktree=True)
        exact_blob(source, CANDIDATE, path, pin, worktree=True)
    require(revision(control, receipt["actual"]) == receipt["actual"])
    for path, pin in receipt["pins"].items():
        exact_blob(control, receipt["actual"], path, pin)
    require(git(control, "merge-base", BASE, receipt["actual"]).strip().decode("ascii")
            == receipt["actual"])
    manifest = ".github/qa/offline-sqlcipher-mobile-preflight.json"
    prior = json.loads(git(control, "show", f"{BASE}:{manifest}"),
                       object_pairs_hook=unique_object)
    require(prior["candidate"] == receipt["candidate"] and prior["tree"] == receipt["tree"])
    token = sys.stdin.buffer.read(513)
    require(1 <= len(token) <= 512 and re.fullmatch(rb"[A-Za-z0-9_.-]+", token))
    token = token.decode("ascii")
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    run_id = receipt["run"]
    run = api_read(opener, token, f"/actions/runs/{run_id}/attempts/1")
    require(run["id"] == run_id and run["run_attempt"] == 1
            and run["workflow_id"] == receipt["workflow"]
            and run["event"] == "push" and run["head_branch"] == "main"
            and run["head_sha"] == receipt["head"]
            and run["path"] == ".github/workflows/offline-sqlcipher-mobile-preflight.yml"
            and run["repository"]["full_name"] == REPO
            and run["head_repository"]["full_name"] == REPO
            and run["status"] == "completed" and run["conclusion"] == "success")
    jobs = api_read(opener, token, f"/actions/runs/{run_id}/attempts/1/jobs?per_page=100")
    require(jobs["total_count"] == 1 and len(jobs["jobs"]) == 1)
    job = jobs["jobs"][0]
    require(job["id"] == receipt["job"] and job["run_id"] == run_id
            and job["run_attempt"] == 1 and job["head_sha"] == receipt["head"]
            and job["name"] == "target-provenance-only"
            and job["status"] == "completed" and job["conclusion"] == "success")
    expected = receipt["steps"]
    require(type(expected) is list and 1 <= len(expected) <= 16)
    require(all(type(row) is list and len(row) == 2 and type(row[0]) is int
                and row[0] > 0 and type(row[1]) is str for row in expected))
    require([row[0] for row in expected] == sorted(set(row[0] for row in expected)))
    steps = sorted(job["steps"], key=lambda step: step["number"])
    require([[step["number"], step["name"]] for step in steps] == expected)
    require(all(step["status"] == "completed" and step["conclusion"] == "success"
                for step in steps))
    del token
    print("PRIOR_MOBILE_TARGET_PROVENANCE_RECEIPT VERIFIED")


def verify(control, source):
    workspace = Path(os.environ["GITHUB_WORKSPACE"])
    require(control == workspace / "control" and source == workspace / "candidate")
    for root in (control, source):
        check_root(root)
    require(control != source and control not in source.parents and source not in control.parents)
    head = revision(control, "HEAD")
    verify_context(head)
    installed = revision(control, "HEAD^")
    single_parent(control, head, installed)
    single_parent(control, installed, BASE)
    require(revision(control, BASE + "^{tree}") == BASE_TREE)
    require(additions(control, BASE, installed) == CONTROL_PATHS)
    require(additions(control, installed, head) == [MANIFEST])
    require(git(control, "show", f"{head}:{MANIFEST}") == MANIFEST_BYTES)
    require((control / MANIFEST).read_bytes() == MANIFEST_BYTES)
    for path in (*CONTROL_PATHS, MANIFEST):
        pin = revision(control, f"{head}:{path}")
        exact_blob(control, head, path, pin, worktree=True)
    for path in (*PINS, *CONTROL_PATHS, MANIFEST):
        require(not git(control, "ls-tree", BASE, "--", path))
    event_path = Path(os.environ["GITHUB_EVENT_PATH"])
    require(0 < event_path.stat().st_size <= 4 * 1024 * 1024)
    with event_path.open("rb") as stream:
        raw = stream.read(4 * 1024 * 1024 + 1)
    require(0 < len(raw) <= 4 * 1024 * 1024)
    event = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_object)
    require(event["before"] == installed and event["after"] == head)
    require(event["ref"] == "refs/heads/main")
    require(event["repository"]["full_name"] == "ankitraj6767/Eduverse")
    require(all(event[key] is False for key in ("created", "deleted", "forced")))
    require(revision(source, "HEAD") == CANDIDATE)
    require(revision(source, "HEAD^{tree}") == TREE)
    require(revision(source, BASE + "^{tree}") == BASE_TREE)
    single_parent(source, CANDIDATE, BASE)
    require(additions(source, BASE, CANDIDATE) == sorted(PINS))
    for path, pin in PRODUCT.items():
        exact_blob(control, BASE, path, pin)
        exact_blob(control, head, path, pin, worktree=True)
    for path, pin in (PINS | PRODUCT).items():
        exact_blob(source, CANDIDATE, path, pin, worktree=True)
    verify_prior_target(control, source, head)
    print("RESOLUTION_FROZEN_SOURCE_AND_PRODUCT_INPUTS VERIFIED")


if __name__ == "__main__":
    try:
        parser = argparse.ArgumentParser()
        parser.add_argument("--control", required=True, type=Path)
        parser.add_argument("--candidate", required=True, type=Path)
        args = parser.parse_args()
        verify(args.control, args.candidate)
    except Exception:
        sys.exit("Resolution literal guard rejected or provenance receipt unbound; no qualification claim.")
