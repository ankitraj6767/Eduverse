part of 'school_directory.dart';

typedef _StaffHonourScope = (SchoolDirectory, String, int, int);

extension StaffRecognitionMembership on SchoolMembership {
  bool get canReadStaffRecognition =>
      canReadStudents && permissions.contains('recognition.records.read');
}

final class StaffRecognitionStudent {
  const StaffRecognitionStudent._(this._scope, this._id);
  final _StaffHonourScope _scope;
  final String _id;
}

enum StaffHonourState {
  draft('Draft', 0),
  approved('Approved', 1),
  declined('Declined', 1),
  released('Released', 2),
  withdrawn('Withdrawn', 3);

  const StaffHonourState(this.label, this._revision);
  final String label;
  final int _revision;

  static StaffHonourState _parse(Object? value) => switch (value) {
    'DRAFT' => draft,
    'APPROVED' => approved,
    'DECLINED' => declined,
    'RELEASED' => released,
    'WITHDRAWN' => withdrawn,
    _ => throw _invalid,
  };
}

final class StaffRecognitionRecord {
  const StaffRecognitionRecord._(
    this._student,
    this._recordId, {
    required this.kind,
    required this.title,
    required this.year,
    required this.classLabel,
    required this.section,
    required this.recordedOn,
    required this.firstReleasedOn,
    required this.state,
  });

  final StaffRecognitionStudent _student;
  final String _recordId;
  final RecognitionKind kind;
  final String title;
  final String year;
  final String classLabel;
  final String section;
  final DateTime recordedOn;
  final DateTime? firstReleasedOn;
  final StaffHonourState state;

  static StaffRecognitionRecord _parse(
    StaffRecognitionStudent student,
    Map<String, Object?> row,
  ) {
    if (row.length != 10 || !row.containsKey('releasedOn')) throw _invalid;
    final state = StaffHonourState._parse(row['state']);
    final hasRelease =
        state == StaffHonourState.released ||
        state == StaffHonourState.withdrawn;
    final revision = row['revision'];
    final section = row['section'];
    final title = _field(row, 'title', 100);
    if (revision is! int ||
        revision != state._revision ||
        hasRelease != (row['releasedOn'] != null) ||
        section is! String ||
        section.length > 80 ||
        _honourControls.hasMatch(title)) {
      throw _invalid;
    }
    return StaffRecognitionRecord._(
      student,
      _id(row),
      kind: RecognitionKind._parse(row['kind']),
      title: title,
      year: _field(row, 'academicYearLabel', 100),
      classLabel: _field(row, 'classLabel', 100),
      section: section,
      recordedOn: _date(row, 'recordedOn'),
      firstReleasedOn: hasRelease ? _date(row, 'releasedOn') : null,
      state: state,
    );
  }

  bool _sameRecordedSource(StaffRecognitionRecord prior) =>
      identical(_student, prior._student) &&
      _recordId == prior._recordId &&
      kind == prior.kind &&
      title == prior.title &&
      year == prior.year &&
      classLabel == prior.classLabel &&
      section == prior.section &&
      recordedOn == prior.recordedOn &&
      (prior.firstReleasedOn == null ||
          firstReleasedOn == prior.firstReleasedOn) &&
      (state == prior.state ||
          (state._revision > prior.state._revision &&
              prior.state != StaffHonourState.declined &&
              state != StaffHonourState.declined) ||
          (state == StaffHonourState.declined &&
              prior.state == StaffHonourState.draft));
}

final class StaffRecognitionCursor {
  const StaffRecognitionCursor._(this._student, this._after);
  final StaffRecognitionStudent _student;
  final String _after;
}

typedef StaffRecognitionPage = ({
  List<StaffRecognitionRecord> records,
  StaffRecognitionCursor? next,
});

extension StaffRecognitionDirectory on SchoolDirectory {
  _StaffHonourScope _staffHonourScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  String _staffHonourRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}';

  String _staffHonourPath(
    SchoolMembership school,
    StaffRecognitionStudent student,
  ) => '${_staffHonourRoot(school)}/students/${student._id}/recognition';

  void _guardStaffHonour(
    SchoolMembership school,
    StaffRecognitionStudent student,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        _staffHonourScope(school) != student._scope ||
        !school.canReadStaffRecognition) {
      throw _forbidden;
    }
  }

  Future<T> _staffHonourRead<T>(
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    required int maxBytes,
    required T Function(Object?) parse,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireJsonMediaType: true,
    rawJsonByteLimit: maxBytes,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      try {
        return parse(jsonDecode(raw));
      } on FormatException {
        throw _invalid;
      }
    },
  );

  Future<void> _proveStaffHonour(
    SchoolMembership school,
    StaffRecognitionStudent student,
    CancelToken cancel,
  ) async {
    _guardStaffHonour(school, student, cancel);
    final membership = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    )).where((item) => item.id == school.id).firstOrNull;
    _guardStaffHonour(school, student, cancel);
    if (membership?.canReadStaffRecognition != true) throw _forbidden;
    await _staffHonourRead<void>(
      '${_staffHonourRoot(school)}/recognition/capabilities',
      cancel,
      maxBytes: 4096,
      parse: (data) {
        if (data is! Map<String, Object?> ||
            data.length != 6 ||
            data['canRead'] is! bool ||
            data['canDraft'] is! bool ||
            data['canReview'] is! bool ||
            data['canPublish'] is! bool) {
          throw _invalid;
        }
        _date(data, 'schoolToday');
        _field(data, 'titleGuidance', 1024);
        if (data['canRead'] != true) throw _forbidden;
      },
    );
    _guardStaffHonour(school, student, cancel);
  }

  Future<StaffRecognitionPage> staffRecognitionPage(
    SchoolMembership school,
    StaffRecognitionStudent student, {
    StaffRecognitionCursor? after,
    required CancelToken cancel,
  }) async {
    const limit = 16;
    if (after != null && !identical(after._student, student)) throw _forbidden;
    await _proveStaffHonour(school, student, cancel);
    final records = await _staffHonourRead(
      _staffHonourPath(school, student),
      cancel,
      query: {'limit': limit, 'after': ?after?._after},
      maxBytes: 24 * 1024,
      parse: (data) {
        if (data is! List || data.length > limit) throw _invalid;
        var previous = after?._after;
        final rows = <StaffRecognitionRecord>[];
        for (final row in data) {
          if (row is! Map<String, Object?>) throw _invalid;
          final item = StaffRecognitionRecord._parse(student, row);
          if (previous != null && previous.compareTo(item._recordId) >= 0) {
            throw _invalid;
          }
          rows.add(item);
          previous = item._recordId;
        }
        return List<StaffRecognitionRecord>.unmodifiable(rows);
      },
    );
    await _proveStaffHonour(school, student, cancel);
    return (
      records: records,
      next: records.length == limit
          ? StaffRecognitionCursor._(student, records.last._recordId)
          : null,
    );
  }

  Future<StaffRecognitionRecord> staffRecognitionRecord(
    SchoolMembership school,
    StaffRecognitionRecord selected, {
    required CancelToken cancel,
  }) async {
    final student = selected._student;
    await _proveStaffHonour(school, student, cancel);
    final item = await _staffHonourRead(
      '${_staffHonourPath(school, student)}/${selected._recordId}',
      cancel,
      maxBytes: 4096,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        return StaffRecognitionRecord._parse(student, data);
      },
    );
    if (!item._sameRecordedSource(selected)) throw _forbidden;
    await _proveStaffHonour(school, student, cancel);
    return item;
  }
}
