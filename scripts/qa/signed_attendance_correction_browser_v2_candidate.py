"""One-case signed attendance correction browser candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/signed-attendance-correction-browser-v2-candidate.yml"
MANIFEST = ".github/qa/signed-attendance-correction-browser-v2-candidate.json"
PINS = {
    "apps/web/playwright.attendance-correction-browser-live.config.ts": "ce8576639500f7a5e263a96bf017f8b5ff14fc44",
    "apps/web/qa-attendance-correction-browser-live/attendance-correction.spec.ts": "bc61cc60cf9adcb8a5fc5f82847ff5d7216e11f0",
    "docs/SIGNED_ATTENDANCE_CORRECTION_BROWSER_SCOPE.md": "170388ed5c199dd4548cb7a5d9a13834c25aee0c",
    "infra/postgres/live-attendance-correction-browser-owner.sql": "8625fff99a34725621f723dd03973b022c4e71f8",
    "infra/postgres/live-attendance-correction-browser.sql": "3a71d7333911c51387b717b9c5be109071f8ebd8",
    "scripts/qa/live-attendance-correction-browser-identities.py": "5d35afe5334cb279ea2b9b59ffb0e14e70982e17",
    "scripts/qa/run-signed-attendance-correction-browser.sh": "ff0edef189873f9b8acc6772f94b9750b0762fb1",
}
LEGACY_PINS = {
    ".github/qa/candidate-validation.json": ("100644", "3845de010c4eec6195a8660e6364194830bf7643"),
    ".github/qa/offline-sqlcipher-analyzer-diagnostic.json": ("100644", "3c798191d49ea58d4bda4315475394d92a9c82ca"),
    ".github/qa/offline-sqlcipher-host-probe-v2.json": ("100644", "c1473ff82b16e8919858be7bde1406699a901c9d"),
    ".github/qa/offline-sqlcipher-host-probe-v3.json": ("100644", "7b02fc5ce99b5fcac5239b4a7985e8b944607fe0"),
    ".github/qa/offline-sqlcipher-host-probe.json": ("100644", "138f06305d86712ae61ce2e6bdd9c13be04b0ede"),
    ".github/qa/offline-sqlcipher-provenance.json": ("100644", "633fb180471bf6284bf417af1026200f718ec37a"),
    ".github/qa/offline-sqlcipher-resolution-candidate.json": ("100644", "7b567fda52bb38ef5527c13d480e50f7d49d2656"),
    ".github/qa/signed-attendance-correction-browser-candidate.json": ("100644", "02df327d981695d477b3db2f36b02a601276057b"),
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
    ".github/qa/signed-recorded-fee-browser-candidate.json": ("100644", "9a269adfc5e5a3abfe8f0ad04a122772888187e6"),
    ".github/qa/signed-reviewed-rollover-candidate.json": ("100644", "c56a77225c5058230335a6e0e1d5e6423af95cd9"),
    ".github/qa/signed-same-guardian-candidate.json": ("100644", "059073887f8a56aa3864ed6be66621b62bc9f5ef"),
    ".github/qa/signed-staff-admission-candidate.json": ("100644", "4e54f50f748e5a996c315b8ade3681d3fdb18f1f"),
    ".github/qa/signed-staff-survey-candidate.json": ("100644", "9ac3f611fbb717c46adb17286b02567c7b1940bb"),
    ".github/qa/signed-student-lifecycle-candidate.json": ("100644", "5871d0bcdca6c441c54f58e7d559d573ad9634af"),
    ".github/workflows/candidate-validation.yml": ("100644", "258ee9cce26bcefac84c99204b95e3a1ebec1e5b"),
    ".github/workflows/live-acceptance.yml": ("100644", "39596a1a3667d84422a2c791b61813bf87f95ba8"),
    ".github/workflows/offline-sqlcipher-analyzer-diagnostic.yml": ("100644", "2da3d9edf75b80299aa8d6f0bc4de07fe7cfb829"),
    ".github/workflows/offline-sqlcipher-host-probe-v2.yml": ("100644", "2a3c69d8145340fb2828dc6d5e6545c8c3c70c17"),
    ".github/workflows/offline-sqlcipher-host-probe-v3.yml": ("100644", "b632c590c611cd3b98f1bb0ebb93a3a6fbcec728"),
    ".github/workflows/offline-sqlcipher-host-probe.yml": ("100644", "658637a1e80ae5ccfd1cc3228f3e10bc3d9c96cf"),
    ".github/workflows/offline-sqlcipher-provenance.yml": ("100644", "a24dc033f42dcee8dc235b4d69e28462f7c51b44"),
    ".github/workflows/offline-sqlcipher-resolution-candidate.yml": ("100644", "3380ea70df3cbfd01079050ef7cdd92e32b50c0e"),
    ".github/workflows/signed-attendance-correction-browser-candidate.yml": ("100644", "1e26dbe31042e0056f157f34b94c3fe58f8546da"),
    ".github/workflows/signed-combined-scope-candidate.yml": ("100644", "c30ad8635b0a48e10b670dda6fd665f693b394a0"),
    ".github/workflows/signed-conference-candidate.yml": ("100644", "378c2674b02de38f6966959e39f01784579e3884"),
    ".github/workflows/signed-conference-v2-candidate.yml": ("100644", "763a7478ff7b99079d14f3d88bcb43cafa65ccbc"),
    ".github/workflows/signed-conference-v3-candidate.yml": ("100644", "0f88989d2b909cce0fa3fc1fafc7eb45baaa7fda"),
    ".github/workflows/signed-conference-v4-candidate.yml": ("100644", "29f792b9580f7e16e6903b65ec409399cec31ec6"),
    ".github/workflows/signed-conference-v5-candidate.yml": ("100644", "cf347f000546b502fbb6cc445180fd9deb788718"),
    ".github/workflows/signed-conference-v6-candidate.yml": ("100644", "a18e1e754e2d5005ca0a32aae3c1b517d90a43de"),
    ".github/workflows/signed-dual-guardian-candidate.yml": ("100644", "e04e287068174d4ded65eba8881b53c3269a6faa"),
    ".github/workflows/signed-learning-candidate.yml": ("100644", "d3db1098f302709ce2356232d213d680c1ae6f47"),
    ".github/workflows/signed-original-teacher-candidate.yml": ("100644", "f401ea4d79830ed4d2aef2625fbd6354dc6f2543"),
    ".github/workflows/signed-programs-candidate.yml": ("100644", "64d27759e059bcd8e58e772e9d87391c4b489cda"),
    ".github/workflows/signed-recorded-fee-browser-candidate.yml": ("100644", "e12b03048d9383c716fee8d840305e7b853ffc19"),
    ".github/workflows/signed-reviewed-rollover-candidate.yml": ("100644", "5c3b05e80843ec5db625ae09d1078ac27090d8df"),
    ".github/workflows/signed-same-guardian-candidate.yml": ("100644", "97aa6b173f6732447b5f81616034f5fb8daf0fa4"),
    ".github/workflows/signed-staff-admission-candidate.yml": ("100644", "a355aa44ccb31a063256526fde0203b3221016cb"),
    ".github/workflows/signed-staff-survey-candidate.yml": ("100644", "56ef8cbdc91ba300ba863fcfb2126ebdf937dfe8"),
    ".github/workflows/signed-student-lifecycle-candidate.yml": ("100644", "c5065f8e9e5bd9706f514ad4722caa1f2de70286"),
    ".github/workflows/synthetic-logical-restore-v131-tenant-diagnostic-preview.yml": ("100644", "9953224ecb2ae0bd1644f110ebf16a009f67fd7b"),
    ".github/workflows/synthetic-logical-restore-v131-tenant-preview.yml": ("100644", "dbbbfef5fa595115d6adedf5d09225d6cc00739b"),
    ".github/workflows/synthetic-logical-restore-v131-verdict-acl-preview.yml": ("100644", "1b9ef5e51eb9e8b85c0334c1a0db070410e67d89"),
    ".github/workflows/synthetic-logical-restore-v131-verdict-acl-reviewed-apply.yml": ("100644", "c79e1db33baebf453de1275d46301f44622449ec"),
    "apps/api/pom.xml": ("100644", "d8e1de38ed01777631a28f1752934518df3f47a7"),
    "apps/api/src/main/java/com/eduverse/Academics.java": ("100644", "739608bf062be90603f8a34c49cdbf2e1f3f7117"),
    "apps/api/src/main/java/com/eduverse/AdmissionCases.java": ("100644", "7de3ab93e0a646edbbb8f5f9a51f64b75c37860e"),
    "apps/api/src/main/java/com/eduverse/ApiErrors.java": ("100644", "fd4d646fc55eaeaae52f2ad92ddb2f9d9d73dd70"),
    "apps/api/src/main/java/com/eduverse/ApiSecurity.java": ("100644", "a45ae723a8694d3a2caeb991efee68e11a6b3197"),
    "apps/api/src/main/java/com/eduverse/Attendance.java": ("100644", "1ecdd860ca4ef25faf6312bb521ada4434e8cbf1"),
    "apps/api/src/main/java/com/eduverse/AttendanceCorrections.java": ("100644", "6650942e9b4c026c7b948b02290121a1bb3d3ff2"),
    "apps/api/src/main/java/com/eduverse/ClassStaff.java": ("100644", "0a6684e9bd84d9291cc348b837b83dd0601a8b0f"),
    "apps/api/src/main/java/com/eduverse/ConferenceMoveInput.java": ("100644", "b388db0d06f4b06c601339eff1d73a87f0600bae"),
    "apps/api/src/main/java/com/eduverse/Curriculum.java": ("100644", "f60d08d3cbdf775fe5d5ef7f219608468dd75d58"),
    "apps/api/src/main/java/com/eduverse/ExamCalendars.java": ("100644", "32f1f15cc35007b16ff15bd5d39443b5d8db5191"),
    "apps/api/src/main/java/com/eduverse/FamilyAttendance.java": ("100644", "5e18ff62d935516860976d62fa87a21f50f8ec5b"),
    "apps/api/src/main/java/com/eduverse/FeeRecordedPayments.java": ("100644", "a7f5f723d8f66d0f960b317a6a506215f907b9d4"),
    "apps/api/src/main/java/com/eduverse/Guardians.java": ("100644", "5ddbba6101607bb444531e2bbd906603811ba4a9"),
    "apps/api/src/main/java/com/eduverse/LearnerWithdrawalWriterGuard.java": ("100644", "fbf3e53c1d3523a3ed6480c7cc6c22b7679d5671"),
    "apps/api/src/main/java/com/eduverse/OwnCourseExamSchedules.java": ("100644", "b952206465ddca2b0922761a78c18b27da26bbe7"),
    "apps/api/src/main/java/com/eduverse/OwnTeacherDayTimetable.java": ("100644", "b339bf56fa650d91a6ed20456645a20c8637f0d0"),
    "apps/api/src/main/java/com/eduverse/RecordedFeeIntentObservation.java": ("100644", "cf82fb1e96ca07b72d57a55119af2a5ef659b83a"),
    "apps/api/src/main/java/com/eduverse/RecordedFeeReceiptSummaries.java": ("100644", "2e4f90c82385e2de1bb8859339ceb7c959256c2a"),
    "apps/api/src/main/java/com/eduverse/ReportCardTemplates.java": ("100644", "1e66da624a67e198140aa9b470db52aadda8d0ab"),
    "apps/api/src/main/java/com/eduverse/SchoolAnnouncements.java": ("100644", "49c5bb8ec2a278873fbd39ceb72f42abd35b6c2d"),
    "apps/api/src/main/java/com/eduverse/SchoolConferences.java": ("100644", "ecd11bd4e5816a21d51bc8c88628d0def9a153aa"),
    "apps/api/src/main/java/com/eduverse/SchoolDirectory.java": ("100644", "2140f8fc27f0df083f1933dbb8fb47dd88a95f13"),
    "apps/api/src/main/java/com/eduverse/SchoolFacilities.java": ("100644", "2c59e146552a0ecad2719e294b4ec6b778939dc7"),
    "apps/api/src/main/java/com/eduverse/SchoolHelpdesk.java": ("100644", "385a13b6f760495353c25a40efc508d18873b7f1"),
    "apps/api/src/main/java/com/eduverse/SchoolHostelInventory.java": ("100644", "cbacba39825d506726586921f8b6ab0f9ae29b58"),
    "apps/api/src/main/java/com/eduverse/SchoolLearning.java": ("100644", "7cf1914195fa95b3df09cfdf7796e9dd7718a02e"),
    "apps/api/src/main/java/com/eduverse/SchoolLearningCompletion.java": ("100644", "1335a74402f736b91f994bbdf84cb7e22eb5f206"),
    "apps/api/src/main/java/com/eduverse/SchoolLearningQuizzes.java": ("100644", "c775a0cc4a1477a7e03aa42cbf2efce6c696d50a"),
    "apps/api/src/main/java/com/eduverse/SchoolLessonPlans.java": ("100644", "2c932d02025d7e1fed1105e7bb786f628e4cd546"),
    "apps/api/src/main/java/com/eduverse/SchoolLibrary.java": ("100644", "ff52c37e75584ff2c7b18ca8c6700f1e31087d2d"),
    "apps/api/src/main/java/com/eduverse/SchoolLibraryLoans.java": ("100644", "46fd813efa2b347a7ef534eca1e39dcbb31a8220"),
    "apps/api/src/main/java/com/eduverse/SchoolModules.java": ("100644", "c2d53daa076dc64b898d45429e76574a9c0d542c"),
    "apps/api/src/main/java/com/eduverse/SchoolStaffSurveys.java": ("100644", "75dde97ad463e5d00746a1e9916401feef54fa09"),
    "apps/api/src/main/java/com/eduverse/SchoolTimetableSubstitutions.java": ("100644", "264d784c779470cbca6c726a6273c68ad33bb6b6"),
    "apps/api/src/main/java/com/eduverse/StudentAccounts.java": ("100644", "19501615d101bdb907a2fa83f4c8eb076ba9d7a6"),
    "apps/api/src/main/java/com/eduverse/StudentPromotions.java": ("100644", "4ffaafaa9d75e8de5919ed6c1d57a0a3c43debf7"),
    "apps/api/src/main/java/com/eduverse/StudentRecords.java": ("100644", "64d6ac0b876ced86d6795c62f544fae16bb638cd"),
    "apps/api/src/main/java/com/eduverse/Timetable.java": ("100644", "121f02136788768c99c6faaf1204209d29147aa4"),
    "apps/api/src/main/resources/application.yml": ("100644", "a3dba7bcc8f86e36f831f7375bd79d4fed2a65c6"),
    "apps/api/src/main/resources/db/migration/V11__class_staff_assignments.sql": ("100644", "b7650b95d6f91cde483037de25a06df3a4729105"),
    "apps/api/src/main/resources/db/migration/V130__reviewed_class_staff_history.sql": ("100644", "4a03556652ed49a000d633a39608fb1d1a24591d"),
    "apps/api/src/main/resources/db/migration/V19__class_timetable.sql": ("100644", "cb916580a5cb5ad2b5e14b373a64e6d220061613"),
    "apps/api/src/main/resources/db/migration/V1__tenant_directory.sql": ("100644", "edecba0fb55de1b589bc84f4131db1528b4a2b88"),
    "apps/api/src/main/resources/db/migration/V28__student_account_links.sql": ("100644", "2fc79fb48a4aea43d2baf95a24bfe5a862e9b05a"),
    "apps/api/src/main/resources/db/migration/V38__attendance_corrections.sql": ("100644", "f4c184a653b8759c0ede4fd500f1cebcb42294d4"),
    "apps/api/src/main/resources/db/migration/V39__attendance_correction_policy.sql": ("100644", "a9fa5c9ec895bf4222afe1d3ca320a7b61118d08"),
    "apps/api/src/main/resources/db/migration/V42__offline_fee_receipts.sql": ("100644", "4669614a3c238bd8ee8677103a51cebc5c2f5a9a"),
    "apps/api/src/main/resources/db/migration/V46__school_learning_courses.sql": ("100644", "c34a278e9005e330519530eca9ce03fae890cf32"),
    "apps/api/src/main/resources/db/migration/V47__private_learning_completion.sql": ("100644", "1af602334745e1c9ef1a6f32bb8a86b226e26154"),
    "apps/api/src/main/resources/db/migration/V55__school_conference_slots.sql": ("100644", "86a0686a9337cbbc3c675d6d08c54e3da278eb9f"),
    "apps/api/src/main/resources/db/migration/V56__learning_quizzes.sql": ("100644", "d863aa038917d28231aaaf330181436bc54fdeb1"),
    "apps/api/src/main/resources/db/migration/V70__confidential_staff_surveys.sql": ("100644", "9ae0fb4bc2b282084b94a0e78553726234a40d26"),
    "apps/api/src/main/resources/db/migration/V73__private_teacher_substitutions.sql": ("100644", "d28b06208f4c80edc08cf2fd641f7e77c2234169"),
    "apps/api/src/main/resources/db/migration/V7__class_attendance.sql": ("100644", "af0cc5e0f5cae0d8523ed5e7debaf1ce89678409"),
    "apps/api/src/main/resources/db/migration/V83__dated_lesson_plan_drafts.sql": ("100644", "87b9b81c7bcd7f050a380e7caff14af1eb398701"),
    "apps/api/src/test/java/com/eduverse/AdmissionCaseCreateAuthorityTest.java": ("100644", "25a6838c6725913aa341c80cf2c72202faedf7b9"),
    "apps/api/src/test/java/com/eduverse/AnnouncementDraftCurrentAuthorityTest.java": ("100644", "e908395a11f97ed911ad6d3aba2f6c5671615aaa"),
    "apps/api/src/test/java/com/eduverse/AttendanceCorrectionSafetyTest.java": ("100644", "126e2f21d82ff97dfd7aac4ea8cf0cc50194f6c0"),
    "apps/api/src/test/java/com/eduverse/ExamMarkWriterAuthorityTest.java": ("100644", "13e1a84346f6c5d2c1ef93d9a90edcafdc19a800"),
    "apps/api/src/test/java/com/eduverse/FacilityCatalogueCurrentAuthorityTest.java": ("100644", "0d14cbebfcea2ab46f7ebe7b659589f3b992538f"),
    "apps/api/src/test/java/com/eduverse/FamilyAttendanceCursorRangeContractTest.java": ("100644", "2e94f69573890fe41385554ed5071224df3685ee"),
    "apps/api/src/test/java/com/eduverse/GuardianChildCurrentMembershipContractTest.java": ("100644", "c50cab1bd17eeba9698efc007fe7457247f09b28"),
    "apps/api/src/test/java/com/eduverse/GuardianChildPageCurrentAuthorityTest.java": ("100644", "a7bc6ed920bb05f3cf8c7620c9b417ce09c0ff1a"),
    "apps/api/src/test/java/com/eduverse/GuardianConferenceSiblingScopeJourneyTest.java": ("100644", "5941a739917f32b2ae450b6257f67ee1886c0f78"),
    "apps/api/src/test/java/com/eduverse/HelpdeskOrphanRecoveryLateAuthorityTest.java": ("100644", "721cc50f93dedad9e5921b916f4d45cfea07b14e"),
    "apps/api/src/test/java/com/eduverse/HostelInventoryCreateAuthorityTest.java": ("100644", "18fd906e3a54f5888148e6d6a6c333b609e60894"),
    "apps/api/src/test/java/com/eduverse/HostelInventoryCurrentReadAuthorityTest.java": ("100644", "75a90619b734a5c62d7d391a83a0341341e8f38f"),
    "apps/api/src/test/java/com/eduverse/LearnerPublishedCourseProgressJourneyTest.java": ("100644", "f796d794bee7b6c87a86a4e050fba004d3b17d1d"),
    "apps/api/src/test/java/com/eduverse/LearningDraftEditLateAuthorityTest.java": ("100644", "ba4b7aebbb9739afc1561f100c90e8f421df269b"),
    "apps/api/src/test/java/com/eduverse/LearningQuizAccessTest.java": ("100644", "70e0b8e33b4da8dbbcb9c9a239d92a50401dca3a"),
    "apps/api/src/test/java/com/eduverse/LearningQuizMemberReadAuthorityTest.java": ("100644", "967e06d3e47fb461c422b997e5f1d2eb7e0beae9"),
    "apps/api/src/test/java/com/eduverse/LessonPlansTest.java": ("100644", "3a727219f8c0d9b586314f5b58b239cb553a03fb"),
    "apps/api/src/test/java/com/eduverse/LibraryTitleCreateAuthorityTest.java": ("100644", "99f4eaa7f1f53d5d2634aa16f399ad1e556ad902"),
    "apps/api/src/test/java/com/eduverse/ManualExamCreationAuthorityTest.java": ("100644", "388b9cdc0c74c4bbe3b53ec6b29c2910f6946b52"),
    "apps/api/src/test/java/com/eduverse/OwnTeacherDayTimetableTest.java": ("100644", "48f784cd755af029fcda4f995265f503d327478f"),
    "apps/api/src/test/java/com/eduverse/PlacementWriterLockTest.java": ("100644", "763a8c5c3b80323d4b62f823e407e33227240ff3"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeAmountContractTest.java": ("100644", "fe6fea03c25aa255a2828342d49b6624ff5e1087"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeIntentCurrentAuthorityTest.java": ("100644", "3ba46f17357fa479d77b1eb5ad5ea50204c2236c"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeOperationAuthorityContractTest.java": ("100644", "1b23ed64d523d9be42714265a7ea5cd70cf31d03"),
    "apps/api/src/test/java/com/eduverse/RecordedFeeReversalCurrentAuthorityTest.java": ("100644", "60de14356d610ee380bbb57dc7925db7c13b71bf"),
    "apps/api/src/test/java/com/eduverse/ReportTemplateCurrentAuthorityTest.java": ("100644", "c25b5139b2d8781e74562cebc43bd50526892e8d"),
    "apps/api/src/test/java/com/eduverse/ReviewedAttendanceTest.java": ("100644", "ef2250480c00ce3cb9508bdf5797f711e4a51c1f"),
    "apps/api/src/test/java/com/eduverse/ReviewedConferenceRescheduleTest.java": ("100644", "85d6b571195420251aabc61164198d624af3d96b"),
    "apps/api/src/test/java/com/eduverse/ReviewedTimetableCopyTest.java": ("100644", "deb1ba86d9279747e93d2dc797660fa4721ec8f8"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningAppendAuthorityTest.java": ("100644", "271bddc2cc59bb21bcbcb558584e42fdb03a6867"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningCreateAuthorityTest.java": ("100644", "41973dc9a1cb1770081b181ebf6a83cdb588b690"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningStaffReadAuthorityTest.java": ("100644", "fe656545cb26ef7e059b3b3e913285dce567cc4e"),
    "apps/api/src/test/java/com/eduverse/SchoolLearningTransitionAuthorityTest.java": ("100644", "8e226212bcd334bc8bf3066d153fb430b257bbde"),
    "apps/api/src/test/java/com/eduverse/SchoolStaffSurveysTest.java": ("100644", "d6a478b0255f0ef1df79389307c04492a8f3a65f"),
    "apps/api/src/test/java/com/eduverse/StaffCalendarEventCreateAuthorityTest.java": ("100644", "16be9ee1ac238160a90cd64d5575e0ff5a9f8888"),
    "apps/api/src/test/java/com/eduverse/StaffLibraryLoanReadAuthorityTest.java": ("100644", "a9227c75bb25ef835c7ccec6732c0fcbffe8fa49"),
    "apps/api/src/test/java/com/eduverse/StaffSurveyTransitionAuthorityTest.java": ("100644", "7c6ab72c970c46bd795f2591724a2471abd00228"),
    "apps/api/src/test/java/com/eduverse/StudentRecordReadAuthorityTest.java": ("100644", "1f831a427c287d96e027626b16874620b7ad3c6f"),
    "apps/api/src/test/java/com/eduverse/WithdrawalConferenceBookingGuardTest.java": ("100644", "81b7eb898eec1944d711779efc9c1c224bd7792f"),
    "apps/api/src/test/java/com/eduverse/WithdrawalLearningContinuationGuardTest.java": ("100644", "f3035a9cf2634dd2b40ec522984e7f5eff487437"),
    "apps/mobile/lib/features/workspace/data/conference_wall_clock.dart": ("100644", "e62e9627b7bb39f6a6f7e7aaa40ed18406b577e1"),
    "apps/mobile/lib/features/workspace/data/guardian_conferences.dart": ("100644", "72cfd74c4c4d1a0d4f7aa258b6f196e7b0e42fb2"),
    "apps/mobile/lib/features/workspace/data/issued_invoice_recorded_evidence.dart": ("100644", "d8cf9d5c2ada0d4b06d86a6771d1e4a670dc45e1"),
    "apps/mobile/lib/features/workspace/data/managed_class_conference_schedule.dart": ("100644", "3789533a86ab01b6109a96a5c854e4708dc527dd"),
    "apps/mobile/lib/features/workspace/data/reviewed_admission_pipeline_copy.dart": ("100644", "ef93d2833ff2ba5a61510bad650189dac362d5b6"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_course_append.dart": ("100644", "c16e54ceff0ad83878b3380152dbef7d5e48fa24"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_course_archive.dart": ("100644", "3e1927306d79eb55a74a0cd71ee47438c7b9d343"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_course_creation.dart": ("100644", "f20c93b9f4fac7702844eabcc38111b86627da8c"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_course_publication.dart": ("100644", "5ad987123258bced1d0c044f3ed35275185b72cb"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_lesson_correction.dart": ("100644", "bdab538e672b3f53ac67b13146188b350aac6fde"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_report_approval.dart": ("100644", "6ad4f93c6bf626b7022061c2e8376d307cabe161"),
    "apps/mobile/lib/features/workspace/data/reviewed_assigned_report_release.dart": ("100644", "cf8c86d68ac3f83e1323b19f748af1589c5d3f6f"),
    "apps/mobile/lib/features/workspace/data/reviewed_class_calendar_event_creation.dart": ("100644", "f5c9409c676d5824a70ec9166de38dcb24ec75bf"),
    "apps/mobile/lib/features/workspace/data/reviewed_library_title_creation.dart": ("100644", "857db95f13d5c6851649c28239f68a17691451bb"),
    "apps/mobile/lib/features/workspace/data/reviewed_manual_exam_draft.dart": ("100644", "872a578557ddb01bed5df8e128613f490fe208cb"),
    "apps/mobile/lib/features/workspace/data/reviewed_manual_promotion.dart": ("100644", "4a0341850965adf5b3b829ed79e5e598116f606a"),
    "apps/mobile/lib/features/workspace/data/reviewed_published_homework_unpublish.dart": ("100644", "ed49702d9db40e7771b48fb71e3badca624c265d"),
    "apps/mobile/lib/features/workspace/data/reviewed_report_template_version_append.dart": ("100644", "dfbb7ef0d27b8a77c43f40e8984f17ffe39685a6"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_mark_approval.dart": ("100644", "dbd96c431389159bd45bba07361c953d9467b61b"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_mark_correction.dart": ("100644", "9c0c487580ffc53d8348ed1262c886499fabd63f"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_mark_release.dart": ("100644", "132ae37c8d68e1322ef40b9cccfb56b8eb9b712f"),
    "apps/mobile/lib/features/workspace/data/reviewed_staff_receipt_reversal.dart": ("100644", "91a56efa2f0cca668cfbd9ee566a8ed760cd0267"),
    "apps/mobile/lib/features/workspace/data/reviewed_student_name.dart": ("100644", "fbaeadb4b5c345a2dc33bb4cb8fb858a38b92acd"),
    "apps/mobile/lib/features/workspace/data/reviewed_timetable_term_copy.dart": ("100644", "11eb739ebbf9740242330dfe1507f4dccbab7178"),
    "apps/mobile/lib/features/workspace/data/school_directory.dart": ("100644", "da480f593e6ababacd6dc33bf9d236dc1d95e3ee"),
    "apps/mobile/lib/features/workspace/data/staff_assigned_learning.dart": ("100644", "3ea6babd81feac39414f8ff46c259871cc7f14e0"),
    "apps/mobile/lib/features/workspace/presentation/assigned_classes_view.dart": ("100644", "938f11224e0b450526de6a226042e636dd8383bd"),
    "apps/mobile/lib/features/workspace/presentation/assigned_private_homework_view.dart": ("100644", "0698066db6ec7c62dda639100ec244270a540607"),
    "apps/mobile/lib/features/workspace/presentation/guardian_conference_view.dart": ("100644", "58d97cda984273603237846b96aae5c0dd6a6e0e"),
    "apps/mobile/lib/features/workspace/presentation/issued_invoice_reference_view.dart": ("100644", "deeda6971f55a0c6a99e6886ac02aff6da8225a3"),
    "apps/mobile/lib/features/workspace/presentation/managed_class_conference_schedule_view.dart": ("100644", "46f03282c2f49287a79fece45c5b502432773bdf"),
    "apps/mobile/lib/features/workspace/presentation/managed_timetable_view.dart": ("100644", "cf4908c581f29588bd2cef36e0f11bce4e464e9a"),
    "apps/mobile/lib/features/workspace/presentation/paged_students.dart": ("100644", "45797e98889492ac16975354ad9df1a01921bdbc"),
    "apps/mobile/lib/features/workspace/presentation/placement_provenance_view.dart": ("100644", "c44ccce41ac4318d8320acd683988bad56589dff"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_admission_pipeline_copy_view.dart": ("100644", "64be6102cae640aaebb7158e341d089c08323150"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_course_append_view.dart": ("100644", "aa3dac4155cf235b9752dfae4a53f1184e191e26"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_course_archive_view.dart": ("100644", "3b638adaa4f68732b39dbcf8dafff3c0ec198264"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_course_creation_view.dart": ("100644", "395bf6f8c47f503dbd43402349ae24ae7df8055e"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_course_publication_view.dart": ("100644", "8127f1f7d59745eb896aa9997ad055e65f854345"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_lesson_correction_view.dart": ("100644", "3d095f89f4c295ae5f31a1dcb64db92ce4a30f4d"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_report_approval_view.dart": ("100644", "1380ab898bd78d3b1b1103d9d9ef4faf7a98ec78"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_assigned_report_release_view.dart": ("100644", "524f4e6e43c2a7d525fd069b29033b36bb37315d"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_class_calendar_event_creation_view.dart": ("100644", "dc4c470bed4b6662177f0b4132138c25cfc79898"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_library_title_creation_view.dart": ("100644", "86163ec9f53c5ddac1320ecccce42a3186a7c752"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_manual_exam_draft_view.dart": ("100644", "d70d8c560d03cd8dd2a8520fd3319a535e71e461"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_manual_promotion_view.dart": ("100644", "2cc6195e1171b53fcea79b9021d07f00b025b2cd"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_published_homework_unpublish_view.dart": ("100644", "d819037fbc4f16943485ed10a5b148f440118dae"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_report_template_version_append_view.dart": ("100644", "4cd91147409f2df65383541968b984e1d5623b89"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_staff_mark_approval_view.dart": ("100644", "47badec702b931b5fe35fbb8bc207d8e0279944d"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_staff_mark_correction_view.dart": ("100644", "47c0f6be5c426da5730cde3fed77330c199b4dea"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_staff_mark_release_view.dart": ("100644", "28e2eaeba1ddb8a48893b59747efc09112f28904"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_student_name_view.dart": ("100644", "d1e39c121dc87b9f2ffb48ae5a0f2f6afb26932d"),
    "apps/mobile/lib/features/workspace/presentation/reviewed_timetable_term_copy_view.dart": ("100644", "f7cfdb06daa15d1101f106e4551602c94c11cc8b"),
    "apps/mobile/lib/features/workspace/presentation/school_calendar_view.dart": ("100644", "740d30ccef0fa072d29754113ec7dfed345bc959"),
    "apps/mobile/lib/features/workspace/presentation/staff_admission_pipelines_view.dart": ("100644", "8da9982eb5ae07e7f59e6e6c8323e97f77c6a789"),
    "apps/mobile/lib/features/workspace/presentation/staff_assigned_learning_view.dart": ("100644", "4db7ed75f95904f4d17a3fd571ea4936d994c678"),
    "apps/mobile/lib/features/workspace/presentation/staff_exam_schedule_view.dart": ("100644", "4f01557d79f230ceb7a6a443d399cd3271484b73"),
    "apps/mobile/lib/features/workspace/presentation/staff_library_catalog_view.dart": ("100644", "5c07330cfd006de358717fb227288d2b238e6b6c"),
    "apps/mobile/lib/features/workspace/presentation/staff_recorded_marks_view.dart": ("100644", "15fc877ece8bfa222d8944370e24cce12e670c0d"),
    "apps/mobile/lib/features/workspace/presentation/staff_report_review_view.dart": ("100644", "37ac8e6c6836bfea0c1c4c11b96085647042e82c"),
    "apps/mobile/lib/features/workspace/presentation/staff_report_templates_view.dart": ("100644", "a77e4919ae0d07bf65982988559e05305390961f"),
    "apps/mobile/lib/features/workspace/presentation/workspace_screen.dart": ("100644", "036d41c63f01a137a6cc524455d99b6f6dc2248d"),
    "apps/mobile/qa/test_native_packaging.py": ("100644", "fd923395f9eebedfe8d1209a3bb531e93153a81a"),
    "apps/mobile/test/guardian_conferences_test.dart": ("100644", "7ee1be6b337e468c97997c6597d8fcb0a58d2aca"),
    "apps/mobile/test/managed_class_conference_schedule_test.dart": ("100644", "f3a87ecefb4cec246131f21c7a23d96d7eb6ff52"),
    "apps/mobile/test/offline_attendance_journal_conformance_test.dart": ("100644", "ccf4252712a48d7e3c1b946f04e1a3be52f0f50a"),
    "apps/mobile/test/reviewed_admission_pipeline_copy_test.dart": ("100644", "6db9a61171cd54010b46d92d5d1f023406f60b3d"),
    "apps/mobile/test/reviewed_assigned_course_append_test.dart": ("100644", "63a7890d4cdaf9efc0a9b372594d91d7b6db2b81"),
    "apps/mobile/test/reviewed_assigned_course_archive_test.dart": ("100644", "a2530c8636b883903f862b86f0d33cec575758f1"),
    "apps/mobile/test/reviewed_assigned_course_creation_test.dart": ("100644", "e7d45f19811fb986dcd34901e67f5dfde5c09e27"),
    "apps/mobile/test/reviewed_assigned_course_publication_test.dart": ("100644", "d30c5f4da381cf5cb836cdf347c94d11024d0aa5"),
    "apps/mobile/test/reviewed_assigned_lesson_correction_test.dart": ("100644", "c3be5dc20c57cf5554ad3a1e9f009944b299240d"),
    "apps/mobile/test/reviewed_assigned_report_approval_test.dart": ("100644", "225202d9168f3a747359ab8c066427d24c276c26"),
    "apps/mobile/test/reviewed_assigned_report_release_test.dart": ("100644", "b14c5fabf0476520c6bf3ecca9dbd6611cf33ad0"),
    "apps/mobile/test/reviewed_class_calendar_event_creation_test.dart": ("100644", "606fb7e62f02267b080098b75093f2beedc59352"),
    "apps/mobile/test/reviewed_library_title_creation_test.dart": ("100644", "3f8514fa69b71d1c61d801fb69790c2c99e1e66b"),
    "apps/mobile/test/reviewed_manual_exam_draft_test.dart": ("100644", "128ccc8a6ab582b40b783062ecc6375edb170e96"),
    "apps/mobile/test/reviewed_manual_promotion_test.dart": ("100644", "e2729019e24fe7baf152588bfc258756b267059c"),
    "apps/mobile/test/reviewed_manual_term_creation_test.dart": ("100644", "b9c6945497ebfd62492f49beef71aa31a4b64401"),
    "apps/mobile/test/reviewed_published_homework_unpublish_test.dart": ("100644", "8f1d90ecbb1686c69318e23a1d43cc08317286e2"),
    "apps/mobile/test/reviewed_report_template_version_append_test.dart": ("100644", "80fb70a0ac8f9dc8d886e20b8e2f5d8049d602cb"),
    "apps/mobile/test/reviewed_staff_mark_approval_test.dart": ("100644", "d94ff6120a86066896beffd1d1ffab53837c0fed"),
    "apps/mobile/test/reviewed_staff_mark_correction_test.dart": ("100644", "90964f467b586aff40f4f82f3e26c1206d155dcc"),
    "apps/mobile/test/reviewed_staff_mark_release_test.dart": ("100644", "e22e6011ad7174f558dd3636e9fb2429b79bab71"),
    "apps/mobile/test/reviewed_staff_receipt_reversal_test.dart": ("100644", "5f00c9f1a5c15e50209766531b7a683b337ed9b1"),
    "apps/mobile/test/reviewed_student_name_test.dart": ("100644", "35e0bc91251ac933efb5ffcabce8fe284097b588"),
    "apps/mobile/test/reviewed_timetable_term_copy_test.dart": ("100644", "8358815a7227803b2ee27181668421b86fde16a9"),
    "apps/mobile/test/staff_assigned_learning_test.dart": ("100644", "cd35cd6cef74d97d43a120ab78f1ea7469c7bc76"),
    "apps/mobile/test/student_recognition_test.dart": ("100644", "a7a307c48a013b03565289e980682b431f1871b1"),
    "apps/mobile/test/support/offline_attendance_journal_conformance.dart": ("100644", "70807d0867c894aa0263dd0f82214fb065c945ac"),
    "apps/web/app/auth/callback/route.ts": ("100644", "39679635eebaa975950b8817e25a69746dbe78d4"),
    "apps/web/app/auth/login/route.ts": ("100644", "0fd5a0856391bc2e5879884c5778681a2f5988dd"),
    "apps/web/app/auth/logout/route.ts": ("100644", "02add505528033df2e6b1bb839fe6923bd1b1f81"),
    "apps/web/app/layout.tsx": ("100644", "10eb48dd3ee060587fd801a9b90add4dd9e15fad"),
    "apps/web/app/workspace/[schoolId]/attendance/corrections/[correctionId]/page.tsx": ("100644", "edf344643440ca9ac138aff9ba0a0ab59e55e30a"),
    "apps/web/app/workspace/[schoolId]/attendance/corrections/actions.ts": ("100644", "01a961e3d7ee0efb023bdc64e0f26a7dd7557e38"),
    "apps/web/app/workspace/[schoolId]/attendance/corrections/forms.tsx": ("100644", "2ce13d4d75dff32eff30d65aad76067844c22c66"),
    "apps/web/app/workspace/[schoolId]/attendance/corrections/page.tsx": ("100644", "e3828155490b7e9090ed33742c57f62b8d9221f8"),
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
    "apps/web/app/workspace/[schoolId]/my-attendance/children/[child]/[date]/[year]/page.tsx": ("100644", "37e74717542463bbeb2631b1a632784573846e67"),
    "apps/web/app/workspace/[schoolId]/my-attendance/history-guard.tsx": ("100644", "3abdbbc233076dc54c176985c8cd56ff97f8467b"),
    "apps/web/app/workspace/[schoolId]/my-attendance/page.tsx": ("100644", "a91f6d6c5bbd2187d85f2a224fd347f4c8c034ba"),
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
    "apps/web/app/workspace/[schoolId]/students/[studentId]/placements/page.tsx": ("100644", "b52c7974930a7446c6d398eaa5c4a92c7378068d"),
    "apps/web/app/workspace/[schoolId]/students/[studentId]/placements/reviewed/actions.ts": ("100644", "a22b5f9489b60e8e26575babfddf2ce8acb823b9"),
    "apps/web/app/workspace/[schoolId]/students/[studentId]/placements/reviewed/form.tsx": ("100644", "bcdf2abe12a7a6f58399c2b37818fbf65624e4b4"),
    "apps/web/app/workspace/[schoolId]/students/[studentId]/placements/reviewed/page.tsx": ("100644", "aface51b483ae0eba18d8d0bde18af27481bbfc7"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/editor.tsx": ("100644", "3a8aaf500bd0b1da0d5f0e0989378a54a3e4d22c"),
    "apps/web/app/workspace/[schoolId]/timetable/lesson-plan/text.tsx": ("100644", "357af5cdf17f533166e41a9ee14079cbc8cce7c6"),
    "apps/web/app/workspace/page.tsx": ("100644", "f16b663ba8965e67ee1d07497f088d174bdba472"),
    "apps/web/e2e/attendance-corrections.spec.ts": ("100644", "6931cf0fc34a8efe48a3a4796245b1c984e952e2"),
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
    "apps/web/e2e/staff-survey-admin-fixture.mjs": ("100644", "71ab2bbf50a3e253652429ae3e2063b55756d736"),
    "apps/web/e2e/staff-survey-admin.spec.ts": ("100644", "83412463b4bf98ba96274999cad249186daf3ac3"),
    "apps/web/e2e/stock-alerts.spec.ts": ("100644", "4edda42f67ecc128b07586bf98ab3a8e34c3e171"),
    "apps/web/lib/academic-view.ts": ("100644", "55641ce7e988586de1c8026d4810b718d8332950"),
    "apps/web/lib/api.ts": ("100644", "26144479a6b280cbb779635e5cfb14ea9e57143e"),
    "apps/web/lib/assigned-class-api.ts": ("100644", "f39f33b821997de4ff190c35a3a9ef9094e07121"),
    "apps/web/lib/attendance-contracts.ts": ("100644", "125d108456e36eefab7b66b0ace45d9b08742aec"),
    "apps/web/lib/attendance-correction-api.ts": ("100644", "5f9df9cb20536641745880f2c42ebd679069ea8b"),
    "apps/web/lib/attendance-correction-contracts.ts": ("100644", "17911eb1a8470ae8b7656d2ed2387205f18d20f4"),
    "apps/web/lib/auth.ts": ("100644", "eeed5eb045cb71f337389d4121ec2e66c8804b9a"),
    "apps/web/lib/conference-reschedule-api.ts": ("100644", "a8ed25779e27589250efa9c31094ff76f96945bf"),
    "apps/web/lib/conference-reschedule-contracts.ts": ("100644", "c928dc1e342cb39474f6bb8d2ed440bcc94c17ee"),
    "apps/web/lib/conference-reschedule-ticket.ts": ("100644", "c4e0c92fb9683c4a1bd4783df23a2c2dad1b5028"),
    "apps/web/lib/contracts.ts": ("100644", "503a9c5c97ef731759c2b9fa9205f9d3caa73513"),
    "apps/web/lib/dated-lesson-plan-api.ts": ("100644", "84920f71345b9c606b6b8c458cc23b658aa68a56"),
    "apps/web/lib/dated-lesson-plan-contracts.ts": ("100644", "a07897f7b0cb325a7e69c1fa751524e3574c3c7d"),
    "apps/web/lib/dated-lesson-plan-ticket.ts": ("100644", "ade5fa6088a216715084779988518dcfc176ac4b"),
    "apps/web/lib/family-attendance-api.ts": ("100644", "d2ddb3c12c97e483cbe19ab4cd508f3c3d890298"),
    "apps/web/lib/family-attendance-contracts.ts": ("100644", "a4cbeef2c117f8e16708313a691d6cb3be7cacb3"),
    "apps/web/lib/family-receipt-contracts.ts": ("100644", "ea8b330062d079f099c48598f7a103d16bd977c4"),
    "apps/web/lib/family-receipts.ts": ("100644", "d9a7fbf19ecd7a71d857c3a64b8c723826f3d2a0"),
    "apps/web/lib/fee-invoices.ts": ("100644", "59d466444b67b2df2d4331984a5eff5d84e194d0"),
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
    "apps/web/lib/reviewed-manual-placement.ts": ("100644", "6edab4255e8bd24dcfa925c19620aeab3bfbb6e4"),
    "apps/web/lib/school-modules.ts": ("100644", "85feebaa4b1345d5b65e5da39b481efa2510fd37"),
    "apps/web/lib/signed-browser-launch.ts": ("100644", "0538c3c5e97d4a7d5547a825f833e6acd0bef29a"),
    "apps/web/lib/signed-browser-preflight.ts": ("100644", "720a786ebd2c00cf34826c0f1fcee8fab274e15a"),
    "apps/web/lib/staff-conference-api.ts": ("100644", "ce3b518cf46e796f2bd9b83422beb4c123998ef8"),
    "apps/web/lib/staff-conference-contracts.ts": ("100644", "8fcbcec452a34f2b7d2b9d8288551b55cc1a3074"),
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
    "apps/web/playwright.recorded-fee-browser-live.config.ts": ("100644", "409fb29cb5f4b28ec4997d38a25ccfcf33b8340f"),
    "apps/web/playwright.staff-survey-browser-live.config.ts": ("100644", "045003db0009138f94bd0b7cc993b1c3e12b3d74"),
    "apps/web/qa-academic-continuity-live/continuity.test.mjs": ("100644", "4360de3daeffafdfc57ef6f16bddf6a6f3fd9546"),
    "apps/web/qa-conference-browser-live/conference.spec.ts": ("100644", "2f9d7d3a8728b74cbc7e12b0a953ea4cf0b6bd49"),
    "apps/web/qa-learning-browser-live/learning.spec.ts": ("100644", "b99047e8a2b359db4ca0c7434a762830af24b720"),
    "apps/web/qa-lesson-plans-live/exact-occurrence.test.mjs": ("100644", "98f4df0dbbcc52479393f6a3fedd9ad540cc2378"),
    "apps/web/qa-recorded-fee-browser-live/recorded-fee.spec.ts": ("100644", "1a45477284f3c75ea6feed4816d12a0254900320"),
    "apps/web/qa-recorded-payment-continuity-live/exact-issued-ledger.test.mjs": ("100644", "63d885aac1f603b94e0a3e339138b39a93c2b73d"),
    "apps/web/qa-reviewed-attendance-verify-live/verification.test.mjs": ("100644", "c476fab51b08d43819ddc999c5a4118873190891"),
    "apps/web/qa-staff-survey-browser-live/survey.spec.ts": ("100644", "5bc741456ed7c6245a3269f3aa191c1aa8b706fd"),
    "apps/web/qa-staff-surveys-live/confidentiality.test.mjs": ("100644", "79fee56c2b2d1964b35d8495ca5081edf5b0b13b"),
    "apps/web/test/attendance-correction-receipt.test.ts": ("100644", "0e46906f44cc0a043a425a988890063c95676358"),
    "apps/web/test/conference-reschedule-page.test.ts": ("100644", "72484018423c419544eac86c3026406615998c45"),
    "apps/web/test/conference-reschedule.test.ts": ("100644", "8ae39bcf47a867d1ffb8f99086f700c1832ae63b"),
    "apps/web/test/family-attendance.test.ts": ("100644", "1cad30a04e19656c32ecc53a416a88158fa7379b"),
    "apps/web/test/learning-staff.test.ts": ("100644", "ff6d64804e87ed7fb5e688aacee74e0ec361cebf"),
    "apps/web/test/member-conference-confirmation.test.ts": ("100644", "c87b98e61c103d12ffcbe6f5507b93fdfad7417f"),
    "apps/web/test/member-conference-reservation-read.test.ts": ("100644", "cd94acc2d2b6bd7ad6e3bbc3f2ec84c591f889f1"),
    "apps/web/test/member-conference-review-return.test.ts": ("100644", "1ffd5cd994190b2cfb1f4e786731efca08b6c23a"),
    "apps/web/test/member-conference.test.ts": ("100644", "c7cf287f0c1acc3ee4a6fc634b5f39425b47a058"),
    "apps/web/test/member-learning-completion-receipt.test.ts": ("100644", "0a4e068dc426ffad207e3e07c3b4704852e489ee"),
    "apps/web/test/member-learning-progress.test.ts": ("100644", "7fabc4c339a278c8d3d75ef7a094cafa872a362c"),
    "apps/web/test/member-learning.test.ts": ("100644", "3ceb5269d91aec3e4addab210d00f8cdcc698391"),
    "apps/web/test/my-staff-survey-closed-results-handoff.test.ts": ("100644", "4587f0ec0f830424febd4a78d39344eff0128c2e"),
    "apps/web/test/my-staff-survey-status-check.test.ts": ("100644", "22903cc4fd123ba4120844c7a27845fd7c637f62"),
    "apps/web/test/my-staff-survey.test.ts": ("100644", "a1fc47db020b8a6c2b8e79b32e5bdda3cdc6068a"),
    "apps/web/test/own-course-exam-point.test.ts": ("100644", "3ce53192273cb0c9ad1405c9d4c3f2e6192b1f8f"),
    "apps/web/test/own-course-published-exams.test.ts": ("100644", "a87a8a7369a0567583a7b2fe8632f8ebb7141065"),
    "apps/web/test/reviewed-manual-placement.test.ts": ("100644", "342594e1bdce8f41117eeb1e1235b1296db90ffd"),
    "apps/web/test/staff-conference-assignment-outage.test.ts": ("100644", "64bc0d12b2de92dd284980dd4a5d4e59536d2583"),
    "apps/web/test/staff-conference-offset-choices.test.ts": ("100644", "d7b9cb24575c8d7ac37a4981461bbf5d1381643b"),
    "apps/web/test/staff-conference.test.ts": ("100644", "a7927a1550181d76c1a1a022a454cbceacfda892"),
    "apps/web/test/staff-fee-write-receipt.test.ts": ("100644", "a3dc3d60b3f366ed07cb3864f8ea91baa7750825"),
    "apps/web/test/staff-guardian-receipt-continuity.test.ts": ("100644", "391a8a1a8cb19019130b67eba68ea81435a1dc0e"),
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
    "docs/IMPLEMENTATION_TRACKER.md": ("100644", "001403c037f8b2be47267f079fc77f4d809dd05b"),
    "docs/NEXT_MILESTONE.md": ("100644", "a16666bb49684e0340e4295bf3605a6bcaf20406"),
    "docs/SIGNED_ATTENDANCE_CORRECTION_BROWSER_CANDIDATE_GATE.md": ("100644", "bc5b866e92454e35a723ac43b4567f9b938df998"),
    "docs/SIGNED_COMBINED_SCOPE_CANDIDATE_GATE.md": ("100644", "96fd899c4f1971fe014b9e55282fb6f8e0cf82fa"),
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
    "docs/SIGNED_ORIGINAL_TEACHER_CANDIDATE_GATE.md": ("100644", "c33c75e9b12ae791b94f73df20045524159cfdaf"),
    "docs/SIGNED_PROGRAMS_CANDIDATE_GATE.md": ("100644", "0373d663a2eafc72d9a71d877149f00197035da6"),
    "docs/SIGNED_RECORDED_FEE_BROWSER_CANDIDATE_GATE.md": ("100644", "fee5ed9506db51dde592571997a3f35731164d94"),
    "docs/SIGNED_RECORDED_FEE_BROWSER_SCOPE.md": ("100644", "47711207d5414242bf4da0e492a0c12af5f28fff"),
    "docs/SIGNED_REVIEWED_ROLLOVER_CANDIDATE_GATE.md": ("100644", "117018a559ea2f1770052a645187249a5f072346"),
    "docs/SIGNED_SAME_GUARDIAN_CANDIDATE_GATE.md": ("100644", "78e4d22b46f019587f5109e3b61f96a42731008b"),
    "docs/SIGNED_STAFF_ADMISSION_CANDIDATE_GATE.md": ("100644", "bcd660a4fd9554abd4a9c0bb1da0867515c2f7a6"),
    "docs/SIGNED_STAFF_SURVEY_BROWSER_SCOPE.md": ("100644", "6a9e62c1c7a4b533522822efa4c8192d5c5c1cc7"),
    "docs/SIGNED_STAFF_SURVEY_CANDIDATE_GATE.md": ("100644", "177b907535b63c80ba6fb8d72399ea14f516ae87"),
    "docs/SIGNED_STUDENT_LIFECYCLE_CANDIDATE_GATE.md": ("100644", "6c3126bd80d7965855abbeb2613c4adff13719ee"),
    "infra/keycloak/eduverse-realm.json": ("100644", "ae9a6e8392c6ffbcb7497e1cd5724ebf74f3de6c"),
    "infra/postgres/01-role.sh": ("100644", "7057d4cd9ae045bd2fc90935f2c947faa53406ff"),
    "infra/postgres/live-admission-active-attendance-setup.sql": ("100644", "21f645b75edd2bf2cf276b2563d5785c4ef6d5df"),
    "infra/postgres/live-conference-browser-owner.sql": ("100644", "3854f10620ddce24519983c309d7b37fb07eb31e"),
    "infra/postgres/live-conference-browser.sql": ("100644", "002a52ed5e7d9044bd6c362826a7a60be7d24d4f"),
    "infra/postgres/live-learning-browser-owner.sql": ("100644", "ab17252a0ecc9e88dbdb555406dc91626b1728ed"),
    "infra/postgres/live-learning-browser.sql": ("100644", "65ade9f122417329e8054650f6f7706b357a72a3"),
    "infra/postgres/live-lesson-plans.sql": ("100644", "0fed9cdc4f25733307aeaaf890a20ddcc64e4ad8"),
    "infra/postgres/live-recorded-fee-browser-owner.sql": ("100644", "b35aa8a3b4df59ac6efbffc120232a6f89595fdc"),
    "infra/postgres/live-recorded-fee-browser.sql": ("100644", "b407953dd0013333da8ca25ef61b254cdcee6455"),
    "infra/postgres/live-recorded-payment-continuity.sql": ("100644", "ef9eff7ead976b43a696f20de934599be688228b"),
    "infra/postgres/live-reviewed-attendance-verify.sql": ("100644", "11882b9af0cba01145d9d60f2d802033c2bffca0"),
    "infra/postgres/live-staff-survey-browser-owner.sql": ("100644", "0d96ef3ec5579135a3056c38261e403e4a969ed8"),
    "infra/postgres/live-staff-survey-browser.sql": ("100644", "401386c082afc47bbd0bfe18b79f7ce17fc1ccfe"),
    "infra/postgres/live-staff-surveys.sql": ("100644", "75a926eef4b569b39beab54b8a24e52b857e6262"),
    "infra/postgres/recovery/assert.sql": ("100644", "2a6dac0dc404e5e437d28b7a8e5c9febecbfc584"),
    "qa/offline_sqlcipher_host_probe/README.md": ("100644", "ea72c22e7033bea4fa99f41b83b484f07a1a3a12"),
    "qa/offline_sqlcipher_host_probe/bin/probe.dart": ("100644", "e1d573ff8655a1fa430797ded3b98ce9dfe34d98"),
    "qa/offline_sqlcipher_host_probe/pubspec.lock": ("100644", "516d116b860df35253d0951fa3937765a3533af5"),
    "qa/offline_sqlcipher_host_probe/pubspec.yaml": ("100644", "32d8c392372b1066ee6f95a9c0bfb6426af7ec46"),
    "scripts/lib/live-keycloak-fixtures.py": ("100644", "2686aec0beef4a56a87bfb94913ee068fcb75086"),
    "scripts/qa/candidate_validation.py": ("100644", "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30"),
    "scripts/qa/live-conference-browser-identities.py": ("100644", "f467adf1fa7815350f28b81e4bddb92f14279509"),
    "scripts/qa/live-learning-browser-identities.py": ("100644", "e7bb952fdb07d6dbf8ffb9d4bb32550f64736854"),
    "scripts/qa/live-recorded-fee-browser-identities.py": ("100644", "19725264e490dd52912277eb49248ca99d64492a"),
    "scripts/qa/live-staff-survey-browser-identities.py": ("100644", "3892ee7e7fda2bcbc709ad1dc895d1437527ca32"),
    "scripts/qa/offline_sqlcipher_analyzer_diagnostic.py": ("100644", "ea391c3d49cf8f6bca24810562e40b36d945165c"),
    "scripts/qa/offline_sqlcipher_host_probe.py": ("100644", "83a966c4f37d4a2aa94e37ba6ca818c602c9554c"),
    "scripts/qa/offline_sqlcipher_host_probe_v2.py": ("100644", "0165c2677a5b5ce2a6ed275ffdf12ba1a8bd7fff"),
    "scripts/qa/offline_sqlcipher_host_probe_v3.py": ("100644", "901c7a6e0bae8cdea2ad005682431ef2cf7f6966"),
    "scripts/qa/offline_sqlcipher_provenance.py": ("100644", "cbd086cb4c18c1290644746900079231d676923e"),
    "scripts/qa/offline_sqlcipher_resolution_candidate.py": ("100644", "eb91ebcdcf7d027ec932c6739cdbfba6800adbe5"),
    "scripts/qa/run-signed-conference-browser.sh": ("100644", "e215a399eb733ca6fbaf59721da62949447a56b9"),
    "scripts/qa/run-signed-dual-guardian-browser.sh": ("100644", "68294c99a213d8803defaef74a4ad80526258223"),
    "scripts/qa/run-signed-learning-browser.sh": ("100644", "e2a42121c834c6f63afda6b9372a1fe25215ef66"),
    "scripts/qa/run-signed-original-teacher-browser.sh": ("100644", "cf9953fd1f6df2c619d48e1157fdf2bc14fddb11"),
    "scripts/qa/run-signed-programs-browser.sh": ("100644", "e34a8e73e83cf7926a9aab3e7cc83fb48f41034c"),
    "scripts/qa/run-signed-recorded-fee-browser.sh": ("100644", "8bfe6bea25f9545c6399dcb7bf85c4a561a7357e"),
    "scripts/qa/run-signed-same-guardian-browser.sh": ("100644", "fcaecf0894d45a2164bdfa38e442f76559b9e95b"),
    "scripts/qa/run-signed-staff-survey-browser.sh": ("100644", "64b4c56eced87205c93358f62e284653072500b9"),
    "scripts/qa/signed_attendance_correction_browser_candidate.py": ("100644", "1f3ec13a110eaa7a15a003c73644c83fe51feeca"),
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
    "scripts/qa/signed_recorded_fee_browser_candidate.py": ("100644", "d139b4f546e80e32d3e3dbe1af2ab15b1c0e4b57"),
    "scripts/qa/signed_reviewed_rollover_candidate.py": ("100644", "0031cd9978ff5e71647dd20b64bca40258c323bd"),
    "scripts/qa/signed_same_guardian_candidate.py": ("100644", "7f9f3bbe4ea8d011c97978a64d2c9bb75c01df13"),
    "scripts/qa/signed_staff_admission_candidate.py": ("100644", "78ce031f80b477cae95f1e0b7a6135e553a45c6b"),
    "scripts/qa/signed_staff_survey_candidate.py": ("100644", "31df76937c01981fcf7f391f843fc98144ba878d"),
    "scripts/qa/signed_student_lifecycle_candidate.py": ("100644", "df827ac49d943b10277b7faef9e50aa319fa8f4d"),
    "scripts/qa/test_signed_attendance_correction_browser_candidate.py": ("100644", "e6aa6755e1795fdd90f6bd3c54b13582ad3ce4f5"),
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
    "scripts/qa/test_signed_recorded_fee_browser_candidate.py": ("100644", "0280865383a3d1cccf80344c41298930fd9c6d2c"),
    "scripts/qa/test_signed_reviewed_rollover_candidate.py": ("100644", "c17cd63abaa610f32af9cfacd715508290926fdb"),
    "scripts/qa/test_signed_same_guardian_candidate.py": ("100644", "4fa407876068cdb266921fb0ae34253cbb2a8ab8"),
    "scripts/qa/test_signed_staff_admission_candidate.py": ("100644", "48b273dc2329d62dce8858306f0afc133df96dc3"),
    "scripts/qa/test_signed_staff_survey_candidate.py": ("100644", "93d1f0cd779bc64dad8a189ce3afb52895a36122"),
    "scripts/qa/test_signed_student_lifecycle_candidate.py": ("100644", "1b7cc642e12ef7a84da936480241adc0c4a56edc"),
    "scripts/test-live.sh": ("100755", "09ea12c5e9cde53bcc1bd54e8f893fb4eddfdcdf"),
    "scripts/test-recovery-snapshot.py": ("100644", "67c60cc0dc37b71c58cde5dbb36bb648250b9423"),
    "scripts/test-recovery.sh": ("100644", "e45f8f6ecfa6dfc6da2269a88c1ad19f5c446ca7"),
}
APPROVED_PRODUCT = "07cdda4cb82d9f04918c0c2b57bf016c35684664"
APPROVED_TREE = "a00a42a8bbc6f784543cf2fd6bea3fce5cc931d0"
CONTROL_ADDITIONS = {
    ".github/workflows/signed-attendance-correction-browser-v2-candidate.yml",
    "docs/SIGNED_ATTENDANCE_CORRECTION_BROWSER_V2_CANDIDATE_GATE.md",
    "scripts/qa/signed_attendance_correction_browser_v2_candidate.py",
    "scripts/qa/test_signed_attendance_correction_browser_v2_candidate.py",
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact attendance correction browser paths")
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
            print("Verified exact seven signed attendance correction browser additions; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Signed attendance correction browser candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
