// TEST ONLY: ephemeral synthetic OIDC and school-API fixtures. Never deploy this process.
import { createAssetRegisterFixture } from './asset-register-fixture.mjs';
import { createFacilitiesFixture } from './facility-fixture.mjs';
import { createMemberLibraryReservationsFixture } from './member-library-reservations-fixture.mjs';
import { createMyFacilityMaintenanceFixture } from './my-facility-maintenance-fixture.mjs';
import { createMemberEventRegistrationFixture } from './member-event-registration-fixture.mjs';
import { createMyStaffSurveyFixture } from './my-staff-survey-fixture.mjs';
import { createMemberRecognitionFixture } from './member-recognition-fixture.mjs';
import { createMemberCanteenFixture } from './member-canteen-fixture.mjs';
import { createTimetablePrintFixture } from './timetable-print-fixture.mjs';
import { createOwnTimetableCoverFixture } from './my-timetable-cover-fixture.mjs';
import { createPublicSchoolHomepageFixture } from './public-school-homepage-fixture.mjs';
import { createReviewedAttendanceFixture } from './reviewed-attendance-fixture.mjs';
import { createOperationalChecklistDayFixture } from './operational-checklist-day-fixture.mjs';
import { createOperationalChecklistHistoryFixture } from './operational-checklist-history-fixture.mjs';
import { createOwnStaffTimeFixture } from './my-staff-time-fixture.mjs';
import { createGraduationFixture } from './graduation-fixture.mjs';
import { createDatedLessonPlanFixture } from './dated-lesson-plan-fixture.mjs';
import { createClassAgendaFixture } from './class-agenda-fixture.mjs';
import { createPlacementProvenanceFixture } from './placement-provenance-fixture.mjs';
import { createWorkspaceQuickLinksFixture } from './workspace-quick-links-fixture.mjs';
import { createHelpdeskOrphanRecoveryFixture } from './helpdesk-orphan-recovery-fixture.mjs';
import { createOperationalFollowUpsFixture } from './operational-follow-ups-fixture.mjs';
import { createReportCardSourceReviewFixture } from './report-card-source-review-fixture.mjs';
import { createFamilyReportAvailabilityFixture } from './family-report-availability-fixture.mjs';
import { createApplicantCancellationFixture } from './applicant-cancellation-fixture.mjs';
import { createApplicantVerifiedStatusBookmarkFixture } from './applicant-verified-status-bookmark-fixture.mjs';
import { createApplicantSubmissionFocusFixture } from './applicant-submission-focus-fixture.mjs';
import { createStaffAdmissionDecisionFixture } from './staff-admission-decision-fixture.mjs';
import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import { createHostelAttendanceFixture } from './hostel-attendance-fixture.mjs';
import { createStockAlertsFixture } from './stock-alerts-fixture.mjs';
import { createStockCodeLookupFixture } from './stock-code-lookup-fixture.mjs';
import { createStaffLibraryReservationsFixture } from './staff-library-reservations-fixture.mjs';
import { createStaffLibraryInventorySummaryFixture } from './staff-library-inventory-summary-fixture.mjs';
import { createOwnRegularTimetableFixture } from './own-regular-timetable-fixture.mjs';
import { createLearnerDayTimetableFixture } from './learner-day-timetable-fixture.mjs';
import { createStaffMaintenanceFixture } from './staff-maintenance-fixture.mjs';
import { createStaffEventCapacityFixture } from './staff-event-capacity-fixture.mjs';
import { createStaffSurveyAdminFixture } from './staff-survey-admin-fixture.mjs';
import { createStaffRecognitionFixture } from './staff-recognition-fixture.mjs';
import { createStaffCanteenFixture } from './staff-canteen-fixture.mjs';
import { createStaffCanteenArchiveFixture } from './staff-canteen-archive-fixture.mjs';
import { createStaffSubstitutionFixture } from './staff-substitution-fixture.mjs';
import { createAcademicRolloverFixture } from './academic-rollover-fixture.mjs';
import { createHomepageCmsFixture } from './homepage-cms-fixture.mjs';
import { createAcademicProgramsPublicationFixture } from './academic-programs-publication-fixture.mjs';
import { createAcademicProgramsDraftFixture } from './academic-programs-draft-fixture.mjs';
import { createChecklistAdminFixture } from './operational-checklist-admin-fixture.mjs';
import { createCurriculumObjectiveFixture } from './curriculum-objective-fixture.mjs';
import { createInvoiceIntegrityFixture } from './invoice-integrity-fixture.mjs';
import { createStaffTerminologyFixture } from './staff-terminology-fixture.mjs';
import { createSubjectGroupFixture } from './subject-group-fixture.mjs';
import { createOwnCoursePublishedExamsFixture } from './own-course-published-exams-fixture.mjs';
import { createTransportSupervisorRevokeFixture } from './transport-supervisor-revoke-fixture.mjs';
import { createCampusDirectoryFixture } from './campus-directory-fixture.mjs';
import { createCampusCreationObservationFixture } from './campus-creation-observation-fixture.mjs';
import { SignJWT, exportJWK, generateKeyPair } from 'jose';
import { createAdmissionPlacementFixture } from './admission-placement-fixture.mjs';
import { createTransportRouteServiceDayFixture } from './transport-route-service-day-fixture.mjs';
import { createStudentRecordSampleFixture } from './student-record-sample-fixture.mjs';
import { guardianSchoolSwitchFixture, guardianSwitchCookie, guardianSwitchHealth } from './guardian-school-switch-fixture.mjs';

import { createThreeSchoolWorkspacesFixture } from './three-school-workspaces-fixture.mjs';
import { createInstitutionProfileObservationFixture } from './institution-profile-observation-fixture.mjs';
import { createReviewedAdmissionFormDraftFixture } from './reviewed-admission-form-draft-fixture.mjs';

const profileWorkspaces = createThreeSchoolWorkspacesFixture();
const institutionProfileObservation = createInstitutionProfileObservationFixture();
const reviewedAdmissionFormDraftFixture = createReviewedAdmissionFormDraftFixture();
const guardianSchoolSwitch = guardianSchoolSwitchFixture();
const studentRecordSampleFixture = createStudentRecordSampleFixture();
const routeServiceDayFixture = createTransportRouteServiceDayFixture();
const guardianSwitchToken = 'synthetic-guardian-switch-' + crypto.randomUUID();
const publicSchoolHomepageFixture = createPublicSchoolHomepageFixture();
const reviewedAttendanceFixture = createReviewedAttendanceFixture();
const operationalChecklistDayFixture = createOperationalChecklistDayFixture();
const ownStaffTimeFixture = createOwnStaffTimeFixture();
const graduationFixture = createGraduationFixture();
const datedLessonPlanFixture = createDatedLessonPlanFixture();
import { createClassActivityFixture } from './class-activity-fixture.mjs';
import { createClassParticipationRecordFixture } from './class-participation-record-fixture.mjs';
const classActivityFixture = createClassActivityFixture();
import { createClassParticipationFixture } from './class-participation-fixture.mjs';
const classParticipationFixture = createClassParticipationFixture();
const classParticipationRecordFixture = createClassParticipationRecordFixture();
import { createAdmissionsSetupFixture } from './admissions-setup-fixture.mjs';
const admissionsSetupFixture = createAdmissionsSetupFixture();
import { createOwnConferenceScheduleFixture } from './own-conference-schedule-fixture.mjs';
const ownConferenceScheduleFixture = createOwnConferenceScheduleFixture();
const classAgendaFixture = createClassAgendaFixture();
const placementProvenanceFixture = createPlacementProvenanceFixture();
const workspaceQuickLinksFixture = createWorkspaceQuickLinksFixture();
const orphanHelpdeskRecoveryFixture = createHelpdeskOrphanRecoveryFixture();
const operationalFollowUpsFixture = createOperationalFollowUpsFixture();
const reportCardSourceReviewFixture = createReportCardSourceReviewFixture();
const familyReportAvailabilityFixture = createFamilyReportAvailabilityFixture();
const applicantCancellationFixture = createApplicantCancellationFixture();
const applicantVerifiedStatusBookmarkFixture = createApplicantVerifiedStatusBookmarkFixture();
const applicantSubmissionFocusFixture = createApplicantSubmissionFocusFixture();
const homeworkLifecycle = process.env.EDUVERSE_HOMEWORK_ACCEPTANCE === '1';
const staffCanteenArchive = homeworkLifecycle ? null : createStaffCanteenArchiveFixture();
const operationalChecklistHistoryFixture = homeworkLifecycle ? null : createOperationalChecklistHistoryFixture();
const admissionPlacementFixture = homeworkLifecycle ? null : createAdmissionPlacementFixture({
  familyToken: () => familyAccessToken, reportPdf: exampleReportPdf,
});
const port = homeworkLifecycle ? 8347 : 8024;
const issuer = 'http://127.0.0.1:' + port;
const origin = 'http://127.0.0.1:' + (homeworkLifecycle ? 3347 : 3024);
const callback = origin + '/auth/callback';
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const foreign = '18fb5383-c059-4782-b33f-052a73d8f850';
const fixtureHostelManager='4dfa1980-5863-4bca-b40c-62832161f23d';
const fixtureHostelReader='dc05d238-eaee-4e5f-879e-2d75619432fe';
const fixtureHostelWriter='912bfd04-dde5-4f68-8b69-3af11367d405';
const fixtureHostelDisabled='ec6d27bc-4401-4b08-8633-dd044140da63';
const hostelGranted=new Map([
  [fixtureHostelManager,{canRead:true,canManage:true}],
  [fixtureHostelReader,{canRead:true,canManage:false}],
  [fixtureHostelWriter,{canRead:false,canManage:true}],
]);
const hostelBuildings='98860f5e-978f-4196-8f8f-6fb4826ecbbe';
const hostelInactiveBuilding='c089d38f-caf6-4480-ac74-d78afff60a1a';
const hostelRoom='7ba31d41-22c5-42a7-8806-629b53fe7beb';
const hostelBed='ba932ea2-df27-4291-945e-02d5d8621672';
const fixtureHostelCalls=[];
const hostelRecords=new Map();
const hostelRow=(id,code,active=true)=>({id,code,active,revision:0});
for(const tenant of [fixtureHostelManager,fixtureHostelReader]){
  hostelRecords.set(tenant,[
    {...hostelRow(hostelBuildings,'FIX-A'),label:'Fictional North Hostel'},
    {...hostelRow(hostelInactiveBuilding,'FIX-Z',false),label:'Fictional closed wing'},
    {...hostelRow(hostelRoom,'ROOM-01'),buildingId:hostelBuildings,label:'Fictional East Room',floorLabel:'Floor 1',capacity:2},
    {...hostelRow(hostelBed,'BED-01'),buildingId:hostelBuildings,roomId:hostelRoom},
    ...Array.from({length:26},(_,i)=>({...hostelRow('fd000000-7195-4c2c-8934-'+String(i).padStart(12,'0'),'PAGE-'+i),label:'Fictional annex '+i})),
  ]);
}
hostelRecords.set(fixtureHostelWriter,[]);
const fixtureHostelAllocationSchool='ae0730f0-d138-4c0e-aa3d-f95aa35c7891';
const fixtureHostelAllocationNoStudent='f6a44840-d619-4faf-a3d7-81c9b8601736';
const fixtureHostelAllocationReadOnly='f326a11c-a8ae-49bf-ae39-ef197e1c846a';
const fixtureHostelAllocationDisabled='56de762d-5804-4bc0-a790-1edc318a8d7b';
const fixtureHostelAllocationTenants=[fixtureHostelAllocationSchool,fixtureHostelAllocationNoStudent,fixtureHostelAllocationReadOnly,fixtureHostelAllocationDisabled];
const fixtureHostelEligible='bb94445d-9ef6-41db-9f94-d06856669ae6';
const fixtureHostelIneligible='bed09640-5637-4b95-aeea-cf9c3a0dcc7f';
const fixtureHostelOther='d4462995-1d82-456d-94de-825f69d1444e';
const fixtureHostelAllocationStudents=[
  [fixtureHostelEligible,'BOARD-001','Fictional Boarding Learner'],
  [fixtureHostelIneligible,'BOARD-002','Fictional Unplaced Learner'],
  [fixtureHostelOther,'BOARD-003','Fictional Different Learner'],
].map(([id,studentNumber,displayName])=>({id,studentNumber,displayName,revision:0}));
const fixtureHostelBeds=Array.from({length:23},(_,i)=>({
  buildingId:'ebcc1599-fb1a-4338-a6ba-3c79d626a190',roomId:'017f565d-af19-47ab-b8dd-f234bbdfe093',
  bedId:'ab090000-fc9d-4528-8ec0-'+String(i+1).padStart(12,'0'),buildingLabel:'Fictional Elm Hall',
  roomLabel:'Fictional Room 1',bedCode:'B-'+String(i+1).padStart(2,'0'),
}));
const fixtureHostelAllocationEvents=[];
const fixtureHostelAllocationRows=new Map();
let fixtureHostelBecameUnavailable=false;
let fixtureHostelTransferUnconfirmed=false;
const fixtureHostelTransferSource='988e7bb4-4fe8-4be3-b304-cad7a4451332';
const fixtureHostelTransferDestination={
  ...fixtureHostelBeds[0],roomId:'7ae4b8d1-0e41-499c-8be2-11524138942d',
  bedId:'aa090000-fc9d-4528-8ec0-000000000001',roomLabel:'Fictional Room 2',bedCode:'B-24',
};
const fixtureConferenceStaffSchool='60507e0a-4c78-41d2-8388-d5d2df220ef4';
const fixtureConferenceManagerSchool='fbc68755-977f-4bfc-bd60-3b546d84e18d';
const fixtureConferenceOffSchool='00f4d742-935a-4cd5-8ce1-95e86a0ad05d';
const fixtureConferenceYear='1e907289-e962-4aba-b29b-cbf1917ddf32';
const fixtureConferenceClass='6636a7d5-e532-46ec-9253-bcdfb37641ab';
const fixtureConferenceSibling='74a09ca3-c0d1-4766-a6ae-7700508147f6';
const fixtureConferenceStaffTenants=[fixtureConferenceStaffSchool,fixtureConferenceManagerSchool,fixtureConferenceOffSchool];
const fixtureConferenceYearData={id:fixtureConferenceYear,label:'Fictional school year',startsOn:'2020-01-01',endsOn:'2099-12-31'};
const fixtureConferenceClasses=[
  {id:fixtureConferenceClass,yearId:fixtureConferenceYear,label:'Fictional Maple Class',section:'A'},
  {id:fixtureConferenceSibling,yearId:fixtureConferenceYear,label:'Fictional Sibling Class',section:'B'},
];
const fixtureConferenceReserved='021aaa19-eb4d-4e5d-83c4-82219ae4f17b';
const fixtureConferenceChanges=[];
const fixtureConferenceRows=new Map();
const fixtureConferenceSeed=(reserved,zone='Asia/Kolkata')=>{
  const now=Math.floor(Date.now()/60_000)*60_000;
  return {id:fixtureConferenceReserved,label:'Synthetic reserved slot',facilitatorLabel:'Fictional Facilitator',timezone:zone,
    startsAt:new Date(now+86_400_000).toISOString(),endsAt:new Date(now+88_200_000).toISOString(),state:'OPEN',revision:2,reserved};
};
for(const tenant of fixtureConferenceStaffTenants.slice(0,2)){
  fixtureConferenceRows.set(tenant,new Map([[fixtureConferenceReserved,fixtureConferenceSeed(true,'America/New_York')]]));
}
const fixtureOperationsFull='45d73f45-42dc-4344-98c8-2d0a084c90df';
const fixtureOperationsLimited='d4f9f256-af12-4d9d-9d29-2b7b83544f91';
const fixtureOperationsEmpty='a212503c-c7e1-405f-ae3b-551a434d1294';
const fixtureOperationsDisabled='f07d74e1-489b-4fdb-bcb5-3851db6cae63';
const fixtureOperationsDenied='3a24c6d8-32dc-42d0-b18b-d85e23aa367e';
const fixtureOperationsTenants=[fixtureOperationsFull,fixtureOperationsLimited,fixtureOperationsEmpty,fixtureOperationsDisabled,fixtureOperationsDenied];
const fixtureOperationsToday='2026-11-28',fixtureOperationsEarliest='2026-10-29';
const fixtureOperationsCalls=[];
const fixtureQuizDualSchool='7945061a-1c24-4e9d-b2fb-8e623f738bdd';
const fixtureQuizOnlySchool='abeb036a-431a-4f7b-a2e3-ea83c44110a8';
const fixtureQuizOffSchool='944658aa-83eb-44df-aa50-781e07d3876a';
const fixtureQuizNoGrantSchool='73788afb-cbc8-4e30-9a26-6a771e626888';
const fixtureQuizSchools=[fixtureQuizDualSchool,fixtureQuizOnlySchool,fixtureQuizOffSchool,fixtureQuizNoGrantSchool];
const fixtureQuizYear='22ae9cbb-1cee-4ef1-9240-0f758cf19753';
const fixtureQuizClass='0bb3d1a8-e11d-4eb1-803d-4139f9945562';
const fixtureQuizCourse='ca72df99-0bfb-47b9-8884-59f3de37bb50';
const fixtureQuizArchived='ac62bf9b-c44f-4515-8e5c-22573c673c10';
const fixtureQuizContext={courseTitle:'Fictional course science',courseState:'PUBLISHED',classLabel:'Fictional Quiz Class',section:'A',yearLabel:'Synthetic school year'};
const fixtureQuizPapers=new Map(fixtureQuizSchools.slice(0,2).map(id=>[id,new Map()]));
const fixtureQuizEvents=[];
const fixtureCertificateStaffTokens={
  drafter:'synthetic-certificate-drafter-access',reviewer:'synthetic-certificate-reviewer-access',publisher:'synthetic-certificate-publisher-access',
};
const fixtureCertificateSchool='2f35157e-15f9-41fb-8bea-e7091c7f707d';
const fixtureCertificateOff='67cd4bd1-8ce6-4fa6-9672-a7f812a8102c';
const fixtureCertificateLearner='91748b40-e8ce-4c41-974b-bfcc798272f2';
const fixtureCertificateOther='2a867359-b53a-4750-b1e4-729c845d8659';
const fixtureCertificateYear='3aff544b-896f-4d2a-965c-330428282589';
const fixtureCertificateDay='2026-11-27';
const fixtureCertificateSchoolLabel='Fictional Certificate School';
const fixtureCertificateProfiles=[
  {id:fixtureCertificateLearner,studentNumber:'CERT-01',displayName:'Fictional Certificate Learner',revision:0},
  {id:fixtureCertificateOther,studentNumber:'CERT-02',displayName:'Fictional Unplaced Learner',revision:0},
];
const fixtureCertificateRows=new Map(),fixtureCertificateEvents=[];
const fixtureHelpdeskFull='0dc243d2-27a9-465a-92c9-1e93b127c3c8';
const fixtureHelpdeskRead='a6dd20cf-b777-4f06-a781-e2470467f49b';
const fixtureHelpdeskManage='5c84c89f-4d74-4f40-9efb-2c13898ce320';
const fixtureHelpdeskConfig='5857ef4c-f4bd-400b-a6d2-6c5c1b8bd821';
const fixtureHelpdeskOff='dd11d02f-9423-4e75-bdc8-a21b1a5c3a63';
const fixtureHelpdeskStaffSchools=[fixtureHelpdeskFull,fixtureHelpdeskRead,fixtureHelpdeskManage,fixtureHelpdeskConfig,fixtureHelpdeskOff];
const fixtureHelpdeskTicket='b4c7274b-5dea-4239-a878-d646570955dd';
const fixtureHelpdeskOther='dcc87656-d5fa-4f7d-873c-7c7d9022795d';
const fixtureHelpdeskLostResolution='f6775203-436b-4f06-9802-7636cffc99ee';
const fixtureHelpdeskLostClaim='11be65a6-5ab6-47e4-8896-a692cdaab12a';
const fixtureHelpdeskClaimCalls=[];
let fixtureHelpdeskClaimArmed=false;
const fixtureHelpdeskCategory='11286635-08ba-45f0-8b7f-3c69369ec6c1';
const fixtureHelpdeskRows=new Map(),fixtureHelpdeskCategories=new Map(),fixtureHelpdeskStaffCalls=[];
for(const id of fixtureHelpdeskStaffSchools){
  const seed={categoryId:fixtureHelpdeskCategory,categoryLabel:'Fictional helpdesk category',title:'Fictional synthetic ticket',
    body:'<b>Fixture ticket body remains literal.</b>',state:'OPEN',resolution:null,createdAt:'2026-11-27T09:00:00Z',closedAt:null,revision:0,assignedToMe:false};
  fixtureHelpdeskRows.set(id,new Map([
    [fixtureHelpdeskTicket,{...seed,id:fixtureHelpdeskTicket}],
    [fixtureHelpdeskOther,{...seed,id:fixtureHelpdeskOther,title:'Fictional already assigned ticket',state:'IN_PROGRESS',revision:1}],
  ]));
  if(id===fixtureHelpdeskFull)fixtureHelpdeskRows.get(id).set(fixtureHelpdeskLostResolution,
    {...seed,id:fixtureHelpdeskLostResolution,title:'Fictional resolution readback ticket',
      state:'IN_PROGRESS',assignedToMe:true,revision:4});
  fixtureHelpdeskCategories.set(id,new Map([[fixtureHelpdeskCategory,{id:fixtureHelpdeskCategory,code:'FIX-A',
    label:'Fictional Technical Support',enabled:true,revision:0}]]));
}
const fixtureHelpdeskPermissions=id=>[
  ...([fixtureHelpdeskFull,fixtureHelpdeskRead,fixtureHelpdeskOff].includes(id)?['helpdesk.queue.read']:[]),
  ...([fixtureHelpdeskFull,fixtureHelpdeskManage,fixtureHelpdeskOff].includes(id)?['helpdesk.queue.manage']:[]),
  ...([fixtureHelpdeskConfig,fixtureHelpdeskOff].includes(id)?['helpdesk.categories.manage']:[]),
];
const fixtureStaffMessageTicket='c31fec96-f7d4-4b52-9379-6d5a11e5ff2f';
const fixtureStaffMessageDecline='10877dc0-3c12-4a33-a963-ba09a8f2da19';
const fixtureStaffMessageScopes=[fixtureHelpdeskFull,fixtureHelpdeskRead,fixtureHelpdeskManage];
const fixtureStaffMessageEvents=[],fixtureStaffMessageNotes=new Map(),fixtureStaffMessageOps=new Map();
let fixtureStaffMessageMode='normal';
for(const tenant of fixtureStaffMessageScopes){
  const rows=fixtureHelpdeskRows.get(tenant),source=rows.get(fixtureHelpdeskTicket);
  for(const ticket of [fixtureStaffMessageTicket,fixtureStaffMessageDecline]){
    rows.set(ticket,{...source,id:ticket,title:'Fictional follow-up ticket',state:'IN_PROGRESS',assignedToMe:true,revision:1});
    fixtureStaffMessageNotes.set(tenant+':'+ticket,Array.from({length:22},(_,i)=>({
      id:'fb112800-4d68-49d3-8d2f-'+String(i+1).padStart(12,'0'),sequence:i+1,
      authorKind:i%2?'SUPPORT':'MEMBER',body:i===0?'<em>Fictional original note.</em>':'Fictional follow-up note '+(i+1),
      createdAt:'2026-11-27T10:00:00Z',
    })));
  }
}
const fixtureLeaveAdminReview='18cd7ce7-4723-4747-8f7c-b681729fd5a2';
const fixtureLeaveAdminConfig='f7af4d96-9e77-4068-b68b-b286b908c12a';
const fixtureLeaveAdminOwn='70843008-d942-47d6-8039-2401debdbc1b';
const fixtureLeaveAdminOff='abb61adf-9e30-4b21-84ed-d14cf80ae169';
const fixtureLeaveAdminSchools=[fixtureLeaveAdminReview,fixtureLeaveAdminConfig,fixtureLeaveAdminOwn,fixtureLeaveAdminOff];
const fixtureLeaveAdminFirst='812927f9-388b-4101-95f0-51f683d00e28';
const fixtureLeaveAdminSecond='ca0ccbef-1166-44eb-af9d-8f40e73c614d';
const fixtureLeaveAdminHidden='7302fbd8-67a8-4e96-907a-82adcb8a367b';
const fixtureLeaveAdminCategory='075b74bc-84bb-4ea0-b400-dc5da32ed802';
const fixtureLeaveAdminCalls=[];
const fixtureLeaveAdminCategories=new Map([[fixtureLeaveAdminCategory,{
  id:fixtureLeaveAdminCategory,code:'EXAMPLE',label:'Fictional leave category',enabled:true,revision:0,
}]]);
const fixtureLeaveAdminRequests=new Map([
  [fixtureLeaveAdminFirst,'Fictional First Staff'],[fixtureLeaveAdminSecond,'Fictional Second Staff'],
  [fixtureLeaveAdminHidden,'Fictional Own Record'],
].map(([id,staffLabel])=>[id,{id,staffLabel,categoryId:fixtureLeaveAdminCategory,categoryLabel:'Fictional leave category',
  startsOn:'2026-12-02',endsOn:'2026-12-06',state:'PENDING',revision:0}]));
const fixtureLeaveAdminPermissions=id=>id===fixtureLeaveAdminReview?['leave.review','leave.request']:
  id===fixtureLeaveAdminConfig?['leave.categories.manage']:id===fixtureLeaveAdminOwn?['leave.request']:['leave.review'];
const hostelAttendanceFixture=createHostelAttendanceFixture({
  manager:fixtureHostelManager,building:hostelBuildings,room:hostelRoom,
});
const stockAlertsFixture=createStockAlertsFixture();
const staffLibraryReservationsFixture=createStaffLibraryReservationsFixture();
const staffMaintenanceFixture=createStaffMaintenanceFixture();
const staffEventCapacityFixture=createStaffEventCapacityFixture();
const staffSurveyAdminFixture=createStaffSurveyAdminFixture();
const staffRecognitionFixture=createStaffRecognitionFixture();
const staffCanteenFixture=createStaffCanteenFixture();
const staffSubstitutionFixture=createStaffSubstitutionFixture();
const academicRolloverFixture=createAcademicRolloverFixture();
const homepageCmsFixture=createHomepageCmsFixture();
const academicProgramsPublicationFixture=createAcademicProgramsPublicationFixture();
const academicProgramsDraftFixture=createAcademicProgramsDraftFixture();
const checklistAdminFixture=createChecklistAdminFixture();
const curriculumObjectiveFixture=createCurriculumObjectiveFixture();
const invoiceIntegrityFixture=createInvoiceIntegrityFixture();
const staffTerminologyFixture=createStaffTerminologyFixture();
const subjectGroupFixture=createSubjectGroupFixture();
const campusDirectoryFixture=createCampusDirectoryFixture();
const campusCreationObservationFixture=createCampusCreationObservationFixture();
const originalOrchard = { slug: 'orchard', displayName: 'Orchard Learning School', brandColor: '#2B4C6B', timezone: 'Asia/Kolkata', locale: 'en-IN', publicEnabled: true, brandRevision: 0 };
let orchard = originalOrchard;
let brandingReceiptFixture;
const limited = '343b14d5-3481-46e7-9c0c-3b00ec53d29c';
const instructorSchool = '8554818c-eb0d-41af-8c34-e89ed704ac82';
const instructorYear = '2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const instructorClasses = [
  ['cc7179b4-2e10-4c28-ac76-543144c29a27', 'Write Class', true, true],
  ['a941b6f2-b08c-4f00-8cf7-ee0903108564', 'Read Class', true, false],
  ['4f04eac7-5885-4e4b-a641-077e632cd7be', 'Disabled Attendance Class', false, false],
].map(([classId, label, attendanceAvailable, canMarkAttendance]) => ({
  yearId: instructorYear, yearLabel: 'Fixture Year', startsOn: '2025-06-01', endsOn: '2026-12-31', classId,
  label, section: 'A', attendanceAvailable, canMarkAttendance,
}));
const instructorCalls = [];
const learningDisabledSchool = 'e348dc0f-d58f-4d73-9b43-d4631545e7ac';
const fixtureLearningSubject = '129cdbe0-5564-4bac-9d6c-6a22553901c1';
const fixtureReadCourse = '72b8b149-3073-454b-8a17-5de23691e56d';
const fixtureLearningMutations = [];
const fixtureLearningEdits = [];
const fixtureLearningRecords = new Map();
const fixtureLearningIncompletePublications = new Map();
const announcementWideSchool='e223dc50-d3c7-4e8c-bce4-845b8fe85922';
const announcementDisabledSchool='32daab0b-bc91-43d7-8f86-a34a64de5db3';
const seededStaffAnnouncement='c7621b86-5bbb-4cdd-b479-7b15b85937be';
const staffAnnouncementRecords=new Map();
const staffAnnouncementChanges=[];
const staffAnnouncementIncompleteReplies=new Map();
const staffDraftNavigationPage=Array.from({length:25},(_,i)=>({
  id:'00000000-0000-4000-8000-'+String(i+1).padStart(12,'0'),title:'Synthetic navigation notice '+(i+1),
  body:'Synthetic draft navigation record.',state:'DRAFT',revision:0,publishedAt:null,
}));
let staffDraftNavigationMode=null;
const homeworkReader = 'c39b7dea-600e-4094-93e4-1be402f6bba9';
const homeworkRead = 'academics.assignments.read';
const homeworkManage = 'academics.assignments.manage';
const submissionRead = 'academics.submissions.read';
const submissionGrade = 'academics.submissions.grade';
const staffReviewClass = '6f58fcb6-086d-4bb1-884a-f7f39e5f8f76';
const adminReviewHomeworkId = '02f14853-f32d-4eea-ad2a-5466a065bf07';
const readerReviewHomeworkId = '2b193867-ca82-4711-aaaf-68671af0d3e2';
const fixtureReviewStudent = '10814656-0bd8-4a7d-9b76-64a4c694ab78';
const reviewGrades = new Map();
const draftReadbackWork = 'c2af2936-e58e-4583-905b-aae9727564ea';
const draftReadbackAnswer = {
  workId: draftReadbackWork, studentId: fixtureReviewStudent, studentName: 'Synthetic Draft Readback Learner',
  answer: 'Synthetic answer for lost draft receipt.', revision: 1, submittedAt: '2026-11-27T08:15:00Z',
};
let homeworkDraftReadback = { mode: 'off', calls: [], writes: [], reply: null };
const reviewAnswers = [adminReviewHomeworkId, readerReviewHomeworkId].map((workId) => ({
  workId, studentId: fixtureReviewStudent, studentName: 'Fixture Review Learner', answer: '<strong>Fixture answer, shown as text.</strong>',
  revision: 1, submittedAt: '2026-11-27T08:15:00Z', unrelatedEmail: 'private-review-fixture@example.test',
}));
const homeworkTerm = { id: '09f89d00-680d-4c44-833c-731258061060', label: 'Homework Term', startsOn: '2025-07-01', endsOn: '2025-09-30' };
// Use an open term in the synthetic school year only for the dedicated acceptance scenario.
const lifecycleTerm = { ...homeworkTerm, startsOn: '2026-12-01', endsOn: '2026-12-31' };
const activeHomeworkTerm = homeworkLifecycle ? lifecycleTerm : homeworkTerm;
const homeworkSubject = { id: 'a1a3fed4-4ca2-4d02-a147-68e517d67f5a', code: 'MAT', label: 'Homework Mathematics' };
const homeworkRecords = ['Reader published work', 'Hidden reader-tenant draft'].map((title, index) => ({
  schoolId: homeworkReader, yearId: instructorYear, classId: instructorClasses[0].classId, id: crypto.randomUUID(), title,
  instructions: 'Fixture reading instructions.', termId: homeworkTerm.id, subjectId: homeworkSubject.id, subjectLabel: homeworkSubject.label,
  dueOn: '2025-08-01', published: index === 0, revision: index === 0 ? 1 : 0,
}));
homeworkRecords.push(...Array.from({length:31}, (_, i) => ({
  ...homeworkRecords[0], classId: instructorClasses[1].classId, id: '0200f8f2-3d24-486b-9c4a-' + String(i+1).padStart(12,'0'),
  title: 'Reader page exercise ' + String(i+1).padStart(2,'0'),
})));
const instructorTerm = {id: '49a2ba43-f560-472a-a6e3-87d6c9e1cb29', label: 'Assigned Term', startsOn: '2025-07-01', endsOn: '2025-09-30'};
const instructorPeriod = {id: 'f8dc08d3-1d27-4225-8dac-0dbdddc981ab', subjectId: '1ffda674-a297-42ef-b19d-3493b046eb82',
  subjectCode: 'FIX', subjectLabel: 'Fixture Teacher Subject', weekday: 3, startsAt: '11:00', endsAt: '12:00', room: null};
const timetablePrintFixture = createTimetablePrintFixture({
  school: instructorSchool, year: instructorYear, classId: instructorClasses[1].classId, term: instructorTerm.id,
});
const curriculumTerms = new Map();
const curriculumSubjects = new Map();
const calendarPeriods = [];
const instructorMarks = new Map();
const circulationManager = '3b7c88ca-befe-4393-81e8-352f27aa03a2';
const circulationReader = 'b9d751a8-4961-4c8c-987e-9b6992396f72';
const circulationFixtureBook = 'fdb34d3c-8fbd-4959-874a-ca9d36121e36';
const circulationFixtureCopy = '0372ff59-fe84-48ef-af0f-4a1b2f343b66';
const circulationFixtureStudent = 'ec0ef26e-79d0-4cd6-ab2c-f9259542ec26';
const circulationFixtureLoan = '1769300a-e8b3-4d78-b28a-c152b057fe32';
const circulationFixtureDate = '2026-11-26';
const circulationCopy = {bookId:circulationFixtureBook,copyId:circulationFixtureCopy,title:'Fictional physical edition',accessionCode:'BOOK.COPY-A'};
const circulationBorrower = {studentId:circulationFixtureStudent,studentName:'Fictional Borrower'};
const circulationOperations = new Map();
const circulationFixtureLog = [];
const circulationRecords = new Map();
const libraryManageSchool = '836fe27e-a88d-4222-9ecf-fa8e8f5a450d';
const libraryReadSchool = '19d46c90-bb7c-44d2-b15d-af6353df77e1';
const libraryDisabledSchool = 'bcf4eb4e-923c-41d5-a8ce-aab3a09e4dbe';
const libraryStaffTenants = [libraryManageSchool, libraryReadSchool];
const ambiguousRetirementAccession = 'STAFF.AMBIGUOUS.RETIRE.01';
let ambiguousRetirementWrites = 0;
const fixtureLibraryBook = 'f4201db5-1766-4504-8348-93dfd8349f56';
const fixtureLibraryCopy = '67535cbf-1883-4b7d-b298-0a4a7286624b';
const staffLibraryFixture = new Map(libraryStaffTenants.map((tenant) => [tenant, new Map([[fixtureLibraryBook,
  {id:fixtureLibraryBook, title:'Seeded reading title', author:'Fixture author', isbn:null, state:'DRAFT', revision:0,
    copies:new Map([[fixtureLibraryCopy, {id:fixtureLibraryCopy, accessionCode:'STAFF.SEED-01', status:'ACTIVE', revision:0}]])} ]])]));
const assignmentSchool='f5f5b648-550e-4728-8615-af2c3095cc0e';
const assignmentNoRead='c9ecb98d-e754-4888-aa54-97f58c73a7a6';
const assignmentStudent='514005f7-dc28-4b7d-a6d9-920b435696fd';
const assignmentIneligible='9810b68e-ca37-484a-8da9-10fdcdc672c4';
const assignmentRoute='ab1133d0-e61b-4a8e-b5e9-f2b04404eb14';
const assignmentStopsFixture=[
  {id:'3110341e-8ced-4448-b7f6-f2d1bdbd0ece',position:1,label:'Fictional east gate',pickup:'07:15',dropOff:null},
  {id:'5fedebc5-f2d3-495f-a316-4e8c3410da6f',position:2,label:'Fictional south gate',pickup:null,dropOff:'16:00'},
];
const fixtureAssignmentTitle={id:assignmentRoute,code:'BUS-ONLY',label:'Fictional assignment route',learnerName:'never-show-another-student'};
const fixtureAssignmentStudents=new Map([
  [assignmentStudent,{id:assignmentStudent,displayName:'Fictional Student A',studentNumber:'PRIVATE-ASSIGNMENT-A',revision:0}],
  [assignmentIneligible,{id:assignmentIneligible,displayName:'Fictional Student B',studentNumber:'PRIVATE-ASSIGNMENT-B',revision:0}],
]);
const fixtureAssignmentEvents=[];
const fixtureAssignments=new Map();
const transportScopedSchool='5a7d6274-3f9c-4745-98b4-1dd80653a4ea';
const transportNoRouteGrant='d3826176-32f9-41c7-b32b-578d208d9251';
const transportScopedAllowed='a6c71d66-d01b-4c02-b331-50dfb028786d';
const transportScopedSibling='c6bc2ad3-d390-4b67-8b32-22e66a175dad';
let transportScopeGrant=true;
const supervisorFixtureRoutes = new Map([
  [transportScopedAllowed,{
    route:{id:transportScopedAllowed,code:'OWN-01',label:'Published assigned route',state:'PUBLISHED',revision:2},
    stops:[{id:'b8ab8669-a613-4448-9090-15fa58969ef0',position:1,label:'Assigned stop fixture',pickup:'07:30',dropOff:null}],
  }],
  [transportScopedSibling,{
    route:{id:transportScopedSibling,code:'OTHER-01',label:'Same-school unrelated route',state:'PUBLISHED',revision:2},
    stops:[{id:'a65f89af-fb1a-4ab6-9dce-eda0c937c8d8',position:1,label:'Unrelated stop fixture',pickup:'07:45',dropOff:null}],
  }],
]);
const fixtureTripPlanner='dada2dcd-db86-4970-a10b-8e7c7d1f4885';
const fixtureTripOperator='194d637c-635e-4bb7-9a08-7e03098e1787';
const fixtureTripRoute='22039868-0949-464c-a87d-974d718e97b6';
const fixtureTripSibling='8f089165-0de7-4e76-a499-109c0527d74e';
const fixtureTripId='9167f5b1-4973-4290-a0a5-710b73dbcc6d';
const fixtureFutureTripId='ab8ec2ce-af45-47ec-b506-df6a84519afe';
const fixtureRider='0d3e5eb4-28df-49d8-9ca0-153a142e3b5a';
const fixtureSchoolToday='2026-11-26';
const fixtureTripRoutes=[
  {id:fixtureTripRoute,code:'TRIP-A',label:'Fictional operable route',state:'PUBLISHED'},
  {id:fixtureTripSibling,code:'TRIP-B',label:'Unrelated sibling trip route',state:'PUBLISHED'},
];
const fixtureTripRecords=new Map([[fixtureTripPlanner,new Map()],[fixtureTripOperator,new Map([
  [fixtureTripId,{id:fixtureTripId,serviceOn:fixtureSchoolToday,direction:'PICKUP',state:'READY',revision:0,riders:[]}],
  [fixtureFutureTripId,{id:fixtureFutureTripId,serviceOn:'2026-11-27',direction:'DROP_OFF',state:'READY',revision:0,riders:[]}],
])]]);
const fixtureTripEvents=[];
const transportStaffManager = '9339af71-6934-421c-a8d8-889b5c1db7c8';
const transportStaffReader = '2714133b-fc5a-4ac3-8e29-223f3c6b52a2';
const transportStaffDisabled = '99077a59-1ff6-4db4-ae26-4c769dd182dc';
const seededTransportRoute = 'b48222cb-51d7-4c0e-8493-3e4212a7f692';
const supervisorRevokeFixture=createTransportSupervisorRevokeFixture(transportStaffReader,seededTransportRoute);
const transportRecords = new Map([[transportStaffManager,new Map()],[transportStaffReader,new Map([[seededTransportRoute,{
  route:{id:seededTransportRoute,code:'READ-01',label:'Published reader route',state:'PUBLISHED',revision:2},
  stops:[{id:'3b23998a-9961-4966-995e-aa3349185e14',position:1,label:'Synthetic gate',pickup:'07:10',dropOff:null}],
}]])]]);
const transportStates = [];
let syntheticTransportArchiveBlocked=true;
const schoolAuditOnly = '9df62b8e-2f15-4216-b956-4b5708cb3507';
const schoolAuditCalls = [];
const schoolAuditRows = Array.from({length: 27}, (_, index) => ({
  cursor: 'opaque_audit_' + String(index).padStart(2, '0'),
  action: index === 25 ? 'fees.payment.offline-recorded' : 'calendar.event.published',
  occurredAt: '2026-11-26T09:' + String(40 - index).padStart(2, '0') + ':00.001Z',
  actorSubject: 'must-not-show-audit-actor', resourceId: 'must-not-show-audit-resource', studentId: 'must-not-show-audit-student',
}));
const guardianSchool = 'e404c78e-20ad-4af8-9422-6f8ecddbf0b4';
const childrenLinks = Array.from({ length: 25 }, (_, i) => ({
  studentId: 'a9c491b1-c320-46bd-940b-' + String(i + 1).padStart(12, '0'),
  displayName: 'Linked Fixture Student ' + String(i + 1).padStart(2, '0'),
  studentNumber: 'omitted',
}));
const guardianFixture = { subject: 'fixture-guardian-account', verifiedAt: '2026-11-26T07:20:00Z' };
const guardianInviteToken = 'T'.repeat(43);
const guardianInviteId = 'c344f79f-8240-4656-90f5-55c1651142ab';
let guardianLinked = true;
let guardianInvitePending = false;
const admissionConfigurator = '7dca3aac-9850-4a0f-a905-623427775c4c';
const admissionReader = '9ae40675-e6bd-4fb5-a38e-e69230ebd6c2';
const staffAdmissionDecisionFixture = createStaffAdmissionDecisionFixture(admissionReader);
const admissionDocumentsManager = 'b5333090-d26c-486e-9da3-9bcb53df42b1';
const fixtureCleanDoc = '96237f5a-792b-4d4d-84bc-905d01621061';
const fixtureQuarantinedDoc = 'df3fcbbb-4da8-4b05-8ec0-6b7f68dadb22';
let fixtureDocumentListUnavailable = false;
const fixtureDocumentListRecoveryReads = [];
let fixtureSlotStatusRecovery = null;
const unconfirmedFixtureSlot = {
  id: 'f13702d5-c4a3-46f6-9748-0aceb4646b60', label: 'Synthetic unconfirmed slot recovery', state: 'PENDING',
};
let fixtureDocumentSlotRecovery = null;
const fixtureDocumentBytes = Buffer.from('%PDF-1.4\nSynthetic test bytes, not a real document.\n%%EOF\n');
const fixtureSyntheticDocs = new Map([
  [fixtureCleanDoc, { id: fixtureCleanDoc, label: 'Clean PDF fixture', state: 'CLEAN' }],
  [fixtureQuarantinedDoc, { id: fixtureQuarantinedDoc, label: 'Quarantined fixture', state: 'QUARANTINED' }],
]);
const seedFormPipeline = {id: '2bdcd10a-e69a-4f52-8987-fb5f4d91e211', label: 'Fixture Intake Pipeline', createdAt: '2026-11-26T08:00:00Z',
  stages: [{key: 'received', label: 'Received', entryPoint: true, outcome: 'OPEN'},
    {key: 'approved', label: 'Approved', entryPoint: false, outcome: 'ADMITTED'}],
  transitions: [{fromStage: 'received', toStage: 'approved'}]};
const fixturePipelines = new Map([[seedFormPipeline.id, seedFormPipeline]]);
const fixtureAdmissionForms = new Map();
const readerPipeline = { ...seedFormPipeline, id: '9bfcf7bc-81f4-476a-a4e2-680415e3aba6' };
const submissionCaseId = '81f931ce-003c-4bb5-9f87-315b4d732859';
const staffCaseId = '9ceb6851-81f8-4cf5-8cb7-68cdac854ea1';
const fixtureCases = [submissionCaseId, staffCaseId].map((id, index) => ({ id, pipelineId: readerPipeline.id, reference: 'FIX-CASE-' + (index + 1),
  applicantName: index === 0 ? 'Fixture Applicant' : 'Fixture Staff-Entry Applicant', stageKey: 'received', stageLabel: 'Received', outcome: 'OPEN', revision: 0 }));
const feesReader = '9fcae20e-72b9-49aa-8a9f-df6d53ff84c8';
const seededFee = {plan: { id: '6e2a470a-47d3-4dad-b966-459203471db7', yearId: 'a45a84dd-4bfe-44e7-aa5b-88652b3be272', classId: null,
  label: 'Fixture Reader Plan', currency: 'JPY', currencyMinorDigits: 0, published: false, revision: 0 },
  lines: [{label: 'Fixture line', amountMinor: 150, dueOn: '2025-09-01'}], totalMinor: 150};
const feePlanForInvoices = {plan: { id: 'bb837545-7105-4d4b-a545-68c045886174', yearId: 'dc8631a2-0982-43d0-aa14-5c945dbfb16b',
  classId: '77ffbbe7-bd89-4554-802e-ea34ea4715fa', label: 'Fixture Published Invoice Plan', currency: 'KWD', currencyMinorDigits: 3, published: true, revision: 1 },
  lines: [{label: 'Fixture tuition', amountMinor: 1234, dueOn: '2025-07-01'}], totalMinor: 1234};
const fixtureFeePlans = new Map([[feePlanForInvoices.plan.id, feePlanForInvoices]]);
const familyReceiptFixtureId = '0e719ba0-bfbd-404c-983c-3849bb98b18c';
let familyReceiptScenario = 'inactive';
const familyReceiptCalls = [];
let familyInvoiceRecovery = null;
let familyInvoiceRecoveryVariant = null;
let familyInvoiceRecoveryTarget = null;
const familyReceiptRows = Array.from({ length: 25 }, (_, n) => {
  const id = '93be99a5-2978-4c3a-9d5a-' + String(n + 1).padStart(12, '0');
  return { id, receiptReference: 'RCPT-' + id.replace(/-/g, '').toUpperCase(), method: n % 2 === 0 ? 'BANK_TRANSFER' : 'CHEQUE',
    receivedOn: '2026-11-26', amountMinor: 20, reversed: n === 1,
    createdAt: '2026-11-26T15:00:00Z', reversedAt: n === 1 ? '2026-11-26T16:00:00Z' : null,
    accountDetail: 'do-not-display-receipt-fixture' };
});
const attendanceBatchFixtureDay = '2025-07-09';
let batchFixtureClosed = false;
let batchFixtureRequiresApproval = false;
const batchFixtureCalls = [];
const batchFixtureMarks = new Map();
const batchFixtureAssigned = new Map();
const batchFixtureRows = Array.from({ length: 51 }, (_, index) => {
  const n = String(index + 1);
  return { studentId: '96d5bcb8-0ed4-4140-b13d-' + n.padStart(12, '0'), studentNumber: 'BATCH-' + n.padStart(2, '0'),
    displayName: 'Batch learner ' + n.padStart(2, '0') };
});
const batchFixtureTeacherRow = { studentId: 'b8f28e18-bb65-43f6-90e2-7b58b073b4db',
  studentNumber: 'TEACH-1', displayName: 'Scoped Synthetic Learner' };
const fixtureInvoiceRecords = new Map();
const offlineFeeInvoiceId = '67267979-9a9d-4362-b4c1-57851f3078ad';
const offlineDraftInvoiceId = '547c408c-1f24-415d-8b0d-cc8ecc2f9bb8';
let staffInvoiceReturnFixture = null;
const staffInvoiceReturnPredecessors = Array.from({ length: 24 }, (_, i) => ({
  id: '10000000-0000-4000-a111-' + String(i + 1).padStart(12, '0'),
  reference: 'SYNTHETIC-EARLIER-' + (i + 1),
}));
const offlineRecorderSchool = '49efa843-4d15-469f-9706-ebccc9aaf2c4';
const offlineReverserSchool = '8c40a1ba-c080-4b98-956d-ab474389934c';
const offlineFixtureTenants = new Set([school, feesReader, offlineRecorderSchool, offlineReverserSchool]);
const offlineFixtureOperations = new Map();
const offlineFixtureReversals = new Map();
const offlineFixturePayments = new Map();
let offlineReceiptFinder = null;
const makeOfflineFixtureInvoice = (id) => ({ invoice: {
  id, planId: feePlanForInvoices.plan.id, studentId: 'f4140406-c255-4030-832e-9e09760a5dbc', reference: 'OFFLINE-FIXTURE-01',
  state: id === offlineFeeInvoiceId ? 'ISSUED' : 'DRAFT', currency: 'KWD', currencyMinorDigits: 3,
  createdAt: '2026-11-26T08:00:00Z', issuedAt: id === offlineFeeInvoiceId ? '2026-11-26T08:05:00Z' : null,
  revision: id === offlineFeeInvoiceId ? 1 : 0,
}, lines: feePlanForInvoices.lines, totalMinor: 1234 });
const fixtureStudentId = 'f4140406-c255-4030-832e-9e09760a5dbc';
const fixtureInvoiceId = '35f545da-a4d1-4238-89e9-52d772b95ec2';
const familyAccessToken = 'synthetic-family-fixture-bearer';
const fixtureCurrencies = [{code: 'INR', currencyMinorDigits: 2}, {code: 'JPY', currencyMinorDigits: 0}, {code: 'KWD', currencyMinorDigits: 3}];
const examRead = 'exams.read';
const examManage = 'exams.manage';
const marksEnter = 'exams.marks.enter';
const marksApprove = 'exams.marks.approve';
const marksPublish = 'exams.marks.publish';
const seededMarkExam = '067e1c3c-0c26-4f2f-ab6a-31512ba99ce4';
const seededTeacherExam = '41ed0bf3-6956-405d-be79-138c5986262d';
const seededOtherClassExam = '1295fb55-831f-4e85-81e0-a595e593ddbe';
const fixtureMarkManagerExam = 'b1acc723-1f1d-4c4f-bda8-3082b2db5711';
const fixtureMarkStudent = { studentId: 'a7861884-6d87-4300-a29e-0909701a3ee0', studentName: 'Fixture Marks Learner',
  studentNumber: 'Fixture Sensitive Roster Field' };
const savedMarks = new Map();
let teacherMarkReceiptFixture = null;
const examMarkDecisionId = '11d00961-77cd-478a-9b65-75d60b387261';
let examMarkDecisionFixture = null;
const fixtureScales = new Map();

const examReadSchool = 'f64bf769-1e02-4b0b-80e7-d99180f7720d';
const examManageSchool = '391634b0-0598-4316-a43e-972ff3f4d12e';
const disabledExamSchool = '2cffcb83-b838-423e-8a96-be0ead77340f';
const fixtureExamTerm = { id: '77eb8e86-9899-4c23-8e7a-997737eedbcc', label: 'Fixture Exam Term', startsOn: '2025-07-01', endsOn: '2025-09-30' };
const fixtureExamSubject = { id: '33d0aa58-6898-43ba-8832-adde3d53da97', code: 'EXAM', label: 'Fixture Exam Science' };
const management = 'schools.roles.manage';
const roleCatalog = [
  ['academics.read', 'Academics', 'View school academic records'],
  ['academics.manage', 'Academics', 'Configure curriculum and placements'],
  [homeworkRead, 'Academics', 'View class homework'],
  [homeworkManage, 'Academics', 'Create and publish class homework'],
  [submissionRead, 'Academics', 'Review submitted homework'],
  [submissionGrade, 'Academics', 'Score and release homework feedback'],
  [examRead, 'Examinations', 'View school examination sessions'],
  [examManage, 'Examinations', 'Manage and publish examination sessions'],
  [marksEnter, 'Examinations', 'Enter marks for authorized classes'],
  [marksApprove, 'Examinations', 'Approve a reviewed marks revision'],
  [marksPublish, 'Examinations', 'Release or withdraw approved marks'],
  ['calendar.read', 'School calendar', 'View school calendar drafts and events'],
  ['calendar.manage', 'School calendar', 'Manage and publish school calendar events and closures'],
  ['attendance.read', 'Attendance', 'View school-wide attendance'],
  ['attendance.manage', 'Attendance', 'Mark school-wide attendance'],
  ['fees.read', 'Fees', 'View school fees and invoices'],
  ['fees.manage', 'Fees', 'Configure school fee plans'],
  ['fees.issue', 'Fees', 'Prepare and issue school fee invoices'],
  ['schools.brand.configure', 'School administration', 'Configure school branding'],
  ['students.read', 'Students and families', 'View school student records'],
  ['students.create', 'Students and families', 'Register students'],
  ['students.update', 'Students and families', 'Edit student display names'],
  ['students.guardians.manage', 'Students and families', 'Manage verified guardian access'],
  ['students.accounts.manage', 'Students and families', 'Manage verified student account access'],
].map(([key, groupName, label]) => ({ key, groupName, label }));
const delegation = roleCatalog.map(({ key }) => key);
const limitedDelegation = ['students.read', 'academics.read', 'calendar.read'];
let invoiceCapabilityVisible = true;
const protectedRole = '9759de50-def7-4033-96e7-a07655b789f9';
const seedRoles = [
  { id: protectedRole, label: 'Administrator', permissions: [management, ...delegation], revision: 0 },
  { id: '22a2bc75-3b94-4427-bde4-cc46b70cfd58', label: 'Registrar', permissions: ['students.read'], revision: 0 },
];
const roleRecords = new Map(seedRoles.map((role) => [role.id, role]));
const assignments = new Set();
const assignmentRequests = [];
const activeMember = 'synthetic-member';
const memberSubjects = Array.from({ length: 24 }, (_, i) => 'candidate-' + String(i + 1).padStart(2, '0'));
memberSubjects.push(activeMember, 'synthetic-stale-member');
const memberRequests = [];
const seedYear = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const seedGrade = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const academicYears = new Map([[seedYear, { id: seedYear, label: '2025–26', startsOn: '2025-06-01', endsOn: '2026-12-31' }]]);
const classes = new Map([[seedGrade, { id: seedGrade, yearId: seedYear, label: 'Grade 1', section: 'A' }]]);
classes.set(staffReviewClass, { id: staffReviewClass, yearId: seedYear, label: 'Review Practice', section: 'A' });
homeworkRecords.push(
  { ...homeworkRecords[0], schoolId: school, yearId: seedYear, classId: staffReviewClass,
    id: adminReviewHomeworkId, title: 'Fixture review assignment', published: false, revision: 2 },
  { ...homeworkRecords[0], id: readerReviewHomeworkId, title: 'Fixture read-only review assignment' },
);
curriculumTerms.set(seedYear, [fixtureExamTerm]);
curriculumSubjects.set(seedYear, [fixtureExamSubject]);
const fixtureStaffExams = [
  [examReadSchool, 'Fixture Reader Exam'],
  [examManageSchool, 'Fixture Manager Exam'],
].map(([tenant, title]) => ({
  tenant, id: crypto.randomUUID(), title, classLabel: 'Fixture Exam Class', section: 'A', yearId: seedYear,
  termId: fixtureExamTerm.id, classId: seedGrade, subjectId: fixtureExamSubject.id, subjectLabel: fixtureExamSubject.label,
  examOn: '2025-08-03', startsAt: '10:00', endsAt: '11:00', room: null, state: 'DRAFT', revision: 0,
}));
const fixtureMarkExams = [
  [school, seededMarkExam, 'Fixture Staff Test Marking', null, true],
  [school, 'bd44d3e0-b06f-4170-a685-149414b3fbbf', 'Fixture Scale Binding', null, true],
  [examManageSchool, 'dc8757d4-ccb5-4ea4-ac8e-1772cf3141a1', 'Fixture Separate School Binding', null, true],
  [instructorSchool, seededTeacherExam, 'Fixture Assigned Marking', 30.25, true],
  [instructorSchool, seededOtherClassExam, 'Fixture Other Class', 10, false],
  [examManageSchool, fixtureMarkManagerExam, 'Fixture Policy Only Marking', null, true],
].map(([tenant, id, title, maximumPoints, withinScope]) => ({
  tenant, withinScope, id, title, maximumPoints, examOn: '2025-08-01', classLabel: 'Fixture Mark Class',
  section: 'A', state: 'PUBLISHED', subjectLabel: fixtureExamSubject.label,
}));
const placements = new Map([[seedYear + ':f4140406-c255-4030-832e-9e09760a5dbc', seedGrade]]);
const attendanceMarks = new Map();
const calendarRead = 'calendar.read';
const calendarManage = 'calendar.manage';
const calendarCreates = [];
const calendarChanges = [];
const calendarDraftTrialTitle = 'Queued calendar draft fixture';
const calendarDraftTrialFrom = '2025-10-21';
const calendarDraftTrialTo = '2025-10-22';
let calendarDraftTrial;
const personalCalendarCalls = [];
// Only this Ordinary Web test opts in; do not change the shared calendar rows otherwise.
let personalClosureMode = null;
let personalClosurePointReads = 0;
let linkedClosureFixtureEnabled = false;
let linkedClosureChildReads = 0;
let linkedClosurePointReads = 0;
const linkedClosureChildA = '13abc421-2590-4820-bb81-000000000001';
const linkedClosureChildB = '13abc421-2590-4820-bb81-000000000002';
const personalSchoolClosure = {
  id: '23abc421-2590-4820-bb81-000000000001', tenant: school, scope: 'school', state: 'PUBLISHED',
  title: 'Recorded school-wide closure', kind: 'CLOSURE',
  startsOn: '2025-09-06', endsOn: '2025-09-07', classLabel: null, section: null,
};
const personalCalendarRows = Array.from({ length: 27 }, (_, i) => ({
  id: 'b88ac8bf-6223-4fcf-87ce-' + String(i + 1).padStart(12, '0'), tenant: school, scope: 'school', state: 'PUBLISHED',
  title: i === 0 ? 'School safety day' : 'School calendar row ' + (i + 1), kind: 'EVENT',
  startsOn: '2025-09-04', endsOn: '2025-09-04', classLabel: null, section: null,
}));
for (const [tenant, scope, state, title, kind, startsOn, endsOn, classLabel] of [
  [school, 'linked', 'PUBLISHED', 'Linked class closure', 'CLOSURE', '2025-09-02', '2025-09-03', 'Grade 1'],
  [school, 'unlinked', 'PUBLISHED', 'Unlinked class event', 'EVENT', '2025-09-05', '2025-09-05', 'Grade 2'],
  [school, 'school', 'DRAFT', 'Private draft title', 'EVENT', '2025-09-06', '2025-09-06', null],
  [school, 'school', 'PUBLISHED', 'Outside range', 'EVENT', '2025-10-02', '2025-10-02', null],
  [instructorSchool, 'assigned', 'PUBLISHED', 'Assigned teacher event', 'EVENT', '2025-09-05', '2025-09-05', 'Write Class'],
  [instructorSchool, 'unlinked', 'PUBLISHED', 'Other teacher event', 'EVENT', '2025-09-06', '2025-09-06', 'Another Class'],
]) personalCalendarRows.push({ id: '23abc420-2590-4820-bb81-' + String(personalCalendarRows.length).padStart(12, '0'),
  tenant, scope, state, title, kind, startsOn, endsOn, classLabel, section: classLabel ? 'A' : null });

const calendarRows = new Map([
  [school, []], [instructorSchool, []],
  [limited, [{ id: 'cc4a9913-00c8-4eb4-9800-d72258d39ea7', yearId: seedYear, classId: null, title: 'Fixture read-only event',
    kind: 'EVENT', startsOn: '2025-11-05', endsOn: '2025-11-05', state: 'PUBLISHED', revision: 1, yearLabel: '2025–26', classLabel: null, section: null }]],
]);
const correctionReviewerToken = 'synthetic-correction-reviewer-bearer';
const correctionsRequest = 'attendance.corrections.request';
const correctionsDecide = 'attendance.corrections.decide';
const correctionFixtureDay = '2025-07-10';
const correctionFixtureStudent = 'f4140406-c255-4030-832e-9e09760a5dbc';
const correctionFixtureKey = seedGrade + ':' + correctionFixtureDay;
const fixtureCorrections = new Map();
let correctionReadFault = null;
let correctionDecisionEnvelope = null;
let correctionDecisionAttempts = 0;
function resetCorrections() {
  fixtureCorrections.clear();
  correctionReadFault = null;
  correctionDecisionEnvelope = null;
  correctionDecisionAttempts = 0;
  attendanceMarks.set(correctionFixtureKey, new Map([[correctionFixtureStudent, { studentId: correctionFixtureStudent, status: 'ABSENT', revision: 1 }]]));
}
resetCorrections();

const accessToken = 'synthetic-fixture-bearer';
const stockCodeLookupFixture = createStockCodeLookupFixture(() => accessToken);
const staffLibraryInventorySummary = createStaffLibraryInventorySummaryFixture({ school: libraryReadSchool, staffToken: accessToken });
const learnerDayTimetable = createLearnerDayTimetableFixture();
const ownRegularTimetable = createOwnRegularTimetableFixture({ schoolId: instructorSchool, yearId: instructorYear, classId: instructorClasses[1].classId, term: instructorTerm, staffToken: accessToken });
const reportTemplateConfigure = 'reports.cards.template';
const reportTemplateDraft = 'reports.cards.draft';
const reportTemplateReaderSchool = 'aedaaa5e-cb2c-47e0-9c6c-c343b3f74d79';
const draftPermission = 'reports.cards.draft';
const reportApproverPermission = 'reports.cards.approve';
const draftTerms = { id: '49a2ba43-f560-472a-a6e3-87d6c9e1cb29', termLabel: 'Fixture report term', startsOn: '2025-01-01', endsOn: '2025-11-01' };
const draftTemplate = { id: '59e9f966-8958-43c7-8ba3-e1a3fd659da4', key: 'complete-report', label: 'Complete report template', version: 1,
  sections: [
    { kind: 'ATTENDANCE_SUMMARY', heading: 'Attendance summary' },
    { kind: 'EXAM_RESULTS', heading: 'Released exam marks' },
    { kind: 'TEACHER_REMARKS', heading: 'Teacher remarks' },
    { kind: 'PRINCIPAL_REMARKS', heading: 'Principal remarks' },
  ],
};
const instructorReportStudent = '26beadbb-a2fe-4ead-9f17-b5be3db238f9';
const reportDraftRequests = [];
const reportDrafts = new Map();
const reportPublishPermission = 'reports.cards.publish';
const reportPublisherSchool = 'f275342e-e3ad-4d50-b0f1-ddde456f0471';
const reportApproverSchool = '83f862d2-5911-448f-8d11-c2d0f3cbaf83';
const reportScheduleStudent = '1deba9b5-0382-4d04-afbb-49377920e00f';
const reportScheduleReview = { reviewRevision: 1, approvedVersion: 2, releasedVersion: null };
let reportSchedulingEnabled = false;
let reviewSchedule = null;
let publisherRosterSchedule = null;
let dualRoleScheduleRoster = null;
const dualRoleScheduleLearner = 'Synthetic scheduled roster learner';
const reportScheduleCalls = { availability: 0, detailCalls: 0, writeCalls: [] };
const reportReviewStudent = 'daf6859c-c5c8-4414-a29f-30c1fce67bd7';
let currentReportSources = true;
const reportReviewPutCalls = [];
// Opt-in signed cross-role acceptance; never changes the ordinary review state.
let guardianReviewCrossCheck = null;
const guardianReviewId = 'e38c7013-2664-4151-af44-dabb2cba94e4';
const guardianPriorRemarks = 'Previously released synthetic remarks';
const guardianSuccessorRemarks = 'Synthetic successor version remarks';
const reportReviewStates = new Map([
  [school, { reviewRevision: 0, approvedVersion: 1, releasedVersion: 1 }],
  [instructorSchool, { reviewRevision: 0, approvedVersion: null, releasedVersion: null }],
  [reportPublisherSchool, { reviewRevision: 0, approvedVersion: 2, releasedVersion: null }],
  [reportApproverSchool, { reviewRevision: 0, approvedVersion: 1, releasedVersion: 1 }],
]);
const reportRosterCalls = [];
const extraReportClasses = Array.from({ length: 24 }, (_, i) => ({
  id: '90000000-0000-4000-a111-' + String(i + 1).padStart(12, '0'), label: 'Synthetic cohort ' + (i + 1),
}));
const extraReportStudents = Array.from({ length: 24 }, (_, i) => ({
  studentId: '90000000-0000-4000-a222-' + String(i + 1).padStart(12, '0'), studentName: 'Synthetic roster only learner ' + (i + 1),
}));
// The approve-only roster and opt-in publisher schedule each exercise both continuation pages.
const approvalReportClasses = extraReportClasses.map((row) => ({ ...row, id: row.id.replace(/^9/, '1') }));
const approvalReportStudents = extraReportStudents.map((row) => ({ ...row, studentId: row.studentId.replace(/^9/, '1') }));
const fixtureReportTemplates = new Map([
  [school, [{ id: '3a2bb9ea-cce1-49d2-aa2e-050935ee0b37', key: 'midyear', label: 'Fixture midyear', version: 1,
    sections: [{ kind: 'EXAM_RESULTS', heading: 'Original exam summary' }] }]],
  [reportTemplateReaderSchool, [{ id: '0a048d1f-e61c-4119-b10d-dc7f45701116', key: 'draft-only', label: 'Fixture draft-only template', version: 1,
    sections: [{ kind: 'TEACHER_REMARKS', heading: 'Teacher notes' }] }]],
]);
fixtureReportTemplates.get(school).push(draftTemplate);
fixtureReportTemplates.set(instructorSchool, [draftTemplate]);
const platformToken = 'synthetic-platform-fixture-bearer';
const studentToken = 'synthetic-student-fixture-bearer';
const studentFeedbackAssignment = '6f42badb-3d23-4f62-889c-b5b24620419c';
const studentFeedbackCalls = [];
let studentFeedbackMode = 'released';
const studentAssignments = [
  { id: '03c88679-6ada-49eb-9093-1db2d05493cd', title: 'Explain the experiment',
    instructions: '<em>Write one paragraph</em>', subjectLabel: 'Science', classLabel: 'Grade 1', section: 'A', dueOn: '2099-01-01' },
  { id: studentFeedbackAssignment, title: 'Describe a fictional landmark',
    instructions: 'Use one sentence.', subjectLabel: 'Reading', classLabel: 'Grade 1', section: 'A', dueOn: '2099-01-02' },
  { id: 'a89b233f-d059-447f-b7f2-f2049aa69790', title: 'Closed reading exercise',
    instructions: 'Write a short answer.', subjectLabel: 'Reading', classLabel: 'Grade 1', section: 'A', dueOn: '2000-01-01' },
];
const studentAnswers = new Map();
// One linked synthetic learner is placed in this one class. This shares the staff-owned row;
// the separate learner/grade fixture rows above are intentionally unchanged.
const lifecycleOwn = (row) => homeworkLifecycle && studentFixtureAccountActive &&
  row.schoolId === school && row.yearId === seedYear && row.classId === seedGrade;
const lifecycleStudentAssignments = () => homeworkRecords.filter((row) => row.published && lifecycleOwn(row))
  .map(({ id, title, instructions, subjectLabel, dueOn }) => ({
    id, title, instructions, subjectLabel, dueOn, classLabel: 'Grade 1', section: 'A',
  }));
let memberLoanMode = null;
const memberLoanCalls = [];
const memberLoanRows = Array.from({ length: 25 }, (_, i) => ({
  cursor: '78f319f7-0dc6-4608-adab-09' + String(i + 1).padStart(10, '0'),
  title: 'Guardian loan volume ' + String(i + 1).padStart(2, '0'),
  author: i === 0 ? '<em>Displayed literally</em>' : null,
  issuedOn: '2026-10-31', dueOn: '2026-11-06', returnedOn: i === 0 ? '2026-11-01' : null,
  accessionCode: 'fixture-staff-loan-sensitive-code', staffNote: 'fixture-staff-loan-sensitive-note',
}));
let memberLibraryEnabled = null;
const memberLibraryCalls = [];
const memberLibraryRows = Array.from({ length: 25 }, (_, i) => ({
  cursor: '77f319f7-0dc6-4608-adab-09' + String(i + 1).padStart(10, '0'),
  title: 'Synthetic Library Volume ' + String(i + 1).padStart(2, '0'), author: i === 0 ? '<em>Local author</em>' : null,
  isbn: i === 0 ? '9781234567897' : null, activeCopies: i === 0 ? 2 : 0, schoolId: school, state: 'PUBLISHED',
  accessionCode: 'fixture-COPY-STAFF-ONLY',
}));
memberLibraryRows.push(...[
  ['Draft', 'DRAFT', school],
  ['Archived', 'ARCHIVED', school],
  ['Other School', 'PUBLISHED', foreign],
].map(([tag, state, schoolId]) => ({ ...memberLibraryRows[0], title: 'Synthetic ' + (state === 'PUBLISHED' ? '' : 'Hidden ') + tag, state, schoolId })));
let memberLearningProgressMode = 'normal';
let releaseLearningCompletion;
const learningCompletionCalls = [];
const learningCompletionSaved = new Map();
let memberQuizMode = null, persistedMemberQuiz = null;
const memberQuizReads = [], memberQuizAttempts = [];
const syntheticQuizId = '7c1a54ee-304a-4129-b19e-000000000001';
const syntheticQuizPaper = { quiz: { id: syntheticQuizId, title: 'Fixture single attempt', state: 'PUBLISHED', revision: 3 },
  questions: [
    { id: '7c1a54ee-304a-4129-b19e-000000000011', position: 1, prompt: '<b>Fixture question one</b>\nRead this line as text.',
      choices: ['Choice one A', 'Choice one B'], correctIndex: 0, answerKey: 'must-not-expose-quiz-key' },
    { id: '7c1a54ee-304a-4129-b19e-000000000012', position: 2, prompt: 'Fixture question two',
      choices: ['Choice two A', 'Choice two B'], correctIndex: 0, answerKey: 'must-not-expose-quiz-key' },
  ] };
let memberLearningMode = null;
const memberLearningCalls = [];
const learningFixtureId = (n) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const learningFixtureCourses = Array.from({ length: 25 }, (_, i) => ({
  id: learningFixtureId(i+1), title: 'Guardian course ' + String(i+1).padStart(2, '0'), subjectId: learningFixtureId(95),
  subjectLabel: 'Fixture science', summary: 'Only published material for the exact current placement.', state: 'PUBLISHED',
  revision: 3, staffNote: 'private-staff-only-fixture-learning',
}));
const fixtureOwnLearning = { ...learningFixtureCourses[0], id: learningFixtureId(40), title: 'Own synthetic course' };
const ownCoursePublishedExamsFixture = createOwnCoursePublishedExamsFixture({ school, course: fixtureOwnLearning.id, learnerToken: studentToken });
const fixtureMemberLessons = [
  { id: learningFixtureId(96), position: 1, title: 'First synthetic lesson',
    body: '<em>Plain literal</em>\nNext line with https://example.test/ not auto-linked.', internal: 'private-staff-only-fixture-learning' },
  { id: learningFixtureId(97), position: 2, title: 'Second synthetic lesson', body: 'Plain material.' },
];
let memberTransportMode = null;
const memberTransportCalls = [];
const memberTransportChildren = Array.from({ length: 24 }, (_, i) => ({
  studentId: '1a191618-8139-4874-ab3f-' + String(i+1).padStart(12, '0'), displayName: 'Fixture linked child ' + (i+1),
}));
let memberAnnouncementMode = null;
const memberNoticeCalls = [];
const memberNoticeId = (n) => 'fa1a54ee-304a-4129-b19e-' + String(n).padStart(12, '0');
const fixtureSchoolNotices = Array.from({ length: 25 }, (_, i) => ({
  cursor: memberNoticeId(i+1), title: 'School notice ' + String(i+1).padStart(2, '0'), audience: 'SCHOOL',
  body: '<strong>Read as text</strong>\nhttps://example.invalid/' + 'a'.repeat(180),
  publishedAt: '2026-11-26T13:54:19.123456+05:30', privateDraftMetadata: 'must-not-expose-notice-fixture',
}));
const fixtureClassNotice = { ...fixtureSchoolNotices[0], cursor: memberNoticeId(0), audience: 'CLASS' };
let memberTransportTripMode = null;
const memberTransportTripCalls = [];
let memberHostelMode = null;
const memberHostelCalls = [];
const memberHostelChildren = Array.from({ length: 24 }, (_, i) => ({
  studentId: '19491618-8139-4874-ab3f-' + String(i+1).padStart(12, '0'), displayName: 'Fixture linked boarding child ' + (i+1),
}));
let memberConferenceMode = null;
let memberConferenceActive = false, memberConferenceEverBooked = false;
const memberConferenceReads = [], memberConferenceWrites = [], memberConferenceTransitions = [];
const memberConferenceBookingId = 'fa3eec55-1f4d-48b6-b6e9-000000000099';
const memberConferenceSlots = Array.from({ length: 25 }, (_, i) => ({
  id: 'fa3eec55-1f4d-48b6-b6e9-' + String(i+1).padStart(12, '0'),
  label: 'Conference slot ' + String(i+1).padStart(2, '0'), facilitatorLabel: '<b>Fixture teacher</b>',
  startsAt: '2026-11-27T10:00:00Z', endsAt: '2026-11-27T10:15:00Z', timezone: 'Asia/Kolkata',
  classId: 'fixture-private-conference', guardianSubject: 'fixture-private-conference', meetingUrl: 'fixture-private-conference',
}));
let memberCertificateMode = null;
const memberCertificateReads = [];
const fixtureMemberCertificateRows = Array.from({ length: 25 }, (_, i) => ({
  id: '5e1a54ee-304a-4129-b19e-' + String(i + 1).padStart(12, '0'),
  reference: 'CERT-' + String(i + 1).padStart(2, '0'), kind: 'BONAFIDE',
  schoolLabel: '<b>Fixture school</b>', academicYearLabel: '2026–27', classLabel: 'Fixture class', section: 'A',
  capturedOn: '2026-11-25', issuedOn: '2026-11-27', issuerSubject: 'fixture-certificate-actor-private',
}));
let memberHelpdeskNotesMode = null;
const memberHelpdeskNotesCalls = [];
let memberHelpdeskFixtureNotes = [];
let memberHelpdeskNoteOperations = new Map();
const memberHelpdeskFixtureNoteId = (sequence) => '58d86ce0-22b4-40e5-9b7c-' + String(sequence).padStart(12, '0');
let memberHelpdeskMode = null;
const memberHelpdeskCalls = [];
const memberHelpdeskClock = '2026-11-27T08:00:00Z';
const memberHelpdeskCategories = Array.from({ length: 25 }, (_, index) => ({
  id: 'b4a09a24-101c-4359-b22a-' + String(index + 1).padStart(12, '0'),
  code: 'SYNTH-' + (index + 1), label: 'Synthetic category ' + (index + 1),
}));
const memberHelpdeskOriginal = {
  id: '37a3fd1b-c8d9-4f17-ba75-000000000100', categoryId: memberHelpdeskCategories[0].id,
  categoryLabel: memberHelpdeskCategories[0].label, title: 'Synthetic own fixture case', body: 'Private fixture details.',
  state: 'OPEN', resolution: null, createdAt: memberHelpdeskClock, closedAt: null, revision: 0,
  creatorSubject: 'fixture-ticket-owner-private',
};
let memberHelpdeskRows = [memberHelpdeskOriginal];
let memberHelpdeskOperations = new Map();
let ownStaffLeaveMode = null;
let ownStaffLeaveToday = '2026-12-31';
const ownStaffLeaveCalls = [];
const ownStaffLeaveCategoryFixture = Array.from({ length: 25 }, (_, i) => ({
  id: '81a1db98-7a83-41d4-937f-' + String(i + 1).padStart(12, '0'),
  code: 'LEAVE-' + (i + 1), label: 'Synthetic leave category ' + (i + 1),
}));
const ownStaffLeaveSeed = [1, 2].map((n) => ({
  id: '273ac756-11c5-4e45-b553-' + String(n).padStart(12, '0'),
  categoryId: ownStaffLeaveCategoryFixture[n - 1].id, categoryLabel: ownStaffLeaveCategoryFixture[n - 1].label,
  startsOn: n === 1 ? '2027-02-01' : '2027-02-04', endsOn: n === 1 ? '2027-02-01' : '2027-02-04',
  state: 'PENDING', revision: n === 1 ? 0 : 3, staffLabel: 'fixture-leave-private-identity',
}));
let ownStaffLeaveRows = [];
let ownStaffLeaveOperations = new Map();
let stockRegisterMode = null;
let stockObservationFault = null;
const stockRegisterCalls = [];
const fixtureStockItem = (n) => '61e43257-240e-4d4a-ada3-' + String(n).padStart(12, '0');
const fixtureStockMove = (n) => '9f5dd44d-18d3-441f-8006-' + String(n).padStart(12, '0');
let stockRegisterItems = [];
let stockRegisterMoves = new Map();
let stockRegisterOperations = new Map();
const assetRegisterFixture = createAssetRegisterFixture({ school, accessToken: () => accessToken });
const facilitiesFixture = createFacilitiesFixture({ school, accessToken: () => accessToken });
const memberLibraryReservationsFixture = createMemberLibraryReservationsFixture({
  school, studentToken, familyToken: familyAccessToken, child: fixtureStudentId,
  library: () => memberLibraryEnabled === true, activeLearner: () => studentFixtureAccountActive, link: () => familyReportLinked,
});
const myFacilityMaintenanceFixture = createMyFacilityMaintenanceFixture({school, accessToken: () => accessToken});
const memberEventRegistrationFixture = createMemberEventRegistrationFixture({
  school, studentToken: () => studentToken, familyToken: () => familyAccessToken, child: fixtureStudentId,
  studentActive: () => studentFixtureAccountActive, guardianActive: () => familyReportLinked,
});
const myStaffSurveyFixture = createMyStaffSurveyFixture({school, accessToken: () => accessToken});
const memberRecognitionFixture = createMemberRecognitionFixture({
  school, child: fixtureStudentId, studentToken: () => studentToken, familyToken: () => familyAccessToken,
  studentActive: () => studentFixtureAccountActive, guardianActive: () => familyReportLinked,
});
const memberCanteenFixture = createMemberCanteenFixture({
  school, accessToken: () => accessToken, studentToken: () => studentToken, familyToken: () => familyAccessToken,
});
const myTimetableCoverFixture = createOwnTimetableCoverFixture({school, accessToken: () => accessToken});
let familyReportReleased = true;
let familyReportLinked = true;
let familyReportMismatch = false;
let guardianReportAdvance = 'idle';
let guardianReplacementListOutage = false;
let ownReportAdvance = 'idle';
let familyReportListOutage = false;
let familyReportLinkProof = 'normal';
const familyReportRequests = [];
let familyAttendanceEnabled = true;
const familyAttendanceCalls = [];
const familyAttendanceRows = Array.from({ length: 23 }, (_, index) => {
  const date = '2025-09-' + String(30-index).padStart(2,'0');
  return { cursor: date + '~a70f8897-30dd-4e73-9c61-2204345d5668', date,
    status: index % 3 === 0 ? 'LATE' : 'PRESENT', classLabel: 'Grade 1', section: 'A', yearLabel: 'Guardian primary cohort' };
});
familyAttendanceRows.push(...['middle', 'lower'].map((label, index) => ({
  cursor: '2025-09-08~' + ['970f8897-30dd-4e73-9c61-2204345d5668','870f8897-30dd-4e73-9c61-2204345d5668'][index],
  date: '2025-09-08', status: 'EXCUSED', classLabel: 'Grade 1', section: 'B', yearLabel: 'Guardian tie ' + label,
})));

let reportPdfMode = 'ok';
let reportPdfRequests = 0;
function exampleReportPdf() {
  const content = 'BT /F1 12 Tf 72 720 Td (Synthetic report fixture) Tj ET';
  const objects = ['<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length ' + Buffer.byteLength(content) + ' >>\nstream\n' + content + '\nendstream'];
  let bytes = '%PDF-1.4\n';
  const offsets = [];
  for (const [index, object] of objects.entries()) {
    offsets.push(Buffer.byteLength(bytes));
    bytes += (index + 1) + ' 0 obj\n' + object + '\nendobj\n';
  }
  const xref = Buffer.byteLength(bytes);
  bytes += 'xref\n0 ' + (objects.length + 1) + '\n0000000000 65535 f \n';
  for (const offset of offsets) bytes += String(offset).padStart(10, '0') + ' 00000 n \n';
  return Buffer.from(bytes + 'trailer\n<< /Size ' + (objects.length + 1) + ' /Root 1 0 R >>\nstartxref\n' + xref + '\n%%EOF\n');
}

const fixtureFamilyReportYear = '9ba9b2cc-ecb4-498f-9d0a-63c14ee90c19';
const fixtureFamilyReports = Array.from({ length: 21 }, (_, index) => ({
  cursor: '12f96c77-4e5e-4284-9c34-' + String(index+1).padStart(12, '0'),
  termId: '713ee52c-9c91-490c-b306-' + String(index+1).padStart(12,'0'), yearId: fixtureFamilyReportYear,
  termLabel: 'Report Term ' + String(index+1).padStart(2,'0'), templateLabel: 'Fixture Progress Summary', version: 2,
  shadowName: 'Do not display student name before a report is opened', draft: 'Unreleased report detail not in projection',
}));
const currentFixtureFamilyReport = (row, child) => (child ? guardianReportAdvance : ownReportAdvance) === 'advanced' &&
  row.cursor === fixtureFamilyReports[0].cursor ? { ...row, version: row.version + 1 } : row;
let linkedExamCalendarEnabled = true;
const personalResultRequests = [];
let firstPersonalResultReleased = true;
const linkedExamFixture = Array.from({ length: 31 }, (_, index) => ({
  id: '6f49088d-c520-451a-a889-' + String(index + 1).padStart(12, '0'),
  classLabel: 'Grade 1', section: 'A', subjectLabel: 'Science',
  title: index === 0 ? 'Linked science exam' : index === 30 ? 'Last listed exam' : 'Linked exam ' + index,
  examOn: index % 2 === 0 ? '2026-12-20' : '2026-12-19',
  startsAt: '09:00', endsAt: '10:30', room: index === 0 ? 'Lab 2' : null,
  state: 'PUBLISHED', linked: true,
}));
for (const [title, state, linked] of [
  ['Draft exam', 'DRAFT', true], ['Cancelled exam', 'CANCELLED', true], ['Unlinked exam', 'PUBLISHED', false],
]) linkedExamFixture.push({ ...linkedExamFixture[0], id: crypto.randomUUID(), title, state, linked });
const studentFixtureInvite = '5a037321-c675-43a2-89a2-a7c8fe194db7';
let studentFixtureInvitePending = false;
let studentFixtureAccountActive = true;

const platformSchools = new Set(['in-use-fixture']);
let previousUnusedCodeActive = true;
let rotationRequests = 0;
const codes = new Map();
const { publicKey, privateKey } = await generateKeyPair('RS256');
const jwk = { ...await exportJWK(publicKey), kid: 'fixture-key', alg: 'RS256', use: 'sig' };
const fixtureLearnerOriginalName = 'Synthetic Learner';
const students = new Map([['CASE-1', { id: fixtureStudentId, studentNumber: 'CASE-1', displayName: fixtureLearnerOriginalName }]]);
const schoolProfile = { id: '2549d821-b379-45b5-8185-b5037e7d7b74', studentNumber: 'PROFILE-1', displayName: 'Synthetic Profile Learner', revision: 0 };
const mapleProfile = { id: 'f3b262be-254c-47b0-a8a1-955d63ad944c', studentNumber: 'MAPLE-1', displayName: 'Maple Learner', revision: 0 };
students.set(schoolProfile.studentNumber, schoolProfile);
for (let index = 1; index <= 24; index++) {
  const studentNumber = 'PAGE-' + String(index).padStart(2, '0');
  const id = crypto.randomUUID();
  students.set(studentNumber, { id, studentNumber, displayName: 'Fixture Roster Member ' + String(index).padStart(2, '0') });
  placements.set(seedYear + ':' + id, seedGrade);
}

const read = async (request) => {
  const chunks = [];
  for await (const c of request) chunks.push(c);
  return Buffer.concat(chunks).toString();
};
const requestHandler = async (request, response) => {
  const path = new URL(request.url, issuer);
  function json(status, body, headers = {}) { response.writeHead(status, { 'Content-Type': 'application/json', ...headers }); response.end(JSON.stringify(body)); }
  function go(url) { response.writeHead(303, { Location: url }); response.end(); }
  if (staffCanteenArchive?.route(path, request, response, json)) return;
  learnerDayTimetable.observe(path, request);
  // Observe native calls only while the separate synthetic Facilities catalogue lane is active.
  facilitiesFixture.observe(path, request);
  if (await admissionPlacementFixture?.route(path, request, response, read, json)) return;
  if (await operationalChecklistHistoryFixture?.route({path,request,response,read,json})) return;
  if (path.pathname === '/health/timetable-print') return timetablePrintFixture.health(request, read, json);
  if (path.pathname === '/health/timetable-assignment') return timetablePrintFixture.assignmentHealth(request, read, json);
  timetablePrintFixture.observe(path, request);
  if (routeServiceDayFixture.api(path,request,response,json)) return;
  if (await institutionProfileObservation.route({path,request,response,read,json})) return;
  if (await reviewedAdmissionFormDraftFixture.route({path,request,response,read,json,accessToken})) return;
  if (profileWorkspaces.handle(path,request,json)) return;
  if (request.headers.authorization === 'Bearer ' + guardianSwitchToken)
    return guardianSchoolSwitch.route(path, request.method, json);
  if (path.pathname === guardianSwitchHealth)
    return request.method === 'GET' ? json(200, guardianSchoolSwitch.readCounts()) : json(405, {});
  if(path.pathname==='/health/staff-hostel-inventory')return json(200,fixtureHostelCalls);
  if(path.pathname==='/health/staff-hostel-transfer'){
    if(request.method==='POST'){
      const {unconfirmed}=JSON.parse(await read(request));
      fixtureHostelTransferUnconfirmed=unconfirmed===true;
      fixtureHostelAllocationEvents.length=0;
      fixtureHostelAllocationRows.clear();
      fixtureHostelBecameUnavailable=false;
      if(fixtureHostelTransferUnconfirmed)fixtureHostelAllocationRows.set(fixtureHostelTransferSource,{
        ...fixtureHostelBeds[0],student:fixtureHostelEligible,id:fixtureHostelTransferSource,
        allocatedOn:'2026-11-26',releasedOn:null,active:true,
      });
    }
    return json(200,fixtureHostelAllocationEvents);
  }
  if(path.pathname==='/health/staff-hostel-allocations'){
    if(request.method==='POST'){
      const {reset,unavailable}=JSON.parse(await read(request));
      if(reset){fixtureHostelAllocationEvents.length=0;fixtureHostelAllocationRows.clear();fixtureHostelBecameUnavailable=false;}
      if(typeof unavailable==='boolean')fixtureHostelBecameUnavailable=unavailable;
    }
    return json(200,fixtureHostelAllocationEvents);
  }
  if(path.pathname==='/health/staff-conferences'){
    if(request.method==='POST'){
      const {replacement}=JSON.parse(await read(request));
      if(replacement){const row=fixtureConferenceRows.get(fixtureConferenceManagerSchool).get(fixtureConferenceReserved);row.revision+=2;}
    }
    return json(200,fixtureConferenceChanges);
  }
  if(path.pathname==='/health/school-operations')return json(200,fixtureOperationsCalls);
  if(path.pathname==='/health/student-record-sample')return studentRecordSampleFixture.health(request,read,json);
  if(path.pathname==='/health/staff-quiz-authoring')return json(200,fixtureQuizEvents);
  if(path.pathname==='/health/staff-certificates')return json(200,fixtureCertificateEvents);
  if(path.pathname==='/health/staff-helpdesk')return json(200,fixtureHelpdeskStaffCalls);
  if(path.pathname==='/health/staff-helpdesk-claim-check'){
    if(request.method==='PUT'||request.method==='DELETE'){
      const rows=fixtureHelpdeskRows.get(fixtureHelpdeskFull);
      fixtureHelpdeskClaimCalls.length=0;
      fixtureHelpdeskClaimArmed=request.method==='PUT';
      if(fixtureHelpdeskClaimArmed)rows.set(fixtureHelpdeskLostClaim,{
        id:fixtureHelpdeskLostClaim,categoryId:fixtureHelpdeskCategory,categoryLabel:'Fictional recovery category',
        title:'Fictional uncertain claim ticket',body:'Synthetic private claim verification text.',state:'OPEN',
        resolution:null,createdAt:'2026-11-27T09:00:00Z',closedAt:null,revision:0,assignedToMe:false,
      });
      else rows.delete(fixtureHelpdeskLostClaim);
    }else if(request.method!=='GET')return json(405,{});
    const row=fixtureHelpdeskRows.get(fixtureHelpdeskFull).get(fixtureHelpdeskLostClaim);
    return json(200,{armed:fixtureHelpdeskClaimArmed,calls:fixtureHelpdeskClaimCalls,
      recorded:row?{state:row.state,revision:row.revision,assignedToMe:row.assignedToMe}:null});
  }
  if(path.pathname==='/health/staff-helpdesk-messages'){
    if(request.method==='POST'){
      const {mode}=JSON.parse(await read(request));
      if(['normal','lost','twice','closed'].includes(mode))fixtureStaffMessageMode=mode;
    }
    return json(200,fixtureStaffMessageEvents);
  }
  if(path.pathname==='/health/staff-leave-admin')return json(200,fixtureLeaveAdminCalls);
  if(path.pathname==='/health/hostel-roll-call')return hostelAttendanceFixture.health(request,read,json);
  if (path.pathname === '/health/stock-alerts') return stockAlertsFixture.health(json);
  if (await stockCodeLookupFixture.route(path,request,response,read,json)) return;
  if (await staffLibraryInventorySummary.route({ path, request, response, read, json })) return;
  if (await ownRegularTimetable.route({ path, request, response, read, json })) return;
  if (path.pathname === '/health/staff-library-reservations') return staffLibraryReservationsFixture.health(json);
  if (path.pathname === staffLibraryReservationsFixture.handoffTracePath) return staffLibraryReservationsFixture.handoffHealth(json);
  if (path.pathname === '/health/staff-facility-maintenance') return staffMaintenanceFixture.health(json);
  if (path.pathname === '/health/staff-event-capacity') return staffEventCapacityFixture.health(json);
  if (path.pathname === '/health/staff-survey-admin') return staffSurveyAdminFixture.health(json);
  if (path.pathname === '/health/staff-recognition') return staffRecognitionFixture.health(json);
  if (path.pathname === '/health/staff-canteen') return staffCanteenFixture.health(json);
  if (path.pathname === '/health/staff-substitution') return staffSubstitutionFixture.health(json);
  if (path.pathname === '/health/academic-rollover') return academicRolloverFixture.health(json);
  if (path.pathname === '/health/homepage-cms') return homepageCmsFixture.health(json);
  if (path.pathname === '/health/operational-checklist-admin') return checklistAdminFixture.health(json);
  if (path.pathname === '/health/curriculum-objective') return curriculumObjectiveFixture.health(json);
  if (path.pathname === '/health/invoice-integrity') return invoiceIntegrityFixture.health(json);
  if (path.pathname === '/health/fee-issued-reference') return invoiceIntegrityFixture.referenceHealth(request,read,json);
  // Ordinary synthetic control only; ledger requests still require the staff bearer below.
  if (path.pathname === '/health/staff-receipt-finder') {
    if (request.method === 'GET') return json(200, offlineReceiptFinder ?? []);
    if (request.method !== 'POST') return json(405, {});
    const input = JSON.parse(await read(request));
    offlineReceiptFinder = input.enabled === true ? [] : null;
    return json(200, {});
  }
  if (path.pathname === '/health/staff-invoice-continuation') {
    if (request.method === 'GET') return json(200, staffInvoiceReturnFixture ?? {});
    if (request.method !== 'POST') return json(405, {});
    const { mode } = JSON.parse(await read(request));
    if (mode === 'start' && !staffInvoiceReturnFixture) {
      staffInvoiceReturnFixture = { partial: false, listCursors: [], details: 0, ledgerProbes: 0, writes: 0 };
    } else if (mode === 'partial' && staffInvoiceReturnFixture) {
      staffInvoiceReturnFixture.partial = true;
    } else if (mode === 'restore' && staffInvoiceReturnFixture) {
      staffInvoiceReturnFixture.partial = false;
    } else if (mode === 'off') {
      staffInvoiceReturnFixture = null;
    } else return json(400, {});
    return json(200, {});
  }
  if (path.pathname === '/health/staff-terminology') return staffTerminologyFixture.health(json);
  if (path.pathname === '/health/subject-group') return subjectGroupFixture.health(json);
  if (campusDirectoryFixture.health(path.pathname, request.method, json)) return;
  if (path.pathname === '/health/campus-creation-observation') return campusCreationObservationFixture.health(request,read,json);
  if (path.pathname === '/health/admission-document-slot-status-recovery') {
    if (request.method === 'PUT') {
      fixtureSlotStatusRecovery = { unavailable: true, availability: [], lists: [], contentReads: 0, writes: 0 };
    } else if (request.method === 'PATCH' && fixtureSlotStatusRecovery) {
      fixtureSlotStatusRecovery.unavailable = false;
    } else if (request.method === 'DELETE') {
      fixtureSlotStatusRecovery = null;
    } else if (request.method !== 'GET') return json(405, {});
    return json(200, fixtureSlotStatusRecovery);
  }
  if (path.pathname === '/health/admission-document-slot-recovery') {
    if (request.method === 'PUT' || request.method === 'DELETE') {
      fixtureSyntheticDocs.delete(unconfirmedFixtureSlot.id);
      fixtureDocumentSlotRecovery = request.method === 'PUT' ? { writes: 0, lists: [], contentRequests: 0 } : null;
    } else if (request.method !== 'GET') return json(405, {});
    return json(200, fixtureDocumentSlotRecovery);
  }
  if (path.pathname === '/health/admission-document-list-recovery') {
    if (request.method === 'POST') {
      const { unavailable, reset } = JSON.parse(await read(request));
      if (typeof unavailable !== 'boolean' || (reset !== undefined && typeof reset !== 'boolean')) return json(400, {});
      fixtureDocumentListUnavailable = unavailable;
      if (reset) fixtureDocumentListRecoveryReads.length = 0;
    } else if (request.method !== 'GET') return json(405, {});
    return json(200, fixtureDocumentListRecoveryReads);
  }
  if (path.pathname === '/health') return json(200, { ready: true });
  if(path.pathname==='/health/staff-transport-trips')return json(200,fixtureTripEvents);
  if(path.pathname==='/health/staff-announcements')return json(200,staffAnnouncementChanges);
  if(path.pathname==='/health/staff-announcements/draft-navigation'&&request.method==='POST'&&
      request.headers['x-staff-draft-navigation-fixture']==='1'){
    const {mode}=JSON.parse(await read(request));
    if(![null,'confirmed','unconfirmed'].includes(mode))return json(400,{});
    staffDraftNavigationMode=mode;
    return json(200,{mode});
  }
  const announcementReply=path.pathname.match(/^\/health\/staff-announcements\/([0-9a-f-]{36})\/incomplete-publication$/);
  if(announcementReply){
    const [,id]=announcementReply;
    if(request.method==='POST'&&!staffAnnouncementIncompleteReplies.has(id))staffAnnouncementIncompleteReplies.set(id,{attempts:0});
    else if(request.method!=='GET')return json(405,{});
    return json(200,staffAnnouncementIncompleteReplies.get(id)??null);
  }
  if(path.pathname==='/health/transport-supervisor-revoke')return supervisorRevokeFixture.health(request.method,json);
  if(path.pathname==='/health/transport-supervisor'){
    if(request.method==='POST'){
      const {active}=JSON.parse(await read(request));
      if(typeof active!=='boolean')return json(400,{});
      transportScopeGrant=active;
    }
    return json(200,{active:transportScopeGrant});
  }
  if(path.pathname==='/health/staff-transport-assignment')return json(200,fixtureAssignmentEvents);
  if (path.pathname === '/health/transport-staff') {
    if (request.method==='POST') {syntheticTransportArchiveBlocked=!!JSON.parse(await read(request)).blocked;return json(200,{});}
    return json(200,transportStates);
  }
  const learningPublicationReply=path.pathname.match(/^\/health\/staff-learning\/([0-9a-f-]{36})\/incomplete-publication$/);
  if(learningPublicationReply){
    const [,id]=learningPublicationReply;
    const observed=fixtureLearningIncompletePublications.get(id);
    if(request.method==='GET')return observed?json(200,observed):json(404,{});
    if(request.method!=='POST')return json(405,{});
    if(observed)return json(409,{});
    // This opt-in is confined to a new instructor-owned draft made in the loopback fixture.
    const course=[...fixtureLearningRecords].filter(([key])=>key.startsWith(instructorSchool+':'))
      .map(([,courses])=>courses.get(id)).find(Boolean);
    if(!course||course.course.state!=='DRAFT'||course.lessons.length===0)return json(404,{});
    const fault={attempts:0,emitted:false};
    fixtureLearningIncompletePublications.set(id,fault);
    return json(200,fault);
  }
  if (path.pathname === '/health/staff-learning') return json(200, {
    mutations:fixtureLearningMutations, edits:fixtureLearningEdits,
    broadInstructorReads:instructorCalls.filter((entry)=>/\/academic-years(?:\/[0-9a-f-]+\/classes)?$/.test(entry)),
  });
  if (path.pathname === '/health/staff-circulation') return json(200, circulationFixtureLog);
  if (path.pathname === '/health/staff-library-retirement') return json(200, { attempts: ambiguousRetirementWrites });
  if (path.pathname === '/health/school-audit') return json(200, schoolAuditCalls);
  if (path.pathname === '/health/student-homework-feedback') {
    if (request.method === 'POST') {
      const {mode} = JSON.parse(await read(request));
      if (!['released', 'blank', 'absent', 'mismatch', 'unpublished', 'denied'].includes(mode)) return json(400, {});
      studentFeedbackMode = mode;
      return json(200, {});
    }
    return json(200, studentFeedbackCalls);
  }
  if (path.pathname === '/health/family-invoice-detail-recovery') {
    if (request.method === 'PUT') {
      const input = JSON.parse((await read(request)) || '{}');
      if (input.variant !== undefined && !['partial', 'ranged', 'wrong-media'].includes(input.variant)) return json(400, {});
      if (input.target !== undefined && !['invoice', 'ledger', 'point', 'list'].includes(input.target)) return json(400, {});
      familyInvoiceRecovery = { unavailable: true, details: [], lists: 0, receipts: 0, writes: 0 };
      familyInvoiceRecoveryVariant = input.variant ?? null;
      familyInvoiceRecoveryTarget = input.target ?? 'invoice';
      if (familyInvoiceRecoveryTarget === 'list') familyInvoiceRecovery.listQueries = [];
    } else if (request.method === 'PATCH' && familyInvoiceRecovery) {
      familyInvoiceRecovery.unavailable = false;
    } else if (request.method === 'DELETE') {
      familyInvoiceRecovery = null;
      familyInvoiceRecoveryVariant = null;
      familyInvoiceRecoveryTarget = null;
    } else if (request.method !== 'GET') return json(405, {});
    return json(200, familyInvoiceRecovery);
  }
  if (path.pathname === '/health/family-receipts') {
    if (request.method === 'GET') return json(200, familyReceiptCalls);
    if (request.method !== 'POST') return json(405, {});
    const { scenario } = JSON.parse(await read(request));
    if (!['inactive', 'revoked', 'unissued', 'empty', 'receipts'].includes(scenario)) return json(400, {});
    familyReceiptScenario = scenario;
    familyReceiptCalls.length = 0;
    return json(200, { scenario });
  }
  if (path.pathname === '/health/reviewed-attendance') return reviewedAttendanceFixture.health(request,read,json);
  if (path.pathname === '/health/operational-checklist-day') return operationalChecklistDayFixture.health(request,read,json);
  if (path.pathname === '/health/attendance-batch') {
    if (request.method === 'GET') return json(200, { calls: batchFixtureCalls, marks: [...batchFixtureMarks.values()] });
    if (request.method !== 'POST') return json(405, {});
    const changes = JSON.parse(await read(request));
    if (changes.reset) {
      batchFixtureClosed = false; batchFixtureRequiresApproval = false; batchFixtureCalls.length = 0;
      batchFixtureMarks.clear(); batchFixtureAssigned.clear();
    }
    if (changes.external) {
      const studentId = batchFixtureRows[1].studentId;
      batchFixtureMarks.set(studentId, { studentId, status: 'EXCUSED', revision: 1 });
    }
    if (typeof changes.closed === 'boolean') batchFixtureClosed = changes.closed;
    if (typeof changes.approval === 'boolean') batchFixtureRequiresApproval = changes.approval;
    return json(200, { ok: true });
  }
  if (path.pathname === memberLibraryReservationsFixture.tracePath) return memberLibraryReservationsFixture.health(request, read, json);
  if (await memberLibraryReservationsFixture.api(path, request, read, json, response)) return;
  if (path.pathname === '/health/member-library-loans') {
    if (request.method === 'GET') return json(200, memberLoanCalls);
    if (request.method !== 'POST') return json(405, {});
    const body = JSON.parse(await read(request));
    if (![null, 'normal', 'backend-revoked', 'point-open', 'point-partial'].includes(body.mode)) return json(400, {});
    memberLoanMode = body.mode;
    if (body.reset) memberLoanCalls.length = 0;
    return json(200, { mode: memberLoanMode });
  }
  if (path.pathname === '/health/member-library') {
    if (request.method === 'GET') return json(200, memberLibraryCalls);
    if (request.method !== 'POST') return json(405, {});
    const updates = JSON.parse(await read(request));
    if (updates.reset) memberLibraryCalls.length = 0;
    if (updates.enabled === null || typeof updates.enabled === 'boolean') memberLibraryEnabled = updates.enabled;
    return json(200, { enabled: memberLibraryEnabled });
  }
  const ownLoanPoint = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-library\/loans\/([0-9a-f-]{36})$/);
  if (ownLoanPoint && memberLoanMode !== null) {
    const [, tenant, target] = ownLoanPoint;
    if (request.method !== 'GET' || path.search !== '') return json(405, {});
    memberLoanCalls.push({ point: target });
    response.setHeader('Cache-Control', 'no-store');
    if (tenant !== school || memberLibraryEnabled !== true || memberLoanMode === 'backend-revoked' ||
        request.headers.authorization !== 'Bearer ' + studentToken || !studentFixtureAccountActive ||
        target !== memberLoanRows[0].cursor) {
      response.writeHead(404);
      response.end();
      return;
    }
    const { cursor, author, issuedOn, dueOn, returnedOn } = memberLoanRows[0];
    const row = { cursor, title: 'Own synthetic loan', author, issuedOn, dueOn, returnedOn };
    if (memberLoanMode === 'point-partial') response.setHeader('Content-Range', 'bytes 0-12/100');
    if (memberLoanMode === 'point-open') row.returnedOn = null;
    return json(memberLoanMode === 'point-partial' ? 206 : 200, row);
  }
  const linkedLoanPoint = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-library\/loans\/children\/([0-9a-f-]{36})\/([0-9a-f-]{36})$/);
  if (linkedLoanPoint && memberLoanMode !== null) {
    const [, tenant, child, target] = linkedLoanPoint;
    if (request.method !== 'GET' || path.search !== '') return json(405, {});
    memberLoanCalls.push({ child, point: target });
    response.setHeader('Cache-Control', 'no-store');
    const found = memberLoanRows.find((row) => row.cursor === target);
    if (tenant !== school || memberLibraryEnabled !== true || memberLoanMode === 'backend-revoked' ||
        request.headers.authorization !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId || !familyReportLinked || !found) {
      response.writeHead(404);
      response.end();
      return;
    }
    const { cursor, title, author, issuedOn, dueOn, returnedOn } = found;
    const row = { cursor, title, author, issuedOn, dueOn, returnedOn };
    if (memberLoanMode === 'point-partial') response.setHeader('Content-Range', 'bytes 0-12/100');
    if (memberLoanMode === 'point-open') row.returnedOn = null;
    return json(memberLoanMode === 'point-partial' ? 206 : 200, row);
  }
  const memberLoan = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-library\/loans(?:\/children\/([0-9a-f-]+))?$/);
  if (memberLoan && memberLoanMode !== null) {
    const [, tenant, child] = memberLoan;
    if (request.method !== 'GET') return json(405, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    memberLoanCalls.push({ child: child ?? null, after, limit });
    const bearer = request.headers.authorization;
    if (tenant !== school || memberLibraryEnabled !== true || memberLoanMode === 'backend-revoked') return json(404, {});
    if (child ? bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId || !familyReportLinked :
      bearer !== 'Bearer ' + studentToken || !studentFixtureAccountActive) return json(404, {});
    const rows = child ? memberLoanRows : [{ ...memberLoanRows[0], title: 'Own synthetic loan',
      returnedOn: memberLoanMode === 'point-open' ? null : memberLoanRows[0].returnedOn }];
    return json(200, rows.filter((row) => row.cursor > after).slice(0, limit));
  }
  const memberLibrary = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-library(?:\/(capability))?$/);
  if (memberLibrary && memberLibraryEnabled !== null) {
    const [, tenant, capability] = memberLibrary;
    if (request.method !== 'GET') return json(405, {});
    const bearer = request.headers.authorization;
    if (tenant !== school || !memberLibraryEnabled || ![accessToken, familyAccessToken, studentToken].some((token) => bearer === 'Bearer ' + token))
      return json(403, {});
    if (capability) return json(200, { enabled: true });
    const search = path.searchParams.get('search') || '', after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    memberLibraryCalls.push({ search, after, limit });
    const prefix = search.toLowerCase();
    return json(200, memberLibraryRows.filter((row) => row.state === 'PUBLISHED' && row.schoolId === tenant &&
      row.cursor > after && (!prefix || [row.title, row.author, row.isbn].some((item) => item?.toLowerCase().startsWith(prefix)))).slice(0, limit));
  }
  if (path.pathname === '/health/learning-completion') {
    if (request.method === 'GET') return json(200, { calls: learningCompletionCalls, saved: [...learningCompletionSaved.values()], waiting: Boolean(releaseLearningCompletion) });
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset, release } = JSON.parse(await read(request));
    if (!['normal', 'commit-lost', 'hold', 'unavailable', 'wrong-lesson', 'revoked', 'denied-put'].includes(mode)) return json(400, {});
    memberLearningProgressMode = mode;
    if (reset) { learningCompletionCalls.length = 0; learningCompletionSaved.clear(); }
    if (release && releaseLearningCompletion) { releaseLearningCompletion(); releaseLearningCompletion = undefined; }
    return json(200, { mode });
  }
  if (path.pathname === '/health/member-quizzes') {
    if (request.method === 'GET') return json(200, { reads: memberQuizReads, attempts: memberQuizAttempts,
      persisted: persistedMemberQuiz ? 1 : 0 });
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'on', 'lost', 'revoked'].includes(mode)) return json(400, {});
    memberQuizMode = mode;
    if (reset) { memberQuizReads.length = 0; memberQuizAttempts.length = 0; persistedMemberQuiz = null; }
    return json(200, { mode });
  }
  if (await ownCoursePublishedExamsFixture.route({path,request,response,read,json,studentAccountActive:studentFixtureAccountActive})) return;
  if (path.pathname === '/health/member-learning') {
    if (request.method === 'GET') return json(200, memberLearningCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'normal', 'unplaced', 'inactive', 'broken', 'revoked'].includes(mode)) return json(400, {});
    memberLearningMode = mode;
    if (reset) memberLearningCalls.length = 0;
    return json(200, { mode });
  }
  const learningCompletionRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-learning\/(?:children\/([0-9a-f-]+)\/)?courses\/([0-9a-f-]+)\/(progress|first-unmarked-lesson|lessons\/([0-9a-f-]+)\/completion)$/);
  if (learningCompletionRoute && memberLearningMode !== null) {
    const [, tenant, child, courseId, operation, lessonId] = learningCompletionRoute;
    const bearer = request.headers.authorization;
    if (tenant !== school || memberLearningMode === 'inactive') return json(403, {});
    if (memberLearningMode === 'unplaced' || memberLearningMode === 'revoked' || memberLearningProgressMode === 'revoked' ||
        (child ? bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId || !familyReportLinked || !learningFixtureCourses.some(({ id }) => id === courseId) :
          bearer !== 'Bearer ' + studentToken || !studentFixtureAccountActive || fixtureOwnLearning.id !== courseId)) return json(404, {});
    if (operation === 'first-unmarked-lesson') {
      if (child) return json(404, {});
      if (request.method !== 'GET' || path.search) return json(405, {});
      if (memberLearningProgressMode === 'unavailable') return json(503, {});
      const first = fixtureMemberLessons.find(({ id }) => !learningCompletionSaved.has(id));
      response.setHeader('Cache-Control', 'no-store');
      return json(200, first ? { state: 'FIRST_NOT_MARKED', lessonId: first.id, position: first.position } :
        { state: 'ALL_MARKED_COMPLETE', lessonId: null, position: null });
    }
    if (operation === 'progress') {
      if (request.method !== 'GET') return json(405, {});
      if (memberLearningProgressMode === 'unavailable') return json(503, {});
      response.setHeader('Cache-Control', 'no-store');
      const rows = child ? [{ lessonId: fixtureMemberLessons[1].id, completedOn: '2026-11-25' }] :
        fixtureMemberLessons.flatMap(({ id }) => learningCompletionSaved.has(id) ? [learningCompletionSaved.get(id)] : []);
      return json(200, { lessonCount: fixtureMemberLessons.length, completed: memberLearningProgressMode === 'wrong-lesson' ?
        [{ lessonId: learningFixtureId(44), completedOn: '2026-11-25' }] : rows });
    }
    if (request.method !== 'PUT' || child) return json(405, {});
    learningCompletionCalls.push({ courseId, lessonId });
    if (!fixtureMemberLessons.some(({ id }) => id === lessonId) || memberLearningProgressMode === 'denied-put') return json(404, {});
    if (memberLearningProgressMode === 'hold') await new Promise((resolve) => { releaseLearningCompletion = resolve; });
    if (!learningCompletionSaved.has(lessonId))
      learningCompletionSaved.set(lessonId, { lessonId, completedOn: '2026-11-26' });
    if (memberLearningProgressMode === 'commit-lost') return json(503, {});
    return json(200, learningCompletionSaved.get(lessonId));
  }
  const fixtureMemberQuiz = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-learning\/(?:children\/([0-9a-f-]+)\/)?courses\/([0-9a-f-]+)\/(quiz-scores|quizzes)(?:\/([0-9a-f-]+)(?:\/(attempt|score))?)?$/);
  if (fixtureMemberQuiz && memberQuizMode !== null) {
    const [, tenant, child, course, view, quiz, leaf] = fixtureMemberQuiz;
    const bearer = request.headers.authorization;
    if (tenant !== school || memberQuizMode === 'revoked' ||
        (child ? child !== fixtureStudentId || course !== learningFixtureId(1) || bearer !== 'Bearer ' + familyAccessToken
          : course !== learningFixtureId(40) || bearer !== 'Bearer ' + studentToken)) return json(404, {});
    if (child) {
      if (request.method !== 'GET') return json(405, {});
      if (view === 'quiz-scores' && !quiz) {
        memberQuizReads.push('guardian-list');
        return json(200, [{ id: syntheticQuizId, title: 'Fixture linked quiz', score: 2, total: 2 }]);
      }
      if (view === 'quizzes' && quiz === syntheticQuizId && leaf === 'score') {
        memberQuizReads.push('guardian-score');
        return json(200, { score: 2, total: 2, privateAnswerKey: 'must-not-expose-quiz-key' });
      }
      memberQuizReads.push('guardian-paper-request-disallowed');
      return json(404, {});
    }
    if (view !== 'quizzes' || (quiz && quiz !== syntheticQuizId)) return json(404, {});
    if (request.method === 'GET' && !quiz) { memberQuizReads.push('student-list'); return json(200, [syntheticQuizPaper.quiz]); }
    if (request.method === 'GET' && !leaf) { memberQuizReads.push('student-paper'); return json(200, syntheticQuizPaper); }
    if (leaf !== 'attempt') return json(404, {});
    if (request.method === 'GET') { memberQuizReads.push('student-score');
      return persistedMemberQuiz ? json(200, { score: 1, total: 2 }) : json(404, {}); }
    if (request.method !== 'POST') return json(405, {});
    const input = JSON.parse(await read(request));
    memberQuizAttempts.push(input);
    if (!/^[a-f0-9-]{36}$/.test(input.operationId) || JSON.stringify(input.answers) !== JSON.stringify([
        { questionId: syntheticQuizPaper.questions[0].id, choiceIndex: 0 }, { questionId: syntheticQuizPaper.questions[1].id, choiceIndex: 1 },
      ])) return json(400, {});
    if (persistedMemberQuiz && JSON.stringify(input) !== JSON.stringify(persistedMemberQuiz)) return json(409, {});
    const replay = !!persistedMemberQuiz;
    persistedMemberQuiz = input;
    return memberQuizMode === 'lost' ? json(503, {}) : json(replay ? 200 : 201, { score: 1, total: 2 });
  }
  const memberLearningRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-learning\/(capabilities|(?:children\/([0-9a-f-]+)\/)?courses(?:\/([0-9a-f-]+))?)$/);
  if (memberLearningRoute && memberLearningMode !== null) {
    const [, tenant, mode, child, course] = memberLearningRoute;
    if (request.method !== 'GET') return json(405, {});
    const bearer = request.headers.authorization;
    if (mode === 'capabilities') return tenant === school && [familyAccessToken, studentToken, accessToken].some((token) => bearer === 'Bearer ' + token) ?
      json(200, { enabled: memberLearningMode !== 'inactive' }) : json(403, {});
    const limit = Number(path.searchParams.get('limit') || '30'), after = path.searchParams.get('after') || '';
    memberLearningCalls.push({ child: child ?? null, course: course ?? null, after, limit });
    if (tenant !== school || memberLearningMode === 'inactive') return json(403, {});
    if (memberLearningMode === 'revoked' || (child ? bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId || !familyReportLinked :
      bearer !== 'Bearer ' + studentToken || !studentFixtureAccountActive)) return json(404, {});
    const rows = memberLearningMode === 'unplaced' ? [] : child ? learningFixtureCourses : [fixtureOwnLearning];
    if (!course) return json(200, rows.filter(({ id }) => id > after).slice(0, limit));
    const found = rows.find(({ id }) => id === course);
    if (found) response.setHeader('Cache-Control', 'no-store');
    return found ? json(200, { course: found, lessons: memberLearningMode === 'broken' ?
      [fixtureMemberLessons[1], fixtureMemberLessons[0]] : fixtureMemberLessons }) : json(404, {});
  }
  if (path.pathname === '/health/member-transport') {
    if (request.method === 'GET') return json(200, memberTransportCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'normal', 'disabled', 'unassigned', 'link-revoked', 'assignment-revoked'].includes(mode)) return json(400, {});
    memberTransportMode = mode;
    if (reset) memberTransportCalls.length = 0;
    return json(200, { mode });
  }
  const fixtureTransportMember = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-transport\/(capabilities|(?:children\/([0-9a-f-]+)\/)?assignment)$/);
  if (fixtureTransportMember && memberTransportMode !== null) {
    const [, tenant, operation, child] = fixtureTransportMember;
    const bearer = request.headers.authorization;
    if (request.method !== 'GET') return json(405, {});
    if (tenant !== school || ![familyAccessToken, studentToken, accessToken].some((token) => bearer === 'Bearer ' + token))
      return json(403, {});
    if (operation === 'capabilities') return json(200, { enabled: memberTransportMode !== 'disabled' });
    memberTransportCalls.push(child ?? null);
    if (memberTransportMode === 'disabled') return json(403, {});
    if (memberTransportMode === 'unassigned' || memberTransportMode === 'assignment-revoked' || memberTransportMode === 'link-revoked' ||
        (child ? bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId : bearer !== 'Bearer ' + studentToken))
      return json(404, {});
    return json(200, { routeLabel: child ? 'Guardian fixture route' : 'Own fixture route', stopLabel: child ? '<b>Exact stop</b>' : 'Own fixture stop',
      pickup: child ? '06:45' : '08:13', dropOff: child ? '14:22' : null, timezone: 'Asia/Kolkata',
      studentId: fixtureStudentId, routeId: 'must-not-leak-fixture-route', itinerary: 'must-not-leak-fixture-route' });
  }
  if (memberTransportMode !== null && path.pathname === '/api/v1/schools/' + school + '/my-children' &&
      request.headers.authorization === 'Bearer ' + familyAccessToken && request.method === 'GET') {
    const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '50');
    const children = memberTransportMode === 'link-revoked' ? [] :
      [...memberTransportChildren, { studentId: fixtureStudentId, displayName: 'Synthetic Learner' }];
    return json(200, children.filter(({ studentId }) => studentId > after).slice(0, limit));
  }
  if (path.pathname === '/health/member-announcements') {
    if (request.method === 'GET') return json(200, memberNoticeCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'on', 'off', 'withdrawn', 'revoked', 'unavailable', 'long-index-title', 'roster-unavailable'].includes(mode)) return json(400, {});
    memberAnnouncementMode = mode;
    if (reset) memberNoticeCalls.length = 0;
    return json(200, { mode });
  }
  // Simulate unavailable exact roster proof only for the ordinary family used
  // by the announcement fixture. The independent school feed remains readable.
  if (memberAnnouncementMode === 'roster-unavailable' &&
      path.pathname === '/api/v1/schools/' + school + '/my-children' &&
      request.headers.authorization === 'Bearer ' + familyAccessToken &&
      request.method === 'GET' && path.searchParams.get('limit') === '25')
    return json(503, { detail: 'must-not-expose-announcement-roster-fixture' });
  const memberNoticePath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-announcements(?:\/(capabilities|children\/([0-9a-f-]+)))?$/);
  if (memberNoticePath && memberAnnouncementMode !== null) {
    const [, tenant, operation, child] = memberNoticePath;
    const bearer = request.headers.authorization;
    if (request.method !== 'GET') return json(405, {});
    if (tenant !== school || ![familyAccessToken, studentToken, accessToken].some((token) => bearer === 'Bearer ' + token))
      return json(403, {});
    if (operation === 'capabilities') return json(200, { enabled: memberAnnouncementMode !== 'off' });
    const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '40');
    memberNoticeCalls.push({ child: child ?? null, after });
    if (memberAnnouncementMode === 'off') return json(403, {});
    if (child && (bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId || memberAnnouncementMode === 'revoked'))
      return json(404, {});
    if (memberAnnouncementMode === 'unavailable') return json(503, { detail: 'must-not-expose-temporary-fixture' });
    const classTitle = child ? 'Exact child class notice' : bearer === 'Bearer ' + studentToken ? 'Own class notice' : null;
    const notices = memberAnnouncementMode === 'long-index-title'
      ? [{ ...fixtureSchoolNotices[0], title: 'Q'.repeat(160) }, ...fixtureSchoolNotices.slice(1)]
      : fixtureSchoolNotices;
    const rows = classTitle && memberAnnouncementMode !== 'withdrawn' ? [{ ...fixtureClassNotice, title: classTitle }, ...notices] : notices;
    return json(200, rows.filter(({ cursor }) => cursor > after).slice(0, limit));
  }
  if (path.pathname === '/health/member-transport-trips') {
    if (request.method === 'GET') return json(200, memberTransportTripCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'normal', 'off', 'unavailable', 'window-unavailable', 'wrong-day', 'revoked', 'own-proof-unavailable-once'].includes(mode)) return json(400, {});
    memberTransportTripMode = mode;
    if (reset) memberTransportTripCalls.length = 0;
    return json(200, { mode });
  }
  const fixtureTripMember = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-transport\/(capabilities|trip-window|assignment|(?:children\/([0-9a-f-]+)\/)?trips)$/);
  if (fixtureTripMember && memberTransportTripMode !== null) {
    const [, tenant, operation, child] = fixtureTripMember;
    const bearer = request.headers.authorization;
    if (request.method !== 'GET') return json(405, {});
    if (tenant !== school || ![familyAccessToken, studentToken, accessToken].some((token) => bearer === 'Bearer ' + token))
      return json(403, {});
    if (operation === 'capabilities') {
      if (memberTransportTripMode === 'own-proof-unavailable-once' && bearer === 'Bearer ' + studentToken &&
          memberTransportTripCalls.length === 1 && memberTransportTripCalls[0].child === null) {
        // The normal complete own-date read returned before this final scope check.
        memberTransportTripMode = 'normal';
        return json(503, {});
      }
      return json(200, { enabled: memberTransportTripMode !== 'off' });
    }
    const timezone = 'Asia/Kolkata';
    if (memberTransportTripMode === 'off') return json(403, {});
    if (operation === 'trip-window') {
      if (memberTransportTripMode === 'window-unavailable') return json(503, {});
      return json(200, { schoolToday: '2026-11-27', earliestDay: '2026-10-27', timezone });
    }
    if (operation === 'assignment') return bearer === 'Bearer ' + studentToken
      ? json(200, { routeLabel: 'Current fixture route', stopLabel: 'Current fixture stop', pickup: '07:45', dropOff: null, timezone })
      : json(404, {});
    const day = path.searchParams.get('day');
    memberTransportTripCalls.push({ child: child ?? null, day });
    if (!day || day < '2026-10-27' || day > '2026-11-27') return json(400, {});
    if (memberTransportTripMode === 'revoked' ||
      (child ? bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId : bearer !== 'Bearer ' + studentToken))
      return json(404, {});
    if (memberTransportTripMode === 'unavailable') return json(503, {});
    if (day !== '2026-11-25') return json(200, []);
    return json(200, [{ serviceOn: memberTransportTripMode === 'wrong-day' ? '2026-11-24' : day,
      routeLabel: 'Historic fixture route', stopLabel: child ? 'Child recorded stop' : '<b>Old recorded stop</b>',
      direction: child ? 'DROP_OFF' : 'PICKUP', state: child ? 'STARTED' : 'ENDED', attendance: child ? 'UNMARKED' : 'BOARDED',
      scheduledTime: '07:25', timezone, routeId: 'fixture-private-trip-opaque', studentId: fixtureStudentId }]);
  }
  // The revoked transport fixture represents removal of the guardian link itself.
  if (memberTransportTripMode === 'revoked' && path.pathname === '/api/v1/schools/' + school + '/my-children' &&
      request.headers.authorization === 'Bearer ' + familyAccessToken && request.method === 'GET') return json(200, []);
  if (path.pathname === '/health/member-hostel') {
    if (request.method === 'GET') return json(200, memberHostelCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'on', 'off', 'released', 'revoked', 'unavailable'].includes(mode)) return json(400, {});
    memberHostelMode = mode;
    if (reset) memberHostelCalls.length = 0;
    return json(200, { mode });
  }
  const fixtureMemberHostel = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-hostel\/(capabilities|(?:children\/([0-9a-f-]+)\/)?allocation)$/);
  if (fixtureMemberHostel && memberHostelMode !== null) {
    const [, tenant, operation, child] = fixtureMemberHostel;
    const bearer = request.headers.authorization;
    if (request.method !== 'GET') return json(405, {});
    if (tenant !== school || ![familyAccessToken, studentToken, accessToken].some((token) => bearer === 'Bearer ' + token))
      return json(403, {});
    if (operation === 'capabilities') return json(200, { enabled: memberHostelMode !== 'off' });
    memberHostelCalls.push(child ?? null);
    if (memberHostelMode === 'off') return json(403, {});
    if (memberHostelMode === 'released' || memberHostelMode === 'revoked' ||
        (child ? bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId : bearer !== 'Bearer ' + studentToken))
      return json(404, {});
    if (memberHostelMode === 'unavailable') return json(503, {});
    return json(200, { buildingLabel: child ? 'Linked fixture building' : 'Own fixture building',
      roomLabel: child ? '<b>Linked fixture room</b>' : 'Own fixture room', bedCode: child ? 'LINKED_A-2' : 'OWN_BED-1',
      allocatedOn: '2026-11-26', learnerId: fixtureStudentId, roomId: 'must-not-expose-boarding-fixture',
      address: 'must-not-expose-boarding-fixture', roommates: ['must-not-expose-boarding-fixture'] });
  }
  if (memberHostelMode !== null && path.pathname === '/api/v1/schools/' + school + '/my-children' &&
      request.headers.authorization === 'Bearer ' + familyAccessToken && request.method === 'GET') {
    const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '50');
    const children = memberHostelMode === 'revoked' ? [] :
      [...memberHostelChildren, { studentId: fixtureStudentId, displayName: 'Synthetic Learner' }];
    return json(200, children.filter(({ studentId }) => studentId > after).slice(0, limit));
  }
  if (path.pathname === '/health/member-conferences') {
    if (request.method === 'GET') return json(200, { reads: memberConferenceReads, writes: memberConferenceWrites,
      active: memberConferenceActive, transitions: memberConferenceTransitions });
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'on', 'off', 'lost-book', 'lost-cancel', 'conflict', 'revoked', 'ongoing'].includes(mode)) return json(400, {});
    memberConferenceMode = mode;
    if (reset) {
      memberConferenceReads.length = 0; memberConferenceWrites.length = 0; memberConferenceTransitions.length = 0;
      memberConferenceActive = false; memberConferenceEverBooked = false;
    }
    return json(200, { mode });
  }
  const fixtureMemberConference = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-conferences\/(capabilities|children\/([0-9a-f-]+)\/(slots|reservations)(?:\/([0-9a-f-]+)\/(reservation|cancel))?)$/);
  if (fixtureMemberConference && memberConferenceMode !== null) {
    const [, tenant, operation, child, list, item, mutation] = fixtureMemberConference;
    const bearer = request.headers.authorization;
    if (tenant !== school || ![familyAccessToken, studentToken, accessToken].some((token) => bearer === 'Bearer ' + token))
      return json(403, {});
    if (operation === 'capabilities') return request.method === 'GET' ? json(200, { enabled: memberConferenceMode !== 'off' }) : json(405, {});
    if (memberConferenceMode === 'off') return json(403, {});
    if (bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId || memberConferenceMode === 'revoked') return json(404, {});
    const booking = () => ({ ...memberConferenceSlots[0], id: memberConferenceBookingId, active: memberConferenceActive,
      canCancel: memberConferenceActive && memberConferenceMode !== 'ongoing' });
    if (!mutation) {
      if (request.method !== 'GET') return json(405, {});
      const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '40');
      memberConferenceReads.push({ child, list, after, limit });
      const rows = list === 'slots' ? memberConferenceSlots.slice(memberConferenceActive ? 1 : 0) : memberConferenceActive ? [booking()] : [];
      return json(200, rows.filter(({ id }) => id > after).slice(0, limit));
    }
    if (mutation === 'reservation' && list === 'slots' && request.method === 'POST') {
      memberConferenceWrites.push('book');
      if (item !== memberConferenceSlots[0].id || memberConferenceMode === 'conflict') return json(409, {});
      const existing = memberConferenceActive;
      if (!existing) { memberConferenceActive = true; memberConferenceEverBooked = true; memberConferenceTransitions.push('book'); }
      if (memberConferenceMode === 'lost-book') return json(503, {});
      return json(existing ? 200 : 201, booking());
    }
    if (mutation === 'cancel' && list === 'reservations' && request.method === 'PUT') {
      memberConferenceWrites.push('cancel');
      if (item !== memberConferenceBookingId || !memberConferenceEverBooked) return json(404, {});
      if (memberConferenceActive && memberConferenceMode === 'ongoing') return json(409, {});
      if (memberConferenceActive) { memberConferenceActive = false; memberConferenceTransitions.push('cancel'); }
      if (memberConferenceMode === 'lost-cancel') return json(503, {});
      return json(200, booking());
    }
    return json(405, {});
  }
  if (path.pathname === '/health/member-certificates') {
    if (request.method === 'GET') return json(200, memberCertificateReads);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'on', 'off', 'pdf-off', 'bad-pdf', 'withdraw-during-download', 'withdrawn'].includes(mode)) return json(400, {});
    memberCertificateMode = mode;
    if (reset) memberCertificateReads.length = 0;
    return json(200, { mode });
  }
  const fixtureMemberCertificates = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-certificates(?:\/(capabilities|(?:children\/([0-9a-f-]+)(?:\/([0-9a-f-]+))?|([0-9a-f-]+))(?:\/(pdf))?))?$/);
  if (fixtureMemberCertificates && memberCertificateMode !== null) {
    const [, tenant, pathPart, child, childCertificate, selfCertificate, pdf] = fixtureMemberCertificates;
    const bearer = request.headers.authorization;
    if (request.method !== 'GET') return json(405, {});
    if (tenant !== school || ![familyAccessToken, studentToken, accessToken].some((token) => bearer === 'Bearer ' + token))
      return json(403, {});
    if (pathPart === 'capabilities') return json(200, {
      enabled: memberCertificateMode !== 'off', pdfAvailable: !['off', 'pdf-off'].includes(memberCertificateMode),
    });
    if (memberCertificateMode === 'off') return json(403, {});
    if (child ? bearer !== 'Bearer ' + familyAccessToken || child !== fixtureStudentId : bearer !== 'Bearer ' + studentToken)
      return json(404, {});
    const certificate = childCertificate || selfCertificate || null;
    memberCertificateReads.push({ operation: pdf ? 'pdf' : certificate ? 'detail' : 'list', child: child ?? null, certificate });
    if (memberCertificateMode === 'withdrawn') return json(404, {});
    const rows = fixtureMemberCertificateRows.map((row) => ({
      ...row, studentLabel: child ? 'Linked fixture learner' : 'Own fixture learner', studentId: fixtureStudentId,
    }));
    if (!certificate) {
      const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '30');
      return json(200, rows.filter(({ id }) => id > after).slice(0, limit));
    }
    const exact = rows.find(({ id }) => id === certificate);
    if (!exact) return json(404, {});
    if (!pdf) return json(200, exact);
    if (memberCertificateMode === 'pdf-off') return json(503, {});
    if (request.headers.accept !== 'application/pdf') return json(406, {});
    const file = memberCertificateMode === 'bad-pdf' ? Buffer.from('not a PDF even with a PDF content type %%EOF') : exampleReportPdf();
    if (memberCertificateMode === 'withdraw-during-download') memberCertificateMode = 'withdrawn';
    response.writeHead(200, { 'Content-Type': 'application/pdf', 'Content-Length': file.length, 'Cache-Control': 'no-store' });
    response.end(file);
    return;
  }
  if (path.pathname === '/health/member-helpdesk-notes') {
    if (request.method === 'GET') return json(200, memberHelpdeskNotesCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'on', 'ambiguous', 'closing'].includes(mode)) return json(400, {});
    memberHelpdeskNotesMode = mode;
    if (reset) {
      memberHelpdeskNotesCalls.length = 0;
      memberHelpdeskNoteOperations = new Map();
      memberHelpdeskFixtureNotes = Array.from({ length: 25 }, (_, i) => ({
        id: memberHelpdeskFixtureNoteId(i + 1), sequence: i + 1, authorKind: i % 2 ? 'MEMBER' : 'SUPPORT',
        body: 'Synthetic note ' + (i + 1) + '.', createdAt: memberHelpdeskClock, authorSubject: 'fixture-author-private',
      }));
    }
    return json(200, { mode });
  }
  const fixtureMemberHelpdeskNotes = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-helpdesk\/tickets\/([0-9a-f-]+)\/messages$/);
  if (fixtureMemberHelpdeskNotes && memberHelpdeskNotesMode !== null) {
    const [, tenant, ticket] = fixtureMemberHelpdeskNotes;
    if (tenant !== school || memberHelpdeskMode === 'off') return json(403, {});
    if (request.headers.authorization !== 'Bearer ' + accessToken || ticket !== memberHelpdeskOriginal.id) return json(404, {});
    const parent = memberHelpdeskRows.find(({ id }) => id === ticket);
    if (!parent) return json(404, {});
    if (request.method === 'GET') {
      const after = Number(path.searchParams.get('after') || '0'), limit = Number(path.searchParams.get('limit') || '30');
      memberHelpdeskNotesCalls.push({ action: 'read', after });
      return json(200, memberHelpdeskFixtureNotes.filter(({ sequence }) => sequence > after).slice(0, limit));
    }
    if (request.method !== 'POST') return json(405, {});
    const input = JSON.parse(await read(request));
    memberHelpdeskNotesCalls.push({ action: 'append', input });
    if (memberHelpdeskNotesMode === 'closing') {
      Object.assign(parent, { state: 'CANCELLED', revision: parent.revision + 1, closedAt: memberHelpdeskClock });
      memberHelpdeskNotesMode = 'on';
    }
    if (!['OPEN', 'IN_PROGRESS'].includes(parent.state)) return json(409, {});
    if (!/^[0-9a-f-]{36}$/.test(input.operationId || '') || typeof input.body !== 'string') return json(400, {});
    const prior = memberHelpdeskNoteOperations.get(input.operationId);
    if (prior) return prior.body === input.body ? json(200, prior) : json(409, {});
    const sequence = memberHelpdeskFixtureNotes.length + 1;
    const note = { id: memberHelpdeskFixtureNoteId(sequence), sequence, authorKind: 'MEMBER',
      body: input.body, createdAt: memberHelpdeskClock, authorSubject: 'fixture-author-private' };
    memberHelpdeskFixtureNotes.push(note);
    memberHelpdeskNoteOperations.set(input.operationId, note);
    if (memberHelpdeskNotesMode === 'ambiguous') return json(503, {});
    return json(201, note);
  }
  if (path.pathname === '/health/member-helpdesk') {
    if (request.method === 'GET') return json(200, memberHelpdeskCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'off', 'on', 'stale-cancel', 'ambiguous-open'].includes(mode)) return json(400, {});
    memberHelpdeskMode = mode;
    if (reset) {
      memberHelpdeskCalls.length = 0;
      memberHelpdeskRows = [{ ...memberHelpdeskOriginal }];
      memberHelpdeskOperations = new Map();
    }
    return json(200, { mode });
  }
  const fixtureMemberHelpdeskRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-helpdesk\/(capabilities|categories|tickets)(?:\/([0-9a-f-]+)(?:\/(cancellation))?)?$/);
  if (fixtureMemberHelpdeskRoute && memberHelpdeskMode !== null) {
    const [, tenant, part, ticket, cancel] = fixtureMemberHelpdeskRoute;
    const isOwner = request.headers.authorization === 'Bearer ' + accessToken;
    const isNonOwner = request.headers.authorization === 'Bearer ' + studentToken;
    if (tenant !== school || !(isOwner || isNonOwner)) return json(403, {});
    if (part === 'capabilities' && request.method === 'GET' && !ticket) return json(200, { enabled: memberHelpdeskMode !== 'off' });
    if (memberHelpdeskMode === 'off') return json(403, {});
    const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '30');
    if (part === 'categories' && request.method === 'GET' && !ticket) {
      memberHelpdeskCalls.push({ action: 'categories' });
      return json(200, memberHelpdeskCategories.filter(({ id }) => id > after).slice(0, limit));
    }
    if (part !== 'tickets') return json(404, {});
    if (!isOwner) return json(ticket ? 404 : 200, ticket ? {} : []);
    if (!ticket && request.method === 'GET') {
      memberHelpdeskCalls.push({ action: 'list' });
      return json(200, memberHelpdeskRows.filter(({ id }) => id > after).sort((a, b) => a.id.localeCompare(b.id)).slice(0, limit));
    }
    if (!ticket && request.method === 'POST') {
      const input = JSON.parse(await read(request));
      memberHelpdeskCalls.push({ action: 'open', input });
      if (!/^[0-9a-f-]{36}$/.test(input.operationId || '')) return json(400, {});
      const prior = memberHelpdeskOperations.get(input.operationId);
      if (prior) return JSON.stringify(prior.input) === JSON.stringify(input) ? json(200, prior.row) : json(409, {});
      const category = memberHelpdeskCategories.find(({ id }) => id === input.categoryId);
      if (!category) return json(404, {});
      const row = { ...memberHelpdeskOriginal, id: '37a3fd1b-c8d9-4f17-ba75-000000000101',
        categoryId: category.id, categoryLabel: category.label, title: input.title, body: input.body };
      memberHelpdeskRows.push(row);
      memberHelpdeskOperations.set(input.operationId, { input, row });
      if (memberHelpdeskMode === 'ambiguous-open') return json(503, {});
      return json(201, row);
    }
    const row = memberHelpdeskRows.find(({ id }) => id === ticket);
    if (!row) return json(404, {});
    if (!cancel && request.method === 'GET') {
      memberHelpdeskCalls.push({ action: 'detail' });
      return json(200, row);
    }
    if (cancel && request.method === 'PUT') {
      const input = JSON.parse(await read(request));
      memberHelpdeskCalls.push({ action: 'cancel', input });
      if (memberHelpdeskMode === 'stale-cancel') {
        Object.assign(row, { state: 'IN_PROGRESS', revision: row.revision + 1 });
        memberHelpdeskMode = 'on';
      }
      if (row.revision !== input.expectedRevision || !['OPEN', 'IN_PROGRESS'].includes(row.state)) return json(409, {});
      Object.assign(row, { state: 'CANCELLED', closedAt: memberHelpdeskClock, revision: row.revision + 1 });
      return json(200, row);
    }
    return json(405, {});
  }
  if (path.pathname === '/health/my-staff-time') return ownStaffTimeFixture.health(request,read,json);
  if (path.pathname === '/health/graduation') return graduationFixture.health(request,read,json);
  if (path.pathname === '/health/dated-lesson-plan') return datedLessonPlanFixture.health(request,read,json);
  if (path.pathname === '/health/class-activity') return classActivityFixture.health(request,read,json);
  if (path.pathname === '/health/class-participation') return classParticipationFixture.health(request,read,json);
  if (path.pathname === '/health/class-participation-record') return classParticipationRecordFixture.health(request,read,json);
  if (path.pathname === '/health/admissions-setup') return admissionsSetupFixture.health(request,read,json);
  if (path.pathname === '/health/own-conference-schedule') return ownConferenceScheduleFixture.health(request,read,json);
  if (path.pathname === '/health/class-agenda') return classAgendaFixture.health(request,read,json);
  if (path.pathname === '/health/placement-provenance') return placementProvenanceFixture.health(request,read,json);
  if (path.pathname === '/health/workspace-quick-links') return workspaceQuickLinksFixture.health(request,read,json);
  if (path.pathname === '/health/helpdesk-orphan-recovery') return orphanHelpdeskRecoveryFixture.health(request,read,json);
  if (path.pathname === '/health/operational-follow-ups') return operationalFollowUpsFixture.health(request,read,json);
  if (path.pathname === '/health/report-card-source-review') return reportCardSourceReviewFixture.health(request,read,json);
  if (path.pathname === '/health/family-report-availability') return familyReportAvailabilityFixture.health(request,read,json);
  if (path.pathname === '/health/my-staff-leave') {
    if (request.method === 'GET') return json(200, ownStaffLeaveCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset } = JSON.parse(await read(request));
    if (![null, 'off', 'on', 'ambiguous-request', 'stale-withdraw', 'ambiguous-withdraw', 'withdraw-read-unavailable'].includes(mode)) return json(400, {});
    ownStaffLeaveMode = mode;
    if (reset) {
      ownStaffLeaveCalls.length = 0;
      ownStaffLeaveToday = '2026-12-31';
      ownStaffLeaveRows = ownStaffLeaveSeed.map((row) => ({ ...row }));
      ownStaffLeaveOperations = new Map();
    }
    return json(200, { mode });
  }
  const ownStaffLeaveRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(?:staff-leave\/(capabilities)|my-staff-leave\/(categories|requests)(?:\/([0-9a-f-]+|recorded-observation)(?:\/(withdrawal))?)?)$/);
  if (ownStaffLeaveRoute && ownStaffLeaveMode !== null && ownStaffLeaveRoute[1] === school) {
    const [, , cap, part, leave, withdrawal] = ownStaffLeaveRoute;
    const receipt = (status, item) => {
      response.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      response.end(JSON.stringify(item));
    };
    const requester = request.headers.authorization === 'Bearer ' + accessToken;
    const granted = requester && ownStaffLeaveMode !== 'off';
    if (cap && request.method === 'GET') {
      if (!granted && requester) return json(403, {});
      return json(200, { canRequest: granted, canConfigure: false, canReview: false, schoolToday: ownStaffLeaveToday }, { 'Cache-Control': 'no-store' });
    }
    if (!granted) return json(403, {});
    const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '30');
    if (part === 'categories' && request.method === 'GET' && !leave) {
      ownStaffLeaveCalls.push({ action: 'categories' });
      return json(200, ownStaffLeaveCategoryFixture.filter(({ id }) => id > after).slice(0, limit));
    }
    if (part !== 'requests') return json(404, {});
    if (leave==='recorded-observation') {
      if(request.method!=='POST'||withdrawal||path.search)return json(400,{});
      const input=JSON.parse(await read(request));
      ownStaffLeaveCalls.push({action:'observation',input});
      const prior=ownStaffLeaveOperations.get(input.operationId);
      const fields=['operationId','categoryId','startsOn','endsOn'];
      if(Object.keys(input).length!==fields.length||!prior||fields.some(key=>prior.input[key]!==input[key])){
        response.writeHead(404,{'Cache-Control':'no-store'});return response.end();
      }
      const {id,categoryId,categoryLabel,startsOn,endsOn,state,revision}=prior.item;
      return receipt(200,{id,categoryId,categoryLabel,startsOn,endsOn,state,revision});
    }
    if (!leave && request.method === 'GET') {
      ownStaffLeaveCalls.push({ action: 'list' });
      return json(200, ownStaffLeaveRows.filter(({ id }) => id > after).slice(0, limit));
    }
    if (!leave && request.method === 'POST') {
      const input = JSON.parse(await read(request));
      ownStaffLeaveCalls.push({ action: 'request', input });
      if (!/^[0-9a-f-]{36}$/.test(input.operationId || '')) return json(400, {});
      const prior = ownStaffLeaveOperations.get(input.operationId);
      if (prior) return JSON.stringify(prior.input) === JSON.stringify(input) ? receipt(200, prior.item) : json(409, {});
      const category = ownStaffLeaveCategoryFixture.find(({ id }) => id === input.categoryId);
      if (!category) return json(404, {});
      if (!/^\d{4}-\d{2}-\d{2}$/.test(input.startsOn) || !/^\d{4}-\d{2}-\d{2}$/.test(input.endsOn) ||
          input.startsOn < ownStaffLeaveToday || input.endsOn < input.startsOn ||
          Date.parse(input.endsOn) - Date.parse(input.startsOn) > 29 * 86_400_000) return json(400, {});
      const item = { id: '273ac756-11c5-4e45-b553-000000000003', categoryId: category.id, categoryLabel: category.label,
        startsOn: input.startsOn, endsOn: input.endsOn, revision: 0, state: 'PENDING', staffLabel: 'fixture-leave-private-identity' };
      ownStaffLeaveRows.push(item);
      ownStaffLeaveOperations.set(input.operationId, { input, item });
      if (ownStaffLeaveMode === 'ambiguous-request') {
        ownStaffLeaveToday = '2027-01-31';
        return json(503, {});
      }
      return receipt(201, item);
    }
    const item = ownStaffLeaveRows.find(({ id }) => id === leave);
    if (!item) return json(404, {});
    if (!withdrawal && request.method === 'GET') {
      ownStaffLeaveCalls.push({ action: 'detail' });
      if (ownStaffLeaveMode === 'withdraw-read-unavailable' && item.id === ownStaffLeaveSeed[0].id) {
        ownStaffLeaveCalls.push({ action: 'withdrawal-detail-unavailable', status: 503 });
        return json(503, {});
      }
      return receipt(200, item);
    }
    if (withdrawal && request.method === 'PUT') {
      const input = JSON.parse(await read(request));
      ownStaffLeaveCalls.push({ action: 'withdraw', input });
      if (ownStaffLeaveMode === 'stale-withdraw') {
        Object.assign(item, { state: 'APPROVED', revision: item.revision + 1 });
        ownStaffLeaveMode = 'on';
      }
      if (item.state !== 'PENDING' || item.revision !== input.expectedRevision) return json(409, {});
      Object.assign(item, { state: 'WITHDRAWN', revision: item.revision + 1 });
      if (ownStaffLeaveMode === 'ambiguous-withdraw' && item.id === ownStaffLeaveSeed[0].id) {
        ownStaffLeaveMode = 'withdraw-read-unavailable';
        return json(503, {});
      }
      return receipt(200, item);
    }
    return json(405, {});
  }
  if (path.pathname === '/health/stock-register') {
    if (request.method === 'GET') return json(200, stockRegisterCalls);
    if (request.method !== 'POST') return json(405, {});
    const { mode, reset, observationFault } = JSON.parse(await read(request));
    if (![null, 'off', 'read', 'manage', 'both'].includes(mode) ||
        ![undefined, null, 'extra', 'wrong-revision', 'uncached', 'unavailable', 'revoke', 'duplicate', 'wrong-charset', 'noncanonical-revision'].includes(observationFault)) return json(400, {});
    stockRegisterMode = mode;
    stockObservationFault = observationFault ?? null;
    if (reset) {
      stockRegisterCalls.length = 0;
      stockRegisterItems = Array.from({ length: 25 }, (_, i) => ({
        id: fixtureStockItem(i + 1), label: 'Synthetic stock ' + (i + 1), code: 'KIT-' + (i + 1), unitLabel: 'each',
        active: i < 24, quantity: i === 0 ? 25 : 0, revision: i === 0 ? 50 : i === 24 ? 1 : 0,
      }));
      stockRegisterMoves = new Map([[fixtureStockItem(1), Array.from({ length: 25 }, (_, i) => ({
        id: fixtureStockMove(i + 1), itemRevision: (i + 1) * 2, direction: 'RECEIPT', amount: 1,
        previousQuantity: i, resultingQuantity: i + 1, movedOn: '2026-11-27', movedAt: '2026-11-26T20:20:00Z',
        actorSubject: 'stock-actor-private',
      }))]]);
      stockRegisterOperations = new Map();
    }
    return json(200, { mode });
  }
  const fixtureStockRegister = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/inventory\/stock\/(capabilities|items)(?:\/([0-9a-f-]+)(?:\/(label|retirement|movements(?:\/recorded-observation)?))?)?$/);
  if (fixtureStockRegister && stockRegisterMode !== null && fixtureStockRegister[1] === school) {
    const [, , part, id, operation] = fixtureStockRegister;
    if (request.headers.authorization !== 'Bearer ' + accessToken || stockRegisterMode === 'off') return json(403, {});
    const canRead = ['both', 'read'].includes(stockRegisterMode), canManage = ['both', 'manage'].includes(stockRegisterMode);
    if (part === 'capabilities' && request.method === 'GET') {
      return json(200, { canRead, canManage }, { 'Cache-Control': 'no-store' });
    }
    if (part !== 'items') return json(404, {});
    const item = id ? stockRegisterItems.find((row) => row.id === id) : null;
    if (request.method === 'GET') {
      stockRegisterCalls.push({ action: operation === 'movements' ? 'ledger' : id ? 'detail' : 'list' });
      if (!canRead) return json(403, {});
      const after = path.searchParams.get('after') || '', limit = Number(path.searchParams.get('limit') || '30');
      if (!id) return json(200, stockRegisterItems.filter((row) => row.id > after).slice(0, limit));
      if (!item) return json(404, {});
      if (!operation) return json(200, item);
      if (operation === 'movements') {
        const rows = (stockRegisterMoves.get(id) || []).filter((row) => row.itemRevision > Number(after)).slice(0, limit);
        response.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
        response.end(JSON.stringify(rows));
        return;
      }
      return json(404, {});
    }
    if (!canManage) return json(403, {});
    const input = JSON.parse(await read(request));
    const itemReceipt = (row) => ({ id: row.id, revision: row.revision, active: row.active, label: 'fixture-balance-private', quantity: row.quantity });
    if (!id && request.method === 'POST') {
      stockRegisterCalls.push({ action: 'create', input });
      if (stockRegisterItems.some(({ code }) => code === input.code)) return json(409, {});
      const created = { id: fixtureStockItem(26), ...input, active: true, revision: 0, quantity: 0 };
      stockRegisterItems.push(created);
      return json(201, itemReceipt(created));
    }
    if (!item) return json(404, {});
    if (operation === 'movements/recorded-observation' && request.method === 'POST') {
      stockRegisterCalls.push({ action: 'observe', input });
      const prior = stockRegisterOperations.get(input.operationId);
      if (path.search || !prior || prior.item !== id || JSON.stringify(prior.input) !== JSON.stringify(input) ||
          stockObservationFault === 'unavailable') return json(404, {});
      const receipt = { id: prior.receipt.id, itemRevision: prior.receipt.itemRevision };
      if (stockObservationFault === 'duplicate' || stockObservationFault === 'noncanonical-revision') {
        response.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
        response.end(stockObservationFault === 'duplicate'
          ? JSON.stringify(receipt).replace('}', ',"itemRevision":' + receipt.itemRevision + '}')
          : '{"id":' + JSON.stringify(receipt.id) + ',"itemRevision":' + receipt.itemRevision + '.0}');
        return;
      }
      if (stockObservationFault === 'wrong-charset')
        return json(200, receipt, { 'Content-Type': 'application/json; charset=iso-8859-1', 'Cache-Control': 'no-store' });
      if (stockObservationFault === 'extra') receipt.resultingQuantity = 999;
      if (stockObservationFault === 'wrong-revision') receipt.itemRevision++;
      if (stockObservationFault === 'revoke') stockRegisterMode = 'read';
      return json(200, receipt, stockObservationFault === 'uncached' ? {} : { 'Cache-Control': 'no-store' });
    }
    if (operation === 'movements' && request.method === 'POST') {
      stockRegisterCalls.push({ action: 'move', input });
      const prior = stockRegisterOperations.get(input.operationId);
      if (prior) return prior.item === id && JSON.stringify(prior.input) === JSON.stringify(input) ? json(200, prior.receipt) : json(409, {});
      if (!item.active || item.revision !== input.expectedRevision ||
          !Number.isInteger(input.amount) || !['RECEIPT', 'USED'].includes(input.direction)) return json(409, {});
      const delta = input.direction === 'RECEIPT' ? input.amount : -input.amount;
      if (item.quantity + delta < 0 || item.quantity + delta > 1_000_000_000) return json(409, {});
      item.quantity += delta;
      item.revision++;
      const receipt = { id: fixtureStockMove(25 + item.revision), itemRevision: item.revision,
        resultingQuantity: item.quantity, label: 'fixture-balance-private' };
      stockRegisterOperations.set(input.operationId, { item: id, input, receipt });
      return json(input.direction === 'RECEIPT' ? 503 : 201, receipt);
    }
    if (['label', 'retirement'].includes(operation) && request.method === 'PUT') {
      stockRegisterCalls.push({ action: operation === 'label' ? 'rename' : 'retire', input });
      if (!item.active || input.expectedRevision !== item.revision || (operation === 'retirement' && item.quantity !== 0))
        return json(409, {});
      item.revision++;
      if (operation === 'label') item.label = input.label;
      else item.active = false;
      return json(200, itemReceipt(item));
    }
    return json(405, {});
  }
  if (path.pathname === assetRegisterFixture.tracePath) return assetRegisterFixture.health(request, read, json);
  if (await assetRegisterFixture.api(path, request, read, json, response)) return;
  if (path.pathname === facilitiesFixture.tracePath) return facilitiesFixture.health(request, read, json);
  if (await facilitiesFixture.api(path, request, read, json, response)) return;
  if (path.pathname === myFacilityMaintenanceFixture.tracePath) return myFacilityMaintenanceFixture.health(request, read, json);
  if (await myFacilityMaintenanceFixture.api(path, request, read, json)) return;
  if (path.pathname === memberEventRegistrationFixture.tracePath) return memberEventRegistrationFixture.health(request, read, json);
  if (await memberEventRegistrationFixture.api(path, request, read, json, response)) return;
  if (path.pathname === myStaffSurveyFixture.tracePath) return myStaffSurveyFixture.health(request, read, json);
  if (await myStaffSurveyFixture.api(path, request, read, json)) return;
  if (path.pathname === memberRecognitionFixture.tracePath) return memberRecognitionFixture.health(request, read, json);
  if (await memberRecognitionFixture.api(path, request, json)) return;
  if (path.pathname === memberCanteenFixture.tracePath) return memberCanteenFixture.health(request, read, json);
  if (await memberCanteenFixture.api(path, request, json, response)) return;
  if (path.pathname === myTimetableCoverFixture.tracePath) return myTimetableCoverFixture.health(request, read, json);
  if (await myTimetableCoverFixture.api(path, request, read, json, response)) return;
  if (path.pathname === '/health/my-calendar') return json(200, personalCalendarCalls);
  if (path.pathname === '/health/my-calendar-linked-closure') {
    if (request.method === 'POST') {
      const input = JSON.parse(await read(request));
      if (typeof input.enabled !== 'boolean') return json(400, {});
      linkedClosureFixtureEnabled = input.enabled;
      linkedClosureChildReads = 0;
      linkedClosurePointReads = 0;
    } else if (request.method !== 'GET') return json(405, {});
    return json(200, { childReads: linkedClosureChildReads, pointReads: linkedClosurePointReads });
  }
  if (path.pathname === '/health/my-calendar-closure') {
    if (request.method === 'POST') {
      const { mode } = JSON.parse(await read(request));
      if (![null, 'on', 'list-partial', 'point-partial', 'audience-missing'].includes(mode)) return json(400, {});
      if (mode === null || personalClosureMode === null) personalClosurePointReads = 0;
      personalClosureMode = mode;
    } else if (request.method !== 'GET') return json(405, {});
    return json(200, { mode: personalClosureMode, pointReads: personalClosurePointReads });
  }
  if (path.pathname === '/health/calendar-draft-queue') {
    if (request.method === 'GET') return json(200, calendarDraftTrial
      ? { writes: calendarDraftTrial.writes, drafts: calendarDraftTrial.events.length } : {});
    if (request.method !== 'POST') return json(405, {});
    const { mode } = JSON.parse(await read(request));
    if (mode === 'off') {
      if (calendarDraftTrial) {
        calendarDraftTrial.release();
        const known = new Set(calendarDraftTrial.events.map(({ id }) => id));
        calendarRows.set(school, calendarRows.get(school).filter(({ id }) => !known.has(id)));
      }
      calendarDraftTrial = undefined;
    } else if (mode === 'release' && calendarDraftTrial) {
      calendarDraftTrial.release();
    } else if (['confirmed', 'unconfirmed'].includes(mode) && !calendarDraftTrial) {
      let release;
      const firstReply = new Promise(resolve => { release = resolve; });
      calendarDraftTrial = { mode, writes: [], events: [], firstReply, release };
    } else return json(400, {});
    return json(200, {});
  }
  if (path.pathname === '/health/calendar-events') return json(200, { states: calendarChanges, creates: calendarCreates,
    broadInstructorCalls: instructorCalls.filter((path) => /\/academic-years(?:\/[0-9a-f-]+\/classes)?$/.test(path)) });
  if (path.pathname === '/health/attendance-corrections') {
    let mark = attendanceMarks.get(correctionFixtureKey).get(correctionFixtureStudent);
    if (request.method === 'GET') return json(200, path.searchParams.has('decisionAttempts') ? { decisionAttempts: correctionDecisionAttempts } : mark);
    if (request.method !== 'POST') return json(405, {});
    const body = JSON.parse(await read(request));
    if (body.reset === true) { resetCorrections(); return json(200, { reset: true }); }
    if ('readFault' in body) {
      if (body.readFault !== null && !['history', 'marks'].includes(body.readFault)) return json(400, {});
      correctionReadFault = body.readFault;
      return json(200, { readFault: correctionReadFault });
    }
    if ('decisionEnvelope' in body) {
      if (body.decisionEnvelope !== null && body.decisionEnvelope !== 'partial') return json(400, {});
      correctionDecisionEnvelope = body.decisionEnvelope;
      return json(200, { decisionEnvelope: correctionDecisionEnvelope });
    }
    if (!['PRESENT','ABSENT','LATE','EXCUSED'].includes(body.status)) return json(400, {});
    attendanceMarks.get(correctionFixtureKey).set(correctionFixtureStudent, { ...mark, status: body.status, revision: mark.revision + 1 });
    return json(200, { updated: true });
  }
  if (path.pathname === '/health/report-card-drafts') return json(200, reportDraftRequests);
  if (path.pathname === '/health/report-card-schedules') {
    if (request.method === 'GET') return json(200, reportScheduleCalls);
    if (request.method !== 'POST') return json(405, {});
    const { enabled, block } = JSON.parse(await read(request));
    if (typeof enabled === 'boolean') reportSchedulingEnabled = enabled;
    if (block && reviewSchedule?.state === 'PENDING') reviewSchedule = { ...reviewSchedule, state: 'BLOCKED',
      processedAt: new Date().toISOString(), scheduleRevision: reviewSchedule.scheduleRevision + 1 };
    return json(200, { enabled: reportSchedulingEnabled });
  }
  if (path.pathname === '/health/report-card-dual-role-roster') {
    if (request.method === 'GET') return json(200, dualRoleScheduleRoster ?? {});
    if (request.method !== 'POST') return json(405, {});
    const { mode } = JSON.parse(await read(request));
    if (mode === 'temporary' && !dualRoleScheduleRoster) {
      dualRoleScheduleRoster = { unavailable: true, writes: 0 };
    } else if (mode === 'ready' && dualRoleScheduleRoster) {
      dualRoleScheduleRoster.unavailable = false;
    } else if (mode === 'off') {
      dualRoleScheduleRoster = null;
    } else return json(400, {});
    return json(200, {});
  }
  if (path.pathname === '/health/report-card-publisher-roster') {
    if (request.method !== 'POST') return json(405, {});
    const { enabled } = JSON.parse(await read(request));
    if (typeof enabled !== 'boolean') return json(400, {});
    // Independent, read-only pending history for the exact existing publish-only learner.
    publisherRosterSchedule = enabled ? { scheduleRevision: 1, cardVersion: 2, state: 'PENDING',
      publishAt: new Date(Date.now() + 48 * 60 * 60 * 1000).toISOString(), processedAt: null } : null;
    return json(200, { enabled });
  }
  if (path.pathname === '/health/branding-receipt') {
    if (request.method === 'GET') return json(200, brandingReceiptFixture
      ? { writes: brandingReceiptFixture.writes, revision: orchard.brandRevision } : {});
    if (request.method !== 'POST') return json(405, {});
    const { mode } = JSON.parse(await read(request));
    if (mode === 'off') {
      if (brandingReceiptFixture) orchard = brandingReceiptFixture.previous;
      brandingReceiptFixture = undefined;
    } else if (['wrong-name', 'wrong-color'].includes(mode) && !brandingReceiptFixture) {
      brandingReceiptFixture = { mode, previous: orchard, writes: [] };
      orchard = originalOrchard;
    } else return json(400, {});
    return json(200, {});
  }
  if (path.pathname === '/health/exam-mark-decision-check') {
    if (request.method === 'GET') return json(200, examMarkDecisionFixture ?? {});
    if (request.method !== 'POST') return json(405, {});
    const { mode } = JSON.parse(await read(request));
    if (mode === 'arm' && !examMarkDecisionFixture) {
      fixtureMarkExams.push({ ...fixtureMarkExams.find(row => row.tenant === school && row.id === seededMarkExam),
        id: examMarkDecisionId, title: 'Fixture exact decision check', maximumPoints: 30.25 });
      savedMarks.set(examMarkDecisionId, { revision: 2, version: 1, approvedVersion: 1, releasedVersion: null,
        status: 'SCORED', points: 9.75, maximumPoints: 30.25 });
      examMarkDecisionFixture = { exactReads: 0, transitions: [] };
    } else if (mode === 'off') {
      const index = fixtureMarkExams.findIndex(({ id }) => id === examMarkDecisionId);
      if (index !== -1) fixtureMarkExams.splice(index, 1);
      savedMarks.delete(examMarkDecisionId);
      examMarkDecisionFixture = null;
    } else return json(400, {});
    return json(200, {});
  }
  if (path.pathname === '/health/exam-mark-recording-receipt') {
    if (request.method === 'GET') return json(200, teacherMarkReceiptFixture ?? {});
    if (request.method !== 'POST') return json(405, {});
    const { mode } = JSON.parse(await read(request));
    if (mode === 'accepted' && !teacherMarkReceiptFixture) {
      teacherMarkReceiptFixture = { writes: [], transitions: 0, revision: 1 };
    } else if (mode === 'off') {
      teacherMarkReceiptFixture = null;
    } else return json(400, {});
    return json(200, {});
  }
  if (path.pathname === '/health/report-card-review') {
    if (request.method === 'GET') return json(200, { putCalls: reportReviewPutCalls });
    if (request.method !== 'POST') return json(405, {});
    const { currentSources } = JSON.parse(await read(request));
    if (typeof currentSources !== 'boolean') return json(400, {});
    currentReportSources = currentSources;
    return json(200, { currentSources });
  }
  if (path.pathname === '/health/report-card-discovery') return json(200, reportRosterCalls);
  if (path.pathname === '/health/personal-exam-results') {
    if (request.method === 'GET') return json(200, personalResultRequests);
    if (request.method !== 'POST') return json(405, {});
    const { released } = JSON.parse(await read(request));
    if (typeof released !== 'boolean') return json(400, {});
    firstPersonalResultReleased = released;
    return json(200, { released });
  }
  if (path.pathname === '/health/report-pdf') {
    if (request.method === 'GET') return json(200, { requests: reportPdfRequests });
    if (request.method !== 'POST') return json(405, {});
    const { mode } = JSON.parse(await read(request));
    if (!['ok', 'busy', 'bad-magic', 'oversize', 'wrong-type', 'legacy-unmarked', 'public-cache'].includes(mode)) return json(400, {});
    reportPdfMode = mode;
    return json(200, { updated: true });
  }
  if (path.pathname === '/health/family-attendance') {
    if (request.method === 'GET') return json(200, familyAttendanceCalls);
    if (request.method !== 'POST') return json(405, {});
    const { enabled } = JSON.parse(await read(request));
    if (typeof enabled !== 'boolean') return json(400, {});
    familyAttendanceEnabled = enabled;
    return json(200, { enabled });
  }
  if (path.pathname === '/health/family-reports') {
    if (request.method === 'GET') return json(200, familyReportRequests);
    if (request.method !== 'POST') return json(405, {});
    const body = JSON.parse(await read(request));
    if (typeof body.released === 'boolean') familyReportReleased = body.released;
    if (typeof body.linked === 'boolean') familyReportLinked = body.linked;
    if (typeof body.mismatch === 'boolean') familyReportMismatch = body.mismatch;
    if (typeof body.advanceAfterList === 'boolean') guardianReportAdvance = body.advanceAfterList ? 'armed' : 'idle';
    if (typeof body.replacementListOutage === 'boolean' ||
        ['partial', 'ranged', 'empty', 'denied', 'throttled'].includes(body.replacementListOutage))
      guardianReplacementListOutage = body.replacementListOutage;
    if (typeof body.advanceOwnAfterList === 'boolean') ownReportAdvance = body.advanceOwnAfterList ? 'armed' : 'idle';
    if (typeof body.listOutage === 'boolean') familyReportListOutage = body.listOutage;
    if (['normal', 'outage', 'partial', 'ranged', 'sibling-only'].includes(body.linkProof))
      familyReportLinkProof = body.linkProof;
    if (typeof body.crossCheckReview === 'boolean') {
      guardianReviewCrossCheck = body.crossCheckReview
        ? { reviewRevision: 0, approvedVersion: 1, releasedVersion: 1 }
        : null;
    }
    return json(200, { updated: true });
  }
  if (path.pathname === '/health/personal-exams' && request.method === 'POST') {
    const { enabled } = JSON.parse(await read(request));
    if (typeof enabled !== 'boolean') return json(400, {});
    linkedExamCalendarEnabled = enabled;
    return json(200, { enabled });
  }
  if (path.pathname === '/health/platform-invitation') return json(200, { previousUnusedCodeActive, requests: rotationRequests });
  if (path.pathname === '/health/assigned-class-requests') return json(200, instructorCalls);
  if (path.pathname === '/health/role-assignments') return json(200, { active: [...assignments], requests: assignmentRequests, memberRequests });
  if (path.pathname === '/health/homework-draft-readback') {
    const savedKey = school + ':' + draftReadbackWork + ':' + fixtureReviewStudent;
    if (request.method === 'GET') {
      const saved = reviewGrades.get(savedKey);
      return json(200, { mode: homeworkDraftReadback.mode, calls: homeworkDraftReadback.calls, writes: homeworkDraftReadback.writes,
        saved: saved ? { revision: saved.revision, submissionRevision: saved.submissionRevision, published: saved.published } : null });
    }
    if (request.method !== 'POST') return json(405, {});
    const { command } = JSON.parse(await read(request));
    if (command === 'reply') {
      if (homeworkDraftReadback.mode !== 'pending' || !homeworkDraftReadback.reply) return json(409, {});
      homeworkDraftReadback.reply();
      return json(200, { mode: homeworkDraftReadback.mode });
    }
    if (!['arm', 'off'].includes(command)) return json(400, {});
    homeworkDraftReadback.reply?.();
    reviewGrades.delete(savedKey);
    homeworkDraftReadback = { mode: command, calls: [], writes: [], reply: null };
    return json(200, { mode: command });
  }
  if (homeworkDraftReadback.mode !== 'off' && path.pathname.startsWith('/api/v1/') && request.method !== 'GET')
    homeworkDraftReadback.writes.push({ method: request.method, path: path.pathname });
  if (path.pathname === '/health/homework-review' && request.method === 'POST') {
    const { advanceFixtureAnswer } = JSON.parse(await read(request));
    if (advanceFixtureAnswer !== true) return json(400, {});
    reviewAnswers[0] = { ...reviewAnswers[0], answer: 'Fixture revised answer.', revision: reviewAnswers[0].revision + 1 };
    return json(200, { changed: true });
  }
  if (path.pathname === '/health/role-capabilities' && request.method === 'POST') {
    const query = JSON.parse(await read(request));
    if (typeof query.invoiceCapabilityVisible !== 'boolean') return json(400, {});
    invoiceCapabilityVisible = query.invoiceCapabilityVisible;
    return json(200, { invoiceCapabilityVisible });
  }
  if (path.pathname === '/.well-known/openid-configuration') return json(200, {
    issuer, authorization_endpoint: issuer + '/authorize', token_endpoint: issuer + '/token',
    jwks_uri: issuer + '/jwks', end_session_endpoint: issuer + '/end-session',
    response_types_supported: ['code'], subject_types_supported: ['public'],
    grant_types_supported: ['authorization_code'], id_token_signing_alg_values_supported: ['RS256'],
    token_endpoint_auth_methods_supported: ['client_secret_basic'], code_challenge_methods_supported: ['S256'],
  });
  if (path.pathname === '/jwks') return json(200, { keys: [jwk] });
  if (path.pathname === '/authorize') {
    const q = path.searchParams;
    if (q.get('redirect_uri') !== callback || q.get('code_challenge_method') !== 'S256' ||
      !q.get('state') || !q.get('nonce') || !q.get('code_challenge')) return json(400, { error: 'invalid_request' });
    const code = crypto.randomUUID();
    const platform = (request.headers.cookie || '').split(/;\s*/).includes('fixture-operator=enabled');
    const family = (request.headers.cookie || '').split(/;\s*/).includes('fixture-family=enabled');
    const student = (request.headers.cookie || '').split(/;\s*/).includes('fixture-student=enabled');
    const correctionReviewer = (request.headers.cookie || '').split(/;\s*/).includes('fixture-correction-reviewer=enabled');
    const certificateActor=(request.headers.cookie||'').match(/(?:^|;\s*)fixture-certificate-staff=(drafter|reviewer|publisher)(?:;|$)/)?.[1];
    const guardianSwitch = (request.headers.cookie || '').split(/;\s*/).includes(guardianSwitchCookie);
    const programsAuthor = academicProgramsDraftFixture.selected(request);
    const routeServiceDay = routeServiceDayFixture.selected(request);
    const wantsPlacement = admissionPlacementFixture ? admissionPlacementFixture.selected(request) : false;
    if (wantsPlacement === null) return json(400, { error: 'invalid_request' });
    const admissionPlacement = wantsPlacement ? admissionPlacementFixture?.identity()?.token : undefined;
    const checklistHistory = operationalChecklistHistoryFixture ? operationalChecklistHistoryFixture.selected(request) : false;
    if (checklistHistory === null || (checklistHistory && (wantsPlacement || routeServiceDay || guardianSwitch || programsAuthor ||
        platform || family || student || correctionReviewer || certificateActor)))
      return json(400, { error: 'invalid_request' });
    if (wantsPlacement && (!admissionPlacement || routeServiceDay || guardianSwitch || programsAuthor ||
        platform || family || student || correctionReviewer || certificateActor))
      return json(400, { error: 'invalid_request' });
    if (routeServiceDay === null || (routeServiceDay && (guardianSwitch || programsAuthor || platform || family || student || correctionReviewer || certificateActor)))
      return json(400, { error: 'invalid_request' });
    if ((guardianSwitch && programsAuthor) ||
        ((guardianSwitch || programsAuthor) && (platform || family || student || correctionReviewer || certificateActor)))
      return json(400, { error: 'invalid_request' });
    const canteenArchive = staffCanteenArchive?.selected(request);
    if (canteenArchive === null || (canteenArchive && (checklistHistory || wantsPlacement || routeServiceDay || guardianSwitch || programsAuthor ||
        platform || family || student || correctionReviewer || certificateActor))) return json(400, { error: 'invalid_request' });
    const tenantProfile = profileWorkspaces.selected(request);
    if (tenantProfile === null || (tenantProfile && (platform || family || student || correctionReviewer ||
        certificateActor || guardianSwitch || programsAuthor || routeServiceDay || admissionPlacement || checklistHistory || canteenArchive)))
      return json(400, { error: 'invalid_request' });
    const programsPublisher=academicProgramsPublicationFixture.selected(request);
    if(programsPublisher&&(tenantProfile||platform||family||student||correctionReviewer||certificateActor||
      guardianSwitch||programsAuthor||routeServiceDay||admissionPlacement||checklistHistory||canteenArchive))
      return json(400,{error:'invalid_request'});
    const institutionProfileActor=institutionProfileObservation.selected(request);
    if(institutionProfileActor===null||(institutionProfileActor&&(tenantProfile||programsPublisher||platform||family||student||correctionReviewer||
      certificateActor||guardianSwitch||programsAuthor||routeServiceDay||admissionPlacement||checklistHistory||canteenArchive)))
      return json(400,{error:'invalid_request'});
    codes.set(code, { programsPublisher, tenantProfile, institutionProfileActor, nonce: q.get('nonce'), challenge: q.get('code_challenge'), platform, family, student, correctionReviewer, certificateActor, guardianSwitch, programsAuthor, routeServiceDay, admissionPlacement, checklistHistory, canteenArchive });
    return go(callback + '?' + new URLSearchParams({ code, state: q.get('state') }));
  }
  if (path.pathname === '/token') {
    const rawBasic = request.headers.authorization;
    const [client, secret] = rawBasic?.startsWith('Basic ') ?
      Buffer.from(rawBasic.slice(6), 'base64').toString().split(':') : [];
    if (decodeURIComponent(client) !== 'fixture' || decodeURIComponent(secret) !== 'non-secret-test-value') {
      return json(401, { error: 'invalid_client' });
    }
    const body = new URLSearchParams(await read(request));
    const code = body.get('code');
    const details = codes.get(code);
    codes.delete(code);
    if (!details || body.get('redirect_uri') !== callback || createHash('sha256').update(body.get('code_verifier') || '').digest('base64url') !== details.challenge) {
      return json(400, { error: 'invalid_grant' });
    }
    const routeServiceMember = routeServiceDayFixture.identity(details.routeServiceDay);
    const checklistHistoryMember = operationalChecklistHistoryFixture?.identity(details.checklistHistory);
    if (details.checklistHistory && !checklistHistoryMember) return json(400, { error: 'invalid_grant' });
    const placementMember = details.admissionPlacement ? admissionPlacementFixture?.identity() : null;
    if (details.admissionPlacement && placementMember?.token !== details.admissionPlacement)
      return json(400, { error: 'invalid_grant' });
    const canteenArchiveMember = staffCanteenArchive?.identity(details.canteenArchive);
    if (details.canteenArchive && !canteenArchiveMember) return json(400, { error: 'invalid_grant' });
    const profileMember = profileWorkspaces.identity(details.tenantProfile);
    const institutionProfileMember=institutionProfileObservation.identity(details.institutionProfileActor);
    if(details.institutionProfileActor&&!institutionProfileMember)return json(400,{error:'invalid_grant'});
    const idToken = await new SignJWT({ nonce: details.nonce })
      .setProtectedHeader({ alg: 'RS256', kid: jwk.kid }).setAudience('fixture').setIssuer(issuer)
      .setSubject(institutionProfileMember ? institutionProfileMember.subject : profileMember ? profileMember.subject : canteenArchiveMember ? canteenArchiveMember.subject : checklistHistoryMember ? checklistHistoryMember.subject : placementMember ? placementMember.subject : routeServiceMember ? routeServiceMember.subject : details.programsPublisher ? academicProgramsPublicationFixture.subject : details.programsAuthor ? academicProgramsDraftFixture.subject : details.guardianSwitch ? 'synthetic-guardian-switch' : details.platform ? 'synthetic-platform-operator' : details.family ? 'synthetic-family' : details.student ? 'synthetic-student' : details.correctionReviewer ? 'synthetic-correction-reviewer' : details.certificateActor ? 'synthetic-certificate-'+details.certificateActor : 'synthetic-staff').setIssuedAt().setExpirationTime('5m').sign(privateKey);
    return json(200, { access_token: institutionProfileMember ? institutionProfileMember.token : profileMember ? profileMember.token : canteenArchiveMember ? canteenArchiveMember.token : checklistHistoryMember ? checklistHistoryMember.token : placementMember ? placementMember.token : routeServiceMember ? routeServiceMember.token : details.programsPublisher ? academicProgramsPublicationFixture.accessToken : details.programsAuthor ? academicProgramsDraftFixture.accessToken : details.guardianSwitch ? guardianSwitchToken : details.platform ? platformToken : details.family ? familyAccessToken : details.student ? studentToken : details.correctionReviewer ? correctionReviewerToken : details.certificateActor ? fixtureCertificateStaffTokens[details.certificateActor] : accessToken, token_type: 'Bearer', expires_in: 300, id_token: idToken });
  }
  if (path.pathname === '/end-session') return go(origin + '/workspace');
  if (await academicProgramsPublicationFixture.api(path,request,response,read,json)) return;
  if (await academicProgramsDraftFixture.api(path,request,response,read,json)) return;
  if (path.pathname === '/health/public-school-homepage') return publicSchoolHomepageFixture.health(request,read,json);
  if (applicantVerifiedStatusBookmarkFixture.handle({path,request,response,json,origin,accessToken,familyAccessToken})) return;
  if (path.pathname === '/health/applicant-cancellation') return applicantCancellationFixture.health(request,read,json);
  if (await applicantCancellationFixture.handle({path,request,response,json,read,accessToken})) return;
  if (path.pathname === '/health/applicant-submission-focus') return applicantSubmissionFocusFixture.health(request,json);
  if (path.pathname === '/health/staff-admission-decision') return staffAdmissionDecisionFixture.health(request,json);
  if (await applicantSubmissionFocusFixture.handle({path,request,json,read,accessToken})) return;
  if (publicSchoolHomepageFixture.handle({path,request,json,orchard})) return;
  if (path.pathname === '/api/v1/public/schools/orchard') {
    const { publicEnabled, brandRevision: _revision, ...publicBrand } = orchard;
    return publicEnabled ? json(200, publicBrand) : json(404, {});
  }
  if (path.pathname === '/api/v1/public/schools/summit') {
    return json(200, { slug: 'summit', displayName: 'Summit Academy', brandColor: '#EFE8AA', timezone: 'America/New_York', locale: 'en-US' });
  }
  if (path.pathname.startsWith('/api/v1/public/schools/')) return json(404, {});
  const platform = request.headers.authorization === 'Bearer ' + platformToken;
  if (path.pathname === '/api/v1/platform/access') return platform && request.method === 'GET' ? json(200, { canProvision: true }) : json(403, {});
  if (path.pathname === '/api/v1/platform/schools') {
    if (!platform) return json(403, {});
    if (request.method !== 'POST') return json(405, {});
    const { slug, displayName, ownerEmail, timezone, locale, brandColor } = JSON.parse(await read(request));
    if (platformSchools.has(slug)) return json(409, {});
    if (ownerEmail !== 'owner.fixture@example.test' || timezone !== 'Asia/Kolkata' || locale !== 'en-IN' || brandColor !== '#385347') return json(400, {});
    platformSchools.add(slug);
    response.setHeader('Cache-Control', 'no-store');
    return json(201, { id: '56a96001-6125-4a35-9b90-103856790a37', slug, displayName, publicEnabled: false,
      ownerInvitation: { id: '72715310-0102-4a79-af92-9707c34ab893', expiresAt: '2026-11-27T13:15:00Z', token: 'Z'.repeat(43) } });
  }
  const rotation = path.pathname.match(/^\/api\/v1\/platform\/schools\/([0-9a-f-]+)\/owner-invites\/rotate$/);
  if (rotation) {
    if (!platform) return json(403, {});
    if (request.method !== 'POST') return json(405, {});
    rotationRequests++;
    const [, schoolId] = rotation;
    if (schoolId === '177ccd97-bbb6-4e59-8545-bc1fa392ad70') return json(409, {});
    if (schoolId !== 'a939faa8-5756-438d-906b-74bf3fc2160e') return json(404, {});
    const { email } = JSON.parse(await read(request));
    if (email !== 'owner.fixture@example.test') return json(400, {});
    previousUnusedCodeActive = false;
    response.setHeader('Cache-Control', 'no-store');
    return json(201, { id: '5cf4c4fe-4761-4e36-a085-d50857b1dfbb', expiresAt: '2026-11-27T13:15:00Z', token: 'R'.repeat(43) });
  }
  if (platform && path.pathname === '/api/v1/me/schools') return json(200, []);
  const student = request.headers.authorization === 'Bearer ' + studentToken;
  if (student && path.pathname === '/api/v1/me/schools')
    return json(200, [{ id: school, slug: 'orchard', displayName: orchard.displayName, permissions: [] }]);
  if (await learnerDayTimetable.route({ path, request, response, read, json, school, student })) return;
  const studentIdentityPath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-student$/);
  if (studentIdentityPath) {
    if (!student || studentIdentityPath[1] !== school) return json(404, {});
    if (request.method !== 'GET') return json(405, {});
    return json(200, { displayName: 'Fixture Student', studentNumber: 'Hidden student number' });
  }
  const studentFeedbackPath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-student-homework\/([0-9a-f-]+)\/feedback$/);
  if (studentFeedbackPath) {
    studentFeedbackCalls.push({method: request.method, school: studentFeedbackPath[1], work: studentFeedbackPath[2]});
    if (request.method !== 'GET') return json(405, {});
    if (!student || studentFeedbackPath[1] !== school) return json(403, {});
    const work = studentFeedbackPath[2];
    if (homeworkLifecycle && work !== studentFeedbackAssignment) {
      const assignment = lifecycleStudentAssignments().some(({ id }) => id === work);
      const current = studentAnswers.get(work);
      const feedback = reviewGrades.get(school + ':' + work + ':' + fixtureStudentId);
      return assignment && feedback?.published && current?.revision === feedback.submissionRevision
        ? json(200, feedback) : json(404, {});
    }
    if (work !== studentFeedbackAssignment) return json(403, {});
    const current = studentAnswers.get(studentFeedbackAssignment);
    if (studentFeedbackMode === 'denied') return json(403, {});
    if (!current || studentFeedbackMode === 'absent') return json(404, {});
    return json(200, { submissionRevision: current.revision + (studentFeedbackMode === 'mismatch' ? 1 : 0), score: 0, maxScore: 10,
      comment: studentFeedbackMode === 'blank' ? '' : '<em>Fictional teacher feedback</em>\nUse one clearer detail.',
      published: studentFeedbackMode !== 'unpublished', revision: 2, gradedAt: '2026-11-26T09:20:00Z',
      staffSubject: 'never-expose-fixture-staff-identity' });
  }
  const studentHomeworkPath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-student-homework(?:\/([0-9a-f-]+)\/submission)?$/);
  if (studentHomeworkPath) {
    const [, tenant, work] = studentHomeworkPath;
    if (!student || tenant !== school) return json(403, {});
    if (!work) {
      if (request.method !== 'GET') return json(405, {});
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      const eligible = homeworkLifecycle ? [...studentAssignments, ...lifecycleStudentAssignments()]
        .sort((a,b) => a.id.localeCompare(b.id)) : studentAssignments;
      const visible = eligible.filter(({ id }) => id > after).slice(0, limit);
      return json(200, visible.map((row) => ({ ...row, submissionRevision: studentAnswers.get(row.id)?.revision ?? null })));
    }
    const assignment = [...studentAssignments, ...lifecycleStudentAssignments()].find(({ id }) => id === work);
    if (!assignment) return json(404, {});
    const current = studentAnswers.get(work);
    if (request.method === 'GET') return current ? json(200, current) : json(404, {});
    if (request.method !== 'PUT') return json(405, {});
    const input = JSON.parse(await read(request));
    if (typeof input.answer !== 'string' || !input.answer.trim() || input.answer.length > 4000 ||
        !Number.isSafeInteger(input.expectedRevision) || input.expectedRevision < 0) return json(400, {});
    if (assignment.dueOn < '2026-01-01') return json(422, {});
    const revision = current?.revision ?? 0;
    if (revision !== input.expectedRevision) return json(409, {});
    const saved = { answer: input.answer.trim(), revision: revision + 1, submittedAt: '2026-11-26T09:00:00Z' };
    studentAnswers.set(work, saved);
    return json(200, saved);
  }
  const family = request.headers.authorization === 'Bearer ' + familyAccessToken;
  if (familyReportAvailabilityFixture.handle({path,request,response,json,school,childId:fixtureStudentId,student,family,
      linked:familyReportLinked,isActive:studentFixtureAccountActive})) return;
  const familyAttendancePath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-attendance(?:\/children\/([0-9a-f-]+))?$/);
  if (familyAttendancePath) {
    const [, tenant, child] = familyAttendancePath;
    if (tenant !== school || (child ? !family || !familyReportLinked || child !== fixtureStudentId : !student))
      return json(404, {});
    if (!familyAttendanceEnabled) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    const from = path.searchParams.get('from'), to = path.searchParams.get('to'), after = path.searchParams.get('after');
    if (!from || !to || from > to || Date.parse(to) - Date.parse(from) > 366 * 86400000) return json(400, {});
    familyAttendanceCalls.push({ from, to, after, scope: child ? 'linked' : 'self' });
    const visible = child ? familyAttendanceRows : [{...familyAttendanceRows[0], yearLabel: 'Own student cohort', status: 'PRESENT'}];
    const page = visible.filter((row) => row.date >= from && row.date <= to && (!after || row.cursor < after))
      .slice(0, Number(path.searchParams.get('limit') || '50'));
    response.setHeader('Cache-Control', 'no-store');
    return json(200, page.map((entry) => ({...entry, administrativeReason: 'Unnecessary private fixture reason', studentId: fixtureStudentId})));
  }

  const personalClosureRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-calendar\/closures\/([0-9a-f-]+)$/);
  if (personalClosureRoute && personalClosureMode !== null) {
    response.setHeader('Cache-Control', 'no-store');
    const [, tenant, id] = personalClosureRoute;
    if (!student || tenant !== school || id !== personalSchoolClosure.id || path.search) {
      response.writeHead(404);
      response.end();
      return;
    }
    if (request.method !== 'GET') return json(405, {});
    personalClosurePointReads++;
    const { startsOn, endsOn } = personalSchoolClosure;
    if (personalClosureMode === 'point-partial') response.setHeader('Content-Range', 'items 0-0/2');
    return json(personalClosureMode === 'point-partial' ? 206 : 200, { id, startsOn, endsOn, scope: 'SCHOOL_WIDE' });
  }
  const linkedClosurePoint = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-calendar\/children\/([0-9a-f-]+)\/closures\/([0-9a-f-]+)$/);
  if (linkedClosureFixtureEnabled && linkedClosurePoint) {
    const [, tenant, child, id] = linkedClosurePoint;
    const closure = personalCalendarRows.find((row) => row.title === 'Linked class closure');
    if (request.method !== 'GET') return json(405, {});
    response.setHeader('Cache-Control', 'no-store');
    if (!family || tenant !== school || id !== closure.id || path.search) return json(404, {});
    linkedClosurePointReads++;
    if (child !== linkedClosureChildA) return json(404, {});
    return json(200, { id, startsOn: closure.startsOn, endsOn: closure.endsOn, scope: 'RECORDED_CLASS' });
  }
  const personalCalendarRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-calendar$/);
  if (personalCalendarRoute) {
    const [, tenant] = personalCalendarRoute;
    const staff = request.headers.authorization === 'Bearer ' + accessToken;
    if (!(staff && [school, instructorSchool].includes(tenant)) && !((student || family) && tenant === school)) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    const from = path.searchParams.get('from');
    const to = path.searchParams.get('to');
    const after = path.searchParams.get('after') || '';
    if (!from || !to || from > to || Date.parse(to) - Date.parse(from) > 366 * 86400000) return json(400, {});
    personalCalendarCalls.push({ tenant, from, to, after });
    const source = personalClosureMode === null ? personalCalendarRows : [...personalCalendarRows, personalSchoolClosure];
    if (student && tenant === school && personalClosureMode === 'audience-missing') source.push({
      ...personalSchoolClosure, id: '23abc421-2590-4820-bb81-000000000002',
      title: 'Recorded closure with missing audience', classLabel: undefined,
    });
    const visible = source.filter((row) => row.tenant === tenant && row.state === 'PUBLISHED' && row.id > after &&
      row.startsOn <= to && row.endsOn >= from && (row.scope === 'school' ||
        (row.scope === 'linked' && (student || family)) || (row.scope === 'assigned' && staff && tenant === instructorSchool)));
    const partial = student && personalClosureMode === 'list-partial';
    if (partial) response.setHeader('Content-Range', 'items 0-23/25');
    return json(partial ? 206 : 200, visible.sort((a,b) => a.id.localeCompare(b.id)).slice(0, Number(path.searchParams.get('limit') || '50'))
      .map(({ tenant: _tenant, scope: _scope, ...row }) => ({ ...row, studentEmail: 'private-calendar-fixture@example.test' })));
  }

  const familyReportList = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-report-cards(?:\/children\/([0-9a-f-]+))?$/);
  const reportPdfRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/my-report-card(?:\/children\/([0-9a-f-]+))?\/pdf$/);
  if (reportPdfRoute) {
    reportPdfRequests++;
    const [, tenant, year, term, child] = reportPdfRoute;
    if (request.method !== 'GET' || request.headers.accept !== 'application/pdf') return json(405, {});
    if (tenant !== school || !familyReportReleased || (child ? !family || !familyReportLinked || child !== fixtureStudentId : !student))
      return json(404, {});
    const card = fixtureFamilyReports.find((row) => row.yearId === year && row.termId === term);
    if (!card || String(currentFixtureFamilyReport(card, child).version) !== path.searchParams.get('version')) return json(404, {});
    const cursorHeader = request.headers['x-eduverse-report-cursor'];
    const versionHeader = request.headers['x-eduverse-report-version'];
    const exact = child && (cursorHeader !== undefined || versionHeader !== undefined);
    if (exact && (cursorHeader !== card.cursor || versionHeader !== path.searchParams.get('version'))) return json(404, {});
    if (reportPdfMode === 'busy') return json(503, {});
    const blob = reportPdfMode === 'bad-magic' ? Buffer.from('malformed image document %%EOF\n') :
      reportPdfMode === 'oversize' ? Buffer.alloc(3_000_001) : exampleReportPdf();
    response.writeHead(200, {
      'Content-Type': reportPdfMode === 'wrong-type' ? 'text/html' : 'application/pdf',
      'Content-Length': blob.length, 'Cache-Control': reportPdfMode === 'public-cache' ? 'public, no-store' : 'no-store',
      ...(exact && reportPdfMode !== 'legacy-unmarked' ? {'X-Eduverse-Report-Selection': 'exact-v1'} : {}),
    });
    response.end(blob);
    return;
  }
  const familyReportDetail = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/my-report-card(?:\/children\/([0-9a-f-]+))?(?:\/(exact))?$/);
  if (familyReportList || familyReportDetail) {
    const detail = Boolean(familyReportDetail);
    const [, tenant, yearOrChild, term, detailChild, exact] = familyReportDetail || familyReportList;
    const linkedChild = detail ? detailChild : yearOrChild;
    familyReportRequests.push({ detail, linkedChild: linkedChild ?? null, term: term ?? null, ...(exact ? { exact: true } : {}) });
    if (request.method !== 'GET') return json(405, {});
    if (tenant !== school || (linkedChild
      ? !family || !familyReportLinked || linkedChild !== (guardianReviewCrossCheck ? reportReviewStudent : fixtureStudentId)
      : !student)) return json(404, {});
    response.setHeader('Cache-Control', 'no-store');
    const cursor = exact ? request.headersDistinct['x-eduverse-report-cursor'] : undefined;
    const versionHeader = exact ? request.headersDistinct['x-eduverse-report-version'] : undefined;
    if (exact && (path.search || cursor?.length !== 1 || versionHeader?.length !== 1 ||
        !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(cursor[0]) ||
        !/^[1-9][0-9]{0,15}$/.test(versionHeader[0]) || !Number.isSafeInteger(Number(versionHeader[0]))))
      return json(400, {});
    const matchesExact = (id, version) => !exact || (cursor[0] === id && versionHeader[0] === String(version));
    if (guardianReviewCrossCheck && linkedChild === reportReviewStudent) {
      const version = guardianReviewCrossCheck.releasedVersion;
      const row = {
        cursor: guardianReviewId, yearId: seedYear, termId: draftTerms.id,
        termLabel: draftTerms.termLabel, templateLabel: draftTemplate.label, version,
      };
      if (!detail) {
        const after = path.searchParams.get('after') || '';
        return json(200, version != null && row.cursor > after ? [row] : []);
      }
      if (yearOrChild !== seedYear || term !== draftTerms.id || version == null || !matchesExact(row.cursor, version))
        return json(404, {});
      return json(200, {
        version, studentName: 'Synthetic review learner', classLabel: 'Grade 1', section: 'A',
        termLabel: row.termLabel, templateLabel: row.templateLabel, sections: draftTemplate.sections,
        exams: [], attendance: [],
        teacherRemarks: version === 1 ? guardianPriorRemarks : guardianSuccessorRemarks,
        principalRemarks: null,
      });
    }
    if (!detail) {
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      // Failure injection covers only the existing fixture guardian's second report page,
      // after the ordinary tenant/learner/method checks above.
      if (linkedChild && familyReportListOutage && after === fixtureFamilyReports[19].cursor) {
        familyReportRequests.at(-1).unavailableAfter = after;
        return json(503, { error: 'Synthetic hidden report-list cause' });
      }
      // Fault only the authorized first-page recheck after the release has advanced.
      if (linkedChild && guardianReplacementListOutage && guardianReportAdvance === 'advanced' && !after) {
        if (typeof guardianReplacementListOutage === 'string') {
          const mode = guardianReplacementListOutage;
          familyReportRequests.at(-1).replacementRecheck = mode;
          if (mode === 'throttled') return json(429, { error: 'Synthetic hidden replacement recheck cause' });
          if (mode === 'denied') return json(404, {});
          if (mode === 'empty') return json(200, []);
          if (mode === 'ranged') response.setHeader('Content-Range', 'items 0-0/2');
          return json(mode === 'partial' ? 206 : 200,
            fixtureFamilyReports.slice(0, 1).map(row => currentFixtureFamilyReport(row, linkedChild)));
        }
        familyReportRequests.at(-1).replacementRecheckUnavailable = true;
        return json(503, { error: 'Synthetic hidden replacement recheck cause' });
      }
      const rows = familyReportReleased ? fixtureFamilyReports.filter(({cursor}) => cursor > after).slice(0, limit) : [];
      const snapshot = rows.map((row) => currentFixtureFamilyReport(row, linkedChild));
      // Keep the first authorized guardian response on the old release. Advance only this exact card
      // for subsequent reads once the response snapshot containing it has been built.
      if (linkedChild && guardianReportAdvance === 'armed' && rows.some(({cursor}) => cursor === fixtureFamilyReports[0].cursor))
        guardianReportAdvance = 'advanced';
      if (!linkedChild && ownReportAdvance === 'armed' && rows.some(({cursor}) => cursor === fixtureFamilyReports[0].cursor))
        ownReportAdvance = 'advanced'; // The previous own summary may race the new exact pointer.
      return json(200, snapshot);
    }
    const selected = familyReportReleased ? fixtureFamilyReports.find((row) => row.yearId === yearOrChild && row.termId === term) : null;
    if (!selected) return json(404, {});
    const current = currentFixtureFamilyReport(selected, linkedChild);
    if (!matchesExact(current.cursor, current.version)) return json(404, {});
    return json(200, {
      // Deliberately violate an otherwise confirmed guardian detail contract.
      // The app must reject the unexpected successful body without reproof.
      version: linkedChild && familyReportMismatch ? current.version + 1 : current.version,
      studentName: linkedChild ? 'Synthetic Learner' : 'Fixture Student',
      classLabel: 'Grade 1', section: 'A', termLabel: selected.termLabel, templateLabel: selected.templateLabel,
      sections: [{ kind: 'TEACHER_REMARKS', heading: 'Teacher note' },
        { kind: 'EXAM_RESULTS', heading: 'Released examination results' }, { kind: 'ATTENDANCE_SUMMARY', heading: 'Attendance tally' }],
      exams: [{ examTitle: 'Fixture report exam', subjectLabel: 'Math', status: 'SCORED', points: 8.25, maximumPoints: 10, gradeLabel: 'A' }],
      attendance: [{ status: 'PRESENT', recordedDays: 8 }], teacherRemarks: '<strong>Literal comment</strong>\nNo markup should run.',
      guardianEmail: 'private-fixture-report@example.test',
    });
  }
  const privateResult = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-exams\/([0-9a-f-]+)(?:\/children\/([0-9a-f-]+))?\/result$/);
  if (privateResult) {
    const [, tenant, exam, child] = privateResult;
    personalResultRequests.push(child ? { exam, child } : { exam });
    if (request.method !== 'GET') return json(405, {});
    if (tenant !== school || !linkedExamCalendarEnabled || (child ? !family || child !== fixtureStudentId : !student)) return json(404, {});
    response.setHeader('Cache-Control', 'no-store');
    if (exam === linkedExamFixture[0].id && firstPersonalResultReleased) return json(200, child ?
      { version: 2, status: 'SCORED', points: 9.05, maximumPoints: 10, gradeLabel: 'A1', studentId: child } :
      { version: 1, status: 'SCORED', points: 8.1, maximumPoints: 10, draft: 'Hidden draft mark' });
    if (exam === linkedExamFixture[1].id && !child) return json(200, { version: 1, status: 'ABSENT', points: null, maximumPoints: 10 });
    return json(404, {});
  }
  const personalExamRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-exams$/);
  if (personalExamRoute) {
    if ((!family && !student) || personalExamRoute[1] !== school || !linkedExamCalendarEnabled) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    return json(200, linkedExamFixture.filter(({ id, state, linked }) => id > after && state === 'PUBLISHED' && linked)
      .slice(0, limit).map(({ state, linked, ...item }) => ({
        ...item, marks: 'Do not show this mark', studentId: 'Do not show this identifier',
      })));
  }
  const familyHomeworkRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-homework$/);
  if (familyHomeworkRoute && (family || request.headers.authorization === 'Bearer ' + accessToken)) {
    if (family && familyHomeworkRoute[1] !== school) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    const records = homeworkRecords.filter((row) => family && row.schoolId === school && row.yearId === seedYear &&
      row.classId === seedGrade && (!homeworkLifecycle || familyReportLinked) && row.published && row.id > after);
    return json(200, records.sort((a,b) => a.id.localeCompare(b.id)).slice(0,limit).map(({ id, title, instructions, subjectLabel, dueOn }) => ({
      id, title, instructions, subjectLabel, dueOn, classLabel: 'Grade 1', section: 'A',
      studentId: 'Fixture private student id', contact: 'private-homework-fixture@example.test',
    })));
  }
  const familyLedger = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-fee-invoices\/([0-9a-f-]+)\/recorded-payments$/);
  if (familyLedger) {
    const [, tenant, invoiceId] = familyLedger;
    if (familyInvoiceRecovery && family && tenant === school && invoiceId === familyReceiptFixtureId) {
      if (request.method === 'GET') familyInvoiceRecovery.receipts++;
      else familyInvoiceRecovery.writes++;
    }
    if (request.method !== 'GET') return json(405, {});
    if (!family || tenant !== school || invoiceId !== familyReceiptFixtureId || !['receipts', 'empty'].includes(familyReceiptScenario))
      return json(404, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    familyReceiptCalls.push({ invoiceId, after, limit });
    const empty = familyReceiptScenario === 'empty';
    const ledger = { balance: { currency: 'KWD', currencyMinorDigits: 3, invoiceMinor: 1234,
      recordedMinor: empty ? 0 : 480, remainingMinor: empty ? 1234 : 754 },
      payments: (empty ? [] : familyReceiptRows).filter(({ id }) => id > after).slice(0, limit) };
    if (familyInvoiceRecovery?.unavailable && (familyInvoiceRecoveryTarget === 'ledger' && limit === 25 ||
        familyInvoiceRecoveryTarget === 'point' && limit === 1)) {
      const variant = familyInvoiceRecoveryVariant;
      if (!variant) return json(503, {});
      response.writeHead(variant === 'partial' ? 206 : 200, {
        'Content-Type': variant === 'wrong-media' ? 'text/plain' : 'application/json',
        ...(variant === 'wrong-media' ? {} : { 'Content-Range': 'items 0-0/2' }),
      });
      return response.end(JSON.stringify(ledger));
    }
    return json(200, ledger);
  }
  const familyRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-fee-invoices(?:\/([0-9a-f-]+))?$/);
  if (familyRoute && (family || request.headers.authorization === 'Bearer ' + accessToken)) {
    const [, tenant, id] = familyRoute;
    if (family && tenant !== school) return json(403, {});
    if (familyInvoiceRecovery && family && tenant === school && (!id || id === familyReceiptFixtureId)) {
      if (request.method !== 'GET') familyInvoiceRecovery.writes++;
      else if (!id) familyInvoiceRecovery.lists++;
    }
    if (request.method !== 'GET') return json(405, {});
    const rows = family ? [...fixtureInvoiceRecords.values()].filter(({invoice}) => invoice.state === 'ISSUED' && invoice.studentId === fixtureStudentId) : [];
    const toFamily = ({invoice, totalMinor}) => ({id: invoice.id, reference: invoice.reference, studentName: 'Synthetic Learner',
      currency: invoice.currency, currencyMinorDigits: invoice.currencyMinorDigits, issuedAt: invoice.issuedAt, totalMinor,
      studentId: 'do-not-expose-student-id', applicantEmail: 'do-not-expose@example.test'});
    if (!id && family && familyInvoiceRecoveryTarget === 'list' && familyInvoiceRecovery) {
      const query = Object.fromEntries(path.searchParams);
      familyInvoiceRecovery.listQueries.push(query);
      const expected = familyReceiptScenario === 'empty' && familyReceiptFixtureId > (query.after ?? '') ?
        [{ id: familyReceiptFixtureId, reference: 'FEE-RECEIPTS-01', studentName: 'Synthetic Receipt Learner',
          currency: 'KWD', currencyMinorDigits: 3, totalMinor: 1234, issuedAt: '2026-11-25T08:00:00Z' }] : [];
      const variant = familyInvoiceRecovery.unavailable ? familyInvoiceRecoveryVariant : null;
      if (variant) {
        const body = JSON.stringify(expected);
        const bytes = Buffer.byteLength(body);
        response.writeHead(variant === 'partial' ? 206 : 200, {
          'Content-Type': variant === 'wrong-media' ? 'text/plain' : 'application/json',
          ...(variant === 'ranged' ? {'Content-Range': `bytes 0-${bytes - 1}/${bytes + 1}`} : {}),
        });
        return response.end(body);
      }
      return json(200, expected);
    }
    if (!id) return json(200, rows.map(toFamily));
    const exactFixture = family && id === familyReceiptFixtureId;
    const revokedListFixture = familyInvoiceRecoveryTarget === 'list' && familyReceiptScenario === 'revoked';
    const issuedFixture = exactFixture && !revokedListFixture && ['receipts', 'empty', 'revoked'].includes(familyReceiptScenario);
    const visible = rows.find(({invoice}) => invoice.id === id);
    const fixtureInvoice = issuedFixture ? { invoice: { id, reference: 'FEE-RECEIPTS-01', studentName: 'Synthetic Receipt Learner',
      currency: 'KWD', currencyMinorDigits: 3, totalMinor: 1234, issuedAt: '2026-11-25T08:00:00Z' },
      lines: [{ label: 'Fixture term fee', amountMinor: 1234, dueOn: '2026-11-30' }] } : null;
    if (exactFixture && familyInvoiceRecovery) {
      const unavailable = familyInvoiceRecovery.unavailable && familyInvoiceRecoveryTarget === 'invoice';
      const variant = issuedFixture && unavailable ? familyInvoiceRecoveryVariant : null;
      const status = variant === 'partial' ? 206 : variant ? 200 :
        issuedFixture ? (unavailable ? 503 : 200) : visible ? 200 : 404;
      familyInvoiceRecovery.details.push({ invoiceId: id, query: Object.fromEntries(path.searchParams), status, ...(variant ? { variant } : {}) });
      if (status === 503) return json(503, { error: 'Private invoice fixture availability reason' });
      if (variant) {
        const body = JSON.stringify(fixtureInvoice);
        const bytes = Buffer.byteLength(body);
        response.writeHead(status, {
          'Content-Type': variant === 'wrong-media' ? 'text/plain' : 'application/json',
          ...(variant === 'wrong-media' ? {} : { 'Content-Range': `bytes 0-${bytes - 1}/${bytes + 1}` }),
        });
        return response.end(body);
      }
    }
    if (fixtureInvoice) return json(200, fixtureInvoice);
    return visible ? json(200, { invoice: toFamily(visible), lines: visible.lines }) : json(404, {});
  }
  if (family && path.pathname === '/api/v1/me/schools')
    return json(200, [{ id: school, slug: 'orchard', displayName: orchard.displayName, permissions: [] }]);
  if (student && path.pathname === '/api/v1/schools/' + school + '/my-children') return json(200, []);
  if (family && path.pathname === '/api/v1/schools/' + school + '/my-children') {
    if (linkedClosureFixtureEnabled) {
      if (request.method !== 'GET') return json(405, {});
      linkedClosureChildReads++;
      const after = path.searchParams.get('after') || '';
      return json(200, [
        { studentId: linkedClosureChildA, displayName: 'Synthetic calendar child A' },
        { studentId: linkedClosureChildB, displayName: 'Synthetic calendar child B' },
      ].filter(({ studentId }) => studentId > after).slice(0, Number(path.searchParams.get('limit') || '50')));
    }
    const selected = { studentId: fixtureStudentId, displayName: 'Synthetic Learner' };
    const sibling = { studentId: 'd36ab583-65cb-4dd6-82fa-afc117433481', displayName: 'Synthetic sibling canary' };
    if (familyReportLinkProof === 'outage') return json(503, { message: 'Synthetic linkage failure canary' });
    if (familyReportLinkProof === 'sibling-only') return json(200, [sibling]);
    const rows = familyReportLinked ? [guardianReviewCrossCheck
      ? { studentId: reportReviewStudent, displayName: 'Synthetic review learner' }
      : selected] : [];
    if (familyReportLinkProof === 'ranged') response.setHeader('Content-Range', 'items 0-0/2');
    return json(familyReportLinkProof === 'partial' ? 206 : 200, rows);
  }
  if (family && path.pathname === '/api/v1/schools/' + school + '/my-classes') return json(200, []);
  const correctionReviewer = request.headers.authorization === 'Bearer ' + correctionReviewerToken;
  if (correctionReviewer && path.pathname === '/api/v1/me/schools')
    return json(200, [{ id: school, slug: 'orchard', displayName: orchard.displayName, permissions: [correctionsDecide] }]);
  const correctionRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/attendance\/(\d{4}-\d{2}-\d{2})\/corrections(?:\/(capabilities|source-marks|([0-9a-f-]+)\/decision))?$/);
  if (correctionRoute) {
    const [, tenant, year, cls, date, operation, correctionId] = correctionRoute;
    const canRequest = request.headers.authorization === 'Bearer ' + accessToken;
    if (!canRequest && !correctionReviewer) return json(403, {});
    if (tenant !== school || year !== seedYear || cls !== seedGrade) return json(404, {});
    if (date !== correctionFixtureDay) return json(400, {});
    const ownActor = correctionReviewer ? 'reviewer' : 'requester';
    const page = (items, id) => {
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      return items.filter((row) => row[id] > after).sort((a,b) => a[id].localeCompare(b[id])).slice(0, limit);
    };
    const bucket = attendanceMarks.get(correctionFixtureKey);
    const name = (studentId) => [...students.values()].find(({id}) => studentId === id)?.displayName;
    const view = ({ actor, ...record }) => ({ ...record, canDecide: actor !== ownActor && record.state === 'PENDING' });
    if (request.method === 'GET' && operation === 'capabilities') return json(200, {
      canRequest, canDecide: true, requiresApprovalForExisting: true, classLabel: 'Grade 1', section: 'A', yearLabel: '2025–26',
    });
    if (request.method === 'GET' && operation === 'source-marks') {
      if (!canRequest) return json(403, {});
      if (correctionReadFault === 'marks') return json(503, {});
      return json(200, page([...bucket.values()].map((record) => ({ ...record, studentName: name(record.studentId),
        extraNumber: 'Never expose roster metadata' })), 'studentId'));
    }
    if (request.method === 'GET' && !operation) {
      if (correctionReadFault === 'history') return json(503, {});
      response.setHeader('Cache-Control', 'no-store');
      return json(200, page([...fixtureCorrections.values()], 'id').map(view));
    }
    if (request.method === 'POST' && !operation) {
      if (!canRequest) return json(403, {});
      const { studentId, requestedStatus, expectedMarkRevision, reason } = JSON.parse(await read(request));
      const mark = bucket.get(studentId);
      if (!mark) return json(404, {});
      if (mark.revision !== expectedMarkRevision || mark.status === requestedStatus ||
          [...fixtureCorrections.values()].some((row) => row.studentId === studentId && row.state === 'PENDING')) return json(409, {});
      const row = { actor: ownActor, id: crypto.randomUUID(), studentId, studentName: name(studentId), originalStatus: mark.status,
        requestedStatus, originalRevision: mark.revision, state: 'PENDING', revision: 0, reason, decisionReason: null };
      fixtureCorrections.set(row.id, row);
      return json(201, view(row));
    }
    if (request.method === 'PUT' && correctionId) {
      correctionDecisionAttempts++;
      const record = fixtureCorrections.get(correctionId);
      if (!record) return json(404, {});
      if (record.actor === ownActor) return json(403, {});
      const { decision, expectedRevision, reason } = JSON.parse(await read(request));
      if (record.state !== 'PENDING' || expectedRevision !== record.revision) return json(409, {});
      if (decision === 'APPROVE') {
        const mark = bucket.get(record.studentId);
        if (!mark || mark.revision !== record.originalRevision || mark.status !== record.originalStatus) return json(409, {});
        bucket.set(record.studentId, { ...mark, status: record.requestedStatus, revision: mark.revision + 1 });
      } else if (decision !== 'REJECT') return json(400, {});
      record.state = decision === 'APPROVE' ? 'APPROVED' : 'REJECTED';
      record.revision = 1;
      record.decisionReason = reason;
      response.setHeader('Cache-Control', 'no-store');
      return json(correctionDecisionEnvelope === 'partial' ? 206 : 200, view(record));
    }
    return json(405, {});
  }
  const certActor=Object.keys(fixtureCertificateStaffTokens).find(key=>request.headers.authorization==='Bearer '+fixtureCertificateStaffTokens[key]);
  if(certActor){
    const permissions=certActor==='drafter'?['students.read','certificates.draft','certificates.review','certificates.publish']:
      certActor==='reviewer'?['certificates.review','certificates.publish']:['certificates.publish'];
    if(path.pathname==='/api/v1/me/schools')return json(200,[fixtureCertificateSchool,fixtureCertificateOff].map((id,i)=>({
      id,slug:'fictional-certificates-'+i,displayName:i?'Fictional Disabled School':fixtureCertificateSchoolLabel,permissions,
    })));
    const route=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/students\/([0-9a-f-]+)(?:\/certificates(?:\/(capabilities|[0-9a-f-]+)(?:\/(actions|approval|release|withdrawal))?)?)?$/);
    if(!route)return json(404,{});
    const [,tenant,student,cert,operation]=route;
    if(![fixtureCertificateSchool,fixtureCertificateOff].includes(tenant))return json(404,{});
    const learner=fixtureCertificateProfiles.find(row=>row.id===student);
    if(!learner)return json(404,{});
    if(!path.pathname.includes('/certificates'))return permissions.includes('students.read')?json(200,learner):json(403,{});
    if(tenant===fixtureCertificateOff)return json(403,{});
    response.setHeader('Cache-Control','no-store');
    const canDraft=permissions.includes('certificates.draft'),canReview=permissions.includes('certificates.review'),canPublish=permissions.includes('certificates.publish');
    const placement={academicYearId:fixtureCertificateYear,academicYearLabel:'Fictional current year',classLabel:'Fictional certificate class',section:'A'};
    if(cert==='capabilities'){
      fixtureCertificateEvents.push({event:'capabilities',actor:certActor});
      return json(200,{canDraft,canReview,canPublish,schoolToday:fixtureCertificateDay,schoolLabel:fixtureCertificateSchoolLabel,
        studentLabel:learner.displayName,eligibleYears:canDraft&&student===fixtureCertificateLearner?[placement]:[]});
    }
    if(request.method==='GET'&&!cert){
      fixtureCertificateEvents.push({event:'list',actor:certActor});
      const after=path.searchParams.get('after')??'';
      return json(200,[...fixtureCertificateRows.values()].filter(row=>row.student===student&&row.snapshot.id>after)
        .map(row=>row.snapshot).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,Number(path.searchParams.get('limit')??40)));
    }
    if(request.method==='POST'&&!cert){
      if(!canDraft)return json(403,{});
      const {academicYearId,reference}=JSON.parse(await read(request));
      if(student!==fixtureCertificateLearner||academicYearId!==fixtureCertificateYear)return json(404,{});
      if([...fixtureCertificateRows.values()].some(row=>row.snapshot.reference===reference))return json(409,{});
      const id=crypto.randomUUID(),snapshot={id,kind:'BONAFIDE',reference,schoolLabel:fixtureCertificateSchoolLabel,studentLabel:learner.displayName,
        academicYearLabel:placement.academicYearLabel,classLabel:placement.classLabel,section:placement.section,
        capturedOn:fixtureCertificateDay,issuedOn:null,state:'DRAFT',revision:0};
      fixtureCertificateRows.set(id,{snapshot,student,draftedBy:certActor,approvedBy:null});
      fixtureCertificateEvents.push({event:'draft',actor:certActor,id});
      return json(201,snapshot);
    }
    const row=fixtureCertificateRows.get(cert);
    if(!row||row.student!==student)return json(404,{});
    const {snapshot}=row;
    const actions={canApprove:canReview&&snapshot.state==='DRAFT'&&row.draftedBy!==certActor,
      canRelease:canPublish&&snapshot.state==='APPROVED'&&row.draftedBy!==certActor&&row.approvedBy!==certActor,
      canWithdraw:canPublish&&snapshot.state==='RELEASED'};
    if(request.method==='GET')return operation==='actions'?json(200,actions):json(200,snapshot);
    if(request.method==='PUT'){
      const {expectedRevision}=JSON.parse(await read(request));
      if(snapshot.revision!==expectedRevision)return json(409,{});
      if(operation==='approval'&&actions.canApprove){snapshot.state='APPROVED';row.approvedBy=certActor;}
      else if(operation==='release'&&actions.canRelease){snapshot.state='RELEASED';snapshot.issuedOn=fixtureCertificateDay;}
      else if(operation==='withdrawal'&&actions.canWithdraw){snapshot.state='WITHDRAWN';}
      else return json(403,{});
      snapshot.revision++;
      fixtureCertificateEvents.push({event:operation,actor:certActor,id:cert,expectedRevision});
      return json(200,snapshot);
    }
    return json(405,{});
  }
  if (request.headers.authorization !== 'Bearer ' + accessToken) return json(401, {});
  if (await staffAdmissionDecisionFixture.handle({path,request,read,json})) return;
  // Synthetic only: mirrors the private JSON headers expected by the Web reader.
  // This fixture cannot establish real Spring Security/HTTP response headers.
  const hostelJson=(status,body)=>{
    if(fixtureHostelTransferUnconfirmed)response.setHeader('Cache-Control','no-store');
    return json(status,body);
  };
  const hostelTransfer=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/hostel\/students\/([0-9a-f-]+)\/allocation\/([0-9a-f-]+)\/transfer$/);
  if(fixtureHostelTransferUnconfirmed&&hostelTransfer){
    const [,tenant,student,source]=hostelTransfer;
    if(request.method!=='POST')return hostelJson(405,{});
    const input=JSON.parse(await read(request));
    fixtureHostelAllocationEvents.push({event:'transfer-post',method:request.method,tenant,student,source,input});
    const {buildingId,roomId,bedId}=fixtureHostelTransferDestination;
    if(tenant!==fixtureHostelAllocationSchool||student!==fixtureHostelEligible||source!==fixtureHostelTransferSource||
      input.buildingId!==buildingId||input.roomId!==roomId||input.bedId!==bedId)return hostelJson(404,{});
    // Deliberately do not modify the allocation when the fixture cannot confirm this request.
    return hostelJson(503,{});
  }
  const staffBoarding=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/hostel\/(allocation-capabilities|available-beds|students\/([0-9a-f-]+)\/(allocation-options|allocation)(?:\/([0-9a-f-]+)\/release)?)$/);
  if(staffBoarding){
    const [,tenant,operation,student,sub,allocation]=staffBoarding;
    if(tenant!==fixtureHostelAllocationSchool){
      fixtureHostelAllocationEvents.push({event:'denied',tenant,operation});
      return hostelJson(403,{});
    }
    if(operation==='allocation-capabilities')return hostelJson(200,{canManage:true});
    const active=[...fixtureHostelAllocationRows.values()].filter(row=>row.active);
    const beds=fixtureHostelTransferUnconfirmed?[fixtureHostelTransferDestination,...fixtureHostelBeds]:fixtureHostelBeds;
    const available=beds.filter(row=>!active.some(item=>item.bedId===row.bedId)&&(!fixtureHostelBecameUnavailable||row!==fixtureHostelBeds[0]));
    if(operation==='available-beds'){
      fixtureHostelAllocationEvents.push({event:'options',tenant});
      const after=path.searchParams.get('after')??'';
      return hostelJson(200,available.filter(row=>row.bedId>after).slice(0,Number(path.searchParams.get('limit')??40)));
    }
    if(!fixtureHostelAllocationStudents.some(row=>row.id===student))return hostelJson(404,{});
    const eligible=student!==fixtureHostelIneligible;
    if(sub==='allocation-options')return hostelJson(200,{eligible});
    const current=active.find(row=>row.student===student);
    const show=({student,...row})=>row;
    if(request.method==='GET'&&!allocation){
      if(fixtureHostelTransferUnconfirmed)fixtureHostelAllocationEvents.push({
        event:'current-read',method:request.method,tenant,student,source:current?.id,
      });
      return current?hostelJson(200,show(current)):hostelJson(404,{});
    }
    if(request.method==='POST'&&!allocation){
      const input=JSON.parse(await read(request));
      if(!eligible)return hostelJson(404,{});
      const bed=available.find(row=>row.buildingId===input.buildingId&&row.roomId===input.roomId&&row.bedId===input.bedId);
      if(current||!bed)return hostelJson(409,{});
      const row={...bed,student,id:crypto.randomUUID(),allocatedOn:'2026-11-26',releasedOn:null,active:true};
      fixtureHostelAllocationRows.set(row.id,row);
      fixtureHostelAllocationEvents.push({event:'allocated',student,id:row.id});
      return hostelJson(201,show(row));
    }
    if(request.method==='PUT'&&allocation){
      const row=fixtureHostelAllocationRows.get(allocation);
      if(!row||row.student!==student)return hostelJson(404,{});
      fixtureHostelAllocationEvents.push({event:row.active?'released':'replayed',student,id:row.id});
      row.active=false;
      row.releasedOn='2026-11-26';
      return hostelJson(200,show(row));
    }
    return hostelJson(405,{});
  }
  if(await hostelAttendanceFixture.api(path,request,response,read,json))return;
  const hostelMatch=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/hostel\/(.*)$/);
  if(hostelMatch){
    const [,tenant,tail]=hostelMatch;
    const grants=hostelGranted.get(tenant);
    fixtureHostelCalls.push({tenant,tail,method:request.method,includeInactive:path.searchParams.get('includeInactive')});
    if(!grants)return json(403,{});
    if(tail==='inventory-capabilities')return json(200,grants);
    const scopes=tail.split('/');
    if(scopes.some((seg,i)=>i%2===0&&seg!==['buildings','rooms','beds'][i/2])||scopes.length>6)return json(404,{});
    const includeInactive=path.searchParams.get('includeInactive')==='true';
    const isRead=request.method==='GET';
    if(isRead?(!grants.canRead||(includeInactive&&!grants.canManage)):!grants.canManage)return json(403,{});
    const rows=hostelRecords.get(tenant);
    const levels=[row=>!row.buildingId,row=>row.buildingId===scopes[1]&&!row.roomId,
      row=>row.buildingId===scopes[1]&&row.roomId===scopes[3]];
    const level=Math.floor((scopes.length-1)/2),isExact=scopes.length%2===0;
    const visible=row=>row&&(row.active||(isRead&&includeInactive));
    for(let i=0;i<level;i++){
      const ancestor=rows.find(row=>row.id===scopes[2*i+1]&&levels[i](row));
      if(!visible(ancestor))return json(isRead?404:409,{});
    }
    const matches=rows.filter(levels[level]);
    const item=isExact?matches.find(row=>row.id===scopes.at(-1)):null;
    if(isRead){
      if(isExact)return visible(item)?json(200,item):json(404,{});
      const after=path.searchParams.get('after')??'';
      return json(200,matches.filter(row=>row.id>after&&visible(row)).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,Number(path.searchParams.get('limit')??40)));
    }
    const input=JSON.parse(await read(request));
    if(request.method==='POST'&&!isExact){
      if(matches.some(row=>row.code===input.code))return json(409,{});
      const item={...hostelRow(crypto.randomUUID(),input.code),...input,...(level?{buildingId:scopes[1]}:{}),...(level===2?{roomId:scopes[3]}:{})};
      rows.push(item);return json(201,item);
    }
    if(request.method==='PUT'&&isExact){
      if(!item)return json(404,{});
      const {expectedRevision,...details}=input;
      if(item.revision!==expectedRevision||item.code==='LOCKED')return json(409,{});
      Object.assign(item,details,{revision:item.revision+1});return json(200,item);
    }
    return json(404,{});
  }
  const staffConferenceApi=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(.*)$/);
  if(staffConferenceApi&&fixtureConferenceStaffTenants.includes(staffConferenceApi[1])){
    const [,tenant,tail]=staffConferenceApi,manager=tenant===fixtureConferenceManagerSchool;
    if(tail==='conference-capabilities')return tenant===fixtureConferenceOffSchool?json(403,{}):json(200,{canPlanForOthers:manager,timezone:'Asia/Kolkata'});
    if(tail==='my-classes'){
      return json(200,manager?[]:[{classId:fixtureConferenceClass,yearId:fixtureConferenceYear,yearLabel:fixtureConferenceYearData.label,
        label:'Fictional Maple Class',section:'A',startsOn:fixtureConferenceYearData.startsOn,endsOn:fixtureConferenceYearData.endsOn,
        attendanceAvailable:false,canMarkAttendance:false}]);
    }
    if(tail==='academic-years')return manager?json(200,[fixtureConferenceYearData]):json(403,{});
    if(tail==='academic-years/'+fixtureConferenceYear+'/classes')return manager?json(200,fixtureConferenceClasses):json(403,{});
    const slotPath=tail.match(/^academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/conference-slots(?:\/([0-9a-f-]+)\/(cancel|release-reservation))?$/);
    if(slotPath){
      response.setHeader('Cache-Control','no-store');
      const [,year,cls,slot,operation]=slotPath;
      if(year!==fixtureConferenceYear||(cls!==fixtureConferenceClass&&(!manager||cls!==fixtureConferenceSibling)))return json(404,{});
      if(cls===fixtureConferenceSibling)return json(200,[]);
      const rows=fixtureConferenceRows.get(tenant);
      if(request.method==='GET'&&!slot){
        const after=path.searchParams.get('after')??'';
        return json(200,[...rows.values()].filter(row=>row.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,Number(path.searchParams.get('limit')??40)));
      }
      if(request.method==='POST'&&!slot){
        if(manager)return json(404,{});
        const body=JSON.parse(await read(request));
        if('facilitatorSubject' in body)return json(400,{});
        const row={...body,id:crypto.randomUUID(),timezone:'Asia/Kolkata',state:'OPEN',revision:0,reserved:false};
        rows.set(row.id,row);
        fixtureConferenceChanges.push({event:'planned',tenant,body,id:row.id});
        return json(201,row);
      }
      if(request.method==='PUT'&&slot){
        if(operation==='release-reservation'&&!manager)return json(403,{});
        const body=JSON.parse(await read(request));
        const row=rows.get(slot);
        if(!row)return json(404,{});
        if(row.revision!==body.expectedRevision||row.state!=='OPEN'||row.reserved!==(operation==='release-reservation'))return json(409,{});
        row.revision++;
        if(operation==='release-reservation')row.reserved=false;
        else row.state='CANCELLED';
        fixtureConferenceChanges.push({event:operation,tenant,id:slot,body});
        return json(200,row);
      }
      return json(405,{});
    }
  }
  const schoolOperationsApi=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/operations\/(capabilities|overview|overview\.csv)$/);
  if(schoolOperationsApi){
    const [,tenant,operation]=schoolOperationsApi;
    fixtureOperationsCalls.push({tenant,operation,day:path.searchParams.get('day')});
    if(!fixtureOperationsTenants.slice(0,3).includes(tenant))return json(403,{});
    response.setHeader('Cache-Control','no-store');
    if(operation==='capabilities')return json(200,{enabled:true,schoolToday:fixtureOperationsToday,earliestAttendanceDay:fixtureOperationsEarliest,timezone:'Asia/Kolkata'});
    const today=fixtureOperationsToday,earliest=fixtureOperationsEarliest,day=path.searchParams.get('day')??today;
    if(day<earliest||day>today)return json(400,{});
    const full=tenant===fixtureOperationsFull,limited=tenant===fixtureOperationsLimited;
    const overview={schoolToday:today,earliestAttendanceDay:earliest,attendanceDay:day,timezone:'Asia/Kolkata',
      learners:full?{rostered:110,placedToday:80}:null,
      attendance:full?(day===today?{marked:6,present:3,late:1,absent:1,excused:1}:{marked:0,present:0,late:0,absent:0,excused:0}):null,
      admissions:full||limited?{cases:0}:null,
      libraryInventory:full?{publishedTitles:390,physicalCopies:500}:null,circulation:full?{openLoans:80,overdueToday:10}:null,
      transport:full?{publishedRoutes:2}:null,hostel:full?{activeBeds:50}:null};
    if(operation==='overview.csv'){
      const rows=['date_basis,school_local_date,section,indicator,count'];
      const group=(section,values,metrics,isAttendance=false)=>{
        if(!values)return;
        for(const [indicator,field] of metrics)
          rows.push([isAttendance?'attendance_day':'current_school_day',isAttendance?day:today,
            section,indicator,values[field]].join(','));
      };
      group('learners',overview.learners,[['rostered','rostered'],['placed_today','placedToday']]);
      group('attendance',overview.attendance,['marked','present','late','absent','excused'].map(key=>[key,key]),true);
      group('admissions',overview.admissions,[['cases','cases']]);
      group('library_inventory',overview.libraryInventory,[['published_titles','publishedTitles'],['physical_copies','physicalCopies']]);
      group('circulation',overview.circulation,[['open_loans','openLoans'],['overdue_today','overdueToday']]);
      group('transport',overview.transport,[['published_routes','publishedRoutes']]);
      group('hostel',overview.hostel,[['active_beds','activeBeds']]);
      const csv=rows.join('\r\n')+'\r\n';
      response.writeHead(200,{'Content-Type':'text/csv; charset=UTF-8','Content-Length':Buffer.byteLength(csv),
        'Content-Disposition':'attachment; filename="fixture-do-not-forward.html"','Cache-Control':'no-store'});
      return response.end(csv);
    }
    return json(200,overview);
  }
  const staffHelpdeskMessageAPI=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/helpdesk\/queue\/([0-9a-f-]+)\/messages(?:\/operations\/([0-9a-f-]+))?$/);
  if(staffHelpdeskMessageAPI&&fixtureStaffMessageScopes.includes(staffHelpdeskMessageAPI[1])){
    const [,tenant,ticket,operation]=staffHelpdeskMessageAPI,method=request.method;
    fixtureStaffMessageEvents.push({tenant,ticket,method,...(operation?{operationId:operation,observation:true}:{})});
    if(tenant===fixtureHelpdeskManage)return json(403,{});
    const rows=fixtureStaffMessageNotes.get(tenant+':'+ticket),parent=fixtureHelpdeskRows.get(tenant).get(ticket);
    if(!rows||!parent)return json(404,{});
    response.setHeader('Cache-Control','no-store');
    if(operation){
      if(method!=='GET'||path.search)return json(400,{});
      if(tenant!==fixtureHelpdeskFull||!parent.assignedToMe||parent.state!=='IN_PROGRESS')return json(403,{});
      const prior=fixtureStaffMessageOps.get(tenant+':'+ticket+':'+operation);
      return prior?json(200,{schoolId:tenant,ticketId:ticket,operationId:operation,messageId:prior.id,sequence:prior.sequence,body:prior.body}):json(404,{});
    }
    if(method==='GET'){
      const after=Number(path.searchParams.get('after')??0),limit=Number(path.searchParams.get('limit')??30);
      return json(200,rows.filter(row=>row.sequence>after).slice(0,limit));
    }
    if(tenant!==fixtureHelpdeskFull||!parent.assignedToMe)return json(403,{});
    if(parent.state!=='IN_PROGRESS')return json(409,{});
    if(method==='POST'){
      const {operationId,body}=JSON.parse(await read(request));
      Object.assign(fixtureStaffMessageEvents.at(-1),{operationId,body});
      const key=tenant+':'+ticket+':'+operationId;
      const prior=fixtureStaffMessageOps.get(key);
      if(prior)return prior.body!==body?json(409,{}):fixtureStaffMessageMode==='twice'?json(503,{}):json(200,prior);
      const note={id:crypto.randomUUID(),sequence:rows.length+1,authorKind:'SUPPORT',body,createdAt:'2026-11-27T10:10:00Z'};
      rows.push(note);fixtureStaffMessageOps.set(key,note);
      if(fixtureStaffMessageMode==='closed')Object.assign(parent,{state:'RESOLVED',revision:2,resolution:'Fictional closed while sending.',closedAt:'2026-11-27T10:10:00Z'});
      return fixtureStaffMessageMode!=='normal'?json(503,{}):json(201,note);
    }
    return json(405,{});
  }
  const staffHelpdeskAPi=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/helpdesk\/(capabilities|categories|queue)(?:\/([0-9a-f-]+)(?:\/(claim|resolution))?)?$/);
  if(staffHelpdeskAPi&&fixtureHelpdeskStaffSchools.includes(staffHelpdeskAPi[1])){
    const [,tenant,resource,id,operation]=staffHelpdeskAPi;
    if(tenant===fixtureHelpdeskOff)return json(403,{});
    const method=request.method,permissions=fixtureHelpdeskPermissions(tenant),after=path.searchParams.get('after')??'';
    const canRead=permissions.includes('helpdesk.queue.read'),canManage=permissions.includes('helpdesk.queue.manage'),
      canConfigure=permissions.includes('helpdesk.categories.manage');
    const claimFixture=tenant===fixtureHelpdeskFull&&resource==='queue'&&id===fixtureHelpdeskLostClaim;
    // Keep the arm's dedicated, code-only trace isolated from existing queue-write assertions.
    if(claimFixture)fixtureHelpdeskClaimCalls.push({method,operation:operation??null});
    else fixtureHelpdeskStaffCalls.push({tenant,resource,id:id??null,operation:operation??null,method});
    const page=rows=>[...rows].filter(row=>row.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,Number(path.searchParams.get('limit')??30));
    response.setHeader('Cache-Control','no-store');
    if(resource==='capabilities')return json(200,{canRead,canManage,canConfigure});
    if(resource==='categories'){
      if(!canConfigure)return json(403,{});
      const rows=fixtureHelpdeskCategories.get(tenant);
      if(method==='GET')return json(200,page(rows.values()));
      const input=JSON.parse(await read(request));
      if(method==='POST'&&!id){
        if([...rows.values()].some(row=>row.code===input.code))return json(409,{});
        const row={...input,id:crypto.randomUUID(),enabled:true,revision:0};rows.set(row.id,row);return json(201,row);
      }
      const row=rows.get(id);
      if(!row)return json(404,{});
      if(row.revision!==input.expectedRevision)return json(409,{});
      Object.assign(row,{label:input.label,enabled:input.enabled,revision:row.revision+1});return json(200,row);
    }
    const rows=fixtureHelpdeskRows.get(tenant),row=rows.get(id);
    if(method==='GET'){
      if(!canRead)return json(403,{});
      if(id)return row?json(200,row):json(404,{});
      const state=path.searchParams.get('state');
      return json(200,page([...rows.values()].filter(row=>!state||row.state===state)));
    }
    if(!canManage||!row)return json(canManage?404:403,{});
    const {resolution,expectedRevision}=JSON.parse(await read(request));
    if(expectedRevision!==row.revision)return json(409,{});
    if(operation==='claim'&&row.state==='OPEN')Object.assign(row,{state:'IN_PROGRESS',assignedToMe:true});
    else if(operation==='resolution'&&row.state==='IN_PROGRESS'&&row.assignedToMe)
      Object.assign(row,{state:'RESOLVED',resolution,closedAt:'2026-11-27T09:30:00Z'});
    else return json(403,{});
    row.revision++;
    // The dedicated arm withholds its response only after the normal claim CAS has succeeded.
    if(claimFixture&&fixtureHelpdeskClaimArmed&&operation==='claim'){
      fixtureHelpdeskClaimArmed=false;
      return json(503,{});
    }
    // Only this synthetic full-scope ticket withholds its resolution receipt.
    if(tenant===fixtureHelpdeskFull&&id===fixtureHelpdeskLostResolution&&operation==='resolution')
      return json(503,{});
    return json(200,{id:row.id,state:row.state,revision:row.revision,assignedToMe:row.assignedToMe});
  }
  const staffLeaveAdminAPI=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/staff-leave\/(capabilities|categories|review)(?:\/([0-9a-f-]+)(?:\/(decision))?)?$/);
  if(staffLeaveAdminAPI&&fixtureLeaveAdminSchools.includes(staffLeaveAdminAPI[1])){
    const [,tenant,operation,id,action]=staffLeaveAdminAPI;
    if(tenant===fixtureLeaveAdminOff)return json(403,{});
    const method=request.method,perm=fixtureLeaveAdminPermissions(tenant);
    const canReview=perm.includes('leave.review'),canRequest=perm.includes('leave.request'),canConfigure=perm.includes('leave.categories.manage');
    fixtureLeaveAdminCalls.push({tenant,operation,id:id??null,method});
    response.setHeader('Cache-Control','no-store');
    const after=path.searchParams.get('after')??'';
    const page=rows=>[...rows].filter(row=>row.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,Number(path.searchParams.get('limit')??30));
    if(operation==='capabilities')return json(200,{canReview,canConfigure,canRequest,schoolToday:'2026-11-27'});
    if(operation==='categories'){
      if(!canConfigure)return json(403,{});
      const rows=fixtureLeaveAdminCategories;
      if(method==='GET')return json(200,page(rows.values()));
      const input=JSON.parse(await read(request));
      if(method==='POST'&&!id){
        if([...rows.values()].some(row=>row.code===input.code))return json(409,{});
        const row={...input,id:crypto.randomUUID(),enabled:true,revision:0};
        rows.set(row.id,row);return json(201,row);
      }
      const exact=rows.get(id);
      if(!exact)return json(404,{});
      if(exact.revision!==input.expectedRevision)return json(409,{});
      Object.assign(exact,{label:input.label,enabled:input.enabled,revision:exact.revision+1});return json(200,exact);
    }
    if(!canReview)return json(403,{});
    const rows=fixtureLeaveAdminRequests;
    if(method==='GET'&&!id)return json(200,page([...rows.values()].filter(row=>row.id!==fixtureLeaveAdminHidden&&row.state==='PENDING')));
    if(id===fixtureLeaveAdminHidden)return json(method==='GET'?404:403,{});
    const exact=rows.get(id);
    if(!exact)return json(404,{});
    if(method==='GET')return json(200,exact);
    if(method==='PUT'&&action==='decision'){
      const {decision,expectedRevision}=JSON.parse(await read(request));
      if(exact.state!=='PENDING'||exact.revision!==expectedRevision)return json(409,{});
      Object.assign(exact,{state:decision==='APPROVE'?'APPROVED':'REJECTED',revision:exact.revision+1});return json(200,exact);
    }
    return json(405,{});
  }
  if (await stockAlertsFixture.api(path,request,response,read,json)) return;
  if (await staffLibraryReservationsFixture.api(path,request,response,read,json)) return;
  if (await staffMaintenanceFixture.api(path,request,response,read,json)) return;
  if (await staffEventCapacityFixture.api(path,request,response,read,json)) return;
  if (await staffSurveyAdminFixture.api(path,request,response,read,json)) return;
  if (await staffRecognitionFixture.api(path,request,response,read,json)) return;
  if (await staffCanteenFixture.api(path,request,response,read,json)) return;
  if (await staffSubstitutionFixture.api(path,request,response,read,json)) return;
  if (await academicRolloverFixture.api(path,request,response,read,json)) return;
  if (await homepageCmsFixture.api(path,request,response,read,json)) return;
  if (await checklistAdminFixture.api(path,request,response,read,json)) return;
  if (await curriculumObjectiveFixture.api(path,request,response,read,json)) return;
  if (await invoiceIntegrityFixture.api(path,request,response,read,json)) return;
  if (await staffTerminologyFixture.api(path,request,response,read,json)) return;
  if (await subjectGroupFixture.api(path,request,response,read,json)) return;
  if (await campusDirectoryFixture.api(path,request,response,read,json)) return;
  if (await campusCreationObservationFixture.api(path,request,response,read,json)) return;
  if (path.pathname === '/api/v1/me/schools') return json(200, [
    // Keep the default staff persona’s primary school ahead of feature test tenants.
    { id: school, slug: 'orchard', displayName: orchard.displayName, permissions: facilitiesFixture.catalogueGrants() ?? [...myTimetableCoverFixture.grants(), ...myStaffSurveyFixture.grants(), ...(ownStaffLeaveMode!==null&&ownStaffLeaveMode!=='off'?['leave.request']:[]),
      ...myFacilityMaintenanceFixture.grants(request.headers.authorization),
      ...(['both','manage'].includes(stockRegisterMode) ? ['inventory.stock.manage'] : []),
      ...(['both','read'].includes(stockRegisterMode) ? ['inventory.stock.read'] : []), reportTemplateConfigure, calendarRead, calendarManage, draftPermission, reportApproverPermission, reportPublishPermission, 'fees.manage','fees.read','fees.issue','fees.payments.record','fees.payments.reverse','students.read','students.create','students.update','students.guardians.manage','students.accounts.manage','schools.brand.configure', 'academics.read', 'academics.manage', 'attendance.read', 'attendance.manage', correctionsRequest, correctionsDecide, homeworkRead, homeworkManage, submissionRead, submissionGrade, examRead, examManage, marksEnter, marksApprove, marksPublish, management] },
    ...reportCardSourceReviewFixture.memberSchools,
    ...subjectGroupFixture.memberSchools,
    ...campusDirectoryFixture.memberSchools,
    ...campusCreationObservationFixture.memberSchools,
    ...operationalFollowUpsFixture.memberSchools,
    ...orphanHelpdeskRecoveryFixture.memberSchools,
    ...workspaceQuickLinksFixture.memberSchools,
    ...studentRecordSampleFixture.memberships(),
    ...staffTerminologyFixture.memberSchools,
    ...placementProvenanceFixture.memberSchools,
    ...invoiceIntegrityFixture.memberSchools,
    ...classActivityFixture.memberSchools,
    ...classParticipationFixture.memberSchools,
    ...classParticipationRecordFixture.memberSchools,
    ...admissionsSetupFixture.memberSchools,
    ...ownConferenceScheduleFixture.memberSchools,
    ...classAgendaFixture.memberSchools,
    ...datedLessonPlanFixture.memberSchools,
    ...curriculumObjectiveFixture.memberSchools,
    ...graduationFixture.memberSchools,
    ...ownStaffTimeFixture.memberSchools,
    ...checklistAdminFixture.memberSchools,
    ...homepageCmsFixture.memberSchools,
    ...academicRolloverFixture.memberSchools,
    ...staffSubstitutionFixture.memberSchools,
    ...staffCanteenFixture.memberSchools,
    ...staffRecognitionFixture.memberSchools,
    ...staffSurveyAdminFixture.memberSchools,
    ...staffEventCapacityFixture.memberSchools,
    ...staffMaintenanceFixture.memberSchools,
    ...staffLibraryReservationsFixture.memberSchools,
    ...stockAlertsFixture.memberSchools,
    ...stockCodeLookupFixture.memberships(),
    ...hostelAttendanceFixture.memberSchools,
    ...fixtureLeaveAdminSchools.map((id,i)=>({id,slug:'fictional-leave-staff-'+i,displayName:'Fictional Staff Leave School '+i,
      permissions:fixtureLeaveAdminPermissions(id)})),

    ...fixtureHelpdeskStaffSchools.map((id,i)=>({id,slug:'fictional-staff-helpdesk-'+i,displayName:'Fictional Helpdesk School '+i,
      permissions:fixtureHelpdeskPermissions(id)})),

    ...fixtureQuizSchools.map((id,i)=>({id,slug:'fictional-quiz-school-'+i,displayName:'Fictional Quiz School '+i,
      permissions:[...(id===fixtureQuizOnlySchool?[]:['learning.courses.read']),
        ...(id===fixtureQuizNoGrantSchool?[]:['learning.quizzes.manage'])],
    })),

    ...fixtureOperationsTenants.map((id,i)=>({id,slug:'fictional-operations-'+i,displayName:'Fictional Operations School '+i,
      permissions:id===fixtureOperationsDenied?[]:['analytics.overview.read']})),

    ...fixtureConferenceStaffTenants.map((id,i)=>({id,slug:'fictional-staff-conferences-'+i,displayName:'Fictional Conference School '+i,
      permissions:i===1?['conferences.slots.manage','academics.read']:['conferences.slots.assigned']})),

    ...fixtureHostelAllocationTenants.map((id,i)=>({id,slug:'fictional-boarding-'+i,displayName:'Fictional Boarding Campus '+i,
      permissions:[...(id!==fixtureHostelAllocationNoStudent?['students.read']:[]),
        ...(id!==fixtureHostelAllocationReadOnly?['hostel.allocations.manage']:[])],
    })),

    ...[fixtureHostelManager,fixtureHostelReader,fixtureHostelWriter,fixtureHostelDisabled].map((id,i)=>({
      id,slug:'fictional-hostel-school-'+i,displayName:'Fictional Hostel School '+i,
      permissions:[...(id!==fixtureHostelWriter?['hostel.inventory.read']:[]),
        ...(id!==fixtureHostelReader?['hostel.inventory.manage']:[]),...hostelAttendanceFixture.extraPermissions(id)],
    })),

    { id: foreign, slug: 'summit', displayName: 'Summit Academy', permissions: operationalChecklistDayFixture.permissions() },
    { id: admissionConfigurator, slug: 'fixture-admission-config', displayName: 'Fixture Admissions Configuration School', permissions: ['admissions.configure'] },
    { id: admissionReader, slug: 'fixture-admission-read', displayName: 'Fixture Admissions Reader School', permissions: ['admissions.read',...staffAdmissionDecisionFixture.readerGrants()] },
    { id: admissionDocumentsManager, slug: 'fixture-admissions-docs', displayName: 'Fixture Synthetic Admissions', permissions: ['admissions.read','admissions.documents.manage'] },
    { id: feesReader, slug: 'fixture-fees-read', displayName: 'Fixture Fees Reader School', permissions: ['fees.read'] },
    { id: offlineRecorderSchool, slug: 'fixture-fees-recorder', displayName: 'Fixture Fee Recorder School', permissions: ['fees.read','fees.payments.record'] },
    { id: offlineReverserSchool, slug: 'fixture-fees-reverser', displayName: 'Fixture Fee Reverser School', permissions: ['fees.read','fees.payments.reverse'] },
    { id: schoolAuditOnly, slug: 'fixture-audit', displayName: 'Fixture Audit School', permissions: ['audit.events.read'] },
    { id: circulationManager, slug: 'fixture-circulation-manager', displayName: 'Fixture Circulation Manager', permissions: ['library.loans.manage'] },
    { id: circulationReader, slug: 'fixture-circulation-reader', displayName: 'Fixture Circulation Reader', permissions: ['library.loans.read'] },
    { id: libraryManageSchool, slug: 'fixture-library-manage', displayName: 'Fixture Library Manager School', permissions: ['library.manage'] },
    { id: libraryReadSchool, slug: 'fixture-library-read', displayName: 'Fixture Library Reader School', permissions: ['library.read'] },
    { id: libraryDisabledSchool, slug: 'fixture-library-disabled', displayName: 'Fixture Disabled Library School', permissions: ['library.manage'] },
    { id: learningDisabledSchool, slug:'fixture-learning-disabled', displayName:'Fixture Disabled Learning', permissions:['learning.courses.manage'] },
    { id: assignmentSchool, slug:'fixture-transport-assignment', displayName:'Fixture Assignment Staff', permissions:['transport.assignments.manage','students.read'] },
    { id: assignmentNoRead, slug:'fixture-transport-no-students', displayName:'Fixture Assignment No Student Grant', permissions:['transport.assignments.manage'] },
    { id: transportScopedSchool, slug:'fixture-transport-supervisor', displayName:'Fixture Route Supervisor', permissions:['transport.routes.assigned'] },
    { id: transportNoRouteGrant, slug:'fixture-transport-no-grant', displayName:'Fixture Supervisor Without Grant', permissions:['transport.routes.assigned'] },
    { id: fixtureTripPlanner, slug:'fixture-trip-planner', displayName:'Fixture Trip Planner', permissions:['transport.trips.manage'] },
    { id: fixtureTripOperator, slug:'fixture-trip-operator', displayName:'Fixture Trip Operator', permissions:['transport.trips.assigned'] },
    { id: transportStaffManager, slug:'fixture-transport-manager', displayName:'Fixture Transport Manager', permissions:['transport.routes.manage'] },
    { id: transportStaffReader, slug:'fixture-transport-reader', displayName:'Fixture Transport Reader', permissions:['transport.routes.read',...supervisorRevokeFixture.permission] },
    { id: transportStaffDisabled, slug:'fixture-transport-disabled', displayName:'Fixture Disabled Transport', permissions:['transport.routes.manage'] },
    { id: announcementWideSchool, slug:'fixture-announcements-wide', displayName:'Fixture School-wide Announcements', permissions:['announcements.manage','schools.modules.manage'] },
    { id: announcementDisabledSchool, slug:'fixture-announcements-disabled', displayName:'Fixture Disabled Announcements', permissions:['announcements.manage'] },
    { id: guardianSchool, slug: 'cedar-guardians', displayName: 'Cedar Guardian School', permissions: [] },
    { id: instructorSchool, slug: 'pine', displayName: 'Pine Teacher School', permissions: [calendarManage, draftPermission, homeworkManage, marksEnter, 'learning.courses.manage','announcements.manage'] },
    { id: homeworkReader, slug: 'fixture-homework-read', displayName: 'Fixture Homework Reader School', permissions: [homeworkRead, submissionRead, 'learning.courses.read','announcements.read'] },
    { id: examReadSchool, slug: 'fixture-exam-read', displayName: 'Fixture Exam Reader School', permissions: [examRead] },
    { id: examManageSchool, slug: 'fixture-exam-manage', displayName: 'Fixture Exam Manager School', permissions: [examManage] },
    { id: disabledExamSchool, slug: 'fixture-exam-disabled', displayName: 'Fixture Exams Disabled School', permissions: ['academics.read', examManage] },
    { id: reportTemplateReaderSchool, slug: 'fixture-report-template-reader', displayName: 'Fixture Report Template Reader School', permissions: [reportTemplateDraft] },
    { id: reportPublisherSchool, slug: 'fixture-report-publisher', displayName: 'Fixture Report Publisher School', permissions: [reportPublishPermission] },
    { id: reportApproverSchool, slug: 'fixture-report-approver', displayName: 'Fixture Report Approver School', permissions: [reportApproverPermission] },
    { id: limited, slug: 'maple', displayName: 'Maple Academy', permissions: [calendarRead, 'students.read', 'academics.read', management] },
  ], {'Cache-Control': 'no-store'});
  const circulationPath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/library\/(loan-capabilities|lendable-copies|borrowers|loans)(?:\/([0-9a-f-]+)(\/return)?)?$/);
  const circulationIssuePath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/library\/books\/([0-9a-f-]+)\/copies\/([0-9a-f-]+)\/loans$/);
  if (circulationPath || circulationIssuePath) {
    const tenant = (circulationPath ?? circulationIssuePath)[1];
    if (![circulationManager,circulationReader].includes(tenant)) return json(403,{});
    const canIssue = tenant === circulationManager;
    const rows = (canIssue ? [...circulationRecords.values()] : []).sort((a,b)=>a.id.localeCompare(b.id));
    const after = path.searchParams.get('after') || '';
    const term = path.searchParams.get('search')?.toLowerCase() || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    const projection = (row) => ({...row, contact:'never-expose-synthetic-contact'});
    if (circulationIssuePath) {
      const [, ,bookId,copyId] = circulationIssuePath;
      if (request.method !== 'POST' || !canIssue) return json(403,{});
      const input = JSON.parse(await read(request));
      circulationFixtureLog.push({event:'issue',operationId:input.operationId});
      const found = circulationOperations.get(input.operationId);
      if (found) {
        if (found.studentId !== input.studentId || found.dueOn !== input.dueOn || found.bookId !== bookId || found.copyId !== copyId) return json(409,{});
        return json(200,projection(circulationRecords.get(found.id)));
      }
      if (bookId !== circulationFixtureBook || copyId !== circulationFixtureCopy || input.studentId !== circulationFixtureStudent) return json(404,{});
      if (rows.some((row)=>row.copyId===copyId&&!row.returnedOn)) return json(409,{});
      const loan={...circulationCopy,...circulationBorrower,id:circulationFixtureLoan,issuedOn:circulationFixtureDate,dueOn:input.dueOn,returnedOn:null};
      circulationRecords.set(loan.id,loan);
      circulationOperations.set(input.operationId,loan);
      return json(503,{}); // synthetic lost response after recording, forcing exact idempotent replay
    }
    const [,,resource,loanId,markReturn] = circulationPath;
    if (resource==='loan-capabilities' && request.method==='GET') return json(200,{canRead:true,canIssue,schoolToday:circulationFixtureDate});
    if (resource==='lendable-copies' && request.method==='GET' && canIssue) {
      response.setHeader('Cache-Control','no-store');
      circulationFixtureLog.push({event:'copies',search:term});
      const open = rows.some((row)=>row.copyId===circulationFixtureCopy&&!row.returnedOn);
      return json(200,!open && circulationCopy.copyId>after && [circulationCopy.title,circulationCopy.accessionCode]
        .some((item)=>item.toLowerCase().startsWith(term))?[circulationCopy]:[]);
    }
    if (resource==='borrowers' && request.method==='GET' && canIssue) {
      circulationFixtureLog.push({event:'borrowers',search:term});
      return json(200,circulationBorrower.studentId>after && circulationBorrower.studentName.toLowerCase().startsWith(term)
        ?[{...circulationBorrower,contact:'never-expose-synthetic-contact'}]:[]);
    }
    if (resource==='loans' && !loanId && request.method==='GET') return json(200,rows.filter((row)=>row.id>after).slice(0,limit).map(projection));
    if (resource==='loans' && loanId) {
      const row = canIssue ? circulationRecords.get(loanId) : undefined;
      if (!row) return json(404,{});
      if (!markReturn && request.method==='GET') return json(200,projection(row));
      if (markReturn && request.method==='PUT' && canIssue) {
        circulationFixtureLog.push({event:'return',loanId});
        if (!row.returnedOn) row.returnedOn=circulationFixtureDate;
        return json(200,projection(row));
      }
    }
    return json(403,{});
  }
  const libraryStaffCapability = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-library\/capability$/);
  if (libraryStaffCapability) {
    if (request.method !== 'GET' || !libraryStaffTenants.includes(libraryStaffCapability[1])) return json(403, {});
    return json(200, { enabled: true });
  }
  const libraryStaffRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/library\/books(?:\/([0-9a-f-]+)(?:\/(state|copies)(?:\/([0-9a-f-]+)\/retire)?)?)?$/);
  if (libraryStaffRoute) {
    const [, tenant, bookId, operation, copyId] = libraryStaffRoute;
    const inventory = staffLibraryFixture.get(tenant);
    if (!inventory || (request.method !== 'GET' && tenant !== libraryManageSchool)) return json(403, {});
    const publicStaff = ({copies,...book}) => ({...book, activeCopies:[...copies.values()].filter(({status}) => status === 'ACTIVE').length,
      privateFixture: 'must-not-expose-hidden-value'});
    const selected = bookId ? inventory.get(bookId) : null;
    if (bookId && !selected) return json(404, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    const paged = (rows) => [...rows].filter(({id}) => id > after).sort((a,b) => a.id.localeCompare(b.id)).slice(0, limit);
    if (request.method === 'GET' && !bookId) {
      const search = (path.searchParams.get('search') || '').toLowerCase();
      return json(200, paged([...inventory.values()].filter(({title,author,isbn}) =>
        !search || [title, author, isbn].some((text) => text?.toLowerCase().startsWith(search)))).map(publicStaff));
    }
    if (request.method === 'POST' && !bookId) {
      const {title,author,isbn} = JSON.parse(await read(request));
      if (isbn && [...inventory.values()].some((row) => row.isbn === isbn)) return json(409, {});
      const id = crypto.randomUUID();
      const draft = {id,title,author,isbn,state:'DRAFT',revision:0,copies:new Map()};
      inventory.set(id,draft);
      return json(201, publicStaff(draft));
    }
    if (request.method === 'GET' && !operation) return json(200, publicStaff(selected));
    if (request.method === 'PUT' && operation === 'state') {
      const {state,expectedRevision} = JSON.parse(await read(request));
      if (selected.revision !== expectedRevision || selected.state === 'ARCHIVED' || state === selected.state) return json(409, {});
      selected.state = state;
      selected.revision++;
      return json(200, publicStaff(selected));
    }
    if (request.method === 'GET' && operation === 'copies' && !copyId) {
      response.setHeader('Cache-Control','no-store');
      return json(200, paged(selected.copies.values()));
    }
    if (request.method === 'POST' && operation === 'copies' && !copyId) {
      const {accessionCode} = JSON.parse(await read(request));
      if (selected.state === 'ARCHIVED' || [...inventory.values()].some((entry) =>
        [...entry.copies.values()].some((copy) => copy.accessionCode === accessionCode))) return json(409, {});
      const id = crypto.randomUUID();
      const copy = {id,accessionCode,status:'ACTIVE',revision:0};
      selected.copies.set(id, copy);
      return json(201, copy);
    }
    if (request.method === 'PUT' && copyId) {
      const copy = selected.copies.get(copyId);
      if (!copy) return json(404, {});
      const {expectedRevision} = JSON.parse(await read(request));
      const ambiguous = tenant === libraryManageSchool && bookId === fixtureLibraryBook &&
        copy.accessionCode === ambiguousRetirementAccession;
      if (ambiguous) ambiguousRetirementWrites++;
      if (copy.revision !== expectedRevision || copy.status !== 'ACTIVE') return json(409, {});
      copy.status = 'RETIRED';
      copy.revision++;
      response.setHeader('Cache-Control','no-store');
      // Only this synthetic copy commits with an ambiguous reply. Count all attempts,
      // including any repeat rejected by the revision guard, without exporting data.
      return json(ambiguous ? 202 : 200, copy);
    }
    return json(405, {});
  }
  const staffQuizAPI=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(.*)$/);
  if(staffQuizAPI&&fixtureQuizSchools.includes(staffQuizAPI[1])){
    const [,tenant,tail]=staffQuizAPI;
    const allowCourse=tenant!==fixtureQuizOnlySchool;
    if(tail==='learning-capabilities')return allowCourse?json(200,{canRead:true,canManage:false}):json(403,{});
    const courseMatch=tail.match(/^academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/(learning-options|learning-courses)(?:\/([0-9a-f-]+)(?:\/(quizzes)(?:\/([0-9a-f-]+|capabilities)(?:\/(questions|publication))?)?)?)?$/);
    if(courseMatch){
      const [,year,cls,resource,courseId,quizzes,id,op]=courseMatch;
      if(year!==fixtureQuizYear||cls!==fixtureQuizClass)return json(404,{});
      if(resource==='learning-options'){
        const {classLabel,section,yearLabel}=fixtureQuizContext;
        return allowCourse?json(200,{canManage:false,subjects:[],classLabel,section,yearLabel}):json(403,{});
      }
      if(![fixtureQuizCourse,fixtureQuizArchived].includes(courseId))return json(404,{});
      if(!quizzes){
        const course={id:courseId,subjectId:'f20876b9-1889-4cfb-ba77-5eebae1d7235',subjectLabel:'Science',
          title:fixtureQuizContext.courseTitle,summary:'Fictional school lesson.',state:courseId===fixtureQuizArchived?'ARCHIVED':'PUBLISHED',revision:1};
        return allowCourse?json(200,{course,lessons:[]}):json(403,{});
      }
      if(courseId===fixtureQuizArchived)return json(404,{});
      const rows=fixtureQuizPapers.get(tenant);
      if(!rows)return json(403,{});
      response.setHeader('Cache-Control','no-store');
      const method=request.method;
      if(method==='GET'&&id==='capabilities'){fixtureQuizEvents.push({tenant,event:'capabilities'});return json(200,fixtureQuizContext);}
      if(method==='GET'&&!id){
        fixtureQuizEvents.push({tenant,event:'listed'});
        const after=path.searchParams.get('after')??'';
        return json(200,[...rows.values()].map(({quiz})=>quiz).filter(row=>row.id>after).sort((a,b)=>a.id.localeCompare(b.id))
          .slice(0,Number(path.searchParams.get('limit')??30)));
      }
      if(method==='POST'&&!id){
        const input=JSON.parse(await read(request));
        const quiz={id:crypto.randomUUID(),title:input.title,state:'DRAFT',revision:0};
        rows.set(quiz.id,{quiz,questions:[]});
        fixtureQuizEvents.push({tenant,event:'created'});
        return json(201,quiz);
      }
      const paper=rows.get(id);
      if(!paper)return json(404,{});
      if(method==='GET'&&!op){fixtureQuizEvents.push({tenant,event:'paper'});return json(200,paper);}
      const {expectedRevision,...input}=JSON.parse(await read(request));
      if(paper.quiz.revision!==expectedRevision||paper.quiz.state!=='DRAFT')return json(409,{});
      if(method==='POST'&&op==='questions'){
        paper.questions.push({...input,id:crypto.randomUUID(),position:paper.questions.length+1});
        paper.quiz.revision++;
        fixtureQuizEvents.push({tenant,event:'appended',expectedRevision});
        return json(201,paper);
      }
      if(method==='PUT'&&op==='publication'&&paper.questions.length){
        paper.quiz.state='PUBLISHED';paper.quiz.revision++;
        fixtureQuizEvents.push({tenant,event:'published',expectedRevision});
        return json(200,paper.quiz);
      }
      return json(405,{});
    }
  }
  const staffLearningCap = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/learning-capabilities$/);
  if (staffLearningCap) {
    const tenant=staffLearningCap[1];
    if (![instructorSchool,homeworkReader].includes(tenant) || request.method!=='GET') return json(403,{});
    return json(200,{canRead:true,canManage:tenant===instructorSchool});
  }
  const staffLearning = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/(learning-courses|learning-options)(?:\/([0-9a-f-]+)(?:\/(lessons|publication|draft)(?:\/([0-9a-f-]+))?)?)?$/);
  if (staffLearning) {
    const [,,yearId,classId,resource,courseId,op,lessonId]=staffLearning;
    const tenant=staffLearning[1];
    const group=instructorClasses.find((row)=>row.yearId===yearId&&row.classId===classId);
    if (![instructorSchool,homeworkReader].includes(tenant)||!group) return json(403,{});
    const mayManage=tenant===instructorSchool;
    const subject={id:fixtureLearningSubject,code:'SCI',label:'Fixture Science'};
    if (resource==='learning-options'&&request.method==='GET')
      return json(200,{canManage:mayManage,subjects:mayManage?[subject]:[],classLabel:group.label,section:group.section,yearLabel:group.yearLabel});
    const key=tenant+':'+yearId+':'+classId;
    if (!fixtureLearningRecords.has(key)) fixtureLearningRecords.set(key,new Map());
    const rows=fixtureLearningRecords.get(key);
    if (!mayManage && !rows.size) rows.set(fixtureReadCourse,{
      course:{id:fixtureReadCourse,subjectId:subject.id,subjectLabel:subject.label,title:'Fixture published science',
        summary:'Already available to class readers.',state:'PUBLISHED',revision:2},
      lessons:[{id:'17796f40-1ccc-49ee-b139-c466b5af732e',position:1,title:'Fixture reading',body:'A private published reading.'}],
    });
    const found=rows.get(courseId);
    const safeCourse=({course})=>({...course,staffSubject:'never-expose-learning-staff'});
    if (request.method==='GET'&&!courseId) {
      const after=path.searchParams.get('after')||'',limit=Number(path.searchParams.get('limit')||'30');
      return json(200,[...rows.values()].filter(({course})=>course.id>after&&(mayManage||course.state==='PUBLISHED'))
        .sort((a,b)=>a.course.id.localeCompare(b.course.id)).slice(0,limit).map(safeCourse));
    }
    if (request.method==='GET'&&courseId&&!op)
      return found&&(mayManage||found.course.state==='PUBLISHED')?json(200,{course:safeCourse(found),lessons:found.lessons}):json(404,{});
    if (!mayManage) return json(403,{});
    if (request.method==='POST'&&!courseId) {
      const input=JSON.parse(await read(request));
      if (input.subjectId!==subject.id) return json(404,{});
      const draft={course:{...input,id:crypto.randomUUID(),subjectLabel:subject.label,state:'DRAFT',revision:0},lessons:[]};
      rows.set(draft.course.id,draft);
      return json(201,safeCourse(draft));
    }
    if (!found) return json(404,{});
    if (request.method==='POST'&&op==='lessons') {
      const input=JSON.parse(await read(request));
      if (found.course.revision!==input.expectedRevision||found.course.state!=='DRAFT') return json(409,{});
      const lesson={id:crypto.randomUUID(),position:found.lessons.length+1,title:input.title,body:input.body};
      found.lessons.push(lesson);found.course.revision++;
      return json(201,lesson);
    }
    if (request.method==='PUT'&&op==='draft'&&!lessonId) {
      const input=JSON.parse(await read(request));
      if (found.course.state!=='DRAFT'||found.course.revision!==input.expectedRevision) return json(409,{});
      found.course.title=input.title;found.course.summary=input.summary;found.course.revision++;
      fixtureLearningEdits.push({courseId,kind:'metadata',expectedRevision:input.expectedRevision});
      return json(200,safeCourse(found));
    }
    if (request.method==='PUT'&&op==='lessons'&&lessonId) {
      const input=JSON.parse(await read(request));
      if (found.course.state!=='DRAFT'||found.course.revision!==input.expectedRevision) return json(409,{});
      const lesson=found.lessons.find((row)=>row.id===lessonId);
      if(!lesson) return json(404,{});
      lesson.title=input.title;lesson.body=input.body;found.course.revision++;
      fixtureLearningEdits.push({courseId,kind:'lesson',position:lesson.position,expectedRevision:input.expectedRevision});
      return json(200,lesson);
    }
    if (request.method==='PUT'&&op==='publication') {
      const {state,expectedRevision}=JSON.parse(await read(request));
      const incomplete=fixtureLearningIncompletePublications.get(courseId);
      if(incomplete)incomplete.attempts++;
      if (expectedRevision!==found.course.revision) return json(409,{});
      if (state==='PUBLISHED'?(found.course.state!=='DRAFT'||!found.lessons.length):(state!=='ARCHIVED'||found.course.state!=='PUBLISHED'))
        return json(409,{});
      fixtureLearningMutations.push({courseId,state,expectedRevision});
      found.course.state=state;found.course.revision++;
      if(incomplete&&!incomplete.emitted&&state==='PUBLISHED'){
        incomplete.emitted=true;
        response.writeHead(200,{'Content-Type':'application/json','Content-Range':'bytes 0-10/512'});
        response.end(JSON.stringify(safeCourse(found)));
        return;
      }
      return json(200,safeCourse(found));
    }
    return json(405,{});
  }
  const assignmentAPI=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/transport\/(assignment-capabilities|assignment-route-options|students)(?:\/([0-9a-f-]+)\/(stops|assignment-options|assignment)(?:\/([0-9a-f-]+)\/revoke)?)?$/);
  if(assignmentAPI){
    const [,tenant,resource,exact,side,assignmentId]=assignmentAPI;
    if(tenant!==assignmentSchool)return json(403,{});
    if(resource==='assignment-capabilities'&&request.method==='GET')return json(200,{canManage:true});
    if(resource==='assignment-route-options'&&request.method==='GET'){
      if(!exact){
        fixtureAssignmentEvents.push({event:'options'});
        return json(200,path.searchParams.get('after')?[]:[fixtureAssignmentTitle]);
      }
      if(exact!==assignmentRoute||side!=='stops')return json(404,{});
      fixtureAssignmentEvents.push({event:'stops'});
      return json(200,assignmentStopsFixture);
    }
    if(resource!=='students'||!fixtureAssignmentStudents.has(exact))return json(404,{});
    if(side==='assignment-options'&&request.method==='GET')return json(200,{eligible:exact===assignmentStudent});
    if(side!=='assignment')return json(404,{});
    const active=[...fixtureAssignments.values()].find((row)=>row.active&&row.student===exact);
    const show=({student,...row})=>({...row,otherStudent:'never-show-another-student'});
    if(request.method==='GET'){
      // This exact native assignment read emits private no-store on success.
      if(active)response.setHeader('Cache-Control','no-store');
      return active?json(200,show(active)):json(404,{});
    }
    if(request.method==='POST'&&!assignmentId){
      if(active)return json(409,{});
      const input=JSON.parse(await read(request));
      const stop=assignmentStopsFixture.find(({id})=>id===input.stopId);
      if(exact!==assignmentStudent||input.routeId!==assignmentRoute||!stop)return json(404,{});
      const record={student:exact,id:crypto.randomUUID(),routeId:assignmentRoute,routeLabel:fixtureAssignmentTitle.label,
        stopId:stop.id,stopLabel:stop.label,pickup:stop.pickup,dropOff:stop.dropOff,timezone:'Asia/Kolkata',assignedOn:'2026-11-26',active:true};
      fixtureAssignments.set(record.id,record);
      fixtureAssignmentEvents.push({event:'assigned',record:record.id});
      return json(201,show(record));
    }
    if(request.method==='PUT'&&assignmentId){
      const record=fixtureAssignments.get(assignmentId);
      if(!record||record.student!==exact)return json(404,{});
      if(record.active){record.active=false;fixtureAssignmentEvents.push({event:'revoked',record:record.id});}
      else fixtureAssignmentEvents.push({event:'revoke-replayed',record:record.id});
      return json(200,show(record));
    }
    return json(405,{});
  }
  const fixtureTripDiscovery=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/transport\/trip-(capabilities|routes)$/);
  if(fixtureTripDiscovery) {
    const [,tenant,mode]=fixtureTripDiscovery;
    if(!fixtureTripRecords.has(tenant)||request.method!=='GET')return json(403,{});
    const canPlan=tenant===fixtureTripPlanner;
    if(mode==='capabilities')return json(200,{canRead:true,canPlan,schoolToday:fixtureSchoolToday,timezone:'Asia/Kolkata'});
    const after=path.searchParams.get('after')||'';
    return json(200,fixtureTripRoutes.filter((item)=>item.id>after&&(canPlan||item.id===fixtureTripRoute)));
  }
  const fixtureTripPath=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/transport\/routes\/([0-9a-f-]+)\/trips(?:\/([0-9a-f-]+)(?:\/(state|riders)(?:\/([0-9a-f-]+)\/mark)?)?)?$/);
  if(fixtureTripPath) {
    const [,tenant,route,id,mode,student]=fixtureTripPath;
    const rows=fixtureTripRecords.get(tenant);
    const manager=tenant===fixtureTripPlanner;
    if(!rows)return json(403,{});
    if(route!==fixtureTripRoute){
      if(manager&&route===fixtureTripSibling&&request.method==='GET'&&!id)return json(200,[]);
      return json(404,{});
    }
    const selected=rows.get(id);
    const present=({riders,...row})=>row;
    const page=(items,key)=>items.filter((item)=>item[key]>(path.searchParams.get('after')||''))
      .sort((a,b)=>a[key].localeCompare(b[key])).slice(0,Number(path.searchParams.get('limit')||'40'));
    if(request.method==='GET'&&!id){
      const from=path.searchParams.get('from'),to=path.searchParams.get('to');
      return json(200,page([...rows.values()].filter((row)=>row.serviceOn>=from&&row.serviceOn<=to),'id').map(present));
    }
    if(request.method==='POST'&&!id){
      if(!manager)return json(403,{});
      const {serviceOn,direction}=JSON.parse(await read(request));
      const newId=crypto.randomUUID();
      const planned={id:newId,serviceOn,direction,state:'READY',revision:0,riders:[]};
      rows.set(newId,planned);fixtureTripEvents.push({event:'planned',id:newId});
      return json(201,present(planned));
    }
    if(!selected)return json(404,{});
    if(request.method==='GET'&&!mode)return json(200,present(selected));
    if(request.method==='GET'&&mode==='riders'&&!student)
      return json(200,page(selected.riders,'studentId').map((row)=>({...row,privateName:'never-show-unrelated-rider',phone:'never-show-contact'})));
    if(request.method==='PUT'&&mode==='state'){
      const {state,expectedRevision}=JSON.parse(await read(request));
      if(selected.revision!==expectedRevision)return json(409,{});
      if(state==='STARTED'){
        if(selected.state!=='READY'||selected.serviceOn!==fixtureSchoolToday)return json(409,{});
        selected.riders=[{studentId:fixtureRider,studentName:'Fictional frozen rider',stopLabel:'Synthetic boarding stop',mark:'UNMARKED',revision:0}];
      }else if(state==='ENDED'){if(selected.state!=='STARTED')return json(409,{});}
      else if(!manager||state!=='CANCELLED'||!['READY','STARTED'].includes(selected.state))return json(403,{});
      selected.state=state;selected.revision++;fixtureTripEvents.push({event:state,id});
      return json(200,present(selected));
    }
    if(request.method==='PUT'&&mode==='riders'&&student){
      const rider=selected.riders.find((row)=>row.studentId===student);
      const {mark,expectedRevision}=JSON.parse(await read(request));
      if(!rider||selected.state!=='STARTED'||rider.revision!==expectedRevision||
        !['ABSENT',selected.direction==='PICKUP'?'BOARDED':'DROPPED_OFF'].includes(mark))return json(409,{});
      rider.mark=mark;rider.revision++;fixtureTripEvents.push({event:mark,id});
      return json(200,rider);
    }
    return json(405,{});
  }
  if(await supervisorRevokeFixture.api({path,request,response,read,json,accessToken}))return;
  const transportStaff=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/transport\/(route-capabilities|routes)(?:\/([0-9a-f-]+)(?:\/(draft|stops|publication)(?:\/([0-9a-f-]+))?)?)?$/);
  if (transportStaff) {
    const [,tenant,resource,id,operation,stopId]=transportStaff;
    if([transportScopedSchool,transportNoRouteGrant].includes(tenant)){
      const active=tenant===transportScopedSchool&&transportScopeGrant;
      if(request.method!=='GET')return json(403,{});
      if(resource==='route-capabilities')return active?json(200,{canRead:true,canManage:false,timezone:'Asia/Kolkata'}):json(403,{});
      if(!id){
        const after=path.searchParams.get('after')||'';
        const only=supervisorFixtureRoutes.get(transportScopedAllowed);
        return json(200,active&&only.route.id>after?[only.route]:[]);
      }
      const selected=supervisorFixtureRoutes.get(id);
      if(operation||!active||id!==transportScopedAllowed||!selected)return json(404,{});
      return json(200,selected);
    }
    const records=transportRecords.get(tenant);
    if(!records)return json(403,{});
    const manage=tenant===transportStaffManager;
    if(resource==='route-capabilities'&&request.method==='GET')return json(200,{canRead:true,canManage:manage,timezone:'Asia/Kolkata'});
    const show=(row)=>({...row.route,staffSubject:'never-expose-transport-identity'});
    const found=records.get(id);
    if(request.method==='GET'&&!id) {
      const after=path.searchParams.get('after')||'',limit=Number(path.searchParams.get('limit')||'40');
      return json(200,[...records.values()].filter((item)=>item.route.id>after&&(manage||item.route.state==='PUBLISHED'))
        .sort((a,b)=>a.route.id.localeCompare(b.route.id)).slice(0,limit).map(show));
    }
    if(request.method==='GET'&&id&&!operation)return found&&(manage||found.route.state==='PUBLISHED')
      ?json(200,{route:show(found),stops:found.stops}):json(404,{});
    if(!manage)return json(403,{});
    if(request.method==='POST'&&!id){
      const {code,label}=JSON.parse(await read(request));
      if([...records.values()].some((item)=>item.route.code===code))return json(409,{});
      const row={route:{code,label,id:crypto.randomUUID(),state:'DRAFT',revision:0},stops:[]};
      records.set(row.route.id,row);
      return json(201,show(row));
    }
    if(!found)return json(404,{});
    const input=JSON.parse(await read(request));
    if(found.route.revision!==input.expectedRevision)return json(409,{});
    if(operation==='publication'&&request.method==='PUT'){
      if(input.state==='PUBLISHED'?found.route.state!=='DRAFT'||!found.stops.length:
          input.state!=='ARCHIVED'||found.route.state!=='PUBLISHED'||syntheticTransportArchiveBlocked)return json(409,{});
      found.route.state=input.state;found.route.revision++;
      transportStates.push({id,state:input.state,revision:input.expectedRevision});
      return json(200,show(found));
    }
    if(found.route.state!=='DRAFT')return json(409,{});
    if(operation==='draft'&&request.method==='PUT'){
      found.route.label=input.label;found.route.revision++;
      return json(200,show(found));
    }
    if(operation==='stops'&&['POST','PUT'].includes(request.method)){
      let stop=stopId?found.stops.find((row)=>row.id===stopId):undefined;
      if(stopId&&!stop)return json(404,{});
      if(!input.pickup&&!input.dropOff)return json(400,{});
      if(!stop){stop={id:crypto.randomUUID(),position:found.stops.length+1};found.stops.push(stop);}
      stop.label=input.label;stop.pickup=input.pickup;stop.dropOff=input.dropOff;found.route.revision++;
      return json(stopId?200:201,stop);
    }
    return json(405,{});
  }
  const staffNews=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/announcements(?:\/(capabilities|[0-9a-f-]+)(?:\/(draft|publication))?)?$/);
  if(staffNews) {
    const [,tenant,id,operation]=staffNews;
    if(![announcementWideSchool,instructorSchool,homeworkReader].includes(tenant))return json(403,{});
    const canManage=tenant!==homeworkReader, schoolWideManage=tenant===announcementWideSchool;
    if(id==='capabilities'&&request.method==='GET')return json(200,{canRead:true,canManage,schoolWideManage});
    const create=!id&&request.method==='POST';
    const input=create?JSON.parse(await read(request)):null;
    const year=create?input.yearId:path.searchParams.get('year');
    const cls=create?input.classId:path.searchParams.get('schoolClass');
    if((year===null)!==(cls===null))return json(400,{});
    if(cls&&!(tenant===announcementWideSchool?false:
      instructorClasses.some((group)=>group.yearId===year&&group.classId===cls)))return json(403,{});
    const manage=cls?canManage:schoolWideManage;
    if(request.method!=='GET'&&!manage)return json(403,{});
    const key=tenant+':'+year+':'+cls;
    if(!staffAnnouncementRecords.has(key))staffAnnouncementRecords.set(key,new Map());
    const rows=staffAnnouncementRecords.get(key);
    if(!rows.size&&!manage&&!cls)rows.set(seededStaffAnnouncement,{
      id:seededStaffAnnouncement,yearId:null,classId:null,title:'Published school fixture',body:'Only published school news.',
      state:'PUBLISHED',revision:1,publishedAt:'2026-11-26T09:00:00Z',
    });
    if(!rows.size&&!manage&&cls)rows.set(seededStaffAnnouncement,{
      id:seededStaffAnnouncement,yearId:year,classId:cls,title:'Published class fixture',body:'Only published class news.',
      state:'PUBLISHED',revision:1,publishedAt:'2026-11-26T09:00:00Z',
    });
    const projection=(record)=>({...record,privateStaff:'must-not-show-synthetic-announcement-staff'});
    const navigation=staffDraftNavigationMode&&manage&&tenant===instructorSchool&&
      year===instructorYear&&cls===instructorClasses[0].classId;
    if(request.method==='GET'&&!id){
      const after=path.searchParams.get('after')||'',limit=Number(path.searchParams.get('limit')||'40');
      const seeded=navigation?staffDraftNavigationPage.map((draft)=>({...draft,yearId:year,classId:cls})):[];
      return json(200,[...rows.values(),...seeded].filter((row)=>row.id>after&&(manage||row.state==='PUBLISHED'))
        .sort((a,b)=>a.id.localeCompare(b.id)).slice(0,limit).map(projection));
    }
    const current=rows.get(id);
    if(request.method==='GET'&&id&&!operation)return current&&(manage||current.state==='PUBLISHED')?json(200,projection(current)):json(404,{});
    if(create){
      const draft={id:crypto.randomUUID(),yearId:year,classId:cls,title:input.title,body:input.body,state:'DRAFT',revision:0,publishedAt:null};
      rows.set(draft.id,draft);
      staffAnnouncementChanges.push({id:draft.id,event:'create',year,cls});
      return json(navigation&&staffDraftNavigationMode==='unconfirmed'?202:201,projection(draft));
    }
    if(!current||request.method!=='PUT')return json(404,{});
    const patch=JSON.parse(await read(request));
    const incomplete=operation==='publication'?staffAnnouncementIncompleteReplies.get(id):null;
    if(incomplete)incomplete.attempts++;
    if(current.revision!==patch.expectedRevision)return json(409,{});
    if(operation==='draft'){
      if(current.state!=='DRAFT')return json(409,{});
      current.title=patch.title;current.body=patch.body;current.revision++;
      staffAnnouncementChanges.push({id,event:'edit',year,cls});
      return json(200,projection(current));
    }
    if(operation==='publication'){
      if(patch.state==='PUBLISHED'?current.state!=='DRAFT':patch.state!=='WITHDRAWN'||current.state!=='PUBLISHED')return json(409,{});
      current.state=patch.state;current.revision++;
      current.publishedAt??='2026-11-26T09:20:00Z';
      staffAnnouncementChanges.push({id,event:patch.state,year,cls});
      if(incomplete?.attempts===1){
        response.writeHead(200,{'Content-Type':'application/json','Content-Range':'bytes 0-10/512'});
        response.end(JSON.stringify(projection(current)));
        return;
      }
      return json(200,projection(current));
    }
    return json(405,{});
  }
  if (await operationalChecklistDayFixture.handle({path,request,read,json,school:foreign,accessToken})) return;
  if (await ownStaffTimeFixture.handle({path,request,read,json,accessToken})) return;
  if (await graduationFixture.handle({path,request,read,json,accessToken})) return;
  if (await datedLessonPlanFixture.handle({path,request,read,json,accessToken})) return;
  if (await classActivityFixture.handle({path,request,read,json,accessToken})) return;
  if (await classParticipationFixture.handle({path,request,json,accessToken})) return;
  if (await classParticipationRecordFixture.handle({path,request,read,json,accessToken})) return;
  if (await admissionsSetupFixture.handle({path,request,json,accessToken})) return;
  if (await ownConferenceScheduleFixture.handle({path,request,json,accessToken})) return;
  if (await classAgendaFixture.handle({path,request,json,accessToken})) return;
  if (await placementProvenanceFixture.handle({path,request,json,accessToken})) return;
  if (await workspaceQuickLinksFixture.handle({path,request,read,json,accessToken})) return;
  if (await orphanHelpdeskRecoveryFixture.handle({path,request,read,json,accessToken})) return;
  if (await operationalFollowUpsFixture.handle({path,request,read,json,accessToken})) return;
  if (await reportCardSourceReviewFixture.handle({path,request,json,accessToken})) return;
  const schoolAuditRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/audit-events$/);
  if (schoolAuditRoute) {
    const tenant = schoolAuditRoute[1];
    const from = path.searchParams.get('from'), to = path.searchParams.get('to');
    const prefix = path.searchParams.get('prefix'), after = path.searchParams.get('after');
    const limit = Number(path.searchParams.get('limit') || '50');
    schoolAuditCalls.push({tenant, method: request.method, from, to, prefix, after, limit});
    if (tenant !== schoolAuditOnly) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    const index = after === null ? -1 : schoolAuditRows.findIndex((row) => row.cursor === after);
    if (after && index < 0) return json(400, {});
    return json(200, schoolAuditRows.slice(index + 1)
      .filter((row) => Date.parse(row.occurredAt) >= Date.parse(from) && Date.parse(row.occurredAt) < Date.parse(to) &&
        (!prefix || row.action.startsWith(prefix))).slice(0, limit));
  }
  const gradingScaleRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/exam-grading-scales(?:\/([0-9a-f-]+))?$/);
  if (gradingScaleRoute) {
    const [, tenant, id] = gradingScaleRoute;
    if (![school, examManageSchool].includes(tenant)) return json(403, {});
    const schoolScales = [...fixtureScales.values()].filter((row) => row.tenant === tenant);
    const present = ({ tenant: _tenant, ...record }) => record;
    if (request.method === 'GET' && id) {
      const record = schoolScales.find((row) => row.id === id);
      return record ? json(200, present(record)) : json(404, {});
    }
    if (request.method === 'GET' && !id) {
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      return json(200, schoolScales.filter((row) => row.id > after &&
        !schoolScales.some((candidate) => candidate.key === row.key && candidate.version > row.version))
        .sort((a,b) => a.id.localeCompare(b.id)).slice(0, limit).map(({tenant: _tenant, bands: _bands, ...summary}) => summary));
    }
    if (request.method !== 'POST' || id) return json(405, {});
    const { key, label, expectedVersion, bands } = JSON.parse(await read(request));
    const previous = Math.max(0, ...schoolScales.filter((row) => row.key === key).map((row) => row.version));
    if (previous !== expectedVersion) return json(409, {});
    if (typeof key !== 'string' || !/^[a-z][a-z0-9-]{0,39}$/.test(key) || !label?.trim() ||
        !Array.isArray(bands) || !bands.length || bands.length > 20 || !bands.some((band) => band.minimumPercent === 0) ||
        new Set(bands.map(({minimumPercent}) => minimumPercent)).size !== bands.length ||
        new Set(bands.map(({gradeLabel}) => gradeLabel.toUpperCase())).size !== bands.length ||
        bands.some(({minimumPercent, gradeLabel}) => typeof minimumPercent !== 'number' ||
          minimumPercent < 0 || minimumPercent > 100 || Number(minimumPercent.toFixed(2)) !== minimumPercent || !gradeLabel?.trim()))
      return json(400, {});
    const record = { tenant, id: crypto.randomUUID(), key, label, version: previous + 1,
      bands: bands.sort((a,b) => b.minimumPercent - a.minimumPercent) };
    fixtureScales.set(record.id, record);
    return json(201, present(record));
  }
  const markList = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/exam-mark-sessions$/);
  if (markList) {
    const [, tenant] = markList;
    if (![school, instructorSchool, examManageSchool].includes(tenant)) return json(403, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    const page = fixtureMarkExams.filter((row) => row.tenant === tenant && row.withinScope && row.id > after)
      .sort((a,b) => a.id.localeCompare(b.id)).slice(0, limit);
    return json(200, page.map(({ tenant: _tenant, withinScope: _scope, ...row }) => row));
  }
  const markRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/exam-sessions\/([0-9a-f-]+)\/(mark-roster-mode|mark-roster|mark-policy|students\/([0-9a-f-]+)\/mark)(\/state)?$/);
  if (markRoute) {
    const [, tenant, exam, kind, student, stateRoute] = markRoute;
    const spec = fixtureMarkExams.find((row) => row.tenant === tenant && row.id === exam && row.withinScope);
    if (!spec) return json(404, {});
    if (kind === 'mark-policy') {
      if (![school, examManageSchool].includes(tenant) || request.method !== 'POST') return json(403, {});
      if (spec.maximumPoints !== null || spec.state === 'CANCELLED') return json(409, {});
      const { maximumPoints, gradingScaleId = null } = JSON.parse(await read(request));
      if (typeof maximumPoints !== 'number' || maximumPoints < 0.01 || maximumPoints > 999999.99) return json(400, {});
      if (gradingScaleId !== null && fixtureScales.get(gradingScaleId)?.tenant !== tenant) return json(404, {});
      spec.maximumPoints = maximumPoints;
      return json(201, { maximumPoints, gradingScaleId });
    }
    if (![school, instructorSchool].includes(tenant)) return json(403, {});
    if (kind === 'mark-roster-mode' && request.method === 'GET') {
      response.setHeader('Cache-Control','no-store');
      return json(200,{schoolId:tenant,examId:exam,mode:'LEGACY',firstAvailable:false,recordedAvailable:false});
    }
    if (kind === 'mark-roster' && request.method === 'GET')
      return json(200, fixtureMarkStudent.studentId > (path.searchParams.get('after') || '') ? [fixtureMarkStudent] : []);
    if (student !== fixtureMarkStudent.studentId) return json(404, {});
    if (teacherMarkReceiptFixture && tenant === instructorSchool && exam === seededTeacherExam) {
      if (request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
      const prior = { revision: teacherMarkReceiptFixture.revision, version: 1, approvedVersion: null,
        releasedVersion: null, status: 'SCORED', points: 8.25, maximumPoints: spec.maximumPoints };
      response.setHeader('Cache-Control', 'no-store');
      if (request.method === 'GET' && !stateRoute) return json(200, prior);
      if (stateRoute) {
        if (request.method !== 'GET') teacherMarkReceiptFixture.transitions++;
        return json(403, {});
      }
      if (request.method !== 'PUT') return json(405, {});
      const {status,points,expectedRevision} = JSON.parse(await read(request));
      teacherMarkReceiptFixture.writes.push({status,points,expectedRevision});
      if (status !== 'SCORED' || points !== 6.25 || expectedRevision !== prior.revision) return json(409, {});
      // A plausible body is not a committed mark. Keep the synthetic previous read exact.
      return json(202, { ...prior, revision: prior.revision + 1, version: 2, status, points });
    }
    const current = savedMarks.get(exam);
    if (request.method === 'GET' && !stateRoute) {
      if (examMarkDecisionFixture && tenant === school && exam === examMarkDecisionId &&
          request.headers.authorization === 'Bearer ' + accessToken) examMarkDecisionFixture.exactReads++;
      return current ? json(200, current) : json(404, {});
    }
    if (request.method !== 'PUT' || (stateRoute && tenant !== school)) return json(403, {});
    const data = JSON.parse(await read(request));
    const traceDecision = examMarkDecisionFixture && tenant === school && exam === examMarkDecisionId && stateRoute &&
      request.headers.authorization === 'Bearer ' + accessToken;
    if (traceDecision) examMarkDecisionFixture.transitions.push(data);
    if (data.expectedRevision !== (current?.revision ?? 0)) return json(409, {});
    let changed;
    if (stateRoute) {
      if (!current) return json(404, {});
      changed = { ...current, revision: current.revision + 1 };
      if (data.action === 'APPROVE' && current.version === data.version && !current.approvedVersion) changed.approvedVersion = data.version;
      else if (data.action === 'RELEASE' && current.version === data.version && current.approvedVersion === data.version &&
        current.releasedVersion !== data.version && spec.state === 'PUBLISHED') changed.releasedVersion = data.version;
      else if (data.action === 'WITHDRAW' && current.releasedVersion === data.version) changed.releasedVersion = null;
      else return json(409, {});
    } else {
      if (spec.maximumPoints === null) return json(404, {});
      if (!['SCORED','ABSENT','EXEMPT'].includes(data.status) || (data.status === 'SCORED') !== (data.points !== null) ||
          (data.points !== null && (typeof data.points !== 'number' || data.points > spec.maximumPoints))) return json(400, {});
      changed = { revision: (current?.revision ?? 0) + 1, version: (current?.version ?? 0) + 1, approvedVersion: null,
        releasedVersion: current?.releasedVersion ?? null, status: data.status, points: data.points, maximumPoints: spec.maximumPoints };
    }
    savedMarks.set(exam, changed);
    // The exact release committed, but the client got no acknowledgement.
    if (traceDecision && data.action === 'RELEASE') return json(503, {});
    return json(200, changed);
  }
  const staffExamRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/exam-sessions(?:\/([0-9a-f-]+)\/state)?$/);
  if (staffExamRoute) {
    const [, tenant, id] = staffExamRoute;
    if (![school, examReadSchool, examManageSchool].includes(tenant)) return json(403, {});
    const show = ({ tenant: _tenant, ...row }) => row;
    if (!id && request.method === 'GET') {
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      return json(200, fixtureStaffExams.filter((row) => row.tenant === tenant && row.id > after)
        .sort((a,b) => a.id.localeCompare(b.id)).slice(0, limit).map(show));
    }
    if (![school, examManageSchool].includes(tenant)) return json(403, {});
    if (!id && request.method === 'POST') {
      const target = JSON.parse(await read(request));
      const { yearId, termId, classId, subjectId, title, examOn, startsAt, endsAt, room } = target;
      const cls = classes.get(classId);
      const term = curriculumTerms.get(yearId)?.find((row) => row.id === termId);
      const subject = curriculumSubjects.get(yearId)?.find((row) => row.id === subjectId);
      if (tenant !== school || !cls || cls.yearId !== yearId || !term || !subject) return json(404, {});
      if (!title?.trim() || examOn < term.startsOn || examOn > term.endsOn || startsAt >= endsAt) return json(400, {});
      if (fixtureStaffExams.some((row) => row.tenant === tenant && row.examOn === examOn && row.state !== 'CANCELLED' &&
        row.startsAt < endsAt && row.endsAt > startsAt &&
        (row.classId === classId || (room && row.room?.toLowerCase() === room.toLowerCase())))) return json(409, {});
      const created = { ...target, id: crypto.randomUUID(), tenant, title: title.trim(), classLabel: cls.label, section: cls.section,
        subjectLabel: subject.label, state: 'DRAFT', revision: 0 };
      fixtureStaffExams.push(created);
      return json(201, show(created));
    }
    if (id && request.method === 'PUT') {
      const row = fixtureStaffExams.find((value) => value.tenant === tenant && value.id === id);
      if (!row) return json(404, {});
      const { state, expectedRevision } = JSON.parse(await read(request));
      if (!['DRAFT','PUBLISHED','CANCELLED'].includes(state)) return json(400, {});
      if (row.state === 'CANCELLED' || row.revision !== expectedRevision) return json(409, {});
      row.state = state;
      row.revision++;
      return json(200, show(row));
    }
    return json(405, {});
  }
  const draftRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/fee-plans\/([0-9a-f-]+)\/draft-invoices\/([0-9a-f-]+)$/);
  if (draftRoute) {
    const [, tenant, planId, studentId] = draftRoute;
    if (tenant !== school || request.method !== 'PUT') return json(403, {});
    const current = [...fixtureInvoiceRecords.values()].find(({invoice}) => invoice.planId === planId && invoice.studentId === studentId);
    if (current) return json(200, current);
    const feePlan = fixtureFeePlans.get(planId);
    if (!feePlan) return json(404, {});
    const {expectedPlanRevision} = JSON.parse(await read(request));
    if (feePlan.plan.revision !== expectedPlanRevision) return json(409, {});
    if (!feePlan.plan.published || studentId !== fixtureStudentId) return json(422, {});
    const { currency, currencyMinorDigits } = feePlan.plan;
    const value = { invoice: { id: fixtureInvoiceId, planId, studentId, reference: 'FEE-FIXTURE-01', state: 'DRAFT',
      currency, currencyMinorDigits, createdAt: '2026-11-26T08:00:00Z', issuedAt: null, revision: 0 },
      lines: feePlan.lines, totalMinor: feePlan.totalMinor };
    fixtureInvoiceRecords.set(value.invoice.id, value);
    return json(200, value);
  }
  const offlineFeeRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/fee-invoices\/([0-9a-f-]+)\/recorded-payments(?:\/([0-9a-f-]+)\/reverse)?$/);
  if (offlineFeeRoute) {
    const [, tenant, id, paymentId] = offlineFeeRoute;
    if (staffInvoiceReturnFixture && tenant === feesReader && id === offlineFeeInvoiceId) {
      if (request.method !== 'GET') {
        staffInvoiceReturnFixture.writes++;
        return json(405, {});
      }
      staffInvoiceReturnFixture.ledgerProbes++;
    }
    if (!offlineFixtureTenants.has(tenant)) return json(403, {});
    if (id !== offlineFeeInvoiceId) return json(404, {});
    const finder = offlineReceiptFinder !== null && tenant === feesReader;
    if (finder) {
      offlineReceiptFinder.push({ method: request.method, limit: path.searchParams.get('limit'), after: path.searchParams.get('after') });
      if (request.method !== 'GET' || paymentId) return json(405, {});
    }
    const rows = finder ? new Map([[familyReceiptRows[1].id, familyReceiptRows[1]]]) : offlineFixturePayments.get(tenant) ?? new Map();
    const recordedMinor = [...rows.values()].filter((row) => !row.reversed).reduce((sum, row) => sum + row.amountMinor, 0);
    if (request.method === 'GET' && !paymentId) {
      response.setHeader('Cache-Control', 'no-store');
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      return json(200, {balance: {currency: 'KWD', currencyMinorDigits: 3, invoiceMinor: 1234,
        recordedMinor, remainingMinor: 1234 - recordedMinor},
        payments: [...rows.values()].filter((row) => row.id > after).sort((a, b) => a.id.localeCompare(b.id)).slice(0, limit)});
    }
    if (request.method === 'POST' && !paymentId) {
      if (tenant !== school && tenant !== offlineRecorderSchool) return json(403, {});
      const {operationId, method, amountMinor, receivedOn} = JSON.parse(await read(request));
      if (receivedOn !== '2026-11-26') return json(400, {});
      const op = tenant + ':' + operationId;
      const saved = offlineFixtureOperations.get(op);
      if (saved) {
        if (saved.method !== method || saved.amountMinor !== amountMinor || saved.receivedOn !== receivedOn) return json(409, {});
        return json(200, rows.get(saved.id));
      }
      if (amountMinor > 1234 - recordedMinor) return json(409, {});
      const receiptId = crypto.randomUUID();
      const receipt = {id: receiptId, receiptReference: 'RCPT-' + receiptId.replaceAll('-', '').toUpperCase(),
        method, amountMinor, receivedOn, createdAt: '2026-11-26T09:00:00Z', reversed: false, reversedAt: null,
        privateFixtureField: 'must-not-leak-account-value'};
      offlineFixtureOperations.set(op, receipt);
      rows.set(receiptId, receipt);
      offlineFixturePayments.set(tenant, rows);
      // Simulate a saved operation whose first response was lost.
      return amountMinor === 501 ? json(503, {}) : json(201, receipt);
    }
    if (request.method === 'PUT' && paymentId) {
      if (tenant !== school && tenant !== offlineReverserSchool) return json(403, {});
      const row = rows.get(paymentId);
      if (!row) return json(404, {});
      const {reason} = JSON.parse(await read(request));
      if (row.reversed) return offlineFixtureReversals.get(paymentId) === reason ? json(200, row) : json(409, {});
      const reversed = {...row, reversed: true, reversedAt: '2026-11-26T09:03:00Z'};
      rows.set(paymentId, reversed);
      offlineFixtureReversals.set(paymentId, reason);
      return json(200, reversed);
    }
    return json(405, {});
  }
  const staffInvoicesRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/fee-invoices(?:\/([0-9a-f-]+)(\/issue)?)?$/);
  if (staffInvoicesRoute) {
    const [, tenant, id, issuance] = staffInvoicesRoute;
    if (staffInvoiceReturnFixture && tenant === feesReader && (!id || id === offlineFeeInvoiceId)) {
      if (request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
      if (request.method !== 'GET' || issuance) {
        staffInvoiceReturnFixture.writes++;
        return json(405, {});
      }
      response.setHeader('Cache-Control', 'no-store');
      const exact = makeOfflineFixtureInvoice(offlineFeeInvoiceId);
      if (!id) {
        const after = path.searchParams.get('after') || '';
        const limit = Number(path.searchParams.get('limit') || '25');
        staffInvoiceReturnFixture.listCursors.push(after);
        return json(200, [...staffInvoiceReturnPredecessors.map((row) => ({ ...exact.invoice, ...row })), exact.invoice]
          .filter((row) => row.id > after).slice(0, limit));
      }
      staffInvoiceReturnFixture.details++;
      if (staffInvoiceReturnFixture.partial) response.setHeader('Content-Range', 'bytes 0-43/220');
      return json(staffInvoiceReturnFixture.partial ? 206 : 200, exact);
    }
    if (!offlineFixtureTenants.has(tenant)) return json(403, {});
    if (request.method === 'GET' && !issuance && [offlineFeeInvoiceId, offlineDraftInvoiceId].includes(id))
      return json(200, makeOfflineFixtureInvoice(id));
    const rows = tenant === school ? fixtureInvoiceRecords : new Map();
    if (request.method === 'GET' && !id) return json(200, [...rows.values()].map(({invoice}) => invoice));
    if (request.method === 'GET' && id && !issuance) return rows.has(id) ? json(200, rows.get(id)) : json(404, {});
    if (tenant !== school || request.method !== 'PUT' || !id || !issuance) return json(403, {});
    const current = rows.get(id);
    if (!current) return json(404, {});
    const { expectedRevision } = JSON.parse(await read(request));
    if (current.invoice.revision !== expectedRevision || current.invoice.state !== 'DRAFT') return json(409, {});
    const value = {...current, invoice: {...current.invoice, state: 'ISSUED', issuedAt: '2026-11-26T08:05:00Z', revision: current.invoice.revision + 1}};
    rows.set(id, value);
    return json(200, value);
  }
  const feePath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/fee-plans(?:\/(currencies|[0-9a-f-]+)(\/publication)?)?$/);
  if (feePath) {
    const [, tenant, id, publication] = feePath;
    if (tenant !== school && tenant !== feesReader) return json(403, {});
    const feePlans = tenant === school ? fixtureFeePlans : new Map([[seededFee.plan.id, seededFee]]);
    if (request.method === 'GET' && id === 'currencies') return json(200, fixtureCurrencies);
    if (request.method === 'GET' && !id) return json(200, [...feePlans.values()].map((record) => record.plan));
    if (request.method === 'GET' && id && !publication) return feePlans.has(id) ? json(200, feePlans.get(id)) : json(404, {});
    if (tenant !== school) return json(403, {});
    if (request.method === 'POST' && !id) {
      const { yearId, classId, label, currency, lines } = JSON.parse(await read(request));
      if (!academicYears.has(yearId) || (classId && classes.get(classId)?.yearId !== yearId)) return json(404, {});
      if ([...feePlans.values()].some(({ plan }) => plan.label === label && plan.yearId === yearId)) return json(409, {});
      const metadata = fixtureCurrencies.find((item) => item.code === currency);
      if (!metadata || !lines.length || lines.some(({amountMinor}) => !Number.isSafeInteger(amountMinor))) return json(400, {});
      const plan = {id: crypto.randomUUID(), yearId, classId, label, currency, currencyMinorDigits: metadata.currencyMinorDigits, published: false, revision: 0};
      const value = {plan, lines, totalMinor: lines.reduce((sum, item) => sum + item.amountMinor, 0)};
      feePlans.set(plan.id, value);
      return json(201, value);
    }
    if (request.method === 'PUT' && id && publication) {
      const current = feePlans.get(id);
      if (!current) return json(404, {});
      const { published, expectedRevision } = JSON.parse(await read(request));
      if (expectedRevision !== current.plan.revision) return json(409, {});
      const value = {...current, plan: {...current.plan, published, revision: current.plan.revision + 1}};
      feePlans.set(id, value);
      return json(200, value);
    }
    return json(405, {});
  }
  const formManagement = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/admission-forms(?:\/([0-9a-f-]+)\/publication)?$/);
  if (formManagement) {
    const [, tenant, id] = formManagement;
    if (tenant !== admissionConfigurator) return json(403, {});
    if (request.method === 'GET' && !id) return json(200, [...fixtureAdmissionForms.values()]);
    if (request.method === 'POST' && !id) {
      const fields = JSON.parse(await read(request));
      if (!fixturePipelines.has(fields.pipelineId)) return json(404, {});
      if ([...fixtureAdmissionForms.values()].some((record) => record.formKey === fields.formKey)) return json(409, {});
      const result = { ...fields, id: crypto.randomUUID(), enabled: false, revision: 0 };
      fixtureAdmissionForms.set(result.id, result);
      return json(201, result);
    }
    if (request.method === 'PUT' && id) {
      const current = fixtureAdmissionForms.get(id);
      if (!current) return json(404, {});
      const { enabled, expectedRevision } = JSON.parse(await read(request));
      if (current.revision !== expectedRevision) return json(409, {});
      const saved = { ...current, enabled, revision: current.revision + 1 };
      fixtureAdmissionForms.set(id, saved);
      return json(200, saved);
    }
    return json(405, {});
  }
  const admissionDocumentRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/admission-cases\/([0-9a-f-]+)\/(document-content-capability|document-intents|documents)(?:\/([0-9a-f-]+)\/content(?:\/(availability))?)?$/);
  if (admissionDocumentRoute) {
    const [, tenant, id, operation, docId, availability] = admissionDocumentRoute;
    if (tenant !== admissionDocumentsManager) return json(403, {});
    if (id !== staffCaseId) return json(404, {});
    if (fixtureSlotStatusRecovery) {
      if (request.method !== 'GET') fixtureSlotStatusRecovery.writes++;
      else if (docId && !availability) fixtureSlotStatusRecovery.contentReads++;
    }
    if (request.method === 'GET' && operation === 'document-content-capability') return json(200, { enabled: true });
    if (request.method === 'GET' && operation === 'documents' && !docId) {
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      if (fixtureSlotStatusRecovery && after === fixtureCleanDoc) {
        const status = fixtureSlotStatusRecovery.unavailable ? 503 : 200;
        fixtureSlotStatusRecovery.lists.push({ query: Object.fromEntries(path.searchParams), status });
        if (status === 503) return json(503, { error: 'Private synthetic slot list failure' });
      }
      fixtureDocumentSlotRecovery?.lists.push(Object.fromEntries(path.searchParams));
      // Only this exact synthetic recovery page is affected; slot and binary requests are unchanged.
      if (after === fixtureCleanDoc) {
        fixtureDocumentListRecoveryReads.push({ after, limit, status: fixtureDocumentListUnavailable ? 503 : 200 });
        if (fixtureDocumentListUnavailable) return json(503, {});
      }
      return json(200, [...fixtureSyntheticDocs.values()].filter((doc) => doc.id > after)
        .sort((a, b) => a.id.localeCompare(b.id)).slice(0, limit));
    }
    if (request.method === 'POST' && operation === 'document-intents') {
      const { label } = JSON.parse(await read(request));
      if (fixtureDocumentSlotRecovery && label === unconfirmedFixtureSlot.label) {
        if (++fixtureDocumentSlotRecovery.writes !== 1) return json(409, {});
        // Commit one synthetic empty slot, but do not acknowledge it to the application.
        fixtureSyntheticDocs.set(unconfirmedFixtureSlot.id, {...unconfirmedFixtureSlot});
        return json(503, { objectKey: 'private-unconfirmed-slot-object-key' });
      }
      const doc = { id: crypto.randomUUID(), label, state: 'PENDING' };
      fixtureSyntheticDocs.set(doc.id, doc);
      return json(201, { id: doc.id, state: doc.state, objectKey: 'must-not-be-exposed' });
    }
    if (docId && fixtureDocumentSlotRecovery) fixtureDocumentSlotRecovery.contentRequests++;
    const doc = fixtureSyntheticDocs.get(docId);
    if (!doc) return json(404, {});
    if (request.method === 'GET' && availability) {
      if (fixtureSlotStatusRecovery && docId === fixtureQuarantinedDoc) {
        const status = fixtureSlotStatusRecovery.unavailable ? 503 : 200;
        fixtureSlotStatusRecovery.availability.push({ docId, status });
        if (status === 503) return json(503, { error: 'Private synthetic slot availability failure' });
      }
      return json(200, { state: doc.state, canUpload: doc.state === 'PENDING', canDownload: doc.state === 'CLEAN' });
    }
    if (request.method === 'PUT' && !availability) {
      if (doc.state !== 'PENDING') return json(409, {});
      if (request.headers['content-type'] !== 'application/pdf' || !(await read(request)).startsWith('%PDF-')) return json(415, {});
      doc.state = 'SCANNING';
      return json(201, { id: doc.id, state: doc.state });
    }
    if (request.method === 'GET' && !availability && doc.state === 'CLEAN') {
      response.writeHead(200, { 'Content-Type': 'application/pdf', 'Content-Length': fixtureDocumentBytes.length,
        'Cache-Control': 'no-store', 'Content-Disposition': 'inline; filename="ignore-source-filename.pdf"', 'X-Fixture-Private': 'never forward' });
      return response.end(fixtureDocumentBytes);
    }
    return json(404, {});
  }
  const caseProjection = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/admission-cases\/([0-9a-f-]+)\/(history|form-answers)$/);
  if (caseProjection) {
    const [, tenant, id, kind] = caseProjection;
    if (![admissionReader, admissionDocumentsManager].includes(tenant) || request.method !== 'GET') return json(403, {});
    if (!fixtureCases.some((item) => item.id === id)) return json(404, {});
    if (kind === 'history') return json(200, [{revision: 0, previousStage: null, nextStage: 'received', occurredAt: '2026-11-26T08:00:00Z'}]);
    if (id !== submissionCaseId) return json(404, {});
    return json(200, [{label: 'Which cycle?', selected: 'Autumn', accountEmail: 'must-not-appear@example.test', applicantSubject: 'must-not-appear'}]);
  }
  const admissionRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(admission-pipelines|admission-cases)(?:\/([0-9a-f-]+))?$/);
  if (admissionRoute) {
    const [, tenant, resource, id] = admissionRoute;
    if (![admissionConfigurator, admissionReader, admissionDocumentsManager].includes(tenant)) return json(403, {});
    if (resource === 'admission-cases') {
      if (![admissionReader, admissionDocumentsManager].includes(tenant) || request.method !== 'GET') return json(403, {});
      if (!id) return json(200, fixtureCases);
      const item = fixtureCases.find((record) => record.id === id);
      return item ? json(200, item) : json(404, {});
    }
    if (request.method === 'GET' && !id) {
      return json(200, tenant === admissionConfigurator ? [...fixturePipelines.values()].map(({ id, label, createdAt }) => ({ id, label, createdAt })) : []);
    }
    if (request.method === 'GET' && id) {
      if ([admissionReader, admissionDocumentsManager].includes(tenant) && id === readerPipeline.id) return json(200, readerPipeline);
      if (tenant !== admissionConfigurator || !fixturePipelines.has(id)) return json(404, {});
      return json(200, fixturePipelines.get(id));
    }
    if (request.method !== 'POST' || id || tenant !== admissionConfigurator) return json(403, {});
    const definition = JSON.parse(await read(request));
    if (definition.stages.filter((stage) => stage.entryPoint && stage.outcome === 'OPEN').length !== 1 ||
        !definition.transitions.some((edge) => edge.fromStage === 'staff-review' && edge.toStage === 'approved')) return json(400, {});
    const workflow = { ...definition, id: crypto.randomUUID(), createdAt: '2026-11-26T09:00:00Z' };
    fixturePipelines.set(workflow.id, workflow);
    return json(201, workflow);
  }
  const myChildren = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-children$/);
  if (myChildren) {
    const cursor = path.searchParams.get('after') || '';
    return json(200, myChildren[1] === guardianSchool ? childrenLinks.filter((item) => item.studentId > cursor).slice(0, Number(path.searchParams.get('limit') || '50')) : []);
  }
  const guardianRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/students\/([0-9a-f-]+)\/(guardians|guardian-invites)(?:\/([0-9a-f-]+))?$/);
  if (guardianRoute) {
    const [, tenant, id, view, invite] = guardianRoute;
    if (tenant !== school) return json(403, {});
    if (id !== schoolProfile.id) return json(404, {});
    if (view === 'guardians' && request.method === 'GET') return json(200, guardianLinked ? [guardianFixture] : []);
    if (view === 'guardians' && request.method === 'DELETE') {
      const { subject } = JSON.parse(await read(request));
      if (subject === guardianFixture.subject) guardianLinked = false;
    } else if (view === 'guardian-invites' && request.method === 'POST') {
      const { email } = JSON.parse(await read(request));
      if (email !== 'fixture.verified@example.test') return json(400, {});
      guardianInvitePending = true;
      response.setHeader('Cache-Control', 'no-store');
      return json(201, { id: guardianInviteId, expiresAt: '2026-11-27T07:20:00Z', token: guardianInviteToken });
    } else if (view === 'guardian-invites' && request.method === 'DELETE') {
      if (!guardianInvitePending || invite !== guardianInviteId) return json(404, {});
      guardianInvitePending = false;
    } else return json(405, {});
    response.writeHead(204);
    return response.end();
  }
  const assignedList = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-classes$/);
  if (assignedList) {
    if (timetablePrintFixture.assignmentPartial(path, request)) {
      response.setHeader('Content-Range', 'items 0-0/3');
      return json(206, [{ ...instructorClasses[1], label: 'Unverified partial class fixture' }]);
    }
    return json(200, [instructorSchool, homeworkReader].includes(assignedList[1]) ? instructorClasses : []);
  }
  const reviewRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/homework\/([0-9a-f-]+)\/submissions(?:\/([0-9a-f-]+)\/feedback(\/publication)?)?$/);
  if (reviewRoute) {
    const [, tenant, yearId, classId, work, student, publication] = reviewRoute;
    const canGrade = tenant === school && academicYears.has(yearId) && classes.get(classId)?.yearId === yearId;
    const scopedReader = tenant === homeworkReader && instructorClasses.some((row) => row.yearId === yearId && row.classId === classId);
    if (!canGrade && !scopedReader) return json(403, {});
    const draftReadback = canGrade && tenant === school && yearId === seedYear && classId === staffReviewClass &&
      work === draftReadbackWork && homeworkDraftReadback.mode !== 'off';
    if (!draftReadback && !homeworkRecords.some((item) => item.schoolId === tenant && item.yearId === yearId && item.classId === classId && item.id === work))
      return json(404, {});
    const answers = draftReadback ? [draftReadbackAnswer] : reviewAnswers;
    const belongs = (row) => row.workId === work;
    if (!student && request.method === 'GET') {
      const after = path.searchParams.get('after') || '';
      const saved = homeworkLifecycle && tenant === school && yearId === seedYear && classId === seedGrade && studentAnswers.get(work);
      const retained = saved ? [{ ...saved, workId: work, studentId: fixtureStudentId, studentName: 'Fixture Student' }] : [];
      return json(200, [...answers, ...retained].filter((row) => belongs(row) && row.studentId > after));
    }
    const answer = answers.find((row) => belongs(row) && row.studentId === student) ??
      (homeworkLifecycle && tenant === school && yearId === seedYear && classId === seedGrade && student === fixtureStudentId
        ? studentAnswers.get(work) : undefined);
    if (!answer) return json(404, {});
    const key = tenant + ':' + work + ':' + student;
    const current = reviewGrades.get(key);
    if (draftReadback) homeworkDraftReadback.calls.push({ method: request.method, publication: !!publication });
    if (request.method === 'GET' && !publication) return current ? json(200, current, { 'Cache-Control': 'no-store' }) : json(404, {});
    if (request.method !== 'PUT' || !canGrade) return json(403, {});
    const body = JSON.parse(await read(request));
    if ((current?.revision ?? 0) !== body.expectedRevision) return json(409, {});
    if (publication) {
      if (!current) return json(404, {});
      if (typeof body.published !== 'boolean') return json(400, {});
      if (body.published && current.submissionRevision !== answer.revision) return json(409, {});
      const changed = { ...current, published: body.published, revision: current.revision + 1 };
      reviewGrades.set(key, changed);
      return json(200, changed, { 'Cache-Control': 'no-store' });
    }
    if (body.submissionRevision !== answer.revision) return json(409, {});
    const { score, maxScore, comment } = body;
    if (!Number.isInteger(maxScore) || maxScore < 1 || maxScore > 1000 || !Number.isInteger(score) || score < 0 ||
        score > maxScore || typeof comment !== 'string' || comment.length > 2000) return json(400, {});
    const changed = { submissionRevision: answer.revision, score, maxScore, comment, published: false,
      revision: (current?.revision ?? 0) + 1, gradedAt: '2026-11-27T08:20:00Z' };
    reviewGrades.set(key, changed);
    if (draftReadback && homeworkDraftReadback.mode === 'arm') {
      homeworkDraftReadback.mode = 'pending';
      await new Promise((resolve) => {
        const finish = () => {
          response.off('close', closed);
          homeworkDraftReadback.reply = null;
          homeworkDraftReadback.mode = 'replied';
          if (!response.destroyed) json(503, {});
          resolve();
        };
        const closed = () => {
          homeworkDraftReadback.reply = null;
          homeworkDraftReadback.mode = 'disconnected';
          resolve();
        };
        homeworkDraftReadback.reply = finish;
        response.once('close', closed);
      });
      return;
    }
    return json(200, changed);
  }
  const homeworkRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/(homework-options|homework)(?:\/([0-9a-f-]+)(\/publication)?)?$/);
  if (homeworkRoute) {
    const [, tenant, yearId, classId, route, id, publication] = homeworkRoute;
    const broad = tenant === school && academicYears.has(yearId) && classes.get(classId)?.yearId === yearId;
    const assigned = [instructorSchool, homeworkReader].includes(tenant) &&
      instructorClasses.some((row) => row.yearId === yearId && row.classId === classId);
    if (!broad && !assigned) return json(403, {});
    const canManage = tenant !== homeworkReader;
    const matchClass = (item) => item.schoolId === tenant && item.yearId === yearId && item.classId === classId;
    const publicRecord = ({ schoolId: _school, yearId: _year, classId: _class, ...record }) => record;
    if (route === 'homework-options' && request.method === 'GET' && !id)
      return json(200, { terms: [activeHomeworkTerm], subjects: [homeworkSubject], canManage });
    if (route !== 'homework') return json(404, {});
    if (request.method === 'GET' && id && !publication) {
      if (request.url.includes('?')) return json(400, {});
      const item = homeworkRecords.find((row) => matchClass(row) && row.id === id && (canManage || row.published));
      return item ? json(200, publicRecord(item), { 'Cache-Control': 'no-store' }) : json(404, {});
    }
    if (request.method === 'GET' && !id) {
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      return json(200, homeworkRecords.filter((row) => matchClass(row) && (canManage || row.published) && row.id > after)
        .sort((a,b) => a.id.localeCompare(b.id)).slice(0,limit).map(publicRecord));
    }
    if (!canManage) return json(403, {});
    if (request.method === 'POST' && !id) {
      const { termId, subjectId, dueOn, title, instructions } = JSON.parse(await read(request));
      if (termId !== activeHomeworkTerm.id || subjectId !== homeworkSubject.id) return json(404, {});
      if (!title?.trim() || !instructions?.trim() || !dueOn || dueOn < activeHomeworkTerm.startsOn || dueOn > activeHomeworkTerm.endsOn) return json(400, {});
      const item = { schoolId: tenant, yearId, classId, termId, subjectId, subjectLabel: homeworkSubject.label,
        dueOn, title, instructions, id: crypto.randomUUID(), published: false, revision: 0 };
      homeworkRecords.push(item);
      return json(201, publicRecord(item));
    }
    if (request.method === 'PUT' && id && publication) {
      if (request.url.includes('?')) return json(400, {});
      const item = homeworkRecords.find((row) => matchClass(row) && row.id === id);
      if (!item) return json(404, {});
      const { published, expectedRevision } = JSON.parse(await read(request));
      if (typeof published !== 'boolean') return json(400, {});
      if (expectedRevision !== item.revision) return json(409, {});
      item.published = published;
      item.revision++;
      return json(200, publicRecord(item), { 'Cache-Control': 'no-store' });
    }
    return json(405, {});
  }

  const curriculumRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/(terms|subjects)$/);
  if (curriculumRoute) {
    const [, tenant, yearId, kind] = curriculumRoute;
    if (tenant === instructorSchool) instructorCalls.push(path.pathname);
    if (tenant !== school) return json(403, {});
    const year = academicYears.get(yearId);
    if (!year) return json(404, {});
    const repo = kind === 'terms' ? curriculumTerms : curriculumSubjects;
    const records = repo.get(yearId) || [];
    if (request.method === 'GET') return json(200, records);
    if (request.method !== 'POST') return json(405, {});
    const { label, code, startsOn, endsOn } = JSON.parse(await read(request));
    if (!label || (kind === 'terms' && (startsOn < year.startsOn || endsOn > year.endsOn || endsOn < startsOn))) return json(400, {});
    if (records.some((record) => kind === 'terms' ? record.label === label : record.code === code.toUpperCase())) return json(409, {});
    const record = kind === 'terms' ? {id: crypto.randomUUID(), label, startsOn, endsOn}
      : {id: crypto.randomUUID(), label, code: code.toUpperCase()};
    repo.set(yearId, [...records, record]);
    return json(201, record);
  }
  const timetableRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/(timetable-terms|terms\/([0-9a-f-]+)\/timetable)$/);
  if (timetableRoute) {
    const [, tenant, yearId, cls, kind, termId] = timetableRoute;
    if (tenant === instructorSchool) {
      instructorCalls.push(path.pathname);
      if (!instructorClasses.some((group) => group.yearId === yearId && group.classId === cls) || request.method !== 'GET') return json(403, {});
      if (kind === 'timetable-terms') return json(200, [instructorTerm]);
      if (termId !== instructorTerm.id) return json(404, {});
      if (timetablePrintFixture.unavailable(path, request)) return json(429, {});
      return json(200, [instructorPeriod]);
    }
    if (tenant !== school) return json(403, {});
    if (classes.get(cls)?.yearId !== yearId) return json(404, {});
    const termOptions = curriculumTerms.get(yearId) || [];
    if (kind === 'timetable-terms') return json(200, termOptions);
    if (!termOptions.some((term) => term.id === termId)) return json(404, {});
    const periods = calendarPeriods.filter((period) => period.cls === cls && period.termId === termId);
    if (request.method === 'GET') return json(200, periods);
    if (request.method !== 'POST') return json(405, {});
    const { subjectId, weekday, startsAt, endsAt, room, teacherSubject } = JSON.parse(await read(request));
    const subject = (curriculumSubjects.get(yearId) || []).find((row) => row.id === subjectId);
    if (!subject || teacherSubject) return json(404, {});
    if (startsAt >= endsAt) return json(400, {});
    if (periods.some((period) => period.weekday === weekday && period.startsAt < endsAt && period.endsAt > startsAt)) return json(409, {});
    const added = {id: crypto.randomUUID(), cls, termId, subjectId, subjectCode: subject.code, subjectLabel: subject.label, weekday, startsAt, endsAt, room};
    calendarPeriods.push(added);
    return json(201, added);
  }
  const cardSchedule = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/students\/([0-9a-f-]+)\/report-card\/schedule(?:\/(availability|cancel))?$/);
  if (cardSchedule) {
    const [, tenant, year, term, student, kind] = cardSchedule;
    if (kind === 'availability') reportScheduleCalls.availability++;
    else reportScheduleCalls.detailCalls++;
    if (dualRoleScheduleRoster && tenant === school && year === seedYear &&
        term === draftTerms.id && student === reportScheduleStudent) {
      if (request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
      if (request.method !== 'GET' || kind === 'cancel') {
        dualRoleScheduleRoster.writes++;
        return json(405, {});
      }
      response.setHeader('Cache-Control', 'no-store');
      if (kind === 'availability') return json(200, { enabled: true });
      if (dualRoleScheduleRoster.unavailable) return json(503, {});
      return json(200, { scheduleRevision: 1, cardVersion: 2, state: 'PENDING',
        publishAt: '2027-02-12T03:30:00.000Z', processedAt: null });
    }
    if (publisherRosterSchedule && tenant === reportPublisherSchool && year === seedYear &&
        term === draftTerms.id && student === reportReviewStudent) {
      if (request.method !== 'GET' || kind === 'cancel') return json(405, {});
      response.setHeader('Cache-Control', 'no-store');
      return json(200, kind === 'availability' ? { enabled: true } : publisherRosterSchedule);
    }
    if (!reportSchedulingEnabled || tenant !== school || year !== seedYear || term !== draftTerms.id || student !== reportScheduleStudent)
      return json(404, {});
    response.setHeader('Cache-Control', 'no-store');
    if (kind === 'availability') return request.method === 'GET' ? json(200, { enabled: true }) : json(405, {});
    if (request.method === 'GET' && !kind) return reviewSchedule ? json(200, reviewSchedule) : json(404, {});
    if (request.method !== 'PUT') return json(405, {});
    const input = JSON.parse(await read(request));
    reportScheduleCalls.writeCalls.push({ intent: kind === 'cancel' ? 'cancel' : 'save', ...input });
    if (input.expectedScheduleRevision !== (reviewSchedule?.scheduleRevision ?? 0)) return json(409, {});
    if (kind === 'cancel') {
      if (reviewSchedule?.state !== 'PENDING') return json(409, {});
      reviewSchedule = { ...reviewSchedule, scheduleRevision: input.expectedScheduleRevision + 1, state: 'CANCELLED', processedAt: new Date().toISOString() };
    } else {
      if (input.version !== 2 || input.expectedReviewRevision !== reportScheduleReview.reviewRevision) return json(409, {});
      reviewSchedule = { scheduleRevision: input.expectedScheduleRevision + 1, cardVersion: input.version,
        publishAt: input.publishAt, state: 'PENDING', processedAt: null };
    }
    return json(200, reviewSchedule);
  }
  const cardReview = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/students\/([0-9a-f-]+)\/report-card\/review$/);
  if (cardReview) {
    const [, tenant, year, term, student] = cardReview;
    const scheduledStudent = tenant === school && student === reportScheduleStudent;
    const crossCheck = tenant === school && student === reportReviewStudent ? guardianReviewCrossCheck : null;
    const review = crossCheck || (scheduledStudent ? reportScheduleReview : reportReviewStates.get(tenant));
    if (!review || year !== (tenant === instructorSchool ? instructorYear : seedYear) || term !== draftTerms.id || (!scheduledStudent && student !== reportReviewStudent))
      return json(404, {});
    const current = { id: guardianReviewId, templateId: draftTemplate.id, cardRevision: 2, version: 2,
      content: { studentName: scheduledStudent && dualRoleScheduleRoster ? dualRoleScheduleLearner : 'Synthetic review learner',
        classLabel: 'Grade 1', section: 'A', termLabel: draftTerms.termLabel,
        templateLabel: draftTemplate.label, sections: draftTemplate.sections, exams: [], attendance: [],
        teacherRemarks: crossCheck ? guardianSuccessorRemarks : 'Draft remarks', principalRemarks: null } };
    if (dualRoleScheduleRoster && scheduledStudent) {
      if (request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
      if (request.method !== 'GET') {
        dualRoleScheduleRoster.writes++;
        return json(405, {});
      }
    }
    response.setHeader('Cache-Control', 'no-store');
    if (request.method === 'GET') return json(200, { review, current });
    if (request.method !== 'PUT') return json(405, {});
    const input = JSON.parse(await read(request));
    reportReviewPutCalls.push({ tenant, ...input });
    if (tenant !== school && tenant !== (input.action === 'APPROVE' ? reportApproverSchool : reportPublisherSchool)) return json(403, {});
    if (review.reviewRevision !== input.expectedReviewRevision) return json(409, {});
    if (input.action === 'APPROVE' && input.version === current.version && currentReportSources) review.approvedVersion = input.version;
    else if (input.action === 'RELEASE' && input.version === current.version && review.approvedVersion === current.version &&
        currentReportSources) review.releasedVersion = input.version;
    else if (input.action === 'WITHDRAW' && review.releasedVersion === input.version) review.releasedVersion = null;
    else return json(409, {});
    review.reviewRevision++;
    return json(200, { review, current });
  }
  const schoolCalendar = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/calendar-events(?:\/([0-9a-f-]+)\/state)?$/);
  if (schoolCalendar) {
    const [, tenant, id] = schoolCalendar;
    const rows = calendarRows.get(tenant);
    if (!rows) return json(403, {});
    if (request.method === 'GET' && !id) {
      const query = path.searchParams;
      const from = query.get('from'), to = query.get('to'), after = query.get('after') || '';
      if (!from || !to || from > to) return json(400, {});
      return json(200, rows.filter((event) => event.startsOn <= to && event.endsOn >= from && event.id > after)
        .sort((a,b) => a.id.localeCompare(b.id)).slice(0, Number(query.get('limit') || '50')));
    }
    if (tenant === limited) return json(403, {});
    if (request.method === 'POST' && !id) {
      const input = JSON.parse(await read(request));
      const known = tenant === instructorSchool ? input.yearId === instructorYear &&
        instructorClasses.some(({ classId }) => classId === input.classId) :
        input.yearId === seedYear && (input.classId === null || input.classId === seedGrade);
      if (!known) return json(404, {});
      const trial = tenant === school && calendarDraftTrial && input.title === calendarDraftTrialTitle
        ? calendarDraftTrial : undefined;
      if (trial && (input.yearId !== seedYear || input.classId !== null || input.kind !== 'CLOSURE' ||
          input.startsOn !== calendarDraftTrialFrom || input.endsOn !== calendarDraftTrialTo)) return json(400, {});
      if (!trial) calendarCreates.push(input);
      const target = input.classId === null ? undefined : tenant === instructorSchool ?
        instructorClasses.find(({ classId }) => classId === input.classId) : classes.get(input.classId);
      const event = { id: crypto.randomUUID(), ...input, state: 'DRAFT', revision: 0,
        yearLabel: tenant === instructorSchool ? 'Fixture Year' : academicYears.get(input.yearId).label,
        classLabel: target?.label ?? null, section: target?.section ?? null };
      rows.push(event);
      if (trial) {
        trial.events.push(event);
        trial.writes.push(input);
        if (trial.writes.length === 1) {
          // Hold the first real synthetic create reply until both submits have been queued in one browser task.
          await trial.firstReply;
          if (trial.mode === 'unconfirmed') return json(503, {});
        }
      }
      return json(201, event);
    }
    if (request.method !== 'PUT' || !id) return json(405, {});
    const event = rows.find((item) => item.id === id);
    if (!event) return json(404, {});
    const input = JSON.parse(await read(request));
    calendarChanges.push(input);
    if (event.revision !== input.expectedRevision || event.state === 'CANCELLED' || event.state === input.state) return json(409, {});
    event.state = input.state;
    event.revision++;
    return json(200, event);
  }
  const reportCohort = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/report-card-cohorts$/);
  if (reportCohort) {
    const [, tenant] = reportCohort;
    if (![school, instructorSchool, reportTemplateReaderSchool, reportPublisherSchool, reportApproverSchool].includes(tenant)) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    if (tenant === school && dualRoleScheduleRoster && request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
    const rows = tenant === school ? [{ id: seedGrade, label: 'Grade 1' }, ...(dualRoleScheduleRoster ? approvalReportClasses : extraReportClasses)] :
      tenant === instructorSchool ? [{ id: instructorClasses[0].classId, label: instructorClasses[0].label }] :
        tenant === reportApproverSchool ? [...approvalReportClasses, { id: seedGrade, label: 'Grade 1' }] :
          tenant === reportPublisherSchool ? [...(publisherRosterSchedule ? approvalReportClasses : []), { id: seedGrade, label: 'Grade 1' }] : [];
    const limit = Number(path.searchParams.get('limit') || '50');
    const after = path.searchParams.get('after') || '';
    return json(200, rows.map(({ id, label }) => ({ cursor: draftTerms.id + '~' + id,
      yearId: tenant === instructorSchool ? instructorYear : seedYear, yearLabel: 'Fixture report year',
      termId: draftTerms.id, termLabel: draftTerms.termLabel, classId: id, classLabel: label, section: 'A' }))
      .filter(({ cursor }) => cursor > after).sort((a,b) => a.cursor.localeCompare(b.cursor)).slice(0, limit));
  }
  const reportRoster = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/report-card-roster$/);
  if (reportRoster) {
    const [, tenant, year, term, cls] = reportRoster;
    reportRosterCalls.push({ tenant, year, term, cls });
    if (request.method !== 'GET') return json(405, {});
    const matchesSchool = tenant === school && year === seedYear && cls === seedGrade;
    const matchesInstructor = tenant === instructorSchool && year === instructorYear && cls === instructorClasses[0].classId;
    const matchesReviewOnly = [reportPublisherSchool, reportApproverSchool].includes(tenant) && year === seedYear && cls === seedGrade;
    if (term !== draftTerms.id || (!matchesSchool && !matchesInstructor && !matchesReviewOnly)) return json(404, {});
    const rows = matchesInstructor ? [{ studentId: instructorReportStudent, studentName: 'Synthetic assigned learner' }]
      : matchesReviewOnly ? [
        ...(tenant === reportApproverSchool || (tenant === reportPublisherSchool && publisherRosterSchedule) ? approvalReportStudents : []),
        { studentId: reportReviewStudent, studentName: 'Synthetic review learner' },
      ]
        : dualRoleScheduleRoster
          ? [...approvalReportStudents, { studentId: reportScheduleStudent, studentName: dualRoleScheduleLearner }]
          : [...extraReportStudents, { studentId: fixtureStudentId, studentName: 'Synthetic scoped learner' }];
    if (matchesSchool && dualRoleScheduleRoster && request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    return json(200, rows.filter(({ studentId }) => studentId > after).slice(0, limit)
      .map((row) => ({ ...row, studentNumber: 'Hidden student number', contact: 'Hidden student contact' })));
  }
  if (await reviewedAttendanceFixture.handle({path,request,read,json,accessToken,school,seedYear,seedGrade,instructorSchool,instructorYear,
    instructorClass:instructorClasses[0].classId,day:attendanceBatchFixtureDay,adminRows:batchFixtureRows,assignedRow:batchFixtureTeacherRow,
    adminMarks:batchFixtureMarks,assignedMarks:batchFixtureAssigned,closed:batchFixtureClosed,approval:batchFixtureRequiresApproval})) return;
  const attendanceBatchMatch = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/attendance\/(\d{4}-\d{2}-\d{2})\/(roster|batch(?:\/capabilities)?)$/);
  if (attendanceBatchMatch) {
    const [, tenant, year, cls, date, mode] = attendanceBatchMatch;
    const admin = tenant === school && year === seedYear && cls === seedGrade;
    const assigned = tenant === instructorSchool && year === instructorYear && cls === instructorClasses[0].classId;
    const special = date === attendanceBatchFixtureDay && (admin || assigned);
    if (mode !== 'roster' || special) {
      if (request.headers.authorization !== 'Bearer ' + accessToken || (!admin && !assigned)) return json(403, {});
      if (date < '2025-06-01' || date > '2026-11-26') return json(400, {});
      const approval = admin && (special ? batchFixtureRequiresApproval : date === correctionFixtureDay);
      const closed = admin && special && batchFixtureClosed;
      if (mode === 'batch/capabilities') return request.method === 'GET' ? json(200, { requiresApprovalForExisting: approval, closed }) : json(405, {});
      if (!special) return json(404, {});
      const source = admin ? batchFixtureRows : [batchFixtureTeacherRow];
      const records = admin ? batchFixtureMarks : batchFixtureAssigned;
      if (mode === 'roster') return request.method === 'GET' ? json(200, source.filter(({ studentNumber }) =>
        studentNumber > (path.searchParams.get('after') || '')).slice(0, Number(path.searchParams.get('limit') || '50'))
        .map((row) => ({ ...row, status: records.get(row.studentId)?.status ?? null, revision: records.get(row.studentId)?.revision ?? null }))) : json(405, {});
      if (request.method !== 'PUT') return json(405, {});
      const { marks } = JSON.parse(await read(request));
      if (!Array.isArray(marks) || !marks.length || marks.length > 50 || new Set(marks.map((m) => m.studentId)).size !== marks.length)
        return json(400, {});
      if (admin) batchFixtureCalls.push(marks);
      if (closed) return json(423, {});
      if (approval && marks.some((m) => m.expectedRevision > 0)) return json(422, {});
      if (marks.some((m) => !source.some((s) => s.studentId === m.studentId))) return json(404, {});
      if (marks.some((m) => (records.get(m.studentId)?.revision ?? 0) !== m.expectedRevision)) return json(409, {});
      const written = marks.map(({ studentId, status, expectedRevision }) => ({ studentId, status, revision: expectedRevision + 1 }));
      for (const mark of written) records.set(mark.studentId, mark);
      return json(200, { marks: written });
    }
  }
  if (path.pathname.startsWith('/api/v1/schools/' + instructorSchool + '/') &&
      !/\/report-card(?:\/context)?$|\/report-card-templates(?:\/[0-9a-f-]+)?$/.test(path.pathname)) {
    instructorCalls.push(path.pathname);
    const scoped = path.pathname.match(/^\/api\/v1\/schools\/[^/]+\/academic-years\/([^/]+)\/classes\/([^/]+)\/(students|attendance\/(\d{4}-\d{2}-\d{2})\/(roster|[^/]+))$/);
    if (!scoped) return json(403, {});
    const [, year, classId, operation, day, tail] = scoped;
    const group = instructorClasses.find((entry) => entry.yearId === year && entry.classId === classId);
    if (!group) return json(403, {});
    const student = { id: 'b8f28e18-bb65-43f6-90e2-7b58b073b4db', studentNumber: 'TEACH-1', displayName: 'Scoped Synthetic Learner' };
    if (operation === 'students' && request.method === 'GET') return json(200, [student]);
    if (!group.attendanceAvailable) return json(403, {});
    if (day < group.startsOn || day > group.endsOn) return json(400, {});
    const key = classId + ':' + day;
    const mark = instructorMarks.get(key);
    if (tail === 'roster' && request.method === 'GET') return json(200, [
      { studentId: student.id, studentNumber: student.studentNumber, displayName: student.displayName, status: mark?.status ?? null, revision: mark?.revision ?? null },
    ]);
    if (request.method !== 'PUT' || !group.canMarkAttendance) return json(403, {});
    if (student.id !== tail) return json(404, {});
    const { expectedRevision, status } = JSON.parse(await read(request));
    if ((mark?.revision ?? 0) !== expectedRevision) return json(409, {});
    const saved = { studentId: student.id, status, revision: expectedRevision + 1 };
    instructorMarks.set(key, saved);
    return json(200, saved);
  }
  const attendance = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/attendance\/(\d{4}-\d{2}-\d{2})(?:\/(roster|[0-9a-f-]+))?$/);
  if (attendance) {
    const [, tenant, yearId, classId, date, studentId] = attendance;
    if (tenant !== school) return json(403, {});
    const year = academicYears.get(yearId);
    if (!year || classes.get(classId)?.yearId !== yearId) return json(404, {});
    if (date < year.startsOn || date > year.endsOn) return json(400, {});
    const key = classId + ':' + date;
    const bucket = attendanceMarks.get(key) || new Map();
    if (request.method === 'GET' && studentId === 'roster') {
      const cursor = path.searchParams.get('after') || '';
      return json(200, [...students.values()]
        .filter((row) => row.studentNumber > cursor && placements.get(yearId + ':' + row.id) === classId)
        .sort((a, b) => a.studentNumber < b.studentNumber ? -1 : 1)
        .slice(0, Number(path.searchParams.get('limit')))
        .map(({ id, studentNumber, displayName }) => {
          const mark = bucket.get(id);
          return { studentId: id, studentNumber, displayName, status: mark?.status ?? null, revision: mark?.revision ?? null };
        }));
    }
    // Recovery alone uses the marks-only native GET. Keep the ordinary
    // attendance screens on the roster and require the independent read actor.
    if (request.method === 'GET' && !studentId && key === correctionFixtureKey) {
      if (request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
      const limits = path.searchParams.getAll('limit');
      const after = path.searchParams.getAll('after');
      if (limits.length !== 1 || limits[0] !== '1' || after.length !== 1 ||
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(after[0])) return json(400, {});
      const next = [...bucket.values()].filter((mark) => mark.studentId > after[0])
        .sort((a, b) => a.studentId < b.studentId ? -1 : a.studentId > b.studentId ? 1 : 0)[0];
      response.setHeader('Cache-Control', 'no-store');
      return json(200, next ? [next] : []);
    }
    // General attendance browser flows must still use the joined roster.
    if (request.method !== 'PUT' || !studentId || studentId === 'roster') return json(405, {});
    if (date > '2026-11-26') return json(400, {});
    if (placements.get(yearId + ':' + studentId) !== classId) return json(404, {});
    const { expectedRevision, status } = JSON.parse(await read(request));
    if (!['PRESENT', 'ABSENT', 'LATE', 'EXCUSED'].includes(status)) return json(400, {});
    const old = bucket.get(studentId);
    if (key === correctionFixtureKey && expectedRevision > 0) return json(422, {});
    if ((old?.revision || 0) !== expectedRevision) return json(409, {});
    const saved = { studentId, status, revision: expectedRevision + 1 };
    bucket.set(studentId, saved);
    attendanceMarks.set(key, bucket);
    return json(200, saved);
  }
  const academic = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years(?:\/([0-9a-f-]+)(?:\/classes(?:\/([0-9a-f-]+)\/students)?|\/students\/([0-9a-f-]+)\/placement))?$/);
  if (academic) {
    const [, tenant, yearId, classId, studentId] = academic;
    if (tenant !== school && tenant !== limited) return json(403, {});
    if (tenant === limited) return request.method === 'GET' && !yearId ? json(200, []) : json(403, {});
    if (!yearId) {
      if (request.method === 'GET') return json(200, [...academicYears.values()].sort((a, b) => b.startsOn.localeCompare(a.startsOn)));
      if (request.method !== 'POST') return json(405, {});
      const { label, startsOn, endsOn } = JSON.parse(await read(request));
      if (!label || endsOn < startsOn) return json(400, {});
      if ([...academicYears.values()].some((year) => year.label === label)) return json(409, {});
      const record = { id: crypto.randomUUID(), label, startsOn, endsOn };
      academicYears.set(record.id, record);
      return json(201, record);
    }
    if (!academicYears.has(yearId)) return json(404, {});
    if (studentId) {
      if (request.method !== 'PUT') return json(405, {});
      const { classId: target } = JSON.parse(await read(request));
      if (classes.get(target)?.yearId !== yearId || ![...students.values()].some(({ id }) => id === studentId)) return json(404, {});
      const key = yearId + ':' + studentId;
      if (placements.has(key) && placements.get(key) !== target) return json(409, {});
      placements.set(key, target);
      return json(200, { studentId, yearId, classId: target });
    }
    if (classId) {
      if (request.method !== 'GET') return json(405, {});
      if (classes.get(classId)?.yearId !== yearId) return json(404, {});
      return json(200, [...students.values()]
        .filter((student) => placements.get(yearId + ':' + student.id) === classId && student.studentNumber > path.searchParams.get('after'))
        .sort((a, b) => a.studentNumber.localeCompare(b.studentNumber)).slice(0, Number(path.searchParams.get('limit'))));
    }
    if (request.method === 'GET') return json(200, [...classes.values()].filter((record) => record.yearId === yearId));
    if (request.method !== 'POST') return json(405, {});
    const { label, section } = JSON.parse(await read(request));
    if ([...classes.values()].some((record) => record.yearId === yearId && record.section === section && record.label === label)) return json(409, {});
    const record = { id: crypto.randomUUID(), yearId, label, section };
    classes.set(record.id, record);
    return json(201, record);
  }
  const privateDraft = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/students\/([0-9a-f-]+)\/report-card(\/context)?$/);
  if (privateDraft) {
    const [, tenant, targetYear, term, student, context] = privateDraft;
    if (!context) reportDraftRequests.push({ tenant, targetYear, term, student, method: request.method });
    if (dualRoleScheduleRoster && tenant === school && targetYear === seedYear &&
        term === draftTerms.id && student === reportScheduleStudent) {
      if (request.headers.authorization !== 'Bearer ' + accessToken) return json(403, {});
      if (request.method !== 'GET') {
        dualRoleScheduleRoster.writes++;
        return json(405, {});
      }
      const target = { classId: seedGrade, classLabel: 'Grade 1', section: 'A', studentName: dualRoleScheduleLearner,
        termLabel: draftTerms.termLabel, startsOn: draftTerms.startsOn, endsOn: draftTerms.endsOn };
      response.setHeader('Cache-Control', 'no-store');
      return context ? json(200, target) : json(200, { id: guardianReviewId, version: 2, cardRevision: 2, templateId: draftTemplate.id,
        content: { ...target, templateLabel: draftTemplate.label, sections: draftTemplate.sections, exams: [], attendance: [],
          teacherRemarks: 'Draft remarks', principalRemarks: null } });
    }
    const instructor = tenant === instructorSchool;
    const allowed = term === draftTerms.id && ((tenant === school && targetYear === seedYear && student === fixtureStudentId) ||
      (instructor && targetYear === instructorYear && student === instructorReportStudent));
    if (!allowed) return json(404, {});
    // Keep the existing scoped fixture label until this exact learner's profile name is edited.
    const currentName = students.get('CASE-1')?.displayName;
    const scopedName = currentName && currentName !== fixtureLearnerOriginalName ? currentName : 'Synthetic scoped learner';
    const target = { classId: instructor ? instructorClasses[0].classId : seedGrade, classLabel: 'Grade 1',
      section: 'A', studentName: instructor ? 'Synthetic assigned learner' : scopedName,
      termLabel: draftTerms.termLabel, startsOn: draftTerms.startsOn, endsOn: draftTerms.endsOn };
    response.setHeader('Cache-Control', 'no-store');
    if (context) return request.method === 'GET' ? json(200, { ...target, email: 'Do not show contact' }) : json(405, {});
    const history = reportDrafts.get(tenant) ?? [];
    const seed = instructor ? [{ templateId: draftTemplate.id, content: { ...target, templateLabel: draftTemplate.label,
      sections: draftTemplate.sections, exams: [], attendance: [], teacherRemarks: 'Synthetic assigned note', principalRemarks: 'Protected principal note' } }] : [];
    if (!history.length && seed.length) history.push(...seed);
    const id = '48cad08f-53fd-4230-9104-108ad5635441';
    if (request.method === 'GET') {
      const requested = path.searchParams.get('version');
      const version = requested ? Number(requested) : history.length;
      const row = history[version - 1];
      return row ? json(200, { id, ...row, cardRevision: history.length, version, hidden: 'Do not show contact' }) : json(404, {});
    }
    if (request.method !== 'PUT') return json(405, {});
    const { templateId, expectedRevision, teacherRemarks, principalRemarks } = JSON.parse(await read(request));
    if (templateId !== draftTemplate.id || (instructor && principalRemarks)) return json(403, {});
    if (expectedRevision !== history.length) return json(409, {});
    const snapshot = { templateId, content: { ...target, templateLabel: draftTemplate.label, sections: draftTemplate.sections,
      exams: [{ examId: '09554c31-c93e-451b-bc46-a5924d3a58ea', markVersion: 1, examTitle: 'Fixture exam', subjectLabel: 'Science',
        status: 'SCORED', points: 9.05, maximumPoints: 10, gradeLabel: 'A1' }],
      attendance: [{ status: 'PRESENT', recordedDays: 4 }], teacherRemarks, principalRemarks } };
    history.push(snapshot);
    reportDrafts.set(tenant, history);
    return json(200, { id, ...snapshot, cardRevision: history.length, version: history.length });
  }
  const reportRoute = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/report-card-templates(?:\/([0-9a-f-]+))?$/);
  if (reportRoute) {
    const [, tenant, id] = reportRoute;
    const rows = fixtureReportTemplates.get(tenant);
    if (!rows) return json(403, {});
    if (request.method === 'GET' && id) {
      const record = rows.find((item) => item.id === id);
      return record ? json(200, record) : json(404, {});
    }
    if (request.method === 'GET' && !id) {
      const latest = rows.filter((item) => !rows.some((other) => other.key === item.key && other.version > item.version));
      const after = path.searchParams.get('after') || '';
      const limit = Number(path.searchParams.get('limit') || '50');
      return json(200, latest.filter(({ id: key }) => key > after).sort((a, b) => a.id.localeCompare(b.id))
        .slice(0, limit).map(({ sections, ...entry }) => entry));
    }
    if (request.method !== 'POST' || id) return json(405, {});
    if (tenant !== school) return json(403, {});
    const { key, label, expectedVersion, sections } = JSON.parse(await read(request));
    if (!key || !label || !Array.isArray(sections)) return json(400, {});
    const current = Math.max(0, ...rows.filter((row) => row.key === key).map((row) => row.version));
    if (current !== expectedVersion) return json(409, {});
    const version = { id: crypto.randomUUID(), key, label, version: current + 1, sections };
    rows.push(version);
    return json(201, version);
  }
  const schoolMembers = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/members$/);
  if (schoolMembers) {
    const [, tenant] = schoolMembers;
    if (tenant !== school && tenant !== limited) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    const after = path.searchParams.get('after') || '';
    const limit = Number(path.searchParams.get('limit') || '50');
    memberRequests.push({ tenant, after, limit });
    if (tenant === limited) return json(200, [{ subject: 'maple-only-member' }]);
    return json(200, memberSubjects.filter((subject) => subject > after).slice(0, limit).map((subject) => ({ subject })));
  }
  const memberPath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/roles\/([0-9a-f-]+)\/members$/);
  if (memberPath) {
    const [, tenant, roleId] = memberPath;
    if (tenant !== school) return json(403, {});
    if (!['PUT', 'DELETE'].includes(request.method)) return json(405, {});
    const role = roleRecords.get(roleId);
    if (!role) return json(404, {});
    if (role.permissions.includes(management)) return json(403, {});
    const { subject } = JSON.parse(await read(request));
    if (subject !== activeMember) return json(404, {});
    const key = roleId + ':' + subject;
    assignmentRequests.push(request.method);
    if (request.method === 'PUT') assignments.add(key); else assignments.delete(key);
    response.writeHead(204);
    response.end();
    return;
  }
  const roleCapabilityPath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/role-capabilities$/);
  if (roleCapabilityPath) {
    const [, tenant] = roleCapabilityPath;
    if (tenant !== school && tenant !== limited) return json(403, {});
    if (request.method !== 'GET') return json(405, {});
    return json(200, roleCatalog.filter(({ key }) => tenant === limited
      ? limitedDelegation.includes(key) : key !== 'fees.issue' || invoiceCapabilityVisible));
  }
  const rolePath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/roles(?:\/([0-9a-f-]+))?$/);
  if (rolePath) {
    const [, tenant, roleId] = rolePath;
    if (tenant !== school && tenant !== limited) return json(403, {});
    if (request.method === 'GET' && roleId) {
      if (request.url.includes('?')) return json(400, {});
      const role = tenant === school ? roleRecords.get(roleId) : undefined;
      return role ? json(200, role, { 'Cache-Control': 'no-store' }) : json(404, {});
    }
    if (tenant === limited) return request.method === 'GET' ? json(200, []) : json(403, {});
    if (request.method === 'GET' && !roleId) return json(200, [...roleRecords.values()].sort((a, b) => a.label.localeCompare(b.label)));
    if (!((request.method === 'POST' && !roleId) || (request.method === 'PUT' && roleId))) return json(405, {});
    const { label, permissions, expectedRevision } = JSON.parse(await read(request));
    if (!label || !Array.isArray(permissions) || permissions.length > 32 || permissions.some((p) => !delegation.includes(p)) || new Set(permissions).size !== permissions.length) return json(400, {});
    const previous = roleId && roleRecords.get(roleId);
    if (roleId && !previous) return json(404, {});
    if (previous?.permissions.includes(management)) return json(403, {});
    if (previous && expectedRevision !== previous.revision) return json(409, {});
    if ([...roleRecords.values()].some((item) => item.id !== roleId && item.label.toLowerCase() === label.toLowerCase())) return json(409, {});
    const updated = { id: roleId || crypto.randomUUID(), label, permissions, revision: previous ? previous.revision + 1 : 0 };
    roleRecords.set(updated.id, updated);
    return json(previous ? 200 : 201, updated);
  }
  if (path.pathname === '/api/v1/schools/' + foreign + '/branding') return json(403, {});
  if (path.pathname === '/api/v1/schools/' + school + '/branding') {
    if (request.method === 'GET') return json(200, orchard);
    if (request.method !== 'PUT') return json(405, {});
    const { expectedRevision, displayName, brandColor, timezone, locale, publicEnabled } = JSON.parse(await read(request));
    if (expectedRevision !== orchard.brandRevision) return json(409, {});
    try {
      new Intl.DateTimeFormat('en-US', { timeZone: timezone });
      Intl.getCanonicalLocales(locale);
    } catch {
      return json(400, {});
    }
    if (typeof publicEnabled !== 'boolean' || !displayName || !/^#[0-9a-f]{6}$/i.test(brandColor)) return json(400, {});
    const next = { slug: orchard.slug, displayName, brandColor, timezone, locale, publicEnabled, brandRevision: orchard.brandRevision + 1 };
    if (brandingReceiptFixture) {
      // Only target the signed existing manager's exact synthetic payload after the ordinary CAS and validation.
      if (displayName !== 'Śānti Learning School' || brandColor !== '#215099' || timezone !== originalOrchard.timezone ||
          locale !== originalOrchard.locale || publicEnabled !== originalOrchard.publicEnabled) return json(400, {});
      brandingReceiptFixture.writes.push({ displayName, brandColor, expectedRevision });
      if (brandingReceiptFixture.writes.length === 1) {
        // The first deliberately mismatched receipt is not a persisted branding change.
        return json(200, brandingReceiptFixture.mode === 'wrong-name'
          ? { ...next, displayName: originalOrchard.displayName }
          : { ...next, brandColor: originalOrchard.brandColor });
      }
    }
    orchard = next;
    return json(200, orchard);
  }
  const staffStudentAccount = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/students\/([0-9a-f-]+)\/(account|account-invites)(?:\/([0-9a-f-]+))?$/);
  if (staffStudentAccount) {
    const [, tenant, name, resource, inviteId] = staffStudentAccount;
    if (tenant !== school) return json(403, {});
    if (name !== schoolProfile.id) return json(404, {});
    if (resource === 'account') {
      if (request.method === 'GET' && !inviteId) return json(200, {
        active: studentFixtureAccountActive, subject: 'synthetic-staff-managed-learner', linkedAt: '2026-11-26T09:00:00Z', email: 'Hidden staff-only contact',
      });
      if (request.method === 'DELETE' && !inviteId) {
        studentFixtureAccountActive = false;
        response.writeHead(204);
        response.end();
        return;
      }
      return json(405, {});
    }
    if (request.method === 'POST' && !inviteId) {
      const payload = JSON.parse(await read(request));
      if (payload.email !== 'student.fixture@example.test') return json(400, {});
      studentFixtureInvitePending = true;
      response.setHeader('Cache-Control', 'no-store');
      return json(201, { id: studentFixtureInvite, token: 'S'.repeat(43), expiresAt: '2026-11-27T09:00:00Z' });
    }
    if (request.method === 'DELETE' && inviteId) {
      if (inviteId !== studentFixtureInvite || !studentFixtureInvitePending) return json(404, {});
      studentFixtureInvitePending = false;
      response.writeHead(204);
      response.end();
      return;
    }
    return json(405, {});
  }
  const profilePath = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/students\/([0-9a-f-]+)$/);
  if (profilePath) {
    const [, tenant, id] = profilePath;
    if(fixtureHostelAllocationTenants.includes(tenant)){
      if(tenant===fixtureHostelAllocationNoStudent||request.method!=='GET')return json(403,{});
      const row=fixtureHostelAllocationStudents.find(row=>row.id===id);
      return row?hostelJson(200,row):hostelJson(404,{});
    }
    if (tenant===assignmentSchool) {
      const row=fixtureAssignmentStudents.get(id);
      return request.method!=='GET'?json(403,{}):row?json(200,row):json(404,{});
    }
    if (tenant !== school && tenant !== limited) return json(403, {});
    const row = tenant === school ? [...students.values()].find((item) => item.id === id) : mapleProfile.id === id ? mapleProfile : undefined;
    if (!row) return json(404, {});
    if (request.method === 'GET') return json(200, { revision: 0, ...row }, {'Cache-Control':'no-store'});
    if (request.method !== 'PUT') return json(405, {});
    if (tenant !== school) return json(403, {});
    const { displayName, expectedRevision } = JSON.parse(await read(request));
    if (typeof displayName !== 'string' || !displayName.trim() || displayName.length > 160) return json(400, {});
    if (expectedRevision !== (row.revision ?? 0)) return json(409, {});
    const updated = { id: row.id, studentNumber: row.studentNumber, displayName: displayName.trim(), revision: expectedRevision + 1 };
    students.set(updated.studentNumber, updated);
    return json(200, updated, {'Cache-Control':'no-store'});
  }
  if (studentRecordSampleFixture.readOnlyRoster(path.pathname))
    return request.method === 'GET' ? json(200, []) : json(405, {});
  if (path.pathname === '/api/v1/schools/' + foreign + '/students') return json(403, {});
  if (path.pathname === '/api/v1/schools/' + school + '/students') {
    if (request.method === 'POST') {
      const body = JSON.parse(await read(request));
      if (students.has(body.studentNumber)) return json(409, {});
      const row = { id: crypto.randomUUID(), studentNumber: body.studentNumber, displayName: body.displayName };
      students.set(body.studentNumber, row);
      return json(201, row);
    }
    return json(200, [...students.values()]
      .filter((row) => row.studentNumber > (path.searchParams.get('after') || ''))
      .sort((a, b) => a.studentNumber < b.studentNumber ? -1 : 1)
      .slice(0, Number(path.searchParams.get('limit') || 50)));
  }
  return json(404, {});
};
createServer((request, response) => {
  requestHandler(request, response).catch(() => {
    if (!response.headersSent) response.writeHead(500);
    response.end();
  });
}).listen(port, '127.0.0.1');
