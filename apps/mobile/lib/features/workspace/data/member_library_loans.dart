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
    this._cursor,
    this.title,
    this.author,
    this.issuedOn,
    this.dueOn,
    this.returnedOn,
  );

  final String _cursor;
  final String title;
  final String? author;
  final DateTime issuedOn;
  final DateTime dueOn;
  final DateTime? returnedOn;

  static MemberLibraryLoan _parse(Map<String, Object?> row) {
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
    await _verifyLibraryLoanAccess(school, scope, cancel);
    String? name;
    final path = '/api/v1/schools/${school.id}/my-library/loans';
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
    final rows = await _get(
      child == null ? path : '$path/children/${child._student}',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: MemberLibraryLoan._parse,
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
}
