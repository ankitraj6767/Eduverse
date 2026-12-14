part of 'school_directory.dart';

typedef _RolloverScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

final _rolloverTextControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);
final _rolloverSnapshot = RegExp(r'^[0-9a-f]{64}$');

String _rolloverLabel(Object? value, int maximum, {bool optional = false}) {
  if (value is! String ||
      (!optional && value.trim().isEmpty) ||
      value.length > maximum ||
      _rolloverTextControls.hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

class RolloverYear {
  const RolloverYear._(this._scope, this._year);
  final _RolloverScope _scope;
  final AcademicYear _year;
  String get label => _year.label;
  DateTime get startsOn => _year.startsOn;
  DateTime get endsOn => _year.endsOn;

  bool _matches(AcademicYear other) =>
      _year._schoolId == other._schoolId &&
      _year.id == other.id &&
      label == other.label &&
      startsOn == other.startsOn &&
      endsOn == other.endsOn;
}

class RolloverClass {
  const RolloverClass._(this.year, this._course);
  final RolloverYear year;
  final AcademicClass _course;
  String get label => _course.label;
  String get section => _course.section;

  bool _matches(AcademicClass other) =>
      _course._schoolId == other._schoolId &&
      _course._yearId == other._yearId &&
      _course.id == other.id &&
      label == other.label &&
      section == other.section;
}

class RolloverSelection {
  const RolloverSelection._(this.source, this.target);
  final RolloverClass source;
  final RolloverClass target;

  static RolloverSelection? review(
    RolloverClass source,
    RolloverClass target,
  ) =>
      source.year._scope == target.year._scope &&
          source.year._year.id != target.year._year.id
      ? RolloverSelection._(source, target)
      : null;
}

enum RolloverPreviewIssue implements Exception {
  changedSelection,
  cohortTooLarge,
}

class RolloverCohortCounts {
  const RolloverCohortCounts._(
    this.total,
    this.readyNew,
    this.readyExisting,
    this.alreadyRecorded,
    this.otherDestination,
    this.targetClassConflict,
    this.targetNotNextYear,
  );

  final int total;
  final int readyNew;
  final int readyExisting;
  final int alreadyRecorded;
  final int otherDestination;
  final int targetClassConflict;
  final int targetNotNextYear;

  static RolloverCohortCounts _parse(Object? input, bool isNext) {
    if (input is! Map<String, Object?> || input.length != 7) throw _invalid;
    int count(String key) {
      final value = input[key];
      if (value is! int || value < 0 || value > 1000) throw _invalid;
      return value;
    }

    final total = count('total');
    final readyNew = count('readyNewPlacement');
    final readyExisting = count('readyExistingTargetPlacement');
    final already = count('alreadyPromoted');
    final elsewhere = count('otherPromotion');
    final otherClass = count('targetClassConflict');
    final notNext = count('targetNotNextYear');
    if (readyNew + readyExisting + already + elsewhere + otherClass + notNext !=
            total ||
        (isNext && notNext != 0) ||
        (!isNext && (readyNew != 0 || readyExisting != 0 || otherClass != 0))) {
      throw _invalid;
    }
    return RolloverCohortCounts._(
      total,
      readyNew,
      readyExisting,
      already,
      elsewhere,
      otherClass,
      notNext,
    );
  }
}

class AcademicRolloverCohortPreview {
  const AcademicRolloverCohortPreview._(
    this.schoolToday,
    this.targetIsNextYear,
    this.counts,
    this._snapshot,
  );

  final String _snapshot;
  final DateTime schoolToday;
  final bool targetIsNextYear;
  final RolloverCohortCounts counts;

  static AcademicRolloverCohortPreview _parse(
    RolloverSelection selection,
    Map<String, Object?> row,
  ) {
    final isNext = row['targetIsNextYear'];
    if (row.length != 7 ||
        row['policy'] != 'manual-next-year-v1' ||
        isNext is! bool ||
        (isNext &&
            !selection.target.year.startsOn.isAfter(
              selection.source.year.endsOn,
            )) ||
        _rolloverSnapshot.stringMatch(_field(row, 'snapshot', 64)) !=
            row['snapshot']) {
      throw _invalid;
    }

    void proveOffering(Object? content, RolloverClass selected) {
      if (content is! Map<String, Object?> || content.length != 7) {
        throw _invalid;
      }
      if (_id(content, 'yearId') != selected.year._year.id ||
          _id(content, 'classId') != selected._course.id) {
        throw _forbidden;
      }
      if (_rolloverLabel(content['yearLabel'], 100) != selected.year.label ||
          _rolloverLabel(content['classLabel'], 100) != selected.label ||
          _rolloverLabel(content['section'], 80, optional: true) !=
              selected.section ||
          _date(content, 'startsOn') != selected.year.startsOn ||
          _date(content, 'endsOn') != selected.year.endsOn) {
        throw RolloverPreviewIssue.changedSelection;
      }
    }

    proveOffering(row['source'], selection.source);
    proveOffering(row['target'], selection.target);
    return AcademicRolloverCohortPreview._(
      _date(row, 'schoolToday'),
      isNext,
      RolloverCohortCounts._parse(row['counts'], isNext),
      row['snapshot']! as String,
    );
  }
}

enum RecordedLearnerRolloverReason {
  sourcePlacementOnly(
    'No placement in the selected target year or promotion from this source was recorded',
  ),
  exactTargetPlacement('A placement in the selected target was recorded'),
  exactPromotion('A promotion to the selected target was recorded'),
  otherPromotion('A promotion to a different target was recorded'),
  otherPlacement('A placement in a different target class was recorded'),
  notNextYear('The selected target is not a next academic year');

  const RecordedLearnerRolloverReason(this.label);
  final String label;
}

class ReviewedLearnerRollover {
  const ReviewedLearnerRollover._(
    this._placement,
    this._selection,
    this._scope,
    this._preview,
  );

  final StudentPlacement _placement;
  final RolloverSelection _selection;
  final _RolloverScope _scope;
  final AcademicRolloverCohortPreview _preview;
  DateTime get schoolToday => _preview.schoolToday;
}

Map<String, Object?> _privateRolloverObject(Object? raw) {
  if (raw is! String) throw _invalid;
  final value = jsonDecode(raw);
  if (value is! Map<String, Object?>) throw _invalid;
  final levels = <Set<String>>[];
  String? previous;
  for (final match in releasedResultJsonToken.allMatches(raw)) {
    final token = match[0]!;
    if (token == '[' || token == ']') throw _invalid;
    if (token == '{') {
      if (levels.length >= 2) throw _invalid;
      levels.add({});
    } else if (token == '}') {
      levels.removeLast();
    } else if (token == ':') {
      final key = jsonDecode(previous!) as String;
      if (!levels.last.add(key)) throw _invalid;
    }
    previous = token;
  }
  return value;
}

extension AcademicRolloverDirectory on SchoolDirectory {
  _RolloverScope _rolloverScope(SchoolMembership school) => (
    _rolloverAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<SchoolMembership> _proveRolloverSchool(
    SchoolMembership school,
    _RolloverScope scope,
    CancelToken? cancel, {
    bool exactPrivate = false,
  }) async {
    if (!school.canPreviewAcademicRollover || scope != _rolloverScope(school)) {
      throw _forbidden;
    }
    final current = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: !exactPrivate,
      requireCompleteResponse: exactPrivate,
      exactPrivateJson: exactPrivate,
    )).where((item) => item.id == school.id).firstOrNull;
    if (current == null ||
        !current.canPreviewAcademicRollover ||
        scope != _rolloverScope(school)) {
      throw _forbidden;
    }
    await _getObject(
      '/api/v1/schools/${current.id}/academic-rollover/capabilities',
      cancel: cancel,
      exactPrivateResponse: exactPrivate,
      parse: (row) {
        if (row.length != 1 || row['enabled'] is! bool) throw _invalid;
        if (row['enabled'] != true) throw _forbidden;
        return true;
      },
    );
    if (scope != _rolloverScope(school)) throw _forbidden;
    return current;
  }

  Future<List<RolloverYear>> rolloverYears(
    SchoolMembership school, {
    RolloverClass? source,
    CancelToken? cancel,
  }) async {
    final scope = _rolloverScope(school);
    if (source != null && source.year._scope != scope) throw _forbidden;
    final current = await _proveRolloverSchool(school, scope, cancel);
    final years = await academicYears(current, cancel: cancel);
    if (scope != _rolloverScope(school)) throw _forbidden;
    for (final year in years) {
      _rolloverLabel(year.label, 100);
    }
    return List.unmodifiable([
      for (final year in years)
        if (year.id != source?.year._year.id) RolloverYear._(scope, year),
    ]);
  }

  Future<List<RolloverClass>> rolloverClasses(
    SchoolMembership school,
    RolloverYear year, {
    CancelToken? cancel,
  }) async {
    final current = await _proveRolloverSchool(school, year._scope, cancel);
    _rolloverLabel(year.label, 100);
    final classes = await academicClasses(current, year._year, cancel: cancel);
    if (year._scope != _rolloverScope(school)) throw _forbidden;
    return List.unmodifiable(
      classes.map((course) {
        _rolloverLabel(course.label, 100);
        _rolloverLabel(course.section, 80, optional: true);
        return RolloverClass._(year, course);
      }),
    );
  }

  Future<AcademicRolloverCohortPreview> previewAcademicRollover(
    SchoolMembership school,
    RolloverSelection selection, {
    CancelToken? cancel,
  }) => _previewRollover(school, selection, cancel);

  Future<AcademicRolloverCohortPreview> _previewRollover(
    SchoolMembership school,
    RolloverSelection selection,
    CancelToken? cancel, {
    bool exactPrivate = false,
  }) async {
    final source = selection.source;
    final target = selection.target;
    final scope = _rolloverScope(school);
    if (source.year._scope != scope || target.year._scope != scope) {
      throw _forbidden;
    }
    final current = await _proveRolloverSchool(
      school,
      scope,
      cancel,
      exactPrivate: exactPrivate,
    );
    final years = await academicYears(current, cancel: cancel);
    for (final selected in [source, target]) {
      final freshYear = years
          .where((row) => row.id == selected.year._year.id)
          .firstOrNull;
      if (freshYear == null || !selected.year._matches(freshYear)) {
        throw RolloverPreviewIssue.changedSelection;
      }
      final classes = await academicClasses(current, freshYear, cancel: cancel);
      final freshClass = classes
          .where((row) => row.id == selected._course.id)
          .firstOrNull;
      if (freshClass == null || !selected._matches(freshClass)) {
        throw RolloverPreviewIssue.changedSelection;
      }
    }
    if (scope != _rolloverScope(school)) throw _forbidden;
    final preview = await _read(
      '/api/v1/schools/${current.id}/academic-years/${source.year._year.id}'
      '/classes/${source._course.id}/rollover-preview',
      query: {
        'targetYearId': target.year._year.id,
        'targetClassId': target._course.id,
      },
      cancel: cancel,
      unprocessable: RolloverPreviewIssue.cohortTooLarge,
      retryUnauthorized: !exactPrivate,
      requireCompleteResponse: exactPrivate,
      requirePrivateNoStore: exactPrivate,
      requireExactUtf8JsonMediaType: exactPrivate,
      rawJsonByteLimit: exactPrivate ? 8192 : null,
      parse: (data) {
        final row = exactPrivate ? _privateRolloverObject(data) : data;
        if (row is! Map<String, Object?>) throw _invalid;
        return AcademicRolloverCohortPreview._parse(selection, row);
      },
    );
    await _proveRolloverSchool(
      school,
      scope,
      cancel,
      exactPrivate: exactPrivate,
    );
    return preview;
  }

  void _requireLearnerRollover(
    SchoolMembership school,
    StudentPlacement placement,
    _RolloverScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled ||
        _session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn ||
        placement._student._scope != _placementScope(school) ||
        scope != _rolloverScope(school) ||
        !school.canPreviewAcademicRollover) {
      throw _forbidden;
    }
  }

  bool _sameRolloverSource(StudentPlacement placement, RolloverClass source) =>
      source.year._year.id == placement._yearId &&
      source._course.id == placement._classId &&
      source.year.label == placement.yearLabel &&
      source.year.startsOn == placement.startsOn &&
      source.year.endsOn == placement.endsOn &&
      source.label == placement.classLabel &&
      source.section == placement.section;

  Future<RolloverClass> openLearnerRolloverSource(
    SchoolMembership school,
    StudentPlacement placement, {
    required CancelToken cancel,
  }) async {
    final scope = _rolloverScope(school);
    _requireLearnerRollover(school, placement, scope, cancel);
    final current = await _proveRolloverSchool(
      school,
      scope,
      cancel,
      exactPrivate: true,
    );
    final year = (await academicYears(
      current,
      cancel: cancel,
    )).where((row) => row.id == placement._yearId).firstOrNull;
    if (year == null) throw _forbidden;
    final course = (await academicClasses(
      current,
      year,
      cancel: cancel,
    )).where((row) => row.id == placement._classId).firstOrNull;
    if (course == null) throw _forbidden;
    final source = RolloverClass._(RolloverYear._(scope, year), course);
    await _proveRolloverSchool(school, scope, cancel, exactPrivate: true);
    _requireLearnerRollover(school, placement, scope, cancel);
    if (!_sameRolloverSource(placement, source)) throw _forbidden;
    return source;
  }

  Future<ReviewedLearnerRollover> reviewLearnerRollover(
    SchoolMembership school,
    StudentPlacement placement,
    RolloverSelection selection, {
    required CancelToken cancel,
  }) async {
    final scope = _rolloverScope(school);
    _requireLearnerRollover(school, placement, scope, cancel);
    if (!_sameRolloverSource(placement, selection.source)) throw _forbidden;
    final preview = await _previewRollover(
      school,
      selection,
      cancel,
      exactPrivate: true,
    );
    _requireLearnerRollover(school, placement, scope, cancel);
    return ReviewedLearnerRollover._(placement, selection, scope, preview);
  }

  Future<RecordedLearnerRolloverReason> readLearnerRollover(
    SchoolMembership school,
    ReviewedLearnerRollover reviewed, {
    required CancelToken cancel,
  }) async {
    final placement = reviewed._placement;
    final scope = reviewed._scope;
    final selection = reviewed._selection;
    final source = selection.source;
    final target = selection.target;
    _requireLearnerRollover(school, placement, scope, cancel);
    await _proveRolloverSchool(school, scope, cancel, exactPrivate: true);
    final reason = await _read(
      '/api/v1/schools/${school.id}/academic-years/${source.year._year.id}'
      '/classes/${source._course.id}/rollover-preview'
      '/students/${placement._student._studentId}',
      query: {
        'targetYearId': target.year._year.id,
        'targetClassId': target._course.id,
        'expectedSnapshot': reviewed._preview._snapshot,
        'expectedSchoolDay': reviewed.schoolToday.toIso8601String().substring(
          0,
          10,
        ),
      },
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 2048,
      parse: (raw) {
        final row = _privateRolloverObject(raw);
        if (row.length != 3 || row['snapshot'] != reviewed._preview._snapshot) {
          throw _invalid;
        }
        final (reason, matchingPolicy) = switch (row['reason']) {
          'READY_NEW_PLACEMENT' => (
            RecordedLearnerRolloverReason.sourcePlacementOnly,
            true,
          ),
          'READY_EXISTING_TARGET_PLACEMENT' => (
            RecordedLearnerRolloverReason.exactTargetPlacement,
            true,
          ),
          'ALREADY_PROMOTED' => (
            RecordedLearnerRolloverReason.exactPromotion,
            true,
          ),
          'OTHER_PROMOTION' => (
            RecordedLearnerRolloverReason.otherPromotion,
            false,
          ),
          'TARGET_CLASS_CONFLICT' => (
            RecordedLearnerRolloverReason.otherPlacement,
            false,
          ),
          'TARGET_NOT_NEXT_YEAR' => (
            RecordedLearnerRolloverReason.notNextYear,
            false,
          ),
          _ => throw _invalid,
        };
        // Validate the native diagnostic bit, but never offer or infer a write.
        if (row['canUseManualPromotion'] != matchingPolicy ||
            (!reviewed._preview.targetIsNextYear &&
                (reason == RecordedLearnerRolloverReason.sourcePlacementOnly ||
                    reason ==
                        RecordedLearnerRolloverReason.exactTargetPlacement ||
                    reason == RecordedLearnerRolloverReason.otherPlacement)) ||
            (reviewed._preview.targetIsNextYear &&
                reason == RecordedLearnerRolloverReason.notNextYear)) {
          throw _invalid;
        }
        return reason;
      },
    );
    await _proveRolloverSchool(school, scope, cancel, exactPrivate: true);
    _requireLearnerRollover(school, placement, scope, cancel);
    return reason;
  }
}
