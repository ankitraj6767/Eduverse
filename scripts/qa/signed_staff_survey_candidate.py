"""One-case signed staff survey candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/signed-staff-survey-candidate.yml"
MANIFEST = ".github/qa/signed-staff-survey-candidate.json"
PINS = {
    "apps/web/playwright.staff-survey-browser-live.config.ts": "045003db0009138f94bd0b7cc993b1c3e12b3d74",
    "apps/web/qa-staff-survey-browser-live/survey.spec.ts": "5bc741456ed7c6245a3269f3aa191c1aa8b706fd",
    "docs/SIGNED_STAFF_SURVEY_BROWSER_SCOPE.md": "6a9e62c1c7a4b533522822efa4c8192d5c5c1cc7",
    "infra/postgres/live-staff-survey-browser-owner.sql": "0d96ef3ec5579135a3056c38261e403e4a969ed8",
    "infra/postgres/live-staff-survey-browser.sql": "401386c082afc47bbd0bfe18b79f7ce17fc1ccfe",
    "scripts/qa/live-staff-survey-browser-identities.py": "3892ee7e7fda2bcbc709ad1dc895d1437527ca32",
    "scripts/qa/run-signed-staff-survey-browser.sh": "64b4c56eced87205c93358f62e284653072500b9",
}
LEGACY_PINS = {
    ".github/workflows/candidate-validation.yml": ("100644", "258ee9cce26bcefac84c99204b95e3a1ebec1e5b"),
    ".github/workflows/live-acceptance.yml": ("100644", "39596a1a3667d84422a2c791b61813bf87f95ba8"),
    ".github/workflows/signed-combined-scope-candidate.yml": ("100644", "c30ad8635b0a48e10b670dda6fd665f693b394a0"),
    ".github/workflows/signed-dual-guardian-candidate.yml": ("100644", "e04e287068174d4ded65eba8881b53c3269a6faa"),
    ".github/workflows/signed-original-teacher-candidate.yml": ("100644", "f401ea4d79830ed4d2aef2625fbd6354dc6f2543"),
    ".github/workflows/signed-programs-candidate.yml": ("100644", "64d27759e059bcd8e58e772e9d87391c4b489cda"),
    ".github/workflows/signed-reviewed-rollover-candidate.yml": ("100644", "5c3b05e80843ec5db625ae09d1078ac27090d8df"),
    ".github/workflows/signed-same-guardian-candidate.yml": ("100644", "97aa6b173f6732447b5f81616034f5fb8daf0fa4"),
    ".github/workflows/signed-staff-admission-candidate.yml": ("100644", "a355aa44ccb31a063256526fde0203b3221016cb"),
    ".github/workflows/signed-student-lifecycle-candidate.yml": ("100644", "c5065f8e9e5bd9706f514ad4722caa1f2de70286"),
    "apps/api/pom.xml": ("100644", "d8e1de38ed01777631a28f1752934518df3f47a7"),
    "apps/api/src/main/java/com/eduverse/Academics.java": ("100644", "739608bf062be90603f8a34c49cdbf2e1f3f7117"),
    "apps/api/src/main/java/com/eduverse/ApiErrors.java": ("100644", "fd4d646fc55eaeaae52f2ad92ddb2f9d9d73dd70"),
    "apps/api/src/main/java/com/eduverse/ApiSecurity.java": ("100644", "a45ae723a8694d3a2caeb991efee68e11a6b3197"),
    "apps/api/src/main/java/com/eduverse/ClassStaff.java": ("100644", "0a6684e9bd84d9291cc348b837b83dd0601a8b0f"),
    "apps/api/src/main/java/com/eduverse/Curriculum.java": ("100644", "f60d08d3cbdf775fe5d5ef7f219608468dd75d58"),
    "apps/api/src/main/java/com/eduverse/OwnTeacherDayTimetable.java": ("100644", "b339bf56fa650d91a6ed20456645a20c8637f0d0"),
    "apps/api/src/main/java/com/eduverse/SchoolDirectory.java": ("100644", "2140f8fc27f0df083f1933dbb8fb47dd88a95f13"),
    "apps/api/src/main/java/com/eduverse/SchoolLessonPlans.java": ("100644", "2c932d02025d7e1fed1105e7bb786f628e4cd546"),
    "apps/api/src/main/java/com/eduverse/SchoolModules.java": ("100644", "c2d53daa076dc64b898d45429e76574a9c0d542c"),
    "apps/api/src/main/java/com/eduverse/SchoolStaffSurveys.java": ("100644", "75dde97ad463e5d00746a1e9916401feef54fa09"),
    "apps/api/src/main/java/com/eduverse/SchoolTimetableSubstitutions.java": ("100644", "264d784c779470cbca6c726a6273c68ad33bb6b6"),
    "apps/api/src/main/java/com/eduverse/Timetable.java": ("100644", "121f02136788768c99c6faaf1204209d29147aa4"),
    "apps/api/src/main/resources/application.yml": ("100644", "a3dba7bcc8f86e36f831f7375bd79d4fed2a65c6"),
    "apps/api/src/main/resources/db/migration/V19__class_timetable.sql": ("100644", "cb916580a5cb5ad2b5e14b373a64e6d220061613"),
    "apps/api/src/main/resources/db/migration/V1__tenant_directory.sql": ("100644", "edecba0fb55de1b589bc84f4131db1528b4a2b88"),
    "apps/api/src/main/resources/db/migration/V70__confidential_staff_surveys.sql": ("100644", "9ae0fb4bc2b282084b94a0e78553726234a40d26"),
    "apps/api/src/main/resources/db/migration/V73__private_teacher_substitutions.sql": ("100644", "d28b06208f4c80edc08cf2fd641f7e77c2234169"),
    "apps/api/src/main/resources/db/migration/V83__dated_lesson_plan_drafts.sql": ("100644", "87b9b81c7bcd7f050a380e7caff14af1eb398701"),
    "apps/api/src/test/java/com/eduverse/LessonPlansTest.java": ("100644", "3a727219f8c0d9b586314f5b58b239cb553a03fb"),
    "apps/api/src/test/java/com/eduverse/OwnTeacherDayTimetableTest.java": ("100644", "48f784cd755af029fcda4f995265f503d327478f"),
    "apps/api/src/test/java/com/eduverse/SchoolStaffSurveysTest.java": ("100644", "d6a478b0255f0ef1df79389307c04492a8f3a65f"),
    "apps/api/src/test/java/com/eduverse/StaffSurveyTransitionAuthorityTest.java": ("100644", "7c6ab72c970c46bd795f2591724a2471abd00228"),
    "apps/web/app/auth/callback/route.ts": ("100644", "39679635eebaa975950b8817e25a69746dbe78d4"),
    "apps/web/app/auth/login/route.ts": ("100644", "0fd5a0856391bc2e5879884c5778681a2f5988dd"),
    "apps/web/app/auth/logout/route.ts": ("100644", "02add505528033df2e6b1bb839fe6923bd1b1f81"),
    "apps/web/app/layout.tsx": ("100644", "10eb48dd3ee060587fd801a9b90add4dd9e15fad"),
    "apps/web/app/workspace/[schoolId]/homework/frame.tsx": ("100644", "5d58bf204a21b94e333ce622e7ddb31cc822ec52"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/day/[yearId]/[classId]/[termId]/page.tsx": ("100644", "a6b01aea40bfe7dd3ad2a88c02c987d46d4e7e4d"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/lesson-plan/actions.ts": ("100644", "97b93f4d04e649addc61ec8613c9c6b9df174e72"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/lesson-plan/page.tsx": ("100644", "fc1c86b98a8044409671d46ab30f30b35a92a2fe"),
    "apps/web/app/workspace/[schoolId]/my-regular-timetable/page.tsx": ("100644", "de9d3373f85767abe6bdb5c2bf1567f138b6be3f"),
    "apps/web/app/workspace/[schoolId]/my-report-cards/print-controls.tsx": ("100644", "9b4de6d45ca03ff3a8669642a9fe0bc4b0613c94"),
    "apps/web/app/workspace/[schoolId]/my-staff-surveys/actions.ts": ("100644", "e24409964ecc52ee61df94c1c4062c29c92c36e1"),
    "apps/web/app/workspace/[schoolId]/my-staff-surveys/ballot.tsx": ("100644", "658f64fbea47693e7e111c3771d919ea6c7b097f"),
    "apps/web/app/workspace/[schoolId]/my-staff-surveys/page.tsx": ("100644", "f749a60598ad9b5594e118b3459f6b0a75e9b817"),
    "apps/web/app/workspace/[schoolId]/my-staff-surveys/surveys.module.css": ("100644", "4ef8974f329d458647a9a7d7044956c908ef2a36"),
    "apps/web/app/workspace/[schoolId]/page.tsx": ("100644", "10534bc57e8b37259bebe05aae86ef0065fc3f72"),
    "apps/web/app/workspace/[schoolId]/private-history.ts": ("100644", "d2b55c5228bfe4144ceb53b89b7d5afe8d8bba06"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/[surveyId]/page.tsx": ("100644", "7a9bdd2407c6eac98a3c331bd1b575a9ab5bba8b"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/access.ts": ("100644", "7df23f5c3efe9a55797231af983268abf8791ded"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/actions.ts": ("100644", "e3623c934a9b6bc1e38ee36a1628b52fafbbc9c1"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/forms.tsx": ("100644", "61c7a80a1b47d7018e0da04912c14b29767016cb"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/new/page.tsx": ("100644", "99d41e83544106824665bd45d914bf575cc352f6"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/page.tsx": ("100644", "103dc6a8f4eeb50b2ae62c1e5e4ceab928f176b1"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/results/[surveyId]/page.tsx": ("100644", "84aeb49a04ab30fd6c896aada9e49148d61e3589"),
    "apps/web/app/workspace/[schoolId]/staff-surveys/review.tsx": ("100644", "32a63af7b7795cb813efa7ceb3558401056e9fe7"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/editor.tsx": ("100644", "3a8aaf500bd0b1da0d5f0e0989378a54a3e4d22c"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/text.tsx": ("100644", "357af5cdf17f533166e41a9ee14079cbc8cce7c6"),
    "apps/web/app/workspace/page.tsx": ("100644", "f16b663ba8965e67ee1d07497f088d174bdba472"),
    "apps/web/e2e/my-staff-survey-fixture.mjs": ("100644", "63577fe557554cf40dbca831e67ecd425a4f9a9d"),
    "apps/web/e2e/my-staff-surveys.spec.ts": ("100644", "0c32dc36b7474a7e19d6c9d309b5fda0e0d56dd8"),
    "apps/web/e2e/staff-survey-admin-fixture.mjs": ("100644", "71ab2bbf50a3e253652429ae3e2063b55756d736"),
    "apps/web/e2e/staff-survey-admin.spec.ts": ("100644", "83412463b4bf98ba96274999cad249186daf3ac3"),
    "apps/web/lib/academic-view.ts": ("100644", "55641ce7e988586de1c8026d4810b718d8332950"),
    "apps/web/lib/api.ts": ("100644", "26144479a6b280cbb779635e5cfb14ea9e57143e"),
    "apps/web/lib/assigned-class-api.ts": ("100644", "f39f33b821997de4ff190c35a3a9ef9094e07121"),
    "apps/web/lib/auth.ts": ("100644", "eeed5eb045cb71f337389d4121ec2e66c8804b9a"),
    "apps/web/lib/dated-lesson-plan-api.ts": ("100644", "84920f71345b9c606b6b8c458cc23b658aa68a56"),
    "apps/web/lib/dated-lesson-plan-contracts.ts": ("100644", "a07897f7b0cb325a7e69c1fa751524e3574c3c7d"),
    "apps/web/lib/dated-lesson-plan-ticket.ts": ("100644", "ade5fa6088a216715084779988518dcfc176ac4b"),
    "apps/web/lib/my-staff-survey-api.ts": ("100644", "21a43066058b9faaa68da2cdb1ea223d532ff03f"),
    "apps/web/lib/my-staff-survey-contracts.ts": ("100644", "bc3aeefc80e2926a1ad89c97f6b945f46b31e5d6"),
    "apps/web/lib/my-staff-survey-ticket.ts": ("100644", "e26ea1ecec8a1425dc798db91e6ee05645e7302f"),
    "apps/web/lib/original-lesson-api.ts": ("100644", "f82f36a3bf29ea8dc721070a0ebf894b6727ec1f"),
    "apps/web/lib/original-lesson-ticket.ts": ("100644", "13286084efeaf8418d507a670aed3993d125af88"),
    "apps/web/lib/own-regular-timetable.ts": ("100644", "7bd43c94d1aa79536acddde633bb2ad4e854cdd3"),
    "apps/web/lib/own-teacher-day-api.ts": ("100644", "d5626d9dda102d01e5b7c3ecbf3df346d7626266"),
    "apps/web/lib/own-teacher-day-contracts.ts": ("100644", "12fb08fb40dbfc1b6e370bd3276e61e7d7e16ab9"),
    "apps/web/lib/signed-browser-launch.ts": ("100644", "0538c3c5e97d4a7d5547a825f833e6acd0bef29a"),
    "apps/web/lib/signed-browser-preflight.ts": ("100644", "720a786ebd2c00cf34826c0f1fcee8fab274e15a"),
    "apps/web/lib/staff-survey-admin-api.ts": ("100644", "3cf2a50e231cb22197012ac2b4d7442dcf2607d8"),
    "apps/web/lib/staff-survey-admin-contracts.ts": ("100644", "40cc3d5a80f2fa1722aaa8c60e7548141a2aa9c8"),
    "apps/web/lib/staff-survey-capability-api.ts": ("100644", "3226fb5dcb871d5a13bb12b729ffa18c8242007b"),
    "apps/web/lib/staff-survey-capability-contracts.ts": ("100644", "a6d9be0f5d60300e925d2e8aad99a8585b49c904"),
    "apps/web/next.config.ts": ("100644", "86dbc45bfa1c3c73687163ee5687303880ddd437"),
    "apps/web/package-lock.json": ("100644", "51535a3376f4187ed718784512eb5eb2185b8383"),
    "apps/web/package.json": ("100644", "9eb017b3b13672246e1de00edd82debee86a65c5"),
    "apps/web/qa-lesson-plans-live/exact-occurrence.test.mjs": ("100644", "98f4df0dbbcc52479393f6a3fedd9ad540cc2378"),
    "apps/web/qa-staff-surveys-live/confidentiality.test.mjs": ("100644", "79fee56c2b2d1964b35d8495ca5081edf5b0b13b"),
    "apps/web/test/my-staff-survey-closed-results-handoff.test.ts": ("100644", "4587f0ec0f830424febd4a78d39344eff0128c2e"),
    "apps/web/test/my-staff-survey-status-check.test.ts": ("100644", "22903cc4fd123ba4120844c7a27845fd7c637f62"),
    "apps/web/test/my-staff-survey.test.ts": ("100644", "a1fc47db020b8a6c2b8e79b32e5bdda3cdc6068a"),
    "apps/web/test/staff-survey-admin.test.ts": ("100644", "5d33de83cf9c7f30211e93e6e283b864ff2a7666"),
    "apps/web/test/staff-survey-exact-revision.test.ts": ("100644", "ab5697ec3f1f783a6ffb9ca28034437d2485059c"),
    "apps/web/tsconfig.json": ("100644", "4680cd98bee186f10fa23376b26a0210d6a0ad33"),
    "compose.yaml": ("100644", "312a36ee55e36eca8a906f0f2109faca4f94a126"),
    "contracts/openapi/staff-surveys.yaml": ("100644", "0e071ade0252edd6e6ba67c8f6f253cae56c6257"),
    "docs/SIGNED_COMBINED_SCOPE_CANDIDATE_GATE.md": ("100644", "96fd899c4f1971fe014b9e55282fb6f8e0cf82fa"),
    "docs/SIGNED_DUAL_GUARDIAN_CANDIDATE_GATE.md": ("100644", "f4a609c409eaad7cbb590615cf699676cdbcf8b4"),
    "docs/SIGNED_ORIGINAL_TEACHER_CANDIDATE_GATE.md": ("100644", "c33c75e9b12ae791b94f73df20045524159cfdaf"),
    "docs/SIGNED_PROGRAMS_CANDIDATE_GATE.md": ("100644", "0373d663a2eafc72d9a71d877149f00197035da6"),
    "docs/SIGNED_REVIEWED_ROLLOVER_CANDIDATE_GATE.md": ("100644", "117018a559ea2f1770052a645187249a5f072346"),
    "docs/SIGNED_SAME_GUARDIAN_CANDIDATE_GATE.md": ("100644", "78e4d22b46f019587f5109e3b61f96a42731008b"),
    "docs/SIGNED_STAFF_ADMISSION_CANDIDATE_GATE.md": ("100644", "bcd660a4fd9554abd4a9c0bb1da0867515c2f7a6"),
    "docs/SIGNED_STUDENT_LIFECYCLE_CANDIDATE_GATE.md": ("100644", "6c3126bd80d7965855abbeb2613c4adff13719ee"),
    "infra/keycloak/eduverse-realm.json": ("100644", "ae9a6e8392c6ffbcb7497e1cd5724ebf74f3de6c"),
    "infra/postgres/01-role.sh": ("100644", "7057d4cd9ae045bd2fc90935f2c947faa53406ff"),
    "infra/postgres/live-lesson-plans.sql": ("100644", "0fed9cdc4f25733307aeaaf890a20ddcc64e4ad8"),
    "infra/postgres/live-staff-surveys.sql": ("100644", "75a926eef4b569b39beab54b8a24e52b857e6262"),
    "scripts/lib/live-keycloak-fixtures.py": ("100644", "2686aec0beef4a56a87bfb94913ee068fcb75086"),
    "scripts/qa/candidate_validation.py": ("100644", "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30"),
    "scripts/qa/run-signed-dual-guardian-browser.sh": ("100644", "68294c99a213d8803defaef74a4ad80526258223"),
    "scripts/qa/run-signed-original-teacher-browser.sh": ("100644", "cf9953fd1f6df2c619d48e1157fdf2bc14fddb11"),
    "scripts/qa/run-signed-programs-browser.sh": ("100644", "e34a8e73e83cf7926a9aab3e7cc83fb48f41034c"),
    "scripts/qa/run-signed-same-guardian-browser.sh": ("100644", "fcaecf0894d45a2164bdfa38e442f76559b9e95b"),
    "scripts/qa/signed_combined_scope_candidate.py": ("100644", "6463bc17181977a84ecfac2f5103b8cab721c3ba"),
    "scripts/qa/signed_dual_guardian_candidate.py": ("100644", "9c570259a5dfc9d8248de633a99320d6669d5f5b"),
    "scripts/qa/signed_original_teacher_candidate.py": ("100644", "4bc7661adc7c62f1331433d3d274e42dfc4f7cd8"),
    "scripts/qa/signed_programs_candidate.py": ("100644", "932714ebf09c235d253f2cb0d71f531be11ebe6d"),
    "scripts/qa/signed_reviewed_rollover_candidate.py": ("100644", "0031cd9978ff5e71647dd20b64bca40258c323bd"),
    "scripts/qa/signed_same_guardian_candidate.py": ("100644", "7f9f3bbe4ea8d011c97978a64d2c9bb75c01df13"),
    "scripts/qa/signed_staff_admission_candidate.py": ("100644", "78ce031f80b477cae95f1e0b7a6135e553a45c6b"),
    "scripts/qa/signed_student_lifecycle_candidate.py": ("100644", "df827ac49d943b10277b7faef9e50aa319fa8f4d"),
    "scripts/qa/test_signed_combined_scope_candidate.py": ("100644", "9ccb59a03aad3f8720f92885387081b56809ce86"),
    "scripts/qa/test_signed_dual_guardian_candidate.py": ("100644", "3062430cef17f81a0e9feba538da47296b8c1d1f"),
    "scripts/qa/test_signed_original_teacher_candidate.py": ("100644", "441b4a8e49a3b09d65454c6da2d80b8ede4a54c5"),
    "scripts/qa/test_signed_programs_candidate.py": ("100644", "ef09db88d09586ec07500212d49702681ca13183"),
    "scripts/qa/test_signed_reviewed_rollover_candidate.py": ("100644", "c17cd63abaa610f32af9cfacd715508290926fdb"),
    "scripts/qa/test_signed_same_guardian_candidate.py": ("100644", "4fa407876068cdb266921fb0ae34253cbb2a8ab8"),
    "scripts/qa/test_signed_staff_admission_candidate.py": ("100644", "48b273dc2329d62dce8858306f0afc133df96dc3"),
    "scripts/qa/test_signed_student_lifecycle_candidate.py": ("100644", "1b7cc642e12ef7a84da936480241adc0c4a56edc"),
    "scripts/test-live.sh": ("100755", "09ea12c5e9cde53bcc1bd54e8f893fb4eddfdcdf"),
}
APPROVED_PRODUCT = "aa333c3c093638cf4f93d54d9207177bf9ed4e21"
APPROVED_TREE = "f5fe69a04493dca5b81cea6c158f7b1439c48129"
CONTROL_ADDITIONS = {
    ".github/workflows/signed-staff-survey-candidate.yml",
    "docs/SIGNED_STAFF_SURVEY_CANDIDATE_GATE.md",
    "scripts/qa/signed_staff_survey_candidate.py",
    "scripts/qa/test_signed_staff_survey_candidate.py",
}
HEX = re.compile(r"[0-9a-f]{40}\Z")


class Refused(ValueError):
    pass


def need(ok, reason):
    if not ok:
        raise Refused(reason)


def sha(value):
    return type(value) is str and HEX.fullmatch(value) is not None and value != "0" * 40


def unique(pairs):
    result = {}
    for key, value in pairs:
        need(key not in result, "duplicate field")
        result[key] = value
    return result


def bad_number(_):
    raise Refused("invalid number")


def parse(raw, limit):
    need(0 < len(raw) <= limit, "invalid JSON size")
    return json.loads(raw.decode("utf-8"), object_pairs_hook=unique, parse_constant=bad_number)


def manifest_value(raw):
    value = parse(raw, 8192)
    need(type(value) is dict and value.keys() == {"version", "base", "candidate", "tree", "paths"}, "unexpected manifest fields")
    need(type(value["version"]) is int and value["version"] == 1, "invalid manifest version")
    need(all(sha(value[key]) for key in ("base", "candidate", "tree")) and value["base"] != value["candidate"], "invalid identity")
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact staff survey paths")
    return value


def git(root, *args):
    # No inherited repository selectors, hooks, system/global config or replacement objects.
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_NO_REPLACE_OBJECTS="1", GIT_CONFIG_NOSYSTEM="1",
               GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0", LC_ALL="C")
    try:
        return subprocess.run(["/usr/bin/git", "-C", str(root), "-c", "core.hooksPath=/dev/null", *args],
                              env=env, check=True, capture_output=True, timeout=30).stdout
    except (subprocess.SubprocessError, OSError):
        raise Refused("local Git verification failed") from None


def oid(root, reference):
    value = git(root, "rev-parse", "--verify", reference).decode("ascii").strip()
    need(sha(value), "invalid local Git identity")
    return value


def check_root(root, *, detached):
    need(not root.is_symlink() and root.resolve().is_dir(), "invalid checkout directory")
    need(git(root, "rev-parse", "--show-toplevel").decode().strip() == str(root.resolve()), "wrong checkout root")
    origin = git(root, "config", "--local", "--get", "remote.origin.url").decode().strip()
    need(origin in (ORIGIN, ORIGIN + ".git"), "wrong repository")
    names = git(root, "config", "--local", "--name-only", "--list").decode().lower().splitlines()
    need(not any(n.startswith(("credential.", "include.", "includeif.", "url.", "filter.")) or
                 n == "core.sshcommand" or (n.startswith("http.") and n.endswith(".extraheader"))
                 for n in names), "checkout retains credential or rewrite configuration")
    need(not git(root, "status", "--porcelain=v1", "--untracked-files=all"), "checkout is not clean")
    if detached:
        need(not git(root, "branch", "--show-current").strip(), "checkout not detached")


def headers(root, commit):
    need(sha(commit), "invalid commit")
    raw = git(root, "cat-file", "commit", commit).split(b"\n\n", 1)[0].splitlines()
    trees = [line[5:].decode("ascii") for line in raw if line.startswith(b"tree ")]
    parents = [line[7:].decode("ascii") for line in raw if line.startswith(b"parent ")]
    need(len(trees) == len(parents) == 1 and sha(trees[0]) and sha(parents[0]), "not one-parent commit")
    need(git(root, "cat-file", "-t", parents[0]).strip() == b"commit", "parent object absent")
    return trees[0], parents[0]


def changes(root, base, head):
    raw = git(root, "diff-tree", "-r", "--no-commit-id", "--no-renames", "--no-abbrev", "--raw", "-z", base, head)
    need(0 < len(raw) <= 32768 and raw.endswith(b"\0"), "invalid change list")
    fields = raw[:-1].split(b"\0")
    need(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= 7, "unexpected change count")
    result = {}
    for i in range(0, len(fields), 2):
        old, new, before, after, status = fields[i].decode("ascii").split(" ")
        path = fields[i + 1].decode("ascii")
        need(path not in result and new == "100644" and sha(after) and status in ("A", "M"), "unexpected path/mode")
        need((status == "A" and old == ":000000" and before == "0" * 40) or
             (status == "M" and old == ":100644" and sha(before)), "invalid original mode")
        result[path] = (status, after)
    return result


def context(env):
    head = env.get("GITHUB_SHA")
    need(env.get("GITHUB_ACTIONS") == "true" and env.get("RUNNER_ENVIRONMENT") == "github-hosted"
         and env.get("GITHUB_EVENT_NAME") == "push" and env.get("GITHUB_REPOSITORY") == REPO
         and env.get("GITHUB_REF") == "refs/heads/main"
         and env.get("GITHUB_WORKFLOW_REF") == REPO + "/" + WORKFLOW + "@refs/heads/main"
         and env.get("GITHUB_WORKFLOW_SHA") == head and sha(head)
         and env.get("GITHUB_RUN_ATTEMPT") == "1", "unexpected hosted event")
    return head


def event_payload(raw, base, head):
    value = parse(raw, 4 * 1024 * 1024)
    need(type(value) is dict and value.get("before") == base and value.get("after") == head
         and value.get("ref") == "refs/heads/main"
         and all(value.get(k) is False for k in ("forced", "created", "deleted"))
         and type(value.get("repository")) is dict and value["repository"].get("full_name") == REPO,
         "unexpected push payload")


def approved_control_base(root, base):
    # The reviewed product is frozen, not a general future-candidate runner.
    # Its immediate child may add only this dedicated four-file control.
    _, product = headers(root, base)
    need(product == APPROVED_PRODUCT and oid(root, product + "^{tree}") == APPROVED_TREE,
         "candidate base not derived from reviewed product")
    delta = changes(root, product, base)
    need(set(delta) == CONTROL_ADDITIONS and all(v[0] == "A" for v in delta.values()),
         "unexpected control source delta")


def control(root, head):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == head, "wrong control commit")
    _, parent = headers(root, head)
    delta = changes(root, parent, head)
    need(set(delta) == {MANIFEST} and delta[MANIFEST][0] == "A", "not one-use manifest addition")
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    approved_control_base(root, parent)
    return value


def retained_inputs(root, reference):
    for path, (mode, pin) in LEGACY_PINS.items():
        row = git(root, "ls-tree", "-z", reference, "--", path)
        need(row == (mode + " blob " + pin + "\t" + path).encode("ascii") + b"\0",
             "retained signed test or fixture drift")



def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    # Exact reviewed seven blobs; not a generic protected paths allowlist.
    need(changes(root, parent, value["candidate"]) == {p: ("A", b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed seven additions")
    approved_control_base(root, parent)
    retained_inputs(root, parent)
    retained_inputs(root, value["candidate"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("manifest", "verify"))
    parser.add_argument("--control", required=True, type=Path)
    parser.add_argument("--candidate", type=Path)
    args = parser.parse_args()
    try:
        head = context(os.environ)
        value = control(args.control, head)
        event_file = os.environ.get("GITHUB_EVENT_PATH")
        need(bool(event_file), "absent event metadata")
        with Path(event_file).open("rb") as event:
            event_payload(event.read(4 * 1024 * 1024 + 1), value["base"], head)
        if args.mode == "manifest":
            need(args.candidate is None, "unexpected second checkout")
            print("candidate=" + value["candidate"])
        else:
            need(args.candidate is not None and args.candidate.resolve() != args.control.resolve(), "separate candidate checkout required")
            candidate(args.candidate, value)
            print("Verified exact seven signed staff survey additions; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Signed staff survey candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
