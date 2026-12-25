"""One-use QA-only native static geometry guard; two exact terminal receipts."""
import argparse
import json
import os
import re
from pathlib import Path
import subprocess
import sys
import urllib.request

BASE = '9f895127f49740230f8f16594e34a7704d2ca905'
BASE_TREE = 'dc0622db451ab41c7d38498dbf19466c738b5145'
CANDIDATE = '6c8a3955f016bed8d8416beae00d3f7e71fca1de'
TREE = '80f76c3eb5703713f121db9aebd0fba46119fe7a'
REPO = 'ankitraj6767/Eduverse'
ORIGIN = 'https://github.com/' + REPO
WORKFLOW = '.github/workflows/offline-sqlcipher-mobile-geometry.yml'
MANIFEST = '.github/qa/offline-sqlcipher-mobile-geometry.json'
CONTROL_PATHS = [WORKFLOW, "scripts/qa/offline_sqlcipher_mobile_geometry.py"]
PINS = {"qa/offline_sqlcipher_mobile_geometry/README.md":"a6b7338b9284b814b9dba7921cf5145390cecaf3","qa/offline_sqlcipher_mobile_geometry/verify_geometry.py":"5480f996b06919001407f6b0b133c55c3b43a57e","qa/offline_sqlcipher_mobile_geometry/test_geometry.py":"a82e37ec91e3d78f02ddbfec42cda97f84c56774"}
PRODUCT = {"apps/mobile/pubspec.yaml":"abae1c342e05c9e14c8f65eaa7736f1086dbcf39","apps/mobile/pubspec.lock":"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57","apps/mobile/android/app/build.gradle.kts":"128f5bc537fd08c9d3c437ff01e6dbe03685e364","apps/mobile/android/settings.gradle.kts":"989ac5e463b472d59780570a3616e969e3a728f0","apps/mobile/android/gradle/wrapper/gradle-wrapper.properties":"d094e3c4a0e99950c0fd1b2ec484c9600ef78e87","apps/mobile/ios/Runner.xcodeproj/project.pbxproj":"48d5c0bf7c285b2ae8399113296311743644d8ba"}
PRIOR_TARGET = {"run":51779708026,"job":160076055451,"workflow":467978778,"head":"dfbbcc06fb688ab92dddbcd771ea22c065f6f177","steps":[[1,"Set up job"],[2,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[3,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[4,"Verify one-use trigger, exact selected QA source and unchanged product pins"],[5,"Verify four public target artifacts and prepare disposable input copy only"],[9,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[10,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[11,"Complete job"]],"candidate":"d453ded91f30bdbff2875c3269388f317eeafbda","tree":"446d7feb7d75c4773f4ba094b37735f72356d3c6","actual":"69a655f4144a5b4688ac829c0776dcbba3cd3ddf","pins":{"qa/offline_sqlcipher_mobile_preflight/README.md":"6b79585de50c96b29b612111b87d123330dad589","qa/offline_sqlcipher_mobile_preflight/verify_target_artifacts.py":"2cc10c57282478beef2412424f5f1dc79a2b7ebe",".github/workflows/offline-sqlcipher-mobile-preflight.yml":"286ef0d46534f87f83584bd38129a6b1a197bee2","scripts/qa/offline_sqlcipher_mobile_preflight.py":"b110033ce1483440c1633a7fb396518f8715f50d",".github/qa/offline-sqlcipher-mobile-preflight.json":"7554cb2f9c5ee63d133850909e157e73fb2268d4"},"jobName":"target-provenance-only","workflowPath":".github/workflows/offline-sqlcipher-mobile-preflight.yml","manifestPath":".github/qa/offline-sqlcipher-mobile-preflight.json"}
PRIOR_ARCHIVE = {"run":51818853537,"job":160200827869,"workflow":468258648,"head":"92cea91926511f7c27593046c1a7979c4094f61d","steps":[[1,"Set up job"],[2,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[3,"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[4,"Verify exact one-use guard and required terminal dependency lock receipt"],[5,"Authenticate public archives and inspect bounded metadata only"],[9,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[10,"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803"],[11,"Complete job"]],"candidate":"404a72c3dc7a53bb3b68b5758f8df6ae94dbd792","tree":"cad69ee5d03380bf0a267c8579f6473e0e66031e","actual":"2179c8235349dbb1743bb08a606d0462d672d53e","pins":{"qa/offline_sqlcipher_mobile_graph/resolved.qa.lock":"0ef8edf4207bb171d3fc4755ea6e0d8b5a1cfe9b","qa/offline_sqlcipher_mobile_graph/README.md":"9d6c50290bf4b5e0eac63916fbb68fcf1c32f324","qa/offline_sqlcipher_mobile_graph/verify_archives.py":"b37dde3818174a76a0fada778bcca4318d45b169","qa/offline_sqlcipher_mobile_graph/test_verify_archives.py":"657df08f44da83f72ed4b99a64e192b8757e8576",".github/workflows/offline-sqlcipher-mobile-archive-metadata-v5.yml":"252c5c22c12fda53f89dedcf2f1adcf759fdfd28","scripts/qa/offline_sqlcipher_mobile_archive_metadata_v5.py":"37d6d6bcd751ac45e02c207d772878437f62a88a",".github/qa/offline-sqlcipher-mobile-archive-metadata-v5.json":"aa6f174d49885752408dd4bada64ed47f5fe41a9"},"jobName":"public-archive-metadata-v5-only","workflowPath":".github/workflows/offline-sqlcipher-mobile-archive-metadata-v5.yml","manifestPath":".github/qa/offline-sqlcipher-mobile-archive-metadata-v5.json"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"9f895127f49740230f8f16594e34a7704d2ca905\",\"baseTree\":\"dc0622db451ab41c7d38498dbf19466c738b5145\",\"candidate\":\"6c8a3955f016bed8d8416beae00d3f7e71fca1de\",\"tree\":\"80f76c3eb5703713f121db9aebd0fba46119fe7a\",\"paths\":[\"qa/offline_sqlcipher_mobile_geometry/README.md\",\"qa/offline_sqlcipher_mobile_geometry/test_geometry.py\",\"qa/offline_sqlcipher_mobile_geometry/verify_geometry.py\"],\"productPins\":{\"apps/mobile/pubspec.yaml\":\"abae1c342e05c9e14c8f65eaa7736f1086dbcf39\",\"apps/mobile/pubspec.lock\":\"f6cd183a6eadddb1a0dcaca9ea8ae6f9ad8c4d57\",\"apps/mobile/android/app/build.gradle.kts\":\"128f5bc537fd08c9d3c437ff01e6dbe03685e364\",\"apps/mobile/android/settings.gradle.kts\":\"989ac5e463b472d59780570a3616e969e3a728f0\",\"apps/mobile/android/gradle/wrapper/gradle-wrapper.properties\":\"d094e3c4a0e99950c0fd1b2ec484c9600ef78e87\",\"apps/mobile/ios/Runner.xcodeproj/project.pbxproj\":\"48d5c0bf7c285b2ae8399113296311743644d8ba\"},\"priorTargetQualification\":{\"run\":51779708026,\"job\":160076055451,\"workflow\":467978778,\"head\":\"dfbbcc06fb688ab92dddbcd771ea22c065f6f177\",\"steps\":[[1,\"Set up job\"],[2,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[3,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[4,\"Verify one-use trigger, exact selected QA source and unchanged product pins\"],[5,\"Verify four public target artifacts and prepare disposable input copy only\"],[9,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[10,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[11,\"Complete job\"]],\"candidate\":\"d453ded91f30bdbff2875c3269388f317eeafbda\",\"tree\":\"446d7feb7d75c4773f4ba094b37735f72356d3c6\",\"actual\":\"69a655f4144a5b4688ac829c0776dcbba3cd3ddf\",\"pins\":{\"qa/offline_sqlcipher_mobile_preflight/README.md\":\"6b79585de50c96b29b612111b87d123330dad589\",\"qa/offline_sqlcipher_mobile_preflight/verify_target_artifacts.py\":\"2cc10c57282478beef2412424f5f1dc79a2b7ebe\",\".github/workflows/offline-sqlcipher-mobile-preflight.yml\":\"286ef0d46534f87f83584bd38129a6b1a197bee2\",\"scripts/qa/offline_sqlcipher_mobile_preflight.py\":\"b110033ce1483440c1633a7fb396518f8715f50d\",\".github/qa/offline-sqlcipher-mobile-preflight.json\":\"7554cb2f9c5ee63d133850909e157e73fb2268d4\"},\"jobName\":\"target-provenance-only\",\"workflowPath\":\".github/workflows/offline-sqlcipher-mobile-preflight.yml\",\"manifestPath\":\".github/qa/offline-sqlcipher-mobile-preflight.json\"},\"priorArchiveQualification\":{\"run\":51818853537,\"job\":160200827869,\"workflow\":468258648,\"head\":\"92cea91926511f7c27593046c1a7979c4094f61d\",\"steps\":[[1,\"Set up job\"],[2,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[3,\"Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[4,\"Verify exact one-use guard and required terminal dependency lock receipt\"],[5,\"Authenticate public archives and inspect bounded metadata only\"],[9,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[10,\"Post Run actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\"],[11,\"Complete job\"]],\"candidate\":\"404a72c3dc7a53bb3b68b5758f8df6ae94dbd792\",\"tree\":\"cad69ee5d03380bf0a267c8579f6473e0e66031e\",\"actual\":\"2179c8235349dbb1743bb08a606d0462d672d53e\",\"pins\":{\"qa/offline_sqlcipher_mobile_graph/resolved.qa.lock\":\"0ef8edf4207bb171d3fc4755ea6e0d8b5a1cfe9b\",\"qa/offline_sqlcipher_mobile_graph/README.md\":\"9d6c50290bf4b5e0eac63916fbb68fcf1c32f324\",\"qa/offline_sqlcipher_mobile_graph/verify_archives.py\":\"b37dde3818174a76a0fada778bcca4318d45b169\",\"qa/offline_sqlcipher_mobile_graph/test_verify_archives.py\":\"657df08f44da83f72ed4b99a64e192b8757e8576\",\".github/workflows/offline-sqlcipher-mobile-archive-metadata-v5.yml\":\"252c5c22c12fda53f89dedcf2f1adcf759fdfd28\",\"scripts/qa/offline_sqlcipher_mobile_archive_metadata_v5.py\":\"37d6d6bcd751ac45e02c207d772878437f62a88a\",\".github/qa/offline-sqlcipher-mobile-archive-metadata-v5.json\":\"aa6f174d49885752408dd4bada64ed47f5fe41a9\"},\"jobName\":\"public-archive-metadata-v5-only\",\"workflowPath\":\".github/workflows/offline-sqlcipher-mobile-archive-metadata-v5.yml\",\"manifestPath\":\".github/qa/offline-sqlcipher-mobile-archive-metadata-v5.json\"},\"archiveMetadataSha256\":\"1e767d0ab71e76a297dffcd18f63f94f428f7e18d702cfaeda6de6d42181d800\",\"scope\":\"static mobile SQLCipher native load geometry only; no native execution, package/toolchain invocation, product, graph, legal, packaging or device claim; fixed GitHub release URLs may require one HTTPS 302 to exact release-assets.githubusercontent.com, no further redirects, secrets or proxy\"}\n".encode("ascii")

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


def verify_receipt(control, source, head, receipt, token):
    require(set(receipt) == {"run","job","workflow","head","steps","candidate",
                             "tree","actual","pins","jobName","workflowPath","manifestPath"})
    require(all(type(receipt[k]) is int and receipt[k] > 0 for k in ("run","job","workflow")))
    for key in ("head","candidate","tree","actual"):
        require(re.fullmatch(r"[0-9a-f]{40}", receipt[key]) is not None)
    # Exact historical actual source and control pins must still be present
    # at the frozen base, trigger checkout and independently selected source.
    require(revision(control, receipt["actual"]) == receipt["actual"])
    require(revision(control, receipt["head"]) == receipt["head"])
    require(git(control,"merge-base",BASE,receipt["actual"]).strip().decode("ascii") == receipt["actual"])
    require(git(control,"merge-base",receipt["actual"],receipt["head"]).strip().decode("ascii") == receipt["head"])
    for path,pin in receipt["pins"].items():
        require(re.fullmatch(r"[0-9a-f]{40}", pin) is not None)
        exact_blob(control,receipt["actual"],path,pin)
        exact_blob(control,BASE,path,pin)
        exact_blob(control,head,path,pin,worktree=True)
        exact_blob(source,CANDIDATE,path,pin,worktree=True)
        if path.startswith((".github/","scripts/")):
            exact_blob(control,receipt["head"],path,pin)
    old = json.loads(git(control,"show",f"{BASE}:{receipt['manifestPath']}"),object_pairs_hook=unique_object)
    require(old["candidate"] == receipt["candidate"] and old["tree"] == receipt["tree"])
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    run_id = receipt["run"]
    run = api_read(opener,token,f"/actions/runs/{run_id}/attempts/1")
    require(run["id"] == run_id and run["run_attempt"] == 1
            and run["workflow_id"] == receipt["workflow"]
            and run["event"] == "push" and run["head_branch"] == "main"
            and run["head_sha"] == receipt["head"] and run["path"] == receipt["workflowPath"]
            and run["repository"]["full_name"] == REPO and run["head_repository"]["full_name"] == REPO
            and run["status"] == "completed" and run["conclusion"] == "success")
    jobs = api_read(opener,token,f"/actions/runs/{run_id}/attempts/1/jobs?per_page=100")
    require(jobs["total_count"] == 1 and len(jobs["jobs"]) == 1)
    job = jobs["jobs"][0]
    require(job["id"] == receipt["job"] and job["run_id"] == run_id and job["run_attempt"] == 1
            and job["head_sha"] == receipt["head"] and job["name"] == receipt["jobName"]
            and job["status"] == "completed" and job["conclusion"] == "success")
    expected = receipt["steps"]
    require(type(expected) is list and len(expected) == 8)
    require(all(type(row) is list and len(row) == 2 and type(row[0]) is int
                and row[0] > 0 and type(row[1]) is str for row in expected))
    require([row[0] for row in expected] == sorted(set(row[0] for row in expected)))
    steps = sorted(job["steps"],key=lambda step:step["number"])
    require([[step["number"],step["name"]] for step in steps] == expected)
    require(all(step["status"] == "completed" and step["conclusion"] == "success" for step in steps))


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
    literals = json.loads(MANIFEST_BYTES,object_pairs_hook=unique_object)
    require(literals["priorTargetQualification"] == PRIOR_TARGET
            and literals["priorArchiveQualification"] == PRIOR_ARCHIVE
            and literals["archiveMetadataSha256"] == "1e767d0ab71e76a297dffcd18f63f94f428f7e18d702cfaeda6de6d42181d800")
    token = sys.stdin.buffer.read(513)
    require(1 <= len(token) <= 512 and re.fullmatch(rb"[A-Za-z0-9_.-]+",token))
    token = token.decode("ascii")
    verify_receipt(control,source,head,PRIOR_TARGET,token)
    print("PRIOR_MOBILE_TARGET_RECEIPT VERIFIED")
    verify_receipt(control,source,head,PRIOR_ARCHIVE,token)
    print("PRIOR_MOBILE_ARCHIVE_RECEIPT VERIFIED")
    del token
    print("NATIVE_GEOMETRY_FROZEN_SOURCE_AND_PRODUCT_INPUTS VERIFIED")


if __name__ == "__main__":
    try:
        parser = argparse.ArgumentParser()
        parser.add_argument("--control",required=True,type=Path)
        parser.add_argument("--candidate",required=True,type=Path)
        args = parser.parse_args()
        verify(args.control,args.candidate)
    except Exception:
        sys.exit("Native static geometry guard refused; no qualification claim.")
