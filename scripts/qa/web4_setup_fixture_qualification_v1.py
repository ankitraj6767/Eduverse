"""One-use literal Web4 private setup review fixture qualification; never widens standard path admission."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import sys

BASE = 'e99a4016e498a11315eb664efc70fbd2217bf0d2'
CANDIDATE = '10e3887843a632d25e3ef691d256c23a8b951d74'
TREE = 'dea30b5fcbb2a42a471f6e63425f4f463b2831a9'
MANIFEST = '.github/qa/web4-setup-fixture-qualification-v1.json'
WORKFLOW = '.github/workflows/web4-setup-fixture-qualification-v1.yml'
GUARD = 'scripts/qa/web4_setup_fixture_qualification_v1.py'
STANDARD = 'scripts/qa/candidate_validation.py'
STANDARD_PIN = '36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30'
PINS = {"apps/web/app/workspace/[schoolId]/setup-review/page.tsx":"a1d9477a352c1b62c9e54d8d99f75c7ff1c64b7e","apps/web/e2e/fixture.mjs":"b164560e4570570b0e8d74c3e77cf2eaaac2a9d2","apps/web/lib/school-setup-review-api.ts":"76872ba9dc693a4a6c8feedbba70d63cade5798d","apps/web/test/school-setup-review.test.ts":"1ecc42aee2a3e65b73ca131d8976c999bee017cb"}
PREIMAGES = {"apps/web/app/workspace/[schoolId]/setup-review/page.tsx":"b1ab65f8717bfeee3bfa4fe7e664387c2de9f296","apps/web/e2e/fixture.mjs":"64ec5b529b15506e6c5e7fd428b59e1d338a5fbf","apps/web/lib/school-setup-review-api.ts":"63488e48e6aab4245200c1f5b147e80092b603b1","apps/web/test/school-setup-review.test.ts":"b614e5595ca401bf310f50e40a752da30ece120e"}
RETAINED = {".github/qa/web12-fixture-qualification.json":"37b44c79363b1b012c4980bca43e34a6281f30d7",".github/qa/web14-fixture-qualification-v2.json":"a03d703669b7ee783132c7a0ddaa668161112e90",".github/qa/web15-fixture-qualification-v3.json":"127c6614d277dee3a971a28a51ed60b5c21d7898",".github/workflows/candidate-validation.yml":"258ee9cce26bcefac84c99204b95e3a1ebec1e5b",".github/workflows/web12-fixture-qualification.yml":"68c49d06d313ca8979687f0d9554fc7c9fffec4b",".github/workflows/web14-fixture-qualification-v2.yml":"083cbe64bbb43eac5fd0425d2559ae23f4c13e10",".github/workflows/web15-fixture-qualification-v3.yml":"194f71103001029dd1f81d9b658700701f1d7ffb","apps/web/e2e/academic-rollover-fixture.mjs":"59f35a2365d2959c71ae6ba3be53c200b9ba1cdc","apps/web/e2e/campus-directory-fixture.mjs":"4198b8d52047735ad0a6998fbd89f32fb2f65746","apps/web/e2e/homepage-cms-fixture.mjs":"a979e5f7658ab9a1b7d146aa789a33950e76f3f8","apps/web/e2e/school-setup-scope.spec.ts":"6166f037e8581404b931caa8f6804d58d444a8ce","apps/web/lib/academic-view.ts":"55641ce7e988586de1c8026d4810b718d8332950","apps/web/lib/api.ts":"26144479a6b280cbb779635e5cfb14ea9e57143e","apps/web/lib/contracts.ts":"503a9c5c97ef731759c2b9fa9205f9d3caa73513","apps/web/lib/custom-page-private-wire.ts":"1cc254dc640746f27b68f55669e69caf24ecc50a","apps/web/lib/exam-contracts.ts":"1c80cfda1f0777fb6b513d613052cd9e7de65731","apps/web/lib/fee-plan-contracts.ts":"4a18db0a41e3fbbc070a922447570259b4110593","apps/web/lib/grading-scale-contracts.ts":"e6b3532e8076b52a7b2cda10af6c4b68e9aa9058","apps/web/lib/school-setup-review-contracts.ts":"6f13f87977624a1257ac08e0bfbf5a05336b9881","apps/web/next.config.ts":"86dbc45bfa1c3c73687163ee5687303880ddd437","apps/web/package-lock.json":"51535a3376f4187ed718784512eb5eb2185b8383","apps/web/package.json":"9eb017b3b13672246e1de00edd82debee86a65c5","apps/web/playwright.config.ts":"c37df3b7421a1265802e8152a4365217ca93ff1d","apps/web/playwright.guardian-transport-delivery.config.ts":"727b6bbac0865ecc7a625c97006663b06442a328","apps/web/qa-browser-report-card-live/private-receipt.ts":"282e2e1121acc974ad3c5ac24ac1ad2d8dcbf7cf","apps/web/qa-guardian-transport-delivery/race.spec.ts":"056f6269f79f809fe455b418309927acd0b64cde","apps/web/test/guardian-browser-receipt.test.ts":"8802a136a71ce5565986e7595507988d1dd1f27f","apps/web/tsconfig.json":"4680cd98bee186f10fa23376b26a0210d6a0ad33","scripts/qa/candidate_validation.py":"36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30","scripts/qa/test_candidate_validation.py":"355179661bef556c6dee57cf521d11d1b6cb1237","scripts/qa/web12_fixture_qualification.py":"296306f455164c505aeb9adce01a9319adb034d8","scripts/qa/web14_fixture_qualification_v2.py":"fdefa58371dc17568fc2f5533d0cbf1949766957","scripts/qa/web15_fixture_qualification_v3.py":"ee0edd80628dae274cf358fad13640a26a7682db"}
MANIFEST_BYTES = "{\"version\":1,\"lane\":\"web4-setup-fixture-qualification-v1\",\"base\":\"e99a4016e498a11315eb664efc70fbd2217bf0d2\",\"candidate\":\"10e3887843a632d25e3ef691d256c23a8b951d74\",\"tree\":\"dea30b5fcbb2a42a471f6e63425f4f463b2831a9\",\"paths\":[\"apps/web/app/workspace/[schoolId]/setup-review/page.tsx\",\"apps/web/e2e/fixture.mjs\",\"apps/web/lib/school-setup-review-api.ts\",\"apps/web/test/school-setup-review.test.ts\"]}\n".encode('ascii')


def require(condition):
    if not condition:
        raise ValueError('literal qualification guard rejected')


def checked_bytes(path, limit):
    require(path.is_file() and not path.is_symlink() and 0 < path.stat().st_size <= limit)
    return path.read_bytes()


def hash_blob(raw):
    return hashlib.sha1(f'blob {len(raw)}\0'.encode('ascii') + raw).hexdigest()


def verify(control, candidate):
    # Reuse the unchanged exact standard verifier primitives only. Never
    # call or alter its general path admission function.
    standard = control / STANDARD
    require(hash_blob(checked_bytes(standard, 65536)) == STANDARD_PIN)
    shared = runpy.run_path(str(standard))
    git, check_root, oid, headers, changed = (
        shared[key] for key in ('git', 'check_root', 'oid', 'commit_headers', 'changed'))
    require(control.resolve() != candidate.resolve())
    require(os.environ.get('GITHUB_ACTIONS') == 'true'
            and os.environ.get('RUNNER_ENVIRONMENT') == 'github-hosted'
            and os.environ.get('RUNNER_OS') == 'Linux'
            and os.environ.get('GITHUB_EVENT_NAME') == 'push'
            and os.environ.get('GITHUB_REPOSITORY') == 'ankitraj6767/Eduverse'
            and os.environ.get('GITHUB_REF') == 'refs/heads/main'
            and os.environ.get('GITHUB_WORKFLOW_REF') ==
                'ankitraj6767/Eduverse/'+WORKFLOW+'@refs/heads/main'
            and os.environ.get('GITHUB_RUN_ATTEMPT') == '1'
            and os.environ.get('GITHUB_SHA') == os.environ.get('GITHUB_WORKFLOW_SHA'))
    check_root(control)
    head = oid(control, 'HEAD')
    require(head == os.environ.get('GITHUB_SHA'))
    _, installed = headers(control, head)
    _, installed_base = headers(control, installed)
    require(installed_base == BASE)
    require(changed(control, BASE, installed) == {WORKFLOW: 'A', GUARD: 'A'})
    require(changed(control, installed, head) == {MANIFEST: 'A'})
    require(git(control, 'show', head + ':' + MANIFEST) == MANIFEST_BYTES)
    event_path = Path(os.environ['GITHUB_EVENT_PATH'])
    shared['check_push_payload'](checked_bytes(event_path, 4 * 1024 * 1024), installed, head)

    check_root(candidate)
    require(oid(candidate, 'HEAD') == CANDIDATE
            and not git(candidate, 'branch', '--show-current').strip())
    require(headers(candidate, CANDIDATE) == (TREE, BASE))
    require(set(PINS) == set(PREIMAGES) and len(PINS) == 4)
    expected = {path: 'A' if pin is None else 'M' for path, pin in PREIMAGES.items()}
    require(changed(candidate, BASE, CANDIDATE) == expected)
    require(set(path for path in PINS if path.endswith('.mjs')) ==
            {'apps/web/e2e/fixture.mjs'})
    for path, pin in PREIMAGES.items():
        row = git(candidate, 'ls-tree', BASE, '--', path)
        require(row == (b'' if pin is None else f'100644 blob {pin}\t{path}\n'.encode('ascii')))
    for path, pin in (PINS | RETAINED).items():
        require(git(candidate, 'ls-tree', CANDIDATE, '--', path) ==
                f'100644 blob {pin}\t{path}\n'.encode('ascii'))
        require(hash_blob(checked_bytes(candidate / path, 2 * 1024 * 1024)) == pin)
        if path in RETAINED:
            require(git(candidate, 'ls-tree', BASE, '--', path) ==
                    f'100644 blob {pin}\t{path}\n'.encode('ascii'))
    for path in (STANDARD, 'scripts/qa/test_candidate_validation.py'):
        require(hash_blob(checked_bytes(control / path, 65536)) == RETAINED[path])
    require(not git(control, 'status', '--porcelain', '--untracked-files=all')
            and not git(candidate, 'status', '--porcelain', '--untracked-files=all'))
    print('WEB4_SETUP_V1_EXACT_SOURCE_PASS four literal pins, one exact reviewed fixture path, unchanged locked inputs.')


def unit(result):
    raw = checked_bytes(result, 32 * 1024 * 1024).decode('utf-8')
    counts = {}
    for key in ('tests', 'pass', 'fail', 'cancelled', 'skipped', 'todo'):
        matches = re.findall(r'^(?:ℹ|#) '+key+r' ([0-9]+)$', raw, re.MULTILINE)
        require(len(matches) == 1 and len(matches[0]) <= 8)
        counts[key] = int(matches[0])
    require(counts['tests'] > 0 and counts['tests'] == counts['pass']
            and all(counts[k] == 0 for k in ('fail', 'cancelled', 'skipped', 'todo')))
    print(f"WEB4_SETUP_V1_UNIT_PASS {counts['pass']} passed; zero failures, cancelled, skipped or todo.")


def browser(result):
    data = json.loads(checked_bytes(result, 32 * 1024 * 1024))
    stats = data['stats']
    require(type(stats) is dict and type(stats.get('expected')) is int and stats['expected'] == 413
            and all(type(stats.get(key)) is int and stats[key] == 0
                    for key in ('unexpected', 'flaky', 'skipped')))
    # Check that the literal new end-user regressions were collected and
    # expected, with no retry. Entire ordinary suite is still required.
    wanted = {
        'management-only changes never request protected inventory and observe the exact movement without resubmission',
        'a lost current manage grant suppresses an exact observed movement and never retries the write',
        'assigned supervisor opens only the exact current trip metadata and wrong state is unavailable',
        'late selected-route revocation is not masked by a still-assigned peer route; old started trip stays unavailable after regrant',
        'academic and attendance screens reflow and keep named controls keyboard accessible',
        'signed setup review keeps private configuration and grants separate across three schools',
    }
    found = set()
    total = 0
    def walk(suite):
        nonlocal total
        for spec in suite.get('specs', []):
            for item in spec.get('tests', []):
                total += 1
                require(item.get('status') == 'expected' and item.get('expectedStatus') == 'passed')
                results = item.get('results')
                require(type(results) is list and len(results) == 1 and results[0].get('status') == 'passed' and results[0].get('retry') == 0)
            if spec.get('title') in wanted:
                require(spec.get('ok') is True and spec['title'] not in found)
                tests = spec.get('tests')
                require(type(tests) is list and len(tests) == 1 and tests[0].get('status') == 'expected'
                        and tests[0].get('expectedStatus') == 'passed')
                results = tests[0].get('results')
                require(type(results) is list and len(results) == 1 and results[0].get('status') == 'passed'
                        and results[0].get('retry') == 0)
                found.add(spec['title'])
        for child in suite.get('suites', []):
            walk(child)
    for suite in data['suites']:
        walk(suite)
    require(found == wanted and total == 413)
    print(f"WEB4_SETUP_V1_CHROMIUM_PASS {stats['expected']} expected; zero failed, flaky or skipped; six exact regressions passed.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=['verify', 'unit', 'browser'])
    parser.add_argument('--control', type=Path)
    parser.add_argument('--candidate', type=Path)
    parser.add_argument('--result', type=Path)
    args = parser.parse_args()
    try:
        if args.mode == 'verify':
            require(args.control is not None and args.candidate is not None and args.result is None)
            verify(args.control, args.candidate)
        else:
            require(args.result is not None and args.control is None and args.candidate is None)
            (unit if args.mode == 'unit' else browser)(args.result)
    except Exception:
        sys.exit('Dedicated Web4 setup fixture qualification rejected; no qualification claim.')


if __name__ == '__main__':
    main()
