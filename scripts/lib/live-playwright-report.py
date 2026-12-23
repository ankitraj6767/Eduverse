"""Read a private Playwright 1.65 JSON report; output only safe fixed diagnostics."""
import json
import os
import sys

_MAX_REPORT_BYTES = 8 << 20
_STATS = ("expected", "unexpected", "skipped", "flaky")
_CASES = (
    ("registration.spec.ts", "a synthetic registrar signs in through Keycloak and creates a tenant-scoped student",
     "registrar"),
    ("platform.spec.ts", "synthetic platform operator provisions a private tenant and its verified owner claims access",
     "platform"),
    ("applicant.spec.ts", "verified applicant submits a configured private application without school membership",
     "applicant"),
    ("auth-boundaries.spec.ts", "real JWT validation and tenant resource checks reject unauthenticated and mis-scoped writes",
     "auth-boundaries"),
)
_UNEXPECTED = {"failed": "failed", "timedOut": "timed-out", "interrupted": "interrupted"}
_REGISTRAR_CHECKPOINTS = (
    "public-schools", "school-sign-in", "signed-workspace", "create-student",
    "academic-placement", "attendance", "module-controls", "admissions",
    "admission-review", "admission-accept", "admission-enrollment-submit",
    "admission-enrollment-confirmation", "admission-enrollment-readback",
    "admission-enrollment-learner-navigation", "invitations",
)
_PLATFORM_CHECKPOINTS = (
    "body-entered", "context-ready", "initial-navigation", "auth-control",
    "identity-form", "keycloak-submit", "signed-view", "operator-access",
    "provision-private-tenant", "rotate-owner-invitation", "owner-sign-in",
    "owner-invitation-rejection", "owner-invitation-claim", "owner-workspace",
)

_APPLICANT_ATTENDANCE = "attendance-for-recorded-admission-placement"
_APPLICANT_GUARDIAN = "guardian-invitation-and-recorded-attendance"
_APPLICANT_REPORT_CHILDREN = (
    "released-reports-for-the-same-newly-enrolled-child",
    "released-reports-deny-unlinked-child-and-cross-school",
)


def _file_match(value, filename):
    # Playwright 1.65.1 config rootDir is the canonical testDir e2e-live.
    # It reports an exact relative filename, never an absolute path or suffix.
    return type(value) is str and value == filename


def _status(test):
    if type(test) is not dict or test.get("expectedStatus") not in ("passed", "skipped"):
        return None
    status, attempts = test.get("status"), test.get("results")
    if type(status) is not str or status not in _STATS or type(attempts) is not list or len(attempts) > 4:
        return None
    if not all(type(r) is dict and type(r.get("status")) is str and
               r["status"] in ("passed", "failed", "timedOut", "interrupted", "skipped") for r in attempts):
        return None
    if status == "skipped":
        return status, "skipped"
    if not attempts or test["expectedStatus"] != "passed":
        return None
    last = attempts[-1]["status"]
    if status == "flaky" and len(attempts) > 1 and last == "passed":
        return status, "flaky"
    if status == "expected" and last == "passed":
        return status, "passed"
    if status == "unexpected" and last in _UNEXPECTED:
        return status, _UNEXPECTED[last]
    return None



def _ordered_checkpoints(test, checkpoints):
    # Playwright 1.65.1 includes explicit test.step results only. Consume a
    # complete ordered prefix of these top-level exact markers on last attempt;
    # never render developer-supplied titles, descendants, or any error detail.
    steps = test["results"][-1].get("steps", [])
    if type(steps) is not list or len(steps) > len(checkpoints):
        return "localization unavailable"
    last_complete = "none-recorded"
    first_incomplete = "none-recorded"
    for i, step in enumerate(steps):
        label = checkpoints[i]
        if (type(step) is not dict or step.get("title") != "diag:" + label
                or type(step.get("duration")) is not int or step["duration"] < -1
                or step.get("steps", []) != []):
            return "localization unavailable"
        # Default complete results omit error. An open step has duration -1.
        # Merely check presence, never inspect or stringify the error value.
        if "error" in step or step["duration"] == -1:
            if i != len(steps) - 1:
                return "localization unavailable"
            first_incomplete = label
        else:
            last_complete = label
    return f"last complete {last_complete}; first incomplete {first_incomplete}"


def _applicant_checkpoints(test):
    # The applicant has a fixed, two-level marker tree unlike the other cases.
    # Do not render input text or recurse into unknown/extra steps.
    steps = test["results"][-1].get("steps", [])
    if steps == []:
        return None
    if type(steps) is not list or len(steps) not in (1, 2):
        return "localization unavailable"

    def marker(step, label, allow_children=False):
        if (type(step) is not dict or step.get("title") != "diag:" + label
                or type(step.get("duration")) is not int or step["duration"] < -1
                or (not allow_children and step.get("steps", []) != [])):
            return None
        return "error" in step or step["duration"] == -1

    attendance = marker(steps[0], _APPLICANT_ATTENDANCE)
    if attendance is None or (attendance and len(steps) > 1):
        return "localization unavailable"
    last = "none-recorded" if attendance else _APPLICANT_ATTENDANCE
    incomplete = _APPLICANT_ATTENDANCE if attendance else "none-recorded"
    if len(steps) == 2:
        guardian = marker(steps[1], _APPLICANT_GUARDIAN, True)
        if guardian is None:
            return "localization unavailable"
        nested = steps[1].get("steps", [])
        if (type(nested) is not list or len(nested) > len(_APPLICANT_REPORT_CHILDREN)
                or (not guardian and len(nested) != len(_APPLICANT_REPORT_CHILDREN))):
            return "localization unavailable"
        incomplete = _APPLICANT_GUARDIAN if guardian else "none-recorded"
        for i, child in enumerate(nested):
            label = _APPLICANT_REPORT_CHILDREN[i]
            failed = marker(child, label)
            if failed is None or (failed and (not guardian or i != len(nested) - 1)):
                return "localization unavailable"
            if failed:
                incomplete = label
            else:
                last = label
        if not guardian:
            last = _APPLICANT_GUARDIAN
    return f"last complete {last}; first incomplete {incomplete}"


def _canonical_rows(report, expected_counts):
    suites = report.get("suites")
    if type(suites) is not list or len(suites) != len(_CASES):
        return None
    rows = []
    counts = dict.fromkeys(_STATS, 0)
    for filename, title, label in _CASES:
        suite_hits = [s for s in suites if type(s) is dict and _file_match(s.get("file"), filename)]
        if len(suite_hits) != 1 or suite_hits[0].get("suites", []) != []:
            return None
        specs = suite_hits[0].get("specs")
        if (type(specs) is not list or len(specs) != 1 or type(specs[0]) is not dict
                or not _file_match(specs[0].get("file"), filename) or specs[0].get("title") != title):
            return None
        tests = specs[0].get("tests")
        if type(tests) is not list or len(tests) != 1:
            return None
        result = _status(tests[0])
        if result is None:
            return None
        code, wording = result
        counts[code] += 1
        checkpoint = None
        if code == "unexpected":
            if label == "platform":
                checkpoint = _ordered_checkpoints(tests[0], _PLATFORM_CHECKPOINTS)
            elif label == "registrar":
                checkpoint = _ordered_checkpoints(tests[0], _REGISTRAR_CHECKPOINTS)
            elif label == "applicant":
                checkpoint = _applicant_checkpoints(tests[0])
        rows.append((label, wording, checkpoint))
    if tuple(counts[k] for k in _STATS) != expected_counts:
        return None
    return rows


def _exact_canonical_project(report):
    # Called only after _canonical_rows has verified the exact suite, spec and
    # test nesting. The pinned live config has one unnamed project, no repeats
    # or retries, and the JSON reporter preserves that project on every case.
    config = report.get("config")
    projects = config.get("projects") if type(config) is dict else None
    if type(projects) is not list or len(projects) != 1 or type(projects[0]) is not dict:
        return False
    project = projects[0]
    if (project.get("id") != "" or project.get("name") != ""
            or type(project.get("retries")) is not int or project["retries"] != 0
            or type(project.get("repeatEach")) is not int or project["repeatEach"] != 1):
        return False
    for suite in report["suites"]:
        test = suite["specs"][0]["tests"][0]
        attempts = test["results"]
        if (test.get("projectId") != "" or test.get("projectName") != "" or len(attempts) != 1
                or type(attempts[0].get("retry")) is not int or attempts[0]["retry"] != 0):
            return False
    return True


def summarize(report, minimum, mode, emit, *, require_canonical_identity=False):
    # Numeric stats only, capped well above either consented mode's case count.
    try:
        counts = tuple(report["stats"][key] for key in _STATS)
    except (TypeError, KeyError):
        return 2
    if not all(type(v) is int and 0 <= v <= 99 for v in counts):
        return 2
    passed, failed, skipped, flaky = counts
    emit(f"Live Playwright: {passed} passed, {failed} failed, {skipped} skipped, {flaky} flaky.")
    counts_pass = passed >= minimum and not (failed or skipped or flaky)
    if mode == "canonical":
        rows = _canonical_rows(report, counts)
        if rows is not None and require_canonical_identity and counts_pass and not _exact_canonical_project(report):
            rows = None
        if rows is None:
            emit("Live Playwright browser-test localization unavailable.")
            if require_canonical_identity and counts_pass:
                emit("Live Playwright canonical case and project identities could not be verified.")
                return 1
        else:
            for label, status, checkpoint in rows:
                emit(f"Live Playwright browser-test {label}: {status}.")
                if checkpoint is not None:
                    emit(f"Live Playwright browser-test {label} checkpoints: {checkpoint}.")
    return 0 if counts_pass else 1


def _unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate report field")
        result[key] = value
    return result


def _bad_constant(_):
    raise ValueError("unexpected numeric constant")


def main(argv):
    if len(argv) != 4 or (argv[2], argv[3]) not in (("4", "canonical"), ("1", "library")):
        return 2
    # Only the ordinary hosted browser step selects strict identity; the
    # shared historical runner and caller arguments remain byte-identical.
    strict = argv[3] == "canonical" and os.environ.get("EDUVERSE_QA_CANONICAL_REPORT_IDENTITY") == "1"
    try:
        with open(argv[1], "rb") as f:
            data = f.read(_MAX_REPORT_BYTES + 1)
        if not 0 < len(data) <= _MAX_REPORT_BYTES:
            return 2
        report = json.loads(data.decode("utf-8"), object_pairs_hook=_unique, parse_constant=_bad_constant)
    except (OSError, ValueError, RecursionError):
        return 2
    return summarize(report, int(argv[2]), argv[3], print, require_canonical_identity=strict)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
