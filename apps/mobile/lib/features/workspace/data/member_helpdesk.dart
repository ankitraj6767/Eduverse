part of 'school_directory.dart';

typedef _HelpdeskScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class MemberHelpdeskAccess {
  const MemberHelpdeskAccess._(this._scope);
  final _HelpdeskScope _scope;
}

enum _HelpdeskLane { categories, tickets }

class MemberHelpdeskCursor {
  const MemberHelpdeskCursor._(this._scope, this._lane, this._last);
  final _HelpdeskScope _scope;
  final _HelpdeskLane _lane;
  final String _last;
}

class MemberHelpdeskCategory {
  const MemberHelpdeskCategory._(
    this._scope,
    this._id,
    this._before,
    this.label,
  );
  final _HelpdeskScope _scope;
  final String _id;
  final MemberHelpdeskCursor? _before;
  final String label;
}

enum MemberHelpdeskState {
  open('Open'),
  inProgress('In progress'),
  resolved('Resolved'),
  cancelled('Cancelled');

  const MemberHelpdeskState(this.label);
  final String label;
}

final _helpdeskSingleLine = RegExp(r'[\u0000-\u001f\u007f-\u009f]');
final _helpdeskMultiline = RegExp(r'[\u0000-\u0008\u000b-\u001f\u007f-\u009f]');
final _helpdeskCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$');

String? _helpdeskPlain(Object? value, int max, {bool multiline = false}) {
  if (value is! String) return null;
  final normalized = multiline ? value.replaceAll('\r\n', '\n') : value;
  if ((multiline ? _helpdeskMultiline : _helpdeskSingleLine).hasMatch(
    normalized,
  )) {
    return null;
  }
  final clean = normalized.trim();
  return clean.isEmpty || clean.length > max ? null : clean;
}

String _helpdeskField(
  Map<String, Object?> row,
  String key,
  int max, {
  bool multiline = false,
}) {
  final value = _helpdeskPlain(row[key], max, multiline: multiline);
  if (value == null) throw _invalid;
  return value;
}

class MemberHelpdeskTicket {
  const MemberHelpdeskTicket._(
    this._scope,
    this._ticketId,
    this._categoryId,
    this.categoryLabel,
    this.title,
    this.body,
    this.state,
    this.resolution,
    this.createdAt,
    this.closedAt,
    this._revision,
  );

  final _HelpdeskScope _scope;
  final String _ticketId;
  final String _categoryId;
  final String categoryLabel;
  final String title;
  final String body;
  final MemberHelpdeskState state;
  final String? resolution;
  final DateTime createdAt;
  final DateTime? closedAt;
  final int _revision;

  bool get canCancel =>
      (state == MemberHelpdeskState.open ||
          state == MemberHelpdeskState.inProgress) &&
      _revision <= 9007199254740990;

  bool _sameTicket(MemberHelpdeskTicket other) =>
      _ticketId == other._ticketId &&
      _categoryId == other._categoryId &&
      title == other.title &&
      body == other.body &&
      categoryLabel == other.categoryLabel &&
      createdAt.isAtSameMomentAs(other.createdAt);

  static MemberHelpdeskTicket _parse(
    _HelpdeskScope scope,
    Map<String, Object?> row,
  ) {
    final state = switch (row['state']) {
      'OPEN' => MemberHelpdeskState.open,
      'IN_PROGRESS' => MemberHelpdeskState.inProgress,
      'RESOLVED' => MemberHelpdeskState.resolved,
      'CANCELLED' => MemberHelpdeskState.cancelled,
      _ => throw _invalid,
    };
    final revision = row['revision'];
    final created = _directoryInstant(row, 'createdAt');
    final closed = row['closedAt'] == null
        ? null
        : _directoryInstant(row, 'closedAt');
    final resolution = row['resolution'] == null
        ? null
        : _helpdeskField(row, 'resolution', 2400, multiline: true);
    if (revision is! int ||
        revision < 0 ||
        revision > 9007199254740991 ||
        !row.containsKey('resolution') ||
        !row.containsKey('closedAt') ||
        (state == MemberHelpdeskState.resolved) != (resolution != null) ||
        ((state == MemberHelpdeskState.cancelled ||
                state == MemberHelpdeskState.resolved) !=
            (closed != null)) ||
        (closed != null && closed.isBefore(created))) {
      throw _invalid;
    }
    return MemberHelpdeskTicket._(
      scope,
      _id(row),
      _id(row, 'categoryId'),
      _helpdeskField(row, 'categoryLabel', 120),
      _helpdeskField(row, 'title', 160),
      _helpdeskField(row, 'body', 5000, multiline: true),
      state,
      resolution,
      created,
      closed,
      revision,
    );
  }
}

class MemberHelpdeskPage<T> {
  const MemberHelpdeskPage._(this.rows, this.next);

  final List<T> rows;
  final MemberHelpdeskCursor? next;
}

class ReviewedHelpdeskRequest {
  const ReviewedHelpdeskRequest._(
    this.category,
    this.title,
    this.body,
    this._operation,
  );

  final MemberHelpdeskCategory category;
  final String title;
  final String body;
  final String _operation;

  static ReviewedHelpdeskRequest? review(
    MemberHelpdeskCategory category,
    String title,
    String body,
  ) {
    final cleanTitle = _helpdeskPlain(title, 160);
    final cleanBody = _helpdeskPlain(body, 5000, multiline: true);
    if (cleanTitle == null || cleanBody == null) return null;

    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final operation =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    return ReviewedHelpdeskRequest._(
      category,
      cleanTitle,
      cleanBody,
      operation,
    );
  }
}

enum HelpdeskWriteIssue { denied, signedOut, stale, notSent, unconfirmed }

class HelpdeskWriteFailure implements Exception {
  const HelpdeskWriteFailure(this.issue);
  final HelpdeskWriteIssue issue;
}

extension MemberHelpdeskDirectory on SchoolDirectory {
  _HelpdeskScope _helpdeskScope(SchoolMembership school) => (
    _helpdeskAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _memberHelpdesk(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-helpdesk';

  Future<MemberHelpdeskAccess> memberHelpdeskAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _helpdeskScope(school);
    final enabled = await _getObject(
      '${_memberHelpdesk(school)}/capabilities',
      cancel: cancel,
      parse: (row) {
        final module = row['enabled'];
        if (module is! bool) throw _invalid;
        return module;
      },
    );
    if (!enabled || scope != _helpdeskScope(school)) throw _forbidden;
    return MemberHelpdeskAccess._(scope);
  }

  Future<void> _recheckHelpdesk(
    SchoolMembership school,
    _HelpdeskScope scope,
    CancelToken? cancel,
  ) async {
    final current = await memberHelpdeskAccess(school, cancel: cancel);
    if (current._scope != scope || scope != _helpdeskScope(school)) {
      throw _forbidden;
    }
  }

  Future<MemberHelpdeskPage<T>> _helpdeskPage<T>(
    SchoolMembership school,
    MemberHelpdeskAccess access,
    _HelpdeskLane lane,
    MemberHelpdeskCursor? after,
    CancelToken? cancel,
    T Function(_HelpdeskScope, Map<String, Object?>) parse,
    String Function(T) id,
  ) async {
    final scope = _helpdeskScope(school);
    if (access._scope != scope ||
        (after != null && (after._scope != scope || after._lane != lane))) {
      throw _forbidden;
    }
    await _recheckHelpdesk(school, scope, cancel);
    final rows = await _get(
      '${_memberHelpdesk(school)}/${lane.name}',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => parse(scope, row),
    );
    if (scope != _helpdeskScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final row in rows) {
      final next = id(row);
      if (last != null && next.compareTo(last) <= 0) throw _invalid;
      last = next;
    }
    return MemberHelpdeskPage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? MemberHelpdeskCursor._(scope, lane, id(rows.last))
          : null,
    );
  }

  Future<MemberHelpdeskPage<MemberHelpdeskCategory>> memberHelpdeskCategories(
    SchoolMembership school,
    MemberHelpdeskAccess access, {
    MemberHelpdeskCursor? after,
    CancelToken? cancel,
  }) => _helpdeskPage(school, access, _HelpdeskLane.categories, after, cancel, (
    scope,
    row,
  ) {
    final code = _field(row, 'code', 32);
    if (_helpdeskCode.stringMatch(code) != code) throw _invalid;
    return MemberHelpdeskCategory._(
      scope,
      _id(row),
      after,
      _helpdeskField(row, 'label', 120),
    );
  }, (row) => row._id);

  Future<MemberHelpdeskPage<MemberHelpdeskTicket>> memberHelpdeskTickets(
    SchoolMembership school,
    MemberHelpdeskAccess access, {
    MemberHelpdeskCursor? after,
    CancelToken? cancel,
  }) => _helpdeskPage(
    school,
    access,
    _HelpdeskLane.tickets,
    after,
    cancel,
    MemberHelpdeskTicket._parse,
    (row) => row._ticketId,
  );

  Future<MemberHelpdeskTicket> memberHelpdeskTicket(
    SchoolMembership school,
    MemberHelpdeskAccess access,
    MemberHelpdeskTicket selection, {
    CancelToken? cancel,
  }) async {
    final scope = _helpdeskScope(school);
    if (access._scope != scope || selection._scope != scope) throw _forbidden;
    await _recheckHelpdesk(school, scope, cancel);
    final current = await _getObject(
      '${_memberHelpdesk(school)}/tickets/${selection._ticketId}',
      cancel: cancel,
      parse: (wire) => MemberHelpdeskTicket._parse(scope, wire),
    );
    if (scope != _helpdeskScope(school) || !current._sameTicket(selection)) {
      throw _forbidden;
    }
    return current;
  }

  Future<MemberHelpdeskTicket> submitReviewedHelpdesk(
    SchoolMembership school,
    MemberHelpdeskAccess access,
    ReviewedHelpdeskRequest review, {
    required CancelToken cancel,
  }) async {
    final scope = _helpdeskScope(school);
    if (access._scope != scope || review.category._scope != scope) {
      throw const HelpdeskWriteFailure(HelpdeskWriteIssue.denied);
    }
    return _helpdeskWrite(
      school,
      scope,
      cancel,
      preflight: () async {
        final candidates = await memberHelpdeskCategories(
          school,
          access,
          after: review.category._before,
          cancel: cancel,
        );
        if (!candidates.rows.any(
          (row) =>
              row._id == review.category._id &&
              row.label == review.category.label,
        )) {
          throw const HelpdeskWriteFailure(HelpdeskWriteIssue.stale);
        }
      },
      path: '${_memberHelpdesk(school)}/tickets',
      method: 'POST',
      payload: {
        'categoryId': review.category._id,
        'title': review.title,
        'body': review.body,
        'operationId': review._operation,
      },
      validate: (ticket, code) =>
          ticket._categoryId == review.category._id &&
          ticket.title == review.title &&
          ticket.body == review.body &&
          (code == 200 ||
              (ticket.state == MemberHelpdeskState.open &&
                  ticket._revision == 0 &&
                  ticket.categoryLabel == review.category.label)),
    );
  }

  Future<MemberHelpdeskTicket> cancelReviewedHelpdesk(
    SchoolMembership school,
    MemberHelpdeskAccess access,
    MemberHelpdeskTicket review, {
    required CancelToken cancel,
  }) async {
    final scope = _helpdeskScope(school);
    if (access._scope != scope || review._scope != scope || !review.canCancel) {
      throw const HelpdeskWriteFailure(HelpdeskWriteIssue.denied);
    }
    return _helpdeskWrite(
      school,
      scope,
      cancel,
      preflight: () async {
        final fresh = await memberHelpdeskTicket(
          school,
          access,
          review,
          cancel: cancel,
        );
        if (!fresh.canCancel ||
            fresh._revision != review._revision ||
            fresh.state != review.state) {
          throw const HelpdeskWriteFailure(HelpdeskWriteIssue.stale);
        }
      },
      path:
          '${_memberHelpdesk(school)}/tickets/${review._ticketId}/cancellation',
      method: 'PUT',
      payload: {'expectedRevision': review._revision},
      validate: (ticket, _) =>
          ticket._sameTicket(review) &&
          ticket.state == MemberHelpdeskState.cancelled &&
          ticket._revision == review._revision + 1,
    );
  }

  Future<MemberHelpdeskTicket> _helpdeskWrite(
    SchoolMembership school,
    _HelpdeskScope scope,
    CancelToken cancel, {
    required Future<void> Function() preflight,
    required String path,
    required String method,
    required Map<String, Object?> payload,
    required bool Function(MemberHelpdeskTicket, int?) validate,
  }) async {
    const denied = HelpdeskWriteFailure(HelpdeskWriteIssue.denied);
    const signedOut = HelpdeskWriteFailure(HelpdeskWriteIssue.signedOut);
    const notSent = HelpdeskWriteFailure(HelpdeskWriteIssue.notSent);
    const unknown = HelpdeskWriteFailure(HelpdeskWriteIssue.unconfirmed);
    final AccessLease lease;
    try {
      await preflight();
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden => denied,
        DirectoryFailureKind.signInRequired => signedOut,
        _ => notSent,
      };
    } on HelpdeskWriteFailure {
      rethrow;
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _helpdeskScope(school);
    if (!current()) throw signedOut;
    try {
      final response = await _dio.request<Object?>(
        path,
        data: payload,
        cancelToken: cancel,
        options: Options(
          method: method,
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (status) =>
              status == 200 || (method == 'POST' && status == 201),
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      final body = response.data;
      if (body is! Map<String, Object?>) throw unknown;
      final ticket = MemberHelpdeskTicket._parse(scope, body);
      if (!validate(ticket, response.statusCode)) throw unknown;
      return ticket;
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        401 => signedOut,
        403 => denied,
        400 ||
        404 ||
        409 => const HelpdeskWriteFailure(HelpdeskWriteIssue.stale),
        _ => unknown,
      };
    } on HelpdeskWriteFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unknown;
    }
  }
}
