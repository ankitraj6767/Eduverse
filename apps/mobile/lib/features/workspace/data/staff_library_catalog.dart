part of 'school_directory.dart';

typedef _StaffCatalogScope = (Object, SchoolMembership, int, int);
typedef StaffCatalogPage<T> = ({List<T> rows, StaffCatalogCursor? next});

const _staffCatalogPageSize = 16;
const _staffCatalogWireLimit = 48 * 1024;

extension StaffLibraryCatalogGrant on SchoolMembership {
  bool get canReadStaffLibraryCatalog =>
      permissions.contains('library.read') || permissions.contains('library.manage');
}

final class StaffCatalogCursor {
  const StaffCatalogCursor._(this._scope, this._book, this._last);

  final _StaffCatalogScope _scope;
  final String? _book;
  final String _last;
}

enum StaffCatalogBookState {
  draft('Draft'),
  published('Published'),
  archived('Archived');

  const StaffCatalogBookState(this.label);
  final String label;
}

final class StaffCatalogBook {
  const StaffCatalogBook._(
    this._scope,
    this._id,
    this._revision,
    this.title,
    this.author,
    this.isbn,
    this.state,
  );

  final _StaffCatalogScope _scope;
  final String _id;
  final int _revision;
  final String title;
  final String? author;
  final String? isbn;
  final StaffCatalogBookState state;

  bool _sameRecord(StaffCatalogBook other) =>
      _scope == other._scope &&
      _id == other._id &&
      _revision == other._revision &&
      title == other.title &&
      author == other.author &&
      isbn == other.isbn &&
      state == other.state;
}

final class StaffCatalogCopy {
  const StaffCatalogCopy._(this._id, this.accession, this.retired);

  final String _id;
  final String accession;
  final bool retired;
}

extension StaffLibraryCatalogDirectory on SchoolDirectory {
  _StaffCatalogScope _staffCatalogScope(SchoolMembership school) => (
    _staffLibraryCatalogAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _staffBooksPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/library/books';

  void _assertStaffCatalogScope(
    SchoolMembership school,
    _StaffCatalogScope scope,
    CancelToken cancel,
  ) {
    if (!school.canReadStaffLibraryCatalog) throw _forbidden;
    if (cancel.isCancelled ||
        _session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn ||
        scope != _staffCatalogScope(school)) {
      throw _signedOut;
    }
  }

  Future<void> _proveStaffCatalogMembership(
    SchoolMembership school,
    _StaffCatalogScope scope,
    CancelToken cancel,
  ) async {
    _assertStaffCatalogScope(school, scope, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    );
    _assertStaffCatalogScope(school, scope, cancel);
    if (!memberships.any(
      (entry) => entry.id == school.id && entry.canReadStaffLibraryCatalog,
    )) {
      throw _forbidden;
    }
  }

  Future<Object?> _staffCatalogRead(
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    rawJsonByteLimit: _staffCatalogWireLimit,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      return jsonDecode(raw);
    },
  );

  void _checkStaffCatalogCursor(
    StaffCatalogCursor? after,
    _StaffCatalogScope scope,
    String? book,
  ) {
    if (after != null && (after._scope != scope || after._book != book)) {
      throw _forbidden;
    }
  }

  Future<StaffCatalogPage<StaffCatalogBook>> staffLibraryBooks(
    SchoolMembership school, {
    StaffCatalogCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffCatalogScope(school);
    _checkStaffCatalogCursor(after, scope, null);
    await _proveStaffCatalogMembership(school, scope, cancel);
    final payload = await _staffCatalogRead(
      _staffBooksPath(school),
      cancel,
      query: {'limit': _staffCatalogPageSize, 'after': ?after?._last},
    );
    final rows = _staffCatalogRows(payload)
        .map((value) => _parseStaffCatalogBook(value, scope))
        .toList(growable: false);
    final page = _staffCatalogPage(rows, (row) => row._id, scope, null, after);
    await _proveStaffCatalogMembership(school, scope, cancel);
    return page;
  }

  Future<StaffCatalogBook> _readExactStaffCatalogBook(
    SchoolMembership school,
    StaffCatalogBook selected,
    _StaffCatalogScope scope,
    CancelToken cancel,
  ) async {
    final exact = _parseStaffCatalogBook(
      await _staffCatalogRead(
        '${_staffBooksPath(school)}/${selected._id}',
        cancel,
      ),
      scope,
    );
    if (!exact._sameRecord(selected)) throw _forbidden;
    return exact;
  }

  Future<StaffCatalogBook> staffLibraryBook(
    SchoolMembership school,
    StaffCatalogBook selected, {
    required CancelToken cancel,
  }) async {
    final scope = _staffCatalogScope(school);
    if (selected._scope != scope) throw _forbidden;
    await _proveStaffCatalogMembership(school, scope, cancel);
    final exact = await _readExactStaffCatalogBook(school, selected, scope, cancel);
    await _proveStaffCatalogMembership(school, scope, cancel);
    return exact;
  }

  Future<StaffCatalogPage<StaffCatalogCopy>> staffLibraryCopyPage(
    SchoolMembership school,
    StaffCatalogBook selected, {
    StaffCatalogCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffCatalogScope(school);
    if (selected._scope != scope) throw _forbidden;
    _checkStaffCatalogCursor(after, scope, selected._id);
    await _proveStaffCatalogMembership(school, scope, cancel);
    // The native exact read is also a fresh library-module proof.
    await _readExactStaffCatalogBook(school, selected, scope, cancel);
    final payload = await _staffCatalogRead(
      '${_staffBooksPath(school)}/${selected._id}/copies',
      cancel,
      query: {'limit': _staffCatalogPageSize, 'after': ?after?._last},
    );
    final accessions = <String>{};
    final rows = _staffCatalogRows(payload).map((value) {
      final row = _staffCatalogObject(
        value, const {'id', 'accessionCode', 'status', 'revision'},
      );
      final accession = _field(row, 'accessionCode', 40);
      if (_staffAccession.stringMatch(accession) != accession ||
          !accessions.add(accession)) {
        throw _invalid;
      }
      _staffCatalogInteger(row['revision']);
      final retired = switch (row['status']) {
        'ACTIVE' => false,
        'RETIRED' => true,
        _ => throw _invalid,
      };
      return StaffCatalogCopy._(_id(row), accession, retired);
    }).toList(growable: false);
    final page = _staffCatalogPage(rows, (row) => row._id, scope, selected._id, after);
    await _readExactStaffCatalogBook(school, selected, scope, cancel);
    await _proveStaffCatalogMembership(school, scope, cancel);
    return page;
  }
}

int _staffCatalogInteger(Object? number) {
  if (number is! int || number < 0 || number > 9007199254740991) {
    throw _invalid;
  }
  return number;
}

Map<String, Object?> _staffCatalogObject(Object? value, Set<String> keys) {
  if (value is! Map<String, Object?> ||
      value.length != keys.length ||
      !keys.every(value.containsKey)) {
    throw _invalid;
  }
  return value;
}

List<Object?> _staffCatalogRows(Object? value) {
  if (value is! List<Object?> || value.length > _staffCatalogPageSize) {
    throw _invalid;
  }
  return value;
}

StaffCatalogPage<T> _staffCatalogPage<T>(
  List<T> rows,
  String Function(T) id,
  _StaffCatalogScope scope,
  String? book,
  StaffCatalogCursor? after,
) {
  var previous = after?._last;
  for (final row in rows) {
    final current = id(row);
    if (previous != null && current.compareTo(previous) <= 0) throw _invalid;
    previous = current;
  }
  return (
    rows: List<T>.unmodifiable(rows),
    next: rows.length == _staffCatalogPageSize
        ? StaffCatalogCursor._(scope, book, id(rows.last))
        : null,
  );
}

StaffCatalogBook _parseStaffCatalogBook(Object? value, _StaffCatalogScope scope) {
  final row = _staffCatalogObject(
    value,
    const {'id', 'title', 'author', 'isbn', 'state', 'revision',
      'activeCopies', 'availableCopies'},
  );
  final title = _field(row, 'title', 180);
  final author = row['author'] == null ? null : _field(row, 'author', 160);
  final isbn = row['isbn'] == null ? null : _field(row, 'isbn', 13);
  if (_libraryControls.hasMatch(title) ||
      (author != null && _libraryControls.hasMatch(author)) ||
      (isbn != null && !_catalogIsbn.hasMatch(isbn))) {
    throw _invalid;
  }
  // Validate the native envelope, but never expose circulation-related counts.
  if (_staffCatalogInteger(row['availableCopies']) >
      _staffCatalogInteger(row['activeCopies'])) {
    throw _invalid;
  }
  final state = switch (row['state']) {
    'DRAFT' => StaffCatalogBookState.draft,
    'PUBLISHED' => StaffCatalogBookState.published,
    'ARCHIVED' => StaffCatalogBookState.archived,
    _ => throw _invalid,
  };
  return StaffCatalogBook._(
    scope, _id(row), _staffCatalogInteger(row['revision']), title, author, isbn, state,
  );
}
