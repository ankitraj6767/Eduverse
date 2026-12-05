part of 'school_directory.dart';

class FamilyHomework {
  const FamilyHomework._(
    this._homeworkId,
    this.classLabel,
    this.section,
    this.subjectLabel,
    this.title,
    this.instructions,
    this.dueOn,
  );

  final String _homeworkId;
  final String classLabel;
  final String section;
  final String subjectLabel;
  final String title;
  final String instructions;
  final DateTime dueOn;

  static FamilyHomework _parse(Map<String, Object?> json) {
    if (json.containsKey('published') && json['published'] != true) {
      throw _invalid;
    }
    return FamilyHomework._(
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
      parse: FamilyHomework._parse,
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
