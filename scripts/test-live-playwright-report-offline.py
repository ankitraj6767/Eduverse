"""Fabricated reports only: no browser, temporary files, or application setup."""
from copy import deepcopy
import runpy
from pathlib import Path
import unittest

NS = runpy.run_path(Path(__file__).resolve().parent / "lib/live-playwright-report.py")
SAFE_CASES = NS["_CASES"]
SUMMARIZE = NS["summarize"]
SECRET = "DONT_PUBLISH_41_SYNTHETIC"
SAFE_COUNTS = "Live Playwright: 1 passed, 3 failed, 0 skipped, 0 flaky."
UNAVAILABLE = "Live Playwright browser-test localization unavailable."
STEP_LINE = "Live Playwright browser-test platform checkpoints: "
NO_STEPS = STEP_LINE + "last complete none-recorded; first incomplete none-recorded."
CHECKPOINTS = NS["_PLATFORM_CHECKPOINTS"]
REGISTRAR = NS["_REGISTRAR_CHECKPOINTS"]
REGISTRAR_LINE = "Live Playwright browser-test registrar checkpoints: "


def attempt(report, suite=1):
    return report["suites"][suite]["specs"][0]["tests"][0]["results"][-1]


def step(index, duration=0, **extra):
    return dict(title="diag:" + CHECKPOINTS[index], duration=duration, **extra)


def fixture():
    cases = [
        ("expected", ["passed"]), ("unexpected", ["failed"]),
        ("unexpected", ["timedOut"]), ("unexpected", ["interrupted"]),
    ]
    suites = []
    for (file, title, _), (status, attempts) in zip(SAFE_CASES,cases):
        suites.append({
            "file":file,"title":SECRET,"line":16544,"column":10,
            "specs":[{"file":file, "title":title,"id":SECRET,"line":16545,
                "tests":[{"status":status,"expectedStatus":"passed","projectName":SECRET,
                    "results":[{"status":v,"errors":[{"message":SECRET}],
                                "stdout":[{"text":SECRET}],"attachments":[{"path":"/tmp/"+SECRET}]}
                               for v in attempts]}]}]})
    return {"config":{"rootDir":"/tmp/"+SECRET},"errors":[{"message":SECRET}],
            "stats":{"expected":1,"unexpected":3,"skipped":0,"flaky":0},
            "suites":suites}


class NoRawReporter(unittest.TestCase):
    def check(self,data,m=4,mode="canonical",strict=False):
        output=[]
        status=SUMMARIZE(data,m,mode,output.append,require_canonical_identity=strict)
        self.assertFalse(any(SECRET in item or "1654" in item for item in output))
        return status,output

    def test_exact_one_pass_three_fail_closed_categories(self):
        r=fixture()
        expected = [SAFE_COUNTS, "Live Playwright browser-test registrar: passed.",
            "Live Playwright browser-test platform: failed.", NO_STEPS,
            "Live Playwright browser-test applicant: timed-out.",
            "Live Playwright browser-test auth-boundaries: interrupted."]
        self.assertEqual(self.check(r),(1,expected))
        r["suites"].reverse()
        self.assertEqual(self.check(r),(1,expected))

    def test_dynamic_fields_never_render_and_path_is_not_suffix_matched(self):
        variants=(
            lambda r:r["suites"][0]["specs"][0].update(title=SECRET),
            lambda r:r["suites"][0].update(file="/tmp/"+SECRET+"/registration.spec.ts"),
            lambda r:r["suites"][0]["specs"][0].update(file="../registration.spec.ts"),
            lambda r:r["suites"][0]["specs"][0]["tests"][0]["results"][0].update(status=SECRET),
            lambda r:r["suites"][0]["specs"][0]["tests"][0].update(status=SECRET),
        )
        for mutate in variants:
            r=fixture()
            mutate(r)
            self.assertEqual(self.check(r),(1,[SAFE_COUNTS,UNAVAILABLE]))

    def test_missing_ambiguous_or_stats_conflicting_results_never_guess(self):
        r=fixture()
        variants=(dict(r,suites=r["suites"][:-1]),dict(r,suites=[*r["suites"][:-1],r["suites"][0]]))
        for value in variants:
            self.assertEqual(self.check(value),(1,[SAFE_COUNTS,UNAVAILABLE]))
        r["suites"][1]["specs"][0]["tests"].append(r["suites"][1]["specs"][0]["tests"][0])
        self.assertEqual(self.check(r),(1,[SAFE_COUNTS,UNAVAILABLE]))
        r=fixture()
        r["stats"].update(expected=2,unexpected=2)
        self.assertEqual(self.check(r),(1,["Live Playwright: 2 passed, 2 failed, 0 skipped, 0 flaky.",UNAVAILABLE]))

    def test_result_acceptance_keeps_exit_behavior_and_library_counts_only(self):
        r=fixture()
        r["stats"]={"expected":1,"unexpected":0,"skipped":0,"flaky":0}
        self.assertEqual(self.check(r,m=1,mode="library"),
            (0,["Live Playwright: 1 passed, 0 failed, 0 skipped, 0 flaky."]))
        self.assertEqual(self.check(r),
            (1,["Live Playwright: 1 passed, 0 failed, 0 skipped, 0 flaky.",UNAVAILABLE]))
        r["stats"].update(expected=4)
        for s in r["suites"]:
            t=s["specs"][0]["tests"][0]
            t.update(status="expected",results=[{"status":"passed"}])
        self.assertEqual(self.check(r)[0],0)

    def test_canonical_success_requires_exact_project_and_result_identities_when_requested(self):
        r=fixture()
        count_line="Live Playwright: 4 passed, 0 failed, 0 skipped, 0 flaky."
        r["stats"].update(expected=4,unexpected=0)
        r["config"]["projects"]=[dict(name="",id="",repeatEach=1,retries=0)]
        for s in r["suites"]:
            t=s["specs"][0]["tests"][0]
            t.update(projectName="",projectId="",status="expected",results=[dict(status="passed",retry=0)])
        self.assertEqual(self.check(r,strict=True),(0,[count_line]+[
            "Live Playwright browser-test "+label+": passed." for _,_,label in SAFE_CASES]))
        changes=(
            lambda x:x["suites"].pop(),
            lambda x:x["suites"][0]["specs"][0].update(title=SECRET),
            lambda x:x["suites"][0]["specs"][0]["tests"][0].update(projectId=SECRET),
            lambda x:x["suites"][0]["specs"][0]["tests"][0].update(projectName=SECRET),
            lambda x:x["config"].pop("projects"),
            lambda x:x["config"]["projects"].append(dict(name=SECRET,id=SECRET)),
            lambda x:x["config"]["projects"][0].update(retries=1),
            lambda x:x["config"]["projects"][0].update(repeatEach=True),
            lambda x:attempt(x).update(retry=1),
            lambda x:x["suites"][0]["specs"][0]["tests"][0]["results"].append(dict(status="passed",retry=1)),
        )
        for mutate in changes:
            wrong=deepcopy(r)
            mutate(wrong)
            self.assertEqual(self.check(wrong,strict=True),(1,[count_line,UNAVAILABLE,
                "Live Playwright canonical case and project identities could not be verified."]))
            self.assertEqual(self.check(wrong)[0],0)  # Legacy parser remains diagnostic-only.
        self.assertEqual(self.check(fixture(),strict=True),self.check(fixture()))

    def test_malformed_or_secret_sized_counts_never_render(self):
        for report in (None, [], {}, {"stats":{"expected":True}}, {"stats":dict.fromkeys(NS["_STATS"],True)},
                       {"stats":dict.fromkeys(NS["_STATS"],16545)}, {"stats":dict.fromkeys(NS["_STATS"],SECRET)}):
            self.assertEqual(self.check(report),(2,[]))

    def test_skip_and_flaky_are_classified_but_never_green(self):
        r=fixture()
        r["stats"].update(expected=1,unexpected=1,skipped=1,flaky=1)
        r["suites"][1]["specs"][0]["tests"][0].update(status="skipped",results=[],expectedStatus="skipped")
        r["suites"][2]["specs"][0]["tests"][0].update(status="flaky",results=[{"status":"failed"},{"status":"passed"}])
        status,output=self.check(r)
        self.assertEqual(status,1)
        self.assertIn("Live Playwright browser-test platform: skipped.",output)
        self.assertIn("Live Playwright browser-test applicant: flaky.",output)


    def test_platform_completed_prefix_and_error_value_are_not_rendered(self):
        r=fixture()
        attempt(r)["steps"]=[step(0),step(1),step(2),step(3,5,error={"secret":SECRET})]
        attempt(r,suite=2)["steps"]=[dict(title=SECRET,duration=0)]
        code,output=self.check(r)
        self.assertEqual(code,1)
        self.assertEqual([line for line in output if "checkpoints:" in line],[
            STEP_LINE + "last complete initial-navigation; first incomplete auth-control.",
            "Live Playwright browser-test applicant checkpoints: localization unavailable."])

    def test_platform_open_step_or_ended_prefix_is_not_a_success(self):
        r=fixture()
        attempt(r)["steps"]=[step(0),step(1,-1)]
        self.assertIn(STEP_LINE+"last complete body-entered; first incomplete context-ready.",self.check(r)[1])
        attempt(r)["steps"]=[step(0),step(1,1)]
        self.assertIn(STEP_LINE+"last complete context-ready; first incomplete none-recorded.",self.check(r)[1])

    def test_platform_late_owner_checkpoint_is_distinct(self):
        r=fixture()
        attempt(r)["steps"]=[*[step(i) for i in range(len(CHECKPOINTS)-1)],step(len(CHECKPOINTS)-1,-1)]
        self.assertIn(STEP_LINE+"last complete owner-invitation-claim; first incomplete owner-workspace.",self.check(r)[1])

    def test_platform_unrecognized_ambiguous_or_nested_data_fails_closed(self):
        for rows in [
            None, [step(1)], [step(0),step(1,1,error={}),step(2)],
            [step(0,True)], [step(0,steps=[dict(title=SECRET)])],
            [dict(title="diag:"+SECRET,duration=0)], [step(0),step(0)],
            [step(i) for i in range(len(CHECKPOINTS))]+[dict(title=SECRET,duration=0)],
        ]:
            r=fixture()
            attempt(r)["steps"]=rows
            self.assertIn(STEP_LINE+"localization unavailable.",self.check(r)[1])

    def test_library_and_successful_platform_emit_no_checkpoint(self):
        r=fixture()
        attempt(r)["steps"]=[step(0),step(1,-1)]
        r["stats"].update(expected=2,unexpected=2)
        attempt(r)["status"]="passed"
        r["suites"][1]["specs"][0]["tests"][0]["status"]="expected"
        self.assertFalse(any("checkpoints:" in line for line in self.check(r)[1]))
        r=fixture()
        attempt(r)["steps"]=[step(0),step(1,-1)]
        self.assertFalse(any("checkpoints:" in line for line in self.check(r,m=1,mode="library")[1]))


    def test_registrar_reports_only_its_exact_incomplete_top_level_stage(self):
        r=fixture()
        r["stats"].update(expected=3,unexpected=1)
        for index, status in enumerate(("failed","passed","passed","passed")):
            t=r["suites"][index]["specs"][0]["tests"][0]
            t.update(status="unexpected" if index==0 else "expected")
            attempt(r,suite=index)["status"]=status
        steps=[dict(title="diag:"+label,duration=2) for label in REGISTRAR[:6]]
        steps[-1]["error"]={"message":SECRET}
        attempt(r,suite=0)["steps"]=steps
        result,output=self.check(r)
        self.assertEqual(result,1)
        self.assertEqual([line for line in output if "checkpoints:" in line],[
            REGISTRAR_LINE+"last complete academic-placement; first incomplete attendance."])
        # An older failed attempt must not change the last-attempt localization.
        t=r["suites"][0]["specs"][0]["tests"][0]
        t["results"].insert(0,dict(status="failed",steps=[dict(title=SECRET,duration=1)]))
        self.assertEqual(self.check(r),(result,output))

    def test_registrar_rejects_platform_nested_ambiguous_and_unknown_data(self):
        for steps in (
            [step(0)],
            [dict(title="diag:"+REGISTRAR[0],duration=1,
                  steps=[dict(title=SECRET,duration=0)])],
            [dict(title="diag:"+REGISTRAR[1],duration=-1)],
            [dict(title="diag:"+REGISTRAR[0],duration=-1),
             dict(title="diag:"+REGISTRAR[1],duration=0)],
            [dict(title=SECRET,duration=0)],
        ):
            r=fixture()
            r["stats"].update(expected=0,unexpected=4)
            t=r["suites"][0]["specs"][0]["tests"][0]
            t.update(status="unexpected")
            attempt(r,suite=0).update(status="failed",steps=steps)
            self.assertIn(REGISTRAR_LINE+"localization unavailable.",self.check(r)[1])

    def test_registrar_admission_checkpoints_only_emit_literal_ordered_labels(self):
        r=fixture()
        r["stats"].update(expected=3,unexpected=1)
        for index, status in enumerate(("timedOut","passed","passed","passed")):
            t=r["suites"][index]["specs"][0]["tests"][0]
            t.update(status="unexpected" if index==0 else "expected")
            attempt(r,suite=index)["status"]=status
        labels=("admission-review","admission-accept","admission-enrollment-submit",
                "admission-enrollment-confirmation","admission-enrollment-readback","admission-enrollment-learner-navigation")
        for label in labels:
            pos=REGISTRAR.index(label)
            steps=[dict(title="diag:"+item,duration=2) for item in REGISTRAR[:pos+1]]
            steps[-1]["error"]={"message":SECRET}
            attempt(r,suite=0)["steps"]=steps
            code,output=self.check(r)
            self.assertEqual(code,1)
            self.assertIn(REGISTRAR_LINE+"last complete "+REGISTRAR[pos-1]+"; first incomplete "+label+".",output)
            steps[-1]["title"]="diag:"+SECRET
            self.assertIn(REGISTRAR_LINE+"localization unavailable.",self.check(r)[1])

    def test_registrar_missing_markers_do_not_guess_or_accept_failure(self):
        r=fixture()
        r["stats"].update(expected=0,unexpected=4)
        r["suites"][0]["specs"][0]["tests"][0]["status"]="unexpected"
        attempt(r,suite=0)["status"]="timedOut"
        code,output=self.check(r)
        self.assertEqual(code,1)
        self.assertIn(REGISTRAR_LINE+"last complete none-recorded; first incomplete none-recorded.",output)



    def test_applicant_locates_only_exact_nested_report_failures(self):
        r=fixture()
        line="Live Playwright browser-test applicant checkpoints: "
        stem=NS["_APPLICANT_ATTENDANCE"]
        guardian=NS["_APPLICANT_GUARDIAN"]
        child1,child2=NS["_APPLICANT_REPORT_CHILDREN"]
        def marker(label,duration=1,**extra):
            return dict(title="diag:"+label,duration=duration,**extra)
        old=attempt(r,suite=2)
        old["steps"]=[marker(stem),marker(guardian,error={"message":SECRET},steps=[
            marker(child1),marker(child2,-1)])]
        code,output=self.check(r)
        self.assertEqual(code,1)
        self.assertIn(line+f"last complete {child1}; first incomplete {child2}.",output)
        old["steps"][1]["steps"]=[marker(child1,error={"message":SECRET})]
        self.assertIn(line+f"last complete {stem}; first incomplete {child1}.",self.check(r)[1])
        old["steps"][1]["steps"]=[marker(child1),marker(child2)]
        self.assertIn(line+f"last complete {child2}; first incomplete {guardian}.",self.check(r)[1])
        del old["steps"][1]["error"]
        self.assertIn(line+f"last complete {guardian}; first incomplete none-recorded.",self.check(r)[1])

    def test_applicant_refuses_unknown_or_incoherent_nested_evidence(self):
        line="Live Playwright browser-test applicant checkpoints: "
        stem=NS["_APPLICANT_ATTENDANCE"]
        guardian=NS["_APPLICANT_GUARDIAN"]
        child1,child2=NS["_APPLICANT_REPORT_CHILDREN"]
        def marker(label,duration=1,**extra):
            return dict(title="diag:"+label,duration=duration,**extra)
        for steps in (
            [marker(stem),marker(guardian,steps=[marker(child2),marker(child1)])],
            [marker(stem),marker(guardian,steps=[marker(child1)])],
            [marker(stem),marker(guardian,steps=[marker(child1),marker(child2,-1)])],
            [marker(stem),marker(guardian,-1,steps=[marker(child1,-1),marker(child2)])],
            [marker(stem),marker(guardian,-1,steps=[marker(child1,steps=[marker(SECRET)])])],
            [marker(stem),marker(guardian,-1,steps=[marker(SECRET)])],
            [marker(stem,-1),marker(guardian,-1)],
            [marker(stem),marker(guardian,steps={})],
        ):
            with self.subTest(marker_count=len(steps)):
                r=fixture()
                attempt(r,suite=2)["steps"]=steps
                code,output=self.check(r)
                self.assertEqual(code,1)
                self.assertIn(line+"localization unavailable.",output)


if __name__=="__main__":
    unittest.main()
