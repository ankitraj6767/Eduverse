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
    CancelToken? cancel, {
    AccessLease? publicationLease,
  }) async {
    if(publicationLease!=null){
      await _proveWithdrawalCatalogue(school,scope,publicationLease,cancel);
      return;
    }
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
    bool publicationOnly=false,
  }) async {
    final publicationLease=publicationOnly?await _session.access():null;
    final scope = _curriculumScope(school);
    await _proveCurriculum(school, scope, cancel,publicationLease:publicationLease);
    final rows = await academicYears(school, cancel: cancel);
    await _proveCurriculum(school, scope, cancel,publicationLease:publicationLease);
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
    bool publicationOnly=false,
  }) async {
    final publicationLease=publicationOnly?await _session.access():null;
    await _proveCurriculum(school, year._scope, cancel,publicationLease:publicationLease);
    final rows = await academicClasses(school, year._year, cancel: cancel);
    await _proveCurriculum(school, year._scope, cancel,publicationLease:publicationLease);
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
    bool publicationOnly=false,
  }) async {
    final publicationLease=publicationOnly?await _session.access():null;
    final year = course.year;
    await _proveCurriculum(school, year._scope, cancel,publicationLease:publicationLease);
    final rows = await _get(
      '${_curriculumYear(school, year)}/terms',
      cancel: cancel,
      parse: (row) => CurriculumTerm._parse(year, row),
    );
    if (rows.length > 100 ||
        rows.map((row) => row._key).toSet().length != rows.length) {
      throw _invalid;
    }
    await _proveCurriculum(school, year._scope, cancel,publicationLease:publicationLease);
    return rows;
  }

  Future<List<CurriculumSubject>> curriculumSubjects(
    SchoolMembership school,
    CurriculumClass course,
    CurriculumTerm term, {
    CancelToken? cancel,
    bool publicationOnly=false,
  }) async {
    final publicationLease=publicationOnly?await _session.access():null;
    final year = course.year;
    if (!identical(term.year, year)) throw _forbidden;
    await _proveCurriculum(school, year._scope, cancel,publicationLease:publicationLease);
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
    await _proveCurriculum(school, year._scope, cancel,publicationLease:publicationLease);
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
  CurriculumDraftReview._(this.objectives, this.matchesPublished,
      this._selection, this._snapshot, this._revision, this._published,
      this._publisherAuthorized, this.canPublish, this.publishAttempted, this._dispatchEpoch);
  final List<String> objectives;
  final bool matchesPublished;
  final CurriculumSelection _selection;
  final String _snapshot;
  final int _revision;
  final String? _published;
  final bool _publisherAuthorized;
  final bool canPublish;
  final bool publishAttempted;
  final Object? _dispatchEpoch;
  bool _dispatched = false;
}

extension CurriculumPublishPermission on SchoolMembership {
  bool get canAuthorCurriculumDraft => canReviewCurriculumDraft &&
      permissions.contains('curriculum_objectives.draft');
  bool get canPublishCurriculumDraft => canReviewCurriculumDraft &&
      permissions.contains('curriculum_objectives.publish');
}

enum ReviewedCurriculumPublishOutcome { notSent, uncertain, recorded }

final class _CurriculumPublishFence {
  _CurriculumPublishFence(this.generation)
      : salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final int generation;
  final (int, int) salt;
  final attempted = <int>{};
  final _epochs = <int, Object>{};

  Object? epoch(int key) {
    final prior = _epochs[key];
    if (prior != null) return prior;
    // Opaque bounded session state, never evict an old review's fence.
    if (_epochs.length >= 1024) return null;
    return _epochs[key] = Object();
  }

  bool claim(int key, Object? epoch) {
    if (epoch == null || !identical(_epochs[key], epoch) || !attempted.add(key)) return false;
    _epochs[key] = Object();
    return true;
  }
}
final _curriculumPublishFences = Expando<_CurriculumPublishFence>();

bool _sameCurriculumObjectives(List<String> first, List<String> second) {
  if (first.length != second.length) return false;
  for (var i = 0; i < first.length; i++) {
    if (first[i] != second[i]) return false;
  }
  return true;
}

extension StaffCurriculumDraftDirectory on SchoolDirectory {
  Future<T> _draftRead<T>(
    String path,
    CancelToken request,
    T Function(_StaffCategoryWire) parse, {
    T Function()? onNotFound,
  }) => _read<T>(
    path,
    onNotFound: onNotFound,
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
    final key = _publishKey(school, selection);
    final dispatchEpoch = school.canPublishCurriculumDraft ? _publishFence().epoch(key) : null;
    return _withStaffFollowupTransport(cancel, (request) async {
      final root = _curriculumSchool(school);
      Future<bool> proveAuthoring() async {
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
        return matching.single.canPublishCurriculumDraft && flags['canPublish'] == true;
      }

      final publisherBefore = await proveAuthoring();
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
      final draft = await _draftRead('$path/draft', request, _parseObjectiveDraft);
      final publisherAfter = await proveAuthoring();
      assertCurrent();
      final publisher = school.canPublishCurriculumDraft && publisherBefore && publisherAfter;
      final attempted = publisher && _publishFence().attempted.contains(key);
      final unchangedEpoch = dispatchEpoch != null && identical(_publishFence().epoch(key), dispatchEpoch);
      final published = draft.published;
      return CurriculumDraftReview._(draft.objectives, draft.published == draft.id,
          selection, draft.id, draft.revision, draft.published, publisher,
          publisher && draft.canPublish && draft.revision < 9007199254740991 &&
              !attempted && unchangedEpoch && _validObjectiveSnapshot(draft.id) &&
              (published == null || _validObjectiveSnapshot(published)) &&
              reviewedCurriculumAuthorText(draft.objectives) != null,
          attempted, unchangedEpoch ? dispatchEpoch : null);
    });
  }
  _CurriculumPublishFence _publishFence() {
    var fence = _curriculumPublishFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _CurriculumPublishFence(_session.generation);
      _curriculumPublishFences[this] = fence;
    }
    return fence;
  }

  int _publishKey(SchoolMembership school, CurriculumSelection selection) =>
      Object.hash(_publishFence().salt, school.id, selection.year._year.id,
          selection.term._key, selection.course._course.id, selection.subject._key);

  Future<ReviewedCurriculumPublishOutcome> publishReviewedCurriculumDraft(
    SchoolMembership school, CurriculumSelection selection, CurriculumDraftReview review, {
    required CancelToken cancel,
  }) async {
    var sent = false;
    void assertCurrent() {
      if (cancel.isCancelled || _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended || !school.canPublishCurriculumDraft ||
          selection.year._scope != _curriculumScope(school) ||
          !identical(selection, review._selection)) {
        throw _forbidden;
      }
    }

    try {
      assertCurrent();
      if (!review.canPublish || review._dispatched || review.matchesPublished ||
          _publishFence().attempted.contains(_publishKey(school, selection))) {
        return ReviewedCurriculumPublishOutcome.notSent;
      }
      // This fresh, bounded review includes membership, module and exact
      // context on both sides. It also asks the native separate-author flag.
      final fresh = await reviewCurriculumDraft(school, selection, cancel: cancel);
      assertCurrent();
      if (!fresh.canPublish || !identical(fresh._dispatchEpoch, review._dispatchEpoch) ||
          fresh._snapshot != review._snapshot ||
          fresh._revision != review._revision || fresh._published != review._published ||
          !_sameCurriculumObjectives(fresh.objectives, review.objectives)) {
        return ReviewedCurriculumPublishOutcome.notSent;
      }
      return await _withStaffFollowupTransport(cancel, (request) async {
        final lease = await _session.access();
        void current() {
          assertCurrent();
          if (request.isCancelled || !_session.isCurrent(lease)) throw _signedOut;
        }

        current();
        if (review._dispatched || !_publishFence().claim(_publishKey(school, selection), review._dispatchEpoch)) {
          return ReviewedCurriculumPublishOutcome.notSent;
        }
        review._dispatched = true;
        sent = true;
        final path = '${_curriculumYear(school, selection.year)}/terms/${selection.term._key}'
            '/classes/${selection.course._course.id}/subjects/${selection.subject._key}/curriculum-objectives';
        final reply = await _dio.post<ResponseBody>(
          '$path/publish',
          data: {'expectedRevision': review._revision, 'snapshotId': review._snapshot},
          cancelToken: request,
          options: Options(
            followRedirects: false, responseType: ResponseType.stream,
            receiveDataWhenStatusError: false, validateStatus: (code) => code == 200,
            contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
                'Cache-Control': 'no-store'},
          ),
        );
        current();
        final body = reply.data;
        if (reply.statusCode != 200 || body == null ||
            !_staffFollowupPrivateReceipt(reply.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream, maxBytes: 2048, ensureCurrent: current, abort: request.cancel,
        );
        final length = reply.headers.value('content-length');
        if (length != null && reply.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(2, (key) => switch (key) {
          'snapshotId' => wire._string(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        });
        wire._end();
        if (receipt['snapshotId'] != review._snapshot ||
            receipt['revision'] != review._revision + 1) {
          throw _invalid;
        }
        final after = await reviewCurriculumDraft(school, selection, cancel: request);
        current();
        if (!after._publisherAuthorized || !after.matchesPublished ||
            after._snapshot != review._snapshot ||
            after._published != review._snapshot ||
            after._revision != review._revision + 1 ||
            !_sameCurriculumObjectives(after.objectives, review.objectives)) {
          throw _invalid;
        }
        _publishFence().attempted.remove(_publishKey(school, selection));
        return ReviewedCurriculumPublishOutcome.recorded;
      });
    } catch (_) {
      return sent ? ReviewedCurriculumPublishOutcome.uncertain :
          ReviewedCurriculumPublishOutcome.notSent;
    }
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

typedef _ObjectiveDraftWire = ({
  List<String> objectives, String id, String? published, int revision, bool canPublish,
});

_ObjectiveDraftWire _parseObjectiveDraft(_StaffCategoryWire wire) {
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
  return (objectives: objectives, id: id, published: published,
      revision: raw['revision']! as int, canPublish: raw['canPublish'] == true);

}

final class ReviewedCurriculumAuthorDraft {
  ReviewedCurriculumAuthorDraft._(this._selection, this._state, this.attempted, this._dispatchEpoch);
  final CurriculumSelection _selection;
  final _ObjectiveDraftWire? _state;
  final bool attempted;
  final Object? _dispatchEpoch;
  bool _dispatched = false;
  List<String> get objectives => _state?.objectives ?? const [];
  bool get firstDraft => _state == null;
  bool get canRevise => !attempted && _dispatchEpoch != null && !_dispatched &&
      (_state?.revision ?? 0) < 9007199254740991;
}

enum ReviewedCurriculumAuthorOutcome { notSent, uncertain, recorded }

bool _validObjectiveSnapshot(String id) => id.length == 36 && _uuid.stringMatch(id) == id &&
    id != '00000000-0000-0000-0000-000000000000';

final _invalidAuthorText = RegExp(r'[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]', unicode: true);

// The server performs NFC normalization. No equivalence or success is
// inferred if a returned objective differs from the exact confirmed text.
bool _wellFormedCurriculumAuthorUnicode(String text) {
  final units = text.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final value = units[i];
    if (value >= 0xd800 && value <= 0xdbff) {
      if (++i == units.length || units[i] < 0xdc00 || units[i] > 0xdfff) return false;
    } else if (value >= 0xdc00 && value <= 0xdfff) {
      return false;
    }
  }
  return true;
}

List<String>? reviewedCurriculumAuthorText(List<String> input) {
  if (input.isEmpty || input.length > 12) return null;
  final seen = <String>{};
  for (final text in input) {
    if (text.isEmpty || text != text.trim() || text.length > 480 ||
        text.runes.length > 240 || !_wellFormedCurriculumAuthorUnicode(text) ||
        _invalidAuthorText.hasMatch(text) ||
        _unrenderableObjective.hasMatch(text) || !seen.add(text.toLowerCase())) {
      return null;
    }
  }
  return List.unmodifiable(input);
}

bool _sameAuthorDraft(_ObjectiveDraftWire? first, _ObjectiveDraftWire? second) {
  if (first == null || second == null) return first == second;
  return first.id == second.id && first.revision == second.revision &&
      first.published == second.published &&
      _sameCurriculumObjectives(first.objectives, second.objectives);
}

extension ReviewedCurriculumAuthorDirectory on SchoolDirectory {
  void _assertCurriculumAuthor(SchoolMembership school, CurriculumSelection selection,
      CancelToken request) {
    if (request.isCancelled || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || !school.canAuthorCurriculumDraft ||
        selection.year._scope != _curriculumScope(school)) {
      throw _forbidden;
    }
  }

  String _authorPath(SchoolMembership school, CurriculumSelection selection) =>
    '${_curriculumYear(school, selection.year)}/terms/${selection.term._key}'
    '/classes/${selection.course._course.id}/subjects/${selection.subject._key}/curriculum-objectives';

  Future<void> _proveCurriculumAuthor(SchoolMembership school, CurriculumSelection selection,
      CancelToken request) async {
    _assertCurriculumAuthor(school, selection, request);
    final rows = (await _readMemberships(cancel: request, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true)).where((r) => r.id == school.id);
    if (rows.length != 1 || !rows.single.canAuthorCurriculumDraft) throw _forbidden;
    final flags = await _draftRead('${_curriculumSchool(school)}/curriculum-objectives/capabilities',
        request, (wire) => wire._object(3, (key) => switch (key) {
          'canRead' || 'canDraft' || 'canPublish' => wire._boolean(),
          _ => throw _invalid,
        }));
    _assertCurriculumAuthor(school, selection, request);
    if (flags['canRead'] != true || flags['canDraft'] != true) throw _forbidden;
  }

  Future<ReviewedCurriculumAuthorDraft> reviewCurriculumAuthorDraft(
    SchoolMembership school, CurriculumSelection selection, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    _assertCurriculumAuthor(school, selection, request);
    final key = _publishKey(school, selection);
    final dispatchEpoch = _publishFence().epoch(key);
    await _proveCurriculumAuthor(school, selection, request);
    final path = _authorPath(school, selection);
    final context = await _draftRead('$path/context', request,
        (wire) => wire._object(6, (key) => switch (key) {
          'academicYearLabel' || 'termLabel' || 'classLabel' || 'section' ||
          'subjectCode' || 'subjectLabel' => wire._string(),
          _ => throw _invalid,
        }));
    final year = selection.year, term = selection.term,
        course = selection.course, subject = selection.subject;
    if (context['academicYearLabel'] != year.label || context['termLabel'] != term.label ||
        context['classLabel'] != course.label || context['section'] != course.section ||
        context['subjectCode'] != subject.code || context['subjectLabel'] != subject.label) {
      throw _forbidden;
    }
    // Exact native missing draft only after current author and tuple proof;
    // revision zero is still server-authoritative CAS, not inferred creation.
    final draft = await _draftRead<_ObjectiveDraftWire?>('$path/draft', request,
        _parseObjectiveDraft, onNotFound: () => null);
    await _proveCurriculumAuthor(school, selection, request);
    if (draft != null) {
      final published = draft.published;
      if (!_validObjectiveSnapshot(draft.id) ||
          (published != null && !_validObjectiveSnapshot(published)) ||
          reviewedCurriculumAuthorText(draft.objectives) == null) {
        throw _invalid;
      }
    }
    return ReviewedCurriculumAuthorDraft._(selection, draft, _publishFence().attempted.contains(key),
        identical(_publishFence().epoch(key), dispatchEpoch) ? dispatchEpoch : null);
  });

  Future<ReviewedCurriculumAuthorOutcome> saveReviewedCurriculumAuthorDraft(
    SchoolMembership school, CurriculumSelection selection, ReviewedCurriculumAuthorDraft review,
    List<String> confirmed, {required CancelToken cancel}
  ) async {
    final text = reviewedCurriculumAuthorText(confirmed);
    if (text == null || !review.canRevise || !identical(review._selection, selection)) {
      return ReviewedCurriculumAuthorOutcome.notSent;
    }
    var sent = false;
    try {
      _assertCurriculumAuthor(school, selection, cancel);
      final key = _publishKey(school, selection);
      if (_publishFence().attempted.contains(key)) return ReviewedCurriculumAuthorOutcome.notSent;
      final fresh = await reviewCurriculumAuthorDraft(school, selection, cancel: cancel);
      if (!fresh.canRevise || !identical(fresh._dispatchEpoch, review._dispatchEpoch) ||
          !_sameAuthorDraft(fresh._state, review._state)) {
        return ReviewedCurriculumAuthorOutcome.notSent;
      }
      return await _withStaffFollowupTransport(cancel, (request) async {
        final lease = await _session.access();
        void current() {
          _assertCurriculumAuthor(school, selection, request);
          if (!_session.isCurrent(lease) || cancel.isCancelled) throw _signedOut;
        }
        current();
        if (review._dispatched || !_publishFence().claim(key, review._dispatchEpoch)) {
          return ReviewedCurriculumAuthorOutcome.notSent;
        }
        review._dispatched = true;
        sent = true;
        final revision = review._state?.revision ?? 0;
        final reply = await _dio.put<ResponseBody>(
          '${_authorPath(school, selection)}/draft',
          data: {'expectedRevision': revision, 'objectives': text},
          cancelToken: request,
          options: Options(followRedirects: false, responseType: ResponseType.stream,
              receiveDataWhenStatusError: false, validateStatus: (code) => code == 200,
              contentType: Headers.jsonContentType,
              headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
                'Cache-Control': 'no-store'}),
        );
        current();
        final body = reply.data;
        if (reply.statusCode != 200 || body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 2048,
            ensureCurrent: current, abort: request.cancel);
        final length = reply.headers.value('content-length');
        if (length != null && reply.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(2, (key) => switch (key) {
          'snapshotId' => wire._string(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        });
        wire._end();
        final snapshot = _id(receipt, 'snapshotId');
        if (!_validObjectiveSnapshot(snapshot) || snapshot == review._state?.id || snapshot == review._state?.published ||
            receipt['revision'] != revision + 1) {
          throw _invalid;
        }
        final after = await reviewCurriculumAuthorDraft(school, selection, cancel: request);
        current();
        final state = after._state;
        if (state == null || state.id != snapshot || state.revision != revision + 1 ||
            state.published != review._state?.published || state.canPublish ||
            !_sameCurriculumObjectives(state.objectives, text)) {
          throw _invalid;
        }
        _publishFence().attempted.remove(key);
        return ReviewedCurriculumAuthorOutcome.recorded;
      });
    } catch (_) {
      return sent ? ReviewedCurriculumAuthorOutcome.uncertain : ReviewedCurriculumAuthorOutcome.notSent;
    }
  }
}
