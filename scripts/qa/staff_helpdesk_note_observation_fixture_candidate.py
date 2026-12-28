"""One-use exact staff helpdesk note observation fixture candidate verifier. Never executes candidate code."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO = "ankitraj6767/Eduverse"
ORIGIN = "https://github.com/" + REPO
WORKFLOW = ".github/workflows/staff-helpdesk-note-observation-fixture-candidate.yml"
MANIFEST = ".github/qa/staff-helpdesk-note-observation-fixture-candidate.json"
PINS = {
    "apps/web/app/workspace/[schoolId]/helpdesk/queue/[ticketId]/messages/actions.ts": ("a07ac21ca23936fc5398ff0c6b53946d6ec60607", "f75bf001f70f06f1efed89fbe894a92b25d04d3b"),
    "apps/web/app/workspace/[schoolId]/helpdesk/queue/[ticketId]/messages/form.tsx": ("846e7f711710cb93c9e088895ec70bf2add6e15f", "6c124a4ae460fbe4bf3ada7a76febc5a9f637369"),
    "apps/web/e2e/fixture.mjs": ("47097cfd870bee13b52d9a7db79addb9375149d9", "b9300b67e09621918504b7413ea003283c4201f5"),
    "apps/web/e2e/staff-helpdesk-messages.spec.ts": ("4efd5d30bdaad8e9df904fb8ced1801cf2c09119", "70c7b7fd50b447b9ccfe5117b1b26f0f8fa8c603"),
    "apps/web/lib/staff-helpdesk-note-observation.ts": ("0000000000000000000000000000000000000000", "7a2c72a4caa06f1cd399d6d2eac4420e0fa36f42"),
    "apps/web/test/staff-helpdesk-note-observation.test.ts": ("0000000000000000000000000000000000000000", "542024a2d8aa196ee343c5af3589ddce74866483"),
}
RETAINED = {
    ".github/qa/admissions-setup-fixture-candidate.json": "d36d4fce4b40525bd4a7d7a7e176ed9ead438cd0",
    ".github/qa/campus-creation-observation-fixture-candidate.json": "d90c2daff145c24df50c6d0301515fb1aa29243e",
    ".github/qa/candidate-validation.json": "d0fb2f6c2a8eef41f7c517615af7ef04f9ba6b71",
    ".github/qa/class-participation-fixture-candidate.json": "c6e8d23bc20bd701fd1b36dff0a950c492fc6c7b",
    ".github/qa/class-participation-record-fixture-candidate.json": "15eea1f26fc0d07f9a2092981739d7073be06415",
    ".github/qa/facility-maintenance-observation-fixture-candidate.json": "3fd17fa95db2b331c5e7651ae832ea86cd8951c8",
    ".github/qa/institution-profile-observation-fixture-candidate.json": "62696285b7ab4845b9fac7807d2630a517fc5f8a",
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
    ".github/workflows/facility-maintenance-observation-fixture-candidate.yml": "37bd74dc22900884bb0ba0fdaeff540d3d561fee",
    ".github/workflows/institution-profile-observation-fixture-candidate.yml": "39170e0f33e8c92a430f69beaaf6122864ed3683",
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
    "apps/api/src/main/java/com/eduverse/SchoolHelpdesk.java": "cc6c849a68a34bc470d17b335ce5c38e916ea98a",
    "apps/api/src/main/java/com/eduverse/SchoolHelpdeskMessages.java": "f6f410260f536e5f1cd05b32fcce34732e3488c0",
    "apps/api/src/main/java/com/eduverse/SchoolInstitutionProfile.java": "7034034ce63fbe87ff57d4690119d9cf6a0ba89d",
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
    "apps/mobile/lib/features/workspace/data/reviewed_class_calendar_event_creation.dart": "c1a8c49e8599e2a43575e260f18ff767b1118d3d",
    "apps/mobile/lib/features/workspace/data/school_directory.dart": "d07851000883d1e0e73300f4746c6c19f51f205c",
    "apps/mobile/lib/features/workspace/data/school_setup_review.dart": "e03de3e54d29b891f03a486cd18185823f0166a8",
    "apps/mobile/lib/features/workspace/data/staff_audit_timeline.dart": "3a4e891c86844b5eee8633177dfc81bc682bc51d",
    "apps/mobile/lib/features/workspace/data/staff_recorded_recognition.dart": "1ed285d389ae8fef6d4f3ff4f43433d2454a3298",
    "apps/mobile/lib/features/workspace/data/staff_survey_draft_editor.dart": "f3b6f6517b240aa9658bb10d84b6b368501bf7da",
    "apps/mobile/lib/features/workspace/presentation/admissions_view.dart": "12c07ef3dffe1663ea44b741ffbf97dc13b75970",
    "apps/mobile/lib/features/workspace/presentation/my_children_view.dart": "ef912aa61ef8da995291f11b6eb256ffb20b9d7d",
    "apps/mobile/lib/features/workspace/presentation/placement_transition_context_view.dart": "43330f4e5c0fb8e1f288d8eebc9573eaafe1e04d",
    "apps/mobile/lib/features/workspace/presentation/reviewed_class_calendar_event_creation_view.dart": "242620e0527771d098041babcf2fc92170bd5a11",
    "apps/mobile/lib/features/workspace/presentation/school_calendar_view.dart": "a0ba772f56197b4d3f009b680ea4472c4e62365c",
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
    "apps/mobile/test/reviewed_class_calendar_event_creation_test.dart": "58bfc56bd9f62ce28dfce71031996c0108c95abf",
    "apps/mobile/test/school_setup_review_test.dart": "be84c6f4b46f3c501296ea88401e9c572f914b20",
    "apps/mobile/test/staff_audit_timeline_test.dart": "fbc22ffd3c8f5eea1f78b2bdd12ac691917aad7a",
    "apps/mobile/test/staff_recorded_recognition_test.dart": "565a9fee68b0064e63b8d2ea0e443541f342894d",
    "apps/mobile/test/staff_survey_closed_definition_test.dart": "512f7775570907b80af1439a402aeb495d3a4b4a",
    "apps/web/app/workspace/[schoolId]/campuses/access.ts": "d0fdafdff77b0033dd5e804b9e13a948876115ea",
    "apps/web/app/workspace/[schoolId]/campuses/actions.ts": "7f396e7c38cedd7ea7ace264ab9713d74cf76342",
    "apps/web/app/workspace/[schoolId]/campuses/campus-controls.tsx": "7b86fbd1c0c57494fc443f6faa0052a1647ba033",
    "apps/web/app/workspace/[schoolId]/campuses/page.tsx": "ebcd200025fc6d500605c9234a5172f164e59852",
    "apps/web/app/workspace/[schoolId]/helpdesk/access.ts": "0a3e770c8e45abdefd971f445161c59ce5da1600",
    "apps/web/app/workspace/[schoolId]/helpdesk/queue/[ticketId]/messages/page.tsx": "eb3fdc561ad34ee66c2db8fd1992a6e40cba1662",
    "apps/web/app/workspace/[schoolId]/homework/frame.tsx": "5d58bf204a21b94e333ce622e7ddb31cc822ec52",
    "apps/web/app/workspace/[schoolId]/institution-profile/actions.ts": "7a4f9c5070688739745b371add8ae9339b681416",
    "apps/web/app/workspace/[schoolId]/institution-profile/form.tsx": "deb87c27074722604f38fe992e722254e0d3321b",
    "apps/web/app/workspace/[schoolId]/institution-profile/page.tsx": "08d0eb0fb1ac743393cddf4e7ebd8b7595b4de69",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/page.tsx": "d0210b2be6eb83e23c0179aac93625e4ccc16fc4",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/page.tsx": "aa51e4835763aaf53d8dbeb44566cbc45091b78d",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/record-actions.ts": "05e295fbf8907d055e95bc15da62f7fd577350df",
    "apps/web/app/workspace/[schoolId]/my-classes/activity-log/participation/record-controls.tsx": "be375314e4b9af7a6460602f4af83f7a87c07504",
    "apps/web/app/workspace/[schoolId]/my-classes/conference-schedule/page.tsx": "38a7ca71b748b61e1a8e65090de6170e78f9e8de",
    "apps/web/app/workspace/[schoolId]/my-classes/conference-schedule/retained-guard.tsx": "e989fb30d24af2fdf42326a1a608acdee9cb96ee",
    "apps/web/app/workspace/[schoolId]/my-classes/page.tsx": "abe7bad6b228f95f8d5fc5881aeeed8b7623a22d",
    "apps/web/app/workspace/[schoolId]/my-facility-maintenance/actions.ts": "b2e034abbd2d55e09d98b80aaa7505469984fc03",
    "apps/web/app/workspace/[schoolId]/my-facility-maintenance/forms.tsx": "494919a96c5d80910307a218cb147655d7a852bd",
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
    "apps/web/e2e/institution-profile-observation-fixture.mjs": "7043d622f16b5198987a7e2d296915516348a3f5",
    "apps/web/e2e/institution-profile-observation.spec.ts": "7bd878c6f150086c84a7c73bef106df3a01d1426",
    "apps/web/e2e/member-library-loans.spec.ts": "dc6ef5e88b06c710e3121866e25efb915e08ad0f",
    "apps/web/e2e/my-facility-maintenance-fixture.mjs": "2a9c5dd360578993872becadce139c09cb3fa5c3",
    "apps/web/e2e/my-facility-maintenance.spec.ts": "ca254218976490a305179b52bebed63c83ec2b4d",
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
    "apps/web/lib/contracts.ts": "503a9c5c97ef731759c2b9fa9205f9d3caa73513",
    "apps/web/lib/custom-page-private-wire.ts": "1cc254dc640746f27b68f55669e69caf24ecc50a",
    "apps/web/lib/guardian-api.ts": "a408980af6f5b0e86262cb40618a81d346bbb242",
    "apps/web/lib/guardian-contracts.ts": "aad37432aa70e6b3b8c0e9ee97b03e93a80e0fcd",
    "apps/web/lib/institution-profile-api.ts": "39e7f3470241c32e315740097df8aeb2ad2032f6",
    "apps/web/lib/institution-profile-contracts.ts": "a41bd2049579aabbf003f3a46a69dd095d1ca317",
    "apps/web/lib/member-library-api.ts": "07dcd87cc6d8880a95ac543340ef2a088deca4a9",
    "apps/web/lib/member-library-contracts.ts": "2505e9852f557bef767bb9ef3f4886eecb7a81f8",
    "apps/web/lib/member-library-loan-api.ts": "b881d4571feefc4742d5f27d98f9eececa37d335",
    "apps/web/lib/member-library-loan-contracts.ts": "3a167af075eb9151c52f404f2f3446de66c57e54",
    "apps/web/lib/member-own-loan-exact.ts": "1ecfca456ee54b2d3c0567442763234e26c590cc",
    "apps/web/lib/my-facility-maintenance-contracts.ts": "bc18a1e9a374f7efc4804b25619158607074e676",
    "apps/web/lib/my-facility-maintenance-observation.ts": "1221c25fb9538ba9d5f52c2951e6b8261eb61cff",
    "apps/web/lib/my-facility-maintenance-ticket.ts": "0c41a1e5a6b6da118a874395cc3b1347a77d3169",
    "apps/web/lib/my-facility-status-followup.ts": "4fc6f7044951b2943b5e3800d2eb0687dbe20dc9",
    "apps/web/lib/my-staff-leave-api.ts": "327a922b988853b4f84a15716e4d001010711bec",
    "apps/web/lib/my-staff-leave-contracts.ts": "e0d824fd69d4f012cb58e0f749c9b3c70f2f23fc",
    "apps/web/lib/my-staff-leave-ticket.ts": "9ff305accedc0c4c2d7c0f4146dbb3970a4fca58",
    "apps/web/lib/operational-follow-ups-api.ts": "a3678c7c462e377cf061600cd6ea061ca044ea24",
    "apps/web/lib/operational-follow-ups-read.ts": "82979609a3b9ae4b7921ac3f3ee495e8bfbfb967",
    "apps/web/lib/own-assigned-conference-api.ts": "8f4a5e903f3b6b379d6419b944bea00922222d57",
    "apps/web/lib/own-assigned-conference-contracts.ts": "ca884980ff42f95e1f86675bff2c6266eb56717d",
    "apps/web/lib/school-setup-review-api.ts": "55b8d007f067970e3ffc3e3d6fd065a0a916ebc0",
    "apps/web/lib/staff-helpdesk-api.ts": "56ead5334d83af621b7d79f3b56f33bfaa278972",
    "apps/web/lib/staff-helpdesk-contracts.ts": "2d4ced185d0fba5484cbd43adfb6ffb8a7a9987e",
    "apps/web/lib/staff-helpdesk-message-review.ts": "2916abcc07065e6aaadf66537e0450e0b0668cc9",
    "apps/web/lib/staff-helpdesk-messages-api.ts": "303cd76d3ea53c8034ec76062941e7d4f0f1ea6c",
    "apps/web/lib/staff-helpdesk-messages-contracts.ts": "a6911cfd6a238fdd0c8d5894d498ce2a69b53f72",
    "apps/web/lib/student-homework-api.ts": "6a832e021cc828652eaac9630480b17ee23d0df5",
    "apps/web/next.config.ts": "86dbc45bfa1c3c73687163ee5687303880ddd437",
    "apps/web/package-lock.json": "51535a3376f4187ed718784512eb5eb2185b8383",
    "apps/web/package.json": "9eb017b3b13672246e1de00edd82debee86a65c5",
    "apps/web/playwright.config.ts": "c37df3b7421a1265802e8152a4365217ca93ff1d",
    "apps/web/playwright.guardian-transport-delivery.config.ts": "727b6bbac0865ecc7a625c97006663b06442a328",
    "apps/web/test/attendance-policy-degrade.test.ts": "b62c7bfe095aca822e6d55227c30aebdfa9e6344",
    "apps/web/test/campus-creation-observation.test.ts": "822860ba354135642fb24bc590e4ec5fae2a6a12",
    "apps/web/test/class-participation.test.ts": "c95cec9c9c489333d011f2594c2786c52cedee71",
    "apps/web/test/institution-profile.test.ts": "456e26160a2e7230f1f7f1a2944ae68c593ef6e7",
    "apps/web/test/linked-library-loan-point.test.ts": "e69f5517e1609d7b0ae120bfa772fcc32f89a0d2",
    "apps/web/test/my-facility-maintenance-observation.test.ts": "dfb2c5871d920e85b04b5b5822a8e4507f21762a",
    "apps/web/test/my-staff-leave-known-reference.test.ts": "0a0abcd4ac7ca17e260df3be9e22eb3e416cb6a9",
    "apps/web/test/operational-follow-up-return.test.ts": "1ed6e312d589a5e7cd73d6451ba4a44e21777a73",
    "apps/web/test/operational-follow-ups-read.test.ts": "fc31372e3e11f8cd6495d6cfff3cb6035c4a1d69",
    "apps/web/test/own-assigned-conference.test.ts": "133afe0f52471fd0f43501bbb1ad733eed62f93d",
    "apps/web/test/school-setup-review.test.ts": "5fb0cde183de221c2fbfd036efcc3a20256be428",
    "apps/web/test/staff-helpdesk-messages.test.ts": "22476c16db232523a8dc69357267201f9077eb43",
    "apps/web/test/staff-helpdesk-notes-recheck.test.ts": "c70dc27e75faae503e09d2970f7bb366824cb120",
    "contracts/openapi/campus-directory.yaml": "418e528c636ac7c4fb796db9733927a66d30fb10",
    "contracts/openapi/class-activity-participation.yaml": "d6e28ff8ebf4bcac07ea639effdc9db36f3efea6",
    "contracts/openapi/facility-maintenance.yaml": "f658898e366ae69eb245a1607cc488ca6da1ea35",
    "contracts/openapi/helpdesk-messages.yaml": "390b35c3de247108a3248a458054ba5959ebc22e",
    "contracts/openapi/institution-profile.yaml": "5adef2cdfe2d9204aa543e4d06a9150bb1b78ce0",
    "contracts/openapi/school-directory.yaml": "f69d49950fc86dbaa0d8180f78ab94d5ee3a93f9",
    "contracts/openapi/staff-followups.yaml": "778fd5ae9559e36022cbccd32099e8ca7f4c2ffc",
    "contracts/openapi/staff-leave.yaml": "7697a7d7c2447b4649993736e09edf449bb95e68",
    "scripts/qa/admissions_setup_fixture_candidate.py": "a6fe480065b9e046aae0962de08fa7dfb1dd9ea4",
    "scripts/qa/campus_creation_observation_fixture_candidate.py": "a339af4ceb62665d11b46ec749c8736abe0fe006",
    "scripts/qa/candidate_validation.py": "36e08ac3a9d855a7e5b12e07b7c5ee4447d6eb30",
    "scripts/qa/class_participation_fixture_candidate.py": "779182cc7f817dd51677800cab7ea4bdf1968a7b",
    "scripts/qa/class_participation_record_fixture_candidate.py": "02aef3003c973f184152333ae166a9036af6b7c4",
    "scripts/qa/facility_maintenance_observation_fixture_candidate.py": "a5c3374823ba0baf170158fa4571a940a3e11ad5",
    "scripts/qa/institution_profile_observation_fixture_candidate.py": "a24bd91109b7cd7a3a96a2d1947dc3687530ccf8",
    "scripts/qa/linked_child_library_point_candidate.py": "33300909dba45638b4c0884a271a0e3dde83aa84",
    "scripts/qa/operational_follow_ups_no_store_fixture_candidate.py": "0c28cab81b14c5f65c4169838d6d63c03d65f64b",
    "scripts/qa/own_conference_schedule_fixture_candidate.py": "5452439c6eb23f2971beb0e9a6487734d84b2def",
    "scripts/qa/staff_leave_observation_fixture_candidate.py": "31b600b952bcca2e85035c416916186eb764a38c",
    "scripts/qa/test_admissions_setup_fixture_candidate.py": "198bcf9ec9f99403ce2a34a314e4ed6c38e6514e",
    "scripts/qa/test_campus_creation_observation_fixture_candidate.py": "05a9ae5a250dcef4d742f5f22d4fb397a8d59f00",
    "scripts/qa/test_candidate_validation.py": "355179661bef556c6dee57cf521d11d1b6cb1237",
    "scripts/qa/test_class_participation_fixture_candidate.py": "c41a36f084eee78e322f6f2765190a8b488e50e5",
    "scripts/qa/test_class_participation_record_fixture_candidate.py": "1c9fd60b4356dcdfd0cc3568771f8ad64916b1b7",
    "scripts/qa/test_facility_maintenance_observation_fixture_candidate.py": "ba4ca0c2fe82889c64e8b7db9ec5095aaf56b6e3",
    "scripts/qa/test_institution_profile_observation_fixture_candidate.py": "d1d32d8cf155d2e98f2237af4208b0b2b99f6bda",
    "scripts/qa/test_linked_child_library_point_candidate.py": "89672bae9b60d36f009c7c8404529284bbd98b5d",
    "scripts/qa/test_operational_follow_ups_no_store_fixture_candidate.py": "6f866d4917cd53f6e2745c1be3f0d761cab0cf3d",
    "scripts/qa/test_own_conference_schedule_fixture_candidate.py": "eb345d6bb2b5f31e632f9eeca6ef5a80f76054b2",
    "scripts/qa/test_staff_leave_observation_fixture_candidate.py": "6a7d85261bc2b919b7c7a0005c40ceccc6c34804",
}
ACTUAL = "9078706dd9cc2c9914c18f6d86c9a38c2756b331"
ACTUAL_TREE = "9f16b8838fb2c47c6a56f50ca8bed2de7a10e792"
CONTROL_PATHS = {".github/workflows/staff-helpdesk-note-observation-fixture-candidate.yml", "scripts/qa/staff_helpdesk_note_observation_fixture_candidate.py", "scripts/qa/test_staff_helpdesk_note_observation_fixture_candidate.py"}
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
    need(type(value["paths"]) is list and value["paths"] == sorted(PINS), "not exact staff helpdesk note observation fixture paths")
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


# Exact combined central fixture and existing browser spec literal replacements.
# Prove forward and inverse bytes, independently of caller-selected SHA.
LITERAL = {
    "apps/web/e2e/fixture.mjs": (
        ("  }\n  const staffHelpdeskMessageAPI=path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/helpdesk\\/queue\\/([0-9a-f-]+)\\/messages$/);\n  if(staffHelpdeskMessageAPI&&fixtureStaffMessageScopes.includes(staffHelpdeskMessageAPI[1])){".encode("utf-8"), "  }\n  const staffHelpdeskMessageAPI=path.pathname.match(/^\\/api\\/v1\\/schools\\/([0-9a-f-]+)\\/helpdesk\\/queue\\/([0-9a-f-]+)\\/messages(?:\\/operations\\/([0-9a-f-]+))?$/);\n  if(staffHelpdeskMessageAPI&&fixtureStaffMessageScopes.includes(staffHelpdeskMessageAPI[1])){".encode("utf-8")),
        ("  if(staffHelpdeskMessageAPI&&fixtureStaffMessageScopes.includes(staffHelpdeskMessageAPI[1])){\n    const [,tenant,ticket]=staffHelpdeskMessageAPI,method=request.method;\n    fixtureStaffMessageEvents.push({tenant,ticket,method});\n    if(tenant===fixtureHelpdeskManage)return json(403,{});".encode("utf-8"), "  if(staffHelpdeskMessageAPI&&fixtureStaffMessageScopes.includes(staffHelpdeskMessageAPI[1])){\n    const [,tenant,ticket,operation]=staffHelpdeskMessageAPI,method=request.method;\n    fixtureStaffMessageEvents.push({tenant,ticket,method,...(operation?{operationId:operation,observation:true}:{})});\n    if(tenant===fixtureHelpdeskManage)return json(403,{});".encode("utf-8")),
        ("    response.setHeader('Cache-Control','no-store');\n    if(method==='GET'){".encode("utf-8"), "    response.setHeader('Cache-Control','no-store');\n    if(operation){\n      if(method!=='GET'||path.search)return json(400,{});\n      if(tenant!==fixtureHelpdeskFull||!parent.assignedToMe||parent.state!=='IN_PROGRESS')return json(403,{});\n      const prior=fixtureStaffMessageOps.get(tenant+':'+ticket+':'+operation);\n      return prior?json(200,{schoolId:tenant,ticketId:ticket,operationId:operation,messageId:prior.id,sequence:prior.sequence,body:prior.body}):json(404,{});\n    }\n    if(method==='GET'){".encode("utf-8")),
    ),
    "apps/web/e2e/staff-helpdesk-messages.spec.ts": (
        ("  await review.getByRole('checkbox').check();\n  return review;\n}\ntest('lost response requires explicit retry of same note; no replays after ticket closure',async({page,request})=>{\n  await signIn(page);\n  await request.post(stats,{data:{mode:'lost'}});\n  await page.goto(notes(full));\n  const body='Fictional reviewed follow-up.';\n  const review=await prepare(page,body);\n  await review.getByRole('button',{name:'Post reviewed note'}).click();\n  await expect(review.getByRole('alert')).toContainText('Retry this exact note once');\n  const retry=review.getByRole('button',{name:'Retry this exact note'});\n  await expect(retry).toBeDisabled();\n  const writes=async(id:string)=>(await(await request.get(stats)).json()).filter(({ticket,method}:{ticket:string;method:string})=>ticket===id&&method==='POST');\n  expect(await writes(ticket)).toHaveLength(1);\n  await review.getByRole('checkbox').check();\n  await retry.click();\n  await expect(review.getByRole('status')).toContainText('No external message');\n  const posts=await writes(ticket);\n  expect(posts).toHaveLength(2);\n  expect(posts[1].operationId).toBe(posts[0].operationId);\n  expect(posts.map(({body}:{body:string})=>body)).toEqual([body,body]);\n  await page.getByRole('link',{name:'Next page',exact:true}).click();\n  await expect(page.getByText(body,{exact:true})).toHaveCount(1);\n\n  await request.post(stats,{data:{mode:'closed'}});\n  await page.goto(notes(full,closed));\n  const final=await prepare(page,'Fictional note during closure.');\n  await final.getByRole('button',{name:'Post reviewed note'}).click();\n  const retryClosed=final.getByRole('button',{name:'Retry this exact note'});\n  await expect(retryClosed).toBeDisabled();\n  await final.getByRole('checkbox').check();\n  await retryClosed.click();\n  await expect(final.getByRole('alert')).toContainText('check whether your note is there');\n  await expect(final.getByRole('button',{name:'Retry this exact note'})).toHaveCount(0);\n  expect(await writes(closed)).toHaveLength(1);\n  await final.getByRole('link',{name:'Reload exact ticket history'}).click();\n  await expect(page.getByText('Ticket status: Resolved',{exact:false})).toBeVisible();".encode("utf-8"), "  await review.getByRole('checkbox').check();\n  return review;\n}\ntest('lost response requires exact read-only note observation; no replay or observation after closure',async({page,request})=>{\n  await signIn(page);\n  await request.post(stats,{data:{mode:'lost'}});\n  await page.goto(notes(full));\n  const body='Fictional reviewed follow-up.';\n  const review=await prepare(page,body);\n  await review.getByRole('button',{name:'Post reviewed note'}).click();\n  await expect(review.getByRole('alert')).toContainText('Check this exact recorded note only');\n  await expect(review.getByRole('button',{name:'Post reviewed note'})).toHaveCount(0);\n  await expect(review.getByText(body,{exact:true})).toHaveCount(0);\n  const retry=review.getByRole('button',{name:'Check recorded note'});\n  await expect(retry).toBeDisabled();\n  const writes=async(id:string)=>(await(await request.get(stats)).json()).filter(({ticket,method}:{ticket:string;method:string})=>ticket===id&&method==='POST');\n  expect(await writes(ticket)).toHaveLength(1);\n  const historyReads=(await(await request.get(stats)).json()).filter((row:{method:string;observation?:boolean})=>row.method==='GET'&&!row.observation).length;\n  await review.getByRole('checkbox').check();\n  await retry.click();\n  await expect(review.getByRole('status')).toContainText('A matching recorded note was observed');\n  await expect(review.getByRole('button',{name:'Check recorded note'})).toHaveCount(0);\n  const posts=await writes(ticket);\n  expect(posts).toHaveLength(1);\n  expect(posts.map(({body}:{body:string})=>body)).toEqual([body]);\n  const checks=(await(await request.get(stats)).json()).filter((row:{observation?:boolean})=>row.observation);\n  expect(checks).toEqual([{tenant:full,ticket,method:'GET',operationId:posts[0].operationId,observation:true}]);\n  expect((await(await request.get(stats)).json()).filter((row:{method:string;observation?:boolean})=>row.method==='GET'&&!row.observation)).toHaveLength(historyReads);\n  await page.getByRole('link',{name:'Next page',exact:true}).click();\n  await expect(page.getByText(body,{exact:true})).toHaveCount(1);\n\n  await request.post(stats,{data:{mode:'closed'}});\n  await page.goto(notes(full,closed));\n  const final=await prepare(page,'Fictional note during closure.');\n  await final.getByRole('button',{name:'Post reviewed note'}).click();\n  const retryClosed=final.getByRole('button',{name:'Check recorded note'});\n  await expect(retryClosed).toBeDisabled();\n  await final.getByRole('checkbox').check();\n  await retryClosed.click();\n  await expect(final.getByRole('alert')).toContainText('This does not establish absence');\n  await expect(final.getByRole('button',{name:'Check recorded note'})).toHaveCount(0);\n  expect((await(await request.get(stats)).json()).filter((row:{observation?:boolean;ticket:string})=>row.observation&&row.ticket===closed)).toHaveLength(0);\n  expect(await writes(closed)).toHaveLength(1);\n  await final.getByRole('link',{name:'Reload exact ticket history'}).click();\n  await expect(page.getByText('Ticket status: Resolved',{exact:false})).toBeVisible();".encode("utf-8")),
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
    # Exact before and after blobs for four modified and two added reviewed paths. This is not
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
            print("Verified exact reviewed staff helpdesk note observation fixture modifications and wiring; no candidate code executed.")
    except (ValueError, UnicodeError, OSError, RecursionError):
        # No raw manifest, repository config, event metadata or file contents.
        print("Staff helpdesk note observation fixture candidate verification refused.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
