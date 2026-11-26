part of 'school_directory.dart';

final _libraryControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}]',
  unicode: true,
);
final _catalogIsbn = RegExp(r'^97[89][0-9]{10}$');

class LibraryCatalogSearch {
  const LibraryCatalogSearch._(this._literal);

  final String _literal;
  bool get isEmpty => _literal.isEmpty;

  /// Validate the literal before requests. Punctuation (including percent and
  /// underscore) is left intact; an empty term browses the published catalog.
  static LibraryCatalogSearch? tryParse(String text) {
    if (text.length > 80 || _libraryControls.hasMatch(text)) return null;
    return LibraryCatalogSearch._(text.trim());
  }
}

typedef _LibraryScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class LibraryCatalogAccess {
  const LibraryCatalogAccess._(this._scope);
  final _LibraryScope _scope;
}

class LibraryCatalogCursor {
  const LibraryCatalogCursor._(this._scope, this._search, this._last);
  final _LibraryScope _scope;
  final String _search;
  final String _last;
}

class MemberLibraryBook {
  const MemberLibraryBook._(
    this._cursor,
    this.title,
    this.author,
    this.isbn,
    this.activeCopies,
    this.availableCopies,
  );

  final String _cursor;
  final String title;
  final String? author;
  final String? isbn;
  final int activeCopies;
  final int? availableCopies;

  static MemberLibraryBook _parse(Map<String, Object?> row) {
    final title = _field(row, 'title', 180);
    final author = row['author'] == null ? null : _field(row, 'author', 160);
    final isbn = row['isbn'] == null ? null : _field(row, 'isbn', 13);
    final copies = row['activeCopies'];
    final available = row['availableCopies'];
    if (_libraryControls.hasMatch(title) ||
        (author != null && _libraryControls.hasMatch(author)) ||
        (isbn != null && !_catalogIsbn.hasMatch(isbn)) ||
        copies is! int ||
        copies < 0 ||
        copies > 9007199254740991 ||
        (row.containsKey('availableCopies') &&
            (available is! int || available < 0 || available > copies)) ||
        (row.containsKey('state') && row['state'] != 'PUBLISHED')) {
      throw _invalid;
    }
    return MemberLibraryBook._(
      _id(row, 'cursor'),
      title,
      author,
      isbn,
      copies,
      available as int?,
    );
  }
}

class LibraryCatalogPage {
  const LibraryCatalogPage._(this.books, this.next);

  final List<MemberLibraryBook> books;
  final LibraryCatalogCursor? next;
}

extension MemberLibraryDirectory on SchoolDirectory {
  _LibraryScope _libraryScope(SchoolMembership school) => (
    _memberLibraryAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<LibraryCatalogAccess> libraryCatalogAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _libraryScope(school);
    final enabled = await _getObject(
      '/api/v1/schools/${school.id}/my-library/capability',
      cancel: cancel,
      parse: (row) {
        final value = row['enabled'];
        if (value is! bool) throw _invalid;
        return value;
      },
    );
    if (!enabled || scope != _libraryScope(school)) throw _forbidden;
    return LibraryCatalogAccess._(scope);
  }

  Future<LibraryCatalogPage> memberLibraryCatalog(
    SchoolMembership school,
    LibraryCatalogAccess access,
    LibraryCatalogSearch search, {
    LibraryCatalogCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _libraryScope(school);
    if (access._scope != scope ||
        (after != null &&
            (after._scope != scope || after._search != search._literal))) {
      throw _forbidden;
    }
    final refreshed = await libraryCatalogAccess(school, cancel: cancel);
    if (refreshed._scope != scope || scope != _libraryScope(school)) {
      throw _forbidden;
    }
    final books = await _get(
      '/api/v1/schools/${school.id}/my-library',
      query: {
        'limit': SchoolDirectory.pageSize,
        if (!search.isEmpty) 'search': search._literal,
        'after': ?after?._last,
      },
      cancel: cancel,
      parse: MemberLibraryBook._parse,
    );
    if (scope != _libraryScope(school)) throw _forbidden;
    if (books.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final book in books) {
      if (last != null && book._cursor.compareTo(last) <= 0) throw _invalid;
      last = book._cursor;
    }
    return LibraryCatalogPage._(
      List.unmodifiable(books),
      books.length == SchoolDirectory.pageSize
          ? LibraryCatalogCursor._(scope, search._literal, books.last._cursor)
          : null,
    );
  }
}
