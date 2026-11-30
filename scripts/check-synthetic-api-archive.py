#!/usr/bin/env python3
"""No-extraction exact IID witness for one local single-image Docker save archive."""
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys
import tarfile

SOURCE = "d27c93390151234ef2c3ffb94d2db6e0a406a4e0"
BUILD_SOURCE = "83b60d03c172d5716ce36a4dabd293ec17a97323"
SHA = re.compile(r"sha256:[0-9a-f]{64}")
MAX_ARCHIVE = 2 << 30
MAX_LAYER = 1 << 30
MAX_DIFF_BYTES = 3 << 30
MAX_JSON = 1 << 20
INDEX_TYPE = {"application/vnd.oci.image.index.v1+json"}
IMAGE_TYPE = {"application/vnd.oci.image.manifest.v1+json", "application/vnd.docker.distribution.manifest.v2+json"}
CONFIG_TYPE = {"application/vnd.oci.image.config.v1+json", "application/vnd.docker.container.image.v1+json"}
PLAIN_LAYER = {"application/vnd.oci.image.layer.v1.tar"}
GZIP_LAYER = {"application/vnd.oci.image.layer.v1.tar+gzip", "application/vnd.docker.image.rootfs.diff.tar.gzip"}


class Failure(ValueError):
    pass


def require(ok, category):
    if not ok:
        raise Failure(category)


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "archive-manifest")
    return result


def constant(_):
    raise Failure("archive-manifest")


def original(st):
    return st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns


def lookup(archive, files, path):
    require(isinstance(path, str) and path in files and files[path].isreg(), "archive-closure-missing-member")
    stream = archive.extractfile(files[path])
    require(stream is not None, "archive-closure-missing-member")
    return stream


def read_json(archive, files, path):
    with lookup(archive, files, path) as stream:
        raw = stream.read(MAX_JSON+1)
    require(0 < len(raw) <= MAX_JSON, "archive-size")
    return raw, json.loads(raw.decode("utf-8"), object_pairs_hook=unique, parse_constant=constant)


def sha_stream(stream, cap):
    sha = hashlib.sha256()
    total = 0
    while block := stream.read(128 << 10):
        total += len(block)
        require(total <= cap, "archive-size")
        sha.update(block)
    require(total > 0, "archive-size")
    return "sha256:" + sha.hexdigest(), total


def descriptor(raw, known, cap):
    require(isinstance(raw, dict) and "urls" not in raw and "data" not in raw, "archive-closure-descriptor")
    digest, media, size = raw.get("digest"), raw.get("mediaType"), raw.get("size")
    require(isinstance(digest, str) and SHA.fullmatch(digest) and media in known
            and type(size) is int and 0 < size <= cap, "archive-closure-descriptor")
    return digest, media, size


def member_map(archive):
    members = {}
    for m in archive:
        require(len(members) < 128 and m.name not in members
                and (m.isreg() and not m.issparse() or m.isdir())
                and re.fullmatch(r"(manifest[.]json|repositories|oci-layout|index[.]json|blobs(?:/sha256(?:/[a-f0-9]{64})?)?)",
                                 m.name), "archive-format")
        members[m.name] = m
    return members


def legacy_config_chain_shape(archive, members, extras, count, cfg):
    """Diagnostic only. Even matching the exact classic shape must still fail."""
    if not (0 < len(extras) == count <= 64):
        return False
    intermediate = {"id", "parent", "created", "container_config", "os"}
    v1_fields = intermediate | {"comment", "container", "docker_version", "author",
                                "config", "architecture", "variant", "Size"}
    hex_id = re.compile(r"[a-f0-9]{64}")
    topo = {}
    try:
        for path in extras:
            if not re.fullmatch(r"blobs/sha256/[a-f0-9]{64}", path) or not members[path].isreg():
                return False
            if not 0 < members[path].size <= 65536:
                return False
            raw, obj = read_json(archive, members, path)
            if hashlib.sha256(raw).hexdigest() != path.rsplit("/",1)[1]:
                return False
            if not isinstance(obj,dict) or not set(obj) <= v1_fields or obj.get("os") != "linux":
                return False
            key, parent = obj.get("id"), obj.get("parent","")
            if (not isinstance(key,str) or not hex_id.fullmatch(key) or key in topo
                    or not isinstance(parent,str) or (parent and not hex_id.fullmatch(parent))):
                return False
            topo[key] = obj
        children = {}
        for key, cfg_v1 in topo.items():
            parent = cfg_v1.get("parent","")
            if parent in children or (parent and parent not in topo):
                return False
            children[parent] = key
        last = ""
        for i in range(count):
            if last not in children:
                return False
            last = children[last]
            current = topo[last]
            if i < count-1:
                container = current.get("container_config",{})
                if (not set(current) <= intermediate or current.get("created") != "1970-01-01T00:00:00Z"
                        or not isinstance(container,dict)
                        or not all(v in (None,False,0,"",[],{}) for v in container.values())):
                    return False
            else:
                final = current.get("config")
                if (current.get("architecture") != "amd64" or current.get("created") != cfg.get("created")
                        or not isinstance(final,dict)
                        or not all(final.get(k) == v for k,v in cfg["config"].items())):
                    return False
        return last not in children
    except (Failure, OSError, ValueError, TypeError, KeyError, RecursionError, EOFError, tarfile.TarError):
        return False


def witness(archive, iid):
    members = member_map(archive)
    require({"manifest.json","index.json","oci-layout"} <= members.keys(), "archive-format")
    _, layout = read_json(archive, members, "oci-layout")
    require(layout == {"imageLayoutVersion":"1.0.0"}, "archive-format")
    native, docker = read_json(archive, members, "manifest.json")
    require(isinstance(docker,list) and len(docker) == 1 and isinstance(docker[0],dict), "archive-manifest")
    d = docker[0]
    require("Parent" not in d and d.get("RepoTags") in (None,[]), "archive-manifest")
    if "repositories" in members:
        _, repos = read_json(archive, members, "repositories")
        require(repos == {}, "archive-manifest")

    _, index = read_json(archive, members, "index.json")
    require(isinstance(index,dict) and index.get("schemaVersion") == 2
            and ("mediaType" not in index or index["mediaType"] in INDEX_TYPE)
            and isinstance(index.get("manifests"),list) and len(index["manifests"]) == 1, "archive-format")
    item = index["manifests"][0]
    md, _, ms = descriptor(item, IMAGE_TYPE, MAX_JSON)
    if "platform" in item:
        require(item["platform"] == {"os":"linux","architecture":"amd64"}, "archive-identity")
    mp = "blobs/sha256/" + md[7:]
    mb, image_manifest = read_json(archive, members, mp)
    require(len(mb) == ms and hashlib.sha256(mb).hexdigest() == md[7:]
            and isinstance(image_manifest,dict) and image_manifest.get("schemaVersion") == 2
            and image_manifest.get("mediaType") in IMAGE_TYPE and "subject" not in image_manifest,
            "archive-closure-oci-manifest")
    cfg_digest, _, cfg_size = descriptor(image_manifest.get("config"), CONFIG_TYPE, MAX_JSON)
    cp = "blobs/sha256/" + iid[7:]
    require(cfg_digest == iid and d.get("Config") == cp, "archive-identity")
    raw_cfg, cfg = read_json(archive, members, cp)
    require(len(raw_cfg) == cfg_size and hashlib.sha256(raw_cfg).hexdigest() == iid[7:]
            and isinstance(cfg,dict) and (cfg.get("os"),cfg.get("architecture")) == ("linux","amd64"),
            "archive-identity")
    role = cfg.get("config")
    require(isinstance(role,dict) and role.get("User") == "10001:10001"
            and role.get("Entrypoint") == ["java","-jar","/opt/eduverse/school-api.jar"], "archive-identity")
    rootfs = cfg.get("rootfs")
    require(isinstance(rootfs,dict) and rootfs.get("type") == "layers", "archive-layers")
    refs, diffs, docker_paths = image_manifest.get("layers"), rootfs.get("diff_ids"), d.get("Layers")
    require(type(refs) is type(diffs) is type(docker_paths) is list
            and 0 < len(refs) == len(diffs) == len(docker_paths) <= 64, "archive-layers")

    allowed = {"manifest.json","index.json","oci-layout","blobs","blobs/sha256",mp,cp}
    if "repositories" in members:
        allowed.add("repositories")
    expanded = 0
    compression = {"plain":0,"gzip":0}
    for ref, diff, compat in zip(refs,diffs,docker_paths):
        blob, media, size = descriptor(ref, PLAIN_LAYER|GZIP_LAYER, MAX_LAYER)
        bp = "blobs/sha256/" + blob[7:]
        require(bp == compat and isinstance(diff,str) and SHA.fullmatch(diff), "archive-layers")
        with lookup(archive,members,bp) as stream:
            digest, bounded = sha_stream(stream,MAX_LAYER)
            require(digest == blob and bounded == size, "archive-layers")
            stream.seek(0)
            if media in GZIP_LAYER:
                require(stream.read(2) == b"\x1f\x8b", "archive-layers")
                stream.seek(0)
                with gzip.GzipFile(fileobj=stream) as expanded_member:
                    observed,n = sha_stream(expanded_member,MAX_LAYER)
                compression["gzip"] += 1
            else:
                observed,n = digest,bounded
                compression["plain"] += 1
            expanded += n
            require(observed == diff and expanded <= MAX_DIFF_BYTES, "archive-layers")
        allowed.add(bp)
    require(all(members[k].isdir() for k in ("blobs","blobs/sha256") if k in members),
            "archive-closure-directories")
    extras = set(members) - allowed
    if extras:
        known = legacy_config_chain_shape(archive, members, extras, len(refs), cfg)
        raise Failure("archive-closure-legacy-config-chain" if known else "archive-closure-extra-unknown")
    return {"layout":"docker-save-oci-single-image-v1", "ociManifestDigest":md,
            "dockerManifestSha256":"sha256:"+hashlib.sha256(native).hexdigest(),
            "layers":len(refs), "compressionCounts":compression,
            "orderedLayerDiffIdsVerified":True}


def run(root, iid):
    require(SHA.fullmatch(iid), "archive-identity")
    root = Path(root)
    require(root.is_absolute() and root.resolve(strict=True) == root, "archive-input")
    fd = os.open(root, os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW|os.O_CLOEXEC)
    try:
        parent = os.fstat(fd)
        require(stat.S_IMODE(parent.st_mode) == 0o700 and parent.st_uid == os.getuid(), "archive-input")
        position = os.open("api-image.tar", os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK|os.O_CLOEXEC, dir_fd=fd)
        with os.fdopen(position,"rb") as raw:
            st = os.fstat(raw.fileno())
            require(stat.S_ISREG(st.st_mode) and st.st_uid == os.getuid() and st.st_nlink == 1
                    and not st.st_mode & 0o077 and 0 < st.st_size <= MAX_ARCHIVE, "archive-input")
            with tarfile.open(fileobj=raw,mode="r:") as archive:
                result = witness(archive,iid)
                datalen = archive.offset
            tail = st.st_size - datalen
            require(1024 <= tail <= 10240 and tail % 512 == 0, "archive-format")
            raw.seek(datalen)
            require(raw.read(tail) == bytes(tail), "archive-format")
            raw.seek(0)
            digest,n = sha_stream(raw,MAX_ARCHIVE)
            require(n == st.st_size and original(st) == original(os.fstat(raw.fileno())), "archive-changed")
    finally:
        os.close(fd)
    return {"scope":"private-api-transport-only","source":SOURCE,"unchangedFromVerifiedBuildSource":BUILD_SOURCE,
            "iid":iid,"platform":"linux/amd64","archiveSha256":digest,"archiveSize":n,"witness":result,
            "scanPerformed":False}


def main():
    try:
        require(len(sys.argv) == 3,"archive-input")
        receipt = run(sys.argv[1],sys.argv[2])
        print(json.dumps(receipt,sort_keys=True,separators=(",",":")))
        return 0
    except Failure as e:
        print(str(e),file=sys.stderr)
    except (OSError, ValueError, TypeError, KeyError, RecursionError, EOFError, tarfile.TarError):
        print("archive-format",file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
