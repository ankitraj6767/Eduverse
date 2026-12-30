import 'dart:async' show Timer, unawaited;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/edu_theme.dart';
import '../auth/workspace_session.dart';
import '../data/attendance_draft_exit.dart';
import '../data/attendance_status.dart' show AttendanceRosterFilter;
import '../data/event_intake_status.dart';
import '../data/exam_result_presentation.dart';
import '../data/homework_correction_draft.dart' show homeworkCorrectionDraft;
import '../data/homework_feedback_read.dart';
import '../data/library_navigation_capability.dart';
import '../data/linked_children_shortcut.dart';
import '../data/ordinary_attendance_refresh.dart';
import '../data/own_course_exam_wire.dart' show OwnCourseExam;
import '../data/released_report_sections.dart'
    show releasedReportSectionsForReading;
import '../data/released_report_selection.dart' show releasedReportReturnPage;
import '../data/school_directory.dart';
import '../data/unconfirmed_homework_read.dart';
import '../data/workspace_providers.dart';
import 'learner_day_timetable_view.dart';
import 'reviewed_class_staff_view.dart';

part 'workspace_appearance_view.dart';
part 'school_setup_review_view.dart';
part 'reviewed_school_accent_view.dart';
part 'reviewed_institution_profile_view.dart';
part 'workspace_quick_links_view.dart';
part 'workspace_quick_link_configuration_view.dart';
part 'academic_browse.dart';
part 'academic_catalogue_view.dart';
part 'academic_configuration_comparison_view.dart';
part 'reviewed_subject_catalogue_view.dart';
part 'reviewed_class_catalogue_view.dart';
part 'reviewed_manual_class_creation_view.dart';
part 'reviewed_manual_year_creation_view.dart';
part 'reviewed_manual_term_creation_view.dart';
part 'reviewed_manual_subject_creation_view.dart';
part 'reviewed_term_plan_view.dart';
part 'admissions_view.dart';
part 'reviewed_admission_guardian_invitation_view.dart';
part 'reviewed_admission_enrollment_view.dart';
part 'staff_admission_pipelines_view.dart';
part 'reviewed_admission_pipeline_copy_view.dart';
part 'recorded_admission_stage_summary_view.dart';
part 'assigned_classes_view.dart';
part 'staff_assigned_learning_view.dart';
part 'staff_assigned_quiz_author_view.dart';
part 'reviewed_assigned_course_draft_edit_view.dart';
part 'reviewed_assigned_course_publication_view.dart';
part 'reviewed_assigned_course_archive_view.dart';
part 'reviewed_assigned_course_creation_view.dart';
part 'reviewed_assigned_course_append_view.dart';
part 'reviewed_assigned_lesson_correction_view.dart';
part 'attendance_correction_review_view.dart';
part 'staff_class_announcements_view.dart';
part 'staff_school_notice_draft_view.dart';
part 'private_academic_programs_draft_view.dart';
part 'private_homepage_preview_view.dart';
part 'school_module_overview_view.dart';
part 'school_role_capabilities_view.dart';
part 'reviewed_member_invitation_view.dart';
part 'school_role_definitions_view.dart';
part 'assigned_timetable_view.dart';
part 'managed_timetable_view.dart';
part 'managed_timetable_placement_preview_view.dart';
part 'reviewed_timetable_term_copy_view.dart';
part 'reviewed_manual_period_view.dart';
part 'own_teacher_day_timetable_view.dart';
part 'staff_cover_assignment_view.dart';
part 'assigned_lesson_plan_view.dart';
part 'assigned_lesson_draft_author_view.dart';
part 'staff_class_agenda_view.dart';
part 'staff_class_activity_view.dart';
part 'staff_class_activity_history_view.dart';
part 'staff_class_closure_draft_view.dart';
part 'staff_terminology_view.dart';
part 'staff_terminology_settings_view.dart';
part 'attendance_batch_view.dart';
part 'reviewed_attendance_entry.dart';
part 'attendance_corrections_view.dart';
part 'class_attendance_view.dart';
part 'recorded_class_attendance_view.dart';
part 'family_attendance_view.dart';
part 'family_homework_view.dart';
part 'family_invoices_view.dart';
part 'family_recorded_fees_view.dart';
part 'event_registration_view.dart';
part 'staff_event_capacity_view.dart';
part 'facility_maintenance_view.dart';
part 'staff_facility_triage_view.dart';
part 'fee_plans_view.dart';
part 'staff_invoice_issue_view.dart';
part 'staff_draft_invoice_pair_view.dart';
part 'recorded_fee_receipt_summary_view.dart';
part 'issued_invoice_reference_view.dart';
part 'staff_recorded_fee_intent_section.dart';
part 'admission_invoice_ownership_view.dart';
part 'guardian_conference_view.dart';
part 'managed_class_conference_schedule_view.dart';
part 'own_assigned_conference_schedule_view.dart';
part 'guardian_exam_results_view.dart';
part 'hostel_attendance_view.dart';
part 'reviewed_hostel_mark_view.dart';
part 'active_hostel_inventory_view.dart';
part 'member_announcements_view.dart';
part 'member_canteen_view.dart';
part 'staff_canteen_view.dart';
part 'staff_canteen_publish_action.dart';
part 'staff_canteen_abandon_action.dart';
part 'member_certificates_view.dart';
part 'member_helpdesk_notes_view.dart';
part 'member_helpdesk_view.dart';
part 'staff_helpdesk_categories_view.dart';
part 'reviewed_helpdesk_category_view.dart';
part 'staff_helpdesk_claim_view.dart';
part 'staff_helpdesk_followthrough_view.dart';
part 'member_hostel_view.dart';
part 'member_learning_progress_view.dart';
part 'member_learning_quizzes_view.dart';
part 'member_learning_view.dart';
part 'member_library_loans_view.dart';
part 'staff_library_circulation_view.dart';
part 'staff_library_return_view.dart';
part 'staff_library_issue_view.dart';
part 'member_library_reservation_action_view.dart';
part 'member_library_reservations_view.dart';
part 'member_library_view.dart';
part 'staff_library_catalog_view.dart';
part 'reviewed_library_title_publication_view.dart';
part 'reviewed_library_title_creation_view.dart';
part 'member_library_dashboard_tile.dart';
part 'member_transport_view.dart';
part 'assigned_transport_routes_view.dart';
part 'reviewed_transport_route_draft_creation_view.dart';
part 'transport_issue_receipt_view.dart';
part 'reviewed_transport_issue_view.dart';
part 'assigned_trip_closure_view.dart';
part 'campus_catalogue_view.dart';
part 'reviewed_campus_catalogue_creation_view.dart';
part 'member_transport_trips_view.dart';
part 'my_children_view.dart';
part 'paged_students.dart';
part 'personal_exam_result_view.dart';
part 'personal_exams_view.dart';
part 'staff_exam_schedule_view.dart';
part 'reviewed_manual_exam_draft_view.dart';
part 'staff_recorded_marks_view.dart';
part 'reviewed_staff_mark_correction_view.dart';
part 'reviewed_staff_mark_approval_view.dart';
part 'reviewed_staff_mark_release_view.dart';
part 'staff_grade_scales_view.dart';
part 'staff_report_templates_view.dart';
part 'reviewed_report_template_version_append_view.dart';
part 'reviewed_report_template_creation_view.dart';
part 'staff_report_review_view.dart';
part 'reviewed_assigned_report_approval_view.dart';
part 'reviewed_assigned_report_release_view.dart';
part 'reviewed_report_draft_author_view.dart';
part 'released_report_cards_view.dart';
part 'report_card_availability_view.dart';
part 'school_calendar_view.dart';
part 'reviewed_class_calendar_event_creation_view.dart';
part 'reviewed_class_calendar_event_publication_view.dart';
part 'staff_audit_timeline_view.dart';
part 'staff_surveys_view.dart';
part 'staff_survey_draft_editor_view.dart';
part 'reviewed_staff_survey_publication_view.dart';
part 'staff_survey_closure_view.dart';
part 'staff_survey_results_view.dart';
part 'staff_time_view.dart';
part 'staff_followups_view.dart';
part 'staff_followup_completion_view.dart';
part 'operational_checklists_view.dart';
part 'operational_template_order_view.dart';
part 'teacher_cover_view.dart';
part 'academic_rollover_preview_view.dart';
part 'selected_academic_rollover_preview_view.dart';
part 'reviewed_learner_rollover_apply_view.dart';
part 'recorded_promotion_observation_view.dart';
part 'curriculum_objectives_view.dart';
part 'reviewed_curriculum_withdrawal_view.dart';
part 'selected_curriculum_publication_summary_view.dart';
part 'subject_groups_view.dart';
part 'subject_group_order_view.dart';
part 'reviewed_subject_group_creation_view.dart';
part 'reviewed_subject_group_membership_view.dart';
part 'student_recognition_view.dart';
part 'staff_sport_achievement_release_view.dart';
part 'staff_recorded_recognition_view.dart';
part 'school_invite_form.dart';
part 'school_operations_view.dart';
part 'asset_out_of_service_view.dart';
part 'school_assets_view.dart';
part 'reviewed_asset_label_correction_view.dart';
part 'school_asset_tag_lookup_view.dart';
part 'school_facilities_view.dart';
part 'facility_unavailable_view.dart';
part 'school_stock_alerts_view.dart';
part 'school_stock_code_lookup_view.dart';
part 'school_stock_view.dart';
part 'reviewed_stock_movement_view.dart';
part 'school_stock_threshold_view.dart';
part 'staff_leave_view.dart';
part 'staff_leave_review_view.dart';
part 'staff_leave_category_labels_view.dart';
part 'student_homework_feedback_view.dart';
part 'staff_homework_draft_release_view.dart';
part 'assigned_private_homework_view.dart';
part 'assigned_private_homework_publication_view.dart';
part 'reviewed_published_homework_unpublish_view.dart';
part 'reviewed_homework_creation_view.dart';
part 'student_homework_view.dart';
part 'student_placements_view.dart';
part 'reviewed_manual_placement_view.dart';
part 'reviewed_student_name_view.dart';
part 'reviewed_withdrawal_view.dart';
part 'placement_transition_context_view.dart';
part 'student_graduation_view.dart';
part 'private_graduation_release_view.dart';
part 'placement_provenance_view.dart';
part 'reviewed_manual_promotion_view.dart';
part 'workspace_pager.dart';

enum _WorkspaceArea {
  schoolSetupReview,
  students,
  academics,
  assigned,
  children,
  admissions,
  staffAdmissionPipelines,
  fees,
  issuedInvoiceReference,
  staffInvoiceIssue,
  studentHomework,
  personalExams,
  staffExamSchedule,
  staffRecordedMarks,
  staffGradeScales,
  staffReportTemplates,
  staffReportReview,
  staffReportAuthor,
  reportCards,
  linkedReportCards,
  schoolAudit,
  calendar,
  myAttendance,
  linkedAttendance,
  library,
  staffCirculation,
  learning,
  transport,
  managerTransportArchive,
  transportRouteDraftCreation,
  assignedTransportRoutes,
  assignedTripClosure,
  campusCatalogue,
  campusCatalogueCreation,
  exactAssignedCampus,
  exactCampusGrantReceipt,
  exactTransportIssueReceipt,
  reviewedTransportIssue,
  notices,
  schoolNoticeDraft,
  privateAcademicProgramsDraft,
  privateHomepagePreview,
  privateAcademicProgramsPublication,
  managedTimetable,
  schoolModuleOverview,
  reviewedSchoolAccent,
  reviewedInstitutionProfile,
  schoolRoleCapabilities,
  schoolRoleDefinitions,
  workspaceQuickLinkConfiguration,
  hostel,
  conferences,
  operations,
  certificates,
  studentRecognition,
  staffSportRelease,
  canteen,
  teacherCover,
  academicRollover,
  curriculumObjectives,
  helpdesk,
  staffHelpdeskCategories,
  staffHelpdeskClaims,
  staffHelpdeskFollowthrough,
  stock,
  stockAlerts,
  assets,
  facilities,
  hostelAttendance,
  activeHostelInventory,
  staffLeave,
  staffLeaveReview,
  staffLeaveLabels,
  staffSurveys,
  staffSurveyDrafts,
  staffSurveyPublication,
  staffSurveyResults,
  staffEventCapacity,
  staffTime,
  staffFollowups,
  operationalChecklists,
}

class WorkspaceScreen extends ConsumerWidget {
  const WorkspaceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(workspaceProvider);
    if (runtime == null) {
      return const _Frame(
        child: _Notice(
          'Private workspace unavailable',
          'Private sign-in is not enabled in this build. You can still use the public school lookup.',
        ),
      );
    }
    final session = runtime.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final child = switch (session.phase) {
          SessionPhase.loading => const _Busy(),
          SessionPhase.signedOut => _Notice(
            'Sign in to your workspace',
            session.browserLogoutUnconfirmed
                ? 'You are signed out of the app. Browser sign-out was not confirmed. On a shared device, sign out in the browser too.'
                : session.signInFailed
                ? 'Sign-in could not be completed. Try again.'
                : 'Use the account your school assigned. Sign-in opens in your device browser.',
            actions: [('Sign in', session.signIn)],
          ),
          SessionPhase.restoreFailed => _Notice(
            'Could not restore session',
            'Retry, or remove the saved session and sign in again.',
            actions: [
              ('Retry', session.restore),
              ('Remove saved session', session.signOut),
            ],
          ),
          SessionPhase.eraseFailed => _Notice(
            'Could not remove saved session',
            'The workspace remains locked. Retry removal before handing over this device.',
            actions: [('Retry removal', session.signOut)],
          ),
          SessionPhase.signedIn => _SchoolPicker(
            // Replacing this controller must discard its issued navigation
            // proofs, even when the same signed-in session remains active.
            key: ValueKey((runtime, session.generation)),
            runtime: runtime,
          ),
        };
        return session.phase == SessionPhase.signedIn
            ? child
            : _Frame(child: child);
      },
    );
  }
}

class _SchoolPicker extends StatefulWidget {
  const _SchoolPicker({required this.runtime, super.key});
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolPicker> createState() => _SchoolPickerState();
}

class _SchoolPickerState extends State<_SchoolPicker> {
  SchoolMembership? _school;
  _WorkspaceArea? _area;
  AcademicYear? _year;
  bool _showManualClassCreation = false;
  bool _showManualYearCreation = false;
  bool _showManualTermCreation = false;
  bool _showManualSubjectCreation = false;
  SubjectGroupYear? _subjectGroupYear;
  _AcademicCatalogueArea? _academicCatalogueArea;
  bool _showStaffTerminologySettings = false;
  final _setupReview=GlobalKey<_SchoolSetupReviewState>();
  final _institutionProfile=GlobalKey<_ReviewedInstitutionProfileState>();
  final _subjectGroups = GlobalKey<_SubjectGroupsViewState>();
  AcademicClass? _course;
  StaffClassAgendaAccess? _classAgenda;
  ManagedClassConferenceScheduleAccess? _classConferenceSchedule;
  StaffClassClosureAccess? _classClosureDraft;
  final _classClosureForm = GlobalKey<_StaffClassClosureDraftViewState>();
  final _closureFences = <StaffClassClosureFence>[];
  final _agendaKey = GlobalKey<_StaffClassAgendaViewState>();
  AssignedClass? _assigned;
  bool _showTimetable = false;
  bool _showClassAnnouncements = false;
  final _classAnnouncements = GlobalKey<_StaffClassAnnouncementsViewState>();
  bool _showStaffHomeworkDraftRelease = false;
  bool _showAssignedPrivateHomework = false;
  bool _showStaffAssignedLearning = false;
  bool _showOwnConferenceSchedule = false;
  final _ownConferenceSchedule = GlobalKey<_OwnAssignedConferenceScheduleViewState>();
  bool _freshSchoolsAfterLessonCorrection = false;
  bool _freshSchoolsAfterHomeworkUnpublish = false;
  bool _showClassActivity = false;
  final _staffAssignedLearning = GlobalKey<_StaffAssignedLearningViewState>();
  bool _showCorrectionReview = false;
  final _correctionReview = GlobalKey<_AttendanceCorrectionReviewViewState>();
  final _staffHomeworkDraftRelease =
      GlobalKey<_StaffHomeworkDraftReleaseViewState>();
  AssignedTimetableTerm? _timetableTerm;
  bool _showOwnRegularTimetable = false;
  AssignedLessonDate? _lessonPlanPrefill;
  TimetablePeriod? _lessonPeriod;
  final _lessonPlanView = GlobalKey<_AssignedLessonPlanViewState>();
  AdmissionCaseLink? _admission;
  FeePlanLink? _feePlan;
  ExamResultSelection? _examResult;
  _ExamScheduleReturn? _studentExamReturn;
  ReportCardChild? _reportChild;
  _ReportChildPage? _reportChildReturnPage;
  ReportCardSelection? _reportCard;
  bool _reportCardOpenedFromList = false;
  ({ReportCardCursor after, int page})? _reportReturnPage;
  ReportAvailabilityAccess? _reportAvailability;
  GuardianExamSelection? _guardianExam;
  GuardianExamChildSelection? _guardianExamChild;
  _ExamScheduleReturn? _guardianExamReturn;
  _GuardianExamChooserReturn? _guardianExamChooserReturn;
  FamilyAccess? _familyExams;
  StudentPlacementLink? _studentPlacement;
  ({SchoolMembership school, StudentSummary row, WorkspaceRuntime runtime, int generation, int epoch})? _studentNameCorrection;
  int _studentDirectoryRevision = 0;
  VoidCallback? _studentNameCleanup;
  ({StudentPlacementLink student, int actor, int epoch})? _manualPlacement;
  ({StudentPlacement placement, StudentPlacementLink student, int actor, int epoch})? _staffDraftPairPlacement;
  StaffRecognitionStudent? _recognitionStudent;
  final _recordedRecognition = GlobalKey<_StaffRecordedRecognitionViewState>();
  StudentPlacement? _placementProvenance;
  ({SchoolMembership school,StudentPlacementLink student,StudentPlacement source,WorkspaceRuntime runtime,AccessLease lease})? _originalPromotion;
  VoidCallback? _originalPromotionCleanup;
  bool _freshSchoolsAfterPromotion=false;
  StudentPlacement? _placementTransitionContext;
  ({StudentPlacement placement, int actor, int epoch})? _placementRollover;
  final _knownRollover = GlobalKey<_AcademicRolloverViewState>();
  bool _showStudentGraduation = false;
  FamilyAccess? _familyFees;
  FamilyAccess? _familyHomework;
  final _familyInvoiceDetail = GlobalKey<_FamilyInvoiceDetailViewState>();
  FamilyInvoiceLink? _familyInvoice;
  _FamilyInvoiceListPosition? _familyInvoiceReturnPage;
  bool _showFamilyReceipts = false;
  _ClassTool? _classTool;
  bool _showReviewedClassStaff = false;
  _StudentWorkSelection? _studentWork;
  ({SchoolMembership school, int account, int epoch})? _learnerDayTimetable;
  _StudentHomeworkReturnPage? _studentHomeworkReturnPage;
  final _submissionForm = GlobalKey<_StudentHomeworkSubmissionViewState>();
  final _assignedAttendance = GlobalKey<_ClassAttendanceViewState>();
  AttendanceChild? _attendanceChild;
  final _familyAttendance = GlobalKey<_FamilyAttendanceViewState>();
  ({LibraryCatalogAccess access, bool guardian})? _libraryLoans;
  LibraryLoanChild? _libraryLoanChild;
  LibraryCatalogAccess? _libraryReservationsAccess;
  final _libraryReservations = GlobalKey<_MemberLibraryReservationsViewState>();
  ({LearningAccess access, bool guardian})? _learningAudience;
  LearningChild? _learningChild;
  PublishedLearningCourse? _learningCourse;
  final _learningDetail = GlobalKey<_LearningCourseDetailViewState>();
  ({MemberTransportAccess access, bool guardian, bool history})?
  _transportAudience;
  TransportChild? _transportChild;
  bool _showRecordedTripsFromStop = false;
  final _tripHistory = GlobalKey<_MemberTransportTripsViewState>();
  ({MemberAnnouncementsAccess access, bool guardian})? _noticeAudience;
  AnnouncementChild? _noticeChild;
  final _linkedNotices = GlobalKey<_MemberAnnouncementsViewState>();
  ({MemberHostelAccess access, bool guardian})? _hostelAudience;
  HostelChild? _hostelChild;
  final _conferences = GlobalKey<_GuardianConferenceViewState>();
  final _operations = GlobalKey<_SchoolOperationsViewState>();
  ({MemberCertificateAccess access, bool guardian})? _certificateAudience;
  CertificateChild? _certificateChild;
  ReleasedBonafide? _certificateRecord;
  _CertificateReturn? _certificateReturn;
  final _helpdesk = GlobalKey<_MemberHelpdeskViewState>();
  final _staffHelpdeskClaims = GlobalKey<_StaffHelpdeskClaimViewState>();
  final _staffHelpdeskFollowthrough =
      GlobalKey<_StaffHelpdeskFollowthroughViewState>();
  final _stock = GlobalKey<_SchoolStockViewState>();
  final _stockAlerts = GlobalKey<_SchoolStockAlertsViewState>();
  final _assets = GlobalKey<_SchoolAssetsViewState>();
  final _facilities = GlobalKey<_SchoolFacilitiesViewState>();
  final _hostelAttendance = GlobalKey<_StaffHostelAttendanceViewState>();
  final _activeHostelInventory = GlobalKey<_ActiveHostelInventoryViewState>();
  final _staffLeave = GlobalKey<_StaffLeaveViewState>();
  final _staffLeaveLabels = GlobalKey<_StaffLeaveCategoryLabelsViewState>();
  final _staffLeaveReview = GlobalKey<_StaffLeaveReviewViewState>();
  final _staffSurveys = GlobalKey<_StaffSurveysViewState>();
  final _staffTime = GlobalKey<_OwnStaffTimeScreenState>();
  final _staffFollowups = GlobalKey<_OwnStaffFollowupsViewState>();
  final _campusCatalogue = GlobalKey<_CampusCatalogueViewState>();
  final _staffCirculation = GlobalKey<_StaffCirculationViewState>();
  final _libraryReturnFences = <StaffLibraryReturnFence>[];
  final _managerTransportArchive =
      GlobalKey<_ManagerTransportArchiveViewState>();
  final _assignedTransportRoutes =
      GlobalKey<_AssignedTransportRoutesViewState>();
  final _assignedTripClosure = GlobalKey<_AssignedTripClosureViewState>();
  final _operationalChecklists = GlobalKey<_OperationalChecklistsViewState>();
  final _studentRecognition = GlobalKey<_StudentRecognitionViewState>();
  final _staffSportRelease = GlobalKey<_StaffSportAchievementReleaseViewState>();
  final _canteen = GlobalKey<_CanteenWorkspaceEntryState>();
  final _teacherCover = GlobalKey<_OwnTeacherCoverViewState>();
  final _academicRollover = GlobalKey<_AcademicRolloverViewState>();
  final _curriculumObjectives = GlobalKey<_CurriculumObjectivesViewState>();
  final _memberLibrary = GlobalKey<_LibraryWorkspaceEntryState>();
  final _schoolCalendar = GlobalKey<_SchoolCalendarViewState>();
  final _staffReportReview = GlobalKey<_StaffReportReviewViewState>();
  bool _showInvite = false;
  bool _inviteAccepted = false;
  final _inviteForm = GlobalKey<_SchoolInviteFormState>();
  CancelToken? _request;
  late Future<List<SchoolMembership>> _memberships;

  // Share only opaque same-visit return fences, never review bodies or tokens.
  void _clearLibraryReturnsOnLock() {
    final session = widget.runtime.session;
    if (session.protectedReadsSuspended ||
        session.phase != SessionPhase.signedIn) {
      _libraryReturnFences.clear();
    }
  }

  void _clearStudentNameCorrection() {
    final unregister = _studentNameCleanup;
    _studentNameCleanup = null;
    unregister?.call();
    if (_studentNameCorrection != null) {
      _studentNameCorrection = null;
      _studentDirectoryRevision++;
    }
  }

  void _clearStudentNameOnSessionChange() {
    final selection = _studentNameCorrection;
    final session = widget.runtime.session;
    if (selection != null && (!identical(selection.runtime, widget.runtime) ||
        selection.generation != session.generation || selection.epoch != session.protectedReadEpoch ||
        session.protectedReadsSuspended || session.phase != SessionPhase.signedIn)) {
      if (mounted) setState(_clearStudentNameCorrection);
    }
  }

  Future<void> _openStudentNameCorrection(SchoolMembership school, StudentSummary row, WorkspaceRuntime runtime) async {
    final session = runtime.session;
    final revision = _studentDirectoryRevision;
    bool current() => mounted && identical(_school, school) && _area == _WorkspaceArea.students &&
      _studentDirectoryRevision == revision && _studentNameCorrection == null &&
      _studentPlacement == null && _recognitionStudent == null && identical(widget.runtime, runtime) &&
      runtime.directory.canReviewStudentName(school, row);
    if (!current()) return;
    try {
      final lease = await session.access();
      if (!current() || !session.isCurrentBearer(lease)) return;
      final selection = (school: school, row: row, runtime: runtime,
        generation: session.generation, epoch: session.protectedReadEpoch);
      final unregister = session.registerAccessCleanup(lease, () {
        if (mounted && _studentNameCorrection == selection) {
          setState(_clearStudentNameCorrection);
        }
      });
      setState(() {
        _studentNameCleanup = unregister;
        _studentNameCorrection = selection;
      });
    } on NoWorkspaceSession {
      // No correction route opens for a changed or expired bearer.
    }
  }

  void _clearOriginalPromotionScope(){
    _originalPromotionCleanup?.call();_originalPromotionCleanup=null;_originalPromotion=null;
    _request?.cancel();_request=null;
    _memberships=Future.value(<SchoolMembership>[]);
    _placementProvenance=null;_studentPlacement=null;_school=null;_area=null;
    _freshSchoolsAfterPromotion=true;
  }

  void _openOriginalPromotion(SchoolMembership school,StudentPlacementLink student,StudentPlacement source,
      WorkspaceRuntime runtime,AccessLease lease){
    final session=runtime.session;
    if(!mounted||_area!=_WorkspaceArea.students||!identical(_school,school)||
        !identical(_studentPlacement,student)||!identical(_placementProvenance,source)||
        !identical(widget.runtime,runtime)||_originalPromotion!=null||_manualPlacement!=null||
        _staffDraftPairPlacement!=null||_placementRollover!=null||_placementTransitionContext!=null||
        _showStudentGraduation||_recognitionStudent!=null||_studentNameCorrection!=null||
        !runtime.directory.canReviewOriginalPromotion(school,source)||!session.isCurrentBearer(lease)){return;}
    final route=(school:school,student:student,source:source,runtime:runtime,lease:lease);
    try{
      final unregister=session.registerAccessCleanup(lease,(){
        if(mounted&&_originalPromotion==route){
          setState(_clearOriginalPromotionScope);
        }
      });
      setState((){_originalPromotion=route;_originalPromotionCleanup=unregister;});
    }on NoWorkspaceSession{
      if(mounted&&identical(_placementProvenance,source)){setState(_clearOriginalPromotionScope);}
    }
  }

  void _loadSchoolsAfterPromotion(){
    final session=widget.runtime.session;
    if(!_freshSchoolsAfterPromotion||session.phase!=SessionPhase.signedIn||
        session.protectedReadsSuspended){return;}
    setState((){_freshSchoolsAfterPromotion=false;_load();});
  }

  void _load() {
    _request?.cancel();
    final request = _request = CancelToken();
    _memberships = widget.runtime.directory.memberships(cancel: request);
  }

  @override
  void initState() {
    super.initState();
    widget.runtime.session.addListener(_clearLibraryReturnsOnLock);
    widget.runtime.session.addListener(_clearStudentNameOnSessionChange);
    _load();
  }

  @override
  void didUpdateWidget(covariant _SchoolPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.runtime, widget.runtime)) {
      if(_originalPromotion!=null){_clearOriginalPromotionScope();}
      oldWidget.runtime.session.removeListener(_clearStudentNameOnSessionChange);
      _clearStudentNameCorrection();
      widget.runtime.session.addListener(_clearStudentNameOnSessionChange);
    }
  }

  @override
  void dispose() {
    _institutionProfile.currentState?._retire();
    widget.runtime.session.removeListener(_clearLibraryReturnsOnLock);
    widget.runtime.session.removeListener(_clearStudentNameOnSessionChange);
    _clearStudentNameCorrection();
    _originalPromotionCleanup?.call();_originalPromotionCleanup=null;_originalPromotion=null;
    _libraryReturnFences.clear();
    _request?.cancel();
    super.dispose();
  }

  void _selectAssigned(AssignedClass record) =>
      setState(() => _assigned = record);

  void _selectClassTool(_ClassTool tool) => setState(() => _classTool = tool);

  void _openAssignedTimetable() => setState(() => _showTimetable = true);

  void _openCorrectionReview() => setState(() => _showCorrectionReview = true);

  void _openStaffClassAnnouncements() =>
      setState(() => _showClassAnnouncements = true);

  void _openClassActivity() => setState(() => _showClassActivity = true);

  void _openOwnConferenceSchedule(SchoolMembership school, AssignedClass assigned,
      WorkspaceRuntime runtime) {
    if (identical(_school, school) && identical(_assigned, assigned) &&
        identical(widget.runtime, runtime) && _classTool == null &&
        runtime.directory.canReadOwnConferenceSchedule(school, assigned)) {
      setState(() => _showOwnConferenceSchedule = true);
    }
  }

  void _loseOwnConferenceScope(SchoolMembership school, AssignedClass assigned,
      WorkspaceRuntime runtime) {
    if (!mounted || !identical(_school, school) || !identical(_assigned, assigned) ||
        !identical(widget.runtime, runtime) || !_showOwnConferenceSchedule ||
        _area != _WorkspaceArea.assigned) {
      return;
    }
    setState(() {
      _showOwnConferenceSchedule = false;
      _assigned = null;
      _classTool = null;
      _school = null;
      _area = null;
      _request?.cancel();
      _request = null;
      _memberships = Future.value(<SchoolMembership>[]);
      _freshSchoolsAfterLessonCorrection = true;
    });
  }

  void _openStaffAssignedLearning() =>
      setState(() => _showStaffAssignedLearning = true);

  void _clearAssignedLearningScopeAfterRawLock(
      SchoolMembership school, AssignedClass assigned, WorkspaceRuntime runtime) {
    if (!mounted || !identical(_school, school) || !identical(_assigned, assigned) ||
        !identical(widget.runtime, runtime) || !_showStaffAssignedLearning ||
        _area != _WorkspaceArea.assigned) {
      return;
    }
    setState(() {
      _request?.cancel();
      _request = null;
      _memberships = Future.value(<SchoolMembership>[]);
      _school = null;
      _assigned = null;
      _area = null;
      _classTool = null;
      _showStaffAssignedLearning = false;
      _freshSchoolsAfterLessonCorrection = true;
    });
  }

  void _clearAssignedHomeworkScopeAfterRawLock(
      SchoolMembership school, AssignedClass assigned, WorkspaceRuntime runtime) {
    if (!mounted || !identical(_school, school) || !identical(_assigned, assigned) ||
        !identical(widget.runtime, runtime) || !_showAssignedPrivateHomework ||
        _area != _WorkspaceArea.assigned) {
      return;
    }
    setState(() {
      _request?.cancel();
      _request = null;
      _memberships = Future.value(<SchoolMembership>[]);
      _school = null;
      _assigned = null;
      _area = null;
      _classTool = null;
      _showAssignedPrivateHomework = false;
      _freshSchoolsAfterHomeworkUnpublish = true;
    });
  }

  void _loadSchoolsAfterLessonCorrection() {
    final session = widget.runtime.session;
    if ((!_freshSchoolsAfterLessonCorrection && !_freshSchoolsAfterHomeworkUnpublish) ||
        session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended) {
      return;
    }
    setState(() {
      _freshSchoolsAfterLessonCorrection = false;
      _freshSchoolsAfterHomeworkUnpublish = false;
      _load();
    });
  }

  void _openStaffHomeworkDraftRelease() =>
      setState(() => _showStaffHomeworkDraftRelease = true);

  void _setAssignedPrivateHomework(bool showing) =>
      setState(() => _showAssignedPrivateHomework = showing);

  void _selectAssignedTerm(
    AssignedTimetableTerm term, {
    bool ownRegular = false,
  }) => setState(() {
    _lessonPeriod = null;
    _lessonPlanPrefill = null;
    _showOwnRegularTimetable = ownRegular;
    _timetableTerm = term;
  });

  void _selectLessonPeriod(TimetablePeriod period, DateTime? planDay) {
    final term = _timetableTerm;
    if (term == null) return;
    final prefill = planDay == null
        ? null
        : AssignedLessonDate.review(
            term,
            period,
            planDay.toIso8601String().split('T').first,
          );
    if (planDay != null && prefill == null) return;
    setState(() {
      _lessonPeriod = period;
      _lessonPlanPrefill = prefill;
    });
  }

  void _openInvitation() => setState(() {
    _showInvite = true;
    _inviteAccepted = false;
  });

  void _invitationAccepted() {
    if (!mounted ||
        !_showInvite ||
        widget.runtime.session.phase != SessionPhase.signedIn) {
      return;
    }
    setState(() {
      _showInvite = false;
      _inviteAccepted = true;
      _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final school = _school;
    final session = widget.runtime.session;
    final isNested = school != null || _showInvite;
    void back() => setState(() {
      if (_showInvite) {
        _inviteForm.currentState?._forget();
        _showInvite = false;
        // A sent request may have succeeded even when the form was left.
        _load();
      } else if (_area==_WorkspaceArea.reviewedInstitutionProfile) {
        _institutionProfile.currentState?._retire();
        _area=null;
      } else if (_area==_WorkspaceArea.schoolSetupReview) {
        _setupReview.currentState?._retire();
        _area=null;
      } else if (_familyAttendance.currentState?._returnToRange() ?? false) {
        return;
      } else if (_operations.currentState?._returnToDate() ?? false) {
        return;
      } else if (_conferences.currentState?._back() ?? false) {
        return;
      } else if (_operationalChecklists.currentState?._back() ?? false) {
        return;
      } else if (_staffCirculation.currentState?._back() ?? false) {
        return;
      } else if (_campusCatalogue.currentState?._back() ?? false) {
        return;
      } else if (_assignedTripClosure.currentState?._back() ?? false) {
        return;
      } else if (_managerTransportArchive.currentState?._back() ?? false) {
        return;
      } else if (_assignedTransportRoutes.currentState?._back() ?? false) {
        return;
      } else if (_staffFollowups.currentState?._back() ?? false) {
        return;
      } else if (_staffTime.currentState?._back() ?? false) {
        return;
      } else if (_staffSurveys.currentState?._back() ?? false) {
        return;
      } else if (_staffLeaveLabels.currentState?._back() ?? false) {
      } else if (_staffLeaveReview.currentState?._back() ?? false) {
        return;
      } else if (_staffLeave.currentState?._back() ?? false) {
        return;
      } else if (_activeHostelInventory.currentState?._back() ?? false) {
      } else if (_hostelAttendance.currentState?._back() ?? false) {
        return;
      } else if (_facilities.currentState?._back() ?? false) {
        return;
      } else if (_assets.currentState?._back() ?? false) {
        return;
      } else if (_stock.currentState?._back() ?? false) {
        return;
      } else if (_stockAlerts.currentState?._back() ?? false) {
        return;
      } else if (_staffHelpdeskFollowthrough.currentState?._back() ?? false) {
        return;
      } else if (_staffHelpdeskClaims.currentState?._back() ?? false) {
        return;
      } else if (_helpdesk.currentState?._back() ?? false) {
        return;
      } else if (_curriculumObjectives.currentState?._back() ?? false) {
        return;
      } else if (_academicRollover.currentState?._back() ?? false) {
        return;
      } else if (_teacherCover.currentState?._back() ?? false) {
        return;
      } else if (_canteen.currentState?._back() ?? false) {
        return;
      } else if (_staffSportRelease.currentState?._back() ?? false) {
        return;
      } else if (_studentRecognition.currentState?._back() ?? false) {
        return;
      } else if (_certificateRecord != null) {
        _certificateRecord = null;
      } else if (_certificateChild != null) {
        _certificateChild = null;
        _certificateReturn = null;
      } else if (_certificateAudience != null) {
        _certificateAudience = null;
        _certificateReturn = null;
      } else if (_hostelChild != null) {
        _hostelChild = null;
      } else if (_hostelAudience != null) {
        _hostelAudience = null;
      } else if (_noticeChild != null) {
        if (_linkedNotices.currentState?._returnToNotices() ?? false) return;
        _noticeChild = null;
      } else if (_noticeAudience != null) {
        _noticeAudience = null;
      } else if (_showRecordedTripsFromStop) {
        _showRecordedTripsFromStop = false;
      } else if (_tripHistory.currentState?._returnToDay() ?? false) {
        return;
      } else if (_transportChild != null) {
        _transportChild = null;
      } else if (_transportAudience != null) {
        _transportAudience = null;
      } else if (_learningCourse != null) {
        if (_learningDetail.currentState?._backInsideCourse() ?? false) return;
        _learningCourse = null;
      } else if (_learningChild != null) {
        _learningChild = null;
      } else if (_learningAudience != null) {
        _learningAudience = null;
      } else if (_libraryReservationsAccess != null) {
        if (_libraryReservations.currentState?._back() ?? false) return;
        _libraryReservationsAccess = null;
      } else if (_libraryLoanChild != null) {
        _libraryLoanChild = null;
      } else if (_libraryLoans != null) {
        _libraryLoans = null;
      } else if (_attendanceChild != null) {
        _attendanceChild = null;
      } else if (_staffReportReview.currentState?._back() ?? false) {
        return;
      } else if (_reportAvailability != null) {
        _reportAvailability = null;
      } else if (_reportCard != null) {
        _reportCard = null;
        _reportCardOpenedFromList = false;
      } else if (_reportChild != null) {
        _reportChild = null;
        _reportReturnPage = null;
      } else if (_guardianExamChild != null) {
        _guardianExamChild = null;
      } else if (_guardianExam != null) {
        _guardianExam = null;
        _guardianExamChooserReturn = null;
      } else if (_familyExams != null) {
        _familyExams = null;
        _guardianExamReturn = null;
      } else if (_examResult != null) {
        _examResult = null;
      } else if (_learnerDayTimetable != null) {
        _learnerDayTimetable = null;
      } else if (_studentWork != null) {
        _submissionForm.currentState?._forget();
        _studentWork = null;
      } else if (_showFamilyReceipts) {
        _showFamilyReceipts = false;
      } else if (_familyInvoice != null) {
        if (_familyInvoiceDetail.currentState?._returnFromReceiptLookup() ??
            false) {
          return;
        }
        _familyInvoice = null;
      } else if (_familyFees != null) {
        _familyFees = null;
        _familyInvoiceReturnPage = null;
      } else if (_familyHomework != null) {
        _familyHomework = null;
      } else if (_manualPlacement != null) {
        _manualPlacement = null;
      } else if (_staffDraftPairPlacement != null) {
        _staffDraftPairPlacement = null;
      } else if (_placementRollover != null) {
        if (_knownRollover.currentState?._back() ?? false) return;
        _placementRollover = null;
      } else if (_placementTransitionContext != null) {
        _placementTransitionContext = null;
      } else if (_originalPromotion != null) {
        _clearOriginalPromotionScope();
      } else if (_placementProvenance != null) {
        _placementProvenance = null;
      } else if (_showStudentGraduation) {
        _showStudentGraduation = false;
      } else if (_recognitionStudent != null) {
        if (_recordedRecognition.currentState?._back() ?? false) return;
        _recognitionStudent = null;
      } else if (_studentNameCorrection != null) {
        _clearStudentNameCorrection();
      } else if (_studentPlacement != null) {
        _studentPlacement = null;
      } else if (_admission != null) {
        _admission = null;
      } else if (_feePlan != null) {
        _feePlan = null;
      } else if (_lessonPeriod != null) {
        if (_lessonPlanView.currentState?._back() ?? false) return;
        _lessonPeriod = null;
      } else if (_timetableTerm != null) {
        _timetableTerm = null;
        _showOwnRegularTimetable = false;
        _lessonPlanPrefill = null;
      } else if (_showClassAnnouncements) {
        if (_classAnnouncements.currentState?._back() ?? false) return;
        _showClassAnnouncements = false;
      } else if (_showOwnConferenceSchedule) {
        _ownConferenceSchedule.currentState?._retire();
        _showOwnConferenceSchedule = false;
      } else if (_showClassActivity) {
        _showClassActivity = false;
      } else if (_showStaffAssignedLearning) {
        if (_staffAssignedLearning.currentState?._back() ?? false) return;
        _showStaffAssignedLearning = false;
      } else if (_showAssignedPrivateHomework) {
        _showAssignedPrivateHomework = false;
      } else if (_showStaffHomeworkDraftRelease) {
        if (_staffHomeworkDraftRelease.currentState?._back() ?? false) return;
        _showStaffHomeworkDraftRelease = false;
      } else if (_showCorrectionReview) {
        if (_correctionReview.currentState?._returnToDayInput() ?? false) {
          return;
        }
        _showCorrectionReview = false;
      } else if (_showTimetable) {
        _showTimetable = false;
      } else if (_classClosureDraft != null) {
        final form = _classClosureForm.currentState;
        if (form == null) {
          _classClosureDraft = null;
        } else {
          form._requestClose();
        }
        return;
      } else if (_classConferenceSchedule != null) {
        _classConferenceSchedule = null;
      } else if (_classAgenda != null) {
        if (_agendaKey.currentState?._back() ?? false) return;
        _classAgenda = null;
      } else if (_showReviewedClassStaff) {
        _showReviewedClassStaff = false;
      } else if (_classTool != null) {
        if (_assignedAttendance.currentState?._closeBatch() ?? false) return;
        if (_assignedAttendance.currentState?._closeCorrections() ?? false) {
          return;
        }
        _classTool = null;
      } else if (_assigned != null) {
        _assigned = null;
      } else if (_course != null) {
        _course = null;
      } else if (_subjectGroupYear != null) {
        if (_subjectGroups.currentState?._back() ?? false) return;
        _subjectGroupYear = null;
      } else if (_showStaffTerminologySettings) {
        _showStaffTerminologySettings = false;
      } else if (_showManualSubjectCreation) {
        _showManualSubjectCreation = false;
        _academicCatalogueArea = null;
        _year = null;
      } else if (_showManualTermCreation) {
        _showManualTermCreation = false;
        _academicCatalogueArea = null;
        _year = null;
      } else if (_academicCatalogueArea != null) {
        _academicCatalogueArea = null;
      } else if (_showManualYearCreation) {
        _showManualYearCreation = false;
        _year = null;
        _area = null;
      } else if (_showManualClassCreation) {
        _showManualClassCreation = false;
        _year = null;
      } else if (_year != null) {
        _year = null;
      } else if (_area != null) {
        if (_memberLibrary.currentState?._returnToSearch() ?? false) return;
        if (_schoolCalendar.currentState?._returnToRange() ?? false) return;
        if (_area == _WorkspaceArea.studentHomework) {
          _studentHomeworkReturnPage = null;
        }
        _area = null;
        _reportReturnPage = null;
        _reportChildReturnPage = null;
        _studentExamReturn = null;
        _guardianExamReturn = null;
        _guardianExamChooserReturn = null;
      } else {
        _school = null;
        _reportReturnPage = null;
        _reportChildReturnPage = null;
        _studentExamReturn = null;
        _guardianExamReturn = null;
        _guardianExamChooserReturn = null;
        _load();
      }
    });
    Widget frame() {
      return _Frame(
        onSignOut: session.signOut,
        onBack: isNested ? back : null,
        child: _showInvite
            ? _SchoolInviteForm(
                key: _inviteForm,
                runtime: widget.runtime,
                onRedeemed: _invitationAccepted,
              )
            : (_freshSchoolsAfterLessonCorrection || _freshSchoolsAfterHomeworkUnpublish)
            ? _Notice(
                'Fresh school and class selection required',
                _freshSchoolsAfterHomeworkUnpublish
                  ? 'The private homework review was cleared. Load current schools and select your class again.'
                  : 'The private course review was cleared. Load current schools and select your class again.',
                actions: session.protectedReadsSuspended
                  ? const []
                  : [('Load fresh schools and classes', _loadSchoolsAfterLessonCorrection)],
              )
            : _freshSchoolsAfterPromotion
            ? _Notice(
                'Fresh school and learner selection required',
                'The private promotion review was cleared. Load current schools and select the source placement again.',
                actions: session.protectedReadsSuspended
                  ? const []
                  : [('Load fresh schools and learners', _loadSchoolsAfterPromotion)],
              )
            : school == null
            ? FutureBuilder(
                future: _memberships,
                builder: (_, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const _Busy();
                  }
                  if (snapshot.hasError) {
                    return _ErrorNotice(
                      snapshot.error,
                      retry: () => setState(_load),
                      signOut: session.signOut,
                    );
                  }
                  final schools = snapshot.data ?? [];
                  if (schools.isEmpty) {
                    return _Notice(
                      'No schools assigned',
                      _inviteAccepted
                          ? 'Invitation accepted. If your school is still missing, ask its administrator.'
                          : 'Ask your school administrator to confirm your account and membership.',
                      actions: [('Use school invitation', _openInvitation)],
                    );
                  }
                  return _List(
                    count: schools.length + 2,
                    item: (_, i) {
                      if (i == 0) {
                        return _Heading(
                          'Your schools',
                          _inviteAccepted
                              ? 'Invitation accepted. Roles are assigned by your administrator.'
                              : 'Choose a school your account can access.',
                        );
                      }
                      if (i == 1) {
                        return Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: OutlinedButton.icon(
                            onPressed: _openInvitation,
                            icon: const Icon(Icons.login_outlined),
                            label: const Text('Use school invitation'),
                          ),
                        );
                      }
                      final candidate = schools[i - 2];
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.apartment_outlined),
                          title: Text(candidate.displayName),
                          subtitle: Text(
                            candidate.canReadStudents ||
                                    candidate.canReadAcademics ||
                                    candidate.canReadAdmissions
                                ? 'Open available school tools'
                                : 'Open your personal school tools',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => setState(() => _school = candidate),
                        ),
                      );
                    },
                  );
                },
              )
            : switch (_area) {
                _WorkspaceArea.schoolSetupReview => _SchoolSetupReviewView(
                  key:_setupReview,school:school,runtime:widget.runtime,open:(destination,year){
                    if(!mounted||!identical(_school,school)||_area!=_WorkspaceArea.schoolSetupReview||
                        session.phase!=SessionPhase.signedIn||session.protectedReadsSuspended||
                        !widget.runtime.directory.canOpenSchoolSetupDestination(school,destination)) {
                       return;
                     }
                    setState((){
                      _year=destination==SchoolSetupDestination.academics?year:null;
                      _course=null;_academicCatalogueArea=null;
                      if(destination==SchoolSetupDestination.fees){_feePlan=null;}
                      _area=switch(destination){
                        SchoolSetupDestination.academics=>_WorkspaceArea.academics,
                        SchoolSetupDestination.branding=>_WorkspaceArea.reviewedSchoolAccent,
                        SchoolSetupDestination.homepage=>_WorkspaceArea.privateHomepagePreview,
                        SchoolSetupDestination.campus=>_WorkspaceArea.campusCatalogue,
                        SchoolSetupDestination.campusCreate=>_WorkspaceArea.campusCatalogueCreation,
                        SchoolSetupDestination.modules=>_WorkspaceArea.schoolModuleOverview,
                        SchoolSetupDestination.fees=>_WorkspaceArea.fees,
                        SchoolSetupDestination.grading=>_WorkspaceArea.staffGradeScales,
                        SchoolSetupDestination.institutionProfile=>_WorkspaceArea.reviewedInstitutionProfile,
                        SchoolSetupDestination.academicPrograms=>_WorkspaceArea.privateAcademicProgramsDraft,
                      };
                    });
                  }),
                _WorkspaceArea.students => _studentPage(school),
                _WorkspaceArea.academics => _academicPage(school),
                _WorkspaceArea.assigned => _assignedPage(school),
                _WorkspaceArea.children => _familyPage(school),
                _WorkspaceArea.admissions => _admissionsPage(school),
                _WorkspaceArea.staffAdmissionPipelines =>
                  _StaffAdmissionPipelinesView(
                    key: ValueKey(('staff-admission-pipelines', school.id)),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.fees => _feesPage(school),
                _WorkspaceArea.staffInvoiceIssue =>
                  _StaffInvoiceIssueView(
                    key: ValueKey(('staff-invoice-issue', school, widget.runtime)),
                    school: school,
                    runtime: widget.runtime,
                    onBack: () {
                      if (identical(_school,school) &&
                          _area == _WorkspaceArea.staffInvoiceIssue) {
                        setState(() => _area = null);
                      }
                    },
                  ),
                _WorkspaceArea.issuedInvoiceReference =>
                  _IssuedInvoiceReferenceView(
                    key: ValueKey(('issued-invoice-reference', school.id)),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.studentHomework => _studentHomeworkPage(school),
                _WorkspaceArea.personalExams => _personalExaminations(school),
                _WorkspaceArea.staffExamSchedule => _StaffExamScheduleView(
                  key: ValueKey(('staff-exam-schedule', school.id)),
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffRecordedMarks => _StaffRecordedMarksView(
                  key: ValueKey(('staff-recorded-marks', school.id)),
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffGradeScales => _StaffGradeScalesView(
                  key: ValueKey(('staff-grade-scales', school)),
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffReportTemplates =>
                  _StaffReportTemplatesView(
                    key: ValueKey(('staff-report-templates', school)),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.staffReportReview => _StaffReportReviewView(
                  key: _staffReportReview,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffReportAuthor => _ReviewedReportDraftAuthorView(
                  key: ValueKey(('staff-report-author', school, widget.runtime, session.generation, session.protectedReadEpoch)),
                  school: school,
                  runtime: widget.runtime,
                  close: () {
                    if (mounted && identical(_school, school) && _area == _WorkspaceArea.staffReportAuthor) {
                      setState(() => _area = null);
                    }
                  },
                ),
                _WorkspaceArea.reportCards => _reportCardsPage(
                  school,
                  guardian: false,
                ),
                _WorkspaceArea.linkedReportCards => _reportCardsPage(
                  school,
                  guardian: true,
                ),
                _WorkspaceArea.schoolAudit => _StaffAuditTimeline(
                  key: ValueKey((
                    school,
                    widget.runtime,
                    session.generation,
                    session.protectedReadEpoch,
                  )),
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.calendar => _SchoolCalendarView(
                  key: _schoolCalendar,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.myAttendance => _attendanceRecords(
                  school,
                  guardian: false,
                ),
                _WorkspaceArea.linkedAttendance => _attendanceRecords(
                  school,
                  guardian: true,
                ),
                _WorkspaceArea.library => _libraryPage(school),
                _WorkspaceArea.staffCirculation => _StaffCirculationView(
                  key: _staffCirculation,
                  school: school,
                  runtime: widget.runtime,
                  returnFences: _libraryReturnFences,
                ),
                _WorkspaceArea.learning => _learningPage(school),
                _WorkspaceArea.transport => _transportPage(school),
                _WorkspaceArea.exactAssignedCampus =>
                  _ExactAssignedCampusView(
                    key: ValueKey(('my-assigned-campus', school.id)),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.exactCampusGrantReceipt =>
                  _ExactCampusGrantReceiptView(
                    key: ValueKey(('campus-grant-receipt', school.id)),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.reviewedTransportIssue =>
                  _ReviewedTransportIssueView(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.exactTransportIssueReceipt =>
                  _ExactTransportIssueReceiptView(
                    key: ValueKey(('transport-issue-receipt', school.id)),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.campusCatalogueCreation =>
                  _CampusCatalogueCreationGate(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                    close: back,
                  ),
                _WorkspaceArea.campusCatalogue => _CampusCatalogueView(
                  key: _campusCatalogue,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.transportRouteDraftCreation => _TransportRouteDraftCreationGate(
                  key: ObjectKey(school), school: school, runtime: widget.runtime, close: back,
                ),
                _WorkspaceArea.managerTransportArchive =>
                  _ManagerTransportArchiveView(
                    key: _managerTransportArchive,
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.assignedTransportRoutes =>
                  _AssignedTransportRoutesView(
                    key: _assignedTransportRoutes,
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.assignedTripClosure => _AssignedTripClosureView(
                  key: _assignedTripClosure,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.notices => _noticesPage(school),
                _WorkspaceArea.schoolNoticeDraft =>
                  _StaffSchoolNoticeDraftView(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.privateHomepagePreview =>
                  _PrivateHomepagePreviewView(
                    key: ValueKey(('private-homepage-preview', school, widget.runtime)),
                    school: school,
                    runtime: widget.runtime,
                    onBack: () {
                      if (identical(_school, school) &&
                          _area == _WorkspaceArea.privateHomepagePreview) {
                        setState(() => _area = null);
                      }
                    },
                  ),
                _WorkspaceArea.privateAcademicProgramsDraft =>
                  _PrivateAcademicProgramsDraftView(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.privateAcademicProgramsPublication =>
                  _PrivateProgramsPublisherView(key: ObjectKey(school), school: school, runtime: widget.runtime),
                _WorkspaceArea.managedTimetable =>
                  _ManagedTimetableView(
                    key: ValueKey(('managed-timetable', school, widget.runtime)),
                    school: school,
                    runtime: widget.runtime,
                    onBack: () {
                      if (identical(_school, school) &&
                          _area == _WorkspaceArea.managedTimetable) {
                        setState(() => _area = null);
                      }
                    },
                  ),
                _WorkspaceArea.schoolModuleOverview =>
                  _SchoolModuleOverviewView(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.reviewedInstitutionProfile => _ReviewedInstitutionProfileView(
                  key:_institutionProfile,school:school,runtime:widget.runtime,onBack:(){
                    if(identical(_school,school)&&_area==_WorkspaceArea.reviewedInstitutionProfile){
                      _institutionProfile.currentState?._retire();
                      setState(()=>_area=null);
                    }
                  }),
                _WorkspaceArea.reviewedSchoolAccent =>
                  _ReviewedSchoolAccentView(
                    key: ValueKey(('reviewed-school-accent', school, widget.runtime)),
                    school: school,
                    runtime: widget.runtime,
                    onBack: () {
                      if (identical(_school, school) &&
                          _area == _WorkspaceArea.reviewedSchoolAccent) {
                        setState(() => _area = null);
                      }
                    },
                  ),
                _WorkspaceArea.schoolRoleDefinitions =>
                  _SchoolRoleDefinitionsView(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.schoolRoleCapabilities =>
                  _SchoolRoleCapabilitiesView(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.workspaceQuickLinkConfiguration =>
                  _WorkspaceQuickLinkConfigurationView(
                    key: ObjectKey(school),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.hostel => _hostelPage(school),
                _WorkspaceArea.certificates => _certificatesPage(school),
                _WorkspaceArea.curriculumObjectives =>
                  _CurriculumObjectivesView(
                    key: _curriculumObjectives,
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.staffFollowups => _OwnStaffFollowupsView(
                  key: _staffFollowups,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffTime => _OwnStaffTimeScreen(
                  key: _staffTime,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.operationalChecklists =>
                  _OperationalChecklistsView(
                    key: _operationalChecklists,
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.academicRollover => _AcademicRolloverView(
                  key: _academicRollover,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.teacherCover => _OwnTeacherCoverView(
                  key: _teacherCover,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.canteen => _CanteenWorkspaceEntry(
                  key: _canteen,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.studentRecognition => _StudentRecognitionView(
                  key: _studentRecognition,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffSportRelease =>
                  _StaffSportAchievementReleaseView(
                    key: _staffSportRelease,
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.helpdesk => _MemberHelpdeskView(
                  key: _helpdesk,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffHelpdeskFollowthrough =>
                  _StaffHelpdeskFollowthroughView(
                    key: _staffHelpdeskFollowthrough,
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.staffHelpdeskClaims => _StaffHelpdeskClaimView(
                  key: _staffHelpdeskClaims,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffHelpdeskCategories =>
                  _StaffHelpdeskCategoriesView(
                    key: ValueKey(('staff-helpdesk-categories', school.id)),
                    school: school,
                    runtime: widget.runtime,
                  ),
                _WorkspaceArea.staffEventCapacity => _StaffEventCapacityView(
                  key: ValueKey(school.id),
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffSurveyResults => _StaffSurveyResultsView(
                  key: ValueKey(('staff-survey-results', school.id)),
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffSurveyDrafts => _StaffSurveyDraftEditorView(
                  key: ValueKey(('staff-survey-drafts', school.id)),
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffSurveyPublication => _ReviewedStaffSurveyPublicationView(
                  key: ValueKey(('staff-survey-publication', school, widget.runtime, session.generation, session.protectedReadEpoch)),
                  school: school,
                  runtime: widget.runtime,
                  close: () => setState(() => _area = null),
                ),
                _WorkspaceArea.staffSurveys => _StaffSurveysView(
                  key: _staffSurveys,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffLeave => _StaffLeaveView(
                  key: _staffLeave,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffLeaveLabels => _StaffLeaveCategoryLabelsView(
                  key: _staffLeaveLabels,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.staffLeaveReview => _StaffLeaveReviewView(
                  key: _staffLeaveReview,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.activeHostelInventory => _ActiveHostelInventoryView(
                  key: _activeHostelInventory,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.hostelAttendance => _StaffHostelAttendanceView(
                  key: _hostelAttendance,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.facilities => _SchoolFacilitiesView(
                  key: _facilities,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.assets => _SchoolAssetsView(
                  key: _assets,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.stockAlerts => _SchoolStockAlertsView(
                  key: _stockAlerts,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.stock => _SchoolStockView(
                  key: _stock,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.operations => _SchoolOperationsView(
                  key: _operations,
                  school: school,
                  runtime: widget.runtime,
                ),
                _WorkspaceArea.conferences => _GuardianConferenceView(
                  key: _conferences,
                  school: school,
                  runtime: widget.runtime,
                ),
                null => _SchoolTools(
                  school: school,
                  pinnedWorkspaceTools:
                      (school.canReadPinnedStaffExamSchedule ||
                          (school.canReadAcademics &&
                              school.permissions.contains(
                                'workspace_quick_links.read',
                              ))) &&
                          !session.protectedReadsSuspended
                      ? _PinnedStaffWorkspaceTools(
                          key: ValueKey((
                            school,
                            widget.runtime,
                            session.generation,
                            session.protectedReadEpoch,
                          )),
                          school: school,
                          runtime: widget.runtime,
                          open: (pin) {
                            if (identical(_school, school) &&
                                _area == null &&
                                !_showInvite &&
                                session.phase == SessionPhase.signedIn &&
                                !session.protectedReadsSuspended &&
                                (pin == StaffWorkspacePin.academicSetup
                                    ? school.canReadAcademics
                                    : school.canReadStaffExamSchedule)) {
                              setState(
                                () => _area = switch (pin) {
                                  StaffWorkspacePin.academicSetup =>
                                    _WorkspaceArea.academics,
                                  StaffWorkspacePin.examSchedule =>
                                    _WorkspaceArea.staffExamSchedule,
                                },
                              );
                            }
                          },
                        )
                      : null,
                  schoolSetupReview: () {
                    if(identical(_school,school)&&_area==null&&school.canOpenSchoolSetupReview&&
                        session.phase==SessionPhase.signedIn&&!session.protectedReadsSuspended){
                      setState(()=>_area=_WorkspaceArea.schoolSetupReview);
                    }
                  },
                  students: () =>
                      setState(() => _area = _WorkspaceArea.students),
                  academics: () =>
                      setState(() => _area = _WorkspaceArea.academics),
                  assigned: () =>
                      setState(() => _area = _WorkspaceArea.assigned),
                  children: () =>
                      setState(() => _area = _WorkspaceArea.children),
                  admissions: () =>
                      setState(() => _area = _WorkspaceArea.admissions),
                  staffAdmissionPipelines: () => setState(
                    () => _area = _WorkspaceArea.staffAdmissionPipelines,
                  ),
                  fees: () => setState(() => _area = _WorkspaceArea.fees),
                  issuedInvoiceReference: () => setState(
                    () => _area = _WorkspaceArea.issuedInvoiceReference,
                  ),
                  staffInvoiceIssue: () {
                    if (identical(_school,school) && _area == null &&
                        !_showInvite && school.canReviewStaffInvoiceIssue &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.staffInvoiceIssue);
                    }
                  },
                  studentHomework: () => setState(() {
                    _learnerDayTimetable = null;
                    _studentHomeworkReturnPage = null;
                    _area = _WorkspaceArea.studentHomework;
                  }),
                  examinations: () =>
                      setState(() => _area = _WorkspaceArea.personalExams),
                  staffExamSchedule: () =>
                      setState(() => _area = _WorkspaceArea.staffExamSchedule),
                  staffRecordedMarks: () =>
                      setState(() => _area = _WorkspaceArea.staffRecordedMarks),
                  staffGradeScales: () =>
                      setState(() => _area = _WorkspaceArea.staffGradeScales),
                  staffReportTemplates: () => setState(
                    () => _area = _WorkspaceArea.staffReportTemplates,
                  ),
                  staffReportReview: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canReadStaffReportReview &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.staffReportReview);
                    }
                  },
                  staffReportAuthor: () {
                    if (mounted && identical(_school, school) && _area == null &&
                        !_showInvite && widget.runtime.directory.canAuthorReportDraft(school)) {
                      setState(() => _area = _WorkspaceArea.staffReportAuthor);
                    }
                  },
                  reportCards: () =>
                      setState(() => _area = _WorkspaceArea.reportCards),
                  linkedReportCards: () =>
                      setState(() => _area = _WorkspaceArea.linkedReportCards),
                  myAttendance: () =>
                      setState(() => _area = _WorkspaceArea.myAttendance),
                  linkedAttendance: () =>
                      setState(() => _area = _WorkspaceArea.linkedAttendance),
                  libraryNavigation: widget.runtime.libraryNavigation,
                  library: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.library);
                    }
                  },
                  staffCirculation: () =>
                      setState(() => _area = _WorkspaceArea.staffCirculation),
                  staffEventCapacity: () =>
                      setState(() => _area = _WorkspaceArea.staffEventCapacity),
                  staffSurveyResults: () =>
                      setState(() => _area = _WorkspaceArea.staffSurveyResults),
                  staffSurveyDrafts: () =>
                      setState(() => _area = _WorkspaceArea.staffSurveyDrafts),
                  staffSurveyPublication: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        !session.protectedReadsSuspended &&
                        widget.runtime.directory.canReviewStaffSurveyPublication(school)) {
                      setState(() => _area = _WorkspaceArea.staffSurveyPublication);
                    }
                  },
                  staffSurveys: () =>
                      setState(() => _area = _WorkspaceArea.staffSurveys),
                  staffTime: () =>
                      setState(() => _area = _WorkspaceArea.staffTime),
                  staffFollowups: () =>
                      setState(() => _area = _WorkspaceArea.staffFollowups),
                  operationalChecklists: () => setState(
                    () => _area = _WorkspaceArea.operationalChecklists,
                  ),
                  staffLeave: () =>
                      setState(() => _area = _WorkspaceArea.staffLeave),
                  staffLeaveLabels: () =>
                      setState(() => _area = _WorkspaceArea.staffLeaveLabels),
                  staffLeaveReview: () =>
                      setState(() => _area = _WorkspaceArea.staffLeaveReview),
                  activeHostelInventory: () =>
                      setState(() => _area = _WorkspaceArea.activeHostelInventory),
                  hostelAttendance: () =>
                      setState(() => _area = _WorkspaceArea.hostelAttendance),
                  facilities: () =>
                      setState(() => _area = _WorkspaceArea.facilities),
                  assets: () => setState(() => _area = _WorkspaceArea.assets),
                  stockAlerts: () =>
                      setState(() => _area = _WorkspaceArea.stockAlerts),
                  stock: () => setState(() => _area = _WorkspaceArea.stock),
                  helpdesk: () =>
                      setState(() => _area = _WorkspaceArea.helpdesk),
                  staffHelpdeskFollowthrough: () => setState(
                    () => _area = _WorkspaceArea.staffHelpdeskFollowthrough,
                  ),
                  staffHelpdeskClaims: () => setState(
                    () => _area = _WorkspaceArea.staffHelpdeskClaims,
                  ),
                  staffHelpdeskCategories: () => setState(
                    () => _area = _WorkspaceArea.staffHelpdeskCategories,
                  ),
                  certificates: () =>
                      setState(() => _area = _WorkspaceArea.certificates),
                  curriculumObjectives: () => setState(
                    () => _area = _WorkspaceArea.curriculumObjectives,
                  ),
                  canteen: () => setState(() => _area = _WorkspaceArea.canteen),
                  academicRollover: () =>
                      setState(() => _area = _WorkspaceArea.academicRollover),
                  teacherCover: () =>
                      setState(() => _area = _WorkspaceArea.teacherCover),
                  studentRecognition: () =>
                      setState(() => _area = _WorkspaceArea.studentRecognition),
                  staffSportRelease: () =>
                      setState(() => _area = _WorkspaceArea.staffSportRelease),
                  operations: () =>
                      setState(() => _area = _WorkspaceArea.operations),
                  conferences: () =>
                      setState(() => _area = _WorkspaceArea.conferences),
                  hostel: () => setState(() => _area = _WorkspaceArea.hostel),
                  notices: () => setState(() => _area = _WorkspaceArea.notices),
                  schoolNoticeDraft: () => setState(() => _area = _WorkspaceArea.schoolNoticeDraft),
                  privateHomepagePreview: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canPreviewPrivateHomepage &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.privateHomepagePreview);
                    }
                  },
                  privateAcademicProgramsDraft: () => setState(
                    () => _area = _WorkspaceArea.privateAcademicProgramsDraft,
                  ),
                  privateAcademicProgramsPublication: () => setState(
                    () => _area = _WorkspaceArea.privateAcademicProgramsPublication,
                  ),
                  managedTimetable: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canReadManagedTimetable &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.managedTimetable);
                    }
                  },
                  schoolModuleOverview: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canReadSchoolModuleOverview &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(
                        () => _area = _WorkspaceArea.schoolModuleOverview,
                      );
                    }
                  },
                  reviewedInstitutionProfile: () {
                    if(identical(_school,school)&&_area==null&&!_showInvite&&
                        school.permissions.contains('schools.profile.configure')&&
                        session.phase==SessionPhase.signedIn&&!session.protectedReadsSuspended){
                      setState(()=>_area=_WorkspaceArea.reviewedInstitutionProfile);
                    }
                  },
                  reviewedSchoolAccent: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.permissions.contains('schools.brand.configure') &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.reviewedSchoolAccent);
                    }
                  },
                  schoolRoleDefinitions: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canReadSchoolRoleCapabilities &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(
                        () => _area = _WorkspaceArea.schoolRoleDefinitions,
                      );
                    }
                  },
                  schoolRoleCapabilities: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canReadSchoolRoleCapabilities &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(
                        () => _area = _WorkspaceArea.schoolRoleCapabilities,
                      );
                    }
                  },
                  workspaceQuickLinkConfiguration: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canReadWorkspaceQuickLinkConfiguration &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(
                        () => _area = _WorkspaceArea.workspaceQuickLinkConfiguration,
                      );
                    }
                  },
                  transport: () =>
                      setState(() => _area = _WorkspaceArea.transport),
                  transportRouteDraftCreation: () {
                    if (identical(_school,school)&&_area==null&&!_showInvite&&
                        school.canCreateTransportRouteDraft&&session.phase==SessionPhase.signedIn&&!session.protectedReadsSuspended) {
                      setState(()=>_area=_WorkspaceArea.transportRouteDraftCreation);
                    }
                  },
                  managerTransportArchive: () => setState(
                    () => _area = _WorkspaceArea.managerTransportArchive,
                  ),
                  assignedTransportRoutes: () => setState(
                    () => _area = _WorkspaceArea.assignedTransportRoutes,
                  ),
                  assignedTripClosure: () =>
                      setState(() => _area = _WorkspaceArea.assignedTripClosure),
                  exactAssignedCampus: () =>
                      setState(() => _area = _WorkspaceArea.exactAssignedCampus),
                  exactCampusGrantReceipt: () => setState(
                    () => _area = _WorkspaceArea.exactCampusGrantReceipt,
                  ),
                  reviewedTransportIssue: () => setState(
                    () => _area = _WorkspaceArea.reviewedTransportIssue,
                  ),
                  exactTransportIssueReceipt: () => setState(
                    () => _area = _WorkspaceArea.exactTransportIssueReceipt,
                  ),
                  campusCatalogue: () =>
                      setState(() => _area = _WorkspaceArea.campusCatalogue),
                  campusCatalogueCreation: () {
                    if (identical(_school, school) && _area == null &&
                        !_showInvite && school.canCreateCampusCatalogue &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.campusCatalogueCreation);
                    }
                  },
                  learning: () =>
                      setState(() => _area = _WorkspaceArea.learning),
                  schoolAudit: () {
                    if (identical(_school, school) &&
                        _area == null &&
                        !_showInvite &&
                        school.canReadSchoolAudit &&
                        session.phase == SessionPhase.signedIn &&
                        !session.protectedReadsSuspended) {
                      setState(() => _area = _WorkspaceArea.schoolAudit);
                    }
                  },
                  calendar: () =>
                      setState(() => _area = _WorkspaceArea.calendar),
                ),
              },
      );
    }

    final appearance = widget.runtime.schoolAppearance;
    return PopScope(
      canPop: !isNested,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isNested) back();
      },
      child: school == null || _showInvite || appearance == null
          ? frame()
          : _WorkspaceSchoolAppearance(
              key: ValueKey((
                school.id,
                session.generation,
                session.protectedReadEpoch,
              )),
              school: school,
              runtime: widget.runtime,
              readAppearance: appearance,
              child: frame(),
            ),
    );
  }

  Widget _certificatesPage(SchoolMembership school) {
    final audience = _certificateAudience;
    final child = _certificateChild;
    final selected = _certificateRecord;
    final runtime = widget.runtime;
    if (audience == null) {
      return _CertificateEntryView(
        school: school,
        runtime: runtime,
        open: (access, {required guardian}) => setState(
          () => _certificateAudience = (access: access, guardian: guardian),
        ),
      );
    }
    if (audience.guardian && child == null) {
      return _CertificateChildrenView(
        school: school,
        runtime: runtime,
        access: audience.access,
        select: (child) => setState(() => _certificateChild = child),
      );
    }
    if (selected != null) {
      return _MemberCertificateDetailView(
        school: school,
        runtime: runtime,
        access: audience.access,
        child: child,
        selected: selected,
        backToList: () => setState(() => _certificateRecord = null),
      );
    }
    return _MemberCertificatesView(
      school: school,
      runtime: runtime,
      access: audience.access,
      child: child,
      returnPage: _certificateReturn,
      select: (record, position) => setState(() {
        _certificateRecord = record;
        _certificateReturn = position;
      }),
    );
  }

  Widget _hostelPage(SchoolMembership school) {
    final audience = _hostelAudience;
    final child = _hostelChild;
    final runtime = widget.runtime;
    if (audience == null) {
      return _HostelEntryView(
        school: school,
        runtime: runtime,
        open: (access, {required guardian}) => setState(
          () => _hostelAudience = (access: access, guardian: guardian),
        ),
      );
    }
    if (audience.guardian && child == null) {
      return _HostelChildrenView(
        school: school,
        runtime: runtime,
        access: audience.access,
        select: (child) => setState(() => _hostelChild = child),
      );
    }
    return _MemberHostelAllocationView(
      school: school,
      runtime: runtime,
      access: audience.access,
      child: child,
    );
  }

  Widget _noticesPage(SchoolMembership school) {
    final audience = _noticeAudience;
    final child = _noticeChild;
    final runtime = widget.runtime;
    if (audience == null) {
      return _AnnouncementsEntryView(
        school: school,
        runtime: runtime,
        open: (access, {required guardian}) => setState(
          () => _noticeAudience = (access: access, guardian: guardian),
        ),
      );
    }
    if (audience.guardian && child == null) {
      return _AnnouncementChildrenView(
        school: school,
        runtime: runtime,
        access: audience.access,
        select: (child) => setState(() => _noticeChild = child),
      );
    }
    return _MemberAnnouncementsView(
      key: child == null ? null : _linkedNotices,
      school: school,
      runtime: runtime,
      access: audience.access,
      child: child,
    );
  }

  Widget _transportPage(SchoolMembership school) {
    final audience = _transportAudience;
    final child = _transportChild;
    final runtime = widget.runtime;
    if (audience == null) {
      return _TransportEntryView(
        school: school,
        runtime: runtime,
        open: (access, {required guardian, required history}) => setState(
          () => _transportAudience = (
            access: access,
            guardian: guardian,
            history: history,
          ),
        ),
      );
    }
    if (audience.guardian && child == null) {
      return _TransportChildrenView(
        school: school,
        runtime: runtime,
        access: audience.access,
        select: (child) => setState(() => _transportChild = child),
        history: audience.history,
      );
    }
    if (_showRecordedTripsFromStop && audience.guardian && child != null) {
      return _MemberTransportTripsView(
        school: school,
        runtime: runtime,
        access: audience.access,
        child: child,
        returnToAssignedStop: () =>
            setState(() => _showRecordedTripsFromStop = false),
      );
    }
    if (audience.history) {
      return _MemberTransportTripsView(
        key: _tripHistory,
        school: school,
        runtime: runtime,
        access: audience.access,
        child: child,
      );
    }
    return _TransportStopView(
      school: school,
      runtime: runtime,
      access: audience.access,
      child: child,
      openRecordedTripsToday: !audience.guardian || child == null
          ? null
          : () {
              if (!mounted ||
                  !identical(_transportAudience?.access, audience.access) ||
                  !identical(_transportChild, child)) {
                return;
              }
              setState(() => _showRecordedTripsFromStop = true);
            },
    );
  }

  Widget _learningPage(SchoolMembership school) {
    final audience = _learningAudience;
    final child = _learningChild;
    final course = _learningCourse;
    final runtime = widget.runtime;
    if (audience == null) {
      return _LearningEntryView(
        school: school,
        runtime: runtime,
        open: (access, {required guardian}) => setState(
          () => _learningAudience = (access: access, guardian: guardian),
        ),
      );
    }
    if (audience.guardian && child == null) {
      return _LearningChildrenView(
        school: school,
        runtime: runtime,
        access: audience.access,
        select: (child) => setState(() => _learningChild = child),
      );
    }
    if (course != null) {
      return _LearningCourseDetailView(
        key: _learningDetail,
        school: school,
        runtime: runtime,
        access: audience.access,
        child: child,
        course: course,
      );
    }
    return _LearningCoursesView(
      school: school,
      runtime: runtime,
      access: audience.access,
      child: child,
      select: (course) => setState(() => _learningCourse = course),
    );
  }

  Widget _libraryPage(SchoolMembership school) {
    final reservations = _libraryReservationsAccess;
    if (reservations != null) {
      return _MemberLibraryReservationsView(
        key: _libraryReservations,
        school: school,
        runtime: widget.runtime,
        access: reservations,
      );
    }
    final loans = _libraryLoans;
    final child = _libraryLoanChild;
    if (loans == null) {
      return _LibraryWorkspaceEntry(
        key: _memberLibrary,
        school: school,
        runtime: widget.runtime,
        returnFences: _libraryReturnFences,
        openReservations: (access) =>
            setState(() => _libraryReservationsAccess = access),
        openLoans: (access, {required guardian}) => setState(
          () => _libraryLoans = (access: access, guardian: guardian),
        ),
      );
    }
    if (loans.guardian && child == null) {
      return _LibraryLoanChildrenView(
        school: school,
        runtime: widget.runtime,
        access: loans.access,
        select: (child) => setState(() => _libraryLoanChild = child),
      );
    }
    return _MemberLibraryLoansView(
      school: school,
      runtime: widget.runtime,
      access: loans.access,
      child: child,
    );
  }

  Widget _attendanceRecords(SchoolMembership school, {required bool guardian}) {
    final child = _attendanceChild;
    if (guardian && child == null) {
      return _AttendanceChildrenView(
        key: ValueKey(('attendance-children', school.id)),
        school: school,
        runtime: widget.runtime,
        select: (child) => setState(() => _attendanceChild = child),
      );
    }
    return _FamilyAttendanceView(
      key: _familyAttendance,
      school: school,
      runtime: widget.runtime,
      child: child,
    );
  }

  Widget _reportCardsPage(SchoolMembership school, {required bool guardian}) {
    final child = _reportChild;
    final current = _reportCard;
    final availability = _reportAvailability;
    final position = _reportChildReturnPage;
    final session = widget.runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    bool currentChooserScope() =>
        mounted &&
        _area == _WorkspaceArea.linkedReportCards &&
        identical(_school, school) &&
        identical(_reportChild, child) &&
        identical(_reportCard, current) &&
        identical(_reportAvailability, availability) &&
        session.phase == SessionPhase.signedIn &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    void forgetChildPage() {
      if (position == null ||
          !currentChooserScope() ||
          position != _reportChildReturnPage) {
        return;
      }
      setState(() => _reportChildReturnPage = null);
    }

    if (guardian && child == null) {
      return _ReportCardChildrenView(
        key: ValueKey(('report-children', school.id)),
        school: school,
        runtime: widget.runtime,
        returnPage: position,
        forgetChildPage: forgetChildPage,
        select: (selected, page) {
          if (!currentChooserScope()) return;
          setState(() {
            _reportChild = selected;
            _reportChildReturnPage = page;
          });
        },
      );
    }
    if (availability != null) {
      return _ReportAvailabilityView(
        key: ObjectKey(availability),
        school: school,
        child: child,
        access: availability,
        runtime: widget.runtime,
        back: () => setState(() => _reportAvailability = null),
        openReport: (selected) {
          if (!currentChooserScope()) return;
          setState(() {
            _reportAvailability = null;
            _reportCard = selected;
            _reportCardOpenedFromList = false;
          });
        },
        forgetChildPage: forgetChildPage,
      );
    }
    if (current != null) {
      final offerReplacement =
          guardian && child != null && _reportCardOpenedFromList;
      return _ReleasedReportCardView(
        key: ObjectKey(current),
        school: school,
        runtime: widget.runtime,
        child: child,
        selection: current,
        backToList: () => setState(() {
          _reportCard = null;
          _reportCardOpenedFromList = false;
        }),
        offerReplacement: offerReplacement,
        openReplacement: (selected) {
          if (!offerReplacement || !currentChooserScope()) return;
          setState(() => _reportCard = selected);
        },
        forgetChildPage: forgetChildPage,
      );
    }
    return _ReleasedReportCardsView(
      key: ValueKey(('report-cards', school.id, child)),
      school: school,
      runtime: widget.runtime,
      child: child,
      returnPage: _reportReturnPage,
      forgetChildPage: forgetChildPage,
      select: (card, page) => setState(() {
        _reportReturnPage = releasedReportReturnPage(
          card.sourcePageCursor,
          page,
        );
        _reportCard = card;
        _reportCardOpenedFromList = guardian && child != null;
      }),
      checkAvailability: (proof, position) => setState(() {
        _reportReturnPage = position;
        _reportAvailability = proof;
      }),
    );
  }

  Widget _personalExaminations(
    SchoolMembership school, {
    FamilyAccess? asGuardian,
  }) {
    final exam = _guardianExam;
    final child = _guardianExamChild;
    if (exam != null && child != null) {
      return _GuardianExamResultView(
        key: ObjectKey(child),
        school: school,
        runtime: widget.runtime,
        exam: exam,
        child: child,
      );
    }
    if (exam != null) {
      return _GuardianExamChildrenView(
        key: ObjectKey(exam),
        school: school,
        runtime: widget.runtime,
        exam: exam,
        returnFromResult: _guardianExamChooserReturn,
        select: (child, position) => setState(() {
          _guardianExamChooserReturn = position;
          _guardianExamChild = child;
        }),
      );
    }
    final selection = _examResult;
    if (selection != null) {
      return _PersonalExamResultView(
        key: ObjectKey(selection),
        school: school,
        runtime: widget.runtime,
        selection: selection,
      );
    }
    return _PersonalExamsView(
      key: ValueKey(('my-exams', school.id)),
      school: school,
      runtime: widget.runtime,
      asGuardian: asGuardian,
      returnFromStudentResult: asGuardian == null && _guardianExamReturn == null
          ? _studentExamReturn
          : null,
      returnFromGuardianResult: _guardianExamReturn,
      openResult: (exam, position) => setState(() {
        _studentExamReturn = position;
        _examResult = exam;
      }),
      openGuardianResult: (exam, position) => setState(() {
        _guardianExamReturn = position;
        _guardianExamChooserReturn = null;
        _guardianExam = exam;
      }),
    );
  }

  Widget _studentHomeworkPage(SchoolMembership school) {
    final selected = _learnerDayTimetable;
    final runtime = widget.runtime;
    final session = runtime.session;
    bool current(int account, int epoch) =>
        mounted &&
        identical(_school, school) &&
        identical(widget.runtime, runtime) &&
        _area == _WorkspaceArea.studentHomework &&
        _studentWork == null &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == account &&
        session.protectedReadEpoch == epoch;

    if (selected != null) {
      if (!identical(school, selected.school) ||
          !current(selected.account, selected.epoch)) {
        return const _Notice(
          'Learner access could not be verified',
          'Go back and start a new check in My homework.',
        );
      }
      return LearnerDayTimetableView(
        key: ValueKey((school.id, selected.account, selected.epoch)),
        school: school,
        runtime: runtime,
      );
    }
    final work = _studentWork;
    if (work == null) {
      return _StudentHomeworkView(
        key: ValueKey(('my-student-homework', school.id)),
        school: school,
        runtime: widget.runtime,
        returnPage: _studentHomeworkReturnPage,
        openRegularPeriods: (account, epoch) {
          if (current(account, epoch)) {
            setState(
              () => _learnerDayTimetable = (
                school: school,
                account: account,
                epoch: epoch,
              ),
            );
          }
        },
        select: (selection, position) => setState(() {
          _studentHomeworkReturnPage = position;
          _studentWork = selection;
        }),
      );
    }
    return _StudentHomeworkSubmissionView(
      key: _submissionForm,
      school: school,
      runtime: widget.runtime,
      selection: work,
      returnToTasks: () {
        _submissionForm.currentState?._forget();
        setState(() => _studentWork = null);
      },
    );
  }

  Widget _familyPage(SchoolMembership school) {
    if (_reportChild != null) return _reportCardsPage(school, guardian: true);
    final exams = _familyExams;
    if (exams != null) return _personalExaminations(school, asGuardian: exams);
    final homework = _familyHomework;
    if (homework != null) {
      return _FamilyHomeworkView(
        key: ObjectKey(homework),
        school: school,
        runtime: widget.runtime,
        family: homework,
      );
    }
    final access = _familyFees;
    final invoice = _familyInvoice;
    if (access == null) {
      final session = widget.runtime.session;
      final account = session.generation;
      final epoch = session.protectedReadEpoch;
      bool currentChildrenView() =>
          mounted &&
          identical(_school, school) &&
          _area == _WorkspaceArea.children &&
          _familyFees == null &&
          _familyHomework == null &&
          _familyExams == null &&
          _reportChild == null &&
          session.phase == SessionPhase.signedIn &&
          session.generation == account &&
          session.protectedReadEpoch == epoch &&
          !session.protectedReadsSuspended;
      return _MyChildrenView(
        key: ValueKey(('children', school.id)),
        school: school,
        runtime: widget.runtime,
        chooseAnotherSchool: () {
          if (!currentChildrenView()) return;
          setState(() {
            _area = null;
            _school = null;
            _load();
          });
        },
        openFees: (family) {
          if (currentChildrenView()) setState(() => _familyFees = family);
        },
        openHomework: (family) {
          if (currentChildrenView()) setState(() => _familyHomework = family);
        },
        openExams: (family) {
          if (currentChildrenView()) setState(() => _familyExams = family);
        },
        openReports: (child) {
          if (currentChildrenView()) setState(() => _reportChild = child);
        },
      );
    }
    if (invoice == null) {
      return _FamilyInvoicesView(
        key: ObjectKey(access),
        school: school,
        runtime: widget.runtime,
        family: access,
        returnPage: _familyInvoiceReturnPage,
        select: (item, position) => setState(() {
          _familyInvoiceReturnPage = position;
          _familyInvoice = item;
        }),
      );
    }
    if (_showFamilyReceipts) {
      return _FamilyRecordedFeesView(
        key: ObjectKey(invoice),
        school: school,
        runtime: widget.runtime,
        family: access,
        invoice: invoice,
        returnToInvoice: () => setState(() => _showFamilyReceipts = false),
      );
    }
    return KeyedSubtree(
      key: ObjectKey(invoice),
      child: _FamilyInvoiceDetailView(
        key: _familyInvoiceDetail,
        school: school,
        runtime: widget.runtime,
        family: access,
        invoice: invoice,
        openReceipts: () => setState(() => _showFamilyReceipts = true),
      ),
    );
  }

  Widget _studentPage(SchoolMembership school) {
    final correction = _studentNameCorrection;
    final runtime = widget.runtime;
    final session = runtime.session;
    if (correction != null && identical(correction.school, school) && identical(correction.runtime, runtime) &&
        correction.generation == session.generation && correction.epoch == session.protectedReadEpoch &&
        school.canCorrectStudentName) {
      return _StudentNameCorrectionView(
        key: ValueKey(('student-name-correction', correction)),
        school: school, row: correction.row, runtime: runtime,
        onBack: () {
          if (mounted && identical(_school, school) && _studentNameCorrection == correction) {
            setState(_clearStudentNameCorrection);
          }
        },
      );
    }
    final recognition = _recognitionStudent;
    if (recognition != null && school.canReadStaffRecognition) {
      return _StaffRecordedRecognitionView(
        key: _recordedRecognition,
        school: school,
        student: recognition,
        runtime: widget.runtime,
      );
    }
    final placement = _studentPlacement;
    if (placement != null) {
      final rollover = _placementRollover;
      final session = widget.runtime.session;
      final manual = _manualPlacement;
      if (manual != null && identical(manual.student, placement) &&
          widget.runtime.directory.canReviewManualPlacement(school, placement) &&
          session.generation == manual.actor &&
          session.protectedReadEpoch == manual.epoch) {
        return _ReviewedManualPlacementView(
          key: ValueKey(('manual-placement', school, widget.runtime, placement,
            session.generation, session.protectedReadEpoch)),
          school: school,
          student: placement,
          runtime: widget.runtime,
          close: () {
            if (identical(_school, school) && identical(_studentPlacement, placement) &&
                _manualPlacement == manual) {
              setState(() => _manualPlacement = null);
            }
          },
        );
      }
      final draftPair = _staffDraftPairPlacement;
      if (draftPair != null && identical(draftPair.student,placement) &&
          school.canSelectStaffDraftPair && session.phase == SessionPhase.signedIn &&
          !session.protectedReadsSuspended && session.generation == draftPair.actor &&
          session.protectedReadEpoch == draftPair.epoch) {
        return _StaffDraftPairView(
          key: ValueKey(('staff-draft-pair',school,widget.runtime,draftPair.placement)),
          school: school,
          runtime: widget.runtime,
          placement: draftPair.placement,
          onBack: () {
            if (identical(_school,school) && identical(_studentPlacement,placement)) {
              setState(() => _staffDraftPairPlacement = null);
            }
          },
        );
      }
      if (rollover != null &&
          school.canPreviewAcademicRollover &&
          !session.protectedReadsSuspended &&
          session.generation == rollover.actor &&
          session.protectedReadEpoch == rollover.epoch) {
        return _WorkspacePager<RolloverClass, Never>(
          key: ObjectKey(rollover.placement),
          load: (_, cancel) =>
              widget.runtime.directory.openLearnerRolloverSource(
                school,
                rollover.placement,
                cancel: cancel,
              ),
          signOut: session.signOut,
          errorTitle: 'The exact source placement could not be verified',
          content: (source, _, _, _) => _AcademicRolloverView(
            key: _knownRollover,
            school: school,
            runtime: widget.runtime,
            knownSource: source,
            knownPlacement: rollover.placement,
          ),
        );
      }
      final transition = _placementTransitionContext;
      if (transition != null && school.canReadPlacementTransitionContext) {
        return _PlacementTransitionContextView(
          key: ObjectKey(transition),
          school: school,
          student: placement,
          placement: transition,
          runtime: widget.runtime,
        );
      }
      final originalPromotion=_originalPromotion;
      if(originalPromotion!=null){
        if(!identical(originalPromotion.school,school)||!identical(originalPromotion.student,placement)||
            !identical(originalPromotion.source,_placementProvenance)||!identical(originalPromotion.runtime,runtime)||
            !session.isCurrentBearer(originalPromotion.lease)||
            !runtime.directory.canReviewOriginalPromotion(school,originalPromotion.source)){
          return _Notice('Private promotion review unavailable','Return for a fresh exact source selection.',
            actions:[('Leave promotion review',(){
              if(mounted&&_originalPromotion==originalPromotion){setState(_clearOriginalPromotionScope);}
            })]);
        }
        return _ReviewedManualPromotionView(
          key:ValueKey(('original-manual-promotion',originalPromotion)),
          school:school,student:placement,source:originalPromotion.source,runtime:runtime,lease:originalPromotion.lease,
          onBack:(){
            if(mounted&&_originalPromotion==originalPromotion){setState(_clearOriginalPromotionScope);}
          },
        );
      }
      final provenance = _placementProvenance;
      if (provenance != null && school.canReadPlacementProvenance) {
        return _PlacementProvenanceView(
          key: ObjectKey(provenance),
          school: school,
          student: placement,
          placement: provenance,
          runtime: widget.runtime,
          openOriginalPromotion:runtime.directory.canReviewOriginalPromotion(school,provenance)
            ?(lease)=>_openOriginalPromotion(school,placement,provenance,runtime,lease):null,
        );
      }
      if (_showStudentGraduation && school.canReadKnownStudentGraduation) {
        return _KnownStudentGraduationView(
          key: ObjectKey(placement),
          school: school,
          student: placement,
          runtime: widget.runtime,
        );
      }
      return _StudentPlacementsView(
        key: ObjectKey(placement),
        school: school,
        student: placement,
        runtime: widget.runtime,
        openManualPlacement: widget.runtime.directory.canReviewManualPlacement(school, placement)
            ? () {
                if (identical(_school, school) && identical(_studentPlacement, placement) &&
                    _manualPlacement == null && _staffDraftPairPlacement == null &&
                    _placementRollover == null && _placementTransitionContext == null &&
                    _placementProvenance == null && !_showStudentGraduation &&
                    widget.runtime.directory.canReviewManualPlacement(school, placement)) {
                  setState(() => _manualPlacement = (student: placement,
                    actor: session.generation, epoch: session.protectedReadEpoch));
                }
              }
            : null,
        openDraftPair: school.canSelectStaffDraftPair ? (record) {
          if (identical(_school,school) && identical(_studentPlacement,placement) &&
              _staffDraftPairPlacement == null && school.canSelectStaffDraftPair &&
              session.phase == SessionPhase.signedIn && !session.protectedReadsSuspended) {
            setState(() => _staffDraftPairPlacement = (placement: record,
              student: placement,actor: session.generation,epoch: session.protectedReadEpoch));
          }
        } : null,
        openTransitionContext: school.canReadPlacementTransitionContext
            ? (record) => setState(() => _placementTransitionContext = record)
            : null,
        openRollover: school.canPreviewAcademicRollover
            ? (record) => setState(() {
                _placementRollover = (
                  placement: record,
                  actor: session.generation,
                  epoch: session.protectedReadEpoch,
                );
              })
            : null,
        openProvenance: school.canReadPlacementProvenance
            ? (record) => setState(() => _placementProvenance = record)
            : null,
        openGraduation: school.canReadKnownStudentGraduation
            ? () => setState(() => _showStudentGraduation = true)
            : null,
      );
    }
    return _PagedStudents(
      key: ValueKey(('students', school.id, _studentDirectoryRevision)),
      title: school.displayName,
      subtitle: school.canCorrectStudentName ? 'Student directory · Selected record correction' : 'Student directory · Read only',
      empty: 'No students are listed.',
      unavailableTitle: 'Directory unavailable',
      signOut: widget.runtime.session.signOut,
      load: (after, cancel) => widget.runtime.directory.currentStudentDirectory(
        school,
        after: after,
        cancel: cancel,
      ),
      canOpenNameCorrection: school.canCorrectStudentName
          ? (row) => runtime.directory.canReviewStudentName(school, row)
          : null,
      openNameCorrection: school.canCorrectStudentName
          ? (row) => unawaited(_openStudentNameCorrection(school, row, runtime))
          : null,
      openPlacement: school.canReadPlacements
          ? (student) => setState(() => _studentPlacement = student)
          : null,
      openRecognition: school.canReadStaffRecognition
          ? (student) => setState(() => _recognitionStudent = student)
          : null,
      loadTransport: school.canReadStaffTransportAssignments
          ? (learner, cancel) => widget.runtime.directory
                .staffTransportAssignment(school, learner, cancel: cancel)
          : null,
    );
  }

  Widget _admissionsPage(SchoolMembership school) {
    final selected = _admission;
    if (selected == null) {
      return _AdmissionCasesView(
        key: ValueKey(('admission-cases', school.id)),
        school: school,
        runtime: widget.runtime,
        select: (item) => setState(() => _admission = item),
      );
    }
    return _AdmissionDetailView(
      key: ObjectKey(selected),
      school: school,
      runtime: widget.runtime,
      selection: selected,
    );
  }

  Widget _feesPage(SchoolMembership school) {
    final selected = _feePlan;
    if (selected == null) {
      return _FeePlansWithReceiptSummary(
        key: ValueKey(('fee-plans', school, widget.runtime)),
        school: school,
        runtime: widget.runtime,
        select: (item) => setState(() => _feePlan = item),
      );
    }
    return _FeePlanDetailView(
      key: ObjectKey(selected),
      school: school,
      runtime: widget.runtime,
      selection: selected,
    );
  }

  Widget _academicPage(SchoolMembership school) {
    if (_showManualYearCreation) {
      final runtime = widget.runtime;
      return _ReviewedManualYearCreationView(
        key: ValueKey(('manual-year-creation', school, runtime, runtime.session.generation, runtime.session.protectedReadEpoch)),
        school: school,
        runtime: runtime,
        close: () {
          if (mounted && identical(_school, school) && identical(widget.runtime, runtime) &&
              _area == _WorkspaceArea.academics && _showManualYearCreation) {
            setState(() {
              _showManualYearCreation = false;
              _year = null;
              // Reopen the year picker explicitly for a fresh list. No default
              // current year or hidden class/term/rollover selection.
              _area = null;
            });
          }
        },
      );
    }
    if (_showStaffTerminologySettings && school.canConfigureStaffTerminology) {
      return _StaffTerminologySettingsView(
        key: ObjectKey(school),
        school: school,
        runtime: widget.runtime,
      );
    }
    final year = _year;
    final course = _course;
    final runtime = widget.runtime;
    if (course != null && year != null) {
      if (_showCorrectionReview && school.canObserveManagedCorrections) {
        return _ManagedCorrectionObservationView(
          key: ValueKey(('managed-correction-observation', school, year, course, runtime)),
          school: school, year: year, course: course, runtime: runtime,
        );
      }
      if (_showReviewedClassStaff && school.canInspectReviewedClassStaff) {
        return ReviewedClassStaffView(
          key: ValueKey(('reviewed-class-staff', school, year, course)),
          school: school,
          year: year,
          course: course,
          runtime: runtime,
        );
      }
      if (_classClosureDraft case final access?) {
        return _StaffClassClosureDraftView(
          key: _classClosureForm,
          access: access,
          school: school,
          runtime: runtime,
          isFenced: (day) =>
              _closureFences.any((fence) => fence.matches(access, day)),
          onClose: (fence) {
            if (!mounted ||
                !identical(_classClosureDraft, access) ||
                !identical(_school, school) ||
                !identical(widget.runtime, runtime)) {
              return;
            }
            setState(() {
              if (fence != null) _closureFences.add(fence);
              _classClosureDraft = null;
            });
          },
        );
      }
      if (_classConferenceSchedule case final access?) {
        return _ManagedClassConferenceScheduleView(
          key: ObjectKey(access),
          access: access,
          school: school,
          runtime: runtime,
        );
      }
      final conferenceAccess = runtime.directory
          .managedConferenceScheduleAccess(school, year, course);
      final agenda = _classAgenda;
      if (agenda != null) {
        return _StaffClassAgendaView(
          key: _agendaKey,
          access: agenda,
          school: school,
          runtime: runtime,
        );
      }
      return switch (_classTool) {
        _ClassTool.roster => _PagedStudents(
          key: ValueKey(('roster', school.id, year.id, course.id)),
          title: course.label,
          subtitle: 'Section: ${course.section} · ${year.label} · Class roster',
          empty: 'No students are placed in this class.',
          unavailableTitle: 'Class roster unavailable',
          signOut: runtime.session.signOut,
          load: (after, cancel) => runtime.directory.classRoster(
            school,
            year,
            course,
            after: after,
            cancel: cancel,
          ),
        ),
        _ClassTool.recordedSummary => _RecordedClassAttendanceView(
          key: ValueKey(('recorded-attendance', school, year, course)),
          title: course.label, section: course.section,
          startsOn: year.startsOn, endsOn: year.endsOn, session: runtime.session,
          load: (from, to, cancel) => runtime.directory.recordedClassAttendance(
            school, year, course, from, to, cancel: cancel),
        ),
        _ClassTool.attendance => _ClassAttendanceView(
          key: ValueKey(('attendance', school.id, year.id, course.id)),
          title: course.label,
          section: course.section,
          startsOn: year.startsOn,
          endsOn: year.endsOn,
          session: runtime.session,
          load: (date, after, cancel) => runtime.directory.classAttendance(
            school,
            year,
            course,
            date,
            after: after,
            cancel: cancel,
          ),
        ),
        null => _AcademicTerminologyView(
          key: ValueKey((
            'academic-terms-tools',
            school.id,
            year.id,
            course.id,
          )),
          school: school,
          runtime: runtime,
          content: (labels) => _ClassTools(
            title: course.label,
            section: course.section,
            sectionLabel: labels.sectionSingular,
            rosterAvailable: school.canReadRosters,
            attendanceAvailable: school.canReadClassAttendance,
            recordedSummaryAvailable: school.canReadRecordedClassAttendance,
            open: _selectClassTool,
            openCorrectionReview: school.canObserveManagedCorrections
                ? _openCorrectionReview : null,
            correctionReviewSubtitle: 'Read only for this selected class and school date.',
            openReviewedClassStaff: school.canInspectReviewedClassStaff
                ? () => setState(() => _showReviewedClassStaff = true)
                : null,
            openClosureDraft: school.canDraftClassClosure
                ? () => setState(() {
                    _classClosureDraft = runtime.directory
                        .staffClassClosureAccess(school, year, course);
                  })
                : null,
            openConferenceSchedule: conferenceAccess == null
                ? null
                : () => setState(() {
                    _classConferenceSchedule = conferenceAccess;
                  }),
            agendaSubtitle: school.canReadStaffHomeworkAgenda
                ? 'Check published homework due dates and other authorized agenda sources.'
                : 'Browse published calendar entries and exams.',
            openAgenda: school.canReadStaffClassAgenda || school.canReadStaffHomeworkAgenda
                ? () => setState(() {
                    _classAgenda = runtime.directory.staffClassAgendaAccess(
                      school,
                      year,
                      course,
                    );
                  })
                : null,
          ),
        ),
      };
    }
    if (year != null) {
      if (_showManualClassCreation) {
        return _ReviewedManualClassCreationView(
          key: ObjectKey(year),
          school: school,
          year: year,
          runtime: runtime,
          close: () {
            if (mounted && identical(_school, school) && identical(_year, year) &&
                identical(widget.runtime, runtime) && _showManualClassCreation) {
              setState(() {
                _showManualClassCreation = false;
                // Discard the previously loaded class list. Select a year again
                // for a fresh explicit read; never refresh or create on close.
                _year = null;
              });
            }
          },
        );
      }
      final catalogueArea = _academicCatalogueArea;
      if (_showManualSubjectCreation && catalogueArea == _AcademicCatalogueArea.subjects) {
        return _ReviewedManualSubjectCreationView(
          key: ValueKey(('manual-subject-creation', school, year, runtime, runtime.session.generation, runtime.session.protectedReadEpoch)),
          school: school,
          year: year,
          runtime: runtime,
          close: () {
            if (mounted && identical(_school, school) && identical(_year, year) &&
                identical(widget.runtime, runtime) && _area == _WorkspaceArea.academics &&
                _showManualSubjectCreation && _academicCatalogueArea == _AcademicCatalogueArea.subjects) {
              setState(() {
                _showManualSubjectCreation = false;
                _academicCatalogueArea = null;
                // Reopen a year and then its read-only subjects explicitly.
                _year = null;
              });
            }
          },
        );
      }
      if (_showManualTermCreation && catalogueArea == _AcademicCatalogueArea.terms) {
        return _ReviewedManualTermCreationView(
          key: ValueKey(('manual-term-creation', school, year, runtime, runtime.session.generation, runtime.session.protectedReadEpoch)),
          school: school,
          year: year,
          runtime: runtime,
          close: () {
            if (mounted && identical(_school, school) && identical(_year, year) &&
                identical(widget.runtime, runtime) && _area == _WorkspaceArea.academics &&
                _showManualTermCreation && _academicCatalogueArea == _AcademicCatalogueArea.terms) {
              setState(() {
                _showManualTermCreation = false;
                _academicCatalogueArea = null;
                // Reopen a year and then its read-only terms explicitly.
                _year = null;
              });
            }
          },
        );
      }
      if (catalogueArea != null) {
        return _AcademicCatalogueView(
          key: ValueKey((catalogueArea, school, year)),
          school: school,
          year: year,
          runtime: runtime,
          area: catalogueArea,
          reviewManualSubject: catalogueArea == _AcademicCatalogueArea.subjects &&
                  runtime.directory.canReviewSubjectCreation(school, year)
              ? () {
                  if (mounted && identical(_school, school) && identical(_year, year) &&
                      identical(widget.runtime, runtime) && _area == _WorkspaceArea.academics &&
                      _academicCatalogueArea == _AcademicCatalogueArea.subjects &&
                      !_showManualSubjectCreation && runtime.directory.canReviewSubjectCreation(school, year)) {
                    setState(() => _showManualSubjectCreation = true);
                  }
                }
              : null,
          reviewManualTerm: catalogueArea == _AcademicCatalogueArea.terms &&
                  runtime.directory.canReviewTermCreation(school, year)
              ? () {
                  if (mounted && identical(_school, school) && identical(_year, year) &&
                      identical(widget.runtime, runtime) && _area == _WorkspaceArea.academics &&
                      _academicCatalogueArea == _AcademicCatalogueArea.terms &&
                      !_showManualTermCreation && runtime.directory.canReviewTermCreation(school, year)) {
                    setState(() => _showManualTermCreation = true);
                  }
                }
              : null,
        );
      }
      final groupYear = _subjectGroupYear;
      if (groupYear != null) {
        return _SubjectGroupsView(
          key: _subjectGroups,
          school: school,
          year: groupYear,
          runtime: runtime,
        );
      }
      final canOpenTools =
          school.canReadRosters ||
          school.canReadRecordedClassAttendance ||
          school.canReadStaffClassAgenda ||
          school.canReadStaffHomeworkAgenda ||
          school.canDraftClassClosure ||
          school.canReadManagedClassConferenceSchedule ||
          school.canInspectReviewedClassStaff;
      return _AcademicTerminologyView(
        key: ValueKey(('academic-terms-classes', school.id, year.id)),
        school: school,
        runtime: runtime,
        content: (labels) => _AcademicBrowse<AcademicClass>(
          key: ValueKey(('classes', school.id, year.id)),
          title: year.label,
          headerAction: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => setState(() {
                    _academicCatalogueArea = _AcademicCatalogueArea.terms;
                  }),
                  child: const Text('View academic terms'),
                ),
                OutlinedButton(
                  onPressed: () => setState(() {
                    _academicCatalogueArea = _AcademicCatalogueArea.subjects;
                  }),
                  child: const Text('View academic subjects'),
                ),
                if (runtime.directory.canReviewClassCreation(school,year))
                  OutlinedButton(
                    onPressed: () {
                      if (mounted && identical(_school, school) && identical(_year, year) &&
                          identical(widget.runtime, runtime) &&
                          runtime.directory.canReviewClassCreation(school,year)) {
                        setState(() => _showManualClassCreation = true);
                      }
                    },
                    child: const Text('Review creation of a new class and section'),
                  ),
                if (school.canCompareAcademicConfiguration)
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _academicCatalogueArea = _AcademicCatalogueArea.configurationComparison;
                    }),
                    child: const Text('Compare year configuration'),
                  ),
                if (school.canReadSubjectGroups)
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _subjectGroupYear = runtime.directory.subjectGroupYear(
                        school,
                        year,
                      );
                    }),
                    child: const Text('View subject groups'),
                  ),
              ],
            ),
          ),
          subtitle:
              '${labels.classPlural} and ${labels.sectionPlural.toLowerCase()}',
          empty:
              'No ${labels.classPlural.toLowerCase()} or '
              '${labels.sectionPlural.toLowerCase()} are listed for this academic year.',
          load: (cancel) =>
              runtime.directory.academicClasses(school, year, cancel: cancel),
          signOut: runtime.session.signOut,
          row: (_, course) => Card(
            child: ListTile(
              leading: const Icon(Icons.class_outlined),
              title: Text(course.label),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${labels.sectionSingular}: ${course.section}'),
                  Text(
                    canOpenTools
                        ? 'Open ${labels.classSingular.toLowerCase()} tools'
                        : 'Class roster access not assigned.',
                  ),
                ],
              ),
              trailing: canOpenTools ? const Icon(Icons.chevron_right) : null,
              onTap: canOpenTools
                  ? () => setState(() => _course = course)
                  : null,
            ),
          ),
        ),
      );
    }
    return _AcademicBrowse<AcademicYear>(
      key: ValueKey(('years', school.id)),
      title: 'Academic years',
      subtitle: school.displayName,
      headerAction: school.canConfigureStaffTerminology || runtime.directory.canReviewYearCreation(school)
          ? Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                if (school.canConfigureStaffTerminology)
                  OutlinedButton(
                    onPressed: () => setState(() => _showStaffTerminologySettings = true),
                    child: const Text('Configure staff academic labels'),
                  ),
                if (runtime.directory.canReviewYearCreation(school))
                  OutlinedButton(
                    onPressed: () {
                      if (mounted && identical(_school, school) && _year == null &&
                          identical(widget.runtime, runtime) && _area == _WorkspaceArea.academics &&
                          runtime.directory.canReviewYearCreation(school)) {
                        setState(() => _showManualYearCreation = true);
                      }
                    },
                    child: const Text('Review creation of a new academic year'),
                  ),
              ]),
            )
          : null,
      empty: 'No academic years are listed for this school.',
      load: (cancel) => runtime.directory.academicYears(school, cancel: cancel),
      signOut: runtime.session.signOut,
      row: (context, candidate) {
        final dates = MaterialLocalizations.of(context);
        return Card(
          child: ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(candidate.label),
            subtitle: Text(
              'From ${dates.formatMediumDate(candidate.startsOn)} to ${dates.formatMediumDate(candidate.endsOn)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _year = candidate),
          ),
        );
      },
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.onSignOut, this.onBack});
  final Widget child;
  final VoidCallback? onSignOut;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('School workspace'),
      leading: IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: onBack ?? () => context.go('/'),
      ),
      actions: [
        if (onSignOut != null)
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: onSignOut,
          ),
      ],
    ),
    body: SafeArea(child: child),
  );
}

class _List extends StatelessWidget {
  const _List({required this.count, required this.item});
  final int count;
  final IndexedWidgetBuilder item;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: count,
        itemBuilder: item,
      ),
    ),
  );
}

class _Busy extends StatelessWidget {
  const _Busy();
  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: CircularProgressIndicator(semanticsLabel: 'Working'),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.message, {this.announceTitle = false});
  final String title;
  final String message;
  final bool announceTitle;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          container: announceTitle,
          liveRegion: announceTitle ? true : null,
          child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        ),
        const SizedBox(height: 6),
        Text(message, style: Theme.of(context).textTheme.bodyLarge),
      ],
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice(
    this.title,
    this.message, {
    this.actions = const [],
    this.announceTitle = false,
  });
  final String title;
  final String message;
  final List<(String, VoidCallback)> actions;
  final bool announceTitle;
  @override
  Widget build(BuildContext context) => _List(
    count: 1,
    item: (_, _) => Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Heading(title, message, announceTitle: announceTitle),
            if (actions.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, handler) in actions)
                    FilledButton.tonal(onPressed: handler, child: Text(label)),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice(
    this.error, {
    required this.retry,
    required this.signOut,
    this.unavailableTitle = 'Directory unavailable',
  });
  final Object? error;
  final VoidCallback retry;
  final VoidCallback signOut;
  final String unavailableTitle;
  @override
  Widget build(BuildContext context) => switch (error) {
    DirectoryFailure(:final kind)
        when kind == DirectoryFailureKind.signInRequired =>
      _Notice(
        'Sign in again',
        'Your session is no longer accepted.',
        actions: [('Sign out', signOut)],
      ),
    DirectoryFailure(:final kind) when kind == DirectoryFailureKind.forbidden =>
      const _Notice(
        'Access no longer available',
        'Ask your school administrator to confirm your access.',
      ),
    _ => _Notice(
      unavailableTitle,
      'School information could not be loaded.',
      actions: [('Try again', retry)],
    ),
  };
}
