"""One-use QA archive metadata guard; requires exact terminal lock receipt."""
import argparse
import json
import os
import re
from pathlib import Path
import subprocess
import sys
import urllib.request

BASE = '52bf2898d69a2f2b31bda2d3e179f12d6669c0b3'
BASE_TREE = '77fe70b60fc780f837866a4edc66874c4a8b49dd'
CANDIDATE = '404a72c3dc7a53bb3b68b5758f8df6ae94dbd792'
TREE = 'cad69ee5d03380bf0a267c8579f6473e0e66031e'
REPO = 'ankitraj6767/Eduverse'
ORIGIN = 'https://github.com/' + REPO
WORKFLOW = '.github/workflows/offline-sqlcipher-mobile-archive-metadata-v5.yml'
MANIFEST = '.github/qa/offline-sqlcipher-mobile-archive-metadata-v5.json'
CONTROL_PATHS = [".github/workflows/offline-sqlcipher-mobile-archive-metadata-v5.yml","scripts/qa/offline_sqlcipher_mobile_archive_metadata_v5.py"]
PINS = {"qa/offline_sqlcipher_mobile_graph/resolved.qa.lock":"0ef8edf4207bb171d3fc4755ea6e0d8b5a1cfe9b","qa/offline_sqlcipher_mobile_graph/README.md":"9d6c50290bf4b5e0eac63916fbb68fcf1c32f324","qa/offline_sqlcipher_mobile_graph/verify_archives.py":"b37dde3818174a76a0fada778bcca4318d45b169","qa/offline_sqlcipher_mobile_graph/test_verify_archives.py":"657df08f44da83f72ed4b99a64e192b8757e8576"}
PRODUCT = {"apps/mobile/pubspec.yaml":"abae1c342e05c9e14c8f65eaa7736f1086dbcf39","apps/mobile/pubspec.lock":"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57","qa/offline_sqlcipher_host_probe/pubspec.lock":"516d116b860df35253d0951fa3937765a3533af5"}
HISTORICAL = {"run":51800381538,"job":160141972300,"head":"2213a4c1886e7f94392fa5f0790c0f4f0e7376bd","pins":{".github/workflows/offline-sqlcipher-mobile-archive-metadata.yml":"60c797c0c49dd84f8be088afbf35ac56fc0062ce","scripts/qa/offline_sqlcipher_mobile_archive_metadata.py":"c6e7598ea8fea2ffde8462b23357be0f6c46ff5b",".github/qa/offline-sqlcipher-mobile-archive-metadata.json":"79563512056a81dd775f4e14a251ed7d02e6b643"},"result":"metadata refusal at fixed index 1; scratch cleanup success; no qualification"}
HISTORICAL_V2 = {"run":51810201748,"job":160173194754,"head":"3ee9a4a52922330030782a37570ae272e9888e41","pins":{".github/workflows/offline-sqlcipher-mobile-archive-metadata-v2.yml":"992578e024c15656bf850077c22029c272f0e7ba","scripts/qa/offline_sqlcipher_mobile_archive_metadata_v2.py":"5327f6958587465e963d2afb70eeb4322a7d18a2",".github/qa/offline-sqlcipher-mobile-archive-metadata-v2.json":"5dbec38741ab2d2ac2d7dd8d5170fe57565e6c55"},"result":"metadata refusal at fixed index 1 TAR_MAGIC; scratch cleanup success; no qualification"}
HISTORICAL_V3 = {"run":51811941656,"job":160178747792,"head":"1a99e765478c15c9940e9d1c461dc7ab286dc5e0","pins":{".github/workflows/offline-sqlcipher-mobile-archive-metadata-v3.yml":"05b706a8750eb3a37ba90c9fec15941f039246c4","scripts/qa/offline_sqlcipher_mobile_archive_metadata_v3.py":"ffea1da79f842a88b00b1da6d9137d093e5d12d1",".github/qa/offline-sqlcipher-mobile-archive-metadata-v3.json":"62bead8ab78ed0fb977fa049daa913735dbf4b21"},"result":"metadata refusal at fixed index 1 TAR_MAGIC; scratch cleanup success; no qualification"}
HISTORICAL_V4 = {"run":51815157330,"job":160189020277,"head":"eff589ca24595b3b3a49300d15aa987bbb9b5ce0","pins":{".github/workflows/offline-sqlcipher-mobile-archive-metadata-v4.yml":"0e41d453e30f148b8e935dd8564149dbca541049","scripts/qa/offline_sqlcipher_mobile_archive_metadata_v4.py":"24cdb7859b329d98a323c6730e612021dc0464b5",".github/qa/offline-sqlcipher-mobile-archive-metadata-v4.json":"b1f181c2eda8a968fa3d176198485bd9a4f10a04"},"result":"metadata refusal at fixed index 13 TAR_TYPE; scratch cleanup success; no qualification"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"52bf2898d69a2f2b31bda2d3e179f12d6669c0b3\",\"baseTree\":\"77fe70b60fc780f837866a4edc66874c4a8b49dd\",\"candidate\":\"404a72c3dc7a53bb3b68b5758f8df6ae94dbd792\",\"tree\":\"cad69ee5d03380bf0a267c8579f6473e0e66031e\",\"paths\":[\"qa/offline_sqlcipher_mobile_graph/README.md\",\"qa/offline_sqlcipher_mobile_graph/resolved.qa.lock\",\"qa/offline_sqlcipher_mobile_graph/test_verify_archives.py\",\"qa/offline_sqlcipher_mobile_graph/verify_archives.py\"],\"productPins\":{\"apps/mobile/pubspec.yaml\":\"abae1c342e05c9e14c8f65eaa7736f1086dbcf39\",\"apps/mobile/pubspec.lock\":\"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57\",\"qa/offline_sqlcipher_host_probe/pubspec.lock\":\"516d116b860df35253d0951fa3937765a3533af5\"},\"lockSha256\":\"08dec7102ad2ea4ea9a8f7f6d08080ae4ce7f212d93f8d01d1939034033f219b\",\"priorLockQualification\":{\"run\":51786695990,\"job\":160098362513,\"workflow\":468030394,\"head\":\"ff46abe61afcf7aa48653d0ac93b022dbd80bcdd\",\"steps\":[[1,\"Set up job\"],[2,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[3,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[4,\"Verify exact one-use guard and required terminal target provenance receipt\"],[5,\"Resolve and replay disposable dependency inputs only\"],[9,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[10,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[11,\"Complete job\"]],\"candidate\":\"4011286ba726fc323850af43815f64328ad9d576\",\"tree\":\"5ca4e31d3a5208fac66a9cc3c4d91fe782119a13\",\"actual\":\"8ec33123e44bf93ce0da7f8f832065350a0113ee\",\"pins\":{\"qa/offline_sqlcipher_mobile_resolution/README.md\":\"d05e591674714494ead5b0fb1ea857f134b0f7ce\",\"qa/offline_sqlcipher_mobile_resolution/verify_lock.py\":\"c41f12ab538b29d229fb39973c666a8f6c2760a1\",\".github/workflows/offline-sqlcipher-mobile-resolution.yml\":\"b57162c108891055bff9a754f9b2f2a459298d10\",\"scripts/qa/offline_sqlcipher_mobile_resolution.py\":\"b7da5f37ee18bcc464e853b79da744162a3f1f68\",\".github/qa/offline-sqlcipher-mobile-resolution.json\":\"a9cb071865f69589e39ad442486d90507235a781\"}},\"scope\":\"public archive metadata with exact observed narrow longname and identity-comment compatibility; no graph invocation or package execution\",\"historicalArchiveRefusal\":{\"run\":51800381538,\"job\":160141972300,\"head\":\"2213a4c1886e7f94392fa5f0790c0f4f0e7376bd\",\"pins\":{\".github/workflows/offline-sqlcipher-mobile-archive-metadata.yml\":\"60c797c0c49dd84f8be088afbf35ac56fc0062ce\",\"scripts/qa/offline_sqlcipher_mobile_archive_metadata.py\":\"c6e7598ea8fea2ffde8462b23357be0f6c46ff5b\",\".github/qa/offline-sqlcipher-mobile-archive-metadata.json\":\"79563512056a81dd775f4e14a251ed7d02e6b643\"},\"result\":\"metadata refusal at fixed index 1; scratch cleanup success; no qualification\"},\"historicalArchiveRefusalV2\":{\"run\":51810201748,\"job\":160173194754,\"head\":\"3ee9a4a52922330030782a37570ae272e9888e41\",\"pins\":{\".github/workflows/offline-sqlcipher-mobile-archive-metadata-v2.yml\":\"992578e024c15656bf850077c22029c272f0e7ba\",\"scripts/qa/offline_sqlcipher_mobile_archive_metadata_v2.py\":\"5327f6958587465e963d2afb70eeb4322a7d18a2\",\".github/qa/offline-sqlcipher-mobile-archive-metadata-v2.json\":\"5dbec38741ab2d2ac2d7dd8d5170fe57565e6c55\"},\"result\":\"metadata refusal at fixed index 1 TAR_MAGIC; scratch cleanup success; no qualification\"},\"historicalArchiveRefusalV3\":{\"run\":51811941656,\"job\":160178747792,\"head\":\"1a99e765478c15c9940e9d1c461dc7ab286dc5e0\",\"pins\":{\".github/workflows/offline-sqlcipher-mobile-archive-metadata-v3.yml\":\"05b706a8750eb3a37ba90c9fec15941f039246c4\",\"scripts/qa/offline_sqlcipher_mobile_archive_metadata_v3.py\":\"ffea1da79f842a88b00b1da6d9137d093e5d12d1\",\".github/qa/offline-sqlcipher-mobile-archive-metadata-v3.json\":\"62bead8ab78ed0fb977fa049daa913735dbf4b21\"},\"result\":\"metadata refusal at fixed index 1 TAR_MAGIC; scratch cleanup success; no qualification\"},\"historicalArchiveRefusalV4\":{\"run\":51815157330,\"job\":160189020277,\"head\":\"eff589ca24595b3b3a49300d15aa987bbb9b5ce0\",\"pins\":{\".github/workflows/offline-sqlcipher-mobile-archive-metadata-v4.yml\":\"0e41d453e30f148b8e935dd8564149dbca541049\",\"scripts/qa/offline_sqlcipher_mobile_archive_metadata_v4.py\":\"24cdb7859b329d98a323c6730e612021dc0464b5\",\".github/qa/offline-sqlcipher-mobile-archive-metadata-v4.json\":\"b1f181c2eda8a968fa3d176198485bd9a4f10a04\"},\"result\":\"metadata refusal at fixed index 13 TAR_TYPE; scratch cleanup success; no qualification\"}}\n".encode("ascii")


# Exact independently observed terminal dependency lock receipt.
PRIOR_LOCK = {"run":51786695990,"job":160098362513,"workflow":468030394,"head":"ff46abe61afcf7aa48653d0ac93b022dbd80bcdd","steps":[[1,"Set up job"],[2,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[3,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[4,"Verify exact one-use guard and required terminal target provenance receipt"],[5,"Resolve and replay disposable dependency inputs only"],[9,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[10,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[11,"Complete job"]],"candidate":"4011286ba726fc323850af43815f64328ad9d576","tree":"5ca4e31d3a5208fac66a9cc3c4d91fe782119a13","actual":"8ec33123e44bf93ce0da7f8f832065350a0113ee","pins":{"qa/offline_sqlcipher_mobile_resolution/README.md":"d05e591674714494ead5b0fb1ea857f134b0f7ce","qa/offline_sqlcipher_mobile_resolution/verify_lock.py":"c41f12ab538b29d229fb39973c666a8f6c2760a1",".github/workflows/offline-sqlcipher-mobile-resolution.yml":"b57162c108891055bff9a754f9b2f2a459298d10","scripts/qa/offline_sqlcipher_mobile_resolution.py":"b7da5f37ee18bcc464e853b79da744162a3f1f68",".github/qa/offline-sqlcipher-mobile-resolution.json":"a9cb071865f69589e39ad442486d90507235a781"}}


def require(condition):
    if not condition:
        raise ValueError("archive literal guard rejected")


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
    require(len(parts) % 2 == 0 and 1 <= len(parts) // 2 <= 4)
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
                 "User-Agent": "eduverse-archive-lock-prerequisite"})
    with opener.open(request, timeout=20) as response:
        require(response.status == 200 and response.geturl() == request.full_url)
        require(response.headers.get_content_type() == "application/json")
        data = response.read(1024 * 1024 + 1)
    require(0 < len(data) <= 1024 * 1024)
    return json.loads(data.decode("utf-8"), object_pairs_hook=unique_object)


def verify_prior_lock(control, source, head):
    # Refuse if the exact prior lock qualification is missing.
    require(PRIOR_LOCK is not None)
    receipt = PRIOR_LOCK
    require(json.loads(MANIFEST_BYTES)["priorLockQualification"] == receipt)
    require(set(receipt) == {"run", "job", "workflow", "head", "steps",
                            "candidate", "tree", "actual", "pins"})
    require(all(type(receipt[key]) is int and receipt[key] > 0
                for key in ("run", "job", "workflow")))
    for key in ("head", "candidate", "tree", "actual"):
        require(re.fullmatch(r"[0-9a-f]{40}", receipt[key]) is not None)
    required_paths = {
        ".github/workflows/offline-sqlcipher-mobile-resolution.yml",
        "scripts/qa/offline_sqlcipher_mobile_resolution.py",
        ".github/qa/offline-sqlcipher-mobile-resolution.json",
        "qa/offline_sqlcipher_mobile_resolution/README.md",
        "qa/offline_sqlcipher_mobile_resolution/verify_lock.py",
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
    manifest = ".github/qa/offline-sqlcipher-mobile-resolution.json"
    prior = json.loads(git(control, "show", f"{BASE}:{manifest}"),
                       object_pairs_hook=unique_object)
    require(prior["candidate"] == receipt["candidate"] and prior["tree"] == receipt["tree"])
    require(revision(control, receipt["head"]) == receipt["head"])
    for path, pin in receipt["pins"].items():
        if path.startswith((".github/", "scripts/")):
            exact_blob(control, receipt["head"], path, pin)
    require(json.loads(MANIFEST_BYTES)["lockSha256"] == "08dec7102ad2ea4ea9a8f7f6d08080ae4ce7f212d93f8d01d1939034033f219b")
    require(git(control, "merge-base", receipt["actual"], receipt["head"]).strip().decode("ascii") == receipt["head"])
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
            and run["path"] == ".github/workflows/offline-sqlcipher-mobile-resolution.yml"
            and run["repository"]["full_name"] == REPO
            and run["head_repository"]["full_name"] == REPO
            and run["status"] == "completed" and run["conclusion"] == "success")
    jobs = api_read(opener, token, f"/actions/runs/{run_id}/attempts/1/jobs?per_page=100")
    require(jobs["total_count"] == 1 and len(jobs["jobs"]) == 1)
    job = jobs["jobs"][0]
    require(job["id"] == receipt["job"] and job["run_id"] == run_id
            and job["run_attempt"] == 1 and job["head_sha"] == receipt["head"]
            and job["name"] == "disposable-lock-resolution-only"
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
    print("PRIOR_MOBILE_LOCK_RESOLUTION_RECEIPT VERIFIED")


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
    require(json.loads(MANIFEST_BYTES)["historicalArchiveRefusal"] == HISTORICAL)
    require(revision(control, HISTORICAL["head"]) == HISTORICAL["head"])
    require(git(control, "merge-base", BASE, HISTORICAL["head"]).strip().decode("ascii") == HISTORICAL["head"])
    for path, pin in HISTORICAL["pins"].items():
        exact_blob(control, HISTORICAL["head"], path, pin)
        exact_blob(control, BASE, path, pin)
        exact_blob(control, head, path, pin, worktree=True)
        exact_blob(source, CANDIDATE, path, pin, worktree=True)
    require(json.loads(MANIFEST_BYTES)["historicalArchiveRefusalV2"] == HISTORICAL_V2)
    require(revision(control, HISTORICAL_V2["head"]) == HISTORICAL_V2["head"])
    require(git(control, "merge-base", BASE, HISTORICAL_V2["head"]).strip().decode("ascii") == HISTORICAL_V2["head"])
    for path, pin in HISTORICAL_V2["pins"].items():
        exact_blob(control, HISTORICAL_V2["head"], path, pin)
        exact_blob(control, BASE, path, pin)
        exact_blob(control, head, path, pin, worktree=True)
        exact_blob(source, CANDIDATE, path, pin, worktree=True)
    require(json.loads(MANIFEST_BYTES)["historicalArchiveRefusalV3"] == HISTORICAL_V3)
    require(revision(control, HISTORICAL_V3["head"]) == HISTORICAL_V3["head"])
    require(git(control, "merge-base", BASE, HISTORICAL_V3["head"]).strip().decode("ascii") == HISTORICAL_V3["head"])
    for path, pin in HISTORICAL_V3["pins"].items():
        exact_blob(control, HISTORICAL_V3["head"], path, pin)
        exact_blob(control, BASE, path, pin)
        exact_blob(control, head, path, pin, worktree=True)
        exact_blob(source, CANDIDATE, path, pin, worktree=True)
    require(json.loads(MANIFEST_BYTES)["historicalArchiveRefusalV4"] == HISTORICAL_V4)
    require(revision(control, HISTORICAL_V4["head"]) == HISTORICAL_V4["head"])
    require(git(control, "merge-base", BASE, HISTORICAL_V4["head"]).strip().decode("ascii") == HISTORICAL_V4["head"])
    for path, pin in HISTORICAL_V4["pins"].items():
        exact_blob(control, HISTORICAL_V4["head"], path, pin)
        exact_blob(control, BASE, path, pin)
        exact_blob(control, head, path, pin, worktree=True)
        exact_blob(source, CANDIDATE, path, pin, worktree=True)
    verify_prior_lock(control, source, head)
    print("ARCHIVE_FROZEN_SOURCE_AND_PRODUCT_INPUTS VERIFIED")


if __name__ == "__main__":
    try:
        parser = argparse.ArgumentParser()
        parser.add_argument("--control", required=True, type=Path)
        parser.add_argument("--candidate", required=True, type=Path)
        args = parser.parse_args()
        verify(args.control, args.candidate)
    except Exception:
        sys.exit("Archive literal guard rejected or provenance receipt unbound; no qualification claim.")
