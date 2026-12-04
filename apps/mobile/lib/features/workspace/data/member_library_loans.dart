part of 'school_directory.dart';

class LibraryLoanChild {
  const LibraryLoanChild._(
    this._scope,
    this._student,
    this._before,
    this.displayName,
  );
  final _LibraryScope _scope;
  final String _student;
  final LinkedChildCursor? _before;
  final String displayName;
}

class LibraryLoanChildCursor {
  const LibraryLoanChildCursor._(this._scope, this._next);
  final _LibraryScope _scope;
  final LinkedChildCursor _next;
}

class LibraryLoanChildrenPage {
  const LibraryLoanChildrenPage._(this.children, this.next);
  final List<LibraryLoanChild> children;
  final LibraryLoanChildCursor? next;
}

class LibraryLoanCursor {
  const LibraryLoanCursor._(this._scope, this._student, this._last);
  final _LibraryScope _scope;
  final String? _student;
  final String _last;
}

class MemberLibraryLoan {
  const MemberLibraryLoan._(
    this._scope,
    this._student,
    this._cursor,
    this.title,
    this.author,
    this.issuedOn,
    this.dueOn,
    this.returnedOn,
  );

  final _LibraryScope _scope;
  final String? _student;
  final String _cursor;
  final String title;
  final String? author;
  final DateTime issuedOn;
  final DateTime dueOn;
  final DateTime? returnedOn;

  static MemberLibraryLoan _parse(
    _LibraryScope scope,
    String? student,
    Map<String, Object?> row,
  ) {
    final title = _field(row, 'title', 180);
    final author = row['author'] == null ? null : _field(row, 'author', 160);
    final issued = _date(row, 'issuedOn');
    final due = _date(row, 'dueOn');
    final returned = row['returnedOn'] == null
        ? null
        : _date(row, 'returnedOn');
    if (_libraryControls.hasMatch(title) ||
        (author != null && _libraryControls.hasMatch(author)) ||
        due.isBefore(issued) ||
        (returned != null && returned.isBefore(issued))) {
      throw _invalid;
    }
    return MemberLibraryLoan._(
      scope,
      student,
      _id(row, 'cursor'),
      title,
      author,
      issued,
      due,
      returned,
    );
  }
}

class MemberLibraryLoansPage {
  const MemberLibraryLoansPage._(this.verifiedChildName, this.loans, this.next);
  final String? verifiedChildName;
  final List<MemberLibraryLoan> loans;
  final LibraryLoanCursor? next;
}

extension MemberLibraryLoansDirectory on SchoolDirectory {
  Future<LibraryLoanChildrenPage> libraryLoanChildren(
    SchoolMembership school,
    LibraryCatalogAccess access, {
    LibraryLoanChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _libraryScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _verifyLibraryLoanAccess(school, scope, cancel);
    final page = await myChildren(school, after: after?._next, cancel: cancel);
    if (scope != _libraryScope(school)) throw _forbidden;
    return LibraryLoanChildrenPage._(
      List.unmodifiable(
        page.children.map(
          (row) => LibraryLoanChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      page.next == null ? null : LibraryLoanChildCursor._(scope, page.next!),
    );
  }

  Future<void> _verifyLibraryLoanAccess(
    SchoolMembership school,
    _LibraryScope scope,
    CancelToken? cancel,
  ) async {
    final verified = await libraryCatalogAccess(school, cancel: cancel);
    if (verified._scope != scope || scope != _libraryScope(school)) {
      throw _forbidden;
    }
  }

  String _memberLibraryLoanPath(
    SchoolMembership school,
    LibraryLoanChild? child,
  ) {
    final path = '/api/v1/schools/${school.id}/my-library/loans';
    return child == null ? path : '$path/children/${child._student}';
  }

  Future<String?> _verifyLibraryBorrower(
    SchoolMembership school,
    _LibraryScope scope,
    LibraryLoanChild? child,
    CancelToken? cancel,
  ) async {
    await _verifyLibraryLoanAccess(school, scope, cancel);
    String? name;
    if (child == null) {
      final student = await myStudent(school, cancel: cancel);
      if (student._scope != _studentHomeworkScope(school)) throw _forbidden;
    } else {
      final page = await myChildren(
        school,
        after: child._before,
        cancel: cancel,
      );
      final linked = page.children
          .where((row) => row._studentId == child._student)
          .firstOrNull;
      if (linked == null || page.familyAccess?._scope != _familyScope(school)) {
        throw _forbidden;
      }
      name = linked.displayName;
    }
    if (scope != _libraryScope(school)) throw _forbidden;
    return name;
  }

  Future<MemberLibraryLoansPage> memberLibraryLoans(
    SchoolMembership school,
    LibraryCatalogAccess access, {
    LibraryLoanChild? child,
    LibraryLoanCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _libraryScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._student != child?._student))) {
      throw _forbidden;
    }
    final name = await _verifyLibraryBorrower(school, scope, child, cancel);
    final rows = await _get(
      _memberLibraryLoanPath(school, child),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) => MemberLibraryLoan._parse(scope, child?._student, row),
    );
    if (scope != _libraryScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final loan in rows) {
      if (last != null && loan._cursor.compareTo(last) <= 0) throw _invalid;
      last = loan._cursor;
    }
    return MemberLibraryLoansPage._(
      name,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? LibraryLoanCursor._(scope, child?._student, rows.last._cursor)
          : null,
    );
  }

  Future<MemberLibraryLoan?> recheckMemberLibraryLoan(
    SchoolMembership school,
    LibraryCatalogAccess access,
    MemberLibraryLoan selected, {
    LibraryLoanChild? child,
    required CancelToken cancel,
  }) async {
    final scope = _libraryScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        selected._scope != scope ||
        selected._student != child?._student) {
      throw _forbidden;
    }
    await _verifyLibraryBorrower(school, scope, child, cancel);
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
    void ensureCurrent() {
      if (!_session.isCurrent(lease) || scope != _libraryScope(school)) {
        throw _signedOut;
      }
      if (cancel.isCancelled) throw _unavailable;
    }

    ensureCurrent();
    final exactOwn = child == null;
    final path = _memberLibraryLoanPath(school, child);
    final after = exactOwn ? null : _memberLoanPredecessor(selected._cursor);
    final MemberLibraryLoan? observed;
    try {
      final response = await _dio.get<ResponseBody>(
        exactOwn ? '$path/${selected._cursor}' : path,
        queryParameters: exactOwn ? null : {'limit': 1, 'after': ?after},
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      ensureCurrent();
      final body = response.data;
      final media = response.headers[Headers.contentTypeHeader];
      final cache = response.headers['cache-control'];
      if (response.statusCode != 200 ||
          response.headers.map.keys.any(
            (name) => name.toLowerCase() == 'content-range',
          ) ||
          media == null ||
          media.length != 1 ||
          media.single.split(';').first.trim().toLowerCase() !=
              'application/json' ||
          cache == null ||
          cache.any((value) => value.contains('"')) ||
          !cache.expand((value) => value.split(',')).any(
            (value) => value.trim().toLowerCase() == 'no-store',
          ) ||
          (exactOwn &&
              (cache.length != 1 ||
                  cache.single.trim().toLowerCase() != 'no-store')) ||
          body == null) {
        cancel.cancel();
        throw _invalid;
      }
      final raw = await readBoundedUtf8Body(
        body.stream,
        maxBytes: 4096,
        ensureCurrent: ensureCurrent,
        abort: () {
          if (!cancel.isCancelled) cancel.cancel();
        },
      );
      ensureCurrent();
      final wire = jsonDecode(raw);
      if (exactOwn) {
        if (wire is! Map<String, Object?> ||
            wire.length != 6 ||
            !wire.containsKey('author') ||
            !wire.containsKey('returnedOn')) {
          throw _invalid;
        }
        final current = MemberLibraryLoan._parse(scope, null, wire);
        if (current._cursor != selected._cursor ||
            current.issuedOn != selected.issuedOn ||
            current.dueOn != selected.dueOn ||
            (selected.returnedOn != null &&
                current.returnedOn != selected.returnedOn)) {
          throw _invalid;
        }
        observed = current;
      } else {
        if (wire is! List || wire.length > 1) throw _invalid;
        if (wire.isEmpty) {
          observed = null;
        } else {
          final row = wire.single;
          if (row is! Map<String, Object?> || !row.containsKey('returnedOn')) {
            throw _invalid;
          }
          final current = MemberLibraryLoan._parse(scope, child?._student, row);
          if (current._cursor.compareTo(selected._cursor) < 0 ||
              (current._cursor == selected._cursor &&
                  (current.issuedOn != selected.issuedOn ||
                      current.dueOn != selected.dueOn ||
                      (selected.returnedOn != null &&
                          current.returnedOn != selected.returnedOn)))) {
            throw _invalid;
          }
          observed = current;
        }
      }
    } on DioException catch (error) {
      ensureCurrent();
      final status = error.response?.statusCode;
      if (status == 401) throw _signedOut;
      // An older deployment and a neutral point miss have the same 404.
      // Neither proves absence or authorizes a wider history read.
      if (exactOwn && status == 404) throw _unavailable;
      if (status == 403 || status == 404) throw _forbidden;
      throw _unavailable;
    } on FormatException {
      throw _invalid;
    }
    await _verifyLibraryBorrower(school, scope, child, cancel);
    ensureCurrent();
    return observed?._cursor == selected._cursor ? observed : null;
  }
}

String? _memberLoanPredecessor(String id) {
  // The native cursor is the loan UUID, ordered by PostgreSQL UUID bytes.
  // There is no intervening key between a UUID and its immediate predecessor.
  final value = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (value == BigInt.zero) return null;
  final hex = (value - BigInt.one).toRadixString(16).padLeft(32, '0');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
