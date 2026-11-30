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
ADDITIONS=sorted((WORKFLOW,SELF,INNER,SUPPORT+"/envelope.java.in",SUPPORT+"/seed.sql",SUPPORT+"/v41.pins"))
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
         ==["A\t"+p for p in ADDITIONS],"exact-new-file-scope")
    git(ws,"merge-base","--is-ancestor",DONOR,parent)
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

def stock_java(env, work, local):
    home=Path(env["JAVA_HOME_21_X64"])
    roots=("/usr/lib/jvm/","/opt/hostedtoolcache/Java_")
    need(home.is_absolute() and any(str(home).startswith(prefix) for prefix in roots),"stock-java-21")
    executable=(home/"bin/java").resolve(strict=True)
    need(any(str(executable).startswith(prefix) for prefix in roots) and
         executable.is_file() and not executable.stat().st_mode & 0o022,"stock-java-21")
    modules=closed([executable,"--list-modules"],"stock-java-21",work,env=local)
    need(re.search(rb"^jdk\.compiler@21(?:[.][^\n]+)?$",modules,re.M) and
         re.search(rb"^java\.base@21(?:[.][^\n]+)?$",modules,re.M),"stock-java-21")
    return executable

def canon_record(data):
    pattern=(re.escape(CASE)+r"\t"+re.escape(VERSION)+r"\t[0-9a-f]{64}\t10\timage/png\t"
             r"[0-9a-f]{24}\t[0-9a-f]{52}\n").encode()
    need(0<len(data)<=300 and re.fullmatch(pattern,data),"closed-envelope-format")
    return data

def manifest(raw):
    verify=lambda b: "sha256:"+hashlib.sha256(b).hexdigest()
    if verify(raw)!=CHILD and raw.endswith(b"\n"):
        raw=raw[:-1]
    need(verify(raw)==CHILD,"official-manifest-digest")
    doc=parsed(raw)
    need(isinstance(doc,dict) and doc.get("schemaVersion")==2 and
         doc.get("mediaType")=="application/vnd.docker.distribution.manifest.v2+json","official-manifest-shape")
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
