part of 'school_directory.dart';

class FamilyHomework {
  const FamilyHomework._(
    this._scope,
    this._homeworkId,
    this.classLabel,
    this.section,
    this.subjectLabel,
    this.title,
    this.instructions,
    this.dueOn,
  );

  final _FamilyScope? _scope;
  final String _homeworkId;
  final String classLabel;
  final String section;
  final String subjectLabel;
  final String title;
  final String instructions;
  final DateTime dueOn;

  static FamilyHomework _parse(
    Map<String, Object?> json, {
    _FamilyScope? scope,
  }) {
    if (json.containsKey('published') && json['published'] != true) {
      throw _invalid;
    }
    return FamilyHomework._(
      scope,
      _id(json),
      _field(json, 'classLabel', 100),
      _field(json, 'section', 80),
      _field(json, 'subjectLabel', 100),
      _field(json, 'title', 140),
      _field(json, 'instructions', 4000),
      _date(json, 'dueOn'),
    );
  }
}

class FamilyHomeworkCursor {
  const FamilyHomeworkCursor._(this._scope, this._lastId);
  final _FamilyScope _scope;
  final String _lastId;
}

class FamilyHomeworkPage {
  const FamilyHomeworkPage._(this.assignments, this.next);

  final List<FamilyHomework> assignments;
  final FamilyHomeworkCursor? next;
}

extension FamilyHomeworkDirectory on SchoolDirectory {
  Future<String?> readFamilyHomeworkInstructions(
    SchoolMembership school,
    FamilyAccess family,
    FamilyHomework shown, {
    required CancelToken cancel,
  }) async {
    final scope = _familyScope(school);
    void current() {
      if (cancel.isCancelled) throw _unavailable;
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          family._scope != scope ||
          shown._scope != scope ||
          scope != _familyScope(school)) {
        throw _forbidden;
      }
    }

    current();
    final after = _ownHomeworkPredecessor(shown._homeworkId);
    if (after == null) throw _invalid;
    final fresh = await _read<String?>(
      '/api/v1/schools/${school.id}/my-homework',
      query: {'limit': 1, 'after': after},
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 32 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final list = jsonDecode(raw);
        if (list is! List<Object?> || list.length > 1) throw _invalid;
        if (list.isEmpty) return null;
        final row = list.single;
        if (row is! Map<String, Object?>) throw _invalid;
        // A removed or withdrawn row may leave its successor in this page.
        // That successor does not belong to the selected card.
        final id = _id(row);
        if (id.compareTo(after) <= 0) throw _invalid;
        if (id != shown._homeworkId) return null;
        final exact = FamilyHomework._parse(row, scope: scope);
        if (exact.title != shown.title ||
            exact.classLabel != shown.classLabel ||
            exact.section != shown.section ||
            exact.subjectLabel != shown.subjectLabel ||
            exact.dueOn != shown.dueOn) {
          return null;
        }
        return exact.instructions;
      },
    );
    current();
    return fresh;
  }

  Future<FamilyHomeworkPage> myHomework(
    SchoolMembership school,
    FamilyAccess family, {
    FamilyHomeworkCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _familyScope(school);
    if (family._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final rows = await _get(
      '/api/v1/schools/${school.id}/my-homework',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      requireCompleteResponse: true,
      parse: (row) => FamilyHomework._parse(row, scope: scope),
    );
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    // The server returns an empty list both with no published homework and
    // after the guardian's last linked child is removed. Only the empty path
    // needs a fresh proof to distinguish those cases.
    if (rows.isEmpty) {
      if (_session.protectedReadsSuspended || scope != _familyScope(school)) {
        throw _forbidden;
      }
      final currentFamily = await _readLinkedChildren(
        school,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      if (currentFamily.familyAccess?._scope != scope ||
          scope != _familyScope(school)) {
        throw _forbidden;
      }
    }
    var previous = after?._lastId;
    for (final row in rows) {
      if (previous != null && row._homeworkId.compareTo(previous) <= 0) {
        throw _invalid;
      }
      previous = row._homeworkId;
    }
    return FamilyHomeworkPage._(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? FamilyHomeworkCursor._(scope, rows.last._homeworkId)
          : null,
    );
  }
}
