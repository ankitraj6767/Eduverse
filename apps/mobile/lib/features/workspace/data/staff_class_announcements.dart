part of 'school_directory.dart';

typedef _ClassNoticeScope = (SchoolMembership, AssignedClass);
typedef _ClassNoticeAttempt = (String, String, String, String, int);
typedef StaffClassNoticePage = ({
  List<StaffClassNoticeChoice> drafts,
  StaffClassNoticeCursor? next,
});

const _classNoticePageSize = 12;
const _classNoticeMaxRevision = 9007199254740991;

extension StaffClassNoticeGrant on SchoolMembership {
  bool get canPublishClassNotices =>
      permissions.contains('announcements.manage');
}

final class StaffClassNoticeCursor {
  const StaffClassNoticeCursor._(this._scope, this._id);
  final _ClassNoticeScope _scope;
  final String _id;
}

final class StaffClassNoticeChoice {
  const StaffClassNoticeChoice._(this._scope, this._id, this.title);
  final _ClassNoticeScope _scope;
  final String _id;
  final String title;
}

enum StaffClassNoticeState { draft, published, withdrawn }

final class StaffClassNotice {
  const StaffClassNotice._(
    this._choice,
    this.title,
    this.body,
    this.state,
    this._revision,
    this.firstPublishedAt,
  );

  final StaffClassNoticeChoice _choice;
  final String title;
  final String body;
  final StaffClassNoticeState state;
  final int _revision;
  final DateTime? firstPublishedAt;

  bool _sameDraft(StaffClassNotice current) =>
      state == StaffClassNoticeState.draft &&
      current.state == StaffClassNoticeState.draft &&
      _choice._scope == current._choice._scope &&
      _choice._id == current._choice._id &&
      _revision == current._revision &&
      title == current.title &&
      body == current.body;
}

enum ClassNoticePublicationIssue { stale, alreadyAttempted, unconfirmed }

final class ClassNoticePublicationFailure implements Exception {
  const ClassNoticePublicationFailure(this.issue);
  final ClassNoticePublicationIssue issue;
}

extension StaffClassAnnouncementsDirectory on SchoolDirectory {
  String _staffClassNotices(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/announcements';

  Map<String, Object> _classNoticeQuery(AssignedClass assigned) => {
    'year': assigned.yearId,
    'schoolClass': assigned.classId,
  };

  void _assertClassNoticeScope(
    SchoolMembership school,
    AssignedClass assigned,
    CancelToken cancel,
  ) {
    if (!school.canPublishClassNotices) throw _forbidden;
    _assignedPath(school, assigned);
    if (cancel.isCancelled ||
        _session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn) {
      throw _signedOut;
    }
  }

  Future<Object?> _readStaffClassNotice(
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    required int byteLimit,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireJsonMediaType: true,
    rawJsonByteLimit: byteLimit,
    parse: (body) {
      if (body is! String) throw _invalid;
      return jsonDecode(body);
    },
  );

  Future<void> _proveClassNoticeAuthor(
    SchoolMembership school,
    AssignedClass assigned,
    CancelToken cancel,
  ) async {
    _assertClassNoticeScope(school, assigned, cancel);
    final schools = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    );
    if (!schools.any(
      (entry) =>
          entry.id == school.id &&
          entry.displayName == school.displayName &&
          entry.canPublishClassNotices,
    )) {
      throw _forbidden;
    }
    final classes = await _readAssignedClasses(
      school,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    if (!classes.any(
      (entry) =>
          entry.yearId == assigned.yearId &&
          entry.classId == assigned.classId &&
          entry.label == assigned.label &&
          entry.section == assigned.section &&
          entry.yearLabel == assigned.yearLabel,
    )) {
      throw _forbidden;
    }
    final caps = _classNoticeObject(
      await _readStaffClassNotice(
        '${_staffClassNotices(school)}/capabilities',
        cancel,
        byteLimit: 1024,
      ),
      const {'canRead', 'canManage', 'schoolWideManage'},
    );
    if (caps['canRead'] is! bool ||
        caps['canManage'] is! bool ||
        caps['schoolWideManage'] is! bool) {
      throw _invalid;
    }
    if (caps['canRead'] != true || caps['canManage'] != true) throw _forbidden;
    _assertClassNoticeScope(school, assigned, cancel);
  }

  Future<StaffClassNoticePage> staffClassNoticeDrafts(
    SchoolMembership school,
    AssignedClass assigned, {
    StaffClassNoticeCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = (school, assigned);
    if (after != null && after._scope != scope) throw _forbidden;
    await _proveClassNoticeAuthor(school, assigned, cancel);
    final raw = await _readStaffClassNotice(
      _staffClassNotices(school),
      cancel,
      query: {
        ..._classNoticeQuery(assigned),
        'limit': _classNoticePageSize,
        'after': ?after?._id,
      },
      byteLimit: 640 * 1024,
    );
    if (raw is! List<Object?> || raw.length > _classNoticePageSize) {
      throw _invalid;
    }
    var last = after?._id;
    final drafts = <StaffClassNoticeChoice>[];
    for (final row in raw) {
      final notice = _parseStaffClassNotice(row, scope);
      final id = notice._choice._id;
      if (last != null && id.compareTo(last) <= 0) throw _invalid;
      last = id;
      if (notice.state == StaffClassNoticeState.draft) {
        drafts.add(notice._choice);
      }
    }
    await _proveClassNoticeAuthor(school, assigned, cancel);
    return (
      drafts: List<StaffClassNoticeChoice>.unmodifiable(drafts),
      next: raw.length == _classNoticePageSize
          ? StaffClassNoticeCursor._(scope, last!)
          : null,
    );
  }

  Future<StaffClassNotice> checkStaffClassNotice(
    SchoolMembership school,
    AssignedClass assigned,
    StaffClassNoticeChoice choice, {
    required CancelToken cancel,
  }) async {
    final scope = (school, assigned);
    if (choice._scope != scope) throw _forbidden;
    await _proveClassNoticeAuthor(school, assigned, cancel);
    final raw = await _readStaffClassNotice(
      '${_staffClassNotices(school)}/${choice._id}',
      cancel,
      query: _classNoticeQuery(assigned),
      byteLimit: 48 * 1024 + 2048,
    );
    final notice = _parseStaffClassNotice(raw, scope, exact: choice._id);
    await _proveClassNoticeAuthor(school, assigned, cancel);
    return notice;
  }

  _ClassNoticeAttempt _classNoticeAttempt(
    SchoolMembership school,
    AssignedClass assigned,
    StaffClassNotice notice,
  ) => (
    school.id,
    assigned.yearId,
    assigned.classId,
    notice._choice._id,
    notice._revision,
  );

  bool canOfferStaffClassPublication(
    SchoolMembership school,
    AssignedClass assigned,
    StaffClassNotice notice,
  ) =>
      notice._choice._scope == (school, assigned) &&
      notice.state == StaffClassNoticeState.draft &&
      notice._revision < _classNoticeMaxRevision &&
      (_classNoticeAttemptGeneration != _session.generation ||
          !_classNoticeAttempts.contains(
            _classNoticeAttempt(school, assigned, notice),
          ));

  Future<void> publishReviewedStaffClassNotice(
    SchoolMembership school,
    AssignedClass assigned,
    StaffClassNotice reviewed, {
    required CancelToken cancel,
  }) async {
    if (reviewed._choice._scope != (school, assigned)) throw _forbidden;
    const alreadyAttempted = ClassNoticePublicationFailure(
      ClassNoticePublicationIssue.alreadyAttempted,
    );
    const stale = ClassNoticePublicationFailure(
      ClassNoticePublicationIssue.stale,
    );
    const unconfirmed = ClassNoticePublicationFailure(
      ClassNoticePublicationIssue.unconfirmed,
    );
    if (!canOfferStaffClassPublication(school, assigned, reviewed)) {
      throw alreadyAttempted;
    }

    final before = await checkStaffClassNotice(
      school,
      assigned,
      reviewed._choice,
      cancel: cancel,
    );
    if (!reviewed._sameDraft(before)) throw stale;
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    _assertClassNoticeScope(school, assigned, cancel);
    if (!_session.isCurrent(lease)) throw _signedOut;

    // Reserve before the first actual send. Navigation, lost responses and
    // duplicate taps cannot resend this revision in this account session.
    if (_classNoticeAttemptGeneration != _session.generation) {
      _classNoticeAttempts.clear();
      _classNoticeAttemptGeneration = _session.generation;
    }
    final attempt = _classNoticeAttempt(school, assigned, reviewed);
    if (!_classNoticeAttempts.add(attempt)) throw alreadyAttempted;
    try {
      final reply = await _dio.put<Object?>(
        '${_staffClassNotices(school)}/${reviewed._choice._id}/publication',
        queryParameters: _classNoticeQuery(assigned),
        data: {'state': 'PUBLISHED', 'expectedRevision': reviewed._revision},
        cancelToken: cancel,
        options: Options(
          contentType: Headers.jsonContentType,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (code) => code == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      _assertClassNoticeScope(school, assigned, cancel);
      if (!_session.isCurrent(lease) || !_wholeClassNoticePublication(reply)) {
        throw unconfirmed;
      }
      final confirmed = _parseStaffClassNotice(
        reply.data,
        (school, assigned),
        exact: reviewed._choice._id,
      );
      if (confirmed.state != StaffClassNoticeState.published ||
          confirmed._revision != reviewed._revision + 1 ||
          confirmed.title != reviewed.title ||
          confirmed.body != reviewed.body) {
        throw unconfirmed;
      }
      await _proveClassNoticeAuthor(school, assigned, cancel);
    } on DioException catch (error) {
      if (cancel.isCancelled || !_session.isCurrent(lease)) throw unconfirmed;
      throw switch (error.response?.statusCode) {
        400 || 409 => stale,
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => unconfirmed,
      };
    } catch (_) {
      // A malformed or interrupted success is not evidence that no write ran.
      // The caller may only recheck the same exact record, never retry the PUT.
      throw unconfirmed;
    }
  }
}

bool _wholeClassNoticePublication(Response<Object?> reply) {
  if (reply.statusCode != 200 ||
      reply.headers.map.keys.any(
        (name) => name.toLowerCase() == 'content-range',
      )) {
    return false;
  }
  final mediaTypes = reply.headers.map.entries
      .where((row) => row.key.toLowerCase() == 'content-type')
      .expand((row) => row.value)
      .toList(growable: false);
  if (mediaTypes.length != 1 ||
      mediaTypes.single.split(';').first.trim().toLowerCase() !=
          Headers.jsonContentType) {
    return false;
  }
  final directives = reply.headers.map.entries
      .where((row) => row.key.toLowerCase() == 'cache-control')
      .expand((row) => row.value)
      .expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase())
      .toSet();
  const allowed = {
    'no-store',
    'private',
    'no-cache',
    'max-age=0',
    'must-revalidate',
  };
  return directives.contains('no-store') && directives.every(allowed.contains);
}

Map<String, Object?> _classNoticeObject(Object? raw, Set<String> keys) {
  if (raw is! Map<String, Object?> ||
      raw.length != keys.length ||
      !keys.every(raw.containsKey)) {
    throw _invalid;
  }
  return raw;
}

StaffClassNotice _parseStaffClassNotice(
  Object? raw,
  _ClassNoticeScope scope, {
  String? exact,
}) {
  final row = _classNoticeObject(raw, const {
    'id',
    'yearId',
    'classId',
    'title',
    'body',
    'state',
    'revision',
    'publishedAt',
  });
  final id = _id(row);
  final assigned = scope.$2;
  final title = _field(row, 'title', 160);
  final body = _field(row, 'body', 8000);
  final revision = row['revision'];
  if ((exact != null && exact != id) ||
      _id(row, 'yearId') != assigned.yearId ||
      _id(row, 'classId') != assigned.classId ||
      _noticeTitleControls.hasMatch(title) ||
      _noticeBodyControls.hasMatch(body) ||
      revision is! int ||
      revision < 0 ||
      revision > _classNoticeMaxRevision) {
    throw _invalid;
  }
  final state = switch (row['state']) {
    'DRAFT' => StaffClassNoticeState.draft,
    'PUBLISHED' => StaffClassNoticeState.published,
    'WITHDRAWN' => StaffClassNoticeState.withdrawn,
    _ => throw _invalid,
  };
  DateTime? firstPublishedAt;
  if (state == StaffClassNoticeState.draft) {
    if (row['publishedAt'] != null) throw _invalid;
  } else {
    firstPublishedAt = _directoryInstant(row, 'publishedAt');
  }
  return StaffClassNotice._(
    StaffClassNoticeChoice._(scope, id, title),
    title,
    body,
    state,
    revision,
    firstPublishedAt,
  );
}
