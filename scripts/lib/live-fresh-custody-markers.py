"""Read or arm one private synthetic admission custody checkpoint."""
import hashlib
import json
import os
import re
import stat
import sys
from pathlib import Path

action, root, *args = sys.argv[1:]
root = Path(root)
if not re.fullmatch(r"/tmp/edu-auth-check\.[A-Za-z0-9]{6}", str(root)) or root.resolve() != root:
    raise ValueError("Invalid private workspace.")
st = root.stat()
if st.st_uid != os.getuid() or stat.S_IMODE(st.st_mode) != 0o700:
    raise ValueError("Expected private workspace permissions.")
prefix = "eduverse.fresh-admission-custody-"
uuid = r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"
digest = r"[0-9a-f]{64}"

def read(name, kind, schema, mode=0o600):
    with os.fdopen(os.open(root / name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as f:
        s = os.fstat(f.fileno())
        if not stat.S_ISREG(s.st_mode) or stat.S_IMODE(s.st_mode) != mode or s.st_uid != os.getuid() or s.st_size > 4096:
            raise ValueError("Unsafe private marker.")
        data = f.read(4097)
    item = json.loads(data)
    if not isinstance(item, dict) or set(item) != set(schema) | {"format"} or item["format"] != prefix + kind + "/v1":
        raise ValueError("Unexpected private marker shape.")
    for key, check in schema.items():
        if callable(check) and not check(item[key]):
            raise ValueError("Invalid marker value.")
        if isinstance(check, str) and (not isinstance(item[key], str) or not re.fullmatch(check, item[key])):
            raise ValueError("Invalid marker value.")
    return item, hashlib.sha256(data).hexdigest()

def arm(name, kind, sha, **kwargs):
    fd = os.open(root / name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o400)
    with os.fdopen(fd, "w", encoding="ascii") as f:
        json.dump({"format":prefix+kind+"/v1", "phaseSha256":sha, **kwargs}, f)

def exact(n):
    return lambda value: type(value) is int and value == n

school = "ab100000-0000-4000-8000-000000000001"
case, case_sha = read("fresh-case.json","case",dict(school=school, caseId=uuid, applicantSubject=uuid, openerSubject=uuid))
if action == "case-read" and not args:
    print(case["caseId"],case["applicantSubject"],case["openerSubject"])
elif action == "case-arm" and not args:
    arm("fresh-case-owner-ready.json","case-ready",case_sha)
elif action in ("bound-read","clean-arm","download-verify"):
    bound, bound_sha = read("fresh-bound.json","bound",dict(basisSha256=case_sha, school=school,
        caseId=case["caseId"],documentId=uuid,objectVersion="pblob:"+uuid,
        digest="1432c6765dea9d78715445ac73e83e158cfc3fce8e9d94db16228c933ef7440b",
        byteLength=exact(70),verdictEvent=r"qa\.same-case\.clean\.original",applicantSubject=case["applicantSubject"],
        openerSubject=case["openerSubject"],custodianSubject=uuid,scannerSubject=uuid,officerSubject=uuid))
    if len({bound[key] for key in ("applicantSubject","openerSubject","custodianSubject","scannerSubject","officerSubject")}) != 5:
        raise ValueError("Custody actors must be distinct.")
    if action == "bound-read" and not args:
        print(*(bound[key] for key in ("caseId","documentId","objectVersion","digest","byteLength","verdictEvent","applicantSubject","openerSubject","custodianSubject","scannerSubject","officerSubject")))
    elif len(args) == 1 and re.fullmatch(digest,args[0]):
        if action == "clean-arm":
            arm("fresh-clean-owner-ready.json","clean-ready",bound_sha,anchor=args[0])
        elif action == "download-verify":
            read("fresh-download.json","download",dict(phaseSha256=bound_sha,anchor=args[0],
                byteLength=exact(70),digest=bound["digest"],status=exact(200)))
        else:
            raise ValueError("Wrong custody phase.")
    else:
        raise ValueError("Missing owner anchor.")
else:
    raise ValueError("Unknown custody phase.")
