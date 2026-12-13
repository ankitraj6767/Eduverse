part of 'school_directory.dart';

const _staffCirculationPageSize = 20;
final _staffAccession = RegExp(r'^[A-Z0-9][A-Z0-9.-]{0,39}$');

typedef _StaffCirculationScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

final class StaffCirculationCursor {
  const StaffCirculationCursor._(this._scope, this._last);
  final _StaffCirculationScope _scope;
  final String _last;
}

final class StaffCirculationLoan {
  const StaffCirculationLoan._(
    this._scope,
    this._identity,
    this.title,
    this.accessionCode,
    this.borrower,
    this.issuedOn,
    this.dueOn,
    this.returnedOn, [
    this.canReviewReturn = false,
  ]);

  final _StaffCirculationScope _scope;
  final (String loan, String book, String copy, String borrower) _identity;
  final String title;
  final String accessionCode;
  final String borrower;
  final DateTime issuedOn;
  final DateTime dueOn;
  final DateTime? returnedOn;
  final bool canReviewReturn;

  StaffCirculationLoan _withReturnReview() => StaffCirculationLoan._(
    _scope,
    _identity,
    title,
    accessionCode,
    borrower,
    issuedOn,
    dueOn,
    returnedOn,
    true,
  );

  static StaffCirculationLoan _parse(
    _StaffCirculationScope scope,
    Object? raw,
  ) {
    if (raw is! Map<String, Object?> ||
        raw.length != (raw.containsKey('returnedOn') ? 10 : 9)) {
      throw _invalid;
    }
    final accession = _field(raw, 'accessionCode', 40);
    if (_staffAccession.stringMatch(accession) != accession) throw _invalid;
    final issued = _date(raw, 'issuedOn');
    final due = _date(raw, 'dueOn');
    final returned = raw['returnedOn'] == null
        ? null
        : _date(raw, 'returnedOn');
    if (due.isBefore(issued) || (returned?.isBefore(issued) ?? false)) {
      throw _invalid;
    }
    String plain(String key, int size) {
      final value = _field(raw, key, size);
      if (_curriculumControls.hasMatch(value)) throw _invalid;
      return value;
    }

    return StaffCirculationLoan._(
      scope,
      (_id(raw), _id(raw, 'bookId'), _id(raw, 'copyId'), _id(raw, 'studentId')),
      plain('title', 180),
      accession,
      plain('studentName', 160),
      issued,
      due,
      returned,
    );
  }
}

final class StaffCirculationPage {
  const StaffCirculationPage._(
    this.loans,
    this.next,
    this.schoolToday,
    this.canReviewIssue,
  );
  final bool canReviewIssue;
  final List<StaffCirculationLoan> loans;
  final StaffCirculationCursor? next;
  final DateTime schoolToday;
}

extension StaffCirculationDirectory on SchoolDirectory {
  String _staffCirculationRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/library';

  _StaffCirculationScope _staffCirculationScope(SchoolMembership school) => (
    _staffCirculationAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  bool _currentStaffCirculation(
    SchoolMembership school,
    _StaffCirculationScope scope,
    CancelToken cancel,
  ) =>
      !cancel.isCancelled &&
      !_session.protectedReadsSuspended &&
      _session.phase == SessionPhase.signedIn &&
      school.canReadStaffCirculation &&
      scope == _staffCirculationScope(school);

  Future<({DateTime schoolToday, bool canManage})> _proveStaffCirculation(
    SchoolMembership school,
    _StaffCirculationScope scope,
    CancelToken cancel, {
    bool requireReturnAuthority = false,
    bool strictEnvelope = false,
  }) async {
    bool current() => _currentStaffCirculation(school, scope, cancel);

    if (!current()) throw _forbidden;
    final member = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: requireReturnAuthority || strictEnvelope,
    )).where((row) => row.id == school.id).firstOrNull;
    if (!current() ||
        member?.canReadStaffCirculation != true ||
        (requireReturnAuthority &&
            (!school.canManageStaffCirculation ||
                member?.canManageStaffCirculation != true))) {
      throw _forbidden;
    }
    final capability = await _readStaffCirculationWire(
      '${_staffCirculationRoot(school)}/loan-capabilities',
      school,
      scope,
      _StaffCirculationWire.capability,
      cancel: cancel,
      exactPrivateEnvelope: requireReturnAuthority || strictEnvelope,
      parse: (raw) {
        if (raw is! Map<String, Object?> ||
            raw.length != 3 ||
            raw['canIssue'] is! bool ||
            raw['canRead'] is! bool) {
          throw _invalid;
        }
        if (raw['canRead'] != true ||
            (requireReturnAuthority && raw['canIssue'] != true)) {
          throw _forbidden;
        }
        return (
          schoolToday: _date(raw, 'schoolToday'),
          canManage:
              school.canManageStaffCirculation &&
              member?.canManageStaffCirculation == true &&
              raw['canIssue'] == true,
        );
      },
    );
    if (!current()) throw _forbidden;
    return capability;
  }

  Future<StaffCirculationPage> staffCirculationLoans(
    SchoolMembership school, {
    StaffCirculationCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffCirculationScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final before = await _proveStaffCirculation(school, scope, cancel);
    final rows = await _readStaffCirculationWire<List<StaffCirculationLoan>>(
      '${_staffCirculationRoot(school)}/loans',
      school,
      scope,
      _StaffCirculationWire.list,
      query: {'limit': _staffCirculationPageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (raw) {
        if (raw is! List || raw.length > _staffCirculationPageSize) {
          throw _invalid;
        }
        var last = after?._last;
        final page = <StaffCirculationLoan>[];
        for (final item in raw) {
          final loan = StaffCirculationLoan._parse(scope, item);
          final current = loan._identity.$1;
          if (last != null && current.compareTo(last) <= 0) throw _invalid;
          page.add(loan);
          last = current;
        }
        return List.unmodifiable(page);
      },
    );
    final day = await _proveStaffCirculation(school, scope, cancel);
    return StaffCirculationPage._(
      rows,
      rows.length == _staffCirculationPageSize
          ? StaffCirculationCursor._(scope, rows.last._identity.$1)
          : null,
      day.schoolToday,
      before.canManage &&
          day.canManage &&
          before.schoolToday == day.schoolToday,
    );
  }

  Future<({StaffCirculationLoan loan, DateTime schoolToday})>
  exactStaffCirculationLoan(
    SchoolMembership school,
    StaffCirculationLoan selected, {
    required CancelToken cancel,
    StaffCatalogCopyLoan? fromCatalog,
  }) async {
    final scope = _staffCirculationScope(school);
    if (selected._scope != scope) throw _forbidden;
    final origin = fromCatalog;
    if (origin != null) {
      final (loan, book, copy, _) = selected._identity;
      if (origin._loan != loan ||
          origin._copy._book != book ||
          origin._copy._id != copy ||
          origin._copy.accession != selected.accessionCode) {
        throw _forbidden;
      }
      await _proveStaffCatalogCopyLoanScope(
        school,
        origin._copy,
        scope,
        cancel,
      );
    }
    final before = await _proveStaffCirculation(
      school,
      scope,
      cancel,
      strictEnvelope: origin != null,
    );
    final detail = await _readStaffCirculationWire<StaffCirculationLoan>(
      '${_staffCirculationRoot(school)}/loans/${selected._identity.$1}',
      school,
      scope,
      _StaffCirculationWire.detail,
      cancel: cancel,
      exactPrivateEnvelope: origin != null,
      parse: (raw) {
        final next = StaffCirculationLoan._parse(scope, raw);
        if (next._identity != selected._identity ||
            (origin != null && next.accessionCode != selected.accessionCode) ||
            next.issuedOn != selected.issuedOn ||
            next.dueOn != selected.dueOn ||
            (selected.returnedOn != null &&
                next.returnedOn != selected.returnedOn)) {
          throw _invalid;
        }
        return next;
      },
    );
    final after = await _proveStaffCirculation(
      school,
      scope,
      cancel,
      strictEnvelope: origin != null,
    );
    if (origin != null) {
      await _proveStaffCatalogCopyLoanScope(
        school,
        origin._copy,
        scope,
        cancel,
      );
    }
    return (
      loan: detail.returnedOn == null && before.canManage && after.canManage
          ? detail._withReturnReview()
          : detail,
      schoolToday: after.schoolToday,
    );
  }

  Future<T> _readStaffCirculationWire<T>(
    String path,
    SchoolMembership school,
    _StaffCirculationScope scope,
    _StaffCirculationWire projection, {
    Map<String, Object>? query,
    required CancelToken cancel,
    bool exactPrivateEnvelope = false,
    void Function()? beforeReturnSend,
    required T Function(Object?) parse,
  }) async {
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }

    bool current() =>
        _currentStaffCirculation(school, scope, cancel) &&
        _session.isCurrent(lease);
    if (!current()) throw _signedOut;
    try {
      beforeReturnSend?.call();
      final response = await _dio.request<ResponseBody>(
        path,
        queryParameters: query,
        cancelToken: cancel,
        options: Options(
          method: beforeReturnSend == null ? 'GET' : 'PUT',
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      final body = response.data;
      if (body == null) throw _invalid;
      if (exactPrivateEnvelope && !_staffReturnPrivateJson(response.headers)) {
        cancel.cancel();
        throw _invalid;
      }
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!current()) {
          if (!cancel.isCancelled) cancel.cancel();
          throw _signedOut;
        }
        if (chunk.length > projection.maxBytes - bytes.length) {
          cancel.cancel(); // Dio may still be consuming upstream.
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!current()) throw _signedOut;
      final raw = _StaffCirculationJson(utf8.decode(bytes)).parse(projection);
      return parse(raw);
    } on DioException catch (failure) {
      if (!current()) throw _signedOut;
      throw switch (failure.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } on DirectoryFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw _signedOut;
      throw _unavailable;
    }
  }
}

enum _StaffCirculationWire {
  capability(512),
  copyPointer(512),
  detail(4096),
  list(96 * 1024);

  const _StaffCirculationWire(this.maxBytes);

  // Leave space for valid JSON escapes and whitespace, but never decode an
  // unbounded response or accept more than one bounded page.
  final int maxBytes;
}

// Each projection is a flat scalar object, or one array of these objects.
// Decode individual string tokens, never a Map from the original JSON, so
// literal and escape-equivalent names are both detected as duplicates.
final class _StaffCirculationJson {
  _StaffCirculationJson(this._text);

  final String _text;
  int _at = 0;

  Object parse(_StaffCirculationWire projection) {
    final Object value;
    if (projection == _StaffCirculationWire.list) {
      final list = <Map<String, Object?>>[];
      _require(0x5b);
      if (!_take(0x5d)) {
        do {
          if (list.length == _staffCirculationPageSize) throw _invalid;
          list.add(_record(_StaffCirculationWire.detail));
        } while (_take(0x2c));
        _require(0x5d);
      }
      value = list;
    } else {
      value = _record(projection);
    }
    _skipWhitespace();
    if (_at != _text.length) throw _invalid;
    return value;
  }

  Map<String, Object?> _record(_StaffCirculationWire projection) {
    final fields = <String, Object?>{};
    _require(0x7b);
    do {
      final key = _string();
      if (fields.containsKey(key)) throw _invalid;
      _require(0x3a);
      fields[key] = switch (projection) {
        _StaffCirculationWire.copyPointer when key == 'loanId' => _string(),
        _StaffCirculationWire.copyPointer => throw _invalid,
        _StaffCirculationWire.capability => switch (key) {
              'schoolToday' => _string(),
              'canIssue' || 'canRead' => _boolean(),
              _ => throw _invalid,
            },
        _ => switch (key) {
              'id' ||
              'bookId' ||
              'copyId' ||
              'studentId' ||
              'title' ||
              'accessionCode' ||
              'studentName' ||
              'issuedOn' ||
              'dueOn' => _string(),
              'returnedOn' => _literal('null') ? null : _string(),
              _ => throw _invalid,
            },
      };
    } while (_take(0x2c));
    _require(0x7d);
    return fields;
  }

  String _string() {
    _skipWhitespace();
    final start = _at;
    _require(0x22);
    while (_at < _text.length) {
      final token = _text.codeUnitAt(_at++);
      if (token == 0x22) {
        final result = jsonDecode(_text.substring(start, _at));
        if (result is! String) throw _invalid;
        return result;
      }
      if (token == 0x5c) _at++; // jsonDecode validates the full escape.
    }
    throw _invalid;
  }

  bool _boolean() {
    if (_literal('true')) return true;
    if (_literal('false')) return false;
    throw _invalid;
  }

  bool _literal(String token) {
    _skipWhitespace();
    if (!_text.startsWith(token, _at)) return false;
    _at += token.length;
    return true;
  }

  bool _take(int token) {
    _skipWhitespace();
    if (_at == _text.length || _text.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void _require(int token) {
    if (!_take(token)) throw _invalid;
  }

  void _skipWhitespace() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}
