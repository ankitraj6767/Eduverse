part of 'workspace_screen.dart';

class _SchoolTools extends StatelessWidget {
  const _SchoolTools({
    required this.school,
    required this.schoolSetupReview,
    required this.pinnedWorkspaceTools,
    required this.students,
    required this.academics,
    required this.assigned,
    required this.children,
    required this.admissions,
    required this.staffAdmissionPipelines,
    required this.fees,
    required this.issuedInvoiceReference,
    required this.staffInvoiceIssue,
    required this.studentHomework,
    required this.examinations,
    required this.staffExamSchedule,
    required this.staffGradeScales,
    required this.staffRecordedMarks,
    required this.staffReportTemplates,
    required this.staffReportReview,
    required this.staffReportAuthor,
    required this.reportCards,
    required this.linkedReportCards,
    required this.schoolAudit,
    required this.calendar,
    required this.myAttendance,
    required this.linkedAttendance,
    required this.library,
    required this.libraryNavigation,
    required this.staffCirculation,
    required this.learning,
    required this.transport,
    required this.managerTransportArchive,
    required this.transportRouteDraftCreation,
    required this.assignedTransportRoutes,
    required this.assignedTripClosure,
    required this.campusCatalogue,
    required this.campusCatalogueCreation,
    required this.exactAssignedCampus,
    required this.exactCampusGrantReceipt,
    required this.exactTransportIssueReceipt,
    required this.reviewedTransportIssue,
    required this.notices,
    required this.schoolNoticeDraft,
    required this.privateAcademicProgramsDraft,
    required this.privateHomepagePreview,
    required this.privateAcademicProgramsPublication,
    required this.managedTimetable,
    required this.schoolModuleOverview,
    required this.reviewedSchoolAccent,
    required this.reviewedInstitutionProfile,
    required this.schoolRoleCapabilities,
    required this.schoolRoleDefinitions,
    required this.workspaceQuickLinkConfiguration,
    required this.hostel,
    required this.conferences,
    required this.operations,
    required this.certificates,
    required this.studentRecognition,
    required this.staffSportRelease,
    required this.canteen,
    required this.teacherCover,
    required this.academicRollover,
    required this.curriculumObjectives,
    required this.helpdesk,
    required this.staffHelpdeskCategories,
    required this.staffHelpdeskClaims,
    required this.staffHelpdeskFollowthrough,
    required this.stock,
    required this.stockAlerts,
    required this.assets,
    required this.facilities,
    required this.hostelAttendance,
    required this.activeHostelInventory,
    required this.staffLeave,
    required this.staffLeaveReview,
    required this.staffLeaveLabels,
    required this.staffSurveys,
    required this.staffSurveyDrafts,
    required this.staffSurveyPublication,
    required this.staffSurveyResults,
    required this.staffEventCapacity,
    required this.staffTime,
    required this.staffFollowups,
    required this.operationalChecklists,
  });
  final SchoolMembership school;
  final Widget? pinnedWorkspaceTools;
  final VoidCallback schoolSetupReview;
  final VoidCallback students;
  final VoidCallback academics;
  final VoidCallback assigned;
  final VoidCallback children;
  final VoidCallback admissions;
  final VoidCallback staffAdmissionPipelines;
  final VoidCallback fees;
  final VoidCallback issuedInvoiceReference;
  final VoidCallback staffInvoiceIssue;
  final VoidCallback studentHomework;
  final VoidCallback examinations;
  final VoidCallback staffExamSchedule;
  final VoidCallback staffGradeScales;
  final VoidCallback staffRecordedMarks;
  final VoidCallback staffReportTemplates;
  final VoidCallback staffReportReview;
  final VoidCallback staffReportAuthor;
  final VoidCallback reportCards;
  final VoidCallback linkedReportCards;
  final VoidCallback schoolAudit;
  final VoidCallback calendar;
  final VoidCallback myAttendance;
  final VoidCallback linkedAttendance;
  final VoidCallback library;
  final LibraryNavigationCapabilityGateway? libraryNavigation;
  final VoidCallback staffCirculation;
  final VoidCallback learning;
  final VoidCallback transport;
  final VoidCallback managerTransportArchive;
  final VoidCallback transportRouteDraftCreation;
  final VoidCallback assignedTransportRoutes;
  final VoidCallback assignedTripClosure;
  final VoidCallback campusCatalogue;
  final VoidCallback campusCatalogueCreation;
  final VoidCallback exactAssignedCampus;
  final VoidCallback exactCampusGrantReceipt;
  final VoidCallback exactTransportIssueReceipt;
  final VoidCallback reviewedTransportIssue;
  final VoidCallback notices;
  final VoidCallback schoolNoticeDraft;
  final VoidCallback privateAcademicProgramsDraft;
  final VoidCallback privateHomepagePreview;
  final VoidCallback privateAcademicProgramsPublication;
  final VoidCallback managedTimetable;
  final VoidCallback schoolModuleOverview;
  final VoidCallback reviewedSchoolAccent;
  final VoidCallback reviewedInstitutionProfile;
  final VoidCallback schoolRoleCapabilities;
  final VoidCallback schoolRoleDefinitions;
  final VoidCallback workspaceQuickLinkConfiguration;
  final VoidCallback hostel;
  final VoidCallback conferences;
  final VoidCallback operations;
  final VoidCallback certificates;
  final VoidCallback studentRecognition;
  final VoidCallback staffSportRelease;
  final VoidCallback canteen;
  final VoidCallback teacherCover;
  final VoidCallback academicRollover;
  final VoidCallback curriculumObjectives;
  final VoidCallback helpdesk;
  final VoidCallback staffHelpdeskCategories;
  final VoidCallback staffHelpdeskClaims;
  final VoidCallback staffHelpdeskFollowthrough;
  final VoidCallback stock;
  final VoidCallback stockAlerts;
  final VoidCallback assets;
  final VoidCallback facilities;
  final VoidCallback hostelAttendance;
  final VoidCallback activeHostelInventory;
  final VoidCallback staffLeave;
  final VoidCallback staffLeaveReview;
  final VoidCallback staffLeaveLabels;
  final VoidCallback staffSurveys;
  final VoidCallback staffSurveyDrafts;
  final VoidCallback staffSurveyPublication;
  final VoidCallback staffSurveyResults;
  final VoidCallback staffEventCapacity;
  final VoidCallback staffTime;
  final VoidCallback staffFollowups;
  final VoidCallback operationalChecklists;

  @override
  Widget build(BuildContext context) {
    final tools = [
      _Heading(school.displayName, 'School tools · Read only'),
      ?pinnedWorkspaceTools,
      _tool(
        icon: Icons.people_outline,
        label: 'Student directory',
        description: 'Browse active student records.',
        allowed: school.canReadStudents,
        open: students,
      ),
      _tool(
        icon: Icons.calendar_month_outlined,
        label: 'Academic years and classes',
        description: 'Browse academic years, classes and sections.',
        allowed: school.canReadAcademics,
        open: academics,
      ),
      if (school.canReadManagedTimetable)
        _tool(
          icon: Icons.calendar_month_outlined,
          label: 'Read school timetable',
          description: 'Choose a year, class and term to inspect stored weekly periods.',
          allowed: true,
          open: managedTimetable,
        ),
      _tool(
        icon: Icons.badge_outlined,
        label: 'My classes',
        description: 'Open classes assigned to your account.',
        allowed: true,
        open: assigned,
      ),
      _tool(
        icon: Icons.family_restroom_outlined,
        label: 'My children',
        description: 'See children linked to your account at this school.',
        allowed: true,
        open: children,
      ),

      if (school.canReadAdmissions)
        _tool(
          icon: Icons.assignment_outlined,
          label: 'Admissions cases',
          description: 'View applicant cases and stage history.',
          allowed: true,
          open: admissions,
        ),
      if (school.canReadStaffAdmissionPipelines)
        _tool(
          icon: Icons.alt_route_outlined,
          label: 'Admissions pipelines',
          description: 'Browse configured stages and allowed transitions.',
          allowed: true,
          open: staffAdmissionPipelines,
        ),
      if (school.canReadFees)
        _tool(
          icon: Icons.receipt_long_outlined,
          label: 'Fee plans',
          description:
              'View draft and published plans and their dues schedules.',
          allowed: true,
          open: fees,
        ),
      if (school.canLookupIssuedInvoiceReference)
        _tool(
          icon: Icons.find_in_page_outlined,
          label: 'Check an issued invoice reference',
          description:
              'Check one known reference without opening invoice details.',
          allowed: true,
          open: issuedInvoiceReference,
        ),
      if (school.canReviewStaffInvoiceIssue)
        _tool(
          icon: Icons.receipt_long_outlined,
          label: 'Issue an existing draft invoice',
          description: 'Select a stored draft and review its exact immutable fee details.',
          allowed: true,
          open: staffInvoiceIssue,
        ),
      _tool(
        icon: Icons.campaign_outlined,
        label: 'School notices',
        description: 'Read published school and current class announcements.',
        allowed: true,
        open: notices,
      ),
      if (school.canEditSchoolNoticeDraft)
        _tool(
          icon: Icons.edit_note_outlined,
          label: 'Edit a known school-wide draft',
          description: 'Review and edit an existing private notice by its exact reference.',
          allowed: true,
          open: schoolNoticeDraft,
        ),
      if (school.canReadWorkspaceQuickLinkConfiguration)
        _tool(
          icon: Icons.push_pin_outlined,
          label: 'Review saved dashboard shortcuts',
          description: 'Read this school’s saved shortcut order without editing.',
          allowed: true,
          open: workspaceQuickLinkConfiguration,
        ),
      if (school.canReadSchoolModuleOverview)
        _tool(
          icon: Icons.settings_outlined,
          label: 'Check school module settings',
          description: 'Read the default or saved setting for this school.',
          allowed: true,
          open: schoolModuleOverview,
        ),
      if (school.permissions.contains('schools.profile.configure'))
        _tool(icon:Icons.settings_outlined,label:'Review institution profile',
          description:'Check exact current private institution metadata before any change.',
          allowed:true,open:reviewedInstitutionProfile),
      if (school.permissions.contains('schools.brand.configure'))
        _tool(
          icon: Icons.settings_outlined,
          label: 'Review school accent settings',
          description: 'Check the exact current color and review a color-only change.',
          allowed: true,
          open: reviewedSchoolAccent,
        ),
      if (school.canReadSchoolRoleCapabilities)
        _tool(
          icon: Icons.admin_panel_settings_outlined,
          label: 'School role definitions',
          description: 'Read stored role permissions without viewing or changing assignments.',
          allowed: true,
          open: schoolRoleDefinitions,
        ),
      if (school.canReadSchoolRoleCapabilities)
        _tool(
          icon: Icons.admin_panel_settings_outlined,
          label: 'Delegable school permissions',
          description: 'Inspect the current role capability catalogue without editing.',
          allowed: true,
          open: schoolRoleCapabilities,
        ),
      if (school.canPreviewPrivateHomepage)
        _tool(
          icon: Icons.school_outlined,
          label: 'Preview private homepage snapshots',
          description: 'Compare the stored draft and published homepage content without editing.',
          allowed: true,
          open: privateHomepagePreview,
        ),
      if (school.canReadPrivateAcademicProgramsDraft)
        _tool(
          icon: Icons.school_outlined,
          label: 'Read private Academic Programs draft',
          description: 'Check the saved school website program text.',
          allowed: true,
          open: privateAcademicProgramsDraft,
        ),
      if (school.canReviewPrivateProgramsPublication)
        _tool(icon: Icons.school_outlined, label: 'Review Academic Programs publication',
            description: 'Check a school’s exact publication pointer and independently review an allowed change.',
            allowed: true, open: privateAcademicProgramsPublication),
      _tool(
        icon: Icons.edit_note_outlined,
        label: 'My homework',
        description:
            'Verify a linked student account to view and submit your own assignments.',
        allowed: true,
        open: studentHomework,
      ),
      _tool(
        icon: Icons.event_note_outlined,
        label: 'Examinations',
        description:
            'See the published schedule shared with your linked student or guardian account.',
        allowed: true,
        open: examinations,
      ),
      _tool(
        icon: Icons.description_outlined,
        label: 'My report cards',
        description:
            'Find released report cards for your linked student account.',
        allowed: true,
        open: reportCards,
      ),
      _tool(
        icon: Icons.family_restroom_outlined,
        label: 'Linked report cards',
        description:
            'Choose a linked child to view their released report cards.',
        allowed: true,
        open: linkedReportCards,
      ),
      if (school.canReadStaffExamSchedule)
        _tool(
          icon: Icons.fact_check_outlined,
          label: 'School examination schedule',
          description: 'Read scheduled dates, rooms and publication status.',
          allowed: true,
          open: staffExamSchedule,
        ),
      if (school.canReadStaffRecordedMarks)
        _tool(
          icon: Icons.fact_check_outlined,
          label: 'Read recorded exam marks',
          description:
              'Review a private recorded mark for a student in the exam roster.',
          allowed: true,
          open: staffRecordedMarks,
        ),
      if (school.canReadStaffGradeScales)
        _tool(
          icon: Icons.rule_outlined,
          label: 'Exam grading scales',
          description: 'Read configured grading thresholds and versions.',
          allowed: true,
          open: staffGradeScales,
        ),
      if (school.canReadStaffReportTemplates)
        _tool(
          icon: Icons.description_outlined,
          label: 'Report card templates',
          description:
              'Read configured template versions and ordered headings.',
          allowed: true,
          open: staffReportTemplates,
        ),
      if (school.canReadStaffReportReview)
        _tool(
          icon: Icons.fact_check_outlined,
          label: 'Assigned report review',
          description: 'Check recorded report versions for an assigned class.',
          allowed: true,
          open: staffReportReview,
        ),
      if (school.permissions.contains('reports.cards.draft'))
        _tool(
          icon: Icons.description_outlined,
          label: 'Author private report draft',
          description: 'Select the exact authorized learner and template; review one private draft save.',
          allowed: true,
          open: staffReportAuthor,
        ),
      if (school.canReadSchoolAudit)
        _tool(
          icon: Icons.access_time_outlined,
          label: 'School audit timeline',
          description: 'Review recent recorded school actions.',
          allowed: true,
          open: schoolAudit,
        ),
      _tool(
        icon: Icons.event_available_outlined,
        label: 'School calendar',
        description:
            'See published events and closures shared with this account.',
        allowed: true,
        open: calendar,
      ),
      _tool(
        icon: Icons.fact_check_outlined,
        label: 'My attendance',
        description: 'See your recorded marks for dates you choose.',
        allowed: true,
        open: myAttendance,
      ),
      _tool(
        icon: Icons.family_restroom_outlined,
        label: 'Linked attendance',
        description: 'Choose a linked child to view their recorded marks.',
        allowed: true,
        open: linkedAttendance,
      ),
      if (libraryNavigation case final gateway?)
        _MemberLibraryDashboardTile(
          key: ObjectKey(school),
          school: school,
          gateway: gateway,
          open: library,
        ),
      if (school.canReadStaffCirculation)
        _tool(
          icon: Icons.inventory_2_outlined,
          label: 'Staff library circulation',
          description: 'Read recorded loans for this school.',
          allowed: true,
          open: staffCirculation,
        ),
      _tool(
        icon: Icons.menu_book_outlined,
        label: 'Learning courses',
        description:
            'Read published courses for a verified student or linked child.',
        allowed: true,
        open: learning,
      ),
      _tool(
        icon: Icons.directions_bus_outlined,
        label: 'School transport',
        description: 'See the school schedule for your assigned stop.',
        allowed: true,
        open: transport,
      ),
      _tool(
        icon: Icons.bed_outlined,
        label: 'Hostel allocation',
        description: 'View an assigned boarding bed.',
        allowed: true,
        open: hostel,
      ),
      _tool(
        icon: Icons.event_available_outlined,
        label: 'Class conferences',
        description:
            'Review conference slots and reservations for linked children.',
        allowed: true,
        open: conferences,
      ),
      _tool(
        icon: Icons.description_outlined,
        label: 'School certificates',
        description: 'Read released Bonafide certificate records.',
        allowed: true,
        open: certificates,
      ),
      _tool(
        icon: Icons.help_outline,
        label: 'School helpdesk',
        description: 'Open a private request or review your own requests.',
        allowed: true,
        open: helpdesk,
      ),
      if (school.canReadOperations)
        _tool(
          icon: Icons.fact_check_outlined,
          label: 'Operations overview',
          description: 'Read the school’s permitted operational counts.',
          allowed: true,
          open: operations,
        ),
      if (school.canManageStaffLeaveLabels)
        _tool(
          icon: Icons.category_outlined,
          label: 'Manage leave category labels',
          description: 'Rename a current leave category for future requests.',
          allowed: true,
          open: staffLeaveLabels,
        ),
      if (school.canRequestStaffLeave)
        _tool(
          icon: Icons.event_busy_outlined,
          label: 'Staff leave',
          description: 'Request leave or view your own private requests.',
          allowed: true,
          open: staffLeave,
        ),
      if (school.canReviewStaffLeave)
        _tool(
          icon: Icons.fact_check_outlined,
          label: 'Review staff leave',
          description: 'Review a pending request from another staff member.',
          allowed: true,
          open: staffLeaveReview,
        ),
      if (school.canReadStock)
        _tool(
          icon: Icons.inventory_2_outlined,
          label: 'Stock register',
          description:
              'Read item balances and their recorded movement history.',
          allowed: true,
          open: stock,
        ),
      if (school.canReadActiveHostelInventory)
        _tool(
          icon: Icons.bed_outlined,
          label: 'Hostel room inventory',
          description: 'Read active rooms, configured capacity and bed codes.',
          allowed: true,
          open: activeHostelInventory,
        ),
      if (school.canBrowseHostelAttendance)
        _tool(
          icon: Icons.bed_outlined,
          label: 'Hostel roll call',
          description:
              'Read today’s exact-room roll call or recent recorded marks.',
          allowed: true,
          open: hostelAttendance,
        ),
      if (school.canReadAssets)
        _tool(
          icon: Icons.category_outlined,
          label: 'Fixed assets',
          description: 'Read registered assets and their state history.',
          allowed: true,
          open: assets,
        ),
      if (school.canReadStockAlerts)
        _tool(
          icon: Icons.warning_amber_outlined,
          label: 'Low-stock queue',
          description: 'Read items at or below their configured cutoff.',
          allowed: true,
          open: stockAlerts,
        ),
      if (school.canReadFacilityCatalogue)
        _tool(
          icon: Icons.meeting_room_outlined,
          label: 'School facilities',
          description: 'Read private room details and permitted schedules.',
          allowed: true,
          open: facilities,
        ),
      if (school.canReadStaffHelpdeskQueue)
        _tool(
          icon: Icons.inbox_outlined,
          label: 'Staff helpdesk queue',
          description: 'Review open requests and claim an exact ticket when authorized.',
          allowed: true,
          open: staffHelpdeskClaims,
        ),
      if (school.canReadStaffHelpdeskQueue)
        _tool(
          icon: Icons.inbox_outlined,
          label: 'Helpdesk follow-through',
          description: 'Read recorded status for active and closed follow-through.',
          allowed: true,
          open: staffHelpdeskFollowthrough,
        ),
      if (school.canViewHelpdeskConfiguration)
        _tool(
          icon: Icons.category_outlined,
          label: 'Helpdesk categories',
          description: 'Read current enabled and disabled categories.',
          allowed: true,
          open: staffHelpdeskCategories,
        ),
      if (school.canConfigureStaffEventCapacity)
        _tool(
          icon: Icons.event_note_outlined,
          label: 'Configure event seats',
          description: 'Review seats and intake dates for a known published event.',
          allowed: true,
          open: staffEventCapacity,
        ),
      if (school.canReadClosedStaffSurveyResults)
        _tool(
          icon: Icons.poll_outlined,
          label: 'Closed staff survey results',
          description: 'Check combined results for one known closed survey.',
          allowed: true,
          open: staffSurveyResults,
        ),
      if (school.canEditStaffSurveyDrafts)
        _tool(
          icon: Icons.poll_outlined,
          label: 'Edit staff survey drafts',
          description:
              'Revise an existing unpublished confidential staff survey.',
          allowed: true,
          open: staffSurveyDrafts,
        ),
      if (school.canEditStaffSurveyDrafts)
        _tool(
          icon: Icons.poll_outlined,
          label: 'Review staff survey publication',
          description: 'Review opening one existing unchanged private staff survey.',
          allowed: true,
          open: staffSurveyPublication,
        ),
      if (school.canRespondStaffSurveys)
        _tool(
          icon: Icons.poll_outlined,
          label: 'Staff surveys',
          description:
              'View and respond to optional confidential staff surveys.',
          allowed: true,
          open: staffSurveys,
        ),
      _tool(
        icon: Icons.star_outline,
        label: 'Student recognition',
        description:
            'Read private released recognition for a verified learner.',
        allowed: true,
        open: studentRecognition,
      ),
      if (school.canReleaseSportAchievements)
        _tool(
          icon: Icons.star_outline,
          label: 'Release a sports achievement',
          description:
              'Review an approved sports achievement for the selected learner.',
          allowed: true,
          open: staffSportRelease,
        ),
      _tool(
        icon: Icons.restaurant_outlined,
        label: 'Canteen menus',
        description: 'Read published serving schedules and planned foods.',
        allowed: true,
        open: canteen,
      ),
      if (school.canReadOwnTeacherCover)
        _tool(
          icon: Icons.event_note_outlined,
          label: 'My teacher cover',
          description: 'Read your own confirmed school-date coverage.',
          allowed: true,
          open: teacherCover,
        ),
      if (school.canPreviewAcademicRollover)
        _tool(
          icon: Icons.rule_folder_outlined,
          label: 'Academic rollover preview',
          description:
              'Compare one source and target class without moving learners.',
          allowed: true,
          open: academicRollover,
        ),
      if (school.canReadOperationalChecklists)
        _tool(
          icon: Icons.checklist_outlined,
          label: 'Operational checklists',
          description:
              'Read today’s school routines and review permitted updates.',
          allowed: true,
          open: operationalChecklists,
        ),
      if (school.canReadOwnStaffTime)
        _tool(
          icon: Icons.access_time_outlined,
          label: 'My staff time',
          description:
              'View your own school-day entry or review a time action.',
          allowed: true,
          open: staffTime,
        ),
      if (school.canReadCurriculumObjectives||school.canReviewCurriculumWithdrawal)
        _tool(
          icon: Icons.menu_book_outlined,
          label: school.canReadCurriculumObjectives?'Published curriculum objectives':'Curriculum publication withdrawal',
          description: school.canReadCurriculumObjectives
              ?'Read private planning objectives for an exact configured selection.'
              :'Review only an exact published pointer without objective text.',
          allowed: true,
          open: curriculumObjectives,
        ),
      if (school.canReadOwnStaffFollowups)
        _tool(
          icon: Icons.task_alt_outlined,
          label: 'My operational follow-ups',
          description: 'Read your own follow-ups and recorded states.',
          allowed: true,
          open: staffFollowups,
        ),
      if (school.canCreateTransportRouteDraft)
        _tool(icon: Icons.route_outlined, label: 'Create private transport route draft',
          description: 'Review one empty route code and label only.', allowed: true, open: transportRouteDraftCreation),
      if (school.canReadManagerTransportArchive)
        _tool(
          icon: Icons.route_outlined,
          label: 'Archived transport routes',
          description:
              'Check recorded trips for an exact archived route and school date.',
          allowed: true,
          open: managerTransportArchive,
        ),
      if (school.canReadAssignedTransportRoutes)
        _tool(
          icon: Icons.route_outlined,
          label: 'Assigned transport routes',
          description:
              'Read only the published route plans assigned to your account.',
          allowed: true,
          open: assignedTransportRoutes,
        ),
      if (school.canCloseAssignedTransportTrip)
        _tool(
          icon: Icons.flag_outlined,
          label: 'End an assigned trip record',
          description: 'Review one started trip without opening rider records.',
          allowed: true,
          open: assignedTripClosure,
        ),
      if (school.canReadAssignedCampus)
        _tool(
          icon: Icons.apartment_outlined,
          label: 'My assigned campus',
          description: 'Check one campus reference provided by your school.',
          allowed: true,
          open: exactAssignedCampus,
        ),
      if (school.canReviewTransportIssue)
        _tool(
          icon: Icons.admin_panel_settings_outlined,
          label: 'Review route supervisor issuance',
          description: 'Explicitly review and confirm a known account for one published route.',
          allowed: true,
          open: reviewedTransportIssue,
        ),
      if (school.canReadTransportIssueReceipt)
        _tool(
          icon: Icons.receipt_long_outlined,
          label: 'Check known supervisor operation',
          description: 'Check one recorded supervisor operation by exact reference.',
          allowed: true,
          open: exactTransportIssueReceipt,
        ),
      if (school.canReadCampusGrantReceipt)
        _tool(
          icon: Icons.receipt_long_outlined,
          label: 'Check known campus grant receipt',
          description: 'Check recorded revocation for one known grant and campus.',
          allowed: true,
          open: exactCampusGrantReceipt,
        ),
      if (school.canCreateCampusCatalogue)
        _tool(
          icon: Icons.apartment_outlined,
          label: 'Review campus catalogue creation',
          description: 'Create one metadata-only catalogue entry without listing campus records.',
          allowed: true,
          open: campusCatalogueCreation,
        ),
      if (school.canReadCampusCatalogue)
        _tool(
          icon: Icons.apartment_outlined,
          label: 'Campus catalogue',
          description: 'Read this school’s configured campus records.',
          allowed: true,
          open: campusCatalogue,
        ),
      if(school.canOpenSchoolSetupReview)
        _tool(icon:Icons.settings_outlined,label:'Review school setup',
          description:'Review bounded saved setup and open an authorized editor. No changes or readiness claim.',
          allowed:true,open:schoolSetupReview),
    ];
    return _List(count: tools.length, item: (_, index) => tools[index]);
  }

  Widget _tool({
    required IconData icon,
    required String label,
    required String description,
    required bool allowed,
    required VoidCallback open,
  }) => Card(
    child: ListTile(
      enabled: allowed,
      leading: Icon(allowed ? icon : Icons.lock_outline),
      title: Text(label),
      subtitle: Text(
        allowed ? description : 'Access not assigned to your account.',
      ),
      trailing: allowed ? const Icon(Icons.chevron_right) : null,
      onTap: allowed ? open : null,
    ),
  );
}

class _AcademicBrowse<T> extends StatefulWidget {
  const _AcademicBrowse({
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.load,
    required this.signOut,
    required this.row,
    this.refreshLabel,
    this.headerAction,
    super.key,
  });

  final String title;
  final String subtitle;
  final String empty;
  final Future<List<T>> Function(CancelToken) load;
  final VoidCallback signOut;
  final Widget Function(BuildContext, T) row;
  final String? refreshLabel;
  final Widget? headerAction;

  @override
  State<_AcademicBrowse<T>> createState() => _AcademicBrowseState<T>();
}

class _AcademicBrowseState<T> extends State<_AcademicBrowse<T>> {
  CancelToken? _request;
  late Future<(List<T>?, Object?)> _records;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _request?.cancel();
    final token = _request = CancelToken();
    // Observe even fast failures before the next frame binds FutureBuilder.
    _records = Future<List<T>>.sync(() => widget.load(token))
        .then<(List<T>?, Object?)>(
          (records) => (records, null),
          onError: (Object error, StackTrace _) => (null, error),
        );
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _records,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const _Busy();
      }
      final (records, error) = snapshot.requireData;
      if (error != null) {
        return _ErrorNotice(
          error,
          retry: () => setState(_reload),
          signOut: widget.signOut,
        );
      }
      final rows = records!;
      final refreshLabel = widget.refreshLabel;
      final headerAction = widget.headerAction;
      final actionIndex = refreshLabel == null ? 1 : 2;
      final headerCount = actionIndex + (headerAction == null ? 0 : 1);
      return _List(
        count: headerCount + (rows.isEmpty ? 1 : rows.length),
        item: (context, i) {
          if (i == 0) return _Heading(widget.title, widget.subtitle);
          if (i == 1 && refreshLabel != null) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: () => setState(_reload),
                child: Text(refreshLabel),
              ),
            );
          }
          if (i == actionIndex && headerAction != null) return headerAction;
          if (rows.isEmpty) return Text(widget.empty);
          return widget.row(context, rows[i - headerCount]);
        },
      );
    },
  );
}
