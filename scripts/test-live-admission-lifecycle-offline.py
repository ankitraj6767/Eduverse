#!/usr/bin/env python3
"""Exact V101–V104 tracked Bash runner contract; emulates only offline boundaries.

Run: python3 -I -B scripts/test-live-admission-lifecycle-offline.py
No PostgreSQL, Keycloak, Docker, HTTP, or acceptance runner is loaded. Update
the Bash SHA-256 pin only alongside independent review of that tracked helper.
"""
from pathlib import Path
import subprocess
import tempfile
import unittest

# Exact tracked fixture runner, verified by the sandboxed Bash driver.
helper = Path(__file__).resolve().parent / 'lib/live-admission-lifecycle.sh'

BASH_DRIVER = r'''#!/bin/bash
# Fake the three boundary calls: seed/audit DB, disposable token mint, and Node.
# Exercise the real exact Bash helper functions and their subprocess/TAP logic.
set -euo pipefail
[[ $# == 2 ]]
scenario=$1
helper=$2
sha=6059a19ff0a2472ba195095c9050fffeddfe47ac1c64a931be0b3b298e810298
[[ $(/usr/bin/sha256sum "$helper") == "$sha  $helper" ]]
source "$helper"
repo="$PWD/fake-repo"
web="$repo/apps/web"
tmp="$PWD/private"
trace="$PWD/trace"
mode=admission-lifecycle
api_port=8080
kc_port=8081
registrar=3a900000-0000-4000-8000-000000000001
operator=3a900000-0000-4000-8000-000000000002
publisher_model=3a900000-0000-4000-8000-000000000003
guardian_model=3a900000-0000-4000-8000-000000000004
student_model=3a900000-0000-4000-8000-000000000005
learner_model=3a900000-0000-4000-8000-000000000006
# Sentinel only. Neither this driver nor the sourced helper sends it any signal.
pids=(999999)
node_bin="$PWD/emulated-node"
export EDUVERSE_UNRELATED_UNIT_SENTINEL=must-not-reach-phase-child
export KEYCLOAK_BOOTSTRAP_ADMIN_PASSWORD='' EDUVERSE_SMOKE_PASSWORD='' EDUVERSE_SMOKE_INVITE_PASSWORD=''
export EDUVERSE_SMOKE_OPERATOR_PASSWORD='' EDUVERSE_SMOKE_OWNER_PASSWORD=''

die() {
  printf 'stopped\n' >> "$trace"
  [[ ${#pids[@]} -eq 1 && ${pids[0]} == 999999 ]] || { printf 'bad-pid-slot\n' >> "$trace"; exit 90; }
  printf '%s\n' "$*" >&2
  exit 73
}

# Override fake mint and otherwise permit only the exact reviewed fake Node process.
timeout() {
  [[ $1 == -k && $2 == 3s && $3 =~ ^[0-9]+s$ ]] || exit 93
  if [[ $4 == python3 && $5 == -I && $6 == "$repo/scripts/lib/live-report-card-fixtures.py" && $7 == "$tmp/lifecycle-signers.json" && $# == 7 ]]; then
    printf 'mint-five\n' >> "$trace"
    [[ $scenario != mint-fail ]] || return 4
    local five="$student_model"
    if [[ $scenario == duplicate-five ]]; then five="$guardian_model"; fi
    printf '%s %s %s %s %s\n' "$registrar" "$operator" "$publisher_model" "$guardian_model" "$five"
  elif [[ $4 == python3 && $5 == -I && $6 == "$repo/scripts/lib/live-admission-homework-learner.py" && $7 == "$tmp/lifecycle-learner.json" && $# == 7 ]]; then
    printf 'mint-six\n' >> "$trace"
    if [[ $scenario == duplicate-six ]]; then printf '%s\n' "$guardian_model"; else printf '%s\n' "$learner_model"; fi
  elif [[ $4 == env && $5 == -i && $* == *" $node_bin --test --test-concurrency=1 --test-reporter=tap "* ]]; then
    command /usr/bin/timeout "$@"
  else
    exit 94
  fi
}

seed() {
  [[ ${seed_timeout:-} =~ ^[0-9]+s$ ]] || return 91
  local input
  input="$(/usr/bin/cat)"
  case "$input" in
    seed:V101) printf 'seed-V101\n' >> "$trace"; [[ $# == 8 ]];;
    seed:V102) printf 'seed-V102\n' >> "$trace"; [[ $# == 0 && $scenario != seed-fail-V102 ]];;
    seed:V103) printf 'seed-V103\n' >> "$trace"; [[ $# == 2 && $2 == "learner_subject=$learner_model" ]];;
    'select public.qa_v101_admission_invoice_bridge_audit();')
      printf 'audit-V101\n' >> "$trace"; printf 'unchanged\n';;
    'select public.qa_v102_admission_invoice_continuity_audit();')
      printf 'audit-V102\n' >> "$trace";
      case "$scenario" in
       audit-mismatch-V102) printf 'changed\n';;
       audit-duplicate-V102) printf 'unchanged\nunchanged\n';;
       audit-error-V102) return 4;;
       *) printf 'unchanged\n';;
      esac;;
    'select public.qa_v103_admission_homework_continuity_audit();')
      printf 'audit-V103\n' >> "$trace"; printf 'unchanged\n';;
    seed:V104) printf 'seed-V104\n' >> "$trace"; [[ $# == 0 && $scenario != seed-fail-V104 ]];;
    'select public.qa_v104_admission_exam_report_continuity_audit();')
      local phase=1
      phase=$(awk '/^audit-V104$/ { n++ } END { print n+1 }' "$trace")
      printf 'audit-V104\n' >> "$trace"
      if [[ $scenario == audit-changed-V104-$phase ]]; then printf 'changed\n'; else printf 'unchanged\n'; fi;;
    *) return 92;;
  esac
}

if [[ $scenario == clock-cutoff ]]; then
  # Real budget arithmetic, a deterministic stopped clock fixture (no sleep or new TTL).
  chain_deadline=$((SECONDS + 7))
  admission_lifecycle_budget 12 > "$PWD/budget.log"
  exit 95
fi
if [[ $scenario == wrong-port ]]; then api_port=18080; fi
admission_lifecycle_active_report() {
  [[ ${legacy:-} == "$tmp/lifecycle-signers.json" ]] || exit 96
  printf 'active-report-delegated\n' >> "$trace"
  [[ $scenario != active-fail ]]
}
case "$scenario" in
  active-*) include_active_report=true; include_report_release=true; include_report_pdf_v1=true;;
  report-only|seed-fail-V104|pdf-timeout) include_report_release=true;;
  pdf-*|audit-changed-V104-*) include_report_release=true; include_report_pdf_v1=true;;
esac
report_pdf_v1_font_dir="$tmp/report-fonts"
report_pdf_v1_spec="$tmp/pdf-v1-fixture/apps/web/qa-admission-exam-report-continuity-live/same-learner-v1-pdf.test.mjs"
if [[ $scenario == pdf-wrong-fonts ]]; then report_pdf_v1_font_dir="$tmp/lookalike"; fi
if [[ $scenario == pdf-wrong-spec ]]; then report_pdf_v1_spec="$web/lookalike.test.mjs"; fi
run_admission_lifecycle
if [[ $scenario == pdf-timeout ]]; then
  # Re-enter only the PDF helper with a deterministic remaining budget.
  include_report_pdf_v1=true
  chain_deadline=$((SECONDS + 87))
  admission_lifecycle_report_pdf_v1
fi
[[ ${#pids[@]} -eq 1 && ${pids[0]} == 999999 ]]
printf 'done\n' >> "$trace"
'''

EMULATED_NODE = r'''#!/usr/bin/python3
"""Deliberate offline boundary substitute; no test files, credentials or network accessed."""
import os
from pathlib import Path
import sys

work=Path(__file__).resolve().parent
spec=sys.argv[4:]
if sys.argv[1:4]!=['--test','--test-concurrency=1','--test-reporter=tap'] or len(spec)!=1:
    raise SystemExit(97)
paths={
 'V101': ('qa-admission-invoice-bridge-live/lineage.test.mjs',
       ['EDUVERSE_SMOKE_ADMISSION_INVOICE_BRIDGE_FIXTURE']),
 'V102': ('qa-admission-invoice-continuity-live/historical.test.mjs',
       ['EDUVERSE_SMOKE_ADMISSION_INVOICE_CONTINUITY_FIXTURE']),
 'V103': ('qa-admission-homework-continuity-live/retained-source.test.mjs',
       ['EDUVERSE_SMOKE_ADMISSION_HOMEWORK_PRIOR_FIXTURE','EDUVERSE_SMOKE_ADMISSION_HOMEWORK_LEARNER_FIXTURE']),
 'V104': ('qa-admission-exam-report-continuity-live/retained-source.test.mjs',
       ['EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_PRIOR_FIXTURE','EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_LEARNER_FIXTURE']),
}
for phase,(suffix,names) in paths.items():
    if spec==[str(work/'fake-repo/apps/web'/suffix)]:
        break
else:
    if spec==[str(work/'private/pdf-v1-fixture/apps/web/qa-admission-exam-report-continuity-live/same-learner-v1-pdf.test.mjs')]:
        phase,names='V104_PDF',[]
    else:
        raise SystemExit(98)
items={k:v for k,v in os.environ.items() if k not in ('PATH','LANG','HOME','TMPDIR','LC_CTYPE','PWD')}
expected={name:str(work/'private'/('lifecycle-learner.json' if name.endswith('_LEARNER_FIXTURE') else 'lifecycle-signers.json'))
          for name in names}
if phase=='V104_PDF':
    expected={'EDUVERSE_SMOKE_V104_PDF_OPT_IN':'1','EDUVERSE_SMOKE_V104_PDF_WORKSPACE':str(work/'private')}
if items!=expected:
    raise SystemExit(99)
with (work/'trace').open('a') as trace:
    trace.write(f'test-{phase}\n')

scenario=(work/'scenario').read_text()
count=2 if phase=='V101' else 1
if (scenario,phase) in [('node-fail-V102','V102'),('pdf-node-fail','V104_PDF')]:
    raise SystemExit(5)
print('TAP version 13')
for label,value in {
    'tests':count,'pass':count,'fail':0,'cancelled':0,
    'skipped':int((scenario,phase) in [('skipped-V101','V101'),('pdf-tap-skip','V104_PDF')]),'todo':0,
}.items():
    print(f'# {label} {value}')
    if label=='pass' and scenario=='duplicate-tap-V102' and phase=='V102':
        print(f'# {label} {value}')
'''

prefix=['mint-five','seed-V101','test-V101','audit-V101',
        'seed-V102','test-V102','audit-V102']
expected_pass=prefix+['mint-six','seed-V103','test-V103','audit-V103','done']

retained=expected_pass[:-1]+['seed-V104','test-V104','audit-V104']
pdf=retained+['audit-V104','test-V104_PDF','audit-V104']
v104_messages=[
    'Admission lifecycle V104: 1 passed; owner audit unchanged.',
    'Admission lifecycle V104 PDF v1: 1 passed; both owner audits unchanged.',
]

class ExactTrackedV101toV104(unittest.TestCase):
 def case(self, scenario, trace, rc=73, error=None):
    with tempfile.TemporaryDirectory(prefix='eduverse-v101-v103-unit.') as directory:
        w=Path(directory)
        (w/'private').mkdir(mode=0o700)
        (w/'trace').touch(mode=0o600)
        (w/'scenario').write_text(scenario)
        emulated=w/'emulated-node'
        emulated.write_text(EMULATED_NODE)
        emulated.chmod(0o500)
        for version, name in {"V101":"invoice-bridge","V102":"invoice-continuity","V103":"homework-continuity","V104":"exam-report-continuity"}.items():
            f=w/'fake-repo/infra/postgres'/f'live-admission-{name}.sql'
            f.parent.mkdir(parents=True,exist_ok=True)
            f.write_text('seed:'+version+'\n')
        script=w/'drive.sh'
        script.write_text(BASH_DRIVER)
        r=subprocess.run(['/bin/bash',str(script),scenario,str(helper)],cwd=w,
            env={'PATH':'/usr/bin:/bin','HOME':str(w),'LC_ALL':'C.UTF-8','TMPDIR':str(w)},
            text=True,capture_output=True,check=False,timeout=10)
        self.assertEqual(r.returncode,rc,(scenario,r.stderr))
        self.assertEqual((w/'trace').read_text().splitlines(),trace)
        if scenario in ('report-only','pdf-success'):
            self.assertEqual(r.stdout.splitlines()[3:],v104_messages[:1 if scenario=='report-only' else 2])
        else:
            self.assertNotIn(v104_messages[1],r.stdout)
        if 'seed-V104' not in trace:
            self.assertNotIn('V104',r.stdout+r.stderr)
        if error:
            self.assertIn(error,r.stderr)
        if rc:
            if 'audit-V103' not in trace:
                self.assertNotIn('V103: 1 passed',r.stdout)
        elif scenario=='active-success':
            self.assertEqual(r.stdout.splitlines(),['Admission lifecycle V101: 2 passed; owner audit unchanged.'])
        else:
            self.assertEqual(r.stdout.splitlines()[:3],[
                'Admission lifecycle V101: 2 passed; owner audit unchanged.',
                'Admission lifecycle V102: 1 passed; owner audit unchanged.',
                'Admission lifecycle V103: 1 passed; owner audit unchanged.',
            ])

 def test_complete_order_of_explicit_owner_and_actor_gates(self):
    self.case('success',expected_pass,0)
 def test_reject_wrong_api_port_before_any_fixture(self):
    self.case('wrong-port',['stopped'],error='incorrect admission lifecycle runner mode or ports')
 def test_reject_ambiguous_starting_signer_identity(self):
    self.case('duplicate-five',['mint-five','stopped'],error='requires five independent starting actors')
 def test_mint_error_never_enters_seed(self):
    self.case('mint-fail',['mint-five','stopped'],error='could not mint')
 def test_failed_v102_seed_never_starts_phase_test(self):
    self.case('seed-fail-V102',prefix[:5]+['stopped'],error='V102 protected fixture failed')
 def test_duplicate_v102_tap_totals_stop_before_owner_or_later_stage(self):
    self.case('duplicate-tap-V102',prefix[:6]+['stopped'],error='V102 TAP counts incomplete')
 def test_v101_skip_is_not_a_pass(self):
    self.case('skipped-V101',prefix[:3]+['stopped'],error='V101 TAP counts incomplete')
 def test_node_failure_reaps_just_its_own_pid_before_stop(self):
    self.case('node-fail-V102',prefix[:6]+['stopped'],error='V102 signed test failed')
 def test_v102_owner_mismatch_stop_before_sixth_actor(self):
    self.case('audit-mismatch-V102',prefix+['stopped'],error='V102 protected snapshot changed')
 def test_v102_owner_duplicate_receipt_is_not_exact(self):
    self.case('audit-duplicate-V102',prefix+['stopped'],error='V102 protected snapshot changed')
 def test_v102_owner_nonzero_exit_is_not_a_pass(self):
    self.case('audit-error-V102',prefix+['stopped'],error='V102 owner audit failed')
 def test_reused_sixth_actor_stop_before_homework_seed(self):
    self.case('duplicate-six',prefix+['mint-six','stopped'],error='not a distinct sixth actor')
 def test_deadline_reserve_guard_refuses(self):
    self.case('clock-cutoff',['stopped'],error='signer window ended')

 def test_active_report_delegates_after_v101_not_into_historical_path(self):
    with self.subTest(result='success'):
        self.case('active-success',prefix[:4]+['active-report-delegated','done'],0)
    with self.subTest(result='failure'):
        self.case('active-fail',prefix[:4]+['active-report-delegated'],1)
 def test_report_release_only_never_enters_pdf(self):
    self.case('report-only',retained+['done'],0)
 def test_pdf_requires_pre_and_post_owner_audits_in_order(self):
    self.case('pdf-success',pdf+['done'],0)
 def test_v104_seed_failure_never_starts_report_phase(self):
    self.case('seed-fail-V104',retained[:-2]+['stopped'],error='V104 protected fixture failed')
 def test_report_owner_change_never_enters_pdf(self):
    self.case('audit-changed-V104-1',retained+['stopped'],error='V104 protected snapshot changed')
 def test_pdf_pre_audit_change_never_loads_node(self):
    self.case('audit-changed-V104-2',pdf[:-2]+['stopped'],error='V104_PDF_PRE protected snapshot changed')
 def test_pdf_post_audit_change_does_not_certify_pdf(self):
    self.case('audit-changed-V104-3',pdf+['stopped'],error='V104_PDF_POST protected snapshot changed')
 def test_pdf_failure_and_reap_do_not_run_post_audit(self):
    self.case('pdf-node-fail',pdf[:-1]+['stopped'],error='V104_PDF signed test failed')
 def test_pdf_tap_skip_is_not_a_pass(self):
    self.case('pdf-tap-skip',pdf[:-1]+['stopped'],error='V104_PDF TAP counts incomplete')
 def test_pdf_requires_explicit_private_paths(self):
    for scenario in ('pdf-wrong-fonts','pdf-wrong-spec'):
        with self.subTest(scenario=scenario):
            self.case(scenario,retained+['stopped'],error='incorrect same-stack first report PDF opt-in')
 def test_pdf_never_extends_existing_signer_window(self):
    self.case('pdf-timeout',retained+['stopped'],error='not enough original signer time remains')

if __name__=='__main__':
 unittest.main(verbosity=2)
