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


# Docker Engine v28.0.4's container.Config JSON struct. Without
# omitempty these defaults appear in V1 but not always in OCI BuildKit config.
CONTAINER_DEFAULTS = {
    "Hostname":"", "Domainname":"", "User":"", "AttachStdin":False, "AttachStdout":False,
    "AttachStderr":False, "Tty":False, "OpenStdin":False, "StdinOnce":False, "Env":None,
    "Cmd":None, "Image":"", "Volumes":None, "WorkingDir":"", "Entrypoint":None,
    "OnBuild":None, "Labels":None,
}
OPTIONAL_CONTAINER_FIELDS = {
    "ExposedPorts", "Healthcheck", "ArgsEscaped", "NetworkDisabled", "MacAddress",
    "StopSignal", "StopTimeout", "Shell",
}
V1_OPTIONAL_FIELDS = {"comment", "container", "docker_version", "author", "variant", "Size"}


def same_json(a, b):
    # In Python true/false compare equal to numbers. Keep typed JSON equality.
    return json.dumps(a, sort_keys=True, separators=(",",":")) == json.dumps(b, sort_keys=True, separators=(",",":"))


def config_projection(legacy, modern):
    if not isinstance(legacy,dict) or not isinstance(modern,dict):
        return False
    keys = set(CONTAINER_DEFAULTS) | OPTIONAL_CONTAINER_FIELDS
    if not set(CONTAINER_DEFAULTS) <= set(legacy) <= keys or not set(modern) <= keys:
        return False
    if not all(k in legacy and same_json(legacy[k], v) for k,v in modern.items()):
        return False
    return all(k in CONTAINER_DEFAULTS and same_json(v, CONTAINER_DEFAULTS[k])
               for k,v in legacy.items() if k not in modern)


def raw_go_object(raw):
    """Retain nested struct byte order for encoding/json map[string]*RawMessage."""
    t = raw.decode("utf-8")
    require(t.startswith("{") and t.endswith("}") and not re.search(r"[<>&  ]",t), "archive-closure-legacy-chain")
    # Go marshals compact JSON. Recognized V1 members never need arbitrary
    # formatting, comments, trailing whitespace or an alternate encoder.
    string = escaped = False
    for c in t:
        if escaped:
            escaped = False
        elif string and c == chr(92):
            escaped = True
        elif c == '"':
            string = not string
        elif not string and c in " \t\r\n":
            raise Failure("archive-closure-legacy-chain")
    decoder = json.JSONDecoder()
    i = 1
    result = {}
    while i < len(t)-1:
        key, end = decoder.raw_decode(t, i)
        require(isinstance(key,str) and key not in result and t[i:end] == json.dumps(key)
                and t[end:end+1] == ":", "archive-closure-legacy-chain")
        i = end+1
        _, end = decoder.raw_decode(t, i)
        result[key] = t[i:end]
        if t[end:end+1] == "}":
            i = end
            break
        require(t[end:end+1] == ",", "archive-closure-legacy-chain")
        i = end+1
    require(i == len(t)-1 and bool(result), "archive-closure-legacy-chain")
    return result


def classic_legacy_admission(archive, members, extras, diffs, cfg, layer_refs, sources, compression):
    """Exactly Docker 28 classic V1 projection; never use it as an image selector."""
    err = "archive-closure-legacy-chain"
    require(2 <= len(diffs) == len(extras) <= 64 and compression == {"plain":len(diffs),"gzip":0}
            and isinstance(sources,dict) and set(sources) == set(diffs) and len(sources) == len(diffs),err)
    for diff, ref in zip(diffs,layer_refs):
        legacy_desc = sources[diff]
        require(isinstance(legacy_desc,dict) and ref.get("digest") == diff
                and descriptor(legacy_desc, PLAIN_LAYER, MAX_LAYER) == descriptor(ref, PLAIN_LAYER, MAX_LAYER)
                and set(legacy_desc) <= {"mediaType","digest","size","annotations","platform"}
                and all(same_json(legacy_desc.get(k), ref.get(k)) for k in ("annotations","platform")),err)

    intermediate = {"id","parent","created","container_config","os"}
    v1_fields = intermediate | V1_OPTIONAL_FIELDS | {"config","architecture"}
    children = {}
    seen = set()
    for member in extras:
        require(re.fullmatch(r"blobs/sha256/[a-f0-9]{64}",member)
                and members[member].isreg() and 0 < members[member].size <= 65536,err)
        raw,obj = read_json(archive,members,member)
        require(hashlib.sha256(raw).hexdigest() == member.rsplit("/",1)[1]
                and isinstance(obj,dict) and set(obj) <= v1_fields and obj.get("os") == "linux",err)
        key,parent = obj.get("id"),obj.get("parent","")
        require(isinstance(key,str) and re.fullmatch(r"[a-f0-9]{64}",key) and key not in seen
                and isinstance(parent,str) and (not parent or re.fullmatch(r"[a-f0-9]{64}",parent))
                and parent not in children,err)
        children[parent]=(key,obj,raw_go_object(raw))
        seen.add(key)
    require(all(not p or p in seen for p in children),err)

    parent = ""
    chain = ""
    for i,diff in enumerate(diffs):
        require(parent in children,err)
        child,obj,fields = children[parent]
        final = i == len(diffs)-1
        if final:
            require(obj.get("architecture") == "amd64" and "created" in obj
                    and same_json(obj["created"], cfg.get("created"))
                    and config_projection(obj.get("container_config"), cfg.get("container_config") or {})
                    and config_projection(obj.get("config"),cfg.get("config"))
                    and all(same_json(obj.get(k),cfg.get(k)) for k in V1_OPTIONAL_FIELDS),err)
        else:
            require(set(obj) <= intermediate and obj.get("created") == "1970-01-01T00:00:00Z"
                    and config_projection(obj.get("container_config"),{}),err)
            # saveImage adds Linux to intermediate blobs after v1.CreateID.
            del fields["os"]
        # Moby's v1.CreateID clears ID, hashes the ordered layer ChainID,
        # and replaces the parent as a full digest for the ID calculation.
        del fields["id"]
        chain = diff if not chain else "sha256:"+hashlib.sha256((chain+" "+diff).encode("ascii")).hexdigest()
        fields["layer_id"] = json.dumps(chain)
        if parent:
            fields["parent"] = json.dumps("sha256:"+parent)
        else:
            require("parent" not in fields,err)
        encoded = "{" + ",".join(json.dumps(k)+":"+fields[k] for k in sorted(fields)) + "}"
        require(hashlib.sha256(encoded.encode("utf-8")).hexdigest() == child,err)
        parent = child
    require(parent not in children,err)
    return len(extras)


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
    legacy = classic_legacy_admission(archive,members,extras,diffs,cfg,refs,d.get("LayerSources"),compression) if extras else 0
    return {"layout":"docker-save-oci-single-image-v1", "ociManifestDigest":md,
            "dockerManifestSha256":"sha256:"+hashlib.sha256(native).hexdigest(),
            "layers":len(refs), "compressionCounts":compression,
            "orderedLayerDiffIdsVerified":True, "verifiedClassicV1CompatibilityConfigs":legacy}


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
        classic = len(sys.argv) == 4 and sys.argv[3] == "--require-classic-v28"
        require(len(sys.argv) == 3 or classic,"archive-input")
        receipt = run(sys.argv[1],sys.argv[2])
        if classic:
            proof = receipt["witness"]
            require(proof["verifiedClassicV1CompatibilityConfigs"] == proof["layers"] >= 2,"archive-classic-required")
        print(json.dumps(receipt,sort_keys=True,separators=(",",":")))
        return 0
    except Failure as e:
        print(str(e),file=sys.stderr)
    except (OSError, ValueError, TypeError, KeyError, RecursionError, EOFError, tarfile.TarError):
        print("archive-format",file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
