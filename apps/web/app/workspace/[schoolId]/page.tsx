import type { Metadata } from 'next';
import { Suspense } from 'react';
import { WORKSPACE_QUICK_LINKS_CONFIGURE, WORKSPACE_QUICK_LINKS_READ, quickLinkConfigPath } from '../../../lib/workspace-quick-links-contracts';
import { PinnedWorkspaceLinks } from './workspace-quick-links/pinned';
import { SchoolWorkspaceAccent } from './school-appearance';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { AUDIT_EVENTS_READ } from '../../../lib/school-audit-contracts';
import { ApiError, DIRECTORY_LIMIT, memberships, students } from '../../../lib/api';
import { sessionToken } from '../../../lib/auth';
import { memberHostelEnabled } from '../../../lib/member-hostel-api';
import { memberConferencesEnabled } from '../../../lib/member-conference-api';
import { memberCertificateCapability } from '../../../lib/member-certificate-api';
import { memberHelpdeskAvailable } from '../../../lib/member-helpdesk-api';
import { getStockCapability } from '../../../lib/stock-register-api';
import { getAssetCapabilities } from '../../../lib/asset-register-api';
import { getFacilityCapabilities } from '../../../lib/facility-api';
import { hasFacilities } from '../../../lib/facility-contracts';
import { getMemberRecognitionCaps } from '../../../lib/member-recognition-api';
import { getMemberCanteenCaps } from '../../../lib/member-canteen-api';
import { memberTransportEnabled } from '../../../lib/member-transport-api';
import { memberAnnouncementsEnabled } from '../../../lib/member-announcement-api';
import { memberLearningEnabled } from '../../../lib/member-learning-api';
import { memberLibraryAvailable } from '../../../lib/member-library-api';
import { LIBRARY_MANAGE, LIBRARY_READ } from '../../../lib/staff-library-contracts';
import { libraryLoanCapabilities } from '../../../lib/library-circulation-api';
import { LIBRARY_LOANS_MANAGE, LIBRARY_LOANS_READ } from '../../../lib/library-circulation-contracts';
import { schoolLearningCapability } from '../../../lib/learning-staff-api';
import { LEARNING_MANAGE, LEARNING_READ } from '../../../lib/learning-staff-contracts';
import { staffTransportCapability } from '../../../lib/transport-staff-api';
import { staffTransportMode, transportStaffReadPath } from '../../../lib/transport-staff-contracts';
import { staffAnnouncementCapability } from '../../../lib/staff-announcement-api';
import { ANNOUNCEMENTS_MANAGE, ANNOUNCEMENTS_READ } from '../../../lib/staff-announcement-contracts';
import { staffTripCapability } from '../../../lib/transport-trip-api';
import { TRANSPORT_TRIP_GRANTS } from '../../../lib/transport-trip-contracts';
import { hostelInventoryCapabilities } from '../../../lib/hostel-inventory-api';
import { HOSTEL_GRANTS, hostelPermissions } from '../../../lib/hostel-inventory-contracts';
import { staffConferenceCapabilities } from '../../../lib/staff-conference-api';
import { CONFERENCE_ASSIGNED, CONFERENCE_GRANTS, CONFERENCE_MANAGE } from '../../../lib/staff-conference-contracts';
import { schoolOperationsEnabled } from '../../../lib/school-operations-api';
import { OPERATIONS_READ } from '../../../lib/school-operations-contracts';
import { staffHelpdeskCapabilities } from '../../../lib/staff-helpdesk-api';
import { HELPDESK_GRANTS, helpdeskGrants } from '../../../lib/staff-helpdesk-contracts';
import { staffLeaveAdminCapabilities } from '../../../lib/staff-leave-admin-api';
import { ownStaffTimeCapability } from '../../../lib/my-staff-time-api';
import { getOwnFollowUpCapability } from '../../../lib/operational-follow-ups-api';
import { STAFF_FOLLOWUPS_OWN, ownFollowUpsPath } from '../../../lib/operational-follow-ups-contracts';
import { STAFF_TIME_SELF, staffTimePath } from '../../../lib/my-staff-time-contracts';
import { LEAVE_ADMIN_GRANTS, leaveAdminGrants } from '../../../lib/staff-leave-admin-contracts';
import { schoolStockAlertCapability } from '../../../lib/stock-alert-api';
import { STOCK_ALERT_GRANTS, stockAlertGrants } from '../../../lib/stock-alert-contracts';
import { staffLibraryReservationCapability } from '../../../lib/staff-library-reservation-api';
import { RESERVATIONS_STAFF_GRANTS, reservationStaffGrants } from '../../../lib/staff-library-reservation-contracts';
import { staffFacilityMaintenanceCapability } from '../../../lib/staff-maintenance-api';
import { MAINTENANCE_STAFF_GRANTS, maintenanceStaffGrants } from '../../../lib/staff-maintenance-contracts';
import { ownStudent } from '../../../lib/student-homework-api';
import { assignedClasses } from '../../../lib/assigned-class-api';
import { linkedChildren } from '../../../lib/guardian-api';
import { personalExamsAvailable } from '../../../lib/personal-exam-api';
import { HOMEWORK_MANAGE, HOMEWORK_READ } from '../../../lib/homework-contracts';
import { FEES_MANAGE, FEES_READ } from '../../../lib/fee-plan-contracts';
import { ACADEMICS_MANAGE, ACADEMICS_READ, BRAND_PERMISSION, ROLE_MANAGE_PERMISSION, cursorSchema, schoolIdSchema } from '../../../lib/contracts';
import { MARK_GRANTS } from '../../../lib/exam-mark-contracts';
import { EXAMS_MANAGE, EXAMS_READ } from '../../../lib/exam-contracts';
import { getEventCapacityCapability } from '../../../lib/event-capacity-api';
import { EVENT_CAPACITY_GRANTS, eventCapacityGrants } from '../../../lib/event-capacity-contracts';
import { getStaffSurveyCapabilities } from '../../../lib/staff-survey-capability-api';
import { STAFF_SURVEY_GRANTS, staffSurveyGrants } from '../../../lib/staff-survey-capability-contracts';
import { getStaffRecognitionCapability } from '../../../lib/staff-recognition-api';
import { RECOGNITION_GRANTS, recognitionGrants } from '../../../lib/staff-recognition-contracts';
import { getStaffCanteenCapability } from '../../../lib/staff-canteen-api';
import { STAFF_CANTEEN_GRANTS, canteenGrants } from '../../../lib/staff-canteen-contracts';
import { getTeacherSubstitutionCapabilities } from '../../../lib/teacher-substitution-capability-api';
import { SUBSTITUTION_GRANTS, teacherSubstitutionGrants } from '../../../lib/teacher-substitution-capability-contracts';
import { getAcademicRolloverCapability } from '../../../lib/academic-rollover-api';
import { hasAcademicRolloverGrants } from '../../../lib/academic-rollover-contracts';
import { ACADEMIC_PROGRAMS_PUBLISH } from '../../../lib/academic-programs-publication-contracts';
import { ACADEMIC_PROGRAMS_DRAFT } from '../../../lib/academic-programs-draft-contracts';
import { getHomepageCmsDiscovery } from '../../../lib/homepage-cms-api';
import { customPageChooserModes, currentCustomPageChooser } from '../../../lib/custom-page-known-key-chooser';
import { privatePagesEnabled } from '../../../lib/custom-page-private-api';
import { canHomepageManage, homepageCmsPath } from '../../../lib/homepage-cms-contracts';
import { getOperationalChecklistCapabilities } from '../../../lib/operational-checklist-capability-api';
import { CHECKLIST_GRANTS, operationalChecklistGrants } from '../../../lib/operational-checklist-capability-contracts';
import { getObjectiveCapability } from '../../../lib/curriculum-objective-api';
import { hasObjectiveAccess, objectiveGrants } from '../../../lib/curriculum-objective-contracts';
import { getStaffTerminology } from '../../../lib/staff-terminology-api';
import { getCampusDirectoryCapabilities } from '../../../lib/campus-directory-api';
import { CAMPUS_DIRECTORY_GRANTS, campusGrants, campusPath } from '../../../lib/campus-directory-contracts';
import { ASSIGNED_CAMPUS_READ, assignedCampusPath } from '../../../lib/assigned-campus-api';
import { CAMPUS_ACCESS_MANAGE, campusGrantReceiptPath } from '../../../lib/campus-grant-receipt-api';
import { canUseStaffTerminology, staffTerminologyPath } from '../../../lib/staff-terminology-contracts';
import { CALENDAR_MANAGE, CALENDAR_READ } from '../../../lib/calendar-event-contracts';
import { REPORT_TEMPLATE_CONFIGURE, REPORT_TEMPLATE_DRAFT } from '../../../lib/report-template-contracts';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT } from '../../../lib/report-card-draft-contracts';
import { REPORT_CARD_REVIEW_READ } from '../../../lib/report-card-review-contracts';
import { EduverseMark } from '../../mark';
import { NewStudent } from './new-student';
import {canOpenSchoolSetupReview,schoolSetupReviewPath} from '../../../lib/school-setup-review-contracts';

export const metadata: Metadata = { title: 'School workspace', robots: { index: false, follow: false } };

export default async function Directory({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<{ after?: string }>;
}) {
  const schoolId = schoolIdSchema.safeParse((await params).schoolId);
  const cursor = cursorSchema.safeParse((await searchParams).after ?? '');
  if (!schoolId.success || !cursor.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  let school: Awaited<ReturnType<typeof memberships>>[number] | undefined;
  let rows: Awaited<ReturnType<typeof students>> | null = null;
  try {
    school = (await memberships(token)).find((item) => item.id === schoolId.data);
    if (!school) notFound();
    if (school.permissions.includes('students.read')) rows = await students(token, school.id, cursor.data);
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    if (!(error instanceof ApiError && error.status === 403 && school)) throw error;
  }
  if (!school) notFound();
  const [hasAssignedClasses, hasChildren, hasOwnStudent] = await Promise.all([
    assignedClasses(token, school.id).then((items) => items.length > 0).catch(() => false),
    linkedChildren(token, school.id, undefined, 1, {requireCompleteResponse: true}).then((items) => items.length > 0).catch(() => false),
    ownStudent(token, school.id).then(() => true).catch(() => false),
  ]);
  const hasMemberTransport = (hasChildren || hasOwnStudent) && await memberTransportEnabled(token, school.id).catch(() => false);
  const hasMemberAnnouncements = await memberAnnouncementsEnabled(token, school.id).catch(() => false);
  const hasMemberHostel = (hasChildren || hasOwnStudent) && await memberHostelEnabled(token, school.id).catch(() => false);
  const hasMemberConferences = hasChildren && await memberConferencesEnabled(token, school.id).catch(() => false);
  const hasMemberCertificates = (hasChildren || hasOwnStudent) && await memberCertificateCapability(token, school.id).then((status) => status.enabled).catch(() => false);
  const hasMemberHelpdesk = await memberHelpdeskAvailable(token, school.id).catch(() => false);
  const staffLeaveCaps = await staffLeaveAdminCapabilities(token, school.id).catch(() => undefined);
  const hasOwnStaffLeave = staffLeaveCaps?.canRequest === true;
  const hasOwnStaffTime = school.permissions.includes(STAFF_TIME_SELF) &&
    await ownStaffTimeCapability(token,school.id).then(() => true, () => false);
  const hasOwnFollowUps = school.permissions.includes(STAFF_FOLLOWUPS_OWN) &&
    await getOwnFollowUpCapability(token,school.id).then(() => true, () => false);

  const hasStockRegister = await getStockCapability(token, school.id).then(({ canRead, canManage }) => canRead || canManage).catch(() => false);

  const hasAssetRegister = await getAssetCapabilities(token, school.id).then(({ canRead, canManage }) => canRead || canManage).catch(() => false);
  const hasFacilityWorkspace = await getFacilityCapabilities(token, school.id).then(hasFacilities).catch(() => false);
  const maintenanceCaps = await staffFacilityMaintenanceCapability(token, school.id).catch(() => undefined);
  const canReportFacilityMaintenance = maintenanceCaps?.canReport === true;
  const hasOwnRecognition = hasOwnStudent && await getMemberRecognitionCaps(token, school.id).then(({canReadSelf}) => canReadSelf).catch(() => false);
  const hasMemberCanteen = await getMemberCanteenCaps(token, school.id).then(({enabled}) => enabled).catch(() => false);
  const hasMemberLearning = (hasChildren || hasOwnStudent) && await memberLearningEnabled(token, school.id).catch(() => false);
  const hasExamCalendar = (hasChildren || hasOwnStudent) && await personalExamsAvailable(token, school.id);
  const hasStaffLearning = [LEARNING_READ, LEARNING_MANAGE].some((grant) => school.permissions.includes(grant)) &&
    await schoolLearningCapability(token, school.id).then((caps) => caps.canRead).catch(() => false);
  const transportMode = staffTransportMode(school.permissions);
  const transportScope = transportMode === 'assigned' ? 'assigned' : 'ordinary';
  const hasTransportStaff = transportMode !== null &&
    await staffTransportCapability(token, school.id, transportScope).then((value) => value.canRead).catch(() => false);
  const hasStaffAnnouncements = [ANNOUNCEMENTS_READ, ANNOUNCEMENTS_MANAGE].some((grant) => school.permissions.includes(grant)) &&
    await staffAnnouncementCapability(token, school.id).then((caps) => caps.canRead).catch(() => false);
  const hasTransportTrips = TRANSPORT_TRIP_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await staffTripCapability(token, school.id).then((value) => value.canRead).catch(() => false);
  const hasHostelInventory = HOSTEL_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await hostelInventoryCapabilities(token, school.id).then((caps) => {
      const access = hostelPermissions(school.permissions, caps);
      return access.canRead || access.canManage;
    }).catch(() => false);
  const hasStaffConferences = CONFERENCE_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await staffConferenceCapabilities(token, school.id).then((caps) =>
      school.permissions.includes(CONFERENCE_ASSIGNED) || (caps.canPlanForOthers && school.permissions.includes(CONFERENCE_MANAGE))).catch(() => false);
  const hasSchoolOperations = school.permissions.includes(OPERATIONS_READ) &&
    await schoolOperationsEnabled(token, school.id).catch(() => false);
  const hasStaffHelpdesk = HELPDESK_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await staffHelpdeskCapabilities(token, school.id).then((caps) =>
      Object.values(helpdeskGrants(caps, school.permissions)).some(Boolean)).catch(() => false);
  const hasStaffLeaveAdmin = !!staffLeaveCaps && LEAVE_ADMIN_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    Object.values(leaveAdminGrants(staffLeaveCaps, school.permissions)).some(Boolean);
  const hasStockAlerts = STOCK_ALERT_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await schoolStockAlertCapability(token, school.id).then((caps) =>
      Object.values(stockAlertGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const hasStaffLibraryReservations = RESERVATIONS_STAFF_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await staffLibraryReservationCapability(token, school.id).then((caps) =>
      Object.values(reservationStaffGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const hasStaffMaintenance = !!maintenanceCaps && MAINTENANCE_STAFF_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    Object.values(maintenanceStaffGrants(school.permissions, maintenanceCaps)).some(Boolean);
  const hasHomework = [HOMEWORK_READ, HOMEWORK_MANAGE].some((key) => school.permissions.includes(key));
  const hasMarks = [EXAMS_MANAGE, ...MARK_GRANTS].some((key) => school.permissions.includes(key));
  const hasStaffExams = [EXAMS_READ, EXAMS_MANAGE].some((key) => school.permissions.includes(key));
  const hasStaffLibrary = [LIBRARY_READ, LIBRARY_MANAGE].some((grant) => school.permissions.includes(grant));
  const hasLibraryCatalog = await memberLibraryAvailable(token, school.id).catch(() => false);
  const hasCirculation = [LIBRARY_LOANS_READ, LIBRARY_LOANS_MANAGE].some((grant) => school.permissions.includes(grant)) &&
    await libraryLoanCapabilities(token, school.id).then((caps) => caps.canRead).catch(() => false);
  const hasEventCapacity = EVENT_CAPACITY_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await getEventCapacityCapability(token, school.id).then((caps) =>
      Object.values(eventCapacityGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const staffSurveyAccess = STAFF_SURVEY_GRANTS.some((grant) => school.permissions.includes(grant)) ?
    await getStaffSurveyCapabilities(token, school.id).then((caps) => staffSurveyGrants(school.permissions, caps)).catch(() => undefined) : undefined;
  const hasStaffRecognition = RECOGNITION_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await getStaffRecognitionCapability(token, school.id).then((caps) =>
      Object.values(recognitionGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const hasStaffCanteen = STAFF_CANTEEN_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await getStaffCanteenCapability(token, school.id).then((caps) =>
      Object.values(canteenGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const timetableSubstitutionAccess = SUBSTITUTION_GRANTS.some((grant) => school.permissions.includes(grant)) ?
    await getTeacherSubstitutionCapabilities(token, school.id).then((caps) => teacherSubstitutionGrants(school.permissions, caps)).catch(() => undefined) : undefined;
  const hasAcademicRollover = hasAcademicRolloverGrants(school.permissions) &&
    await getAcademicRolloverCapability(token, school.id).then((caps) => caps.enabled).catch(() => false);
  const hasHomepageCms = canHomepageManage(school.permissions) &&
    await getHomepageCmsDiscovery(token, school.id).then(caps => caps.enabled).catch(() => false);
  const operationalChecklistAccess = CHECKLIST_GRANTS.some((grant) => school.permissions.includes(grant)) ?
    await getOperationalChecklistCapabilities(token, school.id).then((caps) => operationalChecklistGrants(school.permissions, caps)).catch(() => undefined) : undefined;
  const hasPrivateObjectives = hasObjectiveAccess(school.permissions) &&
    await getObjectiveCapability(token, school.id).then(caps =>
      Object.values(objectiveGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const hasStaffTerminology = canUseStaffTerminology(school.permissions) &&
    await getStaffTerminology(token, school.id).then(() => true).catch(() => false);
  const hasCampusDirectory = CAMPUS_DIRECTORY_GRANTS.some(grant => school.permissions.includes(grant)) &&
    await getCampusDirectoryCapabilities(token, school.id).then(caps =>
      Object.values(campusGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const hasCalendarEvents = [CALENDAR_READ, CALENDAR_MANAGE].some((key) => school.permissions.includes(key));
  const hasReportTemplates = [REPORT_TEMPLATE_CONFIGURE, REPORT_TEMPLATE_DRAFT].some((key) => school.permissions.includes(key));
  const hasReportDrafts = school.permissions.includes(REPORT_CARD_DRAFT);
  const hasReportCards = REPORT_CARD_REVIEW_READ.some((key) => school.permissions.includes(key));
  const currentRows = rows?.slice(0, DIRECTORY_LIMIT);
  const nextCursor = rows && rows.length > DIRECTORY_LIMIT ? rows[DIRECTORY_LIMIT - 1].studentNumber : null;
  const base = '/workspace/' + school.id;
  const originallyAllowedCustomModes=customPageChooserModes(school.permissions);
  const currentCustomChooser=privatePagesEnabled()&&originallyAllowedCustomModes.length?
    await currentCustomPageChooser(token,school.id):null;
  const canChooseCustomPage=!!currentCustomChooser?.modes.some(mode=>originallyAllowedCustomModes.includes(mode));
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link><span aria-hidden="true">/</span><span>{school.displayName}</span></nav>
      <p className="eyebrow"><Suspense fallback={null}><SchoolWorkspaceAccent token={token} schoolId={school.id}/></Suspense>{school.displayName}</p><h1>{currentRows === undefined ? 'School workspace' : 'Student directory'}</h1>
      {!!currentRows?.length && <p><a className="text-link" href="#student-records-table">Jump to student records</a></p>}
      {school.permissions.includes(WORKSPACE_QUICK_LINKS_READ) && <Suspense fallback={null}>
        <PinnedWorkspaceLinks school={school.id} permissions={school.permissions}/>
      </Suspense>}
      {school.permissions.includes(WORKSPACE_QUICK_LINKS_CONFIGURE) &&
        <p><a className="text-link" href={quickLinkConfigPath(school.id)}>Workspace quick link settings</a></p>}
      <nav className="workspace-tools" aria-label="Workspace tools">
        {canOpenSchoolSetupReview(school.permissions)&&<Link className="button secondary" href={schoolSetupReviewPath(school.id)}>Review school setup <span aria-hidden="true">→</span></Link>}
        {hasLibraryCatalog && <a className="button secondary" href={base + '/my-library'}>School library catalog <span aria-hidden="true">→</span></a>}
        <a className="button secondary" href={base + '/my-calendar'}>My school calendar <span aria-hidden="true">→</span></a>
        {[FEES_READ, FEES_MANAGE].some((permission) => school.permissions.includes(permission)) && <Link className="button secondary" href={base + '/fees'}>Fee plans <span aria-hidden="true">→</span></Link>}
        {hasMemberTransport && <a className="button secondary" href={base + '/my-transport'}>My transport stop <span aria-hidden="true">→</span></a>}
        {hasMemberAnnouncements && <a className="button secondary" href={base + '/my-announcements'}>School announcements <span aria-hidden="true">→</span></a>}
        {hasMemberHostel && <a className="button secondary" href={base + '/my-hostel'}>My boarding bed <span aria-hidden="true">→</span></a>}
        {hasMemberConferences && <a className="button secondary" href={base + '/my-conferences'}>Parent–teacher conferences <span aria-hidden="true">→</span></a>}
        {hasMemberCertificates && <a className="button secondary" href={base + '/my-certificates'}>My certificates <span aria-hidden="true">→</span></a>}
        {hasMemberHelpdesk && <a className="button secondary" href={base + '/my-helpdesk'}>My helpdesk <span aria-hidden="true">→</span></a>}
        {hasOwnStaffLeave && <a className="button secondary" href={base + '/my-staff-leave'}>My staff leave <span aria-hidden="true">→</span></a>}
        {hasOwnStaffTime && <a className="button secondary" href={staffTimePath(school.id)}>My staff time <span aria-hidden="true">→</span></a>}
        {hasOwnFollowUps && <a className="button secondary" href={ownFollowUpsPath(school.id)}>My operational follow-ups <span aria-hidden="true">→</span></a>}
        {hasStockRegister && <a className="button secondary" href={base + '/inventory-stock'}>Inventory stock register <span aria-hidden="true">→</span></a>}
        {hasAssetRegister && <a className="button secondary" href={base + '/inventory-assets'}>Physical asset register <span aria-hidden="true">→</span></a>}
        {hasFacilityWorkspace && <a className="button secondary" href={base + '/facilities'}>School facilities <span aria-hidden="true">→</span></a>}
        {canReportFacilityMaintenance && <a className="button secondary" href={base + '/my-facility-maintenance'}>My facility maintenance <span aria-hidden="true">→</span></a>}
        {hasOwnRecognition && <a className="button secondary" href={base + '/my-recognition'}>Positive recognition <span aria-hidden="true">→</span></a>}
        {hasMemberCanteen && <a className="button secondary" href={base + '/my-canteen'}>School canteen menus <span aria-hidden="true">→</span></a>}
        {hasMemberLearning && <a className="button secondary" href={base + '/my-learning'}>School learning <span aria-hidden="true">→</span></a>}
        {(hasChildren || hasOwnStudent) && <a className="button secondary" href={base + '/my-attendance'}>My attendance <span aria-hidden="true">→</span></a>}
        {(hasChildren || hasOwnStudent) && <a className="button secondary" href={base + '/my-report-cards'}>My report cards <span aria-hidden="true">→</span></a>}
        {hasChildren && <Link className="button secondary" href={base + '/my-children'}>My children <span aria-hidden="true">→</span></Link>}
        {hasChildren && <Link className="button secondary" href={base + '/my-invoices'}>My invoices <span aria-hidden="true">→</span></Link>}
        {hasChildren && <Link className="button secondary" href={base + '/my-homework'}>My homework <span aria-hidden="true">→</span></Link>}
        {hasExamCalendar && <Link className="button secondary" href={base + '/my-exams'} prefetch={false}>Exam calendar <span aria-hidden="true">→</span></Link>}
        {hasOwnStudent && <Link className="button secondary" href={base + '/student'}>Student workspace <span aria-hidden="true">→</span></Link>}
        {hasOwnStudent && <a className="button secondary" href={base + '/student/timetable'}>My regular periods by date <span aria-hidden="true">→</span></a>}
        {hasMarks && <Link className="button secondary" href={base + '/exam-marks'}>Exam marks <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes(EXAMS_MANAGE) && <Link className="button secondary" href={base + '/grading-scales'}>Exam grading scales <span aria-hidden="true">→</span></Link>}
        {hasStaffLibraryReservations && <a className="button secondary" href={base + '/library-reservations'}>Staff library reservations <span aria-hidden="true">→</span></a>}
        {hasCirculation && <Link className="button secondary" href={base + '/library-circulation'} prefetch={false}>Library circulation <span aria-hidden="true">→</span></Link>}
        {hasStaffLibrary && hasLibraryCatalog && <Link className="button secondary" href={base + '/library'} prefetch={false}>Staff library <span aria-hidden="true">→</span></Link>}
        {hasEventCapacity && <a className="button secondary" href={base + '/calendar-event-capacity'}>Event seat capacity <span aria-hidden="true">→</span></a>}
        {(staffSurveyAccess?.canManage || staffSurveyAccess?.canReadResults) &&
          <a className="button secondary" href={base + '/staff-surveys'}>Survey administration <span aria-hidden="true">→</span></a>}
        {staffSurveyAccess?.canRespond &&
          <a className="button secondary" href={base + '/my-staff-surveys'}>My staff surveys <span aria-hidden="true">→</span></a>}
        {hasStaffRecognition && <a className="button secondary" href={base + '/staff-recognition'}>Staff student recognition <span aria-hidden="true">→</span></a>}
        {hasStaffCanteen && <a className="button secondary" href={base + '/staff-canteen'}>Staff canteen schedules <span aria-hidden="true">→</span></a>}
        {(timetableSubstitutionAccess?.canRead || timetableSubstitutionAccess?.canDraft || timetableSubstitutionAccess?.canPublish) &&
          <a className="button secondary" href={base + '/staff-timetable-substitutions'}>Staff teacher substitutions <span aria-hidden="true">→</span></a>}
        {timetableSubstitutionAccess?.canCover &&
          <a className="button secondary" href={base + '/my-timetable-substitutions'}>My timetable cover <span aria-hidden="true">→</span></a>}
        {hasAcademicRollover && <a className="button secondary" href={base + '/academic-rollover-preview'}>Academic rollover preview <span aria-hidden="true">→</span></a>}
        {(operationalChecklistAccess?.canConfigure || operationalChecklistAccess?.canClose) &&
          <a className="button secondary" href={base + '/operational-checklist-admin'}>Operational checklist administration <span aria-hidden="true">→</span></a>}
        {(operationalChecklistAccess?.canRead || operationalChecklistAccess?.canComplete) &&
          <a className="button secondary" href={base + '/operational-checklists'}>Daily operational checklists <span aria-hidden="true">→</span></a>}
        {hasPrivateObjectives && <a className="button secondary" href={base + '/curriculum-objectives'}>Curriculum objectives <span aria-hidden="true">→</span></a>}
        {hasCalendarEvents && <Link className="button secondary" href={base + '/calendar-events'} prefetch={false}>School calendar events <span aria-hidden="true">→</span></Link>}
        {hasTransportTrips && <a className="button secondary" href={base + '/transport-trips'}>Transport trips <span aria-hidden="true">→</span></a>}
        {hasHostelInventory && <a className="button secondary" href={base + '/hostel-inventory'}>Hostel inventory <span aria-hidden="true">→</span></a>}
        {hasStaffConferences && <a className="button secondary" href={base + '/conference-slots'}>Class conference slots <span aria-hidden="true">→</span></a>}
        {hasSchoolOperations && <a className="button secondary" href={base + '/operations'}>School operations overview <span aria-hidden="true">→</span></a>}
        {hasStaffHelpdesk && <a className="button secondary" href={base + '/helpdesk'}>Staff helpdesk <span aria-hidden="true">→</span></a>}
        {hasStaffLeaveAdmin && <a className="button secondary" href={base + '/staff-leave'}>Staff leave administration <span aria-hidden="true">→</span></a>}
        {hasStockAlerts && <a className="button secondary" href={base + '/stock-alerts'}>Internal low-stock alerts <span aria-hidden="true">→</span></a>}
        {hasStaffMaintenance && <a className="button secondary" href={base + '/facility-maintenance'}>Staff facility maintenance <span aria-hidden="true">→</span></a>}
        {hasTransportStaff && <a className="button secondary" href={transportStaffReadPath(school.id, transportScope)}>Staff transport routes <span aria-hidden="true">→</span></a>}
        {hasStaffExams && <Link className="button secondary" href={base + '/exams'}>School exam calendar <span aria-hidden="true">→</span></Link>}
        {hasReportTemplates && <Link className="button secondary" href={base + '/report-card-templates'} prefetch={false}>Report card templates <span aria-hidden="true">→</span></Link>}
        {hasReportCards && <Link className="button secondary" href={base + '/report-cards'} prefetch={false}>
          {hasReportDrafts ? 'Report card drafts' : 'Report card review'} <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes(REPORT_CARD_APPROVE) && <a className="button secondary" href={base + '/assigned-report-drafts'}>
          Assigned report drafts <span aria-hidden="true">→</span></a>}
        {school.permissions.includes('reports.cards.publish') && <a className="button secondary" href={base + '/assigned-report-release-checks'}>
          Assigned report release checks <span aria-hidden="true">→</span></a>}
        {hasStaffLearning && <Link className="button secondary" href={base + '/learning-courses'} prefetch={false}>Class learning courses <span aria-hidden="true">→</span></Link>}
        {hasStaffAnnouncements && <Link className="button secondary" href={base + '/announcements'} prefetch={false}>Staff announcements <span aria-hidden="true">→</span></Link>}
        {hasHomework && <Link className="button secondary" href={base + '/homework'}>Class homework <span aria-hidden="true">→</span></Link>}
        {hasAssignedClasses && <Link className="button secondary" href={base + '/my-classes'}>My classes <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes(ACADEMICS_READ) && <Link className="button secondary" href={base + '/curriculum'}>Curriculum <span aria-hidden="true">→</span></Link>}
        {(hasAssignedClasses || school.permissions.includes(ACADEMICS_READ)) && <Link className="button secondary" href={base + '/timetable'}>Timetable <span aria-hidden="true">→</span></Link>}
        {[ACADEMICS_READ, ACADEMICS_MANAGE].some((permission) => school.permissions.includes(permission)) && <Link className="button secondary" href={base + '/academics'}>Academic setup <span aria-hidden="true">→</span></Link>}
        {hasHomepageCms && <a className="button secondary" href={homepageCmsPath(school.id)}>School homepage content <span aria-hidden="true">→</span></a>}
        {canChooseCustomPage && <a className="button secondary" href={base + '/custom-pages'}>Open a known custom page <span aria-hidden="true">→</span></a>}
        {school.permissions.includes(ACADEMIC_PROGRAMS_DRAFT) && <a className="button secondary"
          href={base + '/academic-programs-draft'}>View private Academic Programs draft <span aria-hidden="true">→</span></a>}
        {school.permissions.includes(ACADEMIC_PROGRAMS_PUBLISH) && <a className="button secondary"
          href={base + '/academic-programs-publication'}>Review Academic Programs publication <span aria-hidden="true">→</span></a>}
        {hasStaffTerminology && <a className="button secondary" href={staffTerminologyPath(school.id)}>Staff academic terminology <span aria-hidden="true">→</span></a>}
        {school.permissions.includes(BRAND_PERMISSION) && <Link className="button secondary" href={base + '/branding'}>Branding settings <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes('schools.modules.manage') && <Link className="button secondary" href={base + '/modules'}>School modules <span aria-hidden="true">→</span></Link>}
        {hasCampusDirectory && <a className="button secondary" href={campusPath(school.id)}>Campus directory <span aria-hidden="true">→</span></a>}
        {school.permissions.includes(ASSIGNED_CAMPUS_READ) && <a className="button secondary" href={assignedCampusPath(school.id)}>Check a known assigned campus <span aria-hidden="true">→</span></a>}
        {school.permissions.includes(CAMPUS_ACCESS_MANAGE) && <a className="button secondary" href={campusGrantReceiptPath(school.id)}>Check a campus grant receipt <span aria-hidden="true">→</span></a>}
        {school.permissions.includes('campus_access.grants.manage') && <a className="button secondary" href={'/workspace/'+school.id+'/campus-grant-operations'}>Review known campus grants <span aria-hidden="true">→</span></a>}
        {['admissions.read', 'admissions.configure'].some((capability) => school.permissions.includes(capability)) &&
          <Link className="button secondary" href={base + '/admissions'}>Admissions <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes(AUDIT_EVENTS_READ) && <Link className="button secondary" href={base + '/audit-events'} prefetch={false}>School audit timeline <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes(ROLE_MANAGE_PERMISSION) && <Link className="button secondary" href={base + '/invitations'}>School invitations <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes(ROLE_MANAGE_PERMISSION) && <Link className="button secondary" href={base + '/roles'}>School roles <span aria-hidden="true">→</span></Link>}
      </nav>
      {school.permissions.includes('students.create') && <NewStudent schoolId={school.id} />}
      {!currentRows ? (hasOwnStudent ? null : <section className="panel"><h2>Directory access isn’t enabled for your account</h2><p>Contact your school administrator if you need access.</p></section>)
        : <section className="panel directory-panel" aria-label="Students">
          {currentRows.length ? <div id="student-records-table" className="table-scroll" role="region" aria-label="Student records table" tabIndex={0}><table><thead><tr><th scope="col">Student number</th><th scope="col">Name</th></tr></thead>
            <tbody>{currentRows.map((student) => <tr key={student.id}><td>{student.studentNumber}</td><td><Link className="text-link" prefetch={false}
              href={base + '/students/' + student.id + (cursor.data ? '?' + new URLSearchParams({ from: cursor.data }) : '')}>{student.displayName}</Link></td></tr>)}</tbody></table></div>
            : <div className="empty"><h2>No student records on this page</h2><p>{cursor.data ? 'Return to the first page to see more results.' : 'Student records will appear here after they are added.'}</p></div>}
          {(cursor.data || nextCursor) && <nav className="pagination" aria-label="Directory pages">
            {cursor.data && <Link className="button secondary" href={base}>First page</Link>}
            {nextCursor && <Link className="button secondary" href={base + '?' + new URLSearchParams({ after: nextCursor })}>Next page <span aria-hidden="true">→</span></Link>}
          </nav>}
        </section>}
    </main>
  </div>;
}
