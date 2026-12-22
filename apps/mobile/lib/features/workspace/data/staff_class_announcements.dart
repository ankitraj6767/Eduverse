part of 'school_directory.dart';

typedef _ClassNoticeScope = (SchoolMembership, AssignedClass);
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
  const StaffClassNoticeCursor._(this._scope, this._id, this._published);
  final bool _published;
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
  StaffClassNotice._(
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
  Object? _epoch;

  bool _samePublished(StaffClassNotice current) =>
      state == StaffClassNoticeState.published && current.state == state &&
      _choice._scope == current._choice._scope && _choice._id == current._choice._id &&
      _revision == current._revision && title == current.title && body == current.body &&
      firstPublishedAt == current.firstPublishedAt;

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

enum ClassNoticeWithdrawalOutcome { notSent, uncertain, recorded, observed }

final class _ClassNoticeActionFence {
  _ClassNoticeActionFence(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(StaffClassNoticeChoice choice) {
    final (school, assigned) = choice._scope;
    return Object.hash(salt, school.id, assigned.yearId, assigned.classId, choice._id);
  }
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object? epoch) {
    if (epoch == null || !identical(epochs[key], epoch) || pending.containsKey(key)) return null;
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(pending[key], owner)) pending.remove(key);
  }
}
final _classNoticeFences = Expando<_ClassNoticeActionFence>();
final _classNoticeOwners = Expando<Object>();

Map<String, Object?> _strictClassNoticeWire(_StaffCategoryWire wire) {
  final nil = Object();
  final row = wire._object(8, (key) => switch (key) {
    'id' || 'yearId' || 'classId' || 'title' || 'body' || 'state' => wire._string(),
    'revision' => wire._revision(),
    'publishedAt' => _nullableNoticeInstant(wire, nil),
    _ => throw _invalid,
  });
  return {...row, if (identical(row['publishedAt'], nil)) 'publishedAt': null};
}
Object _nullableNoticeInstant(_StaffCategoryWire wire, Object nil) {
  wire._space();
  if (wire._wire.startsWith('null', wire._at)) {
    wire._at += 4;
    return nil;
  }
  return wire._string();
}
Object _readClassNoticeStrictly(String raw, {required bool list}) {
  final wire = _StaffCategoryWire(raw);
  if (!list) {
    final row = _strictClassNoticeWire(wire);
    wire._end();
    return row;
  }
  final rows = <Object?>[];
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (rows.length >= _classNoticePageSize) throw _invalid;
      rows.add(_strictClassNoticeWire(wire));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return rows;
}

extension StaffClassAnnouncementsDirectory on SchoolDirectory {
  _ClassNoticeActionFence _classNoticeFence() {
    var fence = _classNoticeFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ClassNoticeActionFence(_session.generation);
      _classNoticeFences[this] = fence;
    }
    return fence;
  }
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
    bool strict = false,
    bool list = false,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireJsonMediaType: true,
    requireExactUtf8JsonMediaType: strict,
    rawJsonByteLimit: byteLimit,
    parse: (body) {
      if (body is! String) throw _invalid;
      return strict ? _readClassNoticeStrictly(body, list: list) : jsonDecode(body);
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
    bool published = false,
    required CancelToken cancel,
  }) async {
    final scope = (school, assigned);
    if (after != null && (after._scope != scope || after._published != published)) throw _forbidden;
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
      strict: true,
      list: true,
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
      if (notice.state == (published ? StaffClassNoticeState.published : StaffClassNoticeState.draft)) {
        drafts.add(notice._choice);
      }
    }
    await _proveClassNoticeAuthor(school, assigned, cancel);
    return (
      drafts: List<StaffClassNoticeChoice>.unmodifiable(drafts),
      next: raw.length == _classNoticePageSize
          ? StaffClassNoticeCursor._(scope, last!, published)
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
    final fence = _classNoticeFence(), key = fence.key(choice), epoch = fence.epoch(key);
    await _proveClassNoticeAuthor(school, assigned, cancel);
    final raw = await _readStaffClassNotice(
      '${_staffClassNotices(school)}/${choice._id}',
      cancel,
      query: _classNoticeQuery(assigned),
      byteLimit: 48 * 1024 + 2048,
      strict: true,
    );
    final notice = _parseStaffClassNotice(raw, scope, exact: choice._id);
    await _proveClassNoticeAuthor(school, assigned, cancel);
    if (identical(fence.epoch(key), epoch) && !fence.pending.containsKey(key)) notice._epoch = epoch;
    return notice;
  }

  bool _canOfferNoticeAction(SchoolMembership school, AssignedClass assigned, StaffClassNotice notice,
      StaffClassNoticeState state) {
    if (notice._choice._scope != (school, assigned) || notice.state != state ||
        notice._revision >= _classNoticeMaxRevision || notice._epoch == null) {
      return false;
    }
    try {
      _assertClassNoticeScope(school, assigned, CancelToken());
    } on DirectoryFailure {
      return false;
    }
    final fence = _classNoticeFence(), key = fence.key(notice._choice);
    return identical(fence.epochs[key], notice._epoch) && !fence.pending.containsKey(key);
  }
  bool canOfferStaffClassPublication(SchoolMembership school, AssignedClass assigned, StaffClassNotice notice) =>
      _canOfferNoticeAction(school, assigned, notice, StaffClassNoticeState.draft);
  bool canOfferStaffClassWithdrawal(SchoolMembership school, AssignedClass assigned, StaffClassNotice notice) =>
      _canOfferNoticeAction(school, assigned, notice, StaffClassNoticeState.published);

  bool _matchesNoticeAction(StaffClassNotice reviewed, StaffClassNotice current, {required bool withdraw}) =>
      current._choice._scope == reviewed._choice._scope && current._choice._id == reviewed._choice._id &&
      current._revision == reviewed._revision + 1 && current.title == reviewed.title && current.body == reviewed.body &&
      current.state == (withdraw ? StaffClassNoticeState.withdrawn : StaffClassNoticeState.published) &&
      current.firstPublishedAt != null && (!withdraw || current.firstPublishedAt == reviewed.firstPublishedAt);

  /// Explicit matching current observation; never attribution to a lost request.
  Future<StaffClassNotice> checkClassNoticeAfterPublication(SchoolMembership school, AssignedClass assigned,
      StaffClassNotice reviewed, {required CancelToken cancel}) async {
    final current = await checkStaffClassNotice(school, assigned, reviewed._choice, cancel: cancel);
    final owner = _classNoticeOwners[reviewed];
    if (owner != null && _matchesNoticeAction(reviewed, current, withdraw: false)) {
      final fence = _classNoticeFence(), key = fence.key(reviewed._choice);
      fence.finish(key, owner);
      if (!fence.pending.containsKey(key)) current._epoch = fence.epoch(key);
    }
    return current;
  }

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

    final fence = _classNoticeFence(), key = fence.key(reviewed._choice);
    final owner = fence.claim(key, reviewed._epoch);
    if (owner == null) throw alreadyAttempted;
    _classNoticeOwners[reviewed] = owner;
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
      final current = await checkStaffClassNotice(school, assigned, reviewed._choice, cancel: cancel);
      if (!_matchesNoticeAction(reviewed, current, withdraw: false) ||
          current.firstPublishedAt != confirmed.firstPublishedAt) {
        throw unconfirmed;
      }
      fence.finish(key, owner);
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

  Future<ClassNoticeWithdrawalOutcome> withdrawReviewedStaffClassNotice(
    SchoolMembership school, AssignedClass assigned, StaffClassNotice reviewed,
    {required CancelToken cancel}
  ) async {
    if (!canOfferStaffClassWithdrawal(school, assigned, reviewed)) return ClassNoticeWithdrawalOutcome.notSent;
    var sent = false;
    try {
      final before = await checkStaffClassNotice(school, assigned, reviewed._choice, cancel: cancel);
      if (!reviewed._samePublished(before)) return ClassNoticeWithdrawalOutcome.notSent;
      return await _withStaffFollowupTransport(cancel, (request) async {
        final lease = await _session.access();
        void live() {
          _assertClassNoticeScope(school, assigned, cancel);
          _assertClassNoticeScope(school, assigned, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }
        live();
        final fence = _classNoticeFence(), key = fence.key(reviewed._choice);
        final owner = fence.claim(key, reviewed._epoch);
        if (owner == null) return ClassNoticeWithdrawalOutcome.notSent;
        _classNoticeOwners[reviewed] = owner;
        sent = true;
        final response = await _dio.put<ResponseBody>(
          '${_staffClassNotices(school)}/${reviewed._choice._id}/publication',
          queryParameters: _classNoticeQuery(assigned),
          data: {'state': 'WITHDRAWN', 'expectedRevision': reviewed._revision},
          cancelToken: request, options: Options(followRedirects: false,
            responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}),
        );
        live();
        final body = response.data;
        if (response.statusCode != 200 || body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 48 * 1024 + 2048, ensureCurrent: live, abort: request.cancel);
        final length = response.headers.value('content-length');
        if (length != null && response.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        final receipt = _parseStaffClassNotice(_readClassNoticeStrictly(raw, list: false),
            (school, assigned), exact: reviewed._choice._id);
        if (!_matchesNoticeAction(reviewed, receipt, withdraw: true)) throw _invalid;
        final current = await checkStaffClassNotice(school, assigned, reviewed._choice, cancel: request);
        if (!_matchesNoticeAction(reviewed, current, withdraw: true)) throw _invalid;
        live();
        fence.finish(key, owner);
        return ClassNoticeWithdrawalOutcome.recorded;
      });
    } catch (_) {
      return sent ? ClassNoticeWithdrawalOutcome.uncertain : ClassNoticeWithdrawalOutcome.notSent;
    }
  }

  Future<ClassNoticeWithdrawalOutcome> checkReviewedStaffClassWithdrawal(
    SchoolMembership school, AssignedClass assigned, StaffClassNotice reviewed,
    {required CancelToken cancel}
  ) async {
    final owner = _classNoticeOwners[reviewed];
    if (owner == null || reviewed.state != StaffClassNoticeState.published) return ClassNoticeWithdrawalOutcome.uncertain;
    try {
      final current = await checkStaffClassNotice(school, assigned, reviewed._choice, cancel: cancel);
      if (!_matchesNoticeAction(reviewed, current, withdraw: true)) return ClassNoticeWithdrawalOutcome.uncertain;
      final fence = _classNoticeFence();
      fence.finish(fence.key(reviewed._choice), owner);
      return ClassNoticeWithdrawalOutcome.observed;
    } catch (_) {
      return ClassNoticeWithdrawalOutcome.uncertain;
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
