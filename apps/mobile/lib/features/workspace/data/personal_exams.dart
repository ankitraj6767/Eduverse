part of 'school_directory.dart';

typedef _PersonalExamScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

enum _ExamAudience { student, guardian }

class PersonalExam {
  const PersonalExam._(
    this._examId,
    this.classLabel,
    this.section,
    this.subjectLabel,
    this.title,
    this.examOn,
    this.startsAt,
    this.endsAt,
    this.room,
    this.resultSelection,
    this.guardianResultSelection,
  );

  final String _examId;
  final String classLabel;
  final String section;
  final String subjectLabel;
  final String title;
  final DateTime examOn;
  final String startsAt;
  final String endsAt;
  final String? room;
  final ExamResultSelection? resultSelection;
  final GuardianExamSelection? guardianResultSelection;

  static PersonalExam _parse(
    Map<String, Object?> data,
    _PersonalExamScope scope,
    _ExamAudience audience,
    PersonalExamCursor? after,
  ) {
    final start = _clock(data, 'startsAt');
    final end = _clock(data, 'endsAt');
    final room = data['room'];
    if (start.compareTo(end) >= 0 ||
        !data.containsKey('room') ||
        (room != null &&
            (room is! String || room.trim().isEmpty || room.length > 100)) ||
        (data.containsKey('state') && data['state'] != 'PUBLISHED')) {
      throw _invalid;
    }
    final id = _id(data);
    final title = _field(data, 'title', 140);
    return PersonalExam._(
      id,
      _field(data, 'classLabel', 100),
      _field(data, 'section', 80),
      _field(data, 'subjectLabel', 100),
      title,
      _date(data, 'examOn'),
      start,
      end,
      room as String?,
      audience == _ExamAudience.student
          ? ExamResultSelection._(scope, id, title)
          : null,
      audience == _ExamAudience.guardian
          ? GuardianExamSelection._(scope, id, title, after)
          : null,
    );
  }
}

class PersonalExamCursor {
  const PersonalExamCursor._(this._scope, this._audience, this._lastId);
  final _PersonalExamScope _scope;
  final _ExamAudience _audience;
  final String _lastId;
}

class PersonalExamsPage {
  const PersonalExamsPage._(this.exams, this.next, this.sourcePageCursor);

  final List<PersonalExam> exams;
  final PersonalExamCursor? next;
  // Navigation only; the role and cursor are reverified on a fresh read.
  final PersonalExamCursor? sourcePageCursor;
}

extension PersonalExamsDirectory on SchoolDirectory {
  _PersonalExamScope _personalExamScope(SchoolMembership school) => (
    _personalExamAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<PersonalExamsPage> myExams(
    SchoolMembership school, {
    PersonalExamCursor? after,
    FamilyAccess? asGuardian,
    bool requireStudent = false,
    bool requireGuardian = false,
    CancelToken? cancel,
  }) async {
    final scope = _personalExamScope(school);
    if ((after != null && after._scope != scope) ||
        (requireStudent && (asGuardian != null || requireGuardian))) {
      throw _forbidden;
    }
    final _ExamAudience audience;
    if (asGuardian != null) {
      if (asGuardian._scope != _familyScope(school)) throw _forbidden;
      await _requireExamGuardian(school, cancel: cancel);
      audience = _ExamAudience.guardian;
    } else if (requireGuardian) {
      await _requireExamGuardian(school, cancel: cancel);
      audience = _ExamAudience.guardian;
    } else {
      final student = await _readMyStudent(
        school,
        cancel: cancel,
        allowUnlinked: true,
      );
      if (scope != _personalExamScope(school)) throw _forbidden;
      if (student != null) {
        if (student._scope != _studentHomeworkScope(school)) throw _forbidden;
        audience = _ExamAudience.student;
      } else {
        if (requireStudent) throw _forbidden;
        await _requireExamGuardian(school, cancel: cancel);
        audience = _ExamAudience.guardian;
      }
    }
    return _readPersonalExamPage(
      school,
      scope,
      audience,
      after: after,
      cancel: cancel,
    );
  }

  Future<void> _requireExamGuardian(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final family = (await myChildren(school, cancel: cancel)).familyAccess;
    if (family == null || family._scope != _familyScope(school)) {
      throw _forbidden;
    }
  }

  Future<PersonalExamsPage> _readPersonalExamPage(
    SchoolMembership school,
    _PersonalExamScope scope,
    _ExamAudience audience, {
    PersonalExamCursor? after,
    CancelToken? cancel,
  }) async {
    if (scope != _personalExamScope(school) ||
        (after != null &&
            (after._scope != scope || after._audience != audience))) {
      throw _forbidden;
    }
    final rows = await _get(
      '/api/v1/schools/${school.id}/my-exams',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      // A partial or in-progress reply cannot establish a schedule page,
      // including a genuinely empty page or a cursor for the next page.
      requireCompleteResponse: true,
      parse: (data) => PersonalExam._parse(data, scope, audience, after),
    );
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._lastId;
    for (final row in rows) {
      if (previous != null && row._examId.compareTo(previous) <= 0) {
        throw _invalid;
      }
      previous = row._examId;
    }
    final ordered = rows.toList()
      ..sort((a, b) {
        final date = a.examOn.compareTo(b.examOn);
        if (date != 0) return date;
        final time = a.startsAt.compareTo(b.startsAt);
        return time == 0 ? a._examId.compareTo(b._examId) : time;
      });
    return PersonalExamsPage._(
      List.unmodifiable(ordered),
      rows.length == SchoolDirectory.pageSize
          ? PersonalExamCursor._(scope, audience, rows.last._examId)
          : null,
      after,
    );
  }
}
