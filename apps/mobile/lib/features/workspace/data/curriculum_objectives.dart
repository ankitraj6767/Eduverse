part of 'school_directory.dart';

typedef _CurriculumScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

final _curriculumControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);
final _curriculumSubjectCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,23}$');
final _unrenderableObjective = RegExp(
  r'</?\s*[\p{L}][^>]*>|<!--|\b[a-z][a-z0-9+.-]*://|\b(?:mailto|tel|javascript|data):|\bwww\.|'
  r'[\p{L}0-9._%+-]+@[\p{L}0-9.-]+|'
  r'\b(?:[\p{L}0-9](?:[\p{L}0-9-]*[\p{L}0-9])?\.)+(?:[\p{L}]{2,24}|xn--[a-z0-9-]{1,59})\b',
  unicode: true,
  caseSensitive: false,
);

String _curriculumLabel(Object? value, int max, {bool optional = false}) {
  if (value is! String ||
      (!optional && value.trim().isEmpty) ||
      value.length > max ||
      _curriculumControls.hasMatch(value)) {
    throw _invalid;
  }
  return value;
}

class CurriculumYear {
  const CurriculumYear._(this._scope, this._year);
  final _CurriculumScope _scope;
  final AcademicYear _year;
  String get label => _year.label;
  DateTime get startsOn => _year.startsOn;
  DateTime get endsOn => _year.endsOn;
}

class CurriculumClass {
  const CurriculumClass._(this.year, this._course);
  final CurriculumYear year;
  final AcademicClass _course;
  String get label => _course.label;
  String get section => _course.section;
}

class CurriculumTerm {
  const CurriculumTerm._(
    this.year,
    this._key,
    this.label,
    this.startsOn,
    this.endsOn,
  );
  final CurriculumYear year;
  final String _key;
  final String label;
  final DateTime startsOn;
  final DateTime endsOn;

  static CurriculumTerm _parse(CurriculumYear year, Map<String, Object?> row) {
    if (row.length != 4) throw _invalid;
    final start = _date(row, 'startsOn');
    final end = _date(row, 'endsOn');
    if (start.isBefore(year.startsOn) ||
        end.isAfter(year.endsOn) ||
        end.isBefore(start)) {
      throw _invalid;
    }
    return CurriculumTerm._(
      year,
      _id(row),
      _curriculumLabel(row['label'], 100),
      start,
      end,
    );
  }
}

class CurriculumSubject {
  const CurriculumSubject._(this.year, this._key, this.code, this.label);
  final CurriculumYear year;
  final String _key;
  final String code;
  final String label;

  static CurriculumSubject _parse(
    CurriculumYear year,
    Map<String, Object?> row,
  ) {
    if (row.length != 3) throw _invalid;
    final code = _field(row, 'code', 24);
    if (_curriculumSubjectCode.stringMatch(code) != code) throw _invalid;
    return CurriculumSubject._(
      year,
      _id(row),
      code,
      _curriculumLabel(row['label'], 100),
    );
  }
}

class CurriculumSelection {
  const CurriculumSelection._(this.course, this.term, this.subject);
  final CurriculumClass course;
  final CurriculumTerm term;
  final CurriculumSubject subject;
  CurriculumYear get year => course.year;

  static CurriculumSelection? review(
    CurriculumClass course,
    CurriculumTerm term,
    CurriculumSubject subject,
  ) => identical(course.year, term.year) && identical(course.year, subject.year)
      ? CurriculumSelection._(course, term, subject)
      : null;
}

class PublishedCurriculumObjectives {
  const PublishedCurriculumObjectives._(this.text);
  final List<String> text;

  static PublishedCurriculumObjectives _parse(Map<String, Object?> row) {
    final raw = row['objectives'];
    if (row.length != 2 || raw is! List || raw.isEmpty || raw.length > 12) {
      throw _invalid;
    }
    _id(row, 'snapshotId');
    final ordered = <String>[];
    for (final item in raw) {
      if (item is! String ||
          item.isEmpty ||
          item != item.trim() ||
          item.length > 480 ||
          item.runes.length > 240 ||
          _curriculumControls.hasMatch(item) ||
          _unrenderableObjective.hasMatch(item) ||
          ordered.contains(item)) {
        throw _invalid;
      }
      ordered.add(item);
    }
    return PublishedCurriculumObjectives._(List.unmodifiable(ordered));
  }
}

extension StaffCurriculumDirectory on SchoolDirectory {
  _CurriculumScope _curriculumScope(SchoolMembership school) => (
    _curriculumAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _curriculumSchool(SchoolMembership school) =>
      '/api/v1/schools/${school.id}';

  String _curriculumYear(SchoolMembership school, CurriculumYear year) =>
      '${_curriculumSchool(school)}/academic-years/${year._year.id}';

  Future<void> _proveCurriculum(
    SchoolMembership school,
    _CurriculumScope scope,
    CancelToken? cancel,
  ) async {
    if (!school.canReadCurriculumObjectives ||
        scope != _curriculumScope(school)) {
      throw _forbidden;
    }
    await _getObject(
      '${_curriculumSchool(school)}/curriculum-objectives/capabilities',
      cancel: cancel,
      parse: (row) {
        if (row.length != 3 ||
            row['canRead'] is! bool ||
            row['canDraft'] is! bool ||
            row['canPublish'] is! bool) {
          throw _invalid;
        }
        if (row['canRead'] != true) throw _forbidden;
        return true;
      },
    );
    if (scope != _curriculumScope(school)) throw _forbidden;
  }

  Future<List<CurriculumYear>> curriculumYears(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _curriculumScope(school);
    await _proveCurriculum(school, scope, cancel);
    final rows = await academicYears(school, cancel: cancel);
    await _proveCurriculum(school, scope, cancel);
    return List.unmodifiable(
      rows.map((year) {
        _curriculumLabel(year.label, 100);
        return CurriculumYear._(scope, year);
      }),
    );
  }

  Future<List<CurriculumClass>> curriculumClasses(
    SchoolMembership school,
    CurriculumYear year, {
    CancelToken? cancel,
  }) async {
    await _proveCurriculum(school, year._scope, cancel);
    final rows = await academicClasses(school, year._year, cancel: cancel);
    await _proveCurriculum(school, year._scope, cancel);
    return List.unmodifiable(
      rows.map((course) {
        _curriculumLabel(course.label, 100);
        _curriculumLabel(course.section, 80, optional: true);
        return CurriculumClass._(year, course);
      }),
    );
  }

  Future<List<CurriculumTerm>> curriculumTerms(
    SchoolMembership school,
    CurriculumClass course, {
    CancelToken? cancel,
  }) async {
    final year = course.year;
    await _proveCurriculum(school, year._scope, cancel);
    final rows = await _get(
      '${_curriculumYear(school, year)}/terms',
      cancel: cancel,
      parse: (row) => CurriculumTerm._parse(year, row),
    );
    if (rows.length > 100 ||
        rows.map((row) => row._key).toSet().length != rows.length) {
      throw _invalid;
    }
    await _proveCurriculum(school, year._scope, cancel);
    return rows;
  }

  Future<List<CurriculumSubject>> curriculumSubjects(
    SchoolMembership school,
    CurriculumClass course,
    CurriculumTerm term, {
    CancelToken? cancel,
  }) async {
    final year = course.year;
    if (!identical(term.year, year)) throw _forbidden;
    await _proveCurriculum(school, year._scope, cancel);
    final rows = await _get(
      '${_curriculumYear(school, year)}/subjects',
      cancel: cancel,
      parse: (row) => CurriculumSubject._parse(year, row),
    );
    if (rows.length > 400 ||
        rows.map((row) => row._key).toSet().length != rows.length ||
        rows.map((row) => row.code).toSet().length != rows.length) {
      throw _invalid;
    }
    await _proveCurriculum(school, year._scope, cancel);
    return rows;
  }

  Future<PublishedCurriculumObjectives?> publishedCurriculumObjectives(
    SchoolMembership school,
    CurriculumSelection selection, {
    CancelToken? cancel,
  }) async {
    final year = selection.year;
    final course = selection.course;
    final term = selection.term;
    final subject = selection.subject;
    await _proveCurriculum(school, year._scope, cancel);
    final path =
        '${_curriculumYear(school, year)}/terms/${term._key}'
        '/classes/${course._course.id}/subjects/${subject._key}/curriculum-objectives';
    await _getObject(
      '$path/context',
      cancel: cancel,
      parse: (row) {
        if (row.length != 6) throw _invalid;
        if (row['academicYearLabel'] != year.label ||
            row['termLabel'] != term.label ||
            row['classLabel'] != course.label ||
            row['section'] != course.section ||
            row['subjectCode'] != subject.code ||
            row['subjectLabel'] != subject.label) {
          throw _forbidden;
        }
        return true;
      },
    );
    final snapshot = await _read<PublishedCurriculumObjectives?>(
      '$path/published',
      cancel: cancel,
      onNotFound: () => null,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        return PublishedCurriculumObjectives._parse(data);
      },
    );
    await _proveCurriculum(school, year._scope, cancel);
    return snapshot;
  }
}

extension CurriculumDraftPermission on SchoolMembership {
  bool get canReviewCurriculumDraft =>
      canReadCurriculumObjectives &&
      (permissions.contains('curriculum_objectives.draft') ||
          permissions.contains('curriculum_objectives.publish'));
}

final class CurriculumDraftReview {
  const CurriculumDraftReview._(this.objectives, this.matchesPublished);
  final List<String> objectives;
  final bool matchesPublished;
}

extension StaffCurriculumDraftDirectory on SchoolDirectory {
  Future<T> _draftRead<T>(
    String path,
    CancelToken request,
    T Function(_StaffCategoryWire) parse,
  ) => _read(
    path,
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 24576,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final value = parse(wire);
      wire._end();
      return value;
    },
  );

  Future<CurriculumDraftReview> reviewCurriculumDraft(
    SchoolMembership school,
    CurriculumSelection selection, {
    required CancelToken cancel,
  }) async {
    final year = selection.year;
    void assertCurrent() {
      if (cancel.isCancelled ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          !school.canReviewCurriculumDraft ||
          year._scope != _curriculumScope(school)) {
        throw _forbidden;
      }
    }

    assertCurrent();
    return _withStaffFollowupTransport(cancel, (request) async {
      final root = _curriculumSchool(school);
      Future<void> proveAuthoring() async {
        assertCurrent();
        final matching = (await _readMemberships(
          cancel: request,
          retryUnauthorized: false,
          requireCompleteResponse: true,
          exactPrivateJson: true,
        )).where((row) => row.id == school.id);
        if (matching.length != 1 || !matching.single.canReviewCurriculumDraft) {
          throw _forbidden;
        }
        final flags = await _draftRead(
          '$root/curriculum-objectives/capabilities',
          request,
          (wire) => wire._object(
            3,
            (key) => switch (key) {
              'canRead' || 'canDraft' || 'canPublish' => wire._boolean(),
              _ => throw _invalid,
            },
          ),
        );
        assertCurrent();
        if (flags['canRead'] != true ||
            (flags['canDraft'] != true && flags['canPublish'] != true)) {
          throw _forbidden;
        }
      }

      await proveAuthoring();
      final course = selection.course;
      final term = selection.term;
      final subject = selection.subject;
      final path =
          '${_curriculumYear(school, year)}/terms/${term._key}'
          '/classes/${course._course.id}/subjects/${subject._key}/curriculum-objectives';
      final context = await _draftRead(
        '$path/context',
        request,
        (wire) => wire._object(
          6,
          (key) => switch (key) {
            'academicYearLabel' ||
            'termLabel' ||
            'classLabel' ||
            'section' ||
            'subjectCode' ||
            'subjectLabel' => wire._string(),
            _ => throw _invalid,
          },
        ),
      );
      assertCurrent();
      if (context['academicYearLabel'] != year.label ||
          context['termLabel'] != term.label ||
          context['classLabel'] != course.label ||
          context['section'] != course.section ||
          context['subjectCode'] != subject.code ||
          context['subjectLabel'] != subject.label) {
        throw _forbidden;
      }
      final draft = await _draftRead('$path/draft', request, (wire) {
        final raw = wire._object(
          6,
          (key) => switch (key) {
            'snapshotId' => wire._string(),
            'publishedId' => _curriculumDraftPublishedId(wire),
            'revision' => wire._revision(),
            'objectives' => _curriculumDraftText(wire),
            'canPublish' || 'canWithdraw' => wire._boolean(),
            _ => throw _invalid,
          },
        );
        final id = _id(raw, 'snapshotId');
        final published = raw['publishedId'] == false
            ? null
            : _id(raw, 'publishedId');
        if ((raw['revision']! as int) < 1 ||
            (raw['canWithdraw'] == true && published == null) ||
            (raw['canPublish'] == true && published == id)) {
          throw _invalid;
        }
        final objectives = PublishedCurriculumObjectives._parse({
          'snapshotId': id,
          'objectives': raw['objectives'],
        }).text;
        return CurriculumDraftReview._(objectives, published == id);
      });
      await proveAuthoring();
      assertCurrent();
      return draft;
    });
  }
}

// The existing exact-object reader does not return nullable values. This
// sentinel never leaves the bounded parser and is not available as a JSON value.
Object _curriculumDraftPublishedId(_StaffCategoryWire wire) {
  wire._space();
  if (wire._wire.startsWith('null', wire._at)) {
    wire._at += 4;
    return false;
  }
  return wire._string();
}

List<String> _curriculumDraftText(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final objectives = <String>[];
  do {
    if (objectives.length == 12) throw _invalid;
    objectives.add(wire._string());
  } while (wire._take(0x2c));
  wire._require(0x5d);
  return objectives;
}
