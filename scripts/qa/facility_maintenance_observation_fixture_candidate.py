"""One-use exact facility maintenance observation fixture candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/facility-maintenance-observation-fixture-candidate.yml"
MANIFEST = ".github/qa/facility-maintenance-observation-fixture-candidate.json"
PINS = {
    "apps/web/app/workspace/[schoolId]/my-facility-maintenance/actions.ts": ("1525830adb789cc4b1047c36c18137029e9f868d", "b2e034abbd2d55e09d98b80aaa7505469984fc03"),
    "apps/web/app/workspace/[schoolId]/my-facility-maintenance/forms.tsx": ("fec84b7da0ccb3559c5d6ec03d0e0b9de323b8d8", "494919a96c5d80910307a218cb147655d7a852bd"),
    "apps/web/e2e/fixture.mjs": ("bf5d8143f14d8a61a140260b258800f5a22ee8cd", "4974aa53e93775db2f5b51cb1cfb41f7b80f93ca"),
    "apps/web/e2e/my-facility-maintenance-fixture.mjs": ("28a7c9ab656f2d0db45f29e2ec13500f0122a4aa", "2a9c5dd360578993872becadce139c09cb3fa5c3"),
    "apps/web/e2e/my-facility-maintenance.spec.ts": ("3bb94031291cf31701899627aa7bfdedca5c0db4", "ca254218976490a305179b52bebed63c83ec2b4d"),
    "apps/web/lib/my-facility-maintenance-observation.ts": ("0000000000000000000000000000000000000000", "1221c25fb9538ba9d5f52c2951e6b8261eb61cff"),
    "apps/web/lib/my-facility-maintenance-ticket.ts": ("52616ec8fa184bc8a4b450cc23c9ce3e08b1738f", "0c41a1e5a6b6da118a874395cc3b1347a77d3169"),
    "apps/web/test/my-facility-maintenance-observation.test.ts": ("0000000000000000000000000000000000000000", "dfb2c5871d920e85b04b5b5822a8e4507f21762a"),
}
RETAINED = {
    ".github/qa/admissions-setup-fixture-candidate.json": "d36d4fce4b40525bd4a7d7a7e176ed9ead438cd0",
    ".github/qa/campus-creation-observation-fixture-candidate.json": "d90c2daff145c24df50c6d0301515fb1aa29243e",
    ".github/qa/candidate-validation.json": "4fc3a0bd5c37a3efc72612901368d27ebe51c311",
    ".github/qa/class-participation-fixture-candidate.json": "c6e8d23bc20bd701fd1b36dff0a950c492fc6c7b",
    ".github/qa/class-participation-record-fixture-candidate.json": "15eea1f26fc0d07f9a2092981739d7073be06415",
    ".github/qa/linked-child-library-point-candidate.json": "f925f80844db300f7e7a07ede98ba22709e5ffa2",
    ".github/qa/operational-follow-ups-no-store-fixture-candidate.json": "cb7122ad6c7d269c2c58699ff100f497c1999142",
    ".github/qa/own-conference-schedule-fixture-candidate.json": "91248016456c188dbdba844eda8573409354e78e",
    ".github/qa/staff-leave-observation-fixture-candidate.json": "4ed9d5dda4c67117a506bb577d4337cb9ea48ceb",
    ".github/workflows/admissions-setup-fixture-candidate.yml": "3f2af4030e76022fb9334bd4f097fd62db64a17b",
    ".github/workflows/api.yml": "4d00f9b7e6099d32706d1c1a2be09a7635fa97b1",
    ".github/workflows/campus-creation-observation-fixture-candidate.yml": "c0e054b816ac719650ddc1c8e80e1ad8dac1bca7",
    ".github/workflows/candidate-validation.yml": "258ee9cce26bcefac84c99204b95e3a1ebec1e5b",
    ".github/workflows/class-participation-fixture-candidate.yml": "32aff8e5a4735c2fdcbb3f3b9bfe3d38701741aa",
    ".github/workflows/class-participation-record-fixture-candidate.yml": "7bc8fca18045aa7bcd94c4ab224e71efca358590",
    ".github/workflows/clients.yml": "e89ff7db57c0c2859a7890dbcf52d846edd80c0b",
    ".github/workflows/linked-child-library-point-candidate.yml": "a1ae4ddeb3aa2ecb5d8a091e04a84f71fbcb308e",
    ".github/workflows/live-acceptance.yml": "39596a1a3667d84422a2c791b61813bf87f95ba8",
    ".github/workflows/operational-follow-ups-no-store-fixture-candidate.yml": "968540c03db1ce80c61bf3ad07c4d59496fc243c",
    ".github/workflows/own-conference-schedule-fixture-candidate.yml": "e00eb453fb7761b3308eab19f27b50dcb1ac3c51",
    ".github/workflows/staff-leave-observation-fixture-candidate.yml": "2870200ac87b3224f3195a0fc89af6f8331a2a8c",
    "apps/api/src/main/java/com/eduverse/AttendanceCorrections.java": "af530dbe3e60da9f4c997533b1a7280283783290",
    "apps/api/src/main/java/com/eduverse/ClassActivityParticipation.java": "00d77347cb7ad15d087ed1827fd473c4a78b7023",
    "apps/api/src/main/java/com/eduverse/Guardians.java": "f8a76ce1e8418d542ae98496dee9b2644a4b5eaa",
    "apps/api/src/main/java/com/eduverse/PublicAdmissionForms.java": "39096217db2a367ccc2b0565a808dbce567bfbaa",
    "apps/api/src/main/java/com/eduverse/SchoolAnnouncements.java": "acb87e85fb2a688bf195a9615cdb689aa3ba1e1f",
    "apps/api/src/main/java/com/eduverse/SchoolCampuses.java": "4627c15197e3b3bd4777c3fe9c2ca85d1e020c75",
    "apps/api/src/main/java/com/eduverse/SchoolFacilityMaintenance.java": "c7d750ad743760e9fd4e7672ebd4c99081d5e1cc",
    "apps/api/src/main/java/com/eduverse/SchoolHelpdeskMessages.java": "f6f410260f536e5f1cd05b32fcce34732e3488c0",
    "apps/api/src/main/java/com/eduverse/SchoolLearningQuizzes.java": "3a9ea83927a30f11a1c9d7d5a86370f78ea3d871",
    "apps/api/src/main/java/com/eduverse/SchoolLibraryLoans.java": "92445caea88ef55476b542fab4c7b16bf1122eb7",
    "apps/api/src/main/java/com/eduverse/SchoolStaffFollowups.java": "29a9d786bbc3eada36611097e371444b194b4cca",
    "apps/api/src/main/java/com/eduverse/SchoolStaffLeave.java": "0a407bbacc5a71b3fb984972e1b857ee9de3c52b",
    "apps/api/src/main/resources/db/migration/V125__private_class_activity_participation.sql": "133b18ab83dd97daa7087ac237f260c3b1895c61",
    "apps/api/src/test/java/com/eduverse/AdmissionPlacementExamReleaseTest.java": "2b71e6e25c9b598bea621a91b9a9ebf1fb95085c",
    "apps/api/src/test/java/com/eduverse/CampusCatalogueCreationObservationTest.java": "4705bb3d2caf0da6357e17f4b5a6266e97a0d426",
    "apps/api/src/test/java/com/eduverse/ClassActivityParticipationPostgresTest.java": "8a01f63d5afb0e310a603b7a037eeb05449006c2",
    "apps/api/src/test/java/com/eduverse/GuardianChildPageCurrentAuthorityTest.java": "ff6f43dfe7650bfb885aa70958e8d24fd1054f3c",
    "apps/api/src/test/java/com/eduverse/MemberLibraryLoanPageCurrentAuthorityTest.java": "0bf710fb4708127b08e6425f510c83be7838db0b",
    "apps/api/src/test/java/com/eduverse/PublicAdmissionAnswersCurrentAuthorityTest.java": "4d704ddab17b3baaf49eb20ade444ee14bf952a7",
    "apps/api/src/test/java/com/eduverse/SchoolHelpdeskMessageObservationTest.java": "f632ca86502f61feb61538bfc1697bee400fd083",
    "apps/api/src/test/java/com/eduverse/StaffLeaveRecordedObservationTest.java": "31f8b1873c5b98590cffc769d1dc8bca3a998e56",
    "apps/api/src/test/java/com/eduverse/WithdrawalAttendanceGuardTest.java": "3aad1eca77ac169426b5c8c48d38fd1c7d26db1e",
    "apps/api/src/test/java/com/eduverse/WithdrawalClassAnnouncementFeedGuardTest.java": "a2cdb9511f447f1a9cfecd3514b51db089464ebd",
    "apps/api/src/test/java/com/eduverse/WithdrawalQuizAttemptGuardTest.java": "6c1a048adda495ebc9347cf414fc1e73a34fe153",
    "apps/mobile/lib/features/workspace/data/admissions_cases.dart": "e8599415f4723cc63c10d82fc5e028ba331c28b5",
    "apps/mobile/lib/features/workspace/data/linked_children.dart": "2513dae4c061e0dde263c5c5b44d94754ba3125d",
    "apps/mobile/lib/features/workspace/data/member_certificates.dart": "4ba906f416f78514b017001601b0f1026ce038b6",
    "apps/mobile/lib/features/workspace/data/member_library_loans.dart": "99c62e53b922bcb01b28ab0a48e8ebf097852129",
    "apps/mobile/lib/features/workspace/data/placement_transition_context.dart": "ca3fbb1868588e7ac1918c912d0a891364b187af",
    "apps/mobile/lib/features/workspace/data/school_directory.dart": "d07851000883d1e0e73300f4746c6c19f51f205c",
    "apps/mobile/lib/features/workspace/data/school_setup_review.dart": "e03de3e54d29b891f03a486cd18185823f0166a8",
    "apps/mobile/lib/features/workspace/data/staff_audit_timeline.dart": "3a4e891c86844b5eee8633177dfc81bc682bc51d",
    "apps/mobile/lib/features/workspace/data/staff_recorded_recognition.dart": "1ed285d389ae8fef6d4f3ff4f43433d2454a3298",
    "apps/mobile/lib/features/workspace/data/staff_survey_draft_editor.dart": "f3b6f6517b240aa9658bb10d84b6b368501bf7da",
    "apps/mobile/lib/features/workspace/presentation/admissions_view.dart": "12c07ef3dffe1663ea44b741ffbf97dc13b75970",
    "apps/mobile/lib/features/workspace/presentation/my_children_view.dart": "ef912aa61ef8da995291f11b6eb256ffb20b9d7d",
    "apps/mobile/lib/features/workspace/presentation/placement_transition_context_view.dart": "43330f4e5c0fb8e1f288d8eebc9573eaafe1e04d",
    "apps/mobile/lib/features/workspace/presentation/school_setup_review_view.dart": "c2ab2c2ac690f1cf995db53d5847ed4ff81e4bca",
    "apps/mobile/lib/features/workspace/presentation/staff_audit_timeline_view.dart": "953f6cbb4afd8a7ec94a3c723afda725686f4c66",
    "apps/mobile/lib/features/workspace/presentation/staff_recorded_recognition_view.dart": "96c3416e1450d31b7f9e60b9ec39ca1e78bd3df6",
    "apps/mobile/lib/features/workspace/presentation/staff_survey_draft_editor_view.dart": "2d70d9d3a85a207e8336a911f666ff93cf9e8ac2",
    "apps/mobile/lib/features/workspace/presentation/workspace_screen.dart": "25f33ad035d7419379b441597a79d87f9e42fa3d",
    "apps/mobile/test/admission_submitted_choices_test.dart": "001d551c5e21b3db6fa4bfa77741e9505282c583",
    "apps/mobile/test/linked_child_point_test.dart": "bfd9b5da86febae3e8371b9674b4a5b25f8c1ccb",
    "apps/mobile/test/member_certificates_test.dart": "7a4d193e9cd719be7d37ab927cdd3e22476bb890",
    "apps/mobile/test/member_library_loans_test.dart": "741b64ec2d9d4a9661ff09bf563d14a6f604d4af",
    "apps/mobile/test/placement_transition_context_test.dart": "ab577faa5b1ed4f7e9ed78461a54393a0019d957",
    "apps/mobile/test/school_setup_review_test.dart": "be84c6f4b46f3c501296ea88401e9c572f914b20",
    "apps/mobile/test/staff_audit_timeline_test.dart": "fbc22ffd3c8f5eea1f78b2bdd12ac691917aad7a",
    "apps/mobile/test/staff_recorded_recognition_test.dart": "565a9fee68b0064e63b8d2ea0e443541f342894d",
    "apps/mobile/test/staff_survey_closed_definition_test.dart": "512f7775570907b80af1439a402aeb495d3a4b4a",
    "apps/web/app/workspace/[schoolId]/campuses/access.ts": "d0fdafdff77b0033dd5e804b9e13a948876115ea",
    "apps/web/app/workspace/[schoolId]/campuses/actions.ts": "7f396e7c38cedd7ea7ace264ab9713d74cf76342",
    "apps/web/app/workspace/[schoolId]/campuses/campus-controls.tsx": "7b86fbd1c0c57494fc443f6faa0052a1647ba033",
    "apps/web/app/workspace/[schoolId]/campuses/page.tsx": "ebcd200025fc6d500605c9234a5172f164e59852",
    "apps/web/app/workspace/[schoolId]/homework/frame.tsx": "5d58bf204a21b94e333ce622e7ddb31cc822ec52",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/page.tsx": "d0210b2be6eb83e23c0179aac93625e4ccc16fc4",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/page.tsx": "aa51e4835763aaf53d8dbeb44566cbc45091b78d",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/record-actions.ts": "05e295fbf8907d055e95bc15da62f7fd577350df",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/record-controls.tsx": "be375314e4b9af7a6460602f4af83f7a87c07504",
    "apps/web/app/workspace/[schoolId]/my-classes/conference-schedule/page.tsx": "38a7ca71b748b61e1a8e65090de6170e78f9e8de",
    "apps/web/app/workspace/[schoolId]/my-classes/conference-schedule/retained-guard.tsx": "e989fb30d24af2fdf42326a1a608acdee9cb96ee",
    "apps/web/app/workspace/[schoolId]/my-classes/page.tsx": "abe7bad6b228f95f8d5fc5881aeeed8b7623a22d",
    "apps/web/app/workspace/[schoolId]/my-facility-maintenance/page.tsx": "8883e3bccef08f2584bd644b92d81a4c248d2218",
    "apps/web/app/workspace/[schoolId]/my-library/loans/[loanCursor]/page.tsx": "c768764ba6224f10899614ffc813a24d83a04497",
    "apps/web/app/workspace/[schoolId]/my-library/loans/loans.module.css": "1cf1453586ec3f869ddf6f09bc9fcc9276fe74ae",
    "apps/web/app/workspace/[schoolId]/my-library/loans/page.tsx": "8e5395ec29ba21cfb9503232c1682a9eb3542691",
    "apps/web/app/workspace/[schoolId]/my-operational-follow-ups/page.tsx": "720c258f310d28ce7057df909e2b27d2be07190c",
    "apps/web/app/workspace/[schoolId]/my-report-cards/print-controls.tsx": "9b4de6d45ca03ff3a8669642a9fe0bc4b0613c94",
    "apps/web/app/workspace/[schoolId]/my-staff-leave/actions.ts": "d4f8357204038c3f299b3f78bd1d75baea7157ee",
    "apps/web/app/workspace/[schoolId]/my-staff-leave/forms.tsx": "b5dd3f9e3fcf8df55c6438c9a351711b45e7e741",
    "apps/web/app/workspace/[schoolId]/setup-review/page.tsx": "f1309a926a4e63f0ccfb0162e98d9f756ab28759",
    "apps/web/e2e/admissions-setup-fixture.mjs": "6108ad3483469d48d2bc289867dcc80b5cd09c53",
    "apps/web/e2e/admissions-setup.spec.ts": "a0a796fd65ac24eeaf5595c7871f33cf2ff1447a",
    "apps/web/e2e/campus-creation-observation-fixture.mjs": "e9a1ae6606917239488b26e9cf9a01130e4e88cc",
    "apps/web/e2e/campus-creation-observation.spec.ts": "0f012aea145682d29f378fbc4436e5f5907a217d",
    "apps/web/e2e/campus-directory-fixture.mjs": "4198b8d52047735ad0a6998fbd89f32fb2f65746",
    "apps/web/e2e/campus-directory.spec.ts": "f507b9187d2d3023fe5fb31f8bfc521455edfd57",
    "apps/web/e2e/class-activity-fixture.mjs": "553fb68b526d3246b5b188f0fe36a7b4f32a3ad9",
    "apps/web/e2e/class-activity.spec.ts": "69e34fe47b274c9aae04c0172c96afa937a0cf96",
    "apps/web/e2e/class-participation-fixture.mjs": "d50a85895d111e7df3d448e0cae8362542e8f630",
    "apps/web/e2e/class-participation-record-fixture.mjs": "e17bc19002fa859bfad579c8fcccd215900b7dd8",
    "apps/web/e2e/class-participation-record.spec.ts": "da3d68cfed7fc885c9282e3b2273f5131e8b7281",
    "apps/web/e2e/class-participation.spec.ts": "c86d9fc72f19335f45552f7f77b743ce707b4526",
    "apps/web/e2e/member-library-loans.spec.ts": "dc6ef5e88b06c710e3121866e25efb915e08ad0f",
    "apps/web/e2e/my-staff-leave.spec.ts": "1a249325ae7a2317e1a91af9966ad9efdfdf6e7c",
    "apps/web/e2e/operational-follow-ups-fixture.mjs": "17a3113fa3cad4bdfed9107097a7bab57b4a6ecf",
    "apps/web/e2e/operational-follow-ups.spec.ts": "c0bbea2843ad76a82c7afa65713821e3cbc991f5",
    "apps/web/e2e/own-conference-schedule-fixture.mjs": "38ea191a5b6abe88d7ae65caf575f2e581e592e6",
    "apps/web/e2e/own-conference-schedule.spec.ts": "ef225e78d600aa020a4bd181abe06827fc46d394",
    "apps/web/lib/academic-view.ts": "55641ce7e988586de1c8026d4810b718d8332950",
    "apps/web/lib/api.ts": "26144479a6b280cbb779635e5cfb14ea9e57143e",
    "apps/web/lib/assigned-class-api.ts": "f39f33b821997de4ff190c35a3a9ef9094e07121",
    "apps/web/lib/auth.ts": "eeed5eb045cb71f337389d4121ec2e66c8804b9a",
    "apps/web/lib/calendar-event-contracts.ts": "fd484e2fb17b6a399c2ff43cf065809730653b13",
    "apps/web/lib/campus-directory-api.ts": "65409a0ee3a9fab73c8e2c6acea316950278e92a",
    "apps/web/lib/campus-directory-contracts.ts": "ae4c1c9aef1e397985da0ca67223c4fbb8edd039",
    "apps/web/lib/campus-directory-review.ts": "4ce72b1be966da76a4ff84ff3c0a2f9448ff8e76",
    "apps/web/lib/class-activity-contracts.ts": "14062771e3764dd61adb0f2d74a45762622b8f15",
    "apps/web/lib/class-activity-history-api.ts": "8e2073984909fa2454ea724129da8406861dfbc1",
    "apps/web/lib/class-participation-api.ts": "4e51a460c030d0deb4f69884533676a3b30e814c",
    "apps/web/lib/class-participation-contracts.ts": "eb3fff9d1c47f3d66c680db00fde3f1eeacf2992",
    "apps/web/lib/class-participation-ticket.ts": "cd897d38feb6e9a58fe96332147e95e9363b654b",
    "apps/web/lib/guardian-api.ts": "a408980af6f5b0e86262cb40618a81d346bbb242",
    "apps/web/lib/guardian-contracts.ts": "aad37432aa70e6b3b8c0e9ee97b03e93a80e0fcd",
    "apps/web/lib/member-library-api.ts": "07dcd87cc6d8880a95ac543340ef2a088deca4a9",
    "apps/web/lib/member-library-contracts.ts": "2505e9852f557bef767bb9ef3f4886eecb7a81f8",
    "apps/web/lib/member-library-loan-api.ts": "b881d4571feefc4742d5f27d98f9eececa37d335",
    "apps/web/lib/member-library-loan-contracts.ts": "3a167af075eb9151c52f404f2f3446de66c57e54",
    "apps/web/lib/member-own-loan-exact.ts": "1ecfca456ee54b2d3c0567442763234e26c590cc",
    "apps/web/lib/my-facility-maintenance-contracts.ts": "bc18a1e9a374f7efc4804b25619158607074e676",
    "apps/web/lib/my-facility-status-followup.ts": "4fc6f7044951b2943b5e3800d2eb0687dbe20dc9",
    "apps/web/lib/my-staff-leave-api.ts": "327a922b988853b4f84a15716e4d001010711bec",
    "apps/web/lib/my-staff-leave-contracts.ts": "e0d824fd69d4f012cb58e0f749c9b3c70f2f23fc",
    "apps/web/lib/my-staff-leave-ticket.ts": "9ff305accedc0c4c2d7c0f4146dbb3970a4fca58",
    "apps/web/lib/operational-follow-ups-api.ts": "a3678c7c462e377cf061600cd6ea061ca044ea24",
    "apps/web/lib/operational-follow-ups-read.ts": "82979609a3b9ae4b7921ac3f3ee495e8bfbfb967",
    "apps/web/lib/own-assigned-conference-api.ts": "8f4a5e903f3b6b379d6419b944bea00922222d57",
    "apps/web/lib/own-assigned-conference-contracts.ts": "ca884980ff42f95e1f86675bff2c6266eb56717d",
    "apps/web/lib/school-setup-review-api.ts": "55b8d007f067970e3ffc3e3d6fd065a0a916ebc0",
    "apps/web/lib/student-homework-api.ts": "6a832e021cc828652eaac9630480b17ee23d0df5",
    "apps/web/next.config.ts": "86dbc45bfa1c3c73687163ee5687303880ddd437",
    "apps/web/package-lock.json": "51535a3376f4187ed718784512eb5eb2185b8383",
    "apps/web/package.json": "9eb017b3b13672246e1de00edd82debee86a65c5",
    "apps/web/playwright.config.ts": "c37df3b7421a1265802e8152a4365217ca93ff1d",
    "apps/web/playwright.guardian-transport-delivery.config.ts": "727b6bbac0865ecc7a625c97006663b06442a328",
    "apps/web/test/attendance-policy-degrade.test.ts": "b62c7bfe095aca822e6d55227c30aebdfa9e6344",
    "apps/web/test/campus-creation-observation.test.ts": "822860ba354135642fb24bc590e4ec5fae2a6a12",
    "apps/web/test/class-participation.test.ts": "c95cec9c9c489333d011f2594c2786c52cedee71",
    "apps/web/test/linked-library-loan-point.test.ts": "e69f5517e1609d7b0ae120bfa772fcc32f89a0d2",
    "apps/web/test/my-staff-leave-known-reference.test.ts": "0a0abcd4ac7ca17e260df3be9e22eb3e416cb6a9",
    "apps/web/test/operational-follow-up-return.test.ts": "1ed6e312d589a5e7cd73d6451ba4a44e21777a73",
    "apps/web/test/operational-follow-ups-read.test.ts": "fc31372e3e11f8cd6495d6cfff3cb6035c4a1d69",
    "apps/web/test/own-assigned-conference.test.ts": "133afe0f52471fd0f43501bbb1ad733eed62f93d",
    "apps/web/test/school-setup-review.test.ts": "5fb0cde183de221c2fbfd036efcc3a20256be428",
    "contracts/openapi/campus-directory.yaml": "418e528c636ac7c4fb796db9733927a66d30fb10",
    "contracts/openapi/class-activity-participation.yaml": "d6e28ff8ebf4bcac07ea639effdc9db36f3efea6",
    "contracts/openapi/facility-maintenance.yaml": "f658898e366ae69eb245a1607cc488ca6da1ea35",
    "contracts/openapi/helpdesk-messages.yaml": "390b35c3de247108a3248a458054ba5959ebc22e",
    "contracts/openapi/school-directory.yaml": "f69d49950fc86dbaa0d8180f78ab94d5ee3a93f9",
    "contracts/openapi/staff-followups.yaml": "778fd5ae9559e36022cbccd32099e8ca7f4c2ffc",
    "contracts/openapi/staff-leave.yaml": "7697a7d7c2447b4649993736e09edf449bb95e68",
    "scripts/qa/admissions_setup_fixture_candidate.py": "a6fe480065b9e046aae0962de08fa7dfb1dd9ea4",
    "scripts/qa/campus_creation_observation_fixture_candidate.py": "a339af4ceb62665d11b46ec749c8736abe0fe006",
    "scripts/qa/candidate_validation.py": "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30",
    "scripts/qa/class_participation_fixture_candidate.py": "779182cc7f817dd51677800cab7ea4bdf1968a7b",
    "scripts/qa/class_participation_record_fixture_candidate.py": "02aef3003c973f184152333ae166a9036af6b7c4",
    "scripts/qa/linked_child_library_point_candidate.py": "33300909dba45638b4c0884a271a0e3dde83aa84",
    "scripts/qa/operational_follow_ups_no_store_fixture_candidate.py": "0c28cab81b14c5f65c4169838d6d63c03d65f64b",
    "scripts/qa/own_conference_schedule_fixture_candidate.py": "5452439c6eb23f2971beb0e9a6487734d84b2def",
    "scripts/qa/staff_leave_observation_fixture_candidate.py": "31b600b952bcca2e85035c416916186eb764a38c",
    "scripts/qa/test_admissions_setup_fixture_candidate.py": "198bcf9ec9f99403ce2a34a314e4ed6c38e6514e",
    "scripts/qa/test_campus_creation_observation_fixture_candidate.py": "05a9ae5a250dcef4d742f5f22d4fb397a8d59f00",
    "scripts/qa/test_candidate_validation.py": "355179661bef556c6dee57cf521d11d1b6cb1237",
    "scripts/qa/test_class_participation_fixture_candidate.py": "c41a36f084eee78e322f6f2765190a8b488e50e5",
    "scripts/qa/test_class_participation_record_fixture_candidate.py": "1c9fd60b4356dcdfd0cc3568771f8ad64916b1b7",
    "scripts/qa/test_linked_child_library_point_candidate.py": "89672bae9b60d36f009c7c8404529284bbd98b5d",
    "scripts/qa/test_operational_follow_ups_no_store_fixture_candidate.py": "6f866d4917cd53f6e2745c1be3f0d761cab0cf3d",
    "scripts/qa/test_own_conference_schedule_fixture_candidate.py": "eb345d6bb2b5f31e632f9eeca6ef5a80f76054b2",
    "scripts/qa/test_staff_leave_observation_fixture_candidate.py": "6a7d85261bc2b919b7c7a0005c40ceccc6c34804",
}
ACTUAL = "b47d9535568512fb96191b3ee6e5f733c7b03a4c"
ACTUAL_TREE = "77b8925b18d4f804e2a5b3b64d90922ab6c5c3bd"
CONTROL_PATHS = {".github/workflows/facility-maintenance-observation-fixture-candidate.yml", "scripts/qa/facility_maintenance_observation_fixture_candidate.py", "scripts/qa/test_facility_maintenance_observation_fixture_candidate.py"}
DRAFT_ONLY = False  # Source-only draft; cannot qualify before final independent review.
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact facility maintenance observation fixture paths")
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
    need(len(fields) % 2 == 0 and 1 <= len(fields) // 2 <= 10, "unexpected change count")
    result = {}
    for i in range(0, len(fields), 2):
        old, new, before, after, status = fields[i].decode("ascii").split(" ")
        path = fields[i + 1].decode("ascii")
        need(path not in result and new == "100644" and sha(after) and status in ("A", "M"), "unexpected path/mode")
        need((status == "A" and old == ":000000" and before == "0" * 40) or
             (status == "M" and old == ":100644" and sha(before)), "invalid original mode")
        result[path] = (status, before, after)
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


def installed_control(root, commit):
    _, actual = headers(root, commit)
    need(actual == ACTUAL and oid(root, actual + "^{tree}") == ACTUAL_TREE, "wrong frozen actual")
    delta = changes(root, actual, commit)
    need(set(delta) == CONTROL_PATHS and all(v[0] == "A" for v in delta.values()), "wrong installed A3 control")
    retained(root, actual)
    retained(root, commit)


def control(root, head):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == head, "wrong control commit")
    _, parent = headers(root, head)
    installed_control(root, parent)
    delta = changes(root, parent, head)
    need(set(delta) == {MANIFEST} and delta[MANIFEST][0] == "A", "not one-use manifest addition")
    value = manifest_value(git(root, "show", head + ":" + MANIFEST))
    need(value["base"] == parent, "wrong control parent")
    return value


# Exact combined central fixture, facility fixture and browser spec literal replacements.
# Prove forward and inverse bytes, independently of caller-selected SHA.
LITERAL = {
    "apps/web/e2e/fixture.mjs": (
        ("  if (path.pathname === '/api/v1/me/schools') return json(200, [\n    // Keep the default staff persona’s primary school ahead of feature test tenants.\n    { id: school, slug: 'orchard', displayName: orchard.displayName, permissions: facilitiesFixture.catalogueGrants() ?? [...myTimetableCoverFixture.grants(), ...myStaffSurveyFixture.grants(), ...(ownStaffLeaveMode!==null&&ownStaffLeaveMode!=='off'?['leave.request']:[]),\n      ...(['both','manage'].includes(stockRegisterMode) ? ['inventory.stock.manage'] : []),\n      ...(['both','read'].includes(stockRegisterMode) ? ['inventory.stock.read'] : []), reportTemplateConfigure, calendarRead, calendarManage, draftPermission, reportApproverPermission, reportPublishPermission, 'fees.manage','fees.read','fees.issue','fees.payments.record','fees.payments.reverse','students.read','students.create','students.update','students.guardians.manage','students.accounts.manage','schools.brand.configure', 'academics.read', 'academics.manage', 'attendance.read', 'attendance.manage', correctionsRequest, correctionsDecide, homeworkRead, homeworkManage, submissionRead, submissionGrade, examRead, examManage, marksEnter, marksApprove, marksPublish, management] },\n    ...reportCardSourceReviewFixture.memberSchools,".encode("utf-8"), "  if (path.pathname === '/api/v1/me/schools') return json(200, [\n    // Keep the default staff persona’s primary school ahead of feature test tenants.\n    { id: school, slug: 'orchard', displayName: orchard.displayName, permissions: facilitiesFixture.catalogueGrants() ?? [...myTimetableCoverFixture.grants(), ...myStaffSurveyFixture.grants(), ...(ownStaffLeaveMode!==null&&ownStaffLeaveMode!=='off'?['leave.request']:[]),\n      ...myFacilityMaintenanceFixture.grants(request.headers.authorization),\n      ...(['both','manage'].includes(stockRegisterMode) ? ['inventory.stock.manage'] : []),\n      ...(['both','read'].includes(stockRegisterMode) ? ['inventory.stock.read'] : []), reportTemplateConfigure, calendarRead, calendarManage, draftPermission, reportApproverPermission, reportPublishPermission, 'fees.manage','fees.read','fees.issue','fees.payments.record','fees.payments.reverse','students.read','students.create','students.update','students.guardians.manage','students.accounts.manage','schools.brand.configure', 'academics.read', 'academics.manage', 'attendance.read', 'attendance.manage', correctionsRequest, correctionsDecide, homeworkRead, homeworkManage, submissionRead, submissionGrade, examRead, examManage, marksEnter, marksApprove, marksPublish, management] },\n    ...reportCardSourceReviewFixture.memberSchools,".encode("utf-8")),
    ),
    "apps/web/e2e/my-facility-maintenance-fixture.mjs": (
        ("  async function api(path,request,read,json) {\n    if(mode===null)return false;\n    const cap=path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/facilities\\/maintenance\\/capabilities$/);\n    const exact=path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/facilities\\/categories\\/([0-9a-f-]+)\\/items\\/([0-9a-f-]+)\\/maintenance\\/my-requests(?:\\/([0-9a-f-]+)(?:\\/(cancellation))?)?$/);\n    if((cap??exact)?.[1]!==school)return false;\n    const response=(status,body={})=>{json(status,body);return true;};\n    if(mode==='off'||request.headers.authorization!=='Bearer '+accessToken())return response(403);\n    if(cap)return response(200,{canReport:true,canRead:false,canManage:false});\n    const [,,cat,place,id,cancellation]=exact;\n    if(cat!==category||place!==facility)return response(404);\n    if(request.method==='GET') {\n      calls.push({action:id?'read-exact':'read'});\n      if(id) {\n        const found=rows.find((row)=>row.id===id);\n        if(found&&id===idFor(1)&&mode==='cancel-review-partial')return response(206,found);\n        if(found&&id===idFor(1)&&mode==='status-outage')return response(503);\n        if(found&&id===idFor(1)&&mode==='status-mismatch')return response(200,{...found,id:idFor(2)});\n        return found?response(200,found):response(404);\n      }\n      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??'30');".encode("utf-8"), "  async function api(path,request,read,json) {\n    if(mode===null)return false;\n    const cap=path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/facilities\\/maintenance\\/capabilities$/);\n    const observed=path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/facilities\\/categories\\/([0-9a-f-]+)\\/items\\/([0-9a-f-]+)\\/maintenance\\/my-requests\\/recorded-observation$/);\n    const exact=path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/facilities\\/categories\\/([0-9a-f-]+)\\/items\\/([0-9a-f-]+)\\/maintenance\\/my-requests(?:\\/([0-9a-f-]+)(?:\\/(cancellation))?)?$/);\n    if((cap??observed??exact)?.[1]!==school)return false;\n    const response=(status,body={})=>{json(status,body,{'Cache-Control':'no-store'});return true;};\n    if(mode==='off'||request.headers.authorization!=='Bearer '+accessToken())return response(403);\n    if(cap)return response(200,{canReport:true,canRead:false,canManage:false});\n    const [,,cat,place,id,cancellation]=observed??exact;\n    if(cat!==category||place!==facility)return response(404);\n    if(observed) {\n      if(request.method!=='POST'||path.search||request.headers['content-type']!=='application/json')return response(400);\n      const input=JSON.parse(await read(request));\n      calls.push({action:'observe',input});\n      if(!input||typeof input!=='object'||Object.keys(input).sort().join(',')!=='kind,operationId,summary'||\n        !['LIGHTING','PLUMBING','HVAC','EQUIPMENT','FURNISHINGS','SURFACE','OTHER'].includes(input.kind)||\n        !/^[0-9a-f-]{36}$/.test(input.operationId??'')||typeof input.summary!=='string')return response(400);\n      const prior=operations.get(input.operationId);\n      if(!prior||prior.input.kind!==input.kind||prior.input.summary!==input.summary)return response(404);\n      const current=rows.find(row=>row.id===prior.receipt.id);\n      return current?response(200,{id:current.id,state:current.state,revision:current.revision}):response(404);\n    }\n    if(request.method==='GET') {\n      calls.push({action:id?'read-exact':'read'});\n      if(id) {\n        const found=rows.find((row)=>row.id===id);\n        if(found&&id===idFor(1)&&mode==='cancel-review-partial')return response(206,found);\n        if(found&&id===idFor(1)&&mode==='status-outage')return response(503);\n        if(found&&id===idFor(1)&&mode==='status-mismatch')return response(200,{...found,id:idFor(2)});\n        if(found&&mode==='ambiguous'&&Array.from(operations.values()).some(operation=>operation.receipt.id===found.id)) {\n          const {reporterLabel,...record}=found;\n          return response(200,record);\n        }\n        return found?response(200,found):response(404);\n      }\n      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??'30');".encode("utf-8")),
        ("    }\n    return response(405);\n  }\n  return {tracePath,health,api};\n}".encode("utf-8"), "    }\n    return response(405);\n  }\n  const grants=authorization=>mode==='ambiguous'&&authorization==='Bearer '+accessToken()?['facilities.maintenance.report']:[];\n  return {tracePath,health,api,grants};\n}".encode("utf-8")),
    ),
    "apps/web/e2e/my-facility-maintenance.spec.ts": (
        ("  await page.getByRole('button',{name:'Continue to school sign-in'}).click();\n  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();\n}\ntest('reporter enters exact known references without catalogue, reviews one physical line and retries only the same committed operation',async({page,request})=>{\n  await login(page);\n  await request.post(trace,{data:{mode:'ambiguous',reset:true}});\n  try {".encode("utf-8"), "  await page.getByRole('button',{name:'Continue to school sign-in'}).click();\n  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();\n}\ntest('reporter enters exact known references without catalogue, reviews one physical line and checks only the original recorded operation after uncertainty',async({page,request})=>{\n  await login(page);\n  await request.post(trace,{data:{mode:'ambiguous',reset:true}});\n  try {".encode("utf-8")),
        ("    await review.getByRole('checkbox').check();\n    await review.getByRole('button',{name:'Confirm report'}).click();\n    await expect(review.getByRole('alert')).toContainText('We could not verify the result.');\n    await review.getByRole('button',{name:'Retry same report'}).click();\n    await expect(review.getByRole('status')).toContainText('Original maintenance receipt confirmed.');\n    await review.getByRole('link',{name:'View current request'}).click();\n    const detail=page.getByRole('region',{name:'Maintenance request details'});\n    await expect(detail.getByText('Open',{exact:true})).toBeVisible();".encode("utf-8"), "    await review.getByRole('checkbox').check();\n    await review.getByRole('button',{name:'Confirm report'}).click();\n    await expect(review.getByRole('alert')).toContainText('We could not verify the result.');\n    await expect(review.getByRole('button',{name:'Retry same report'})).toHaveCount(0);\n    await expect(review.getByRole('button',{name:'Confirm report'})).toHaveCount(0);\n    const observe=review.getByRole('button',{name:'Check recorded report'});\n    await expect(observe).toBeDisabled();\n    await review.getByRole('checkbox').check();\n    await observe.click();\n    await expect(review.getByRole('status')).toContainText('A matching recorded report was observed. Status at the check: Open.');\n    await expect(review.getByRole('button',{name:'Check recorded report'})).toHaveCount(0);\n    const observed=await (await request.get(trace)).json();\n    expect(observed).toHaveLength(3);\n    expect(observed[0]).toMatchObject({action:'report',input:{kind:'FURNISHINGS',summary:text,operationId:expect.stringMatching(/^[a-f0-9-]{36}$/)}});\n    expect(observed[1]).toEqual({...observed[0],action:'observe'});\n    expect(observed[2]).toEqual({action:'read-exact'});\n    await review.getByRole('link',{name:'View current request'}).click();\n    const detail=page.getByRole('region',{name:'Maintenance request details'});\n    await expect(detail.getByText('Open',{exact:true})).toBeVisible();".encode("utf-8")),
        ("    await expect(cancel.getByRole('status')).toContainText('Maintenance request cancelled.');\n    await cancel.getByRole('link',{name:'View current request'}).click();\n    await expect(detail.getByText('Cancelled',{exact:true})).toBeVisible();\n    const writes=(await (await request.get(trace)).json()).filter(({action}:{action:string})=>['report','cancel'].includes(action));\n    expect(writes).toHaveLength(3);\n    expect(writes[0]).toEqual(writes[1]);\n    expect(writes[0]).toMatchObject({action:'report',input:{kind:'FURNISHINGS',summary:text,operationId:expect.stringMatching(/^[a-f0-9-]{36}$/)}});\n    expect(writes[2]).toEqual({action:'cancel',input:{expectedRevision:0}});\n  } finally {await request.post(trace,{data:{mode:null}});}\n});\ntest('catalogue exact entry opens only own history and a concurrently triaged request cannot be withdrawn',async({page,request,browser,baseURL})=>{".encode("utf-8"), "    await expect(cancel.getByRole('status')).toContainText('Maintenance request cancelled.');\n    await cancel.getByRole('link',{name:'View current request'}).click();\n    await expect(detail.getByText('Cancelled',{exact:true})).toBeVisible();\n    const actions=await (await request.get(trace)).json();\n    expect(actions.filter(({action}:{action:string})=>action==='read')).toHaveLength(0);\n    const writes=actions.filter(({action}:{action:string})=>['report','observe','cancel'].includes(action));\n    expect(writes).toEqual([observed[0],observed[1],{action:'cancel',input:{expectedRevision:0}}]);\n  } finally {await request.post(trace,{data:{mode:null}});}\n});\ntest('catalogue exact entry opens only own history and a concurrently triaged request cannot be withdrawn',async({page,request,browser,baseURL})=>{".encode("utf-8")),
    ),
}


def literal_expected(path, before):
    need(0 < len(before) <= 512 * 1024, "unexpected literal source size")
    expected = before
    for original, replacement in LITERAL[path]:
        need(expected.count(original) == 1 and replacement not in expected,
             "literal replacement is not unique")
        expected = expected.replace(original, replacement)
    inverse = expected
    for original, replacement in reversed(LITERAL[path]):
        need(inverse.count(replacement) == 1, "literal inverse not unique")
        inverse = inverse.replace(replacement, original)
    need(inverse == before, "literal inverse changed other bytes")
    return expected


def verify_literals(root, base, head):
    for path in LITERAL:
        before = git(root, "show", base + ":" + path)
        after = git(root, "show", head + ":" + path)
        need(after == literal_expected(path, before), "fixture or spec changed beyond reviewed literal")


def retained(root, commit):
    for path, pin in RETAINED.items():
        expected = ("100644 blob " + pin + "\t" + path).encode("ascii") + b"\0"
        need(git(root, "ls-tree", "-z", commit, "--", path) == expected,
             "retained gate, native marker or browser input changed")


def candidate(root, value):
    check_root(root, detached=True)
    need(oid(root, "HEAD") == value["candidate"], "wrong candidate commit")
    tree, parent = headers(root, value["candidate"])
    need(tree == value["tree"] and parent == value["base"], "wrong candidate tree or parent")
    installed_control(root, parent)
    # Exact before and after blobs for six modified and two added reviewed paths. This is not
    # a generic protected fixture allowlist; any drift needs another review.
    need(changes(root, parent, value["candidate"]) == {p: ("A" if b[0] == "0" * 40 else "M", *b) for p, b in PINS.items()},
         "candidate does not contain the exact reviewed combined modification")
    retained(root, parent)
    retained(root, value["candidate"])
    verify_literals(root, parent, value["candidate"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("manifest", "verify"))
    parser.add_argument("--control", required=True, type=Path)
    parser.add_argument("--candidate", type=Path)
    args = parser.parse_args()
    try:
        need(not DRAFT_ONLY, "draft control cannot qualify")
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
            print("Verified exact reviewed facility maintenance observation fixture modifications and wiring; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Facility maintenance observation fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
