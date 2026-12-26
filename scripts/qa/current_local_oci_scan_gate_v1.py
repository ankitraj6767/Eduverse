"""Exact one-use current OCI scan, frozen complete Git objects and source-only changes."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import sys

BASE = '766e55a9959b162595849d4d9eaddf0702a5746e'
BASE_TREE = '5e942cf417a6a50c832baec4c32eaa04dd5c0962'
ACTUAL = '766e55a9959b162595849d4d9eaddf0702a5746e'
ACTUAL_TREE = '5e942cf417a6a50c832baec4c32eaa04dd5c0962'
CANDIDATE = '3f663572bbffe021de731527b0a6f7fc65164a46'
TREE = '65558c895882c1f92e6e84147bd892e40a964906'
MANIFEST = '.github/qa/current-local-oci-scan-v1.json'
WORKFLOW = '.github/workflows/current-local-oci-scan-v1.yml'
GUARD = 'scripts/qa/current_local_oci_scan_gate_v1.py'
STANDARD = 'scripts/qa/candidate_validation.py'
PINS = {"docs/SYNTHETIC_CURRENT_LOCAL_OCI_SCAN.md":"7029cf925efded5dc4ae511223c31b73f1307ef1","scripts/qa/current_local_oci_scan.py":"547b786b11ca50a93ec4630153c2626ced356ad7","scripts/qa/fresh_scanner_bootstrap.py":"a48a159b11702301116b21cc3e0535db79047523","scripts/qa/test_current_local_oci_scan.py":"946ac162e5529d76e0fb3eb9b78d8d3cc8b8763f"}
RETAINED = {"scripts/export-image-source.py":"48fe31940901919d4cf382c3e4fd133cb357e742","scripts/image_build_plan.py":"e0c49580f310053b9bb23e6979eddcf02e8aa4a5","scripts/verify_image_runtime_metadata.py":"2b08024d1b1c025507f4ee170a31bf1a1e5bebf5","scripts/check-synthetic-api-boot4-image-scan.py":"16407225e90b5e1315726d0f0e3632bd5cba09c6","apps/api/Dockerfile":"fb6a29ab1df3789859579decbac27899a6d853ef","apps/api/.dockerignore":"67205fe3d2878702121efa0751b153c3e1c98167","apps/api/pom.xml":"d8e1de38ed01777631a28f1752934518df3f47a7","apps/web/Dockerfile":"e10f55eac23482ae53449c1a6b0cae10e6798d4e","apps/web/.dockerignore":"d50144532b5de2f7b33154d85a8e0c18caf5859e","apps/web/package.json":"9eb017b3b13672246e1de00edd82debee86a65c5","apps/web/package-lock.json":"51535a3376f4187ed718784512eb5eb2185b8383","scripts/qa/candidate_validation.py":"36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30","scripts/qa/test_candidate_validation.py":"355179661bef556c6dee57cf521d11d1b6cb1237"}
MANIFEST_BYTES = "{\"version\":1,\"base\":\"766e55a9959b162595849d4d9eaddf0702a5746e\",\"baseTree\":\"5e942cf417a6a50c832baec4c32eaa04dd5c0962\",\"actual\":\"766e55a9959b162595849d4d9eaddf0702a5746e\",\"actualTree\":\"5e942cf417a6a50c832baec4c32eaa04dd5c0962\",\"candidate\":\"3f663572bbffe021de731527b0a6f7fc65164a46\",\"tree\":\"65558c895882c1f92e6e84147bd892e40a964906\",\"paths\":[\"docs/SYNTHETIC_CURRENT_LOCAL_OCI_SCAN.md\",\"scripts/qa/current_local_oci_scan.py\",\"scripts/qa/fresh_scanner_bootstrap.py\",\"scripts/qa/test_current_local_oci_scan.py\"],\"sourcePins\":{\"docs/SYNTHETIC_CURRENT_LOCAL_OCI_SCAN.md\":\"7029cf925efded5dc4ae511223c31b73f1307ef1\",\"scripts/qa/current_local_oci_scan.py\":\"547b786b11ca50a93ec4630153c2626ced356ad7\",\"scripts/qa/fresh_scanner_bootstrap.py\":\"a48a159b11702301116b21cc3e0535db79047523\",\"scripts/qa/test_current_local_oci_scan.py\":\"946ac162e5529d76e0fb3eb9b78d8d3cc8b8763f\"},\"retainedPins\":{\"scripts/export-image-source.py\":\"48fe31940901919d4cf382c3e4fd133cb357e742\",\"scripts/image_build_plan.py\":\"e0c49580f310053b9bb23e6979eddcf02e8aa4a5\",\"scripts/verify_image_runtime_metadata.py\":\"2b08024d1b1c025507f4ee170a31bf1a1e5bebf5\",\"scripts/check-synthetic-api-boot4-image-scan.py\":\"16407225e90b5e1315726d0f0e3632bd5cba09c6\",\"apps/api/Dockerfile\":\"fb6a29ab1df3789859579decbac27899a6d853ef\",\"apps/api/.dockerignore\":\"67205fe3d2878702121efa0751b153c3e1c98167\",\"apps/api/pom.xml\":\"d8e1de38ed01777631a28f1752934518df3f47a7\",\"apps/web/Dockerfile\":\"e10f55eac23482ae53449c1a6b0cae10e6798d4e\",\"apps/web/.dockerignore\":\"d50144532b5de2f7b33154d85a8e0c18caf5859e\",\"apps/web/package.json\":\"9eb017b3b13672246e1de00edd82debee86a65c5\",\"apps/web/package-lock.json\":\"51535a3376f4187ed718784512eb5eb2185b8383\",\"scripts/qa/candidate_validation.py\":\"36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30\",\"scripts/qa/test_candidate_validation.py\":\"355179661bef556c6dee57cf521d11d1b6cb1237\"},\"feed\":{\"status\":\"active\",\"schemaVersion\":\"v6.1.11\",\"built\":\"2026-12-25T06:20:05Z\",\"path\":\"vulnerability-db_v6.1.11_2026-12-23T00:18:54Z_1798179605.tar.zst\",\"checksum\":\"sha256:a27b96bdfa85905de734d8b433d09028d72a8e1e80caafe4b8c5e8220843db58\"},\"scope\":\"exact local Linux/amd64 OCI scans only; no service, PG, images pushed or production claim\"}\n".encode('ascii')

def require(ok):
    if not ok:
        raise ValueError('exact OCI scan guard rejected')

def checked_bytes(path, limit):
    require(path.is_file() and not path.is_symlink() and 0 < path.stat().st_size <= limit)
    return path.read_bytes()

def hash_blob(raw):
    return hashlib.sha1(f'blob {len(raw)}\0'.encode('ascii') + raw).hexdigest()

def verify(control, candidate):
    standard = control / STANDARD
    require(hash_blob(checked_bytes(standard, 65536)) == RETAINED[STANDARD])
    shared = runpy.run_path(str(standard))
    git, check_root, oid, headers, changed = (shared[k] for k in ('git','check_root','oid','commit_headers','changed'))
    require(control.resolve() != candidate.resolve())
    require(os.environ.get('GITHUB_ACTIONS') == 'true' and os.environ.get('RUNNER_ENVIRONMENT') == 'github-hosted'
        and os.environ.get('RUNNER_OS') == 'Linux' and os.environ.get('GITHUB_EVENT_NAME') == 'push'
        and os.environ.get('GITHUB_REPOSITORY') == 'ankitraj6767/Eduverse'
        and os.environ.get('GITHUB_REF') == 'refs/heads/main'
        and os.environ.get('GITHUB_WORKFLOW_REF') == 'ankitraj6767/Eduverse/'+WORKFLOW+'@refs/heads/main'
        and os.environ.get('GITHUB_RUN_ATTEMPT') == '1'
        and os.environ.get('GITHUB_SHA') == os.environ.get('GITHUB_WORKFLOW_SHA'))
    check_root(control)
    head = oid(control, 'HEAD')
    require(head == os.environ['GITHUB_SHA'])
    _, installed = headers(control, head)
    _, installed_base = headers(control, installed)
    require(installed_base == BASE)
    require(headers(control, BASE)[0] == BASE_TREE and headers(control, ACTUAL)[0] == ACTUAL_TREE)
    require(BASE == ACTUAL and BASE_TREE == ACTUAL_TREE)
    require(changed(control, BASE, installed) == {WORKFLOW:'A',GUARD:'A'})
    require(changed(control, installed, head) == {MANIFEST:'A'})
    require(git(control, 'show', head+':'+MANIFEST) == MANIFEST_BYTES)
    shared['check_push_payload'](checked_bytes(Path(os.environ['GITHUB_EVENT_PATH']),4*1024*1024), installed, head)
    check_root(candidate)
    require(oid(candidate,'HEAD') == CANDIDATE and not git(candidate,'branch','--show-current').strip())
    require(headers(candidate,CANDIDATE) == (TREE,BASE))
    require(changed(candidate,BASE,CANDIDATE) == {path:'A' for path in PINS})
    for path,pin in PINS.items():
        require(not git(candidate,'ls-tree',BASE,'--',path))
    for path,pin in (PINS|RETAINED).items():
        row = git(candidate,'ls-tree',CANDIDATE,'--',path)
        modes = ('100644','100755') if path in RETAINED else ('100644',)
        require(row in tuple(f'{mode} blob {pin}\t{path}\n'.encode('ascii') for mode in modes))
        require(hash_blob(checked_bytes(candidate/path,2*1024*1024)) == pin)
        if path in RETAINED:
            require(git(candidate,'ls-tree',BASE,'--',path) == row)
    for path in (STANDARD,'scripts/qa/test_candidate_validation.py'):
        require(hash_blob(checked_bytes(control/path,65536)) == RETAINED[path])
    ids = []
    for path in ('apps/api','apps/web'):
        value = oid(candidate,BASE+':'+path)
        require(re.fullmatch(r'[0-9a-f]{40}',value) and oid(candidate,CANDIDATE+':'+path) == value
            and oid(control,ACTUAL+':'+path) == value
            and git(candidate,'cat-file','-t',value) == b'tree\n')
        ids.append(value)
    require(not git(control,'status','--porcelain','--untracked-files=all')
        and not git(candidate,'status','--porcelain','--untracked-files=all'))
    print(' '.join(ids))

def unique(pairs):
    result = {}
    for key,value in pairs:
        require(key not in result)
        result[key] = value
    return result

def report(path, code):
    data = json.loads(checked_bytes(path,65536),object_pairs_hook=unique)
    require(set(data) == {'format','scannerVersion','databaseSchema','databaseBuilt','dbPublisherSignatureVerified',
        'scannerChecksumSignatureVerified','scannerNetworkAndSocketSyscallsDenied','components'})
    require(data['format']=='eduverse.synthetic-current-local-oci-scan/v1' and data['scannerVersion']=='0.124.0'
        and data['databaseSchema']=='v6.1.11' and data['databaseBuilt']=='2026-12-25T06:20:05Z'
        and data['dbPublisherSignatureVerified'] is False and data['scannerChecksumSignatureVerified'] is True
        and data['scannerNetworkAndSocketSyscallsDenied'] is True)
    require(type(data['components']) is list and len(data['components'])==2)
    blocking=False
    for component,row in zip(('api','web'),data['components']):
        require(set(row)=={'component','osPackageCoordinates','applicationPackageCoordinates','requiredRuntimeObserved','matchCounts','highCriticalBlocking'})
        require(row['component']==component and row['requiredRuntimeObserved'] is True)
        require(all(type(row[k]) is int and 0<row[k]<=100000 for k in ('osPackageCoordinates','applicationPackageCoordinates')))
        counts=row['matchCounts']
        require(set(counts)=={'unknown','negligible','low','medium','high','critical'}
            and all(type(v) is int and 0<=v<=100000 for v in counts.values()) and sum(counts.values())<=100000)
        blocked=bool(counts['high'] or counts['critical'])
        require(row['highCriticalBlocking'] is blocked)
        blocking = blocking or blocked
    require(code in (0,2) and (code==2)==blocking)
    for row in data['components']:
        counts=row['matchCounts']
        print('OCI_SCAN_AGGREGATE',row['component'],row['osPackageCoordinates'],row['applicationPackageCoordinates'],
              *(counts[k] for k in ('unknown','negligible','low','medium','high','critical')))
    if blocking:
        print('OCI_SCAN_HIGH_CRITICAL_BLOCKED both exact local images observed; no qualification.')
        return 2
    print('OCI_SCAN_LOCAL_THRESHOLD_PASS both exact local images; not production, capacity or general CVE clearance.')
    return 0

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('mode',choices=['verify','report'])
    parser.add_argument('--control',type=Path)
    parser.add_argument('--candidate',type=Path)
    parser.add_argument('--result',type=Path)
    parser.add_argument('--code',type=int)
    args=parser.parse_args()
    try:
        if args.mode=='verify':
            require(args.control is not None and args.candidate is not None and args.result is None and args.code is None)
            verify(args.control,args.candidate)
            return 0
        require(args.result is not None and args.code is not None and args.control is None and args.candidate is None)
        return report(args.result,args.code)
    except Exception:
        print('Exact local OCI qualification refused; no qualification.',file=sys.stderr)
        return 1
if __name__=='__main__':
    sys.exit(main())
