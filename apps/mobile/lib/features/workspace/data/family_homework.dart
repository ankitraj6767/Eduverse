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

/// Owns one explicit expansion, including the exact bearer lifetime of its
/// private result. Once retired, neither clock rollback nor same-token reuse
/// can restore its instructions.
final class FamilyHomeworkInstructionRead {
  FamilyHomeworkInstructionRead._(this._scope, this._assignment, this._session)
      : _generation = _session.generation, _epoch = _session.protectedReadEpoch;
  final _FamilyScope _scope;
  final FamilyHomework _assignment;
  final WorkspaceSession _session;
  final int _generation, _epoch;
  final CancelToken _transport = CancelToken();
  AccessLease? _lease;
  void Function()? _cleanup;
  bool _retired = false, _started = false;
  String? _instructions;

  ({bool current, String? instructions}) get snapshot {
    final lease = _lease;
    if (!_retired && (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || _generation != _session.generation ||
        _epoch != _session.protectedReadEpoch ||
        (lease != null && !_session.isCurrentBearer(lease)))) {
      forget();
    }
    return (current: !_retired, instructions: _retired ? null : _instructions);
  }

  void forget() {
    if (_retired) return;
    _retired = true;
    _instructions = null;
    _lease = null;
    _cleanup?.call();
    _cleanup = null;
    if (!_transport.isCancelled) _transport.cancel();
  }
}

/// Check decoded keys of the one row only. The caller has already validated
/// full JSON syntax and the single-row shape; optional/ignored values remain
/// compatible with the existing parser, including nested JSON values.
void _requireUniqueFamilyHomeworkRowKeys(String raw) {
  final wire = _StaffCategoryWire(raw);
  wire._require(0x5b);
  wire._require(0x7b);
  final names = <String>{};
  if (!wire._take(0x7d)) {
    do {
      if (!names.add(wire._string())) throw _invalid;
      wire._require(0x3a);
      int depth = 0;
      while (wire._at < wire._wire.length) {
        wire._space();
        if (wire._at == wire._wire.length) break;
        final token = wire._wire.codeUnitAt(wire._at);
        if (token == 0x22) {
          wire._string();
          continue;
        }
        if (depth == 0 && (token == 0x2c || token == 0x7d)) break;
        if (token == 0x7b || token == 0x5b) depth++;
        if (token == 0x7d || token == 0x5d) depth--;
        if (depth < 0) throw _invalid;
        wire._at++;
      }
      if (depth != 0) throw _invalid;
    } while (wire._take(0x2c));
    wire._require(0x7d);
  }
  wire._require(0x5d);
  wire._end();
}

extension FamilyHomeworkDirectory on SchoolDirectory {
  FamilyHomeworkInstructionRead prepareFamilyHomeworkInstructions(
    SchoolMembership school, FamilyAccess family, FamilyHomework shown,
  ) {
    final scope = _familyScope(school);
    if (_session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended ||
        family._scope != scope || shown._scope != scope) {
      throw _forbidden;
    }
    return FamilyHomeworkInstructionRead._(scope, shown, _session);
  }

  Future<void> readFamilyHomeworkInstructions(
    SchoolMembership school,
    FamilyAccess family,
    FamilyHomework shown, {
    required FamilyHomeworkInstructionRead owner,
  }) async {
    final scope = _familyScope(school);
    if (owner._started || owner._scope != scope || family._scope != scope ||
        shown._scope != scope || !identical(owner._assignment, shown) ||
        !identical(owner._session, _session)) {
      throw _forbidden;
    }
    owner._started = true;
    void current() {
      if (!owner.snapshot.current || owner._transport.isCancelled ||
          family._scope != scope || shown._scope != scope ||
          scope != _familyScope(school)) {
        throw _forbidden;
      }
    }

    Future<String?> read(AccessLease lease, String after) async {
      ResponseBody? remaining;
      try {
        current();
        final response = await _dio.get<ResponseBody>(
          '/api/v1/schools/${school.id}/my-homework',
          queryParameters: {'limit': 1, 'after': after},
          cancelToken: owner._transport,
          options: Options(responseType: ResponseType.stream, followRedirects: false,
            receiveDataWhenStatusError: false, validateStatus: (status) => status == 200,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
              'Cache-Control': 'no-store'}),
        );
        remaining = response.data;
        current();
        final body = remaining, envelope = _classCreationEnvelope(response.headers, 32 * 1024);
        if (body == null || response.statusCode != 200 ||
            !_staffFollowupPrivateReceipt(response.headers)) {
          throw _invalid;
        }
        remaining = null;
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 32 * 1024,
          ensureCurrent: current, abort: owner._transport.cancel,
          cancellation: owner._transport.whenCancel);
        if (envelope.identity && envelope.length != null &&
            utf8.encode(raw).length != envelope.length) {
          throw _invalid;
        }
        current();
        final list = jsonDecode(raw);
        if (list is! List<Object?> || list.length > 1) throw _invalid;
        if (list.isEmpty) return null;
        final row = list.single;
        if (row is! Map<String, Object?>) throw _invalid;
        _requireUniqueFamilyHomeworkRowKeys(raw);
        // A removed or withdrawn row may leave its successor in this page.
        // That successor does not belong to the selected card.
        final id = _id(row);
        if (id.compareTo(after) <= 0) throw _invalid;
        if (id != shown._homeworkId) return null;
        final exact = FamilyHomework._parse(row, scope: scope);
        if (exact.title != shown.title || exact.classLabel != shown.classLabel ||
            exact.section != shown.section || exact.subjectLabel != shown.subjectLabel ||
            exact.dueOn != shown.dueOn) {
          return null;
        }
        current();
        return exact.instructions;
      } finally {
        if (remaining case final body?) {
          if (!owner._transport.isCancelled) owner._transport.cancel();
          unawaited(_detachClassNoticeCreationBody(body));
        }
      }
    }

    try {
      current();
      final after = _ownHomeworkPredecessor(shown._homeworkId);
      if (after == null) throw _invalid;
      final lease = await _session.access();
      current();
      owner._lease = lease;
      owner._cleanup = _session.registerAccessCleanup(lease, owner.forget);
      current();
      final text = await Future.any<String?>([
        read(lease, after),
        owner._transport.whenCancel.then<String?>((_) => throw _unavailable),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        owner.forget(); throw _unavailable;
      });
      current();
      if (text == null) { owner.forget(); return; }
      owner._instructions = text;
    } on DirectoryFailure {
      owner.forget();
      rethrow;
    } on NoWorkspaceSession {
      owner.forget();
      throw _signedOut;
    } catch (_) {
      owner.forget();
      throw _unavailable;
    }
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
