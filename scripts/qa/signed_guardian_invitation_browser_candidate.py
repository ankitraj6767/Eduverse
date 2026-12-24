"""One-case signed guardian-invitation browser candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/signed-guardian-invitation-browser-candidate.yml"
MANIFEST = ".github/qa/signed-guardian-invitation-browser-candidate.json"
PINS = {
    "apps/web/playwright.guardian-invitation-live.config.ts": "3bff0ff3fc17d2c841013602cff820f447fc8f86",
    "apps/web/qa-guardian-invitation-browser-live/guardian-invitation.spec.ts": "bc727dfadbeaf28d27a8da2a30bbc48d6b464fb4",
    "docs/SIGNED_GUARDIAN_INVITATION_BROWSER_SCOPE.md": "5a68a0097ea252dc082a9fafde109e061a09a708",
    "infra/postgres/live-guardian-invitation-browser-owner.sql": "73845281f2156626eb29837bab43be4ffc85db22",
    "infra/postgres/live-guardian-invitation-browser.sql": "d1b2cf1c8fdb5c50a1838b233a062703fab73623",
    "scripts/qa/run-signed-guardian-invitation-browser.sh": "8fe9b0c34de607768ff9045571459df4132465cf",
}
LEGACY_PINS = {
    ".github/qa/admission-enrollment-fixture-candidate.json": ("100644", "f6df9b4f0891bb72d7c397898e694eb1cc195f1c"),
    ".github/qa/candidate-validation.json": ("100644", "a02de3405ab5bb1c7de3ea147c54010567baa371"),
    ".github/qa/exam-roster-fixture-candidate.json": ("100644", "806d3368ca4a8d436b4260c328d3e308641ef75d"),
    ".github/qa/facility-flutter-dependency-candidate.json": ("100644", "b60bd1ddbd4be72b24bee3eaaf73f5c396394112"),
    ".github/qa/facility-flutter-dependency-retry-candidate.json": ("100644", "515397a76056f1a7c10d1d4f98ff3bb97eea2626"),
    ".github/qa/homework-role-fixture-candidate.json": ("100644", "645694ca5d4d346db00ba2b69bec0406d7c2f2f6"),
    ".github/qa/offline-sqlcipher-analyzer-diagnostic.json": ("100644", "3c798191d49ea58d4bda4315475394d92a9c82ca"),
    ".github/qa/offline-sqlcipher-host-probe-v2.json": ("100644", "c1473ff82b16e8919858be7bde1406699a901c9d"),
    ".github/qa/offline-sqlcipher-host-probe-v3.json": ("100644", "7b02fc5ce99b5fcac5239b4a7985e8b944607fe0"),
    ".github/qa/offline-sqlcipher-host-probe.json": ("100644", "138f06305d86712ae61ce2e6bdd9c13be04b0ede"),
    ".github/qa/offline-sqlcipher-journal-process-v2.json": ("100644", "13123e049a18b3975580ef34c7c2ce670cf8ecea"),
    ".github/qa/offline-sqlcipher-journal-process-v3.json": ("100644", "98203e11768828b7a3f29698b20aff06eb939c4a"),
    ".github/qa/offline-sqlcipher-journal-process-v4.json": ("100644", "5eebb8be0704d5aef898c70d9620324164cf419d"),
    ".github/qa/offline-sqlcipher-journal-process.json": ("100644", "838ef64ad7566f237d17375c42d1f2d49118bd42"),
    ".github/qa/offline-sqlcipher-provenance.json": ("100644", "633fb180471bf6284bf417af1026200f718ec37a"),
    ".github/qa/offline-sqlcipher-resolution-candidate.json": ("100644", "7b567fda52bb38ef5527c13d480e50f7d49d2656"),
    ".github/qa/signed-attendance-correction-browser-candidate.json": ("100644", "02df327d981695d477b3db2f36b02a601276057b"),
    ".github/qa/signed-attendance-correction-browser-v2-candidate.json": ("100644", "89d1d5ee6ea3b9ce77dfda70d5257412a90bff36"),
    ".github/qa/signed-combined-scope-candidate.json": ("100644", "6f577760e751475281903d13124878d7f8f8ad7d"),
    ".github/qa/signed-conference-candidate.json": ("100644", "50ebd4f5aec633751014da0c9d8169f8f85059ec"),
    ".github/qa/signed-conference-v2-candidate.json": ("100644", "72ad2883e732f89cd74d3f52bfd690345e75fed9"),
    ".github/qa/signed-conference-v3-candidate.json": ("100644", "2d68591dcdf07c621fe8d93ae684ca029b974e9a"),
    ".github/qa/signed-conference-v4-candidate.json": ("100644", "ad0c8a080d653a278966f669dc1e4d27e6c3d964"),
    ".github/qa/signed-conference-v5-candidate.json": ("100644", "4bc9433f974fa38392308c743be34e1ccece9c67"),
    ".github/qa/signed-conference-v6-candidate.json": ("100644", "4577998631f754f8f3711686495cf44db543962c"),
    ".github/qa/signed-dual-guardian-candidate.json": ("100644", "9df13b8c5c91f04b5248ceaa5f4c995c303efe92"),
    ".github/qa/signed-learning-candidate.json": ("100644", "6faa4a2f5f614a07d1ab5867ab9bbb7e1ce04604"),
    ".github/qa/signed-original-teacher-candidate.json": ("100644", "2e14c8ec3c5766c12251d21707cbc6483391d56d"),
    ".github/qa/signed-programs-candidate.json": ("100644", "a53e79b640bcaba7eec8b11f58c67fe949bd4ea7"),
    ".github/qa/signed-quiz-browser-candidate.json": ("100644", "06b31f0b381f8138a3f664610247c87ed170c1f0"),
    ".github/qa/signed-recorded-fee-browser-candidate.json": ("100644", "9a269adfc5e5a3abfe8f0ad04a122772888187e6"),
    ".github/qa/signed-reviewed-rollover-candidate.json": ("100644", "c56a77225c5058230335a6e0e1d5e6423af95cd9"),
    ".github/qa/signed-same-guardian-candidate.json": ("100644", "059073887f8a56aa3864ed6be66621b62bc9f5ef"),
    ".github/qa/signed-staff-admission-candidate.json": ("100644", "4e54f50f748e5a996c315b8ade3681d3fdb18f1f"),
    ".github/qa/signed-staff-survey-candidate.json": ("100644", "9ac3f611fbb717c46adb17286b02567c7b1940bb"),
    ".github/qa/signed-student-lifecycle-candidate.json": ("100644", "5871d0bcdca6c441c54f58e7d559d573ad9634af"),
    ".github/qa/student-profile-fixture-candidate.json": ("100644", "b87a97bde01abf5ec39129effeb4a19b875585de"),
    ".github/workflows/active-report-retention.yml": ("100644", "173453c49c81aeb8fbccd061f5ba86cb7f22746d"),
    ".github/workflows/admission-enrollment-fixture-candidate.yml": ("100644", "1d24123732cd05f6eb85217ab3575ef32f4dbb63"),
    ".github/workflows/api.yml": ("100644", "4d00f9b7e6099d32706d1c1a2be09a7635fa97b1"),
    ".github/workflows/candidate-validation.yml": ("100644", "258ee9cce26bcefac84c99204b95e3a1ebec1e5b"),
    ".github/workflows/clients.yml": ("100644", "e89ff7db57c0c2859a7890dbcf52d846edd80c0b"),
    ".github/workflows/exam-roster-fixture-candidate.yml": ("100644", "2ab64d7c6ea183e0e2af20a545e67e232bcb1521"),
    ".github/workflows/facility-flutter-dependency-candidate.yml": ("100644", "5744215e2a0de46cf0b01464c89ac5ea84c04c62"),
    ".github/workflows/facility-flutter-dependency-retry-candidate.yml": ("100644", "2701e8d827d189e0e1b1b53fbf74fab7e17cc75d"),
    ".github/workflows/family-exam-revision-signed.yml": ("100644", "48319dfa76df0241c56199db287a5ca45c4414ec"),
    ".github/workflows/fresh-admission-custody-signed.yml": ("100644", "246682e9d989ba5a2f508c42e7dd3fdd9e5841ab"),
    ".github/workflows/homework-role-fixture-candidate.yml": ("100644", "d8bf5160872047691a7088131d75797f03d37391"),
    ".github/workflows/live-acceptance.yml": ("100644", "39596a1a3667d84422a2c791b61813bf87f95ba8"),
    ".github/workflows/offline-sqlcipher-analyzer-diagnostic.yml": ("100644", "2da3d9edf75b80299aa8d6f0bc4de07fe7cfb829"),
    ".github/workflows/offline-sqlcipher-host-probe-v2.yml": ("100644", "2a3c69d8145340fb2828dc6d5e6545c8c3c70c17"),
    ".github/workflows/offline-sqlcipher-host-probe-v3.yml": ("100644", "b632c590c611cd3b98f1bb0ebb93a3a6fbcec728"),
    ".github/workflows/offline-sqlcipher-host-probe.yml": ("100644", "658637a1e80ae5ccfd1cc3228f3e10bc3d9c96cf"),
    ".github/workflows/offline-sqlcipher-journal-process-v2.yml": ("100644", "9a079be8dfeaa008036febbcf92f7496e82564c2"),
    ".github/workflows/offline-sqlcipher-journal-process-v3.yml": ("100644", "5d131a217479d8e421b59e6152ddba3a8a8e44e5"),
    ".github/workflows/offline-sqlcipher-journal-process-v4.yml": ("100644", "fd9ecfa6ba0ae716b6fef3ae81b0a8f54bb8f744"),
    ".github/workflows/offline-sqlcipher-journal-process.yml": ("100644", "5249594da5ea9070cc2dcd2a5f9bcdbfbbe7a6b5"),
    ".github/workflows/offline-sqlcipher-provenance.yml": ("100644", "a24dc033f42dcee8dc235b4d69e28462f7c51b44"),
    ".github/workflows/offline-sqlcipher-resolution-candidate.yml": ("100644", "3380ea70df3cbfd01079050ef7cdd92e32b50c0e"),
    ".github/workflows/qualify-android-callback-metadata.yml": ("100644", "01d4162256f274ea2257abc3051d9e4365ce17ca"),
    ".github/workflows/qualify-flutter-applicant-deadline.yml": ("100644", "43e915671b0eb1d6d3b6d9b228e51ec7506088c3"),
    ".github/workflows/qualify-ios-callback-metadata.yml": ("100644", "db096003da463e93dac9c31bcd74ab9aba8dfbbb"),
    ".github/workflows/signed-active-report-replacement.yml": ("100644", "50c8edd66dbe6959ab6996f10bada5ea497044f0"),
    ".github/workflows/signed-attendance-correction-browser-candidate.yml": ("100644", "1e26dbe31042e0056f157f34b94c3fe58f8546da"),
    ".github/workflows/signed-attendance-correction-browser-v2-candidate.yml": ("100644", "4685e52cab611a8eb5b989a47194a91757a4152d"),
    ".github/workflows/signed-combined-scope-candidate.yml": ("100644", "c30ad8635b0a48e10b670dda6fd665f693b394a0"),
    ".github/workflows/signed-conference-candidate.yml": ("100644", "378c2674b02de38f6966959e39f01784579e3884"),
    ".github/workflows/signed-conference-v2-candidate.yml": ("100644", "763a7478ff7b99079d14f3d88bcb43cafa65ccbc"),
    ".github/workflows/signed-conference-v3-candidate.yml": ("100644", "0f88989d2b909cce0fa3fc1fafc7eb45baaa7fda"),
    ".github/workflows/signed-conference-v4-candidate.yml": ("100644", "29f792b9580f7e16e6903b65ec409399cec31ec6"),
    ".github/workflows/signed-conference-v5-candidate.yml": ("100644", "cf347f000546b502fbb6cc445180fd9deb788718"),
    ".github/workflows/signed-conference-v6-candidate.yml": ("100644", "a18e1e754e2d5005ca0a32aae3c1b517d90a43de"),
    ".github/workflows/signed-dual-guardian-candidate.yml": ("100644", "e04e287068174d4ded65eba8881b53c3269a6faa"),
    ".github/workflows/signed-flutter-applicant-status-json-file.yml": ("100644", "930b66e21018b8354108a6a0a8e943c1048b7550"),
    ".github/workflows/signed-learning-candidate.yml": ("100644", "d3db1098f302709ce2356232d213d680c1ae6f47"),
    ".github/workflows/signed-original-teacher-candidate.yml": ("100644", "f401ea4d79830ed4d2aef2625fbd6354dc6f2543"),
    ".github/workflows/signed-programs-candidate.yml": ("100644", "64d27759e059bcd8e58e772e9d87391c4b489cda"),
    ".github/workflows/signed-quiz-browser-candidate.yml": ("100644", "68dbbb4936420fa6952506d673480bdd8fc46e6b"),
    ".github/workflows/signed-recorded-fee-browser-candidate.yml": ("100644", "e12b03048d9383c716fee8d840305e7b853ffc19"),
    ".github/workflows/signed-reviewed-rollover-candidate.yml": ("100644", "5c3b05e80843ec5db625ae09d1078ac27090d8df"),
    ".github/workflows/signed-same-guardian-candidate.yml": ("100644", "97aa6b173f6732447b5f81616034f5fb8daf0fa4"),
    ".github/workflows/signed-staff-admission-candidate.yml": ("100644", "a355aa44ccb31a063256526fde0203b3221016cb"),
    ".github/workflows/signed-staff-survey-candidate.yml": ("100644", "56ef8cbdc91ba300ba863fcfb2126ebdf937dfe8"),
    ".github/workflows/signed-student-lifecycle-candidate.yml": ("100644", "c5065f8e9e5bd9706f514ad4722caa1f2de70286"),
    ".github/workflows/student-profile-fixture-candidate.yml": ("100644", "87e22a16b79432bfb6bce8457f001204b8a33845"),
    ".github/workflows/synthetic-api-archive-witness.yml": ("100644", "007d1d8f5b4f9c1efced7054e9e9a342fa7bb8e8"),
    ".github/workflows/synthetic-api-boot4-compile.yml": ("100644", "dd7b834291d158d56f18c8dd62a94073d5f6fb3c"),
    ".github/workflows/synthetic-api-boot4-image-scan.yml": ("100644", "24cca68d3a089854a0928248f90cb0dff6d94bc3"),
    ".github/workflows/synthetic-api-boot4-runtime.yml": ("100644", "492f53e365cea871fb1d9bfad9c3019e9f6bfcc7"),
    ".github/workflows/synthetic-api-boot42-maintenance-runtime.yml": ("100644", "2d8ebc8779326549755f9221d741be6cdaa39b1d"),
    ".github/workflows/synthetic-api-db-liveness.yml": ("100644", "1cd60acfe5b8dee4463f397f38caf542ee852d52"),
    ".github/workflows/synthetic-api-image-scan.yml": ("100644", "057780d6908649346e976d247b172030e3f313b0"),
    ".github/workflows/synthetic-api-local-image.yml": ("100644", "ddd764abbe95b91812beb12ebe0e9e1c58ca95d6"),
    ".github/workflows/synthetic-api-v131-db-liveness.yml": ("100644", "f2cb50a3040ed3ffa259ed5b64fef72dad2d0f40"),
    ".github/workflows/synthetic-current-web-liveness.yml": ("100644", "7b9a2553b1d8d394a7499d637f41cc4d599fa391"),
    ".github/workflows/synthetic-document-archive.yml": ("100644", "b6fbd55aaab311f465122040ce017676e4a6b691"),
    ".github/workflows/synthetic-logical-restore-apply-qualification.yml": ("100644", "bd0789890e1e03da8f3efbea223077aa0e7c751d"),
    ".github/workflows/synthetic-logical-restore-preview.yml": ("100644", "f534ec4936493bb08422061c179af7ca3a14e738"),
    ".github/workflows/synthetic-logical-restore-v131-preview.yml": ("100644", "c354ead208d7db485ccb2778dd25d25a626ba934"),
    ".github/workflows/synthetic-logical-restore-v131-tenant-diagnostic-preview.yml": ("100644", "9953224ecb2ae0bd1644f110ebf16a009f67fd7b"),
    ".github/workflows/synthetic-logical-restore-v131-tenant-preview.yml": ("100644", "dbbbfef5fa595115d6adedf5d09225d6cc00739b"),
    ".github/workflows/synthetic-logical-restore-v131-verdict-acl-preview.yml": ("100644", "1b9ef5e51eb9e8b85c0334c1a0db070410e67d89"),
    ".github/workflows/synthetic-logical-restore-v131-verdict-acl-reviewed-apply.yml": ("100644", "c79e1db33baebf453de1275d46301f44622449ec"),
    ".github/workflows/synthetic-scanner-bootstrap.yml": ("100644", "66bd39b370103e591e989362a5843e7b89219b86"),
    ".github/workflows/synthetic-web-liveness.yml": ("100644", "fff108ac06e1823b3cddaa4b894a53c9e498d007"),
    ".github/workflows/synthetic-web-local-image.yml": ("100644", "0217a5b01fdf409587d0007ef53a59ff2017f954"),
    ".github/workflows/synthetic-web-performance-smoke.yml": ("100644", "890cd319fe42aa44820ab9b3668034e62517777d"),
    ".github/workflows/transport-campus-signed.yml": ("100644", "9ca207375dbdbfca67a30adc65c109791ed1cd34"),
    ".github/workflows/transport-lifecycle-signed.yml": ("100644", "97ab186f6a58b1a7f3968b4223458e0bb421db7a"),
    "apps/api/pom.xml": ("100644", "d8e1de38ed01777631a28f1752934518df3f47a7"),
    "apps/api/src/main/java/com/eduverse/AcademicCatalogueLock.java": ("100644", "33fcfdb63c22b08b6a223f7aac07b1000fa41537"),
    "apps/api/src/main/java/com/eduverse/AcademicNextYearPolicy.java": ("100644", "17e605207dd759c85abad2736517bd24934db11a"),
    "apps/api/src/main/java/com/eduverse/AcademicRolloverApplyFingerprint.java": ("100644", "495fa4f68ba9cde207f0693f28ca3f8358f82ba1"),
    "apps/api/src/main/java/com/eduverse/AcademicRolloverReviewDay.java": ("100644", "8860f4b002e0b9b1574232ba972adf22697894ad"),
    "apps/api/src/main/java/com/eduverse/AcademicYearConfigurationComparison.java": ("100644", "e4a7c1816730649802c8fbc831cbf9b86affcf82"),
    "apps/api/src/main/java/com/eduverse/Academics.java": ("100644", "739608bf062be90603f8a34c49cdbf2e1f3f7117"),
    "apps/api/src/main/java/com/eduverse/AdmissionCases.java": ("100644", "7de3ab93e0a646edbbb8f5f9a51f64b75c37860e"),
    "apps/api/src/main/java/com/eduverse/AdmissionChecklistCaseBasis.java": ("100644", "6409a937c7b17d3bbd5fcee2fef8df5ba0295772"),
    "apps/api/src/main/java/com/eduverse/AdmissionContent.java": ("100644", "096085ca8a4575f09f118753cdd8e61619d0a355"),
    "apps/api/src/main/java/com/eduverse/AdmissionDocumentCustodyEvidence.java": ("100644", "c5c3d973bf8f41d1866720d1d2208291960c6e57"),
    "apps/api/src/main/java/com/eduverse/AdmissionDocumentReviewPolicy.java": ("100644", "1cc4a63133420b15bbf94863fd90a3041416411c"),
    "apps/api/src/main/java/com/eduverse/AdmissionDocuments.java": ("100644", "838810a9f75d559ca959286aab21804f4b2bce48"),
    "apps/api/src/main/java/com/eduverse/AdmissionEnrollments.java": ("100644", "45e7810c6146f392a67c3949c5d3be8ac07d6aac"),
    "apps/api/src/main/java/com/eduverse/AdmissionHumanReviewAction.java": ("100644", "44994696f937c9c24238a209e8add64ce8da176c"),
    "apps/api/src/main/java/com/eduverse/AdmissionPipelines.java": ("100644", "e6df97245e4f161f6e6dc9ed27a3cd3db916594a"),
    "apps/api/src/main/java/com/eduverse/AdmissionReviewLockedBasis.java": ("100644", "72dabf58d719dc6bccb82f7c067ae60a1936db3b"),
    "apps/api/src/main/java/com/eduverse/ApiErrors.java": ("100644", "fd4d646fc55eaeaae52f2ad92ddb2f9d9d73dd70"),
    "apps/api/src/main/java/com/eduverse/ApiSecurity.java": ("100644", "a45ae723a8694d3a2caeb991efee68e11a6b3197"),
    "apps/api/src/main/java/com/eduverse/AssignedReportDraftPreview.java": ("100644", "753847f4052220bdd63e7a8bb7194ca8165b6373"),
    "apps/api/src/main/java/com/eduverse/AssignedReportReviewCohorts.java": ("100644", "e32a6721565dc9378123a1a63bd379b8d466bb24"),
    "apps/api/src/main/java/com/eduverse/AssignedReportReviewPreflight.java": ("100644", "474d2f0e65115942f1cb7dd3397d733e75460d46"),
    "apps/api/src/main/java/com/eduverse/Attendance.java": ("100644", "1ecdd860ca4ef25faf6312bb521ada4434e8cbf1"),
    "apps/api/src/main/java/com/eduverse/AttendanceCorrections.java": ("100644", "6650942e9b4c026c7b948b02290121a1bb3d3ff2"),
    "apps/api/src/main/java/com/eduverse/CalendarReplacementCodec.java": ("100644", "9a40f5577abd91af0285d7c0d8f4c1ac885e0002"),
    "apps/api/src/main/java/com/eduverse/CertificatePdfLayout.java": ("100644", "a5663313cf86dcc3ad74c8101df48ae654f45c0a"),
    "apps/api/src/main/java/com/eduverse/ClassActivities.java": ("100644", "e999a618678b611375fc9a800e347a03f5ee501d"),
    "apps/api/src/main/java/com/eduverse/ClassActivityHistory.java": ("100644", "ffa47c2d401d17dca9140f4f68236624090a54c2"),
    "apps/api/src/main/java/com/eduverse/ClassActivityParticipation.java": ("100644", "3a153411d216ea617770fe15604bf18feb2ea255"),
    "apps/api/src/main/java/com/eduverse/ClassStaff.java": ("100644", "0a6684e9bd84d9291cc348b837b83dd0601a8b0f"),
    "apps/api/src/main/java/com/eduverse/ConferenceMoveInput.java": ("100644", "b388db0d06f4b06c601339eff1d73a87f0600bae"),
    "apps/api/src/main/java/com/eduverse/Curriculum.java": ("100644", "f60d08d3cbdf775fe5d5ef7f219608468dd75d58"),
    "apps/api/src/main/java/com/eduverse/CustomPageInput.java": ("100644", "e11312f54dbf3251f62cf450324131f376d8da7b"),
    "apps/api/src/main/java/com/eduverse/CustomPageService.java": ("100644", "3f24a64b8cd5c7e4b164fdc3621af14ee1e05a73"),
    "apps/api/src/main/java/com/eduverse/EduverseApplication.java": ("100644", "25324e91268bdd76c132a0f86ab1fc1f0470ed38"),
    "apps/api/src/main/java/com/eduverse/EnrollmentCutoverLock.java": ("100644", "ffe7565bbb283df43df8aa0486df3bb1eb21f227"),
    "apps/api/src/main/java/com/eduverse/ExactReportReviewStatus.java": ("100644", "eb6bd1cd04c99a20e4047526e798e339ea26a2e9"),
    "apps/api/src/main/java/com/eduverse/ExamCalendars.java": ("100644", "32f1f15cc35007b16ff15bd5d39443b5d8db5191"),
    "apps/api/src/main/java/com/eduverse/ExamGradingScales.java": ("100644", "93526eb552a5175c348f11538905cff95d7db486"),
    "apps/api/src/main/java/com/eduverse/ExamMarkedRosters.java": ("100644", "c5a00ad3288467cc2081aa3d704aec4febd2c0a4"),
    "apps/api/src/main/java/com/eduverse/ExamMarks.java": ("100644", "5b0ea09129ec7934e2619ad70f8f348902593a05"),
    "apps/api/src/main/java/com/eduverse/ExamReplacementCodec.java": ("100644", "c560ebf9f5f14b6e6332f9ef96943451ef38ad69"),
    "apps/api/src/main/java/com/eduverse/ExamWithdrawalObservation.java": ("100644", "44b8a6f7cf38d5099a5fe8e803495f53e2080bca"),
    "apps/api/src/main/java/com/eduverse/FacilityMoveInput.java": ("100644", "9bb0d90ef79bb5edb4238c87f68d3d7aea47b054"),
    "apps/api/src/main/java/com/eduverse/FamilyAttendance.java": ("100644", "5e18ff62d935516860976d62fa87a21f50f8ec5b"),
    "apps/api/src/main/java/com/eduverse/FamilyFees.java": ("100644", "f7a051ff0c70f6c5184ff88869ec976050f578c5"),
    "apps/api/src/main/java/com/eduverse/FeeInvoices.java": ("100644", "382aed89c291096b9584416b78464a93461afbc4"),
    "apps/api/src/main/java/com/eduverse/FeePaymentPreparation.java": ("100644", "a83a49dca319d8c6205ad7ebf2641350c9568b2b"),
    "apps/api/src/main/java/com/eduverse/FeePlans.java": ("100644", "063f9e6b191ef9a5469f145e2bb1d8ce524f636b"),
    "apps/api/src/main/java/com/eduverse/FeeRecordedPayments.java": ("100644", "a7f5f723d8f66d0f960b317a6a506215f907b9d4"),
    "apps/api/src/main/java/com/eduverse/Guardians.java": ("100644", "5ddbba6101607bb444531e2bbd906603811ba4a9"),
    "apps/api/src/main/java/com/eduverse/Homework.java": ("100644", "f0fb00265b16ffa4e4ee506f5ba426b6767416b5"),
    "apps/api/src/main/java/com/eduverse/HomeworkFeedbacks.java": ("100644", "13b5b1009a342e1f2b2b806b05a1131d8ba36eb0"),
    "apps/api/src/main/java/com/eduverse/HomeworkSubmissions.java": ("100644", "38ea60409fad351e8915730a173872d37bd926fb"),
    "apps/api/src/main/java/com/eduverse/HostelAllocations.java": ("100644", "1a088df53556db9285a75a61825921cc38de039e"),
    "apps/api/src/main/java/com/eduverse/LearnerDayTimetable.java": ("100644", "75c4f230cb8da675c34aaa5c420b10f7bc3b8216"),
    "apps/api/src/main/java/com/eduverse/LearnerWithdrawalWriterGuard.java": ("100644", "fbf3e53c1d3523a3ed6480c7cc6c22b7679d5671"),
    "apps/api/src/main/java/com/eduverse/MemberTransportTrips.java": ("100644", "0da440299df10a7a068658ed618311b11f69ab5f"),
    "apps/api/src/main/java/com/eduverse/OwnCourseExamSchedules.java": ("100644", "b952206465ddca2b0922761a78c18b27da26bbe7"),
    "apps/api/src/main/java/com/eduverse/OwnTeacherDayTimetable.java": ("100644", "b339bf56fa650d91a6ed20456645a20c8637f0d0"),
    "apps/api/src/main/java/com/eduverse/OwnerRotationInput.java": ("100644", "6536c5c9af83aea3c56227a1666dde1fea57ba87"),
    "apps/api/src/main/java/com/eduverse/PipelineCopyInputCodec.java": ("100644", "09ba4cf59c1e10f4aa76d1c434d0e51352da689e"),
    "apps/api/src/main/java/com/eduverse/PlacementProvenance.java": ("100644", "5688bce0bc58b7df65c5be9cef21cd537740c534"),
    "apps/api/src/main/java/com/eduverse/PlacementTransitionContext.java": ("100644", "c99b6213cd2da071d5e941bda4e31fc73736efaa"),
    "apps/api/src/main/java/com/eduverse/PlacementWriterLock.java": ("100644", "ca6d85a184000ca37fe5fa09a833ea11e7379b96"),
    "apps/api/src/main/java/com/eduverse/PlatformSchools.java": ("100644", "da8a4b8215d5f3613078783a03236b4675ab8330"),
    "apps/api/src/main/java/com/eduverse/PublicAdmissionForms.java": ("100644", "04c9c8cbebec12326346555eddf81b8ac61a316b"),
    "apps/api/src/main/java/com/eduverse/RecordedAdmissionStageSummaries.java": ("100644", "d1f89a5bcd72402fa8bebb7581473105784ff322"),
    "apps/api/src/main/java/com/eduverse/RecordedAttendanceSummaries.java": ("100644", "5265e8659ec9ba5045145c1390fe52f96044e203"),
    "apps/api/src/main/java/com/eduverse/RecordedFeeIntentObservation.java": ("100644", "cf82fb1e96ca07b72d57a55119af2a5ef659b83a"),
    "apps/api/src/main/java/com/eduverse/RecordedFeeReceiptSummaries.java": ("100644", "2e4f90c82385e2de1bb8859339ceb7c959256c2a"),
    "apps/api/src/main/java/com/eduverse/RecordedStockSummaries.java": ("100644", "01bcc051a58252b4de7eb6ded4a4df5a0e8d8d3d"),
    "apps/api/src/main/java/com/eduverse/ReportAttendanceEvidenceFormat.java": ("100644", "2f19b11fe929d482ed2c35a8f4fa3602629fd547"),
    "apps/api/src/main/java/com/eduverse/ReportCardAvailability.java": ("100644", "d4fcd63d0b01b99f949c605a4050f5e5f6438475"),
    "apps/api/src/main/java/com/eduverse/ReportCardCohorts.java": ("100644", "c31b7a62f5f062c5e6a69d42ba2ed44fa957bd07"),
    "apps/api/src/main/java/com/eduverse/ReportCardDrafts.java": ("100644", "5deff18fcfc7dabe8ac4cff5239eff3067423f31"),
    "apps/api/src/main/java/com/eduverse/ReportCardPdf.java": ("100644", "049f4065658f2f18bc7787903784cde4dd7e3543"),
    "apps/api/src/main/java/com/eduverse/ReportCardReleases.java": ("100644", "d4a7e5d5bf98cc1496cb9563dafcd02e2957dc79"),
    "apps/api/src/main/java/com/eduverse/ReportCardSchedules.java": ("100644", "3cf0680cdf00d4acb9c92e3452e21ada6ae20577"),
    "apps/api/src/main/java/com/eduverse/ReportCardTemplates.java": ("100644", "1e66da624a67e198140aa9b470db52aadda8d0ab"),
    "apps/api/src/main/java/com/eduverse/ReviewedAcademicClassCatalogueCopies.java": ("100644", "39755288913ccd0bff2f13f2f03b9b7b5a3416c6"),
    "apps/api/src/main/java/com/eduverse/ReviewedAcademicClassCreation.java": ("100644", "03d3f062012c3ce9cb17e0290f8a38eb610ded3e"),
    "apps/api/src/main/java/com/eduverse/ReviewedAcademicSubjectCatalogueCopies.java": ("100644", "0085689d9250cac01e16c95cac3346f2edead3e0"),
    "apps/api/src/main/java/com/eduverse/ReviewedAcademicSubjectCreation.java": ("100644", "56a8e380252815af2fd6ca2ef352bc877e66ba32"),
    "apps/api/src/main/java/com/eduverse/ReviewedAcademicTermCatalogueCopies.java": ("100644", "f17ee4a3ac7386c927a94bd3d39c51a58122e7f9"),
    "apps/api/src/main/java/com/eduverse/ReviewedAcademicTermCreation.java": ("100644", "fefd2d78759d4ab06bb14fd2b94b00e205a8200d"),
    "apps/api/src/main/java/com/eduverse/ReviewedAcademicYearCreation.java": ("100644", "7843f5d1bdfbb6845e4ad9b3fe09b1fde1ff1fab"),
    "apps/api/src/main/java/com/eduverse/ReviewedAdmissionIntakes.java": ("100644", "aa2802be89990a02f658499dd34469f4726977b6"),
    "apps/api/src/main/java/com/eduverse/ReviewedAdmissionPipelineCopies.java": ("100644", "b7ae71ecfc0279bf8191865d245d1cc8f4af1256"),
    "apps/api/src/main/java/com/eduverse/ReviewedCalendarDraftReplacements.java": ("100644", "3deaa4548e5652f92b8156f86d968f92d2763255"),
    "apps/api/src/main/java/com/eduverse/ReviewedClassStaff.java": ("100644", "ce13bc5b3f251bacf861e60d6e802aea750de4af"),
    "apps/api/src/main/java/com/eduverse/ReviewedExamDraftReplacements.java": ("100644", "92bda39fc287fd1dff5b54bf399f452537059fdb"),
    "apps/api/src/main/java/com/eduverse/ReviewedHomeworkCreations.java": ("100644", "c6864dd233c6bcdbfa39bf2055990a853f104c62"),
    "apps/api/src/main/java/com/eduverse/ReviewedManualPlacement.java": ("100644", "202dfee353fcbe058ed9bfe3e0b2c4e8eb5087f6"),
    "apps/api/src/main/java/com/eduverse/ReviewedManualTimetablePlacements.java": ("100644", "5aef3ac5ec3130bd9e573c7acc2432a55bddb99f"),
    "apps/api/src/main/java/com/eduverse/ReviewedModuleInput.java": ("100644", "b91d339d66c52f2e64554fa176357a3fc0bc93d6"),
    "apps/api/src/main/java/com/eduverse/ReviewedSchoolAccents.java": ("100644", "b4293f17611c7974ead0179cfa81c9720c73b912"),
    "apps/api/src/main/java/com/eduverse/ReviewedTimetableCopies.java": ("100644", "3fd3bac354c3dfb382cebe7e9d1dd318c462ae0e"),
    "apps/api/src/main/java/com/eduverse/ReviewedTransportSupervisorIssues.java": ("100644", "d0400702c0479a7dd980e507ba60f30c2b05d312"),
    "apps/api/src/main/java/com/eduverse/SchoolAcademicProgramsDraft.java": ("100644", "75fc7c246ad32140688ab34f7f4012b1862cbe9a"),
    "apps/api/src/main/java/com/eduverse/SchoolAcademicProgramsPublication.java": ("100644", "a885359624fa725b409796243b83cc08d0b57e62"),
    "apps/api/src/main/java/com/eduverse/SchoolAcademicRolloverApply.java": ("100644", "11a4e1aa9583e017fb42bc0cd19dadba022aa019"),
    "apps/api/src/main/java/com/eduverse/SchoolAcademicRolloverPreview.java": ("100644", "0538efd070758df96a0a37b0eac1f3452cf3aeb7"),
    "apps/api/src/main/java/com/eduverse/SchoolAcademicRolloverReview.java": ("100644", "0347a38f9e44012d8dcf78bb453bd605cbc6e7b2"),
    "apps/api/src/main/java/com/eduverse/SchoolAnnouncements.java": ("100644", "49c5bb8ec2a278873fbd39ceb72f42abd35b6c2d"),
    "apps/api/src/main/java/com/eduverse/SchoolAssets.java": ("100644", "95d792460b67e71c8f8391c0b6c7eb8f2c8bb37b"),
    "apps/api/src/main/java/com/eduverse/SchoolAuditTimeline.java": ("100644", "c3fa2b2f857866adca3cb64a9712401886a9667c"),
    "apps/api/src/main/java/com/eduverse/SchoolCalendarClosures.java": ("100644", "2cd59d10c0c073d35e54f422757ff53725dd9e80"),
    "apps/api/src/main/java/com/eduverse/SchoolCalendars.java": ("100644", "f0cb2a8133f07a39cf2fe064d22da311133b6d79"),
    "apps/api/src/main/java/com/eduverse/SchoolCampusAccess.java": ("100644", "f1b68cca82faed9e552d956b09cc2524c1768bfa"),
    "apps/api/src/main/java/com/eduverse/SchoolCampuses.java": ("100644", "3628920e20ccdfc55381268c214afd83910ee003"),
    "apps/api/src/main/java/com/eduverse/SchoolCanteen.java": ("100644", "b238a6d918a9ea123e6b0d6c17602a4961e7a4c7"),
    "apps/api/src/main/java/com/eduverse/SchoolCertificatePdf.java": ("100644", "9f1cf08a63c5caa7aa02b6e5f2b506f2f80c00bb"),
    "apps/api/src/main/java/com/eduverse/SchoolCertificates.java": ("100644", "78f24e7f2cf52c1602917d9ac0f88dff4c3ed503"),
    "apps/api/src/main/java/com/eduverse/SchoolConferences.java": ("100644", "ecd11bd4e5816a21d51bc8c88628d0def9a153aa"),
    "apps/api/src/main/java/com/eduverse/SchoolCurriculumObjectives.java": ("100644", "ebe56af60382d01f64ec3bbc889ac40eee92ba72"),
    "apps/api/src/main/java/com/eduverse/SchoolCustomPages.java": ("100644", "eaaf91096c686261ec85b56383712f4abd9f8ddc"),
    "apps/api/src/main/java/com/eduverse/SchoolDirectory.java": ("100644", "2140f8fc27f0df083f1933dbb8fb47dd88a95f13"),
    "apps/api/src/main/java/com/eduverse/SchoolEventRegistration.java": ("100644", "e24e62e69416277236e1dc039253924d359d25da"),
    "apps/api/src/main/java/com/eduverse/SchoolFacilities.java": ("100644", "2c59e146552a0ecad2719e294b4ec6b778939dc7"),
    "apps/api/src/main/java/com/eduverse/SchoolFacilityMaintenance.java": ("100644", "dc1237168f5b595a8bb4e268ef53ef59623209be"),
    "apps/api/src/main/java/com/eduverse/SchoolGraduationRecords.java": ("100644", "c2dfed6c7bfc24a2036daf2e7949d0ada0a324e1"),
    "apps/api/src/main/java/com/eduverse/SchoolHelpdesk.java": ("100644", "cc6c849a68a34bc470d17b335ce5c38e916ea98a"),
    "apps/api/src/main/java/com/eduverse/SchoolHelpdeskMessages.java": ("100644", "6ddb5b2619e8c8d925c049a342b4fa07011f24f0"),
    "apps/api/src/main/java/com/eduverse/SchoolHomepageSnapshots.java": ("100644", "d7b4b758017cac0473ee4f6ec808d4339a9f52d7"),
    "apps/api/src/main/java/com/eduverse/SchoolHostelAttendance.java": ("100644", "04dd6c1344ec88eee872921f71982ddecf715ef5"),
    "apps/api/src/main/java/com/eduverse/SchoolHostelInventory.java": ("100644", "cbacba39825d506726586921f8b6ab0f9ae29b58"),
    "apps/api/src/main/java/com/eduverse/SchoolInvitations.java": ("100644", "badb461fb01f7ee915ab3e98c4ee5aa50e8c9583"),
    "apps/api/src/main/java/com/eduverse/SchoolLearning.java": ("100644", "7cf1914195fa95b3df09cfdf7796e9dd7718a02e"),
    "apps/api/src/main/java/com/eduverse/SchoolLearningCompletion.java": ("100644", "1335a74402f736b91f994bbdf84cb7e22eb5f206"),
    "apps/api/src/main/java/com/eduverse/SchoolLearningQuizzes.java": ("100644", "31e662a2a4d08825d2954008610ffb000c2d7b73"),
    "apps/api/src/main/java/com/eduverse/SchoolLessonPlans.java": ("100644", "2c932d02025d7e1fed1105e7bb786f628e4cd546"),
    "apps/api/src/main/java/com/eduverse/SchoolLibrary.java": ("100644", "ff52c37e75584ff2c7b18ca8c6700f1e31087d2d"),
    "apps/api/src/main/java/com/eduverse/SchoolLibraryLoans.java": ("100644", "46fd813efa2b347a7ef534eca1e39dcbb31a8220"),
    "apps/api/src/main/java/com/eduverse/SchoolLibraryReservations.java": ("100644", "83dcb18593361a6fbb322f18bbed18a745ee5210"),
    "apps/api/src/main/java/com/eduverse/SchoolMembers.java": ("100644", "1971511d06f9911206422deb8ed68629b19738b2"),
    "apps/api/src/main/java/com/eduverse/SchoolModules.java": ("100644", "c2d53daa076dc64b898d45429e76574a9c0d542c"),
    "apps/api/src/main/java/com/eduverse/SchoolOperationalChecklists.java": ("100644", "bf0548670b7e239b2f6ae3797178c7495c3a9a25"),
    "apps/api/src/main/java/com/eduverse/SchoolOperations.java": ("100644", "98eb5ff989949236580092e98cfccedc3c2ed1af"),
    "apps/api/src/main/java/com/eduverse/SchoolOperationsExport.java": ("100644", "6cf559c67b99f5b3a0d1ba8bab195debd000523e"),
    "apps/api/src/main/java/com/eduverse/SchoolRoles.java": ("100644", "979ef8c138e0c551d92afcb382a1126bac537b07"),
    "apps/api/src/main/java/com/eduverse/SchoolStaffFollowups.java": ("100644", "c9cc3b697492a09feaa4ea048d25700190c13bfa"),
    "apps/api/src/main/java/com/eduverse/SchoolStaffLeave.java": ("100644", "f6e4a07bc0aff9ceef82858e08ba30f306476314"),
    "apps/api/src/main/java/com/eduverse/SchoolStaffSurveys.java": ("100644", "75dde97ad463e5d00746a1e9916401feef54fa09"),
    "apps/api/src/main/java/com/eduverse/SchoolStaffTerminology.java": ("100644", "03bce18f8260df0528704e8868f229fff39f8d18"),
    "apps/api/src/main/java/com/eduverse/SchoolStaffTime.java": ("100644", "ab5416965b4d71d498b054b594ca5e4787319266"),
    "apps/api/src/main/java/com/eduverse/SchoolStock.java": ("100644", "228df5f4cae2e8af7cbe859647d0c53d81f16d4e"),
    "apps/api/src/main/java/com/eduverse/SchoolStockAlerts.java": ("100644", "36468d4f0314f100c172602aced99d95443d6eb5"),
    "apps/api/src/main/java/com/eduverse/SchoolStudentRecognition.java": ("100644", "5f513cdf0b0e2afc125e63162beb0c0220a6858d"),
    "apps/api/src/main/java/com/eduverse/SchoolSubjectGroups.java": ("100644", "3bddcac0e03a3b3af461049ae56e9bad9897d0dc"),
    "apps/api/src/main/java/com/eduverse/SchoolTimetableSubstitutions.java": ("100644", "264d784c779470cbca6c726a6273c68ad33bb6b6"),
    "apps/api/src/main/java/com/eduverse/SchoolTransport.java": ("100644", "d44b4f2607d7f5cf3a8d30b8ccf1992e01a272dc"),
    "apps/api/src/main/java/com/eduverse/SchoolTransportAssignments.java": ("100644", "94aa065a942537dcca47b372d5eb51dde20a124e"),
    "apps/api/src/main/java/com/eduverse/SchoolWithdrawalLifecycle.java": ("100644", "c0127945005434a87fe554c5cce5199ae126233e"),
    "apps/api/src/main/java/com/eduverse/SchoolWithdrawalLifecycleService.java": ("100644", "a21328cacfeb7ca778a1272543a3b2b1e4e4bab1"),
    "apps/api/src/main/java/com/eduverse/SchoolWorkspaceAppearance.java": ("100644", "fd431d58d98d6f03c35ec0404983c025034d74fd"),
    "apps/api/src/main/java/com/eduverse/SelectedAcademicRolloverPreview.java": ("100644", "a94ddbffa8af2ff2e964bb15d85a195acf2cb540"),
    "apps/api/src/main/java/com/eduverse/SelectedCurriculumPublicationSummaries.java": ("100644", "9c05fffd19cd9a1ea82777b810ae122a1e3f4a90"),
    "apps/api/src/main/java/com/eduverse/StaffClassAgenda.java": ("100644", "854da955d6efaa0efdcaa4beea0228cc15776111"),
    "apps/api/src/main/java/com/eduverse/StaffExamMarkSessionMetadata.java": ("100644", "9038141be201338eb87c1cbe4814d29c5c5d83a3"),
    "apps/api/src/main/java/com/eduverse/StaffFeeInvoicePairLookup.java": ("100644", "e46337e31eac6eaf4d96978c1b00e9728304cf72"),
    "apps/api/src/main/java/com/eduverse/StaffHomeworkAgenda.java": ("100644", "a84a3ed1df554c346b0a0da1c441ade05af68716"),
    "apps/api/src/main/java/com/eduverse/StudentAccounts.java": ("100644", "19501615d101bdb907a2fa83f4c8eb076ba9d7a6"),
    "apps/api/src/main/java/com/eduverse/StudentPromotions.java": ("100644", "4ffaafaa9d75e8de5919ed6c1d57a0a3c43debf7"),
    "apps/api/src/main/java/com/eduverse/StudentRecords.java": ("100644", "64d6ac0b876ced86d6795c62f544fae16bb638cd"),
    "apps/api/src/main/java/com/eduverse/Timetable.java": ("100644", "121f02136788768c99c6faaf1204209d29147aa4"),
    "apps/api/src/main/java/com/eduverse/TransportSupervisors.java": ("100644", "1a0f0301b4d55889b04452ab90a20a1273b5d59d"),
    "apps/api/src/main/java/com/eduverse/TransportTrips.java": ("100644", "204a8a9eced12a5f8fd8db3f1d7a2efca18e41fd"),
    "apps/api/src/main/java/com/eduverse/TrustedPrintFonts.java": ("100644", "fa9e37718438c69b081f6d40c20a952cc945d880"),
    "apps/api/src/main/java/com/eduverse/WithdrawalParticipationEvidence.java": ("100644", "17ce0ed1a630ae73da88c8bbef31d4dadb0aced1"),
    "apps/api/src/main/java/com/eduverse/WithdrawalPlacementTargetEvidence.java": ("100644", "d8a4cfdcd304321d495299c981cc0b33fce7c2c2"),
    "apps/api/src/main/java/com/eduverse/WithdrawalReviewFingerprint.java": ("100644", "5ecc90bfff4953a6fa0ac3f424c117b0a6b5a20f"),
    "apps/api/src/main/java/com/eduverse/WorkspaceQuickLinks.java": ("100644", "48c985580eba944fa116090c4900dc061a80c835"),
    "apps/api/src/main/resources/application.yml": ("100644", "a3dba7bcc8f86e36f831f7375bd79d4fed2a65c6"),
    "apps/api/src/main/resources/db/migration/V11__class_staff_assignments.sql": ("100644", "b7650b95d6f91cde483037de25a06df3a4729105"),
    "apps/api/src/main/resources/db/migration/V130__reviewed_class_staff_history.sql": ("100644", "4a03556652ed49a000d633a39608fb1d1a24591d"),
    "apps/api/src/main/resources/db/migration/V19__class_timetable.sql": ("100644", "cb916580a5cb5ad2b5e14b373a64e6d220061613"),
    "apps/api/src/main/resources/db/migration/V1__tenant_directory.sql": ("100644", "edecba0fb55de1b589bc84f4131db1528b4a2b88"),
    "apps/api/src/main/resources/db/migration/V28__student_account_links.sql": ("100644", "2fc79fb48a4aea43d2baf95a24bfe5a862e9b05a"),
    "apps/api/src/main/resources/db/migration/V42__offline_fee_receipts.sql": ("100644", "4669614a3c238bd8ee8677103a51cebc5c2f5a9a"),
    "apps/api/src/main/resources/db/migration/V46__school_learning_courses.sql": ("100644", "c34a278e9005e330519530eca9ce03fae890cf32"),
    "apps/api/src/main/resources/db/migration/V47__private_learning_completion.sql": ("100644", "1af602334745e1c9ef1a6f32bb8a86b226e26154"),
    "apps/api/src/main/resources/db/migration/V55__school_conference_slots.sql": ("100644", "86a0686a9337cbbc3c675d6d08c54e3da278eb9f"),
    "apps/api/src/main/resources/db/migration/V56__learning_quizzes.sql": ("100644", "d863aa038917d28231aaaf330181436bc54fdeb1"),
    "apps/api/src/main/resources/db/migration/V70__confidential_staff_surveys.sql": ("100644", "9ae0fb4bc2b282084b94a0e78553726234a40d26"),
    "apps/api/src/main/resources/db/migration/V73__private_teacher_substitutions.sql": ("100644", "d28b06208f4c80edc08cf2fd641f7e77c2234169"),
    "apps/api/src/main/resources/db/migration/V7__class_attendance.sql": ("100644", "af0cc5e0f5cae0d8523ed5e7debaf1ce89678409"),
    "apps/api/src/main/resources/db/migration/V83__dated_lesson_plan_drafts.sql": ("100644", "87b9b81c7bcd7f050a380e7caff14af1eb398701"),
    "apps/api/src/test/java/com/eduverse/CanteenStaffReadCurrentAuthorityTest.java": ("100644", "90c3f6452e94515785174506677df9ccf8fd62f0"),
    "apps/api/src/test/java/com/eduverse/CurriculumDraftEditCurrentAuthorityTest.java": ("100644", "ceed592835adf1c43df09ce263680943d2924c6e"),
    "apps/api/src/test/java/com/eduverse/ExamGradeScaleReadCurrentAuthorityTest.java": ("100644", "f0b72619490d747a98b05387044fb689df5d8951"),
    "apps/api/src/test/java/com/eduverse/ExamMarkWriterAuthorityTest.java": ("100644", "13e1a84346f6c5d2c1ef93d9a90edcafdc19a800"),
    "apps/api/src/test/java/com/eduverse/FeePlanCreationLateAuthorityTest.java": ("100644", "5124ec2c93df6db54446e067d2bf3ab90d53a670"),
    "apps/api/src/test/java/com/eduverse/FeePlanLabelContractTest.java": ("100644", "b4f693274306c684a4004fd2ee2430b7869a2655"),
    "apps/api/src/test/java/com/eduverse/FeePlanReadCurrentAuthorityTest.java": ("100644", "496f14a395ea586ef88aea29cb9539859c73840e"),
    "apps/api/src/test/java/com/eduverse/GuardianChildCurrentMembershipContractTest.java": ("100644", "c50cab1bd17eeba9698efc007fe7457247f09b28"),
    "apps/api/src/test/java/com/eduverse/GuardianChildPageCurrentAuthorityTest.java": ("100644", "a7bc6ed920bb05f3cf8c7620c9b417ce09c0ff1a"),
    "apps/api/src/test/java/com/eduverse/GuardianConferenceSiblingScopeJourneyTest.java": ("100644", "5941a739917f32b2ae450b6257f67ee1886c0f78"),
    "apps/api/src/test/java/com/eduverse/GuardianInviteRedemptionCurrentAuthorityTest.java": ("100644", "b116904460d122ffe3e18bcaba26ccf2d5c81e90"),
    "apps/api/src/test/java/com/eduverse/HelpdeskCategoryCreateCurrentAuthorityTest.java": ("100644", "1d54530444d08dff6f0347c84dcc59609bc30a4b"),
    "apps/api/src/test/java/com/eduverse/HelpdeskOrphanRecoveryLateAuthorityTest.java": ("100644", "721cc50f93dedad9e5921b916f4d45cfea07b14e"),
    "apps/api/src/test/java/com/eduverse/HostelInventoryCurrentReadAuthorityTest.java": ("100644", "75a90619b734a5c62d7d391a83a0341341e8f38f"),
    "apps/api/src/test/java/com/eduverse/LearnerPublishedCourseProgressJourneyTest.java": ("100644", "f796d794bee7b6c87a86a4e050fba004d3b17d1d"),
    "apps/api/src/test/java/com/eduverse/LearningDraftEditLateAuthorityTest.java": ("100644", "ba4b7aebbb9739afc1561f100c90e8f421df269b"),
    "apps/api/src/test/java/com/eduverse/LearningQuizAccessTest.java": ("100644", "70e0b8e33b4da8dbbcb9c9a239d92a50401dca3a"),
    "apps/api/src/test/java/com/eduverse/LearningQuizMemberReadAuthorityTest.java": ("100644", "967e06d3e47fb461c422b997e5f1d2eb7e0beae9"),
    "apps/api/src/test/java/com/eduverse/LearningQuizStaffReadCurrentAuthorityTest.java": ("100644", "e5e29679f8c294190f18d224b719ab5be8241f28"),
    "apps/api/src/test/java/com/eduverse/LearningQuizWriterCurrentAuthorityTest.java": ("100644", "cf951b137dd158ebf261f20050149df581d6e086"),
    "apps/api/src/test/java/com/eduverse/LessonPlansTest.java": ("100644", "3a727219f8c0d9b586314f5b58b239cb553a03fb"),
    "apps/api/src/test/java/com/eduverse/ManualExamCreationAuthorityTest.java": ("100644", "388b9cdc0c74c4bbe3b53ec6b29c2910f6946b52"),
    "apps/api/src/test/java/com/eduverse/OperationalChecklistConfigureCurrentAuthorityTest.java": ("100644", "8c18d6102e9f8c0eae2987828e2887ff6060aad4"),
    "apps/api/src/test/java/com/eduverse/OwnTeacherDayTimetableTest.java": ("100644", "48f784cd755af029fcda4f995265f503d327478f"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeAmountContractTest.java": ("100644", "fe6fea03c25aa255a2828342d49b6624ff5e1087"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeIntentCurrentAuthorityTest.java": ("100644", "3ba46f17357fa479d77b1eb5ad5ea50204c2236c"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeOperationAuthorityContractTest.java": ("100644", "1b23ed64d523d9be42714265a7ea5cd70cf31d03"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeReversalCurrentAuthorityTest.java": ("100644", "60de14356d610ee380bbb57dc7925db7c13b71bf"),
    "apps/api/src/test/java/com/eduverse/ReportGuardianLinkReadContractTest.java": ("100644", "e5c7bf81357e8174f72783eebb18e7a127688083"),
    "apps/api/src/test/java/com/eduverse/ReportTemplateCurrentAuthorityTest.java": ("100644", "c25b5139b2d8781e74562cebc43bd50526892e8d"),
    "apps/api/src/test/java/com/eduverse/ReviewedConferenceRescheduleTest.java": ("100644", "85d6b571195420251aabc61164198d624af3d96b"),
    "apps/api/src/test/java/com/eduverse/ReviewedTimetableCopyTest.java": ("100644", "deb1ba86d9279747e93d2dc797660fa4721ec8f8"),
    "apps/api/src/test/java/com/eduverse/SchoolAssetReadCurrentAuthorityTest.java": ("100644", "8dfb91b4614c7432f41c79bdb3bbddabcdf53093"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningAppendAuthorityTest.java": ("100644", "271bddc2cc59bb21bcbcb558584e42fdb03a6867"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningCreateAuthorityTest.java": ("100644", "41973dc9a1cb1770081b181ebf6a83cdb588b690"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningStaffReadAuthorityTest.java": ("100644", "fe656545cb26ef7e059b3b3e913285dce567cc4e"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningTransitionAuthorityTest.java": ("100644", "8e226212bcd334bc8bf3066d153fb430b257bbde"),
    "apps/api/src/test/java/com/eduverse/SchoolStaffSurveysTest.java": ("100644", "d6a478b0255f0ef1df79389307c04492a8f3a65f"),
    "apps/api/src/test/java/com/eduverse/StaffCalendarEventCreateAuthorityTest.java": ("100644", "16be9ee1ac238160a90cd64d5575e0ff5a9f8888"),
    "apps/api/src/test/java/com/eduverse/StaffLibraryLoanReadAuthorityTest.java": ("100644", "a9227c75bb25ef835c7ccec6732c0fcbffe8fa49"),
    "apps/api/src/test/java/com/eduverse/StaffSurveyTransitionAuthorityTest.java": ("100644", "7c6ab72c970c46bd795f2591724a2471abd00228"),
    "apps/api/src/test/java/com/eduverse/StaffTerminologyConfigureCurrentAuthorityTest.java": ("100644", "480c764879510f970e98c2c6307028c864c81e07"),
    "apps/api/src/test/java/com/eduverse/StudentRecordReadAuthorityTest.java": ("100644", "1f831a427c287d96e027626b16874620b7ad3c6f"),
    "apps/api/src/test/java/com/eduverse/WithdrawalConferenceBookingGuardTest.java": ("100644", "81b7eb898eec1944d711779efc9c1c224bd7792f"),
    "apps/api/src/test/java/com/eduverse/WithdrawalLearningContinuationGuardTest.java": ("100644", "f3035a9cf2634dd2b40ec522984e7f5eff487437"),
    "apps/api/src/test/java/com/eduverse/WorkspaceQuickLinkConfigureCurrentAuthorityTest.java": ("100644", "6dc1de6cf512cb86a7ea8387d37441810d578b88"),
    "apps/mobile/lib/features/workspace/data/conference_wall_clock.dart": ("100644", "e62e9627b7bb39f6a6f7e7aaa40ed18406b577e1"),
    "apps/mobile/lib/features/workspace/data/guardian_conferences.dart": ("100644", "72cfd74c4c4d1a0d4f7aa258b6f196e7b0e42fb2"),
    "apps/mobile/lib/features/workspace/data/issued_invoice_recorded_evidence.dart": ("100644", "d8cf9d5c2ada0d4b06d86a6771d1e4a670dc45e1"),
    "apps/mobile/lib/features/workspace/data/managed_class_conference_schedule.dart": ("100644", "3789533a86ab01b6109a96a5c854e4708dc527dd"),
    "apps/mobile/lib/features/workspace/data/reviewed_admission_pipeline_copy.dart": ("100644", "ef93d2833ff2ba5a61510bad650189dac362d5b6"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_course_append.dart": ("100644", "c16e54ceff0ad83878b3380152dbef7d5e48fa24"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_course_publication.dart": ("100644", "5ad987123258bced1d0c044f3ed35275185b72cb"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_report_approval.dart": ("100644", "6ad4f93c6bf626b7022061c2e8376d307cabe161"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_report_release.dart": ("100644", "cf8c86d68ac3f83e1323b19f748af1589c5d3f6f"),
    "apps/mobile/lib/features/workspace/data/reviewed_campus_catalogue_creation.dart": ("100644", "ef035e1b1d3882c5c4feb7953825244707376a17"),
    "apps/mobile/lib/features/workspace/data/reviewed_class_calendar_event_publication.dart": ("100644", "c46acdd476ef85c4b86909a343ccb44608f76ea6"),
    "apps/mobile/lib/features/workspace/data/reviewed_manual_exam_draft.dart": ("100644", "872a578557ddb01bed5df8e128613f490fe208cb"),
    "apps/mobile/lib/features/workspace/data/reviewed_report_template_creation.dart": ("100644", "d8568590617adb2143749952371790eef8d6851f"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_mark_approval.dart": ("100644", "dbd96c431389159bd45bba07361c953d9467b61b"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_mark_correction.dart": ("100644", "9c0c487580ffc53d8348ed1262c886499fabd63f"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_mark_release.dart": ("100644", "132ae37c8d68e1322ef40b9cccfb56b8eb9b712f"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_receipt_reversal.dart": ("100644", "91a56efa2f0cca668cfbd9ee566a8ed760cd0267"),
    "apps/mobile/lib/features/workspace/data/reviewed_student_name.dart": ("100644", "fbaeadb4b5c345a2dc33bb4cb8fb858a38b92acd"),
    "apps/mobile/lib/features/workspace/data/reviewed_timetable_term_copy.dart": ("100644", "11eb739ebbf9740242330dfe1507f4dccbab7178"),
    "apps/mobile/lib/features/workspace/data/school_directory.dart": ("100644", "a5bc90a39b4fdc7b2a61ca19b41c411e63204af2"),
    "apps/mobile/lib/features/workspace/data/staff_assigned_learning.dart": ("100644", "3ea6babd81feac39414f8ff46c259871cc7f14e0"),
    "apps/mobile/lib/features/workspace/data/staff_assigned_quiz_author.dart": ("100644", "e9b6859e8dcdeb9d70008c3df4cf781c9020aae5"),
    "apps/mobile/lib/features/workspace/presentation/academic_browse.dart": ("100644", "dfb85ed7295b987c71887c8fc5adc925cc526b47"),
    "apps/mobile/lib/features/workspace/presentation/guardian_conference_view.dart": ("100644", "58d97cda984273603237846b96aae5c0dd6a6e0e"),
    "apps/mobile/lib/features/workspace/presentation/issued_invoice_reference_view.dart": ("100644", "deeda6971f55a0c6a99e6886ac02aff6da8225a3"),
    "apps/mobile/lib/features/workspace/presentation/managed_class_conference_schedule_view.dart": ("100644", "46f03282c2f49287a79fece45c5b502432773bdf"),
    "apps/mobile/lib/features/workspace/presentation/paged_students.dart": ("100644", "45797e98889492ac16975354ad9df1a01921bdbc"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_admission_pipeline_copy_view.dart": ("100644", "64be6102cae640aaebb7158e341d089c08323150"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_course_append_view.dart": ("100644", "aa3dac4155cf235b9752dfae4a53f1184e191e26"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_course_publication_view.dart": ("100644", "8127f1f7d59745eb896aa9997ad055e65f854345"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_report_approval_view.dart": ("100644", "1380ab898bd78d3b1b1103d9d9ef4faf7a98ec78"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_report_release_view.dart": ("100644", "524f4e6e43c2a7d525fd069b29033b36bb37315d"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_campus_catalogue_creation_view.dart": ("100644", "877c3b98d7148e39b2cbef3e54b7d6d26e9f5ef3"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_class_calendar_event_publication_view.dart": ("100644", "e832b3d52055ef39c6a00398327fa7757d19ebe7"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_manual_exam_draft_view.dart": ("100644", "d70d8c560d03cd8dd2a8520fd3319a535e71e461"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_report_template_creation_view.dart": ("100644", "4f70e0b693ab070dd948d672adab30fd5e83d3e5"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_staff_mark_approval_view.dart": ("100644", "47badec702b931b5fe35fbb8bc207d8e0279944d"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_staff_mark_correction_view.dart": ("100644", "47c0f6be5c426da5730cde3fed77330c199b4dea"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_staff_mark_release_view.dart": ("100644", "28e2eaeba1ddb8a48893b59747efc09112f28904"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_student_name_view.dart": ("100644", "d1e39c121dc87b9f2ffb48ae5a0f2f6afb26932d"),
    "apps/mobile/lib/features/workspace/presentation/school_calendar_view.dart": ("100644", "2923697be45a496d5cb304de4536f8f1e6dbbf56"),
    "apps/mobile/lib/features/workspace/presentation/staff_admission_pipelines_view.dart": ("100644", "8da9982eb5ae07e7f59e6e6c8323e97f77c6a789"),
    "apps/mobile/lib/features/workspace/presentation/staff_assigned_learning_view.dart": ("100644", "a8d49d9224bea9aa2130ba90459026680acd6e45"),
    "apps/mobile/lib/features/workspace/presentation/staff_assigned_quiz_author_view.dart": ("100644", "3ffe2c4dce3e46db6fa3245433671632aa9e95df"),
    "apps/mobile/lib/features/workspace/presentation/staff_exam_schedule_view.dart": ("100644", "4f01557d79f230ceb7a6a443d399cd3271484b73"),
    "apps/mobile/lib/features/workspace/presentation/staff_recorded_marks_view.dart": ("100644", "15fc877ece8bfa222d8944370e24cce12e670c0d"),
    "apps/mobile/lib/features/workspace/presentation/staff_report_review_view.dart": ("100644", "37ac8e6c6836bfea0c1c4c11b96085647042e82c"),
    "apps/mobile/lib/features/workspace/presentation/staff_report_templates_view.dart": ("100644", "b51a84d4bdb10924db0768241ee0b5c259043c73"),
    "apps/mobile/lib/features/workspace/presentation/workspace_screen.dart": ("100644", "39470eefdc5381f218b5c664c115ce2d8120e41b"),
    "apps/mobile/qa/test_native_packaging.py": ("100644", "fd923395f9eebedfe8d1209a3bb531e93153a81a"),
    "apps/mobile/test/guardian_conferences_test.dart": ("100644", "7ee1be6b337e468c97997c6597d8fcb0a58d2aca"),
    "apps/mobile/test/managed_class_conference_schedule_test.dart": ("100644", "f3a87ecefb4cec246131f21c7a23d96d7eb6ff52"),
    "apps/mobile/test/offline_attendance_journal_conformance_test.dart": ("100644", "ccf4252712a48d7e3c1b946f04e1a3be52f0f50a"),
    "apps/mobile/test/reviewed_admission_pipeline_copy_test.dart": ("100644", "6db9a61171cd54010b46d92d5d1f023406f60b3d"),
    "apps/mobile/test/reviewed_assigned_course_append_test.dart": ("100644", "63a7890d4cdaf9efc0a9b372594d91d7b6db2b81"),
    "apps/mobile/test/reviewed_assigned_course_publication_test.dart": ("100644", "d30c5f4da381cf5cb836cdf347c94d11024d0aa5"),
    "apps/mobile/test/reviewed_assigned_report_approval_test.dart": ("100644", "225202d9168f3a747359ab8c066427d24c276c26"),
    "apps/mobile/test/reviewed_assigned_report_release_test.dart": ("100644", "b14c5fabf0476520c6bf3ecca9dbd6611cf33ad0"),
    "apps/mobile/test/reviewed_campus_catalogue_creation_test.dart": ("100644", "fe7b6f6e5b8feb60cf3392b1010eca0d90d79f4f"),
    "apps/mobile/test/reviewed_class_calendar_event_publication_test.dart": ("100644", "632fdf29dcc999eb59396b229414989beff5e57c"),
    "apps/mobile/test/reviewed_manual_exam_draft_test.dart": ("100644", "128ccc8a6ab582b40b783062ecc6375edb170e96"),
    "apps/mobile/test/reviewed_manual_term_creation_test.dart": ("100644", "b9c6945497ebfd62492f49beef71aa31a4b64401"),
    "apps/mobile/test/reviewed_report_template_creation_test.dart": ("100644", "93ad136d9792e9eb618741a082589ff2003475a2"),
    "apps/mobile/test/reviewed_staff_mark_approval_test.dart": ("100644", "d94ff6120a86066896beffd1d1ffab53837c0fed"),
    "apps/mobile/test/reviewed_staff_mark_correction_test.dart": ("100644", "90964f467b586aff40f4f82f3e26c1206d155dcc"),
    "apps/mobile/test/reviewed_staff_mark_release_test.dart": ("100644", "e22e6011ad7174f558dd3636e9fb2429b79bab71"),
    "apps/mobile/test/reviewed_staff_receipt_reversal_test.dart": ("100644", "5f00c9f1a5c15e50209766531b7a683b337ed9b1"),
    "apps/mobile/test/reviewed_student_name_test.dart": ("100644", "35e0bc91251ac933efb5ffcabce8fe284097b588"),
    "apps/mobile/test/reviewed_timetable_term_copy_test.dart": ("100644", "8358815a7227803b2ee27181668421b86fde16a9"),
    "apps/mobile/test/staff_assigned_learning_test.dart": ("100644", "cd35cd6cef74d97d43a120ab78f1ea7469c7bc76"),
    "apps/mobile/test/staff_assigned_quiz_author_test.dart": ("100644", "6bb5935f699b90fe80d3b9c9dfe7f9d6bbed06aa"),
    "apps/mobile/test/student_recognition_test.dart": ("100644", "a7a307c48a013b03565289e980682b431f1871b1"),
    "apps/mobile/test/support/offline_attendance_journal_conformance.dart": ("100644", "70807d0867c894aa0263dd0f82214fb065c945ac"),
    "apps/web/app/auth/callback/route.ts": ("100644", "39679635eebaa975950b8817e25a69746dbe78d4"),
    "apps/web/app/auth/login/route.ts": ("100644", "0fd5a0856391bc2e5879884c5778681a2f5988dd"),
    "apps/web/app/auth/logout/route.ts": ("100644", "02add505528033df2e6b1bb839fe6923bd1b1f81"),
    "apps/web/app/layout.tsx": ("100644", "10eb48dd3ee060587fd801a9b90add4dd9e15fad"),
    "apps/web/app/workspace/[schoolId]/admissions/[caseId]/guardian-access/page.tsx": ("100644", "386ce01f86be4c9a8827e81233083807e72b9f3b"),
    "apps/web/app/workspace/[schoolId]/conference-slots/[slotId]/page.tsx": ("100644", "f8a32131a9b55f0ab525d8a8747036a474d3cb76"),
    "apps/web/app/workspace/[schoolId]/conference-slots/access.ts": ("100644", "cd9fb46a1315a44bfa06ac553145234f5858adfe"),
    "apps/web/app/workspace/[schoolId]/conference-slots/actions.ts": ("100644", "d0689c11465f2db6f68ba97b74b619cb019b083f"),
    "apps/web/app/workspace/[schoolId]/conference-slots/forms.tsx": ("100644", "08b2c5d39af9f1cb420e2b69936da113aa953cb8"),
    "apps/web/app/workspace/[schoolId]/conference-slots/page.tsx": ("100644", "159a2afa051d18636a0d0a7a467aba55c97a5eda"),
    "apps/web/app/workspace/[schoolId]/conference-slots/times.tsx": ("100644", "869e3f7cb210001fd9663f0114202b71a758448a"),
    "apps/web/app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/access.ts": ("100644", "bdde7402129877e5d71bd81f263977207196a9c2"),
    "apps/web/app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/actions.ts": ("100644", "09a2fc73f49e6c87cd0c53d175b96cee3da37ddc"),
    "apps/web/app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/check/[receipt]/page.tsx": ("100644", "edc23fcd36c24ae11f30899df7a2fcb2cb565484"),
    "apps/web/app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/page.tsx": ("100644", "23d018459675f52969037a432e08eef12992b5ec"),
    "apps/web/app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/record-form.tsx": ("100644", "6751489fc39b748197e451d67b87e93945b7dd0a"),
    "apps/web/app/workspace/[schoolId]/fees/invoices/[invoiceId]/recorded-payments/reverse-form.tsx": ("100644", "c25f0de2f745520c617acbef68b0202d228813be"),
    "apps/web/app/workspace/[schoolId]/homework/frame.tsx": ("100644", "5d58bf204a21b94e333ce622e7ddb31cc822ec52"),
    "apps/web/app/workspace/[schoolId]/inventory-stock/page.tsx": ("100644", "639635c92d15f1649eea9a7c505c0bd5a2c43da7"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/edit-actions.ts": ("100644", "0c737d528f2312719dcc4a71865003eabbff9f1d"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/edit-forms.tsx": ("100644", "4c17a726ee0df1ef1f46b9c207aa8753faa60196"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/page.tsx": ("100644", "4d6e85e330860ed1d9c461044c29d652ff35176a"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/[quizId]/page.tsx": ("100644", "33c7ebf4c95739cd3fdd2f01874b5bb7213bd9ab"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/[quizId]/preview/page.tsx": ("100644", "c8657b26b8056650deba72a4ce3a4c21c9e9c323"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/access.ts": ("100644", "c3fa45370c90dd865fb1024742c9ed4c34f2242f"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/actions.ts": ("100644", "d87825b943664b76257915f99fcb177f9f8a5a2f"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/forms.tsx": ("100644", "9d4a88cb99e553168313cea2e6c10eedcaf6553e"),
    "apps/web/app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/page.tsx": ("100644", "04d72ad939b92e38b12836614d486ca6788c169e"),
    "apps/web/app/workspace/[schoolId]/learning-courses/access.ts": ("100644", "e9f816c0b5432f2fbcbafe78d6fc836dff33bd83"),
    "apps/web/app/workspace/[schoolId]/learning-courses/actions.ts": ("100644", "f2da1d6621e3c9dae70460ce0c6abf5124f929f9"),
    "apps/web/app/workspace/[schoolId]/learning-courses/forms.tsx": ("100644", "f3fde86ad9a01b616961877a71c9143c56d4e4cf"),
    "apps/web/app/workspace/[schoolId]/learning-courses/page.tsx": ("100644", "5eac450e8eb00ecacdb84502e6ad7783b5a6f2a9"),
    "apps/web/app/workspace/[schoolId]/my-conferences/actions.ts": ("100644", "2f8fa5d14dc4d3f00a211ae120a16f957c93fbb8"),
    "apps/web/app/workspace/[schoolId]/my-conferences/conferences.module.css": ("100644", "331d68ce2c018cf2dd8e30f427d47a8026ad4cd0"),
    "apps/web/app/workspace/[schoolId]/my-conferences/page.tsx": ("100644", "9a208a74c8aa673c46e5373bf5237eb0b1091583"),
    "apps/web/app/workspace/[schoolId]/my-conferences/reschedule/actions.ts": ("100644", "0af93568186e4efea9d6191ac1fd0fc07c0017f0"),
    "apps/web/app/workspace/[schoolId]/my-conferences/reschedule/form.tsx": ("100644", "7f8cc294c4a6e0cb4e3d2d217534465d9fb00810"),
    "apps/web/app/workspace/[schoolId]/my-conferences/reschedule/page.tsx": ("100644", "a1a5a1d45d588d3de752d9c1b820bac6ea3ee1e8"),
    "apps/web/app/workspace/[schoolId]/my-conferences/review-form.tsx": ("100644", "dd18de66375ea94c5c8b1b30381dd6113bc87931"),
    "apps/web/app/workspace/[schoolId]/my-invoices/[invoiceId]/receipts/page.tsx": ("100644", "fdac8490aa9ead371e9cd07030f1ca165cc20508"),
    "apps/web/app/workspace/[schoolId]/my-learning/completion-actions.ts": ("100644", "f86eb783cd2570a138fa1662044f94268ab83305"),
    "apps/web/app/workspace/[schoolId]/my-learning/completion-view.tsx": ("100644", "a116aed7a0c6ed5acea6a6046f97aef8c261909a"),
    "apps/web/app/workspace/[schoolId]/my-learning/courses/[courseId]/continue/page.tsx": ("100644", "dedd1cc4cdb35176ff4c2419c8139caf7aa86e82"),
    "apps/web/app/workspace/[schoolId]/my-learning/courses/[courseId]/lessons/[lessonId]/completion/page.tsx": ("100644", "4b452733f969af4df9d16d789b9ed37eb24d4ad6"),
    "apps/web/app/workspace/[schoolId]/my-learning/courses/[courseId]/lessons/[lessonId]/page.tsx": ("100644", "58ab58420869089c8ac9e0672db9010a2d22592c"),
    "apps/web/app/workspace/[schoolId]/my-learning/courses/[courseId]/published-exams/page.tsx": ("100644", "6157aa2dd0ce5d913c2a0559a4dd60b7b0fbb46a"),
    "apps/web/app/workspace/[schoolId]/my-learning/error.tsx": ("100644", "fed4db7bf2c89600138bd6b2599aa366af6cc829"),
    "apps/web/app/workspace/[schoolId]/my-learning/learning.module.css": ("100644", "344594a30f781af68377c88f8a2f908a4c6fc37c"),
    "apps/web/app/workspace/[schoolId]/my-learning/page.tsx": ("100644", "752d00366ba38f70aa57927efcb2c6cea0a87f4e"),
    "apps/web/app/workspace/[schoolId]/my-learning/quizzes/actions.ts": ("100644", "6be7a46c3c8fedcb70be03ad48b5fd35a604648c"),
    "apps/web/app/workspace/[schoolId]/my-learning/quizzes/answer-form.tsx": ("100644", "51d51ac537f0b14b4639df2e597dfb33b505d05b"),
    "apps/web/app/workspace/[schoolId]/my-learning/quizzes/entry.tsx": ("100644", "8a6de149b76c054385775d99f25645006a37395e"),
    "apps/web/app/workspace/[schoolId]/my-learning/quizzes/page.tsx": ("100644", "3235c819842b671e3c5e705fbcc9a1806e256773"),
    "apps/web/app/workspace/[schoolId]/my-learning/quizzes/quizzes.module.css": ("100644", "00cee1c01564cde7786e496a02026b6bf00cb7cd"),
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
    "apps/web/app/workspace/[schoolId]/students/[studentId]/guardians/actions.ts": ("100644", "11e90e5fc041b998474017abffc5bf0139ff2d1c"),
    "apps/web/app/workspace/[schoolId]/students/[studentId]/guardians/forms.tsx": ("100644", "40a347880a828e8d2cea308d8dddcfb88a74b153"),
    "apps/web/app/workspace/[schoolId]/students/[studentId]/guardians/page.tsx": ("100644", "0b8b00f68ae9a1ce81de7063d9165faa4f11e7d7"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/editor.tsx": ("100644", "3a8aaf500bd0b1da0d5f0e0989378a54a3e4d22c"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/text.tsx": ("100644", "357af5cdf17f533166e41a9ee14079cbc8cce7c6"),
    "apps/web/app/workspace/page.tsx": ("100644", "f16b663ba8965e67ee1d07497f088d174bdba472"),
    "apps/web/e2e/conference-reservation-readback.spec.ts": ("100644", "62962c5b96c6a6f1031b9f7d9ff9e535d1590b61"),
    "apps/web/e2e/family-receipts.spec.ts": ("100644", "c45eddd80e87002bb21e0975defb621340e3c72e"),
    "apps/web/e2e/fixture.mjs": ("100644", "9a6a5a3533d5c1db491083fc42b9c59d9e0a6cfe"),
    "apps/web/e2e/learning-draft-edits.spec.ts": ("100644", "66d59e279a48d8743141c854cc4ad68b1357a21d"),
    "apps/web/e2e/learning-staff.spec.ts": ("100644", "4d168ec1d33754fff33fc7b5a6d5db183f49d95a"),
    "apps/web/e2e/member-conferences.spec.ts": ("100644", "162010a4fd56c5a7f0f3ceb4973e741098f6d960"),
    "apps/web/e2e/member-learning-progress.spec.ts": ("100644", "7f2e1076af234cb65a2e4e467df4e8b2cf445367"),
    "apps/web/e2e/member-learning.spec.ts": ("100644", "89b1cdf6e385f1fe05461f74979fed72d38aea39"),
    "apps/web/e2e/my-staff-survey-fixture.mjs": ("100644", "63577fe557554cf40dbca831e67ecd425a4f9a9d"),
    "apps/web/e2e/my-staff-surveys.spec.ts": ("100644", "0c32dc36b7474a7e19d6c9d309b5fda0e0d56dd8"),
    "apps/web/e2e/own-course-published-exams-fixture.mjs": ("100644", "e414ce07de8a86723f4274c5b132a4ddf93ae9ef"),
    "apps/web/e2e/own-course-published-exams.spec.ts": ("100644", "2b197e8dcb4ae3494484e80251561ea8a3f6bb97"),
    "apps/web/e2e/recorded-fee-payments.spec.ts": ("100644", "e98774949265792b888e438ef295ea183b4d3b4b"),
    "apps/web/e2e/staff-conference-offset-manual.spec.ts": ("100644", "15f003bbe9e9bf9970a31f55088e08d83c3433f5"),
    "apps/web/e2e/staff-conference-slots.spec.ts": ("100644", "747bf9dcf2dd759ba66914eb48ea841a6df2d523"),
    "apps/web/e2e/staff-quiz-authoring.spec.ts": ("100644", "6aa9271951ed18b7d0f791a242efa1c6b5dc392a"),
    "apps/web/e2e/staff-survey-admin-fixture.mjs": ("100644", "71ab2bbf50a3e253652429ae3e2063b55756d736"),
    "apps/web/e2e/staff-survey-admin.spec.ts": ("100644", "83412463b4bf98ba96274999cad249186daf3ac3"),
    "apps/web/e2e/stock-alerts.spec.ts": ("100644", "4edda42f67ecc128b07586bf98ab3a8e34c3e171"),
    "apps/web/lib/academic-view.ts": ("100644", "55641ce7e988586de1c8026d4810b718d8332950"),
    "apps/web/lib/api.ts": ("100644", "26144479a6b280cbb779635e5cfb14ea9e57143e"),
    "apps/web/lib/assigned-class-api.ts": ("100644", "f39f33b821997de4ff190c35a3a9ef9094e07121"),
    "apps/web/lib/auth.ts": ("100644", "eeed5eb045cb71f337389d4121ec2e66c8804b9a"),
    "apps/web/lib/conference-reschedule-api.ts": ("100644", "a8ed25779e27589250efa9c31094ff76f96945bf"),
    "apps/web/lib/conference-reschedule-contracts.ts": ("100644", "c928dc1e342cb39474f6bb8d2ed440bcc94c17ee"),
    "apps/web/lib/conference-reschedule-ticket.ts": ("100644", "c4e0c92fb9683c4a1bd4783df23a2c2dad1b5028"),
    "apps/web/lib/contracts.ts": ("100644", "503a9c5c97ef731759c2b9fa9205f9d3caa73513"),
    "apps/web/lib/dated-lesson-plan-api.ts": ("100644", "84920f71345b9c606b6b8c458cc23b658aa68a56"),
    "apps/web/lib/dated-lesson-plan-contracts.ts": ("100644", "a07897f7b0cb325a7e69c1fa751524e3574c3c7d"),
    "apps/web/lib/dated-lesson-plan-ticket.ts": ("100644", "ade5fa6088a216715084779988518dcfc176ac4b"),
    "apps/web/lib/family-receipt-contracts.ts": ("100644", "ea8b330062d079f099c48598f7a103d16bd977c4"),
    "apps/web/lib/family-receipts.ts": ("100644", "d9a7fbf19ecd7a71d857c3a64b8c723826f3d2a0"),
    "apps/web/lib/fee-invoices.ts": ("100644", "59d466444b67b2df2d4331984a5eff5d84e194d0"),
    "apps/web/lib/guardian-api.ts": ("100644", "a408980af6f5b0e86262cb40618a81d346bbb242"),
    "apps/web/lib/guardian-contracts.ts": ("100644", "aad37432aa70e6b3b8c0e9ee97b03e93a80e0fcd"),
    "apps/web/lib/learning-staff-api.ts": ("100644", "eeba9454b7b61e0116360e5bd7e7fd3b2e74b30a"),
    "apps/web/lib/learning-staff-contracts.ts": ("100644", "f3819dff1c96930c2f0a8959c13aa972de9a10a7"),
    "apps/web/lib/member-conference-api.ts": ("100644", "1823e1d33a249495974e015a975a94117ada0463"),
    "apps/web/lib/member-conference-contracts.ts": ("100644", "478c14e91bff57f19147cc759f9d5f15a94c5326"),
    "apps/web/lib/member-conference-reservation-read.ts": ("100644", "46b6d04be4a3105bbf82e2789c501612825096f6"),
    "apps/web/lib/member-conference-ticket.ts": ("100644", "278d16d8487064d124d032221a8fe52030f6a93e"),
    "apps/web/lib/member-learning-api.ts": ("100644", "163b6f94c3fc2503eb35d37d58919cb59ed43c5b"),
    "apps/web/lib/member-learning-contracts.ts": ("100644", "38bbc5a3b7c9de958153c22133ec0dbc461a8125"),
    "apps/web/lib/member-learning-progress-api.ts": ("100644", "6ce5531fb3bbadd60facc1326c187b6242e6780c"),
    "apps/web/lib/member-learning-progress-contracts.ts": ("100644", "0743bea4dd9e4ecd12ffb4e7062bd714b98ef51b"),
    "apps/web/lib/member-quiz-api.ts": ("100644", "d2f737bce3fa80292876bc6b67ae40831ba83141"),
    "apps/web/lib/member-quiz-contracts.ts": ("100644", "de7ae825c859d1e22ac37ac3e13f86e2abb8fe04"),
    "apps/web/lib/member-quiz-ticket.ts": ("100644", "b0fd6c6d59db617821363bf71e487b358249098c"),
    "apps/web/lib/my-staff-survey-api.ts": ("100644", "21a43066058b9faaa68da2cdb1ea223d532ff03f"),
    "apps/web/lib/my-staff-survey-contracts.ts": ("100644", "bc3aeefc80e2926a1ad89c97f6b945f46b31e5d6"),
    "apps/web/lib/my-staff-survey-ticket.ts": ("100644", "e26ea1ecec8a1425dc798db91e6ee05645e7302f"),
    "apps/web/lib/original-lesson-api.ts": ("100644", "f82f36a3bf29ea8dc721070a0ebf894b6727ec1f"),
    "apps/web/lib/original-lesson-ticket.ts": ("100644", "13286084efeaf8418d507a670aed3993d125af88"),
    "apps/web/lib/own-course-continuation.ts": ("100644", "c0ee395cfbcc4af0526ae6119ec26c15350ba006"),
    "apps/web/lib/own-course-published-exams.ts": ("100644", "4d307592344a16211ecd95c8bb3739736f752a71"),
    "apps/web/lib/own-regular-timetable.ts": ("100644", "7bd43c94d1aa79536acddde633bb2ad4e854cdd3"),
    "apps/web/lib/own-teacher-day-api.ts": ("100644", "d5626d9dda102d01e5b7c3ecbf3df346d7626266"),
    "apps/web/lib/own-teacher-day-contracts.ts": ("100644", "12fb08fb40dbfc1b6e370bd3276e61e7d7e16ab9"),
    "apps/web/lib/recorded-fee-payments.ts": ("100644", "2271b67e6af6b289ac26f2d2552bedccf8779fcf"),
    "apps/web/lib/school-modules.ts": ("100644", "85feebaa4b1345d5b65e5da39b481efa2510fd37"),
    "apps/web/lib/signed-browser-launch.ts": ("100644", "0538c3c5e97d4a7d5547a825f833e6acd0bef29a"),
    "apps/web/lib/signed-browser-preflight.ts": ("100644", "720a786ebd2c00cf34826c0f1fcee8fab274e15a"),
    "apps/web/lib/staff-conference-api.ts": ("100644", "ce3b518cf46e796f2bd9b83422beb4c123998ef8"),
    "apps/web/lib/staff-conference-contracts.ts": ("100644", "8fcbcec452a34f2b7d2b9d8288551b55cc1a3074"),
    "apps/web/lib/staff-quiz-api.ts": ("100644", "55feecbd7b8463566cbf13d96c463df5bf8b6d3f"),
    "apps/web/lib/staff-quiz-contracts.ts": ("100644", "3e730136460c98ac7898435ca4ac5080fb861d93"),
    "apps/web/lib/staff-survey-admin-api.ts": ("100644", "3cf2a50e231cb22197012ac2b4d7442dcf2607d8"),
    "apps/web/lib/staff-survey-admin-contracts.ts": ("100644", "40cc3d5a80f2fa1722aaa8c60e7548141a2aa9c8"),
    "apps/web/lib/staff-survey-capability-api.ts": ("100644", "3226fb5dcb871d5a13bb12b729ffa18c8242007b"),
    "apps/web/lib/staff-survey-capability-contracts.ts": ("100644", "a6d9be0f5d60300e925d2e8aad99a8585b49c904"),
    "apps/web/lib/stock-read-authority.ts": ("100644", "16fc739f5a1524b4702953fdcfad6d8f2db78e37"),
    "apps/web/lib/stock-register-api.ts": ("100644", "be0cd96cbf673371b219759040cd3bd4c6fd21c0"),
    "apps/web/lib/student-homework-api.ts": ("100644", "6a832e021cc828652eaac9630480b17ee23d0df5"),
    "apps/web/next.config.ts": ("100644", "86dbc45bfa1c3c73687163ee5687303880ddd437"),
    "apps/web/package-lock.json": ("100644", "51535a3376f4187ed718784512eb5eb2185b8383"),
    "apps/web/package.json": ("100644", "9eb017b3b13672246e1de00edd82debee86a65c5"),
    "apps/web/playwright.conference-browser-live.config.ts": ("100644", "e5c5b08fc34496c7de3b486296e4e468f7fb4e39"),
    "apps/web/playwright.learning-browser-live.config.ts": ("100644", "134499939bcc7c707c2a55d8ce7611aa2da1ef04"),
    "apps/web/playwright.quiz-browser-live.config.ts": ("100644", "fb71281198b690721831b0f8c92c6d7133c11c4a"),
    "apps/web/playwright.staff-survey-browser-live.config.ts": ("100644", "045003db0009138f94bd0b7cc993b1c3e12b3d74"),
    "apps/web/qa-conference-browser-live/conference.spec.ts": ("100644", "2f9d7d3a8728b74cbc7e12b0a953ea4cf0b6bd49"),
    "apps/web/qa-learning-browser-live/learning.spec.ts": ("100644", "b99047e8a2b359db4ca0c7434a762830af24b720"),
    "apps/web/qa-lesson-plans-live/exact-occurrence.test.mjs": ("100644", "98f4df0dbbcc52479393f6a3fedd9ad540cc2378"),
    "apps/web/qa-quiz-browser-live/quiz.spec.ts": ("100644", "4feedc56b4d65b19b68bd1d1cc5aa84d3d7c0317"),
    "apps/web/qa-recorded-payment-continuity-live/exact-issued-ledger.test.mjs": ("100644", "63d885aac1f603b94e0a3e339138b39a93c2b73d"),
    "apps/web/qa-staff-survey-browser-live/survey.spec.ts": ("100644", "5bc741456ed7c6245a3269f3aa191c1aa8b706fd"),
    "apps/web/qa-staff-surveys-live/confidentiality.test.mjs": ("100644", "79fee56c2b2d1964b35d8495ca5081edf5b0b13b"),
    "apps/web/test/conference-reschedule-page.test.ts": ("100644", "72484018423c419544eac86c3026406615998c45"),
    "apps/web/test/conference-reschedule.test.ts": ("100644", "8ae39bcf47a867d1ffb8f99086f700c1832ae63b"),
    "apps/web/test/family-quiz-score-return.test.ts": ("100644", "b0c5ad7aae79c5a4c86bf9396f47e9f42897e948"),
    "apps/web/test/guardian-browser-linked-targets.test.ts": ("100644", "8d8f520ffa759d6268118e0b4a0bd26d2ff471f8"),
    "apps/web/test/guardian-link-confirmation.test.ts": ("100644", "926040883b10e8a667c8eb3ae901a47a74657bfc"),
    "apps/web/test/learning-staff.test.ts": ("100644", "ff6d64804e87ed7fb5e688aacee74e0ec361cebf"),
    "apps/web/test/member-conference-confirmation.test.ts": ("100644", "c87b98e61c103d12ffcbe6f5507b93fdfad7417f"),
    "apps/web/test/member-conference-reservation-read.test.ts": ("100644", "cd94acc2d2b6bd7ad6e3bbc3f2ec84c591f889f1"),
    "apps/web/test/member-conference-review-return.test.ts": ("100644", "1ffd5cd994190b2cfb1f4e786731efca08b6c23a"),
    "apps/web/test/member-conference.test.ts": ("100644", "c7cf287f0c1acc3ee4a6fc634b5f39425b47a058"),
    "apps/web/test/member-learning-completion-receipt.test.ts": ("100644", "0a4e068dc426ffad207e3e07c3b4704852e489ee"),
    "apps/web/test/member-learning-progress.test.ts": ("100644", "7fabc4c339a278c8d3d75ef7a094cafa872a362c"),
    "apps/web/test/member-learning.test.ts": ("100644", "3ceb5269d91aec3e4addab210d00f8cdcc698391"),
    "apps/web/test/member-quiz-edit-answers.test.ts": ("100644", "6ac427e2674c77d9b77c2a5b44634693816c987a"),
    "apps/web/test/member-quiz.test.ts": ("100644", "0bc582c685d1a513f8eb9eeb778f4ec5c33c5a02"),
    "apps/web/test/my-staff-survey-closed-results-handoff.test.ts": ("100644", "4587f0ec0f830424febd4a78d39344eff0128c2e"),
    "apps/web/test/my-staff-survey-status-check.test.ts": ("100644", "22903cc4fd123ba4120844c7a27845fd7c637f62"),
    "apps/web/test/my-staff-survey.test.ts": ("100644", "a1fc47db020b8a6c2b8e79b32e5bdda3cdc6068a"),
    "apps/web/test/own-course-exam-point.test.ts": ("100644", "3ce53192273cb0c9ad1405c9d4c3f2e6192b1f8f"),
    "apps/web/test/own-course-published-exams.test.ts": ("100644", "a87a8a7369a0567583a7b2fe8632f8ebb7141065"),
    "apps/web/test/staff-conference-assignment-outage.test.ts": ("100644", "64bc0d12b2de92dd284980dd4a5d4e59536d2583"),
    "apps/web/test/staff-conference-offset-choices.test.ts": ("100644", "d7b9cb24575c8d7ac37a4981461bbf5d1381643b"),
    "apps/web/test/staff-conference.test.ts": ("100644", "a7927a1550181d76c1a1a022a454cbceacfda892"),
    "apps/web/test/staff-course-quiz-handoff.test.ts": ("100644", "1137b9c48bd5b4dcedcadca591b4d6934cd2cd94"),
    "apps/web/test/staff-fee-write-receipt.test.ts": ("100644", "a3dc3d60b3f366ed07cb3864f8ea91baa7750825"),
    "apps/web/test/staff-guardian-receipt-continuity.test.ts": ("100644", "391a8a1a8cb19019130b67eba68ea81435a1dc0e"),
    "apps/web/test/staff-quiz-whole-preview.test.ts": ("100644", "fa7edcb60d31430624dd97ba070b895d1c602a57"),
    "apps/web/test/staff-quiz.test.ts": ("100644", "a6f663ae3590d4f9c10d8acd902e0d553327f258"),
    "apps/web/test/staff-receipt-reversal-check.test.ts": ("100644", "12b9fb26aec1bb7d8b5ab040a95cb5f27c0996df"),
    "apps/web/test/staff-survey-admin.test.ts": ("100644", "5d33de83cf9c7f30211e93e6e283b864ff2a7666"),
    "apps/web/test/staff-survey-exact-revision.test.ts": ("100644", "ab5697ec3f1f783a6ffb9ca28034437d2485059c"),
    "apps/web/test/stock-alert-triage.test.ts": ("100644", "72de09d7a42a373b675aa62fd9479d1040362473"),
    "apps/web/test/stock-movement-review.test.ts": ("100644", "aed448da06a502c798743d45b76da382ad6f7c9b"),
    "apps/web/test/stock-read-authority.test.ts": ("100644", "4401be0e14b40e1603f0d22a9b50d385b46bfe52"),
    "apps/web/tsconfig.json": ("100644", "4680cd98bee186f10fa23376b26a0210d6a0ad33"),
    "compose.yaml": ("100644", "312a36ee55e36eca8a906f0f2109faca4f94a126"),
    "contracts/openapi/conferences.yaml": ("100644", "7220448bfc4928356e3e5b80ddd6b0e3005e9fd4"),
    "contracts/openapi/invoice-recorded-integrity.yaml": ("100644", "326a7722b369ecba9ad064d21d5c0407b0aac965"),
    "contracts/openapi/learning-quizzes.yaml": ("100644", "d25813c39cddfb010d5d4253e430dc28d4598561"),
    "contracts/openapi/learning.yaml": ("100644", "eb70a4008a30ee187f8a2be6ff1d944c4cf4d59f"),
    "contracts/openapi/own-course-published-exams.yaml": ("100644", "9b2840fedcc6aa9965e8780737b4fbb274b9bb67"),
    "contracts/openapi/reviewed-conference-reschedule.yaml": ("100644", "7a69ff0fcafb82307f773b41d56af4220dfef7cf"),
    "contracts/openapi/staff-surveys.yaml": ("100644", "0e071ade0252edd6e6ba67c8f6f253cae56c6257"),
    "docs/ACCEPTANCE_MATRIX.md": ("100644", "30171c8cf5ce786b28c88e55654df48a4cbddb9b"),
    "docs/IMPLEMENTATION_TRACKER.md": ("100644", "0d54ce4f87151f1d15525e9f10450c1b1f4bd153"),
    "docs/NEXT_MILESTONE.md": ("100644", "a16666bb49684e0340e4295bf3605a6bcaf20406"),
    "docs/SIGNED_ATTENDANCE_CORRECTION_BROWSER_CANDIDATE_GATE.md": ("100644", "bc5b866e92454e35a723ac43b4567f9b938df998"),
    "docs/SIGNED_ATTENDANCE_CORRECTION_BROWSER_SCOPE.md": ("100644", "170388ed5c199dd4548cb7a5d9a13834c25aee0c"),
    "docs/SIGNED_ATTENDANCE_CORRECTION_BROWSER_V2_CANDIDATE_GATE.md": ("100644", "1ed1f8987d9c56ffcd6b32fc9a3a00caf56cb347"),
    "docs/SIGNED_COMBINED_SCOPE_CANDIDATE_GATE.md": ("100644", "96fd899c4f1971fe014b9e55282fb6f8e0cf82fa"),
    "docs/SIGNED_COMBINED_TRANSPORT_CAMPUS_SCOPE.md": ("100644", "b9f68fe1c2595b6b50bd3758f2edf39038730b06"),
    "docs/SIGNED_CONFERENCE_BROWSER_SCOPE.md": ("100644", "40493ccd76c1d8dba3f878ece0a867568336786c"),
    "docs/SIGNED_CONFERENCE_CANDIDATE_GATE.md": ("100644", "4702c532ba1221186113222b3f6bc76ac47fcef6"),
    "docs/SIGNED_CONFERENCE_V2_CANDIDATE_GATE.md": ("100644", "2ed4651164642a0aae6062985dc8533a061ea912"),
    "docs/SIGNED_CONFERENCE_V3_CANDIDATE_GATE.md": ("100644", "eb5eaa39dba9ed0a819ecd41f279b2ab6effceda"),
    "docs/SIGNED_CONFERENCE_V4_CANDIDATE_GATE.md": ("100644", "fc8e52c5c4feb1f46b67f1344a7da8ea6739eace"),
    "docs/SIGNED_CONFERENCE_V5_CANDIDATE_GATE.md": ("100644", "54171afcfe3035c389c351138b3a9c0b732f264e"),
    "docs/SIGNED_CONFERENCE_V6_CANDIDATE_GATE.md": ("100644", "dc21efa50498f73e490150e1ab8db81fb11a7889"),
    "docs/SIGNED_DUAL_GUARDIAN_CANDIDATE_GATE.md": ("100644", "f4a609c409eaad7cbb590615cf699676cdbcf8b4"),
    "docs/SIGNED_LEARNING_BROWSER_SCOPE.md": ("100644", "1b90669efb3ee046c9efa49de6f8e25e4775ba18"),
    "docs/SIGNED_LEARNING_CANDIDATE_GATE.md": ("100644", "1d025acbcdb29a7196a1b4f8b3396a37dda2c973"),
    "docs/SIGNED_ORIGINAL_TEACHER_BROWSER_SCOPE.md": ("100644", "8a91af490ad439de8465cebafaf003ca18c24565"),
    "docs/SIGNED_ORIGINAL_TEACHER_CANDIDATE_GATE.md": ("100644", "c33c75e9b12ae791b94f73df20045524159cfdaf"),
    "docs/SIGNED_PROGRAMS_CANDIDATE_GATE.md": ("100644", "0373d663a2eafc72d9a71d877149f00197035da6"),
    "docs/SIGNED_QUIZ_BROWSER_CANDIDATE_GATE.md": ("100644", "551e95a25ed67b561dd462843ef89c81f2c68c00"),
    "docs/SIGNED_QUIZ_BROWSER_SCOPE.md": ("100644", "a401b16dd232cb502c9e4fba1a7aa9b2f32cdd64"),
    "docs/SIGNED_RECORDED_FEE_BROWSER_CANDIDATE_GATE.md": ("100644", "fee5ed9506db51dde592571997a3f35731164d94"),
    "docs/SIGNED_RECORDED_FEE_BROWSER_SCOPE.md": ("100644", "47711207d5414242bf4da0e492a0c12af5f28fff"),
    "docs/SIGNED_REVIEWED_ROLLOVER_CANDIDATE_GATE.md": ("100644", "117018a559ea2f1770052a645187249a5f072346"),
    "docs/SIGNED_REVIEWED_ROLLOVER_SCOPE.md": ("100644", "b8209ca9105e627e8ca47602d6d69132e44c09a4"),
    "docs/SIGNED_SAME_GUARDIAN_CANDIDATE_GATE.md": ("100644", "78e4d22b46f019587f5109e3b61f96a42731008b"),
    "docs/SIGNED_STAFF_ADMISSION_CANDIDATE_GATE.md": ("100644", "bcd660a4fd9554abd4a9c0bb1da0867515c2f7a6"),
    "docs/SIGNED_STAFF_SURVEY_BROWSER_SCOPE.md": ("100644", "6a9e62c1c7a4b533522822efa4c8192d5c5c1cc7"),
    "docs/SIGNED_STAFF_SURVEY_CANDIDATE_GATE.md": ("100644", "177b907535b63c80ba6fb8d72399ea14f516ae87"),
    "docs/SIGNED_STUDENT_LIFECYCLE_CANDIDATE_GATE.md": ("100644", "6c3126bd80d7965855abbeb2613c4adff13719ee"),
    "docs/SIGNED_STUDENT_LIFECYCLE_SCOPE.md": ("100644", "34412c5142c0af08f05b5c8671f0507f22904655"),
    "infra/keycloak/eduverse-realm.json": ("100644", "ae9a6e8392c6ffbcb7497e1cd5724ebf74f3de6c"),
    "infra/postgres/01-role.sh": ("100644", "7057d4cd9ae045bd2fc90935f2c947faa53406ff"),
    "infra/postgres/live-conference-browser-owner.sql": ("100644", "3854f10620ddce24519983c309d7b37fb07eb31e"),
    "infra/postgres/live-conference-browser.sql": ("100644", "002a52ed5e7d9044bd6c362826a7a60be7d24d4f"),
    "infra/postgres/live-learning-browser-owner.sql": ("100644", "ab17252a0ecc9e88dbdb555406dc91626b1728ed"),
    "infra/postgres/live-learning-browser.sql": ("100644", "65ade9f122417329e8054650f6f7706b357a72a3"),
    "infra/postgres/live-lesson-plans.sql": ("100644", "0fed9cdc4f25733307aeaaf890a20ddcc64e4ad8"),
    "infra/postgres/live-quiz-browser-owner.sql": ("100644", "0ac91052f018b6f4ba7dd6b6800607ac9f655bc2"),
    "infra/postgres/live-quiz-browser.sql": ("100644", "f2d5a52fdd8f7901d5402f87f1faec72d8f6370a"),
    "infra/postgres/live-recorded-payment-continuity.sql": ("100644", "ef9eff7ead976b43a696f20de934599be688228b"),
    "infra/postgres/live-staff-survey-browser-owner.sql": ("100644", "0d96ef3ec5579135a3056c38261e403e4a969ed8"),
    "infra/postgres/live-staff-survey-browser.sql": ("100644", "401386c082afc47bbd0bfe18b79f7ce17fc1ccfe"),
    "infra/postgres/live-staff-surveys.sql": ("100644", "75a926eef4b569b39beab54b8a24e52b857e6262"),
    "qa/offline_sqlcipher_host_probe/bin/journal_probe.dart": ("100644", "394469b4a783266d2442b8e26910f9ef0d039ca4"),
    "qa/offline_sqlcipher_host_probe/journal_contract/HOST_PROCESS_PROBE.md": ("100644", "bd9eb03b208554ea969e699a1d3bb6b8e932a9de"),
    "qa/offline_sqlcipher_host_probe/journal_contract/README.md": ("100644", "cd72ba40fa9a024d554398da0c916f5ee9456f03"),
    "qa/offline_sqlcipher_host_probe/journal_contract/oracle_fixture.dart": ("100644", "ee9c561eaa75cfb015f1529196ce1db2fed568ed"),
    "qa/offline_sqlcipher_host_probe/journal_contract/supervisor_fixture.py": ("100644", "306189466488416bf17dc8e393be3bfc7f9832ee"),
    "scripts/lib/live-keycloak-fixtures.py": ("100644", "2686aec0beef4a56a87bfb94913ee068fcb75086"),
    "scripts/qa/candidate_validation.py": ("100644", "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30"),
    "scripts/qa/live-attendance-correction-browser-identities.py": ("100644", "5d35afe5334cb279ea2b9b59ffb0e14e70982e17"),
    "scripts/qa/live-conference-browser-identities.py": ("100644", "f467adf1fa7815350f28b81e4bddb92f14279509"),
    "scripts/qa/live-learning-browser-identities.py": ("100644", "e7bb952fdb07d6dbf8ffb9d4bb32550f64736854"),
    "scripts/qa/live-recorded-fee-browser-identities.py": ("100644", "19725264e490dd52912277eb49248ca99d64492a"),
    "scripts/qa/live-staff-survey-browser-identities.py": ("100644", "3892ee7e7fda2bcbc709ad1dc895d1437527ca32"),
    "scripts/qa/offline_sqlcipher_journal_process.py": ("100644", "d0de9947c6fa9157cd3d19c3e1393000689f4e5b"),
    "scripts/qa/offline_sqlcipher_journal_process_v2.py": ("100644", "5cb6d7cca270fe3882780df4da4e414b54d7c186"),
    "scripts/qa/offline_sqlcipher_journal_process_v3.py": ("100644", "c8a1f1e06fa8a2ad926101ffdd46a95a06dd0e64"),
    "scripts/qa/offline_sqlcipher_journal_process_v4.py": ("100644", "80a85a3c71a50691c9506814244dc81619266fd5"),
    "scripts/qa/run-signed-attendance-correction-browser.sh": ("100644", "ff0edef189873f9b8acc6772f94b9750b0762fb1"),
    "scripts/qa/run-signed-combined-scope.py": ("100644", "5c3ce89484c48d019a851f90ceeb452be36ca0f8"),
    "scripts/qa/run-signed-conference-browser.sh": ("100644", "e215a399eb733ca6fbaf59721da62949447a56b9"),
    "scripts/qa/run-signed-dual-guardian-browser.sh": ("100644", "68294c99a213d8803defaef74a4ad80526258223"),
    "scripts/qa/run-signed-learning-browser.sh": ("100644", "e2a42121c834c6f63afda6b9372a1fe25215ef66"),
    "scripts/qa/run-signed-original-teacher-browser.sh": ("100644", "cf9953fd1f6df2c619d48e1157fdf2bc14fddb11"),
    "scripts/qa/run-signed-programs-browser.sh": ("100644", "e34a8e73e83cf7926a9aab3e7cc83fb48f41034c"),
    "scripts/qa/run-signed-quiz-browser.sh": ("100644", "a9ed74743ded2b5353077c2396777bef828b5cb2"),
    "scripts/qa/run-signed-recorded-fee-browser.sh": ("100644", "8bfe6bea25f9545c6399dcb7bf85c4a561a7357e"),
    "scripts/qa/run-signed-reviewed-rollover.py": ("100644", "16de70f38450bcaa8116e6297c0acfd1be0db7f0"),
    "scripts/qa/run-signed-same-guardian-browser.sh": ("100644", "fcaecf0894d45a2164bdfa38e442f76559b9e95b"),
    "scripts/qa/run-signed-school-profiles.py": ("100644", "002d9af4f7e7470497266e86fdb5c5bdbafa41ee"),
    "scripts/qa/run-signed-staff-survey-browser.sh": ("100644", "64b4c56eced87205c93358f62e284653072500b9"),
    "scripts/qa/run-signed-student-lifecycle.py": ("100644", "642197d9fbb2ed1b3218af019c74ca5adda538f0"),
    "scripts/qa/signed_attendance_correction_browser_candidate.py": ("100644", "1f3ec13a110eaa7a15a003c73644c83fe51feeca"),
    "scripts/qa/signed_attendance_correction_browser_v2_candidate.py": ("100644", "8c968b17839582252bd31dcb7fc79d22a7254ae1"),
    "scripts/qa/signed_combined_scope_candidate.py": ("100644", "6463bc17181977a84ecfac2f5103b8cab721c3ba"),
    "scripts/qa/signed_conference_candidate.py": ("100644", "ddf1d366e87ab23dff00698f2b2ea7debce0c1a4"),
    "scripts/qa/signed_conference_v2_candidate.py": ("100644", "fb8448cfd91b6f332746032497385f61730e9df2"),
    "scripts/qa/signed_conference_v3_candidate.py": ("100644", "0fb4fdc556477ab9299eaf41d1b462a41ec620d7"),
    "scripts/qa/signed_conference_v4_candidate.py": ("100644", "8f5175a719686079eb4b964d0202986c311ac882"),
    "scripts/qa/signed_conference_v5_candidate.py": ("100644", "a2cdc32bc84813b22a549600b87756115fe92d6c"),
    "scripts/qa/signed_conference_v6_candidate.py": ("100644", "c6ad62b89f5684056f0a82ea70d7083bb7c196ff"),
    "scripts/qa/signed_dual_guardian_candidate.py": ("100644", "9c570259a5dfc9d8248de633a99320d6669d5f5b"),
    "scripts/qa/signed_learning_candidate.py": ("100644", "4fe43867951d0032bce844a6705f735fc9d1138b"),
    "scripts/qa/signed_original_teacher_candidate.py": ("100644", "4bc7661adc7c62f1331433d3d274e42dfc4f7cd8"),
    "scripts/qa/signed_programs_candidate.py": ("100644", "932714ebf09c235d253f2cb0d71f531be11ebe6d"),
    "scripts/qa/signed_quiz_browser_candidate.py": ("100644", "db71b0e582f49e8c7dcf77e0380cfdbde05c2a6b"),
    "scripts/qa/signed_recorded_fee_browser_candidate.py": ("100644", "d139b4f546e80e32d3e3dbe1af2ab15b1c0e4b57"),
    "scripts/qa/signed_reviewed_rollover_candidate.py": ("100644", "0031cd9978ff5e71647dd20b64bca40258c323bd"),
    "scripts/qa/signed_same_guardian_candidate.py": ("100644", "7f9f3bbe4ea8d011c97978a64d2c9bb75c01df13"),
    "scripts/qa/signed_staff_admission_candidate.py": ("100644", "78ce031f80b477cae95f1e0b7a6135e553a45c6b"),
    "scripts/qa/signed_staff_survey_candidate.py": ("100644", "31df76937c01981fcf7f391f843fc98144ba878d"),
    "scripts/qa/signed_student_lifecycle_candidate.py": ("100644", "df827ac49d943b10277b7faef9e50aa319fa8f4d"),
    "scripts/qa/test_signed_attendance_correction_browser_candidate.py": ("100644", "e6aa6755e1795fdd90f6bd3c54b13582ad3ce4f5"),
    "scripts/qa/test_signed_attendance_correction_browser_v2_candidate.py": ("100644", "eebd80c985db21a4391b24a5d1f195e60bf84fe4"),
    "scripts/qa/test_signed_combined_scope_candidate.py": ("100644", "9ccb59a03aad3f8720f92885387081b56809ce86"),
    "scripts/qa/test_signed_conference_candidate.py": ("100644", "6ece2a8ef70af9a58361f551554a6108bf2d8a15"),
    "scripts/qa/test_signed_conference_v2_candidate.py": ("100644", "94dd8055486d09b6dd0fe2014108c37622098983"),
    "scripts/qa/test_signed_conference_v3_candidate.py": ("100644", "4301086e5438dbbcbeb070c4a4b7a748fa44998f"),
    "scripts/qa/test_signed_conference_v4_candidate.py": ("100644", "81aac134b0a290f98e8861c37a5bf956d8f96500"),
    "scripts/qa/test_signed_conference_v5_candidate.py": ("100644", "ae0c3cdca75eeb276aa0ea9d07cd76416069f98e"),
    "scripts/qa/test_signed_conference_v6_candidate.py": ("100644", "da406d006b1ab801e9dcbcc82c23c9a1c181176d"),
    "scripts/qa/test_signed_dual_guardian_candidate.py": ("100644", "3062430cef17f81a0e9feba538da47296b8c1d1f"),
    "scripts/qa/test_signed_learning_candidate.py": ("100644", "758f981b5299d587f482f3beb35c96389eb89feb"),
    "scripts/qa/test_signed_original_teacher_candidate.py": ("100644", "441b4a8e49a3b09d65454c6da2d80b8ede4a54c5"),
    "scripts/qa/test_signed_programs_candidate.py": ("100644", "ef09db88d09586ec07500212d49702681ca13183"),
    "scripts/qa/test_signed_quiz_browser_candidate.py": ("100644", "110d3e47a8f37d30e685fe01ec194c9e50a158bc"),
    "scripts/qa/test_signed_recorded_fee_browser_candidate.py": ("100644", "0280865383a3d1cccf80344c41298930fd9c6d2c"),
    "scripts/qa/test_signed_reviewed_rollover_candidate.py": ("100644", "c17cd63abaa610f32af9cfacd715508290926fdb"),
    "scripts/qa/test_signed_same_guardian_candidate.py": ("100644", "4fa407876068cdb266921fb0ae34253cbb2a8ab8"),
    "scripts/qa/test_signed_staff_admission_candidate.py": ("100644", "48b273dc2329d62dce8858306f0afc133df96dc3"),
    "scripts/qa/test_signed_staff_survey_candidate.py": ("100644", "93d1f0cd779bc64dad8a189ce3afb52895a36122"),
    "scripts/qa/test_signed_student_lifecycle_candidate.py": ("100644", "1b7cc642e12ef7a84da936480241adc0c4a56edc"),
    "scripts/test-live.sh": ("100755", "09ea12c5e9cde53bcc1bd54e8f893fb4eddfdcdf"),
}
APPROVED_PRODUCT = "3a3e75b2acafabce2659017959c0eaed10541f0f"
APPROVED_TREE = "877700e13defed45b3fc4e38131e96b80ae167bb"
CONTROL_ADDITIONS = {
    ".github/workflows/signed-guardian-invitation-browser-candidate.yml",
    "docs/SIGNED_GUARDIAN_INVITATION_BROWSER_CANDIDATE_GATE.md",
    "scripts/qa/signed_guardian_invitation_browser_candidate.py",
    "scripts/qa/test_signed_guardian_invitation_browser_candidate.py",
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact guardian-invitation browser paths")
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
    need(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= 6, "unexpected change count")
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
    # Exact reviewed six blobs; not a generic protected paths allowlist.
    need(changes(root, parent, value["candidate"]) == {p: ("A", b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed six additions")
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
            print("Verified exact six signed guardian-invitation browser additions; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Signed guardian-invitation browser candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
