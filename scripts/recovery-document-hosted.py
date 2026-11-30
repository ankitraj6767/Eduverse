#!/usr/bin/env python3
"""Exact-parent gated hosted synthetic archive rehearsal. No external test target."""
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import stat
import subprocess
import sys
import tempfile

REPO="ankitraj6767/Eduverse"
DONOR="6a962b3778e55f6a546317f0d3b0641920f86eb3"
WORKFLOW=".github/workflows/synthetic-document-archive.yml"
SELF="scripts/recovery-document-hosted.py"
INNER="scripts/recovery-document-private-pg.sh"
SUPPORT="infra/postgres/recovery-document"
JAVA_REPAIR_PARENT="d031427e2ad8cb01cd941e22794a774a41d09a99"
MANIFEST_DIAGNOSTIC_PARENT="630d1d6806d2f8caee6c923441f1a07860f3f72a"
UNCHANGED_SUPPORT={
    INNER: "f5cfac51fa00cba4e80465bca2cec477ad1dd728",
    SUPPORT+"/envelope.java.in": "16269c764d7347b4c8f97662f209323c0a5352ef",
    SUPPORT+"/seed.sql": "5b813129307f2e8cc9ed5d80a4e6d9fba256b7aa",
    SUPPORT+"/v41.pins": "a614441d7d01b41b1da7a4bddd02e964c0edeb2b",
}
SOURCE="apps/api/src/main/java/com/eduverse/AdmissionContent.java"
MIGRATIONS="apps/api/src/main/resources/db/migration"
SOURCE_PIN="096085ca8a4575f09f118753cdd8e61619d0a355"
CHILD="sha256:c7a16500f728a9c09731e772f228ee7a29615585e8019772f05b620522f62d03"
IMAGE_ID="sha256:850a2f036953dbe09006295666ee46737e4a15f9ede370bf3bf5718ec0a9e087"
IMAGE="docker.io/library/postgres@"+CHILD
CASE="31000000-0000-4000-8000-000000000004"
VERSION="pblob:31000000-0000-4000-8000-000000000006"
MARKER=b"pg-archive-cleaned-v1"
GIT="/usr/bin/git"
DOCKER="/usr/bin/docker"
HASH40=re.compile(r"[0-9a-f]{40}")
DIGEST=re.compile(r"sha256:[0-9a-f]{64}")
SAFE_ENV={"PATH":"/usr/bin:/bin","LANG":"C","LC_ALL":"C","TZ":"UTC",
          "GIT_CONFIG_NOSYSTEM":"1","GIT_CONFIG_GLOBAL":"/dev/null","GIT_TERMINAL_PROMPT":"0"}

class Refuse(ValueError):
    pass

def need(ok,phase):
    if not ok:
        raise Refuse(phase)

def parsed(doc):
    def unique(pairs):
        output=dict(pairs)
        need(len(output)==len(pairs),"bounded-json")
        return output
    def bad(_):
        raise Refuse("bounded-json")
    return json.loads(doc,object_pairs_hook=unique,parse_constant=bad)

def closed(argv,phase,cwd,limit=32768,timeout=15,env=None):
    with tempfile.TemporaryFile(dir=(env or {}).get("TMPDIR")) as out:
        try:
            rc=subprocess.run(argv,cwd=cwd,env=env or SAFE_ENV,stdin=subprocess.DEVNULL,stdout=out,
                              stderr=subprocess.DEVNULL,check=False,timeout=timeout).returncode
        except (OSError,subprocess.SubprocessError):
            raise Refuse(phase) from None
        out.seek(0)
        data=out.read(limit+1)
    need(rc==0 and len(data)<=limit,phase)
    return data

def object_id(raw):
    return hashlib.sha1(f"blob {len(raw)}\0".encode()+raw).hexdigest()

def git(ws,*args,limit=32768):
    return closed([GIT,"--no-replace-objects",*args],"exact-git-scope",ws,limit=limit)

def blob(ws, commit, path, pinned=None, limit=(1<<20)):
    entry=git(ws,"ls-tree","-z",commit,"--",path).decode("ascii")
    m=re.fullmatch(r"100644 blob ([a-f0-9]{40})\t"+re.escape(path)+r"\x00",entry)
    need(m is not None and (pinned is None or m[1]==pinned),"exact-source-object")
    raw=git(ws,"cat-file","blob",m[1],limit=limit)
    need(raw and object_id(raw)==m[1],"exact-source-object")
    return raw

def context(env, here):
    fields={"GITHUB_ACTIONS":"true","GITHUB_REPOSITORY":REPO,"GITHUB_REF":"refs/heads/main",
      "GITHUB_EVENT_NAME":"push","GITHUB_RUN_ATTEMPT":"1","RUNNER_ENVIRONMENT":"github-hosted",
      "RUNNER_OS":"Linux","RUNNER_ARCH":"X64","ImageOS":"ubuntu22",
      "GITHUB_WORKFLOW_REF":f"{REPO}/{WORKFLOW}@refs/heads/main"}
    need(sys.platform=="linux" and os.uname().machine=="x86_64" and os.getuid()==os.geteuid()!=0
         and all(env.get(k)==v for k,v in fields.items()),"unqualified-hosted-context")
    parent=env.get("REVIEWED_PARENT","")
    sha=env.get("GITHUB_SHA","")
    run=env.get("GITHUB_RUN_ID","")
    need(HASH40.fullmatch(parent) and parent!="0"*40 and HASH40.fullmatch(sha) and sha!=parent
         and env.get("GITHUB_WORKFLOW_SHA")==sha and re.fullmatch(r"[1-9][0-9]{0,19}",run),
         "unbound-or-inexact-parent")
    need(not any(v and k.lower() in {"http_proxy","https_proxy","all_proxy","no_proxy","ssl_cert_file",
             "ssl_cert_dir","curl_ca_bundle","requests_ca_bundle","ld_preload","ld_library_path"}
             for k,v in env.items()),"unexpected-network-or-trust")
    ws=Path(env["GITHUB_WORKSPACE"]).resolve(strict=True)
    need(here==ws/SELF,"exact-checkout")
    with Path(env["GITHUB_EVENT_PATH"]).open("rb") as file:
        event_bytes=file.read(262145)
    need(0<len(event_bytes)<=262144,"exact-push-event")
    e=parsed(event_bytes)
    need(isinstance(e,dict) and (e.get("before"),e.get("after"),e.get("ref"))==(parent,sha,"refs/heads/main")
         and all(e.get(k) is False for k in ("created","deleted","forced")),"exact-push-event")
    need(git(ws,"rev-list","--parents","-n","1","HEAD").decode().strip()==f"{sha} {parent}" and
         not git(ws,"status","--porcelain","--untracked-files=normal"),"exact-checkout")
    need(git(ws,"diff-tree","--no-renames","--no-commit-id","--name-status","-r",sha).decode().splitlines()
         ==["M\t"+p for p in sorted((WORKFLOW,SELF))],"exact-java-repair-scope")
    git(ws,"merge-base","--is-ancestor",DONOR,parent)
    git(ws,"merge-base","--is-ancestor",JAVA_REPAIR_PARENT,parent)
    git(ws,"merge-base","--is-ancestor",MANIFEST_DIAGNOSTIC_PARENT,parent)
    for path,pin in UNCHANGED_SUPPORT.items():
        blob(ws,sha,path,pin)
    need(Path("/var/run/docker.sock").is_socket() and Path(DOCKER).is_file(),"stock-local-builder")
    return ws,sha,parent,run+"-1"

def freeze(ws, sha, work):
    ctx=work/"synthetic-source"
    ctx.mkdir(mode=0o755)
    ctx.chmod(0o755)
    migrations=ctx/"migrations"
    migrations.mkdir(mode=0o755)
    migrations.chmod(0o755)
    version={}
    for row in blob(ws,sha,SUPPORT+"/v41.pins").decode("ascii").splitlines():
        pin,name=row.split("  ")
        fmt=re.fullmatch(r"V([1-9][0-9]*)__[a-z0-9_]+\.sql",name)
        need(fmt and HASH40.fullmatch(pin) and int(fmt[1]) not in version,"exact-migration-inventory")
        version[int(fmt[1])]=(pin,name)
    need(sorted(version)==list(range(1,42)),"exact-migration-inventory")
    for pin,name in version.values():
        p=f"{MIGRATIONS}/{name}"
        donor,selected=blob(ws,DONOR,p,pin),blob(ws,sha,p,pin)
        need(selected==donor,"migration-donor-mismatch")
        dest=migrations/name
        dest.write_bytes(selected)
        dest.chmod(0o444)
    for path,dest in ((INNER,ctx/"private-pg.sh"),(SUPPORT+"/seed.sql",ctx/"seed.sql")):
        dest.write_bytes(blob(ws,sha,path))
        dest.chmod(0o444)
    src=blob(ws,sha,SOURCE,SOURCE_PIN)
    need(src==blob(ws,DONOR,SOURCE,SOURCE_PIN),"cipher-donor-mismatch")
    return ctx,src.decode("utf-8"),blob(ws,sha,SUPPORT+"/envelope.java.in").decode("utf-8")

def java_source(src, template):
    def section(a,b):
        need(src.count(a)==src.count(b)==1 and src.index(a)<src.index(b),"exact-cipher-source")
        return src[src.index(a):src.index(b)]
    pieces={
      "KEY_FRAGMENT":"private final SecretKeySpec key;\nArchiveEnvelope(String rawKey) {\n"+
         section("        byte[] supplied;\n","    }\n\n    @Transactional\n    void authorizeCase")+"    }\n",
      "DECODE_FRAGMENT":section("    private AdmissionDownloaded decode(","    private static String blobSql()"),
      "CRYPTO_FRAGMENT":section("    private byte[] crypt(","    private JdbcClient.StatementSpec query("),
      "BLOB_RECORDS":section("record AdmissionBlobRow(","record AdmissionScanQueueItem("),
    }
    for name,content in pieces.items():
        marker="/*"+name+"*/"
        need(template.count(marker)==1,"exact-cipher-template")
        template=template.replace(marker,content)
    return template

STOCK_JAVA_HOME=Path("/usr/lib/jvm/temurin-21-jdk-amd64")
STOCK_RUNNER_IMAGE="20261122.372.1"
DPKG_ROOT=Path("/var/lib/dpkg")
DPKG_QUERY="/usr/bin/dpkg-query"
DPKG_PACKAGE="temurin-21-jdk:amd64"
MAX_JDK_FILE=200<<20
MAX_JDK_TOTAL=500<<20
JDK_REQUIRED=frozenset({
    "bin/java","release","lib/modules","lib/libjli.so","lib/jvm.cfg",
    "lib/server/libjvm.so","conf/security/java.security",
})


def protected_db(path, directory=False):
    # Runner platform root-owned package records are the immutable authority;
    # never consider a writable/user-provided replacement ledger.
    try:
        st=path.lstat()
    except OSError:
        raise Refuse("stock-java-package-metadata") from None
    kind=stat.S_ISDIR if directory else stat.S_ISREG
    need(kind(st.st_mode) and st.st_uid==0 and not st.st_mode & 0o022
         and (directory or st.st_nlink==1),"stock-java-package-metadata")


def stock_package_ledger(work,local):
    for path in (DPKG_ROOT,DPKG_ROOT/"info"):
        protected_db(path,directory=True)
    protected_db(DPKG_ROOT/"status")
    data=closed([DPKG_QUERY,"-W","-f=${db:Status-Status}\t${binary:Package}\t${Architecture}\t${Version}\n",DPKG_PACKAGE],
                "stock-java-package-status",work,limit=128,env=local)
    need(re.fullmatch(rb"installed\ttemurin-21-jdk(?::amd64)?\tamd64\t21\.[0-9][0-9A-Za-z.+:~_-]{0,62}\n",
                      data),"stock-java-package-status")
    found=closed([DPKG_QUERY,"--control-path",DPKG_PACKAGE,"md5sums"],"stock-java-package-metadata",
                 work,limit=256,env=local)
    expected=[DPKG_ROOT/"info"/name for name in ("temurin-21-jdk.md5sums","temurin-21-jdk:amd64.md5sums")]
    need(found in [(str(p)+"\n").encode("ascii") for p in expected],"stock-java-package-metadata")
    path=Path(found.decode("ascii").rstrip("\n"))
    protected_db(path)
    with os.fdopen(os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_CLOEXEC),"rb") as source:
        st=os.fstat(source.fileno())
        need(stat.S_ISREG(st.st_mode) and st.st_uid==0 and st.st_nlink==1 and not st.st_mode & 0o022
             and 0<st.st_size<=2<<20,"stock-java-package-metadata")
        raw=source.read((2<<20)+1)
        need(len(raw)==st.st_size and same_file(st,os.fstat(source.fileno())),"stock-java-package-metadata")
    return raw


def package_files(raw, root):
    rootprefix=str(root).lstrip("/")+"/"
    wanted={}
    need(0<len(raw)<=2<<20 and b"\x00" not in raw,"stock-java-package-scope")
    for line in raw.decode("ascii").splitlines():
        m=re.fullmatch(r"([0-9a-f]{32})  ([ -~]+)",line)
        need(m is not None,"stock-java-package-scope")
        if not m[2].startswith(rootprefix):
            continue
        name=m[2][len(rootprefix):]
        if name not in ("bin/java","release") and not name.startswith(("lib/","conf/")):
            continue
        need(name not in wanted and all(re.fullmatch(r"[A-Za-z0-9_.+-]{1,120}",part) and part not in (".","..")
             for part in name.split("/")),"stock-java-package-scope")
        wanted[name]=m[1]
    need(JDK_REQUIRED<=wanted.keys() and len(wanted)<=350,"stock-java-package-scope")
    return wanted


def same_file(a,b):
    return (a.st_dev,a.st_ino,a.st_size,a.st_ctime_ns,a.st_mtime_ns)==(b.st_dev,b.st_ino,b.st_size,b.st_ctime_ns,b.st_mtime_ns)


def copy_verified(root, private, files, owner=0):
    # The official image intentionally chmods the source hierarchy to 0777.
    # Never execute from it; copy only exact protected-dpkg ledger entries.
    # No symlink may redirect a read, including any intermediate directory.
    dflags=os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW|os.O_CLOEXEC
    fflags=os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK|os.O_CLOEXEC
    try:
        rootfd=os.open(root,dflags)
    except OSError:
        raise Refuse("stock-java-source-type") from None
    total=0
    try:
        need(os.fstat(rootfd).st_uid==owner,"stock-java-source-type")
        private.mkdir(mode=0o700)
        for name,expected in sorted(files.items()):
            parts=name.split("/")
            fd=os.dup(rootfd)
            try:
                for part in parts[:-1]:
                    new=os.open(part,dflags,dir_fd=fd)
                    os.close(fd)
                    fd=new
                    need(os.fstat(fd).st_uid==owner,"stock-java-source-type")
                dest=private/name
                dest.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
                with os.fdopen(os.open(parts[-1],fflags,dir_fd=fd),"rb") as source:
                    before=os.fstat(source.fileno())
                    need(stat.S_ISREG(before.st_mode) and before.st_uid==owner and before.st_nlink==1
                         and 0<before.st_size<=MAX_JDK_FILE and total+before.st_size<=MAX_JDK_TOTAL,
                         "stock-java-source-type")
                    # Dpkg's recorded MD5 is used only as stock package file
                    # consistency against its protected local ledger, not as
                    # an independent vendor signature or a package download.
                    digest=hashlib.md5(usedforsecurity=False)
                    n=0
                    with dest.open("xb") as out:
                        while chunk:=source.read(1<<20):
                            n+=len(chunk)
                            need(n<=before.st_size,"stock-java-source-drift")
                            digest.update(chunk)
                            out.write(chunk)
                    after=os.fstat(source.fileno())
                    current=os.stat(parts[-1],dir_fd=fd,follow_symlinks=False)
                    need(same_file(before,after) and same_file(before,current) and n==before.st_size
                         and digest.hexdigest()==expected,"stock-java-package-digest")
                    total+=n
                dest.chmod(0o500 if name=="bin/java" else 0o400)
            finally:
                os.close(fd)
    except OSError:
        raise Refuse("stock-java-source-type") from None
    finally:
        os.close(rootfd)


def stock_java(env, work, local):
    need(env.get("ImageVersion")==STOCK_RUNNER_IMAGE and env.get("JAVA_HOME_21_X64")==str(STOCK_JAVA_HOME)
         and STOCK_JAVA_HOME.resolve(strict=True)==STOCK_JAVA_HOME,"stock-java-runner-slot")
    ledger=package_files(stock_package_ledger(work,local),STOCK_JAVA_HOME)
    private=work/"verified-stock-java21"
    copy_verified(STOCK_JAVA_HOME,private,ledger)
    release=(private/"release").read_bytes()
    implementors=re.findall(rb"^IMPLEMENTOR=.*$",release,re.M)
    versions=re.findall(rb"^JAVA_RUNTIME_VERSION=.*$",release,re.M)
    need(len(release)<=16384 and implementors==[b'IMPLEMENTOR="Eclipse Adoptium"'] and len(versions)==1
         and re.fullmatch(rb'JAVA_RUNTIME_VERSION="21\.0\.13(?:\.1)?\+2(?:-LTS)?"',versions[0]),
         "stock-java-private-release")
    executable=private/"bin/java"
    st=executable.lstat()
    need(executable.is_absolute() and executable.resolve(strict=True)==executable and
         stat.S_ISREG(st.st_mode) and stat.S_IMODE(st.st_mode)==0o500 and st.st_uid==os.getuid(),
         "stock-java-private-launcher")
    with executable.open("rb") as launcher:
        elf=launcher.read(20)
    need(len(elf)==20 and elf[:6]==b"\x7fELF\x02\x01" and elf[18:20]==b"\x3e\x00",
         "stock-java-private-launcher")
    modules=closed([executable,"--list-modules"],"stock-java-private-modules",work,env=local)
    need(re.search(rb"^jdk\.compiler@21(?:[.][^\n]+)?$",modules,re.M) and
         re.search(rb"^java\.base@21(?:[.][^\n]+)?$",modules,re.M),"stock-java-private-modules")
    proof=(work/"JavaHomeProof.java")
    proof.write_text('import java.nio.file.Path; class JavaHomeProof { public static void main(String[]a) {'
                     ' if (!Path.of(System.getProperty("java.home")).equals(Path.of(a[0])) ||'
                     ' Runtime.version().feature()!=21) throw new IllegalStateException(); } }\n')
    need(closed([executable,proof,str(private)],"stock-java-private-compiler",work,env=local)==b"",
         "stock-java-private-compiler")
    proof.unlink()
    return executable

def canon_record(data):
    pattern=(re.escape(CASE)+r"\t"+re.escape(VERSION)+r"\t[0-9a-f]{64}\t10\timage/png\t"
             r"[0-9a-f]{24}\t[0-9a-f]{52}\n").encode()
    need(0<len(data)<=300 and re.fullmatch(pattern,data),"closed-envelope-format")
    return data

def refused_manifest_shape(doc):
    if "mediaType" not in doc:
        return "official-manifest-media-absent"
    kind=doc.get("mediaType")
    if kind in ("application/vnd.oci.image.index.v1+json",
                "application/vnd.docker.distribution.manifest.list.v2+json"):
        return "official-manifest-index-refused"
    if kind!="application/vnd.oci.image.manifest.v1+json":
        return "official-manifest-media-unrecognized"
    if "manifests" in doc:
        return "official-manifest-oci-mixed-selectors"
    descriptor=doc.get("config")
    if not (isinstance(descriptor,dict) and descriptor.get("digest")==IMAGE_ID and
            "urls" not in descriptor and "data" not in descriptor and
            type(descriptor.get("size")) is int and descriptor["size"]>0):
        return "official-manifest-oci-config-refused"
    media=descriptor.get("mediaType")
    if media not in ("application/vnd.oci.image.config.v1+json",
                     "application/vnd.docker.container.image.v1+json"):
        return "official-manifest-oci-config-media-refused"
    layers=doc.get("layers")
    if not (isinstance(layers,list) and 1<=len(layers)<=32 and all(isinstance(x,dict) and
        isinstance(x.get("digest"),str) and DIGEST.fullmatch(x["digest"]) and
        type(x.get("size")) is int and x["size"]>0 and
        x.get("mediaType") in ("application/vnd.oci.image.layer.v1.tar+gzip","application/vnd.docker.image.rootfs.diff.tar.gzip") and
        "urls" not in x and "data" not in x for x in layers)):
        return "official-manifest-oci-layer-refused"
    if media=="application/vnd.oci.image.config.v1+json":
        return "official-manifest-oci-direct-oci-config-observed"
    return "official-manifest-oci-direct-docker-config-observed"


def manifest(raw):
    verify=lambda b: "sha256:"+hashlib.sha256(b).hexdigest()
    if verify(raw)!=CHILD and raw.endswith(b"\n"):
        raw=raw[:-1]
    need(verify(raw)==CHILD,"official-manifest-digest")
    doc=parsed(raw)
    need(isinstance(doc,dict),"official-manifest-top-level")
    need(doc.get("schemaVersion")==2,"official-manifest-schema")
    if doc.get("mediaType")!="application/vnd.docker.distribution.manifest.v2+json":
        # Only distinguish possible media-shape refusals after exact digest.
        # Do not convert another format, resolve an index, or acquire anything
        # when these diagnostic-only branches match.
        raise Refuse(refused_manifest_shape(doc))
    descriptor=doc.get("config")
    need(isinstance(descriptor,dict) and descriptor.get("digest")==IMAGE_ID and
         descriptor.get("mediaType")=="application/vnd.docker.container.image.v1+json"
         and "urls" not in descriptor and "data" not in descriptor,"official-image-config")
    layers=doc.get("layers")
    need(isinstance(layers,list) and 1<=len(layers)<=32 and all(isinstance(x,dict) and
        DIGEST.fullmatch(x.get("digest","")) and type(x.get("size")) is int and x["size"]>0 and
        x.get("mediaType") in ("application/vnd.oci.image.layer.v1.tar+gzip","application/vnd.docker.image.rootfs.diff.tar.gzip") and
        "urls" not in x and "data" not in x for x in layers),"official-layer-descriptors")

def definitive_output(output, before):
    pieces=output.split(b"\n")
    need(len(pieces)==3 and pieces[0]==MARKER and pieces[2]==b"","closed-container-receipt")
    result=canon_record(pieces[1]+b"\n")
    need(result==before,"closed-container-identity")
    return result

class Runtime:
    def __init__(self, work, local, run):
        self.work=work
        self.env=local
        self.name="eduverse-synthetic-doc-"+run
        self.label="org.eduverse.synthetic-doc="+run
        self.owned=False

    def cmd(self, phase,*args,limit=32768,timeout=15):
        return closed([DOCKER,"--host","unix:///var/run/docker.sock",*args],phase,
                      self.work,limit=limit,timeout=timeout,env=self.env)

    def lookup(self, owned=False):
        extra=("--filter","label="+self.label) if owned else ()
        value=self.cmd("owned-container-lookup","ps","-a","--filter","name=^/"+self.name+"$",
                       *extra,"--format","{{.Names}}",limit=256)
        need(value in (b"", self.name.encode()+b"\n"),"owned-container-lookup")
        return bool(value)

    def acquire(self):
        need(not self.lookup(),"unique-local-container")
        version=self.cmd("stock-docker-reader","version","--format","{{.Client.Version}} {{.Server.Version}}",
                         limit=100).decode().strip()
        need(version=="28.0.4 28.0.4","stock-docker-reader")
        raw=self.cmd("official-manifest-read","buildx","imagetools","inspect","--raw",IMAGE,limit=1<<20,timeout=45)
        manifest(raw)
        self.cmd("official-pinned-base-pull","pull","--platform","linux/amd64",IMAGE,timeout=100)
        result=self.cmd("official-local-image","image","inspect","--format","{{.Id}} {{.Os}}/{{.Architecture}}",IMAGE)
        need(result==f"{IMAGE_ID} linux/amd64\n".encode(),"official-local-image")

    def container(self, reviewed):
        self.owned=True # before launch, enabling trap cleanup of partial creation
        packet=self.cmd("network-none-document-roundtrip","run","--rm","--pull=never","--network","none","--ipc","private",
              "--read-only","--platform","linux/amd64","--user","999:999","--name",self.name,"--label",self.label,
              "--log-driver","none","--cap-drop","ALL","--security-opt","no-new-privileges","--memory","1536m","--pids-limit","128",
              "--tmpfs","/tmp:rw,nosuid,nodev,size=768m,mode=1777",
              "--tmpfs","/var/lib/postgresql/data:rw,noexec,nosuid,nodev,size=1m,mode=0700",
              "--mount",f"type=bind,src={reviewed},dst=/reviewed,readonly","--entrypoint","/usr/bin/env",IMAGE_ID,
              "-i","PATH=/usr/bin:/bin","/bin/bash","/reviewed/private-pg.sh",limit=512,timeout=240)
        need(not self.lookup(),"owned-container-cleanup")
        return packet

    def clean(self):
        if self.owned and self.lookup():
            need(self.lookup(owned=True),"owned-container-identity")
            self.cmd("owned-container-cleanup","rm","-f",self.name)
        if self.owned:
            need(not self.lookup(),"owned-container-cleanup")

def execute(ws,sha,run,env):
    parent=Path(env["RUNNER_TEMP"]).resolve(strict=True)
    st=parent.stat()
    need(st.st_uid==os.getuid() and stat.S_ISDIR(st.st_mode) and not st.st_mode & 0o022 and
         re.fullmatch(r"/[A-Za-z0-9_./-]+",str(parent)),"private-host-scratch")
    work=Path(tempfile.mkdtemp(prefix="eduverse-doc-archive.",dir=parent))
    local=dict(SAFE_ENV,HOME=str(work/"home"),DOCKER_CONFIG=str(work/"home"),TMPDIR=str(work))
    runtime=Runtime(work,local,run)
    complete=False
    try:
        (work/"home").mkdir(mode=0o700)
        reviewed,src,template=freeze(ws,sha,work)
        java=stock_java(env,work,local)
        code=work/"ArchiveEnvelope.java"
        code.write_text(java_source(src,template))
        key=work/"host-only.key"
        key.write_bytes(secrets.token_bytes(32))
        need(stat.S_IMODE(key.stat().st_mode)==0o600 and not key.is_relative_to(reviewed),"separate-synthetic-key")
        output=work/"writer-envelope"
        closed([java,code,"write",key,output],"java-writer",work,env=local)
        need(output.is_file() and not output.is_symlink() and 0<output.stat().st_size<=300,"closed-envelope-format")
        before=canon_record(output.read_bytes())
        (reviewed/"envelope").write_bytes(before)
        (reviewed/"envelope").chmod(0o444)
        output.unlink()
        runtime.acquire()
        verified=definitive_output(runtime.container(reviewed),before)
        row=work/"restored-envelope"
        row.write_bytes(verified)
        for mode in ("read","wrong","missing"):
            need(closed([java,code,mode,key,row],f"fresh-java-{mode}",work,env=local)==b"","closed-reader-output")
        complete=True
    finally:
        try:
            runtime.clean()
        finally:
            shutil.rmtree(work)
            need(not os.path.lexists(work),"private-host-cleanup")
    need(complete,"closed-rehearsal")
    print("Verified encrypted synthetic document archive round trip, exact scoped denial, fresh Java key checks and private cleanup. No application or production qualification.")

def stop(_sig,_frame):
    raise Refuse("interrupted-rehearsal")

if __name__=="__main__":
    os.umask(0o077)
    signal.signal(signal.SIGINT,stop)
    signal.signal(signal.SIGTERM,stop)
    try:
        need(len(sys.argv)==1,"no-arguments")
        ws,sha,_parent,run=context(os.environ,Path(__file__).resolve(strict=True))
        execute(ws,sha,run,os.environ)
    except Refuse as exc:
        print("Synthetic document archive refused: "+str(exc)+".",file=sys.stderr)
        raise SystemExit(1)
    except (OSError,ValueError,KeyError,TypeError,RecursionError):
        print("Synthetic document archive refused: unavailable-or-malformed.",file=sys.stderr)
        raise SystemExit(1)
