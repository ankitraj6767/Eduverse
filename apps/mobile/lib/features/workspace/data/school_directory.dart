import 'dart:async' show Completer, StreamSubscription, unawaited;
import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data' show Uint8List;

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';

import '../../schools/data/public_admission_forms.dart'
    show DioPublicAdmissionFormsRepository, PublicAdmissionForm, PublicFormKey;
import '../../schools/domain/school_brand.dart';
import '../auth/workspace_session.dart';
import 'admission_pipeline_directions.dart';
import 'admission_progress_consistency.dart';
import 'applicant_status_transport.dart';
import 'applicant_status_wire.dart';
import 'attendance_status.dart';
import 'bounded_utf8_body.dart';
import 'conference_wall_clock.dart';
import 'family_attendance_labels.dart';
import 'fee_currency.dart';
import 'guardian_report_audience.dart';
import 'homework_correction_draft.dart';
import 'homework_creation_proof.dart';
import 'issued_invoice_identity.dart';
import 'learner_day_timetable_wire.dart';
import 'lesson_read_context.dart';
import 'lesson_school_days.dart';
import 'library_recovery_hold.dart';
import 'own_course_exam_wire.dart';
import 'placement_history_identity.dart';
import 'recorded_fee_reconciliation.dart';
import 'released_certificate_identity.dart';
import 'released_exam_result_wire.dart';
import 'released_report_sections.dart';
import 'released_report_selection.dart';
import 'reviewed_subject_catalogue_proof.dart';
import 'reviewed_class_catalogue_proof.dart';
import 'reviewed_term_catalogue_proof.dart';
import 'manual_timetable_proof.dart';
import 'released_report_wire.dart';
import 'timetable_subject_identity.dart';
import 'workspace_quick_links_wire.dart';

export 'attendance_status.dart' show AttendanceStatus;
export 'homework_correction_draft.dart' show HomeworkSubmitFailureKind;
export 'lesson_school_days.dart' show AssignedLessonDays;
export 'own_course_exam_wire.dart' show OwnCourseExamSchedule;
export 'released_report_sections.dart' show ReleasedReportSectionKind;

part 'workspace_appearance.dart';
part 'reviewed_school_accent.dart';
part 'reviewed_institution_profile.dart';
part 'workspace_quick_links.dart';
part 'workspace_quick_link_configuration.dart';
part 'academic_rollover_preview.dart';
part 'selected_academic_rollover_preview.dart';
part 'reviewed_learner_rollover_apply.dart';
part 'recorded_promotion_observation.dart';
part 'academic_catalogue.dart';
part 'reviewed_class_staff.dart';
part 'academic_configuration_comparison.dart';
part 'reviewed_subject_catalogue_copy.dart';
part 'reviewed_class_catalogue_copy.dart';
part 'reviewed_manual_class_creation.dart';
part 'reviewed_manual_year_creation.dart';
part 'reviewed_manual_term_creation.dart';
part 'reviewed_manual_subject_creation.dart';
part 'reviewed_term_catalogue_plan.dart';
part 'curriculum_objectives.dart';
part 'reviewed_curriculum_withdrawal.dart';
part 'selected_curriculum_publication_summary.dart';
part 'subject_groups.dart';
part 'subject_group_order.dart';
part 'reviewed_subject_group_creation.dart';
part 'reviewed_subject_group_membership.dart';
part 'admissions_cases.dart';
part 'admission_enrollment.dart';
part 'reviewed_admission_guardian_invitation.dart';
part 'reviewed_admission_enrollment.dart';
part 'admission_bonafide_review.dart';
part 'staff_admission_pipelines.dart';
part 'reviewed_admission_pipeline_copy.dart';
part 'recorded_admission_stage_summary.dart';
part 'applicant_status.dart';
part 'applicant_submission.dart';
part 'applicant_cancellation.dart';
part 'assigned_classes.dart';
part 'staff_assigned_learning.dart';
part 'staff_assigned_quiz_author.dart';
part 'reviewed_assigned_course_draft_edit.dart';
part 'reviewed_assigned_course_publication.dart';
part 'reviewed_assigned_course_archive.dart';
part 'reviewed_assigned_course_creation.dart';
part 'reviewed_assigned_course_append.dart';
part 'reviewed_assigned_lesson_correction.dart';
part 'assigned_timetable.dart';
part 'managed_timetable.dart';
part 'managed_timetable_placement_preview.dart';
part 'reviewed_timetable_term_copy.dart';
part 'reviewed_manual_period.dart';
part 'own_teacher_day_timetable.dart';
part 'staff_cover_assignment.dart';
part 'learner_day_timetable.dart';
part 'assigned_lesson_plan.dart';
part 'reviewed_assigned_lesson_draft.dart';
part 'staff_class_agenda.dart';
part 'recorded_class_attendance.dart';
part 'staff_class_activity.dart';
part 'staff_class_activity_history.dart';
part 'staff_class_closure_draft.dart';
part 'staff_terminology.dart';
part 'staff_terminology_settings.dart';
part 'attendance_batch.dart';
part 'reviewed_attendance.dart';
part 'attendance_corrections.dart';
part 'attendance_correction_review.dart';
part 'class_attendance.dart';
part 'family_attendance.dart';
part 'family_homework.dart';
part 'family_invoices.dart';
part 'family_recorded_fees.dart';
part 'event_registration.dart';
part 'staff_event_capacity.dart';
part 'facility_maintenance.dart';
part 'staff_facility_triage.dart';
part 'hostel_attendance.dart';
part 'reviewed_hostel_mark.dart';
part 'active_hostel_inventory.dart';
part 'fee_plans.dart';
part 'reviewed_fee_draft_creation.dart';
part 'staff_invoice_issue.dart';
part 'staff_draft_invoice_pair.dart';
part 'recorded_fee_receipt_summary.dart';
part 'issued_invoice_reference.dart';
part 'admission_invoice_ownership.dart';
part 'issued_invoice_recorded_evidence.dart';
part 'staff_recorded_fee_intent.dart';
part 'reviewed_staff_receipt_reversal.dart';
part 'guardian_conferences.dart';
part 'managed_class_conference_schedule.dart';
part 'own_assigned_conference_schedule.dart';
part 'guardian_exam_results.dart';
part 'linked_children.dart';
part 'member_announcements.dart';
part 'staff_class_announcements.dart';
part 'reviewed_class_notice_creation.dart';
part 'staff_school_notice_draft.dart';
part 'reviewed_school_notice_creation.dart';
part 'private_academic_programs_draft.dart';
part 'private_homepage_preview.dart';
part 'school_module_overview.dart';
part 'school_setup_review.dart';
part 'school_role_capabilities.dart';
part 'reviewed_member_invitation.dart';
part 'school_role_definitions.dart';
part 'member_canteen.dart';
part 'staff_canteen.dart';
part 'reviewed_canteen_draft_creation.dart';
part 'staff_canteen_archive.dart';
part 'staff_canteen_publish.dart';
part 'staff_canteen_abandon.dart';
part 'member_certificates.dart';
part 'member_helpdesk.dart';
part 'staff_helpdesk_categories.dart';
part 'reviewed_helpdesk_category.dart';
part 'staff_helpdesk_claim.dart';
part 'staff_helpdesk_followthrough.dart';
part 'staff_helpdesk_claim_notes.dart';
part 'member_helpdesk_notes.dart';
part 'member_hostel.dart';
part 'staff_hostel_transfer.dart';
part 'member_learning.dart';
part 'member_learning_progress.dart';
part 'member_learning_quizzes.dart';
part 'member_library.dart';
part 'staff_library_catalog.dart';
part 'reviewed_library_title_publication.dart';
part 'reviewed_library_title_withdrawal.dart';
part 'reviewed_library_title_creation.dart';
part 'reviewed_library_copy_creation.dart';
part 'staff_library_reservation_queue.dart';
part 'member_library_loans.dart';
part 'staff_library_circulation.dart';
part 'staff_library_return.dart';
part 'staff_library_issue.dart';
part 'member_library_reservation_actions.dart';
part 'member_library_reservations.dart';
part 'member_transport.dart';
part 'assigned_transport_routes.dart';
part 'reviewed_transport_route_draft_creation.dart';
part 'transport_issue_receipt.dart';
part 'reviewed_transport_issue.dart';
part 'staff_transport_assignment.dart';
part 'assigned_trip_closure.dart';
part 'campus_catalogue.dart';
part 'reviewed_campus_catalogue_creation.dart';
part 'member_transport_trips.dart';
part 'personal_exam_results.dart';
part 'personal_exams.dart';
part 'staff_exam_schedule.dart';
part 'reviewed_manual_exam_draft.dart';
part 'staff_recorded_marks.dart';
part 'reviewed_staff_mark_correction.dart';
part 'reviewed_staff_mark_approval.dart';
part 'reviewed_staff_mark_release.dart';
part 'staff_grade_scales.dart';
part 'reviewed_staff_grade_scale_version.dart';
part 'staff_report_templates.dart';
part 'reviewed_report_template_version_append.dart';
part 'reviewed_report_template_creation.dart';
part 'staff_report_review.dart';
part 'reviewed_assigned_report_approval.dart';
part 'reviewed_assigned_report_release.dart';
part 'reviewed_report_draft_author.dart';
part 'released_report_cards.dart';
part 'report_card_availability.dart';
part 'school_calendar.dart';
part 'reviewed_class_calendar_event_creation.dart';
part 'reviewed_class_calendar_event_publication.dart';
part 'staff_surveys.dart';
part 'staff_survey_draft_editor.dart';
part 'reviewed_staff_survey_creation.dart';
part 'reviewed_staff_survey_publication.dart';
part 'staff_survey_closure.dart';
part 'staff_survey_results.dart';
part 'teacher_cover.dart';
part 'student_recognition.dart';
part 'staff_sport_achievement_release.dart';
part 'staff_recorded_recognition.dart';
part 'reviewed_staff_recognition_decision.dart';
part 'school_invitation.dart';
part 'school_operations.dart';
part 'staff_audit_timeline.dart';
part 'operational_checklists.dart';
part 'operational_routine_close.dart';
part 'operational_template_order.dart';
part 'reviewed_operational_template_configuration.dart';
part 'school_assets.dart';
part 'school_asset_tag_lookup.dart';
part 'asset_out_of_service.dart';
part 'reviewed_asset_label_correction.dart';
part 'school_facilities.dart';
part 'facility_unavailable.dart';
part 'school_stock.dart';
part 'reviewed_stock_movement.dart';
part 'school_stock_alerts.dart';
part 'school_stock_threshold.dart';
part 'school_stock_code_lookup.dart';
part 'staff_leave.dart';
part 'staff_leave_review.dart';
part 'staff_leave_category_labels.dart';
part 'staff_time.dart';
part 'staff_followups.dart';
part 'staff_followup_completion.dart';
part 'student_homework.dart';
part 'student_homework_feedback.dart';
part 'staff_homework_draft_release.dart';
part 'assigned_private_homework.dart';
part 'assigned_private_homework_publication.dart';
part 'reviewed_published_homework_unpublish.dart';
part 'reviewed_homework_creation.dart';
part 'student_placements.dart';
part 'reviewed_manual_placement.dart';
part 'reviewed_manual_promotion.dart';
part 'reviewed_student_name.dart';
part 'reviewed_withdrawal.dart';
part 'placement_transition_context.dart';
part 'student_graduation.dart';
part 'private_graduation_cancel.dart';
part 'private_graduation_release.dart';
part 'private_graduation_draft.dart';
part 'placement_provenance.dart';

enum DirectoryFailureKind {
  signInRequired,
  forbidden,
  unavailable,
  invalidResponse,
  invalidDate,
}

class DirectoryFailure implements Exception {
  const DirectoryFailure(this.kind);
  final DirectoryFailureKind kind;
}

const _invalid = DirectoryFailure(DirectoryFailureKind.invalidResponse);
const _invalidDate = DirectoryFailure(DirectoryFailureKind.invalidDate);
const _signedOut = DirectoryFailure(DirectoryFailureKind.signInRequired);
const _forbidden = DirectoryFailure(DirectoryFailureKind.forbidden);
const _unavailable = DirectoryFailure(DirectoryFailureKind.unavailable);
final _uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _studentNumber = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$');

String _field(Map<String, Object?> json, String key, int max) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty || value.length > max) {
    throw _invalid;
  }
  return value;
}

String _id(Map<String, Object?> json, [String key = 'id']) {
  final id = _field(json, key, 36);
  if (!_uuid.hasMatch(id)) throw _invalid;
  return id;
}

class SchoolMembership {
  const SchoolMembership._(
    this.id,
    this.slug,
    this.displayName,
    this.permissions,
  );
  final String id;
  final SchoolSlug slug;
  final String displayName;
  final Set<String> permissions;

  bool get canViewHelpdeskConfiguration =>
      permissions.contains('helpdesk.categories.manage');
  bool get canRequestStaffLeave => permissions.contains('leave.request');
  bool get canReadCampusCatalogue =>
      permissions.contains('campuses.directory.read');
  bool get canReadManagerTransportArchive =>
      permissions.contains('transport.trips.manage');
  bool get canReadAssignedTransportRoutes =>
      permissions.contains('transport.routes.assigned') &&
      !permissions.contains('transport.routes.read') &&
      !permissions.contains('transport.routes.manage');
  bool get canReadOwnStaffFollowups =>
      permissions.contains('staff_followups.own');
  bool get canReadOwnStaffTime => permissions.contains('staff_time.self');
  bool get canReadActiveHostelInventory =>
      permissions.contains('hostel.inventory.read');
  bool get canBrowseHostelAttendance =>
      canReadActiveHostelInventory &&
      permissions.contains('hostel.attendance.read');
  bool get canReportFacilityMaintenance =>
      canReadFacilityCatalogue &&
      permissions.contains('facilities.maintenance.report');
  bool get canRespondStaffSurveys => permissions.contains('surveys.respond');
  bool get canReadOwnTeacherCover =>
      permissions.contains('timetable_substitutions.cover');
  bool get canReadFacilityCatalogue =>
      permissions.contains('facilities.catalog.read');
  bool get canReviewFacilityUnavailable => canReadFacilityCatalogue && permissions.contains(_manageFacilityCatalogue);
  bool get canReadFacilitySchedule =>
      permissions.contains('facilities.reservations.read');
  bool get canManageStaffCirculation =>
      permissions.contains('library.loans.manage');
  bool get canReadStaffCirculation =>
      permissions.contains('library.loans.read') || canManageStaffCirculation;
  bool get canReadAssets => permissions.contains('inventory.assets.read');
  bool get canReviewAssetOutOfService =>
      canReadAssets && permissions.contains('inventory.assets.manage');
  bool get canReadStockAlerts =>
      permissions.contains('inventory.stock.alerts.read');
  bool get canReadStock => permissions.contains('inventory.stock.read');
  bool get canReviewStockThreshold => canReadStock && permissions.contains(_thresholdManage);
  bool get canReadOperations => permissions.contains('analytics.overview.read');
  bool get canReadOperationalChecklists =>
      permissions.contains('operational_checklists.read');
  bool get canCompleteOperationalChecklists =>
      canReadOperationalChecklists &&
      permissions.contains('operational_checklists.complete');
  bool get canReadAdmissions => permissions.contains('admissions.read');
  bool get canReadStaffAdmissionPipelines =>
      canReadAdmissions || permissions.contains('admissions.configure');
  bool get canReadFees =>
      permissions.contains('fees.read') || permissions.contains('fees.manage');
  bool get canLookupIssuedInvoiceReference => permissions.contains('fees.read');
  bool get canReadStudents => permissions.contains('students.read');
  bool get canReadStaffTransportAssignments =>
      canReadStudents && permissions.contains('transport.assignments.manage');
  bool get canReadAcademics => permissions.contains('academics.read');
  bool get canDraftClassClosure =>
      canReadAcademics && permissions.contains('calendar.manage');
  bool get _hasStaffCalendar =>
      permissions.contains('calendar.read') ||
      permissions.contains('calendar.manage');
  bool get _hasStaffExams =>
      permissions.contains('exams.read') ||
      permissions.contains('exams.manage');
  bool get canReadStaffExamSchedule => _hasStaffExams;
  bool get canReadPinnedStaffExamSchedule =>
      canReadStaffExamSchedule &&
      permissions.contains('workspace_quick_links.read');
  bool get canReadStaffRecordedMarks =>
      permissions.contains('exams.marks.enter') ||
      permissions.contains('exams.marks.approve') ||
      permissions.contains('exams.marks.publish');
  bool get canReadStaffGradeScales => permissions.contains('exams.manage');
  bool get canReadStaffReportReview =>
      permissions.contains('reports.cards.approve') ||
      permissions.contains('reports.cards.publish');
  bool get canReadStaffReportTemplates =>
      permissions.contains('reports.cards.template') ||
      permissions.contains('reports.cards.draft');
  bool get canReadStaffTerminology =>
      canReadAcademics &&
      (permissions.contains('staff_terminology.read') ||
          permissions.contains('staff_terminology.configure'));
  bool get canReadStaffClassAgenda =>
      canReadAcademics && (_hasStaffCalendar || _hasStaffExams);
  bool get canReadAssignedLessonPlans =>
      permissions.contains('lesson_plans.assigned');
  bool get canReadSubjectGroups =>
      canReadAcademics && permissions.contains('subject_groups.read');

  bool get canConfigureSubjectGroupOrder =>
      canReadSubjectGroups &&
      permissions.contains('academics.manage') &&
      permissions.contains('subject_groups.manage');
  bool get canReadCurriculumObjectives =>
      canReadAcademics && permissions.contains('curriculum_objectives.read');
  bool get canReadRosters => canReadAcademics && canReadStudents;
  bool get canPreviewAcademicRollover =>
      canReadAcademics &&
      canReadStudents &&
      permissions.contains('academic_rollover.preview') &&
      permissions.contains('academics.manage');
  bool get canReadPlacements => canReadAcademics && canReadStudents;
  bool get canReadPlacementProvenance =>
      canReadPlacements &&
      permissions.contains('academics.manage') &&
      permissions.contains('placement_provenance.read');
  bool get canReadPlacementTransitionContext =>
      canReadPlacements &&
      permissions.contains('academics.manage') &&
      permissions.contains('placement_lifecycle.preview');
  bool get canReadKnownStudentGraduation =>
      canReadPlacements && permissions.contains('graduation.read');
  bool get canReadClassAttendance =>
      canReadRosters && permissions.contains('attendance.read');

  factory SchoolMembership.fromJson(Map<String, Object?> json) {
    final rawSlug = _field(json, 'slug', 63);
    final slug = SchoolSlug.tryParse(rawSlug);
    final permissions = json['permissions'];
    if (slug == null ||
        slug.value != rawSlug ||
        permissions is! List ||
        !permissions.every(
          (v) => v is String && v.isNotEmpty && v.length <= 120,
        )) {
      throw _invalid;
    }
    return SchoolMembership._(
      _id(json),
      slug,
      _field(json, 'displayName', 160),
      Set.unmodifiable(permissions.cast<String>()),
    );
  }
}

class StudentSummary {
  const StudentSummary._(
    this.id,
    this.number,
    this.displayName,
    this.placement, [
    this.transportLearner,
    this.recognitionStudent,
  ]);
  final String id;
  final String number;
  final String displayName;
  final StudentPlacementLink? placement;
  final StaffTransportLearner? transportLearner;
  final StaffRecognitionStudent? recognitionStudent;

  factory StudentSummary.fromJson(Map<String, Object?> json) => _parse(json);

  static StudentSummary _parse(
    Map<String, Object?> json, {
    _PlacementScope? placements,
  }) {
    final id = _id(json);
    final number = _field(json, 'studentNumber', 40);
    final name = _field(json, 'displayName', 160);
    if (!_studentNumber.hasMatch(number)) throw _invalid;
    return StudentSummary._(
      id,
      number,
      name,
      placements == null
          ? null
          : StudentPlacementLink._(placements, id, name, number),
    );
  }
}

class StudentPage {
  const StudentPage(this.students, this.next);
  final List<StudentSummary> students;
  final String? next;
}

final _calendarDate = RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})$');

final _offsetDateTime = RegExp(
  r'^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2})'
  r'(?::([0-9]{2})(?:\.[0-9]{1,9})?)?(?:Z|[+-]([0-9]{2}):([0-9]{2}))$',
);

DateTime _directoryInstant(Map<String, Object?> json, String key) {
  final raw = _field(json, key, 48);
  final matched = _offsetDateTime.firstMatch(raw);
  if (matched == null) throw _invalid;
  int part(int index) => int.tryParse(matched[index] ?? '') ?? 0;
  final date = DateTime.utc(part(1), part(2), part(3));
  final time = DateTime.tryParse(raw);
  if (time == null ||
      date.year != part(1) ||
      date.month != part(2) ||
      date.day != part(3) ||
      part(4) > 23 ||
      part(5) > 59 ||
      part(6) > 59 ||
      part(7) > 18 ||
      part(8) > 59 ||
      (part(7) == 18 && part(8) != 0)) {
    throw _invalid;
  }
  return time;
}

DateTime _date(Map<String, Object?> json, String key) {
  final parts = _calendarDate.firstMatch(_field(json, key, 10));
  if (parts == null) throw _invalid;
  final y = int.parse(parts[1]!);
  final m = int.parse(parts[2]!);
  final d = int.parse(parts[3]!);
  final date = DateTime.utc(y, m, d);
  if (y < 1900 || date.year != y || date.month != m || date.day != d) {
    throw _invalid;
  }
  return date;
}

class AcademicYear {
  const AcademicYear._(
    this._discoveryScope,
    this._schoolId,
    this.id,
    this.label,
    this.startsOn,
    this.endsOn,
  );
  final String _schoolId;
  final String id;
  final String label;
  final DateTime startsOn;
  final DateTime endsOn;

  final _AcademicDiscoveryScope _discoveryScope;

  static AcademicYear _parse(
    _AcademicDiscoveryScope scope,
    String schoolId,
    Map<String, Object?> json,
  ) {
    final start = _date(json, 'startsOn');
    final end = _date(json, 'endsOn');
    if (end.isBefore(start)) throw _invalid;
    return AcademicYear._(
      scope,
      schoolId,
      _id(json),
      _field(json, 'label', 100),
      start,
      end,
    );
  }
}

class AcademicClass {
  const AcademicClass._(
    this._selectedYear,
    this._schoolId,
    this._yearId,
    this.id,
    this.label,
    this.section,
  );
  final String _schoolId;
  final String _yearId;
  final String id;
  final String label;
  final String section;

  final AcademicYear _selectedYear;

  static AcademicClass _parse(AcademicYear year, Map<String, Object?> json) {
    if (_id(json, 'yearId') != year.id) throw _invalid;
    return AcademicClass._(
      year,
      year._schoolId,
      year.id,
      _id(json),
      _field(json, 'label', 100),
      _field(json, 'section', 80),
    );
  }
}

bool _matchesClass(
  SchoolMembership school,
  AcademicYear year,
  AcademicClass course,
) =>
    year._schoolId == school.id &&
    course._schoolId == school.id &&
    course._yearId == year.id;

class SchoolDirectory {
  SchoolDirectory(this._dio, this._session, {
    this.reviewedSubjectCatalogueEnabled = const bool.fromEnvironment('EDUVERSE_REVIEWED_SUBJECT_CATALOGUE_COPY_ENABLED'),
    this.reviewedClassCatalogueEnabled = const bool.fromEnvironment('EDUVERSE_REVIEWED_CLASS_CATALOGUE_COPY_ENABLED'),
    this.reviewedTermPlanEnabled = const bool.fromEnvironment('EDUVERSE_REVIEWED_TERM_CATALOGUE_PLAN_ENABLED'),
  });
  final bool reviewedSubjectCatalogueEnabled;
  bool get _reviewedSubjectCatalogueEnabled => reviewedSubjectCatalogueEnabled;
  final bool reviewedClassCatalogueEnabled;
  bool get _reviewedClassCatalogueEnabled => reviewedClassCatalogueEnabled;
  final bool reviewedTermPlanEnabled;
  bool get _reviewedTermPlanEnabled => reviewedTermPlanEnabled;
  final Object _assignmentAuthority = Object();
  int? _activityParticipationFenceGeneration;
  final _activityParticipationFences = <(String, String, String, String, String, String)>{};
  final Object _academicDiscoveryAuthority = Object();
  final Object _memberLibraryAuthority = Object();
  final Object _staffLibraryCatalogAuthority = Object();
  final _staffCopyRetirementAttempts = <(int, String, String, String, int)>{};
  final Object _learningAuthority = Object();
  final Object _transportAuthority = Object();
  final Object _assignedTransportAuthority = Object();
  final Object _staffTransportAssignmentAuthority = Object();
  final Object _campusCatalogueAuthority = Object();
  final Object _announcementsAuthority = Object();
  final Object _hostelAuthority = Object();
  final Object _conferenceAuthority = Object();
  final Object _operationsAuthority = Object();
  final Object _routineAuthority = Object();
  final Object _canteenAuthority = Object();
  final Object _staffCanteenAuthority = Object();
  final Object _teacherCoverAuthority = Object();
  final Object _rolloverAuthority = Object();
  final Object _curriculumAuthority = Object();
  final Object _certificateAuthority = Object();
  final Object _recognitionAuthority = Object();
  final Object _helpdeskAuthority = Object();
  final Object _staffHelpdeskCategoryAuthority = Object();
  final Object _stockAuthority = Object();
  final Object _stockAlertsAuthority = Object();
  final Object _assetsAuthority = Object();
  final Object _facilitiesAuthority = Object();
  final Object _staffHostelAuthority = Object();
  final Object _staffLeaveAuthority = Object();
  final Object _staffTimeAuthority = Object();
  final Object _staffFollowupAuthority = Object();
  final Object _staffSurveyAuthority = Object();
  final Object _attendanceCorrectionAuthority = Object();
  int? _attendanceDecisionFenceGeneration;
  final _attendanceDecisionFences = <_AttendanceDecisionFenceKey>{};
  final Object _schoolCalendarAuthority = Object();
  final Object _familyAttendanceAuthority = Object();
  final Object _admissionsAuthority = Object();
  final Object _staffAdmissionPipelineAuthority = Object();
  final Object _applicantStatusAuthority = Object();
  final _attemptedApplicantForms = <(SchoolSlug, PublicFormKey)>{};
  final Object _feeAuthority = Object();
  final Object _familyAuthority = Object();
  final Object _childrenAuthority = Object();
  final Object _placementsAuthority = Object();
  final Object _staffCirculationAuthority = Object();
  final Object _ownHomeworkAuthority = Object();
  final Object _personalExamAuthority = Object();
  final Object _staffExamScheduleAuthority = Object();
  final Object _staffRecordedMarkAuthority = Object();
  final Object _staffGradeScaleAuthority = Object();
  final Object _staffReportTemplatesAuthority = Object();
  final Object _reportsAuthority = Object();
  final Dio _dio;
  final WorkspaceSession _session;
  static const pageSize = 50;

  Future<List<SchoolMembership>> memberships({
    CancelToken? cancel,
    bool retryUnauthorized = true,
  }) => _readMemberships(cancel: cancel, retryUnauthorized: retryUnauthorized);

  Future<List<SchoolMembership>> _readMemberships({
    CancelToken? cancel,
    bool retryUnauthorized = true,
    bool requireCompleteResponse = false,
    bool exactPrivateJson = false,
  }) async {
    final result = await _get(
      '/api/v1/me/schools',
      cancel: cancel,
      retryUnauthorized: retryUnauthorized,
      requireCompleteResponse: requireCompleteResponse,
      exactPrivateJson: exactPrivateJson,
      parse: SchoolMembership.fromJson,
    );
    if (result.map((school) => school.id).toSet().length != result.length) {
      throw _invalid;
    }
    return result;
  }

  Future<StudentPage> students(
    SchoolMembership school, {
    String? after,
    CancelToken? cancel,
  }) async {
    if (!school.canReadStudents) throw _forbidden;
    return _studentPage(
      '/api/v1/schools/${school.id}/students',
      after: after,
      cancel: cancel,
      placements: school.canReadPlacements ? _placementScope(school) : null,
    );
  }

  /// The ordinary Directory view rechecks its selected school's live grant.
  /// These checks guard what is displayed, not atomic server revocation.
  Future<StudentPage> currentStudentDirectory(
    SchoolMembership school, {
    String? after,
    required CancelToken cancel,
  }) async {
    if (!school.canReadStudents) throw _forbidden;
    if (after != null && !_studentNumber.hasMatch(after)) throw _invalid;
    final generation = _session.generation;
    final epoch = _session.protectedReadEpoch;
    // Only an exact stable bearer and both literal grants may produce an
    // opaque selection for name correction. Ordinary readers are unchanged.
    AccessLease? nameLease;
    if (school.canCorrectStudentName) {
      try { nameLease = await _session.access(); }
      on NoWorkspaceSession { throw _signedOut; }
    }
    AccessLease? recognitionDraftLease;
    if (school.canReadStaffRecognition&&school.permissions.contains('recognition.draft')) {
      try { recognitionDraftLease=await _session.access(); }
      on NoWorkspaceSession { throw _signedOut; }
    }
    void ensureCurrent() {
      if (_session.generation != generation ||
          _session.protectedReadEpoch != epoch) {
        throw _signedOut;
      }
      if (cancel.isCancelled) throw _unavailable;
    }

    Future<SchoolMembership> proveCurrent() async {
      ensureCurrent();
      final schools = await _readMemberships(
        cancel: cancel,
        requireCompleteResponse: true,
      );
      ensureCurrent();
      final current = schools.where((row) => row.id == school.id).firstOrNull;
      if (current == null || !current.canReadStudents) throw _forbidden;
      return current;
    }

    final before = await proveCurrent();
    final placementScope = school.canReadPlacements && before.canReadPlacements
        ? _placementScope(school)
        : null;
    final page = await _studentPage(
      '/api/v1/schools/${school.id}/students',
      after: after,
      cancel: cancel,
      requireCompleteResponse: true,
      placements: placementScope,
    );
    final current = await proveCurrent();
    ensureCurrent();
    final addTransport =
        school.canReadStaffTransportAssignments &&
        before.canReadStaffTransportAssignments &&
        current.canReadStaffTransportAssignments;
    final addRecognition =
        school.canReadStaffRecognition &&
        before.canReadStaffRecognition &&
        current.canReadStaffRecognition;
    final draftPlacementLease=recognitionDraftLease;
    final allowDraftPlacement=draftPlacementLease!=null&&_session.isCurrentBearer(draftPlacementLease)&&
      before.permissions.contains('recognition.draft')&&current.permissions.contains('recognition.draft')&&
      before.slug.value==school.slug.value&&current.slug.value==school.slug.value&&
      before.displayName==school.displayName&&current.displayName==school.displayName;
    final keepPlacements = current.canReadPlacements;
    StudentPage attachNameSelection(StudentPage result) {
      final lease = nameLease;
      if (lease != null && _session.isCurrentBearer(lease) && before.canCorrectStudentName &&
          current.canCorrectStudentName && before.slug.value == school.slug.value &&
          current.slug.value == school.slug.value && before.displayName == school.displayName &&
          current.displayName == school.displayName) {
        final selection = _StudentNameSelection(this, school, lease);
        for (final row in result.students) {
          _studentNameSelections[row] = selection;
        }
      }
      return result;
    }
    if (!addTransport &&
        !addRecognition &&
        (keepPlacements || placementScope == null)) {
      return attachNameSelection(page);
    }
    final transportScope = _staffTransportAssignmentScope(school);
    final recognitionScope = _staffHonourScope(school);
    return attachNameSelection(StudentPage(
      List<StudentSummary>.unmodifiable(
        page.students.map(
          (row) => StudentSummary._(
            row.id,
            row.number,
            row.displayName,
            keepPlacements ? row.placement : null,
            addTransport
                ? StaffTransportLearner._(transportScope, row.id)
                : null,
            addRecognition
                ? StaffRecognitionStudent._(recognitionScope,row.id,allowDraftPlacement?draftPlacementLease:null)
                : null,
          ),
        ),
      ),
      page.next,
    ));
  }

  Future<StudentPage> classRoster(
    SchoolMembership school,
    AcademicYear year,
    AcademicClass course, {
    String? after,
    CancelToken? cancel,
  }) async {
    if (!school.canReadRosters || !_matchesClass(school, year, course)) {
      throw _forbidden;
    }
    return _studentPage(
      '/api/v1/schools/${school.id}/academic-years/${year.id}/classes/${course.id}/students',
      after: after,
      cancel: cancel,
    );
  }

  Future<StudentPage> _studentPage(
    String path, {
    String? after,
    CancelToken? cancel,
    _PlacementScope? placements,
    bool requireCompleteResponse = false,
  }) async {
    if (after != null && !_studentNumber.hasMatch(after)) throw _invalid;
    final result = await _get(
      path,
      query: {'limit': pageSize, 'after': ?after},
      cancel: cancel,
      requireCompleteResponse: requireCompleteResponse,
      parse: (json) => StudentSummary._parse(json, placements: placements),
    );
    if (result.length > pageSize ||
        result.any((student) => student.number == after) ||
        result.map((student) => student.id).toSet().length != result.length ||
        result.map((student) => student.number).toSet().length !=
            result.length) {
      throw _invalid;
    }
    return StudentPage(
      result,
      result.length == pageSize ? result.last.number : null,
    );
  }

  Future<List<AcademicYear>> academicYears(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    if (!school.canReadAcademics) throw _forbidden;
    final scope = _academicDiscoveryScope(school);
    final result = await _get(
      '/api/v1/schools/${school.id}/academic-years',
      cancel: cancel,
      parse: (item) => AcademicYear._parse(scope, school.id, item),
    );
    if (result.length > 200 ||
        result.map((item) => item.id).toSet().length != result.length) {
      throw _invalid;
    }
    return result;
  }

  Future<List<AcademicClass>> academicClasses(
    SchoolMembership school,
    AcademicYear year, {
    CancelToken? cancel,
  }) async {
    if (!school.canReadAcademics || year._schoolId != school.id) {
      throw _forbidden;
    }
    final result = await _get(
      '/api/v1/schools/${school.id}/academic-years/${year.id}/classes',
      cancel: cancel,
      parse: (item) => AcademicClass._parse(year, item),
    );
    if (result.length > 400 ||
        result.map((item) => item.id).toSet().length != result.length) {
      throw _invalid;
    }
    return result;
  }

  Future<List<T>> _get<T>(
    String path, {
    Map<String, Object>? query,
    CancelToken? cancel,
    DirectoryFailure? badRequest,
    bool retryUnauthorized = true,
    bool requireCompleteResponse = false,
    bool requireJsonMediaType = false,
    bool exactPrivateJson = false,
    required T Function(Map<String, Object?>) parse,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    badRequest: badRequest,
    retryUnauthorized: retryUnauthorized,
    requireCompleteResponse: requireCompleteResponse,
    requirePrivateNoStore: exactPrivateJson,
    requireJsonMediaType: requireJsonMediaType,
    requireExactUtf8JsonMediaType: exactPrivateJson,
    parse: (data) {
      if (data is! List) throw _invalid;
      return List<T>.unmodifiable(
        data.map((item) {
          if (item is! Map<String, Object?>) throw _invalid;
          return parse(item);
        }),
      );
    },
  );

  Future<T> _getObject<T>(
    String path, {
    CancelToken? cancel,
    DirectoryFailure? badRequest,
    bool exactPrivateResponse = false,
    required T Function(Map<String, Object?>) parse,
  }) => _read(
    path,
    cancel: cancel,
    badRequest: badRequest,
    retryUnauthorized: !exactPrivateResponse,
    requireCompleteResponse: exactPrivateResponse,
    requirePrivateNoStore: exactPrivateResponse,
    parse: (data) {
      if (data is! Map<String, Object?>) throw _invalid;
      return parse(data);
    },
  );

  Future<T> _read<T>(
    String path, {
    Map<String, Object>? query,
    CancelToken? cancel,
    DirectoryFailure? badRequest,
    Exception? unprocessable,
    T Function()? onNotFound,
    bool retryUnauthorized = true,
    bool rawJson = false,
    int? rawJsonByteLimit,
    bool requireCompleteResponse = false,
    bool requirePrivateNoStore = false,
    bool requireJsonMediaType = false,
    bool requireExactUtf8JsonMediaType = false,
    ExactReleasedReportRead? exactReleasedReport,
    _StaffReportSelectionRead? exactStaffReportSelection,
    required T Function(Object?) parse,
  }) async {
    if (exactReleasedReport != null && exactReleasedReport.path != path) {
      throw _invalid;
    }
    if (exactStaffReportSelection != null &&
        (exactStaffReportSelection.path != path ||
            exactReleasedReport != null ||
            retryUnauthorized ||
            !requireCompleteResponse ||
            !requirePrivateNoStore ||
            !requireExactUtf8JsonMediaType ||
            rawJsonByteLimit == null)) {
      throw _invalid;
    }
    void checkPrivateNoStore(Response<Object?> response) {
      if (!requirePrivateNoStore) return;
      if (response.headers.map.keys.any(
        (header) => header.toLowerCase() == 'content-range',
      )) {
        throw _invalid;
      }
      final directives = response.headers.map.entries
          .where((header) => header.key.toLowerCase() == 'cache-control')
          .expand((header) => header.value)
          .expand((value) => value.split(','))
          .map((part) => part.trim().toLowerCase())
          .toList();
      const allowed = {
        'no-store',
        'private',
        'no-cache',
        'max-age=0',
        'must-revalidate',
      };
      if (!directives.contains('no-store') ||
          directives.any((part) => !allowed.contains(part))) {
        throw _invalid;
      }
    }

    void checkCompleteResponse(Response<Object?> response) {
      checkPrivateNoStore(response);
      if (requireJsonMediaType || requireExactUtf8JsonMediaType) {
        final mediaTypes = response.headers.map.entries
            .where((row) => row.key.toLowerCase() == 'content-type')
            .expand((row) => row.value)
            .toList(growable: false);
        if (mediaTypes.length != 1) throw _invalid;
        final media = mediaTypes.single.trim();
        final valid = requireExactUtf8JsonMediaType
            ? _exactUtf8JsonMedia.hasMatch(media)
            : media.split(';').first.trim().toLowerCase() ==
                  Headers.jsonContentType;
        if (!valid) throw _invalid;
      }
      if (requireCompleteResponse &&
          (response.statusCode != 200 ||
              response.headers.map.keys.any(
                (header) => header.toLowerCase() == 'content-range',
              ))) {
        throw _invalid;
      }
    }

    AccessLease? rejected;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (cancel?.isCancelled ?? false) throw _unavailable;
      final AccessLease lease;
      try {
        lease = await _session.access(rejected: rejected);
      } on NoWorkspaceSession {
        throw _signedOut;
      } catch (_) {
        throw _unavailable;
      }
      try {
        if (!_session.isCurrentBearer(lease)) throw _signedOut;
        if (cancel?.isCancelled ?? false) throw _unavailable;
        final options = Options(
          followRedirects: false,
          headers: {
            ...?exactReleasedReport?.headers,
            ...?exactStaffReportSelection?.headers,
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        );
        final Object? payload;
        if (rawJsonByteLimit != null) {
          final request = cancel ?? CancelToken();
          final response = await _dio.get<ResponseBody>(
            path,
            queryParameters: query,
            cancelToken: request,
            options: options.copyWith(
              responseType: ResponseType.stream,
              receiveDataWhenStatusError: false,
            ),
          );
          checkCompleteResponse(response);
          final body = response.data;
          if (body == null) throw _invalid;
          payload = await readBoundedUtf8Body(
            body.stream,
            maxBytes: rawJsonByteLimit,
            ensureCurrent: () {
              if (!_session.isCurrentBearer(lease)) throw _signedOut;
              if (request.isCancelled) throw _unavailable;
            },
            abort: () {
              if (!request.isCancelled) request.cancel();
            },
          );
        } else {
          final response = rawJson
              ? await _dio.get<String>(
                  path,
                  queryParameters: query,
                  cancelToken: cancel,
                  options: options,
                )
              : await _dio.get<Object?>(
                  path,
                  queryParameters: query,
                  cancelToken: cancel,
                  options: options,
                );
          checkCompleteResponse(response);
          payload = response.data;
        }
        if (!_session.isCurrentBearer(lease)) throw _signedOut;
        if (cancel?.isCancelled ?? false) throw _unavailable;
        return parse(payload);
      } on DioException catch (error) {
        if (!_session.isCurrent(lease)) throw _signedOut;
        final status = error.response?.statusCode;
        if (status == 401 && attempt == 0 && retryUnauthorized) {
          rejected = lease;
          continue;
        }
        // A stale bearer can trigger the established one-time 401 retry,
        // but cannot supply an error-derived private result or empty state.
        if (!_session.isCurrentBearer(lease)) throw _signedOut;
        if (status == 400 && badRequest != null) throw badRequest;
        if (status == 422 && unprocessable != null) throw unprocessable;
        if (status == 401) throw _signedOut;
        if (status == 404 && onNotFound != null) {
          if (cancel?.isCancelled ?? false) throw _unavailable;
          checkPrivateNoStore(error.response!);
          return onNotFound();
        }
        if (status == 403 || status == 404) throw _forbidden;
        throw _unavailable;
      } on FormatException {
        throw _invalid;
      }
    }
    throw _signedOut;
  }
}
