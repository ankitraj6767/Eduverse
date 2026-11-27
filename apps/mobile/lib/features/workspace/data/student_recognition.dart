part of 'school_directory.dart';

typedef _RecognitionScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class MemberRecognitionAccess {
  const MemberRecognitionAccess._(
    this._scope,
    this.canReadSelf,
    this.canReadLinkedChildren,
  );
  final _RecognitionScope _scope;
  final bool canReadSelf;
  final bool canReadLinkedChildren;

  bool _allows({required bool guardian}) =>
      guardian ? canReadLinkedChildren : canReadSelf;
}

class RecognitionChild {
  const RecognitionChild._(
    this._scope,
    this._student,
    this._before,
    this.displayName,
  );
  final _RecognitionScope _scope;
  final String _student;
  final LinkedChildCursor? _before;
  final String displayName;
}

class RecognitionChildCursor {
  const RecognitionChildCursor._(this._scope, this._next);
  final _RecognitionScope _scope;
  final LinkedChildCursor _next;
}

class RecognitionChildrenPage {
  const RecognitionChildrenPage._(this.children, this.next);
  final List<RecognitionChild> children;
  final RecognitionChildCursor? next;
}

class MemberRecognitionCursor {
  const MemberRecognitionCursor._(this._scope, this._student, this._last);

  final _RecognitionScope _scope;
  final String? _student;
  final String _last;
}

final _honourControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);

enum RecognitionKind {
  academic('Academic'),
  sport('Sport'),
  arts('Arts'),
  service('Service'),
  teamwork('Teamwork'),
  otherPositive('Other positive recognition');

  const RecognitionKind(this.label);
  final String label;

  static RecognitionKind _parse(Object? raw) => switch (raw) {
    'ACADEMIC' => academic,
    'SPORT' => sport,
    'ARTS' => arts,
    'SERVICE' => service,
    'TEAMWORK' => teamwork,
    'OTHER_POSITIVE' => otherPositive,
    _ => throw _invalid,
  };
}

class ReleasedHonour {
  const ReleasedHonour._(
    this._scope,
    this._student,
    this._record,
    this.kind,
    this.title,
    this.recordedOn,
    this.releasedOn,
  );

  final _RecognitionScope _scope;
  final String? _student;
  final String _record;
  final RecognitionKind kind;
  final String title;
  final DateTime recordedOn;
  final DateTime releasedOn;

  static ReleasedHonour _parse(
    _RecognitionScope scope,
    String? student,
    Map<String, Object?> row,
  ) {
    // A staff record, unpublished state, or unexpectedly expanded projection
    // must never be accepted as an eligible family release.
    if (row.length != 5) throw _invalid;
    final title = _field(row, 'title', 100);
    if (_honourControls.hasMatch(title)) throw _invalid;
    return ReleasedHonour._(
      scope,
      student,
      _id(row),
      RecognitionKind._parse(row['kind']),
      title,
      _date(row, 'recordedOn'),
      _date(row, 'releasedOn'),
    );
  }

  bool _sameRelease(ReleasedHonour listed) =>
      _record == listed._record &&
      title == listed.title &&
      kind == listed.kind &&
      recordedOn == listed.recordedOn &&
      releasedOn == listed.releasedOn;
}

class MemberRecognitionPage {
  const MemberRecognitionPage._(this.honours, this.next);

  final List<ReleasedHonour> honours;
  final MemberRecognitionCursor? next;
}

extension MemberRecognitionDirectory on SchoolDirectory {
  String _recognitionRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-recognition';

  _RecognitionScope _recognitionScope(SchoolMembership school) => (
    _recognitionAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<MemberRecognitionAccess> recognitionAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _recognitionScope(school);
    final access = await _getObject(
      '${_recognitionRoot(school)}/capabilities',
      cancel: cancel,
      parse: (row) {
        final self = row['canReadSelf'];
        final linked = row['canReadLinkedChildren'];
        if (row.length != 2 || self is! bool || linked is! bool) throw _invalid;
        return MemberRecognitionAccess._(scope, self, linked);
      },
    );
    if (scope != _recognitionScope(school)) throw _forbidden;
    return access;
  }

  Future<void> _recheckRecognitionAccess(
    SchoolMembership school,
    MemberRecognitionAccess access,
    CancelToken? cancel, {
    required bool guardian,
  }) async {
    if (!_recognitionAllowed(school, access, guardian: guardian)) {
      throw _forbidden;
    }
    final fresh = await recognitionAccess(school, cancel: cancel);
    if (!_recognitionAllowed(school, fresh, guardian: guardian) ||
        fresh._scope != access._scope) {
      throw _forbidden;
    }
  }

  bool _recognitionAllowed(
    SchoolMembership school,
    MemberRecognitionAccess access, {
    required bool guardian,
  }) =>
      access._scope == _recognitionScope(school) &&
      access._allows(guardian: guardian);

  Future<RecognitionChildrenPage> recognitionChildren(
    SchoolMembership school,
    MemberRecognitionAccess access, {
    RecognitionChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _recognitionScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _recheckRecognitionAccess(school, access, cancel, guardian: true);
    final current = await myChildren(
      school,
      after: after?._next,
      cancel: cancel,
    );
    if (scope != _recognitionScope(school) ||
        (current.children.isNotEmpty &&
            current.familyAccess?._scope != _familyScope(school))) {
      throw _forbidden;
    }
    return RecognitionChildrenPage._(
      List.unmodifiable(
        current.children.map(
          (row) => RecognitionChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      current.next == null
          ? null
          : RecognitionChildCursor._(scope, current.next!),
    );
  }

  Future<void> _verifyRecognitionAudience(
    SchoolMembership school,
    MemberRecognitionAccess access,
    RecognitionChild? child,
    CancelToken? cancel,
  ) async {
    final scope = access._scope;
    await _recheckRecognitionAccess(
      school,
      access,
      cancel,
      guardian: child != null,
    );
    if (child == null) {
      final learner = await myStudent(school, cancel: cancel);
      if (scope != _recognitionScope(school) ||
          learner._scope != _studentHomeworkScope(school)) {
        throw _forbidden;
      }
      return;
    }
    final links = await myChildren(
      school,
      after: child._before,
      cancel: cancel,
    );
    if (scope != _recognitionScope(school) ||
        links.familyAccess?._scope != _familyScope(school) ||
        !links.children.any((row) => row._studentId == child._student)) {
      throw _forbidden;
    }
  }

  String _memberRecognitionPath(
    SchoolMembership school,
    RecognitionChild? child,
  ) {
    final root = _recognitionRoot(school);
    return child == null ? root : '$root/children/${child._student}';
  }

  Future<MemberRecognitionPage> memberRecognition(
    SchoolMembership school,
    MemberRecognitionAccess access, {
    RecognitionChild? child,
    MemberRecognitionCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _recognitionScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._student != child?._student))) {
      throw _forbidden;
    }
    await _verifyRecognitionAudience(school, access, child, cancel);
    final rows = await _get(
      _memberRecognitionPath(school, child),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => ReleasedHonour._parse(scope, child?._student, row),
    );
    if (scope != _recognitionScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final entry in rows) {
      if (last != null && entry._record.compareTo(last) <= 0) {
        throw _invalid;
      }
      last = entry._record;
    }
    return MemberRecognitionPage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? MemberRecognitionCursor._(scope, child?._student, rows.last._record)
          : null,
    );
  }

  Future<ReleasedHonour> memberRecognitionDetail(
    SchoolMembership school,
    MemberRecognitionAccess access,
    ReleasedHonour selected, {
    RecognitionChild? child,
    CancelToken? cancel,
  }) async {
    final scope = _recognitionScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        selected._scope != scope ||
        selected._student != child?._student) {
      throw _forbidden;
    }
    await _verifyRecognitionAudience(school, access, child, cancel);
    final record = await _getObject(
      '${_memberRecognitionPath(school, child)}/${selected._record}',
      cancel: cancel,
      parse: (row) => ReleasedHonour._parse(scope, child?._student, row),
    );
    if (scope != _recognitionScope(school) || !record._sameRelease(selected)) {
      throw _forbidden;
    }
    return record;
  }
}
