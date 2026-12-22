part of 'school_directory.dart';

extension StaffSchoolNoticeDraftGrant on SchoolMembership {
  bool get canEditSchoolNoticeDraft =>
      permissions.contains('announcements.manage') &&
      permissions.contains('schools.modules.manage');
}

typedef _SchoolNoticeDraftScope = (SchoolDirectory, String, int, int);
typedef _SchoolNoticeText = (String, String);

final class StaffSchoolNoticeDraft {
  const StaffSchoolNoticeDraft._(
    this._scope,
    this._id,
    this._revision,
    this._text,
  );
  final _SchoolNoticeDraftScope _scope;
  final String _id;
  final int _revision;
  final _SchoolNoticeText _text;

  String get title => _text.$1;
  String get body => _text.$2;

  bool _same(StaffSchoolNoticeDraft other) =>
      _scope == other._scope &&
      _id == other._id &&
      _revision == other._revision &&
      _text == other._text;
}

final class ReviewedSchoolNoticeDraft {
  ReviewedSchoolNoticeDraft._(this._original, this._text, this._epoch);
  final StaffSchoolNoticeDraft _original;
  final _SchoolNoticeText _text;
  final Object _epoch;
  Object? _owner;
  bool _started = false, _sent = false;

  String get title => _text.$1;
  String get body => _text.$2;
}

enum SchoolNoticeDraftOutcome { notSent, denied, unconfirmed, saved, observed }

final class _SchoolNoticeDraftAttempts {
  _SchoolNoticeDraftAttempts(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(String school, String id) => Object.hash(salt, school, id);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object before) {
    if (!identical(epochs[key], before) || pending.containsKey(key)) return null;
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(pending[key], owner)) pending.remove(key);
  }
}

final class ReviewedSchoolNoticePublication {
  ReviewedSchoolNoticePublication._(this._draft, this._epoch);
  final StaffSchoolNoticeDraft _draft;
  final Object _epoch;
  Object? _owner;
  bool _started = false, _sent = false;

  String get title => _draft.title;
  String get body => _draft.body;
}

enum SchoolNoticePublicationOutcome {
  notSent,
  denied,
  unconfirmed,
  published,
  observed,
}

typedef SchoolNoticePublicationResult = ({
  SchoolNoticePublicationOutcome outcome,
  DateTime? publishedAt,
});

SchoolNoticePublicationResult _noSchoolNoticePublicationTime(
  SchoolNoticePublicationOutcome outcome,
) => (outcome: outcome, publishedAt: null);

final _schoolNoticeDraftAttempts = Expando<_SchoolNoticeDraftAttempts>();

extension StaffSchoolNoticeDraftDirectory on SchoolDirectory {
  _SchoolNoticeDraftAttempts _schoolNoticeActions() {
    var attempts = _schoolNoticeDraftAttempts[this];
    if (attempts == null || attempts.generation != _session.generation) {
      attempts = _SchoolNoticeDraftAttempts(_session.generation);
      _schoolNoticeDraftAttempts[this] = attempts;
    }
    return attempts;
  }
  Object _noticeReviewEpoch(String school, String notice) {
    final attempts = _schoolNoticeActions(), key = attempts.key(school, notice);
    final epoch = attempts.epoch(key);
    if (epoch == null || attempts.pending.containsKey(key)) throw _forbidden;
    return epoch;
  }
  void _finishNoticeAction(String school, String notice, Object? owner) {
    if (owner == null) return;
    final attempts = _schoolNoticeActions();
    attempts.finish(attempts.key(school, notice), owner);
  }

  _SchoolNoticeDraftScope _schoolNoticeDraftScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  String _schoolNoticeDraftRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/announcements';

  void _assertSchoolNoticeDraft(
    SchoolMembership school,
    _SchoolNoticeDraftScope scope,
    CancelToken request,
  ) {
    if (request.isCancelled) throw _unavailable;
    if (!school.canEditSchoolNoticeDraft ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        scope != _schoolNoticeDraftScope(school)) {
      throw _forbidden;
    }
  }

  Future<T> _readSchoolNoticeDraftWire<T>(
    String path,
    CancelToken request,
    T Function(_StaffCategoryWire) parse, {
    int maxBytes = 64 * 1024,
  }) => _read(
    path,
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: maxBytes,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final result = parse(wire);
      wire._end();
      return result;
    },
  );

  Future<void> _proveSchoolNoticeDraft(
    SchoolMembership school,
    _SchoolNoticeDraftScope scope,
    CancelToken request,
  ) async {
    _assertSchoolNoticeDraft(school, scope, request);
    final members = (await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((entry) => entry.id == school.id);
    if (members.length != 1 || !members.single.canEditSchoolNoticeDraft) {
      throw _forbidden;
    }
    final canEdit = await _readSchoolNoticeDraftWire(
      '${_schoolNoticeDraftRoot(school)}/capabilities',
      request,
      (wire) {
        final caps = wire._object(
          3,
          (key) => switch (key) {
            'canRead' || 'canManage' || 'schoolWideManage' => wire._boolean(),
            _ => throw _invalid,
          },
        );
        return caps['canRead'] == true &&
            caps['canManage'] == true &&
            caps['schoolWideManage'] == true;
      },
      maxBytes: 1024,
    );
    _assertSchoolNoticeDraft(school, scope, request);
    if (!canEdit) throw _forbidden;
  }

  StaffSchoolNoticeDraft _parseSchoolNoticeDraft(
    _StaffCategoryWire wire,
    _SchoolNoticeDraftScope scope,
    String id,
  ) {
    final row = wire._object(
      8,
      (key) => switch (key) {
        'id' || 'title' || 'body' || 'state' => wire._string(),
        'yearId' ||
        'classId' ||
        'publishedAt' => wire._staffClaimOptionalString(),
        'revision' => wire._revision(),
        _ => throw _invalid,
      },
    );
    final title = _field(row, 'title', 160);
    final body = _field(row, 'body', 8000);
    if (_id(row) != id ||
        row['state'] != 'DRAFT' ||
        !identical(row['yearId'], _staffClaimNull) ||
        !identical(row['classId'], _staffClaimNull) ||
        !identical(row['publishedAt'], _staffClaimNull) ||
        _noticeTitleControls.hasMatch(title) ||
        _noticeBodyControls.hasMatch(body)) {
      throw _invalid;
    }
    return StaffSchoolNoticeDraft._(scope, id, row['revision'] as int, (
      title,
      body,
    ));
  }

  Future<StaffSchoolNoticeDraft> _readSchoolNoticeDraft(
    SchoolMembership school,
    _SchoolNoticeDraftScope scope,
    String id,
    CancelToken request,
  ) async {
    await _proveSchoolNoticeDraft(school, scope, request);
    final draft = await _readSchoolNoticeDraftWire(
      '${_schoolNoticeDraftRoot(school)}/$id',
      request,
      (wire) => _parseSchoolNoticeDraft(wire, scope, id),
    );
    await _proveSchoolNoticeDraft(school, scope, request);
    return draft;
  }

  Future<StaffSchoolNoticeDraft> openKnownSchoolNoticeDraft(
    SchoolMembership school,
    String reference, {
    required CancelToken cancel,
  }) async {
    final id = reference.trim().toLowerCase();
    if (id.length != 36 || !_uuid.hasMatch(id)) throw _invalid;
    final scope = _schoolNoticeDraftScope(school);
    final draft = await _withStaffFollowupTransport(
      cancel,
      (request) => _readSchoolNoticeDraft(school, scope, id, request),
    );
    _assertSchoolNoticeDraft(school, scope, cancel);
    return draft;
  }

  Future<ReviewedSchoolNoticeDraft> reviewSchoolNoticeDraftEdit(
    SchoolMembership school,
    StaffSchoolNoticeDraft draft,
    String title,
    String body, {
    required CancelToken cancel,
  }) async {
    final desired = (title.trim(), body.trim());
    if (title.length > 160 ||
        body.length > 8000 ||
        desired.$1.isEmpty ||
        desired.$2.isEmpty ||
        _noticeTitleControls.hasMatch(desired.$1) ||
        _noticeBodyControls.hasMatch(desired.$2) ||
        desired == draft._text ||
        draft._revision >= _classNoticeMaxRevision) {
      throw _invalid;
    }
    final epoch = _noticeReviewEpoch(school.id, draft._id);
    final fresh = await _withStaffFollowupTransport(
      cancel,
      (request) =>
          _readSchoolNoticeDraft(school, draft._scope, draft._id, request),
    );
    _assertSchoolNoticeDraft(school, draft._scope, cancel);
    if (!fresh._same(draft) || !identical(_noticeReviewEpoch(school.id, draft._id), epoch)) throw _invalid;
    return ReviewedSchoolNoticeDraft._(draft, desired, epoch);
  }

  bool _matchesSchoolNoticeDraft(
    ReviewedSchoolNoticeDraft review,
    StaffSchoolNoticeDraft actual,
  ) =>
      actual._scope == review._original._scope &&
      actual._id == review._original._id &&
      actual._revision == review._original._revision + 1 &&
      actual._text == review._text;

  Future<SchoolNoticeDraftOutcome> saveReviewedSchoolNoticeDraft(
    SchoolMembership school,
    ReviewedSchoolNoticeDraft reviewed, {
    required CancelToken cancel,
  }) async {
    if (reviewed._started) {
      return reviewed._sent
          ? SchoolNoticeDraftOutcome.unconfirmed
          : SchoolNoticeDraftOutcome.notSent;
    }
    reviewed._started = true;
    final target = reviewed._original;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final current = await _readSchoolNoticeDraft(
          school,
          target._scope,
          target._id,
          request,
        );
        if (!current._same(target)) return SchoolNoticeDraftOutcome.notSent;
        final lease = await _session.access();
        void live() {
          _assertSchoolNoticeDraft(school, target._scope, cancel);
          _assertSchoolNoticeDraft(school, target._scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        final attempts = _schoolNoticeActions();
        final owner = attempts.claim(attempts.key(school.id, target._id), reviewed._epoch);
        if (owner == null) return SchoolNoticeDraftOutcome.notSent;
        reviewed._owner = owner;
        reviewed._sent = true;
        final reply = await _dio.put<ResponseBody>(
          '${_schoolNoticeDraftRoot(school)}/${target._id}/draft',
          data: {
            'title': reviewed.title,
            'body': reviewed.body,
            'expectedRevision': target._revision,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        live();
        final body = reply.data;
        if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 64 * 1024,
          ensureCurrent: live,
          abort: request.cancel,
        );
        final wire = _StaffCategoryWire(raw);
        final receipt = _parseSchoolNoticeDraft(
          wire,
          target._scope,
          target._id,
        );
        wire._end();
        if (!_matchesSchoolNoticeDraft(reviewed, receipt) ||
            !_matchesSchoolNoticeDraft(
              reviewed,
              await _readSchoolNoticeDraft(
                school,
                target._scope,
                target._id,
                request,
              ),
            )) {
          throw _invalid;
        }
        live();
        _finishNoticeAction(school.id, target._id, reviewed._owner);
        return SchoolNoticeDraftOutcome.saved;
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return SchoolNoticeDraftOutcome.denied;
      }
      return reviewed._sent
          ? SchoolNoticeDraftOutcome.unconfirmed
          : SchoolNoticeDraftOutcome.notSent;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        return SchoolNoticeDraftOutcome.denied;
      }
      return reviewed._sent
          ? SchoolNoticeDraftOutcome.unconfirmed
          : SchoolNoticeDraftOutcome.notSent;
    } catch (_) {
      return reviewed._sent
          ? SchoolNoticeDraftOutcome.unconfirmed
          : SchoolNoticeDraftOutcome.notSent;
    }
  }

  Future<SchoolNoticeDraftOutcome> checkReviewedSchoolNoticeDraft(
    SchoolMembership school,
    ReviewedSchoolNoticeDraft reviewed, {
    required CancelToken cancel,
  }) async {
    if (!reviewed._sent) return SchoolNoticeDraftOutcome.notSent;
    final target = reviewed._original;
    try {
      final found = await _withStaffFollowupTransport(
        cancel,
        (request) =>
            _readSchoolNoticeDraft(school, target._scope, target._id, request),
      );
      _assertSchoolNoticeDraft(school, target._scope, cancel);
      if (!_matchesSchoolNoticeDraft(reviewed, found)) return SchoolNoticeDraftOutcome.unconfirmed;
      _finishNoticeAction(school.id, target._id, reviewed._owner);
      return SchoolNoticeDraftOutcome.observed;
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return SchoolNoticeDraftOutcome.denied;
      }
      return SchoolNoticeDraftOutcome.unconfirmed;
    } catch (_) {
      return SchoolNoticeDraftOutcome.unconfirmed;
    }
  }

  Future<ReviewedSchoolNoticePublication> reviewSchoolNoticePublication(
    SchoolMembership school,
    StaffSchoolNoticeDraft selected, {
    required CancelToken cancel,
  }) async {
    if (selected._revision >= _classNoticeMaxRevision) throw _invalid;
    final epoch = _noticeReviewEpoch(school.id, selected._id);
    final current = await _withStaffFollowupTransport(
      cancel,
      (request) => _readSchoolNoticeDraft(
        school,
        selected._scope,
        selected._id,
        request,
      ),
    );
    _assertSchoolNoticeDraft(school, selected._scope, cancel);
    if (!current._same(selected) || !identical(_noticeReviewEpoch(school.id, selected._id), epoch)) throw _invalid;
    return ReviewedSchoolNoticePublication._(current, epoch);
  }

  String _parseSchoolNoticePublication(
    _StaffCategoryWire wire,
    StaffSchoolNoticeDraft target,
  ) {
    final row = wire._object(
      8,
      (key) => switch (key) {
        'id' || 'title' || 'body' || 'state' || 'publishedAt' => wire._string(),
        'yearId' || 'classId' => wire._staffClaimOptionalString(),
        'revision' => wire._revision(),
        _ => throw _invalid,
      },
    );
    if (_id(row) != target._id ||
        !identical(row['yearId'], _staffClaimNull) ||
        !identical(row['classId'], _staffClaimNull) ||
        row['state'] != 'PUBLISHED' ||
        row['revision'] != target._revision + 1 ||
        row['title'] != target.title ||
        row['body'] != target.body) {
      throw _invalid;
    }
    _directoryInstant(row, 'publishedAt');
    return row['publishedAt'] as String;
  }

  Future<String> _readSchoolNoticePublication(
    SchoolMembership school,
    StaffSchoolNoticeDraft target,
    CancelToken request,
  ) async {
    await _proveSchoolNoticeDraft(school, target._scope, request);
    final timestamp = await _readSchoolNoticeDraftWire(
      '${_schoolNoticeDraftRoot(school)}/${target._id}',
      request,
      (wire) => _parseSchoolNoticePublication(wire, target),
    );
    await _proveSchoolNoticeDraft(school, target._scope, request);
    return timestamp;
  }

  Future<SchoolNoticePublicationResult> publishReviewedSchoolNotice(
    SchoolMembership school,
    ReviewedSchoolNoticePublication reviewed, {
    required CancelToken cancel,
  }) async {
    if (reviewed._started) {
      return _noSchoolNoticePublicationTime(
        SchoolNoticePublicationOutcome.notSent,
      );
    }
    reviewed._started = true;
    final target = reviewed._draft;
    try {
      return await _withStaffFollowupTransport<SchoolNoticePublicationResult>(
        cancel,
        (request) async {
          final current = await _readSchoolNoticeDraft(
            school,
            target._scope,
            target._id,
            request,
          );
          if (!current._same(target)) {
            return _noSchoolNoticePublicationTime(
              SchoolNoticePublicationOutcome.notSent,
            );
          }
          final lease = await _session.access();
          void live() {
            _assertSchoolNoticeDraft(school, target._scope, cancel);
            _assertSchoolNoticeDraft(school, target._scope, request);
            if (!_session.isCurrent(lease)) throw _signedOut;
          }

          live();
          final attempts = _schoolNoticeActions();
          final owner = attempts.claim(attempts.key(school.id, target._id), reviewed._epoch);
          if (owner == null) return _noSchoolNoticePublicationTime(SchoolNoticePublicationOutcome.notSent);
          reviewed._owner = owner;
          reviewed._sent = true;
          final reply = await _dio.put<ResponseBody>(
            '${_schoolNoticeDraftRoot(school)}/${target._id}/publication',
            data: {'state': 'PUBLISHED', 'expectedRevision': target._revision},
            cancelToken: request,
            options: Options(
              followRedirects: false,
              responseType: ResponseType.stream,
              receiveDataWhenStatusError: false,
              validateStatus: (status) => status == 200,
              contentType: Headers.jsonContentType,
              headers: {
                'Authorization': 'Bearer ${lease.token}',
                'Accept': 'application/json',
                'Cache-Control': 'no-store',
              },
            ),
          );
          live();
          final body = reply.data;
          if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
            request.cancel();
            throw _invalid;
          }
          final raw = await readBoundedUtf8Body(
            body.stream,
            maxBytes: 64 * 1024,
            ensureCurrent: live,
            abort: request.cancel,
          );
          final wire = _StaffCategoryWire(raw);
          final receipt = _parseSchoolNoticePublication(wire, target);
          wire._end();
          final fresh = await _readSchoolNoticePublication(
            school,
            target,
            request,
          );
          live();
          if (fresh != receipt) throw _invalid;
          _finishNoticeAction(school.id, target._id, reviewed._owner);
          return (
            outcome: SchoolNoticePublicationOutcome.published,
            publishedAt: _directoryInstant({
              'publishedAt': fresh,
            }, 'publishedAt'),
          );
        },
      );
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return _noSchoolNoticePublicationTime(
          SchoolNoticePublicationOutcome.denied,
        );
      }
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        return _noSchoolNoticePublicationTime(
          SchoolNoticePublicationOutcome.denied,
        );
      }
    } catch (_) {
      // Only the reviewed dispatch boundary can make this ambiguous.
    }
    return (
      outcome: reviewed._sent
          ? SchoolNoticePublicationOutcome.unconfirmed
          : SchoolNoticePublicationOutcome.notSent,
      publishedAt: null,
    );
  }

  Future<SchoolNoticePublicationResult> checkReviewedSchoolNoticePublication(
    SchoolMembership school,
    ReviewedSchoolNoticePublication reviewed, {
    required CancelToken cancel,
  }) async {
    if (!reviewed._sent) {
      return _noSchoolNoticePublicationTime(
        SchoolNoticePublicationOutcome.notSent,
      );
    }
    final target = reviewed._draft;
    try {
      final fresh = await _withStaffFollowupTransport(
        cancel,
        (request) => _readSchoolNoticePublication(school, target, request),
      );
      _assertSchoolNoticeDraft(school, target._scope, cancel);
      _finishNoticeAction(school.id, target._id, reviewed._owner);
      return (
        outcome: SchoolNoticePublicationOutcome.observed,
        publishedAt: _directoryInstant({'publishedAt': fresh}, 'publishedAt'),
      );
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return _noSchoolNoticePublicationTime(
          SchoolNoticePublicationOutcome.denied,
        );
      }
    } catch (_) {
      // Do not interpret a missing, incomplete or different state as success.
    }
    return _noSchoolNoticePublicationTime(
      SchoolNoticePublicationOutcome.unconfirmed,
    );
  }
}

final class ReviewedSchoolNoticeWithdrawal {
  ReviewedSchoolNoticeWithdrawal._(this._scope, this._id, this._revision, this._text, this._date, this._epoch);
  final _SchoolNoticeDraftScope _scope;
  final String _id;
  final int _revision;
  final _SchoolNoticeText _text;
  final String _date;
  final Object _epoch;
  Object? _owner;
  bool _started = false, _sent = false, _laterSeen = false;
  String get title => _text.$1;
  String get body => _text.$2;
  DateTime get publishedAt => DateTime.parse(_date);
}
enum SchoolNoticeWithdrawalOutcome { notSent, uncertain, recorded, observed }

typedef _SchoolNoticePublishedRow = (int, String, _SchoolNoticeText, String);

extension SchoolNoticeWithdrawalDirectory on SchoolDirectory {
  _SchoolNoticePublishedRow _parseSchoolNoticePublished(_StaffCategoryWire wire, String id) {
    final row = wire._object(8, (key) => switch (key) {
      'id' || 'title' || 'body' || 'state' || 'publishedAt' => wire._string(),
      'yearId' || 'classId' => wire._staffClaimOptionalString(),
      'revision' => wire._revision(),
      _ => throw _invalid,
    });
    final title = _field(row, 'title', 160), body = _field(row, 'body', 8000);
    if (_id(row) != id || !identical(row['yearId'], _staffClaimNull) ||
        !identical(row['classId'], _staffClaimNull) || (row['state'] != 'PUBLISHED' && row['state'] != 'WITHDRAWN') ||
        row['title'] != title || row['body'] != body ||
        _noticeTitleControls.hasMatch(title) || _noticeBodyControls.hasMatch(body)) {
      throw _invalid;
    }
    _directoryInstant(row, 'publishedAt');
    return (row['revision']! as int, row['state']! as String, (title, body), row['publishedAt']! as String);
  }
  Future<_SchoolNoticePublishedRow> _readSchoolNoticePublished(SchoolMembership school,
      _SchoolNoticeDraftScope scope, String id, CancelToken request) async {
    await _proveSchoolNoticeDraft(school, scope, request);
    final row = await _readSchoolNoticeDraftWire('${_schoolNoticeDraftRoot(school)}/$id',
        request, (wire) => _parseSchoolNoticePublished(wire, id));
    await _proveSchoolNoticeDraft(school, scope, request);
    _assertSchoolNoticeDraft(school, scope, request);
    return row;
  }
  Future<ReviewedSchoolNoticeWithdrawal> reviewKnownSchoolNoticeWithdrawal(SchoolMembership school,
      String reference, {required CancelToken cancel}) async {
    final id = reference.trim().toLowerCase();
    if (id.length != 36 || !_uuid.hasMatch(id)) throw _invalid;
    final scope = _schoolNoticeDraftScope(school);
    _assertSchoolNoticeDraft(school, scope, cancel);
    final epoch = _noticeReviewEpoch(school.id, id);
    final row = await _withStaffFollowupTransport(cancel, (request) => _readSchoolNoticePublished(school, scope, id, request));
    _assertSchoolNoticeDraft(school, scope, cancel);
    if (row.$2 != 'PUBLISHED' || row.$1 >= _classNoticeMaxRevision || !identical(_noticeReviewEpoch(school.id, id), epoch)) {
      throw _invalid;
    }
    return ReviewedSchoolNoticeWithdrawal._(scope, id, row.$1, row.$3, row.$4, epoch);
  }
  bool _matchesSchoolNoticeWithdrawal(ReviewedSchoolNoticeWithdrawal review, _SchoolNoticePublishedRow row) {
    if (row.$1 > review._revision + 1) review._laterSeen = true;
    return !review._laterSeen && row == (review._revision + 1, 'WITHDRAWN', review._text, review._date);
  }
  Future<SchoolNoticeWithdrawalOutcome> confirmSchoolNoticeWithdrawal(SchoolMembership school,
      ReviewedSchoolNoticeWithdrawal review, {required CancelToken cancel}) async {
    if (review._started) return SchoolNoticeWithdrawalOutcome.notSent;
    review._started = true;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final current = await _readSchoolNoticePublished(school, review._scope, review._id, request);
        if (current != (review._revision, 'PUBLISHED', review._text, review._date)) return SchoolNoticeWithdrawalOutcome.notSent;
        final lease = await _session.access();
        void live() {
          _assertSchoolNoticeDraft(school, review._scope, cancel);
          _assertSchoolNoticeDraft(school, review._scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }
        live();
        final attempts = _schoolNoticeActions();
        final owner = attempts.claim(attempts.key(school.id, review._id), review._epoch);
        if (owner == null) return SchoolNoticeWithdrawalOutcome.notSent;
        review._owner = owner;
        review._sent = true;
        final reply = await _dio.put<ResponseBody>('${_schoolNoticeDraftRoot(school)}/${review._id}/publication',
          data: {'state': 'WITHDRAWN', 'expectedRevision': review._revision}, cancelToken: request,
          options: Options(followRedirects: false, responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        live();
        final body = reply.data;
        if (reply.statusCode != 200 || body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 64 * 1024, ensureCurrent: live, abort: request.cancel);
        final wire = _StaffCategoryWire(raw);
        final receipt = _parseSchoolNoticePublished(wire, review._id);
        wire._end();
        if (!_matchesSchoolNoticeWithdrawal(review, receipt)) throw _invalid;
        final fresh = await _readSchoolNoticePublished(school, review._scope, review._id, request);
        live();
        if (!_matchesSchoolNoticeWithdrawal(review, fresh)) throw _invalid;
        _finishNoticeAction(school.id, review._id, owner);
        return SchoolNoticeWithdrawalOutcome.recorded;
      });
    } catch (_) {
      return review._sent ? SchoolNoticeWithdrawalOutcome.uncertain : SchoolNoticeWithdrawalOutcome.notSent;
    }
  }
  Future<SchoolNoticeWithdrawalOutcome> checkSchoolNoticeWithdrawal(SchoolMembership school,
      ReviewedSchoolNoticeWithdrawal review, {required CancelToken cancel}) async {
    if (!review._sent || review._owner == null) return SchoolNoticeWithdrawalOutcome.uncertain;
    try {
      final row = await _withStaffFollowupTransport(cancel, (request) =>
          _readSchoolNoticePublished(school, review._scope, review._id, request));
      _assertSchoolNoticeDraft(school, review._scope, cancel);
      if (!_matchesSchoolNoticeWithdrawal(review, row)) return SchoolNoticeWithdrawalOutcome.uncertain;
      _finishNoticeAction(school.id, review._id, review._owner);
      return SchoolNoticeWithdrawalOutcome.observed;
    } catch (_) {
      return SchoolNoticeWithdrawalOutcome.uncertain;
    }
  }
}
