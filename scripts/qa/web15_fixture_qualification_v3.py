"""Dedicated, one-use literal fixture-qualified Web15 V3 synthetic gate.

Never changes the ordinary candidate path allowlist. The only fixture exceptions
are the two frozen, independently reviewed files within this exact source tree.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import sys

BASE = '3b902bcc6eabf2b155bfef4cb75e164d56e1960b'
CANDIDATE = '042466f3dc161c0a2efab70f4669b1bd87d862c5'
TREE = '2478f5803d35d8d9c92061b749a7fe3808a4dbe6'
MANIFEST = '.github/qa/web15-fixture-qualification-v3.json'
WORKFLOW = '.github/workflows/web15-fixture-qualification-v3.yml'
GUARD = 'scripts/qa/web15_fixture_qualification_v3.py'
STANDARD = 'scripts/qa/candidate_validation.py'
STANDARD_PIN = '36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30'
PINS = {"apps/web/app/workspace/[schoolId]/inventory-stock/actions.ts":"2d40f23cf5c6b2c66eecaa1f9830292d4c09f70b","apps/web/app/workspace/[schoolId]/inventory-stock/write-form.tsx":"66fa29ba51babd57260bd7fc9b6dd68ff4ad49ff","apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/service-day/page.tsx":"0d25321e1591156588a1832e8061d2900e3fb7b8","apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/service-day/trip-status/page.tsx":"fdc7eeb60238ed334f91cef4655dd4d910440dc8","apps/web/e2e/fixture.mjs":"64ec5b529b15506e6c5e7fd428b59e1d338a5fbf","apps/web/e2e/stock-register.spec.ts":"9d29c141dbf6f1f5b136892302900911affbbcc6","apps/web/e2e/transport-route-service-day-fixture.mjs":"b49fc5fc89b262335d01d2effc9a1d234e73fad7","apps/web/e2e/transport-route-service-day.spec.ts":"6df4486613835b9d8ad63c204681a1b8b27e183d","apps/web/lib/stock-register-api.ts":"0980066d082502d14145976470305314f0373253","apps/web/lib/transport-assigned-trip-status.ts":"93203b4340bec9819ec31e817e605ec147d4dfa8","apps/web/test/stock-code-lookup.test.ts":"e1a468c2cdabce19ed2311c1f76e2c9e5469dc2d","apps/web/test/stock-movement-review.test.ts":"66d172f954ec74808f59f400c2d7054e83bca530","apps/web/test/stock-register.test.ts":"10764ed79f9bc9d513165d5229c0ed3ab7598800","apps/web/test/transport-assigned-recorded-end.test.ts":"66245aed28c85f6b77aaf2eef5d3fbb4de5931c4","apps/web/e2e/accessibility.spec.ts":"a76585fbe680dd9729de97e4f1624602c70daacc"}
PREIMAGES = {"apps/web/app/workspace/[schoolId]/inventory-stock/actions.ts":"d9f4442760c7b58926c5ecd995ecacb991e715c9","apps/web/app/workspace/[schoolId]/inventory-stock/write-form.tsx":"0cfbdf517baefb7e6dec35482fbe1d50f57491ba","apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/service-day/page.tsx":"ed52b8f02ec7e149c71566e93d9cd4b7e453a96e","apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/service-day/trip-status/page.tsx":None,"apps/web/e2e/fixture.mjs":"9a6a5a3533d5c1db491083fc42b9c59d9e0a6cfe","apps/web/e2e/stock-register.spec.ts":"831094dc307f1b58c7624a51ef403e34e28a579e","apps/web/e2e/transport-route-service-day-fixture.mjs":"9b5f96b87d375bf81cef1787d7d9f24105b3ed1e","apps/web/e2e/transport-route-service-day.spec.ts":"b6ef86593a4fe229bf102ee5398259c908080e97","apps/web/lib/stock-register-api.ts":"be0cd96cbf673371b219759040cd3bd4c6fd21c0","apps/web/lib/transport-assigned-trip-status.ts":None,"apps/web/test/stock-code-lookup.test.ts":"bee54535e0b3a75517fd105dfe5195e0b78fd9ad","apps/web/test/stock-movement-review.test.ts":"aed448da06a502c798743d45b76da382ad6f7c9b","apps/web/test/stock-register.test.ts":"22a96efa31cac5acb320c327055d852e6923a525","apps/web/test/transport-assigned-recorded-end.test.ts":"55c3de334dde00f5b9706119d927c174b083174b","apps/web/e2e/accessibility.spec.ts":"56da69de7e8e20fc327aeaad456bea0cb24e57b9"}
RETAINED = {".github/workflows/candidate-validation.yml":"258ee9cce26bcefac84c99204b95e3a1ebec1e5b","scripts/qa/candidate_validation.py":"36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30","scripts/qa/test_candidate_validation.py":"355179661bef556c6dee57cf521d11d1b6cb1237","apps/web/package.json":"9eb017b3b13672246e1de00edd82debee86a65c5","apps/web/package-lock.json":"51535a3376f4187ed718784512eb5eb2185b8383","apps/web/tsconfig.json":"4680cd98bee186f10fa23376b26a0210d6a0ad33","apps/web/next.config.ts":"86dbc45bfa1c3c73687163ee5687303880ddd437","apps/web/playwright.config.ts":"c37df3b7421a1265802e8152a4365217ca93ff1d","apps/web/playwright.guardian-transport-delivery.config.ts":"727b6bbac0865ecc7a625c97006663b06442a328","apps/web/qa-guardian-transport-delivery/race.spec.ts":"056f6269f79f809fe455b418309927acd0b64cde","apps/web/test/guardian-browser-receipt.test.ts":"8802a136a71ce5565986e7595507988d1dd1f27f","apps/web/qa-browser-report-card-live/private-receipt.ts":"282e2e1121acc974ad3c5ac24ac1ad2d8dcbf7cf",".github/workflows/web12-fixture-qualification.yml":"68c49d06d313ca8979687f0d9554fc7c9fffec4b","scripts/qa/web12_fixture_qualification.py":"296306f455164c505aeb9adce01a9319adb034d8",".github/qa/web12-fixture-qualification.json":"37b44c79363b1b012c4980bca43e34a6281f30d7",".github/qa/web14-fixture-qualification-v2.json":"a03d703669b7ee783132c7a0ddaa668161112e90",".github/workflows/web14-fixture-qualification-v2.yml":"083cbe64bbb43eac5fd0425d2559ae23f4c13e10","scripts/qa/web14_fixture_qualification_v2.py":"fdefa58371dc17568fc2f5533d0cbf1949766957"}
MANIFEST_BYTES = "{\"version\":1,\"lane\":\"web15-fixtures-v3\",\"base\":\"3b902bcc6eabf2b155bfef4cb75e164d56e1960b\",\"candidate\":\"042466f3dc161c0a2efab70f4669b1bd87d862c5\",\"tree\":\"2478f5803d35d8d9c92061b749a7fe3808a4dbe6\",\"paths\":[\"apps/web/app/workspace/[schoolId]/inventory-stock/actions.ts\",\"apps/web/app/workspace/[schoolId]/inventory-stock/write-form.tsx\",\"apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/service-day/page.tsx\",\"apps/web/app/workspace/[schoolId]/transport-routes/[routeId]/service-day/trip-status/page.tsx\",\"apps/web/e2e/fixture.mjs\",\"apps/web/e2e/stock-register.spec.ts\",\"apps/web/e2e/transport-route-service-day-fixture.mjs\",\"apps/web/e2e/transport-route-service-day.spec.ts\",\"apps/web/lib/stock-register-api.ts\",\"apps/web/lib/transport-assigned-trip-status.ts\",\"apps/web/test/stock-code-lookup.test.ts\",\"apps/web/test/stock-movement-review.test.ts\",\"apps/web/test/stock-register.test.ts\",\"apps/web/test/transport-assigned-recorded-end.test.ts\",\"apps/web/e2e/accessibility.spec.ts\"]}\n".encode('ascii')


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
    require(set(PINS) == set(PREIMAGES) and len(PINS) == 15)
    expected = {path: 'A' if pin is None else 'M' for path, pin in PREIMAGES.items()}
    require(changed(candidate, BASE, CANDIDATE) == expected)
    require(set(path for path in PINS if path.endswith('.mjs')) ==
            {'apps/web/e2e/fixture.mjs', 'apps/web/e2e/transport-route-service-day-fixture.mjs'})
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
    print('WEB15_V3_EXACT_SOURCE_PASS fifteen literal pins, two reviewed fixture paths, unchanged locked inputs.')


def unit(result):
    raw = checked_bytes(result, 32 * 1024 * 1024).decode('utf-8')
    counts = {}
    for key in ('tests', 'pass', 'fail', 'cancelled', 'skipped', 'todo'):
        matches = re.findall(r'^(?:ℹ|#) '+key+r' ([0-9]+)$', raw, re.MULTILINE)
        require(len(matches) == 1 and len(matches[0]) <= 8)
        counts[key] = int(matches[0])
    require(counts['tests'] > 0 and counts['tests'] == counts['pass']
            and all(counts[k] == 0 for k in ('fail', 'cancelled', 'skipped', 'todo')))
    print(f"WEB15_V3_UNIT_PASS {counts['pass']} passed; zero failures, cancelled, skipped or todo.")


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
    }
    found = set()
    def walk(suite):
        for spec in suite.get('specs', []):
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
    require(found == wanted)
    print(f"WEB15_V3_CHROMIUM_PASS {stats['expected']} expected; zero failed, flaky or skipped; five exact regressions passed.")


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
        sys.exit('Dedicated Web15 V3 fixture qualification rejected; no qualification claim.')


if __name__ == '__main__':
    main()
