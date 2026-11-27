part of 'school_directory.dart';

class StaffAcademicLabels {
  const StaffAcademicLabels._(
    this.classSingular,
    this.classPlural,
    this.sectionSingular,
    this.sectionPlural,
  );

  static const builtIn = StaffAcademicLabels._(
    'Class',
    'Classes',
    'Section',
    'Sections',
  );

  final String classSingular;
  final String classPlural;
  final String sectionSingular;
  final String sectionPlural;

  static const _classes = {
    'CLASS': ('Class', 'Classes'),
    'GRADE': ('Grade', 'Grades'),
    'YEAR_GROUP': ('Year group', 'Year groups'),
    'COHORT': ('Cohort', 'Cohorts'),
  };
  static const _sections = {
    'SECTION': ('Section', 'Sections'),
    'DIVISION': ('Division', 'Divisions'),
    'GROUP': ('Group', 'Groups'),
  };
  static final _localeTag = RegExp(r'^[A-Za-z][A-Za-z0-9]*(?:-[A-Za-z0-9]+)*$');

  static StaffAcademicLabels _parse(Object? value) {
    if (value is! Map<String, Object?> || value.length != 5) throw _invalid;
    final revision = value['revision'];
    final locale = _field(value, 'schoolLocale', 35);
    final applies = locale.split('-').first.toLowerCase() == 'en';
    final profile = value['profile'];
    final labels = value['labels'];
    if (revision is! int ||
        revision < 0 ||
        revision > 9007199254740991 ||
        _localeTag.stringMatch(locale) != locale ||
        value['appliesToLocale'] != applies ||
        profile is! Map<String, Object?> ||
        profile.length != 2 ||
        labels is! Map<String, Object?> ||
        labels.length != 4) {
      throw _invalid;
    }
    final classTerm = profile['classTerm'];
    final sectionTerm = profile['sectionTerm'];
    final classLabels = _classes[classTerm];
    final sectionLabels = _sections[sectionTerm];
    if (classLabels == null ||
        sectionLabels == null ||
        (revision == 0 && (classTerm != 'CLASS' || sectionTerm != 'SECTION'))) {
      throw _invalid;
    }
    final expected =
        applies && (classTerm != 'CLASS' || sectionTerm != 'SECTION')
        ? StaffAcademicLabels._(
            classLabels.$1,
            classLabels.$2,
            sectionLabels.$1,
            sectionLabels.$2,
          )
        : builtIn;
    if (labels['classSingular'] != expected.classSingular ||
        labels['classPlural'] != expected.classPlural ||
        labels['sectionSingular'] != expected.sectionSingular ||
        labels['sectionPlural'] != expected.sectionPlural) {
      throw _invalid;
    }
    return expected;
  }
}

extension StaffTerminologyDirectory on SchoolDirectory {
  Future<StaffAcademicLabels> staffAcademicLabels(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    const defaults = StaffAcademicLabels.builtIn;
    if (!school.canReadStaffTerminology) return defaults;
    final scope = _academicDiscoveryScope(school);
    bool active() =>
        !(cancel?.isCancelled ?? false) &&
        !_session.protectedReadsSuspended &&
        scope == _academicDiscoveryScope(school);
    Future<bool> entitled() async {
      if (!active()) return false;
      final current = (await memberships(
        cancel: cancel,
      )).where((entry) => entry.id == school.id).firstOrNull;
      return active() && current?.canReadStaffTerminology == true;
    }

    try {
      if (!await entitled()) return defaults;
      final labels = await _read(
        '/api/v1/schools/${school.id}/staff-terminology',
        cancel: cancel,
        retryUnauthorized: false,
        parse: StaffAcademicLabels._parse,
      );
      return await entitled() ? labels : defaults;
    } on DirectoryFailure {
      // This presentation-only adjunct cannot gate existing academic reads.
      return defaults;
    }
  }
}
