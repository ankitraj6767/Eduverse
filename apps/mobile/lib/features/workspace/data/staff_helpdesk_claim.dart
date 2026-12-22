part of 'school_directory.dart';

const _staffHelpdeskPageSize = 12;
const _staffHelpdeskHighestRevision = 9007199254740991;
const _staffClaimNull = Object();
typedef _StaffClaimScope = (SchoolDirectory, SchoolMembership, int, int);
typedef _StaffClaimKey = (String, String, int);

extension StaffHelpdeskQueueGrant on SchoolMembership {
  bool get canReadStaffHelpdeskQueue =>
      permissions.contains('helpdesk.queue.read');

  bool get canReviewStaffHelpdeskRecovery =>
      canReadStaffHelpdeskQueue && permissions.contains('helpdesk.queue.recover');

  bool get canClaimStaffHelpdeskTicket =>
      canReadStaffHelpdeskQueue &&
      permissions.contains('helpdesk.queue.manage');
}

final class StaffHelpdeskQueueItem {
  const StaffHelpdeskQueueItem._(
    this._scope,
    this._id,
    this._category,
    this.title,
    this.category,
    this._createdAt,
    this._state,
    this.revision,
    this._assignedToMe,
  );

  final _StaffClaimScope _scope;
  final String _id, _category;
  final String title, category;
  final DateTime _createdAt;
  final String _state;
  final int revision;
  final bool _assignedToMe;

  bool get _open => _state == 'OPEN' && !_assignedToMe;

  bool _sameTicket(StaffHelpdeskQueueItem other) =>
      _scope == other._scope &&
      _id == other._id &&
      _category == other._category &&
      title == other.title &&
      category == other.category &&
      _createdAt.isAtSameMomentAs(other._createdAt);
}

final class StaffHelpdeskQueueCursor {
  const StaffHelpdeskQueueCursor._(this._scope, this._last);

  final _StaffClaimScope _scope;
  final String _last;
}

final class StaffHelpdeskQueuePage {
  const StaffHelpdeskQueuePage._(this.items, this.next, this.canReviewClaims);

  final List<StaffHelpdeskQueueItem> items;
  final StaffHelpdeskQueueCursor? next;
  final bool canReviewClaims;
}

final class StaffHelpdeskClaimReview {
  const StaffHelpdeskClaimReview._(this.item,this._actionEpoch);
  final StaffHelpdeskQueueItem item;
  final Object _actionEpoch;
}

enum StaffHelpdeskClaimRecord { assigned, unchanged, different }

/// An exact fresh own assignment obtained from the successful claim readback.
final class StaffHelpdeskResolutionTarget {
  const StaffHelpdeskResolutionTarget._(this._item);

  final StaffHelpdeskQueueItem _item;
}

final class StaffHelpdeskResolutionReview {
  const StaffHelpdeskResolutionReview._(this._target, this.note,this._actionEpoch);
  final StaffHelpdeskResolutionTarget _target;
  final String note;
  final Object _actionEpoch;
  String get title => _target._item.title;
  int get revision => _target._item.revision;
}

enum StaffHelpdeskResolutionRecord { recorded, unchanged, different }

enum StaffHelpdeskResolutionIssue {
  invalidNote,
  notSent,
  alreadyAttempted,
  unconfirmed,
}

final class StaffHelpdeskResolutionFailure implements Exception {
  const StaffHelpdeskResolutionFailure(this.issue);
  final StaffHelpdeskResolutionIssue issue;
}

enum StaffHelpdeskClaimIssue { notSent, alreadyAttempted, unconfirmed }

final class StaffHelpdeskClaimFailure implements Exception {
  const StaffHelpdeskClaimFailure(this.issue);
  final StaffHelpdeskClaimIssue issue;
}

final class _StaffClaimAttemptLedger {
  _StaffClaimAttemptLedger(this.generation);
  final int generation;
  final claims = <_StaffClaimKey>{};
}

final _staffClaims = Expando<_StaffClaimAttemptLedger>();
final _staffResolutions = Expando<_StaffClaimAttemptLedger>();
const _claimStates = {'OPEN', 'IN_PROGRESS', 'RESOLVED', 'CANCELLED'};


final _staffRecoveries = Expando<Set<_StaffClaimKey>>();

final class StaffHelpdeskRecoveryReview {
  const StaffHelpdeskRecoveryReview._(
    this._scope,
    this._reference,
    this.revision,
  );

  final _StaffClaimScope _scope;
  final String _reference;
  final int revision;
}

enum StaffHelpdeskRecoveryOutcome { notSent, confirmed, unconfirmed }

extension StaffHelpdeskRecoveryDirectory on SchoolDirectory {
  String _staffRecoveryPath(SchoolMembership school, String reference) =>
      '${_staffClaimRoot(school)}/queue/$reference/recovery';

  Future<void> _proveStaffRecovery(
    SchoolMembership school,
    _StaffClaimScope scope,
    CancelToken cancel,
  ) async {
    _requireStaffClaimScope(school, scope, cancel);
    if (!school.canReviewStaffHelpdeskRecovery) throw _forbidden;
    final schools = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requireStaffClaimScope(school, scope, cancel);
    if (!schools.any(
      (row) => row.id == school.id && row.canReviewStaffHelpdeskRecovery,
    )) {
      throw _forbidden;
    }
  }

  Future<({int revision, bool eligible})> _staffRecoveryContext(
    SchoolMembership school,
    _StaffClaimScope scope,
    String reference,
    CancelToken cancel,
  ) async {
    await _proveStaffRecovery(school, scope, cancel);
    final data = await _staffClaimWire(
      school,
      scope,
      cancel,
      _staffRecoveryPath(school, reference),
      bound: 1024,
      parse: (raw) => _StaffCategoryWire(raw)._recoveryContext(),
    );
    await _proveStaffRecovery(school, scope, cancel);
    return data;
  }

  Future<StaffHelpdeskRecoveryReview?> reviewKnownStaffHelpdeskRecovery(
    SchoolMembership school,
    String reference, {
    required CancelToken cancel,
  }) async {
    if (!_uuid.hasMatch(reference)) return null;
    final scope = _staffClaimScope(school);
    final data = await _staffRecoveryContext(school, scope, reference, cancel);
    if (!data.eligible || data.revision >= _staffHelpdeskHighestRevision) {
      return null;
    }
    final key = (school.id, reference, data.revision);
    if (_staffRecoveries[this]?.contains(key) ?? false) return null;
    return StaffHelpdeskRecoveryReview._(scope, reference, data.revision);
  }

  Future<StaffHelpdeskRecoveryOutcome> returnKnownStaffHelpdeskToQueue(
    SchoolMembership school,
    StaffHelpdeskRecoveryReview reviewed, {
    required CancelToken cancel,
  }) async {
    final scope = reviewed._scope;
    final reference = reviewed._reference;
    final key = (school.id, reference, reviewed.revision);
    final attempted = _staffRecoveries[this] ??= <_StaffClaimKey>{};
    bool started = false;
    try {
      if (attempted.contains(key)) {
        return StaffHelpdeskRecoveryOutcome.unconfirmed;
      }
      final before = await _staffRecoveryContext(school, scope, reference, cancel);
      if (!before.eligible || before.revision != reviewed.revision) {
        return StaffHelpdeskRecoveryOutcome.notSent;
      }

      final expected = reviewed.revision + 1;
      await _staffClaimWire(
        school,
        scope,
        cancel,
        _staffRecoveryPath(school, reference),
        bound: 1024,
        expectedRevision: reviewed.revision,
        reserve: () {
          if (!attempted.add(key)) throw _invalid;
          started = true;
        },
        parse: (raw) {
          final receipt = _StaffCategoryWire(raw)._recoveryReceipt();
          if (receipt.id != reference || receipt.revision != expected) {
            throw _invalid;
          }
        },
      );

      // A receipt is not sufficient: corroborate its exact successor revision
      // with a fresh, independently authorized check. No follow-up PUT.
      final after = await _staffRecoveryContext(school, scope, reference, cancel);
      if (after.revision != expected || after.eligible) {
        return StaffHelpdeskRecoveryOutcome.unconfirmed;
      }
      return StaffHelpdeskRecoveryOutcome.confirmed;
    } catch (_) {
      return started || attempted.contains(key)
          ? StaffHelpdeskRecoveryOutcome.unconfirmed
          : StaffHelpdeskRecoveryOutcome.notSent;
    }
  }
}

extension StaffHelpdeskClaimDirectory on SchoolDirectory {
  _StaffClaimScope _staffClaimScope(SchoolMembership school) =>
      (this, school, _session.generation, _session.protectedReadEpoch);

  void _requireStaffClaimScope(
    SchoolMembership school,
    _StaffClaimScope scope,
    CancelToken cancel, {
    bool manage = false,
  }) {
    if (!school.canReadStaffHelpdeskQueue ||
        (manage && !school.canClaimStaffHelpdeskTicket) ||
        scope != _staffClaimScope(school)) {
      throw _forbidden;
    }
    if (cancel.isCancelled ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _signedOut;
    }
  }

  String _staffClaimRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/helpdesk';

  Future<T> _staffClaimWire<T>(
    SchoolMembership school,
    _StaffClaimScope scope,
    CancelToken cancel,
    String path, {
    required int bound,
    required T Function(String) parse,
    Map<String, Object>? query,
    int? expectedRevision,
    String? resolution,
    void Function()? reserve,
  }) async {
    _requireStaffClaimScope(school, scope, cancel);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    }
    void live() {
      _requireStaffClaimScope(school, scope, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }

    live();
    final options = Options(
      followRedirects: false,
      responseType: ResponseType.stream,
      receiveDataWhenStatusError: false,
      validateStatus: (status) => status == 200,
      contentType: expectedRevision == null ? null : Headers.jsonContentType,
      headers: {
        'Authorization': 'Bearer ${lease.token}',
        'Accept': 'application/json',
        'Cache-Control': 'no-store',
      },
    );
    reserve?.call();
    try {
      final reply = expectedRevision == null
          ? await _dio.get<ResponseBody>(
              path,
              queryParameters: query,
              options: options,
              cancelToken: cancel,
            )
          : await _dio.put<ResponseBody>(
              path,
              options: options,
              cancelToken: cancel,
              data: {
                'expectedRevision': expectedRevision,
                'resolution': ?resolution,
              },
            );
      live();
      final body = reply.data;
      if (body == null || !_wholeStaffClaim(reply)) {
        if (body != null) await body.stream.listen((_) {}).cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        body.stream,
        maxBytes: bound,
        ensureCurrent: live,
        abort: () {
          if (!cancel.isCancelled) cancel.cancel();
        },
      );
      live();
      return parse(raw);
    } on DioException catch (error) {
      live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    }
  }

  Future<bool> _proveStaffClaim(
    SchoolMembership school,
    _StaffClaimScope scope,
    CancelToken cancel, {
    bool manage = false,
  }) async {
    _requireStaffClaimScope(school, scope, cancel, manage: manage);
    final schools = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    );
    _requireStaffClaimScope(school, scope, cancel, manage: manage);
    bool? liveManage;
    for (final row in schools) {
      if (row.id == school.id && row.canReadStaffHelpdeskQueue) {
        liveManage = row.canClaimStaffHelpdeskTicket;
      }
    }
    if (liveManage == null || (manage && !liveManage)) throw _forbidden;
    final flags = await _staffClaimWire(
      school,
      scope,
      cancel,
      '${_staffClaimRoot(school)}/capabilities',
      bound: 1024,
      parse: (raw) => _StaffCategoryWire(raw)._staffQueueFlags(),
    );
    if (!flags.read || (manage && !flags.manage)) throw _forbidden;
    return liveManage && flags.manage;
  }

  Future<StaffHelpdeskQueuePage> openStaffHelpdeskQueue(
    SchoolMembership school, {
    StaffHelpdeskQueueCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffClaimScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final initiallyCanManage = await _proveStaffClaim(school, scope, cancel);
    final rows = await _staffClaimWire(
      school,
      scope,
      cancel,
      '${_staffClaimRoot(school)}/queue',
      query: {
        'state': 'OPEN',
        'limit': _staffHelpdeskPageSize,
        'after': ?after?._last,
      },
      bound: 400 * 1024,
      parse: (raw) => _StaffCategoryWire(raw)._staffOpenQueue(scope, after),
    );
    final currentlyCanManage = await _proveStaffClaim(school, scope, cancel);
    return StaffHelpdeskQueuePage._(
      List.unmodifiable(rows),
      rows.length == _staffHelpdeskPageSize
          ? StaffHelpdeskQueueCursor._(scope, rows.last._id)
          : null,
      school.canClaimStaffHelpdeskTicket &&
          initiallyCanManage &&
          currentlyCanManage,
    );
  }

  String _staffClaimPath(
    SchoolMembership school,
    StaffHelpdeskQueueItem item,
  ) => '${_staffClaimRoot(school)}/queue/${item._id}';

  Future<StaffHelpdeskQueueItem> _readStaffClaimItem(
    SchoolMembership school,
    StaffHelpdeskQueueItem item,
    CancelToken cancel, {
    void Function(String?)? onExactResolution,
  }) async {
    final scope = item._scope;
    await _proveStaffClaim(school, scope, cancel, manage: true);
    final current = await _staffClaimWire(
      school,
      scope,
      cancel,
      _staffClaimPath(school, item),
      bound: 50 * 1024,
      parse: (raw) {
        final wire = _StaffCategoryWire(raw);
        final row = wire._staffQueueRow(
          scope,
          onExactResolution: onExactResolution,
        );
        wire._end();
        return row;
      },
    );
    if (current._id != item._id) throw _invalid;
    await _proveStaffClaim(school, scope, cancel, manage: true);
    return current;
  }

  bool canOfferStaffHelpdeskClaim(
    SchoolMembership school,
    StaffHelpdeskQueueItem item,
  ) {
    if (item._scope != _staffClaimScope(school) ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canClaimStaffHelpdeskTicket ||
        !item._open ||
        item.revision >= _staffHelpdeskHighestRevision ||
        _staffOwnActionBlocked(school,item._id)) {
      return false;
    }
    final history = _staffClaims[this];
    return history == null ||
        history.generation != _session.generation ||
        !history.claims.contains((school.id, item._id, item.revision));
  }

  Future<StaffHelpdeskClaimReview> reviewStaffHelpdeskClaim(
    SchoolMembership school,
    StaffHelpdeskQueueItem item, {
    required CancelToken cancel,
  }) async {
    _requireStaffClaimScope(school,item._scope,cancel,manage:true);
    final fence=_staffOwnActionFence(),key=fence.key(school,item._id),epoch=fence.epoch(key);
    if(epoch==null||fence.pending.containsKey(key)){
      throw const StaffHelpdeskClaimFailure(StaffHelpdeskClaimIssue.notSent);
    }
    final row = await _readStaffClaimItem(school, item, cancel);
    if (!row._sameTicket(item) ||
        row.revision != item.revision ||
        !row._open ||
        row.revision >= _staffHelpdeskHighestRevision) {
      throw const StaffHelpdeskClaimFailure(StaffHelpdeskClaimIssue.notSent);
    }
    if(!identical(fence.epoch(key),epoch)||fence.pending.containsKey(key)){
      throw const StaffHelpdeskClaimFailure(StaffHelpdeskClaimIssue.notSent);
    }
    return StaffHelpdeskClaimReview._(row,epoch);
  }

  Future<StaffHelpdeskClaimRecord> checkStaffHelpdeskClaim(
    SchoolMembership school,
    StaffHelpdeskClaimReview review, {
    required CancelToken cancel,
  }) async {
    final item = review.item;
    final row = await _readStaffClaimItem(school, item, cancel);
    if (!row._sameTicket(item)) return StaffHelpdeskClaimRecord.different;
    if (row.revision == item.revision + 1 &&
        row._state == 'IN_PROGRESS' &&
        row._assignedToMe) {
      return StaffHelpdeskClaimRecord.assigned;
    }
    if (row.revision == item.revision && row._open) {
      return StaffHelpdeskClaimRecord.unchanged;
    }
    return StaffHelpdeskClaimRecord.different;
  }

  Future<StaffHelpdeskResolutionTarget> claimReviewedStaffHelpdeskTicket(
    SchoolMembership school,
    StaffHelpdeskClaimReview review, {
    required CancelToken cancel,
  }) async {
    final item = review.item;
    final scope = item._scope;
    _requireStaffClaimScope(school, scope, cancel, manage: true);
    final key = (school.id, item._id, item.revision);
    const repeated = StaffHelpdeskClaimFailure(
      StaffHelpdeskClaimIssue.alreadyAttempted,
    );
    final before = _staffClaims[this];
    if (before?.generation == _session.generation &&
        before!.claims.contains(key)) {
      throw repeated;
    }
    await reviewStaffHelpdeskClaim(school, item, cancel: cancel);
    var submitted = false;
    final actionFence=_staffOwnActionFence(),actionKey=actionFence.key(school,item._id);
    Object? actionOwner;
    try {
      final receipt = await _staffClaimWire(
        school,
        scope,
        cancel,
        '${_staffClaimPath(school, item)}/claim',
        bound: 1024,
        expectedRevision: item.revision,
        reserve: () {
          actionOwner=actionFence.claim(actionKey,review._actionEpoch);
          if(actionOwner==null)throw repeated;
          var history = _staffClaims[this];
          if (history == null || history.generation != _session.generation) {
            history = _StaffClaimAttemptLedger(_session.generation);
            _staffClaims[this] = history;
          }
          if (!history.claims.add(key)) throw repeated;
          submitted = true;
        },
        parse: (raw) => _StaffCategoryWire(raw)._staffClaimReceipt(),
      );
      if (receipt.id != item._id ||
          receipt.state != 'IN_PROGRESS' ||
          receipt.revision != item.revision + 1 ||
          !receipt.assigned) {
        throw _invalid;
      }
      final assigned = await _readStaffClaimItem(school, item, cancel);
      if (!assigned._sameTicket(item) ||
          assigned.revision != item.revision + 1 ||
          assigned._state != 'IN_PROGRESS' ||
          !assigned._assignedToMe) {
        throw _invalid;
      }
      return StaffHelpdeskResolutionTarget._(assigned);
    } catch (_) {
      if (submitted) {
        throw const StaffHelpdeskClaimFailure(
          StaffHelpdeskClaimIssue.unconfirmed,
        );
      }
      rethrow;
    } finally {
      actionFence.finish(actionKey,actionOwner);
    }
  }

  Future<StaffHelpdeskResolutionReview> reviewOwnStaffHelpdeskResolution(
    SchoolMembership school,
    StaffHelpdeskResolutionTarget target,
    String input, {
    required CancelToken cancel,
  }) async {
    final note = _helpdeskPlain(input, 2400, multiline: true);
    const notSent = StaffHelpdeskResolutionFailure(
      StaffHelpdeskResolutionIssue.notSent,
    );
    if (note == null) {
      throw const StaffHelpdeskResolutionFailure(
        StaffHelpdeskResolutionIssue.invalidNote,
      );
    }
    final item = target._item;
    _requireStaffClaimScope(school,item._scope,cancel,manage:true);
    final fence=_staffOwnActionFence(),key=fence.key(school,item._id),epoch=fence.epoch(key);
    if(epoch==null||fence.pending.containsKey(key))throw notSent;
    final current = await _readStaffClaimItem(school, item, cancel);
    if (!current._sameTicket(item) ||
        !current._assignedToMe ||
        current._state != 'IN_PROGRESS' ||
        current.revision != item.revision ||
        current.revision >= _staffHelpdeskHighestRevision) {
      throw notSent;
    }
    if(!identical(fence.epoch(key),epoch)||fence.pending.containsKey(key))throw notSent;
    return StaffHelpdeskResolutionReview._(target, note,epoch);
  }

  Future<StaffHelpdeskResolutionRecord> checkOwnStaffHelpdeskResolution(
    SchoolMembership school,
    StaffHelpdeskResolutionReview review, {
    required CancelToken cancel,
  }) async {
    final item = review._target._item;
    String? returnedNote;
    final current = await _readStaffClaimItem(
      school,
      item,
      cancel,
      onExactResolution: (note) => returnedNote = note,
    );
    if (!current._sameTicket(item) || !current._assignedToMe) {
      return StaffHelpdeskResolutionRecord.different;
    }
    if (current._state == 'RESOLVED' &&
        current.revision == item.revision + 1 &&
        returnedNote == review.note) {
      // The parser already requires the native closed timestamp for RESOLVED.
      return StaffHelpdeskResolutionRecord.recorded;
    }
    if (current._state == 'IN_PROGRESS' && current.revision == item.revision) {
      return StaffHelpdeskResolutionRecord.unchanged;
    }
    return StaffHelpdeskResolutionRecord.different;
  }

  Future<void> resolveReviewedOwnStaffHelpdeskTicket(
    SchoolMembership school,
    StaffHelpdeskResolutionReview review, {
    required CancelToken cancel,
  }) async {
    final item = review._target._item;
    final scope = item._scope;
    _requireStaffClaimScope(school, scope, cancel, manage: true);
    final key = (school.id, item._id, item.revision);
    const repeated = StaffHelpdeskResolutionFailure(
      StaffHelpdeskResolutionIssue.alreadyAttempted,
    );
    final before = _staffResolutions[this];
    if (before?.generation == _session.generation &&
        before!.claims.contains(key)) {
      throw repeated;
    }
    await reviewOwnStaffHelpdeskResolution(
      school,
      review._target,
      review.note,
      cancel: cancel,
    );
    var submitted = false;
    final actionFence=_staffOwnActionFence(),actionKey=actionFence.key(school,item._id);
    Object? actionOwner;
    try {
      final receipt = await _staffClaimWire(
        school,
        scope,
        cancel,
        '${_staffClaimPath(school, item)}/resolution',
        bound: 1024,
        expectedRevision: item.revision,
        resolution: review.note,
        reserve: () {
          actionOwner=actionFence.claim(actionKey,review._actionEpoch);
          if(actionOwner==null)throw repeated;
          var history = _staffResolutions[this];
          if (history == null || history.generation != _session.generation) {
            history = _StaffClaimAttemptLedger(_session.generation);
            _staffResolutions[this] = history;
          }
          if (!history.claims.add(key)) throw repeated;
          submitted = true;
        },
        parse: (raw) => _StaffCategoryWire(raw)._staffClaimReceipt(),
      );
      if (receipt.id != item._id ||
          receipt.state != 'RESOLVED' ||
          receipt.revision != item.revision + 1 ||
          !receipt.assigned ||
          await checkOwnStaffHelpdeskResolution(
                school,
                review,
                cancel: cancel,
              ) !=
              StaffHelpdeskResolutionRecord.recorded) {
        throw _invalid;
      }
    } catch (_) {
      if (submitted) {
        throw const StaffHelpdeskResolutionFailure(
          StaffHelpdeskResolutionIssue.unconfirmed,
        );
      }
      rethrow;
    } finally {
      actionFence.finish(actionKey,actionOwner);
    }
  }
}

bool _wholeStaffClaim(Response<Object?> reply) {
  if (reply.statusCode != 200 ||
      reply.headers.map.keys.any(
        (key) => key.toLowerCase() == 'content-range',
      )) {
    return false;
  }
  List<String> header(String name) => reply.headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value)
      .toList();
  final media = header('content-type');
  final cache = header('cache-control')
      .expand((value) => value.split(','))
      .map((part) => part.trim().toLowerCase())
      .toSet();
  const allowed = {
    'private',
    'no-cache',
    'no-store',
    'max-age=0',
    'must-revalidate',
  };
  return media.length == 1 &&
      media.single.split(';').first.trim().toLowerCase() ==
          Headers.jsonContentType &&
      cache.contains('no-store') &&
      cache.every(allowed.contains);
}

extension _StaffClaimDecoder on _StaffCategoryWire {

  ({int revision, bool eligible}) _recoveryContext() {
    final fields = _object(
      2,
      (key) => switch (key) {
        'revision' => _revision(),
        'canReturnToQueue' => _boolean(),
        _ => throw _invalid,
      },
    );
    _end();
    return (
      revision: fields['revision']! as int,
      eligible: fields['canReturnToQueue'] == true,
    );
  }

  ({String id, int revision}) _recoveryReceipt() {
    final fields = _object(
      3,
      (key) => switch (key) {
        'revision' => _revision(),
        'id' || 'state' => _string(),
        _ => throw _invalid,
      },
    );
    _end();
    final revision = fields['revision']! as int;
    if (fields['state'] != 'OPEN' || revision == 0) throw _invalid;
    return (id: _id(fields), revision: revision);
  }

  ({bool read, bool manage}) _staffQueueFlags() {
    final values = _object(
      3,
      (key) => switch (key) {
        'canRead' || 'canManage' || 'canConfigure' => _boolean(),
        _ => throw _invalid,
      },
    );
    _end();
    return (
      read: values['canRead'] == true,
      manage: values['canManage'] == true,
    );
  }

  // _StaffCategoryWire performs duplicate-key detection without decoding to an
  // intermediate map first. A sentinel preserves an explicit null field.
  Object _staffClaimOptionalString() {
    _space();
    if (_wire.startsWith('null', _at)) {
      _at += 4;
      return _staffClaimNull;
    }
    return _string();
  }

  StaffHelpdeskQueueItem _staffQueueRow(
    _StaffClaimScope scope, {
    void Function(String?)? onExactResolution,
  }) {
    final fields = _object(
      11,
      (key) => switch (key) {
        'id' ||
        'categoryId' ||
        'categoryLabel' ||
        'title' ||
        'body' ||
        'state' ||
        'createdAt' => _string(),
        'closedAt' || 'resolution' => _staffClaimOptionalString(),
        'assignedToMe' => _boolean(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    final state = _field(fields, 'state', 16);
    final assigned = fields['assignedToMe'] == true;
    final created = _directoryInstant(fields, 'createdAt');
    final closed = identical(fields['closedAt'], _staffClaimNull)
        ? null
        : _directoryInstant(fields, 'closedAt');
    final hasResolution = !identical(fields['resolution'], _staffClaimNull);
    if (!_claimStates.contains(state) ||
        (state == 'OPEN' && assigned) ||
        ((state == 'RESOLVED' || state == 'CANCELLED') != (closed != null)) ||
        (closed != null && closed.isBefore(created)) ||
        ((state == 'RESOLVED') != hasResolution)) {
      throw _invalid;
    }
    if (hasResolution) {
      _helpdeskField(fields, 'resolution', 2400, multiline: true);
    }
    _helpdeskField(fields, 'body', 5000, multiline: true);
    onExactResolution?.call(
      hasResolution ? fields['resolution']! as String : null,
    );
    return StaffHelpdeskQueueItem._(
      scope,
      _id(fields),
      _id(fields, 'categoryId'),
      _helpdeskField(fields, 'title', 160),
      _helpdeskField(fields, 'categoryLabel', 120),
      created,
      state,
      fields['revision']! as int,
      assigned,
    );
  }

  List<StaffHelpdeskQueueItem> _staffOpenQueue(
    _StaffClaimScope scope,
    StaffHelpdeskQueueCursor? after,
  ) {
    final items = <StaffHelpdeskQueueItem>[];
    var cursor = after?._last;
    _require(0x5b);
    if (!_take(0x5d)) {
      do {
        if (items.length == _staffHelpdeskPageSize) throw _invalid;
        final item = _staffQueueRow(scope);
        if (!item._open ||
            (cursor != null && item._id.compareTo(cursor) <= 0)) {
          throw _invalid;
        }
        items.add(item);
        cursor = item._id;
      } while (_take(0x2c));
      _require(0x5d);
    }
    _end();
    return items;
  }

  ({String id, String state, int revision, bool assigned})
  _staffClaimReceipt() {
    final fields = _object(
      4,
      (key) => switch (key) {
        'id' || 'state' => _string(),
        'assignedToMe' => _boolean(),
        'revision' => _revision(),
        _ => throw _invalid,
      },
    );
    _end();
    final state = _field(fields, 'state', 16);
    if (!_claimStates.contains(state)) throw _invalid;
    return (
      id: _id(fields),
      state: state,
      revision: fields['revision']! as int,
      assigned: fields['assignedToMe'] == true,
    );
  }
}

/// One account-session opaque ticket fence, shared with existing claim and
/// resolution dispatches. It retains no raw ticket or requester identifiers.
/// Legacy exchanges retain their existing terminal semantics; an unresolved
/// voluntary release keeps its owner lock until exact historical evidence.
final class _StaffOwnActionFence {
  _StaffOwnActionFence(this.generation):salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final int generation;
  final (int,int) salt;
  final epochs=<int,Object>{};
  final pending=<int,Object>{};
  int key(SchoolMembership school,String ticket)=>Object.hash(salt,school.id,ticket);
  Object? epoch(int key){
    final current=epochs[key];
    if(current!=null)return current;
    if(epochs.length>=2048)return null;
    return epochs[key]=Object();
  }
  Object? claim(int key,Object? prior){
    if(prior==null||!identical(epochs[key],prior)||pending.containsKey(key))return null;
    final owner=Object();
    pending[key]=owner;epochs[key]=Object();return owner;
  }
  void finish(int key,Object? owner){
    if(owner!=null&&identical(pending[key],owner))pending.remove(key);
  }
}
final _staffOwnActions=Expando<_StaffOwnActionFence>();
enum StaffOwnReleaseOutcome { notSent, uncertain, recorded, observed }

final class ReviewedStaffOwnRelease {
  ReviewedStaffOwnRelease._(this._scope,this._ticket,this.revision,this._epoch);
  final _StaffClaimScope _scope;
  String? _ticket;
  final int revision;
  final Object _epoch;
  Object? _owner;
  bool _used=false;
  void forget(){_ticket=null;}
}

extension ReviewedStaffOwnReleaseDirectory on SchoolDirectory {
  _StaffOwnActionFence _staffOwnActionFence(){
    var fence=_staffOwnActions[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_StaffOwnActionFence(_session.generation);_staffOwnActions[this]=fence;
    }
    return fence;
  }
  bool _staffOwnActionBlocked(SchoolMembership school,String id){
    final fence=_staffOwnActionFence();
    return fence.pending.containsKey(fence.key(school,id));
  }
  bool staffOwnReleaseBlocksTarget(SchoolMembership school,StaffHelpdeskResolutionTarget target)=>
      target._item._scope!=_staffClaimScope(school)||_staffOwnActionBlocked(school,target._item._id);
  bool canOfferReviewedStaffOwnRelease(SchoolMembership school,StaffHelpdeskResolutionTarget target){
    final item=target._item;
    return item._scope==_staffClaimScope(school)&&school.canClaimStaffHelpdeskTicket&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&item._assignedToMe&&
      item._state=='IN_PROGRESS'&&item.revision<_staffHelpdeskHighestRevision&&_validStaffReleaseId(item._id)&&
      !_staffOwnActionBlocked(school,item._id);
  }
  bool _validStaffReleaseId(String id)=>id.length==36&&_uuid.stringMatch(id)==id&&
      id!='00000000-0000-0000-0000-000000000000';
  Future<void> _proveStaffOwnRelease(SchoolMembership school,_StaffClaimScope scope,CancelToken request)async{
    _requireStaffClaimScope(school,scope,request,manage:true);
    final rows=(await _readMemberships(cancel:request,retryUnauthorized:false,
        requireCompleteResponse:true,exactPrivateJson:true)).where((member)=>member.id==school.id);
    _requireStaffClaimScope(school,scope,request,manage:true);
    if(rows.length!=1||!rows.single.canClaimStaffHelpdeskTicket)throw _forbidden;
    final flags=await _read<({bool read,bool manage})>('${_staffClaimRoot(school)}/capabilities',
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,requirePrivateNoStore:true,
      requireExactUtf8JsonMediaType:true,rawJsonByteLimit:1024,parse:(raw){
        if(raw is! String)throw _invalid;
        return _StaffCategoryWire(raw)._staffQueueFlags();
      });
    _requireStaffClaimScope(school,scope,request,manage:true);
    if(!flags.read||!flags.manage)throw _forbidden;
  }
  String _staffOwnReleasePath(SchoolMembership school,String ticket)=>'${_staffClaimRoot(school)}/queue/$ticket/own-claim-release';
  Future<int> _readOwnReleaseReview(SchoolMembership school,_StaffClaimScope scope,String ticket,
      CancelToken request,{int? expectedRevision})async{
    if(!_validStaffReleaseId(ticket)||(expectedRevision!=null&&
        (expectedRevision<0||expectedRevision>=_staffHelpdeskHighestRevision))){
      throw _invalid;
    }
    await _proveStaffOwnRelease(school,scope,request);
    final revision=await _read<int>(_staffOwnReleasePath(school,ticket),
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,requirePrivateNoStore:true,
      requireExactUtf8JsonMediaType:true,rawJsonByteLimit:1024,parse:(raw){
        if(raw is! String)throw _invalid;
        final wire=_StaffCategoryWire(raw),row=wire._object(2,(key)=>switch(key){
          'ticketId'=>wire._string(),'reviewedRevision'=>wire._revision(),_=>throw _invalid,
        });wire._end();
        final revision=row['reviewedRevision']! as int;
        if(_id(row,'ticketId')!=ticket||revision<0||revision>=_staffHelpdeskHighestRevision||
            (expectedRevision!=null&&revision!=expectedRevision)){
          throw _invalid;
        }
        return revision;
      });
    await _proveStaffOwnRelease(school,scope,request);
    return revision;
  }
  void _exactOwnReleaseReceipt(String raw,String ticket,int revision){
    final wire=_StaffCategoryWire(raw),row=wire._object(3,(key)=>switch(key){
      'ticketId'=>wire._string(),'reviewedRevision'||'recordedOpenRevision'=>wire._revision(),_=>throw _invalid,
    });wire._end();
    if(_id(row,'ticketId')!=ticket||row['reviewedRevision']!=revision||
        row['recordedOpenRevision']!=revision+1){
      throw _invalid;
    }
  }
  Future<void> _readOwnReleaseReceipt(SchoolMembership school,_StaffClaimScope scope,String ticket,int revision,
      CancelToken request)async{
    await _proveStaffOwnRelease(school,scope,request);
    await _read<bool>('${_staffOwnReleasePath(school,ticket)}/receipt/$revision',
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,requirePrivateNoStore:true,
      requireExactUtf8JsonMediaType:true,rawJsonByteLimit:1024,parse:(raw){
        if(raw is! String)throw _invalid;
        _exactOwnReleaseReceipt(raw,ticket,revision);return true;
      });
    await _proveStaffOwnRelease(school,scope,request);
  }
  Future<ReviewedStaffOwnRelease> reviewOwnStaffHelpdeskRelease(SchoolMembership school,
      StaffHelpdeskResolutionTarget target,{required CancelToken cancel})async{
    if(!canOfferReviewedStaffOwnRelease(school,target))throw _forbidden;
    final item=target._item,fence=_staffOwnActionFence(),key=fence.key(school,target._item._id);
    final epoch=fence.epoch(key);
    if(epoch==null)throw _forbidden;
    await _readOwnReleaseReview(school,item._scope,item._id,cancel,expectedRevision:item.revision);
    if(!identical(fence.epoch(key),epoch)||fence.pending.containsKey(key))throw _forbidden;
    return ReviewedStaffOwnRelease._(item._scope,item._id,item.revision,epoch);
  }

  /// Explicit known reference only. The server returns no owner identity,
  /// request body, title or assignee list, just this actor's exact own revision.
  Future<ReviewedStaffOwnRelease?> reviewKnownOwnStaffHelpdeskRelease(SchoolMembership school,
      String ticket,{required CancelToken cancel})async{
    if(!_validStaffReleaseId(ticket))return null;
    final scope=_staffClaimScope(school);
    _requireStaffClaimScope(school,scope,cancel,manage:true);
    final fence=_staffOwnActionFence(),key=fence.key(school,ticket),epoch=fence.epoch(key);
    if(epoch==null||fence.pending.containsKey(key))throw _forbidden;
    final revision=await _readOwnReleaseReview(school,scope,ticket,cancel);
    if(!identical(fence.epoch(key),epoch)||fence.pending.containsKey(key))throw _forbidden;
    return ReviewedStaffOwnRelease._(scope,ticket,revision,epoch);
  }
  Future<StaffOwnReleaseOutcome> confirmReviewedStaffOwnRelease(SchoolMembership school,
      ReviewedStaffOwnRelease review,{required CancelToken cancel})async{
    final ticket=review._ticket;
    if(ticket==null||review._used)return StaffOwnReleaseOutcome.notSent;
    var sent=false;
    try{
      final scope=review._scope,fence=_staffOwnActionFence(),key=fence.key(school,ticket);
      if(fence.pending.containsKey(key))return StaffOwnReleaseOutcome.notSent;
      await _readOwnReleaseReview(school,scope,ticket,cancel,expectedRevision:review.revision);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access();
        void current(){
          _requireStaffClaimScope(school,scope,request,manage:true);
          if(cancel.isCancelled||!_session.isCurrent(lease)||review._ticket!=ticket)throw _signedOut;
        }
        current();
        if(review._used)return StaffOwnReleaseOutcome.notSent;
        final owner=fence.claim(key,review._epoch);
        if(owner==null)return StaffOwnReleaseOutcome.notSent;
        review._owner=owner;review._used=true;sent=true;
        final reply=await _dio.post<ResponseBody>(_staffOwnReleasePath(school,ticket),
          data:{'expectedRevision':review.revision},cancelToken:request,
          options:Options(followRedirects:false,responseType:ResponseType.stream,
            receiveDataWhenStatusError:false,validateStatus:(code)=>code==201||code==200,
            contentType:Headers.jsonContentType,
            headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
        current();final body=reply.data;
        if((reply.statusCode!=201&&reply.statusCode!=200)||body==null||!_staffFollowupPrivateReceipt(reply.headers)){
          request.cancel();throw _invalid;
        }
        final raw=await readBoundedUtf8Body(body.stream,maxBytes:1024,ensureCurrent:current,abort:request.cancel);
        final length=reply.headers.value('content-length');
        if(length!=null&&reply.headers.value('content-encoding')==null&&int.tryParse(length)!=utf8.encode(raw).length){
          throw _invalid;
        }
        _exactOwnReleaseReceipt(raw,ticket,review.revision);
        await _readOwnReleaseReceipt(school,scope,ticket,review.revision,request);
        current();fence.finish(key,owner);
        return reply.statusCode==201?StaffOwnReleaseOutcome.recorded:StaffOwnReleaseOutcome.observed;
      });
    }catch(_){return sent?StaffOwnReleaseOutcome.uncertain:StaffOwnReleaseOutcome.notSent;}
  }
  Future<StaffOwnReleaseOutcome> checkReviewedStaffOwnRelease(SchoolMembership school,
      ReviewedStaffOwnRelease review,{required CancelToken cancel})async{
    final ticket=review._ticket,owner=review._owner;
    if(ticket==null||owner==null)return StaffOwnReleaseOutcome.uncertain;
    try{
      await _readOwnReleaseReceipt(school,review._scope,ticket,review.revision,cancel);
      if(review._ticket!=ticket)return StaffOwnReleaseOutcome.uncertain;
      final fence=_staffOwnActionFence();fence.finish(fence.key(school,ticket),owner);
      return StaffOwnReleaseOutcome.observed;
    }catch(_){return StaffOwnReleaseOutcome.uncertain;}
  }
}
