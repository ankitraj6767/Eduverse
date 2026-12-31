part of 'school_directory.dart';

typedef _StaffCatalogScope = (Object, SchoolMembership, int, int);
typedef StaffCatalogPage<T> = ({List<T> rows, StaffCatalogCursor? next});

const _staffCatalogPageSize = 16;
const _staffCatalogWireLimit = 48 * 1024;

extension StaffLibraryCatalogGrant on SchoolMembership {
  bool get canReadStaffLibraryCatalog =>
      permissions.contains('library.read') || permissions.contains('library.manage');

  bool get canRetireStaffCatalogCopy => permissions.contains('library.manage');
}

typedef StaffLibraryInventorySummary = ({
  BigInt draftTitles,
  BigInt publishedTitles,
  BigInt archivedTitles,
  BigInt activeCopies,
  BigInt retiredCopies,
});

const _staffLibraryInventoryFields = {
  'draftTitles',
  'publishedTitles',
  'archivedTitles',
  'activeCopies',
  'retiredCopies',
};
final _staffLibraryInventoryMax = BigInt.parse('9223372036854775807');

BigInt _readLibraryInventoryCount(_StaffCategoryWire wire) {
  wire._space();
  final start = wire._at;
  while (wire._at < wire._wire.length) {
    final unit = wire._wire.codeUnitAt(wire._at);
    if (unit < 0x30 || unit > 0x39) break;
    if (++wire._at - start > 19) throw _invalid;
  }
  final raw = wire._wire.substring(start, wire._at);
  if (raw.isEmpty || (raw.length > 1 && raw.startsWith('0'))) throw _invalid;
  final count = BigInt.parse(raw);
  if (count > _staffLibraryInventoryMax) throw _invalid;
  return count;
}

StaffLibraryInventorySummary _parseStaffLibraryInventorySummary(Object? raw) {
  if (raw is! String) throw _invalid;
  final wire = _StaffCategoryWire(raw);
  final counts = wire._object(_staffLibraryInventoryFields.length, (field) {
    if (!_staffLibraryInventoryFields.contains(field)) throw _invalid;
    return _readLibraryInventoryCount(wire);
  });
  wire._end();
  return (
    draftTitles: counts['draftTitles']! as BigInt,
    publishedTitles: counts['publishedTitles']! as BigInt,
    archivedTitles: counts['archivedTitles']! as BigInt,
    activeCopies: counts['activeCopies']! as BigInt,
    retiredCopies: counts['retiredCopies']! as BigInt,
  );
}

final class StaffCatalogCursor {
  const StaffCatalogCursor._(this._scope, this._book, this._last, this._state, this._search);

  final _StaffCatalogScope _scope;
  final String? _book;
  final String _last;
  final StaffCatalogBookState? _state;
  final String _search;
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
  const StaffCatalogCopy._(
    this._scope,
    this._book,
    this._id,
    this.accession,
    this.retired,
    this._revision,
  );

  final _StaffCatalogScope _scope;
  final String _book;
  final String _id;
  final String accession;
  final bool retired;
  final int _revision;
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
    String? book, {
    StaffCatalogBookState? state,
    String search = '',
  }) {
    if (after != null && (after._scope != scope || after._book != book || after._state != state || after._search != search)) {
      throw _forbidden;
    }
  }

  /// A separate whole-school read; never infer counts from a register page.
  Future<StaffLibraryInventorySummary> staffLibraryInventorySummary(
    SchoolMembership school, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _staffCatalogScope(school);

    Future<void> proveMembership() async {
      _assertStaffCatalogScope(school, scope, request);
      final memberships = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      _assertStaffCatalogScope(school, scope, request);
      if (!memberships.any(
        (member) => member.id == school.id && member.canReadStaffLibraryCatalog,
      )) {
        throw _forbidden;
      }
    }

    await proveMembership();
    final summary = await _read(
      '/api/v1/schools/${school.id}/library/inventory-summary',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024,
      parse: _parseStaffLibraryInventorySummary,
    );
    await proveMembership();
    return summary;
  });

  Future<StaffCatalogPage<StaffCatalogBook>> staffLibraryBooks(
    SchoolMembership school, {
    StaffCatalogCursor? after,
    StaffCatalogBookState? state,
    LibraryCatalogSearch? search,
    required CancelToken cancel,
  }) async {
    final scope = _staffCatalogScope(school);
    final literal = search?._literal ?? '';
    _checkStaffCatalogCursor(after, scope, null, state: state, search: literal);
    await _proveStaffCatalogMembership(school, scope, cancel);
    final payload = await _staffCatalogRead(
      _staffBooksPath(school),
      cancel,
      query: {'limit': _staffCatalogPageSize, 'after': ?after?._last,
        'state': ?state?.name.toUpperCase(),
        if (literal.isNotEmpty) 'search': literal},
    );
    final rows = _staffCatalogRows(payload)
        .map((value) => _parseStaffCatalogBook(value, scope))
        .toList(growable: false);
    if (state != null && rows.any((row) => row.state != state)) throw _invalid;
    final page = _staffCatalogPage(rows, (row) => row._id, scope, null, after, state: state, search: literal);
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
      final revision = _staffCatalogInteger(row['revision']);
      final retired = switch (row['status']) {
        'ACTIVE' => false,
        'RETIRED' => true,
        _ => throw _invalid,
      };
      return StaffCatalogCopy._(
        scope,
        selected._id,
        _id(row),
        accession,
        retired,
        revision,
      );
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
  StaffCatalogCursor? after, {
  StaffCatalogBookState? state,
  String search = '',
}) {
  var previous = after?._last;
  for (final row in rows) {
    final current = id(row);
    if (previous != null && current.compareTo(previous) <= 0) throw _invalid;
    previous = current;
  }
  return (
    rows: List<T>.unmodifiable(rows),
    next: rows.length == _staffCatalogPageSize
        ? StaffCatalogCursor._(scope, book, id(rows.last), state, search)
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

/// Private discovery result from the selected accession, not a loan receipt.
final class StaffCatalogCopyLoan {
  const StaffCatalogCopyLoan._(this._copy, this._loan);

  final StaffCatalogCopy _copy;
  final String _loan;
}

extension StaffCatalogCopyLoanDirectory on SchoolDirectory {
  Future<void> _proveStaffCatalogCopyLoanScope(
    SchoolMembership school,
    StaffCatalogCopy copy,
    _StaffCirculationScope circulation,
    CancelToken cancel,
  ) async {
    _assertStaffCatalogScope(school, copy._scope, cancel);
    if (!_currentStaffCirculation(school, circulation, cancel)) throw _forbidden;
    final rows = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
    )).where((row) => row.id == school.id);
    _assertStaffCatalogScope(school, copy._scope, cancel);
    if (!_currentStaffCirculation(school, circulation, cancel) ||
        rows.length != 1 ||
        !rows.single.canReadStaffLibraryCatalog ||
        !rows.single.canReadStaffCirculation) {
      throw _forbidden;
    }
  }

  Future<StaffCatalogCopyLoan> checkStaffCatalogCopyLoan(
    SchoolMembership school,
    StaffCatalogBook book,
    StaffCatalogCopy copy, {
    required CancelToken cancel,
  }) async {
    if (book._scope != copy._scope || book._id != copy._book) throw _forbidden;
    final circulation = _staffCirculationScope(school);
    await _proveStaffCatalogCopyLoanScope(school, copy, circulation, cancel);
    final loan = await _readStaffCirculationWire(
      '${_staffBooksPath(school)}/${copy._book}/copies/${copy._id}/current-loan',
      school,
      circulation,
      _StaffCirculationWire.copyPointer,
      cancel: cancel,
      exactPrivateEnvelope: true,
      parse: (body) {
        if (body is! Map<String, Object?> || body.length != 1) throw _invalid;
        return _id(body, 'loanId');
      },
    );
    await _proveStaffCatalogCopyLoanScope(school, copy, circulation, cancel);
    return StaffCatalogCopyLoan._(copy, loan);
  }

  /// A second explicit GET, not permission to reveal a new or returned loan.
  Future<StaffCirculationLoan> openStaffCatalogCopyLoan(
    SchoolMembership school,
    StaffCatalogCopyLoan pointer, {
    required CancelToken cancel,
  }) async {
    final copy = pointer._copy;
    final circulation = _staffCirculationScope(school);
    await _proveStaffCatalogCopyLoanScope(school, copy, circulation, cancel);
    final loan = await _readStaffCirculationWire(
      '${_staffCirculationRoot(school)}/loans/${pointer._loan}',
      school,
      circulation,
      _StaffCirculationWire.detail,
      cancel: cancel,
      exactPrivateEnvelope: true,
      parse: (body) {
        final result = StaffCirculationLoan._parse(circulation, body);
        final (id, book, physicalCopy, _) = result._identity;
        if (id != pointer._loan ||
            book != copy._book ||
            physicalCopy != copy._id ||
            result.accessionCode != copy.accession ||
            result.returnedOn != null) {
          throw _invalid;
        }
        return result;
      },
    );
    await _proveStaffCatalogCopyLoanScope(school, copy, circulation, cancel);
    // The existing separate circulation view must qualify return independently.
    return loan;
  }
}

enum StaffCatalogAccessionStatus { activeRecord, permanentlyRetired }

final _staffAccessionInput = RegExp(r'^[A-Za-z0-9][A-Za-z0-9.-]{0,39}$');

/// Matches the existing native/Web ASCII convention, without Unicode folding.
String? normalizeStaffCatalogAccession(String raw) {
  if (raw.length > 128) return null;
  final text = raw.trim();
  if (_staffAccessionInput.stringMatch(text) != text) return null;
  return text.toUpperCase();
}

extension StaffCatalogAccessionDirectory on SchoolDirectory {
  /// This existing POST is a deliberate read, not an inventory or loan write.
  Future<StaffCatalogAccessionStatus> checkStaffCatalogAccession(
    SchoolMembership school,
    StaffCatalogBook book,
    String raw, {
    required CancelToken cancel,
  }) async {
    final code = normalizeStaffCatalogAccession(raw);
    if (code == null) throw _invalid;
    final scope = _staffCatalogScope(school);
    if (book._scope != scope) throw _forbidden;
    final path = '${_staffBooksPath(school)}/${book._id}';
    return _withStaffFollowupTransport(cancel, (request) {
      Future<StaffCatalogAccessionStatus> observe() async {
        void current() => _assertStaffCatalogScope(school, scope, request);

        Future<void> proveInventory() async {
          current();
          final exact = (await _readMemberships(
            cancel: request,
            retryUnauthorized: false,
            requireCompleteResponse: true,
            exactPrivateJson: true,
          )).where((member) => member.id == school.id);
          current();
          if (exact.length != 1 || !exact.single.canReadStaffLibraryCatalog) {
            throw _forbidden;
          }
        }

        await proveInventory();
        // The opaque selection came from the exact staff book view. The
        // lookup independently proves that same book and accession by SQL and
        // response identity, without reopening inventory or loan aggregates.
        final AccessLease lease;
        try {
          lease = await _session.access();
        } on NoWorkspaceSession {
          throw _signedOut;
        } catch (_) {
          throw _unavailable;
        }

        void currentLease() {
          current();
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        final StaffCatalogAccessionStatus status;
        try {
          currentLease();
          final response = await _dio.post<ResponseBody>(
            '$path/copies/lookup',
            data: {'accessionCode': code},
            cancelToken: request,
            options: Options(
              contentType: Headers.jsonContentType,
              responseType: ResponseType.stream,
              receiveDataWhenStatusError: false,
              followRedirects: false,
              validateStatus: (value) => value == 200,
              headers: {
                'Authorization': 'Bearer ${lease.token}',
                'Accept': 'application/json',
                'Cache-Control': 'no-store',
              },
            ),
          );
          currentLease();
          final body = response.data;
          if (response.statusCode != 200 ||
              body == null ||
              !_staffFollowupPrivateReceipt(response.headers)) {
            throw _invalid;
          }
          final wire = _StaffCategoryWire(
            await readBoundedUtf8Body(
              body.stream,
              maxBytes: 1024,
              ensureCurrent: currentLease,
              abort: request.cancel,
            ),
          );
          final fields = wire._object(
            4,
            (key) => switch (key) {
              'bookId' || 'accessionCode' || 'status' => wire._string(),
              'revision' => wire._revision(),
              _ => throw _invalid,
            },
          );
          wire._end();
          if (_id(fields, 'bookId') != book._id ||
              fields['accessionCode'] != code) {
            throw _invalid;
          }
          status = switch (fields['status']) {
            'ACTIVE' => StaffCatalogAccessionStatus.activeRecord,
            'RETIRED' => StaffCatalogAccessionStatus.permanentlyRetired,
            _ => throw _invalid,
          };
        } on DioException catch (error) {
          currentLease();
          throw switch (error.response?.statusCode) {
            401 => _signedOut,
            403 => _forbidden,
            _ => _unavailable,
          };
        } on FormatException {
          throw _invalid;
        }
        await proveInventory();
        currentLease();
        return status;
      }

      // Dio's receive timeout is per interval, not a deadline for the
      // explicit private lookup and both authority observations.
      return observe().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          if (!request.isCancelled) request.cancel();
          throw _unavailable;
        },
      );
    });
  }
}

extension StaffCatalogCopyRetirement on SchoolDirectory {
  // A new authenticated account generation cannot observe a prior actor's
  // review for the same copy. A relock does not clear that account's fence.
  (int, String, String, String, int) _retirementKey(
    SchoolMembership school,
    StaffCatalogCopy copy,
  ) => (_session.generation, school.id, copy._book, copy._id, copy._revision);

  bool hasAttemptedStaffCopyRetirement(
    SchoolMembership school,
    StaffCatalogCopy copy,
  ) =>
      copy._scope == _staffCatalogScope(school) &&
      _staffCopyRetirementAttempts.contains(_retirementKey(school, copy));

  /// One reviewed inventory change. A response that cannot be verified never
  /// clears the attempt. Any further action on that review is read-only.
  Future<void> retireReviewedStaffCopy(
    SchoolMembership school,
    StaffCatalogBook book,
    StaffCatalogCopy copy, {
    required CancelToken cancel,
  }) => _staffCopyRetirement(school, book, copy, write: true, cancel: cancel);

  /// Independent current inventory observation, not attribution to the PUT.
  Future<void> verifyRecordedStaffCopyRetirement(
    SchoolMembership school,
    StaffCatalogBook book,
    StaffCatalogCopy copy, {
    required CancelToken cancel,
  }) => _staffCopyRetirement(school, book, copy, write: false, cancel: cancel);

  Future<void> _staffCopyRetirement(
    SchoolMembership school,
    StaffCatalogBook book,
    StaffCatalogCopy copy, {
    required bool write,
    required CancelToken cancel,
  }) {
    final scope = _staffCatalogScope(school);
    final key = _retirementKey(school, copy);
    final attempted = _staffCopyRetirementAttempts.contains(key);
    if (copy._scope != scope ||
        book._scope != scope ||
        copy._book != book._id ||
        copy.retired ||
        copy._revision >= 9007199254740991 ||
        !school.canRetireStaffCatalogCopy ||
        (write ? attempted : !attempted)) {
      return Future<void>.error(_forbidden);
    }
    final path = '${_staffBooksPath(school)}/${book._id}/copies';
    return _withStaffFollowupTransport(cancel, (request) {
      void current() => _assertStaffCatalogScope(school, scope, request);

      Future<void> proveManager() async {
        current();
        final exact = (await _readMemberships(
          cancel: request,
          retryUnauthorized: false,
          requireCompleteResponse: true,
          exactPrivateJson: true,
        )).where((entry) => entry.id == school.id);
        current();
        if (exact.length != 1 || !exact.single.canRetireStaffCatalogCopy) {
          throw _forbidden;
        }
      }

      Future<Map<String, Object?>> readRecord({required bool retire}) async {
        final AccessLease lease;
        try {
          lease = await _session.access();
        } on NoWorkspaceSession {
          throw _signedOut;
        } catch (_) {
          throw _unavailable;
        }

        void currentLease() {
          current();
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        try {
          currentLease();
          if (retire && !_staffCopyRetirementAttempts.add(key)) {
            throw _forbidden;
          }
          final response = await _dio.request<ResponseBody>(
            retire ? '$path/${copy._id}/retire' : '$path/lookup',
            data: retire
                ? {'expectedRevision': copy._revision}
                : {'accessionCode': copy.accession},
            cancelToken: request,
            options: Options(
              method: retire ? 'PUT' : 'POST',
              contentType: Headers.jsonContentType,
              responseType: ResponseType.stream,
              receiveDataWhenStatusError: false,
              followRedirects: false,
              validateStatus: (value) => value == 200,
              headers: {
                'Authorization': 'Bearer ${lease.token}',
                'Accept': 'application/json',
                'Cache-Control': 'no-store',
              },
            ),
          );
          currentLease();
          final body = response.data;
          if (response.statusCode != 200 ||
              body == null ||
              !_staffFollowupPrivateReceipt(response.headers)) {
            throw _invalid;
          }
          final wire = _StaffCategoryWire(
            await readBoundedUtf8Body(
              body.stream,
              maxBytes: 1024,
              ensureCurrent: currentLease,
              abort: request.cancel,
            ),
          );
          final identityKey = retire ? 'id' : 'bookId';
          final fields = wire._object(4, (field) {
            if (field == identityKey ||
                field == 'accessionCode' ||
                field == 'status') {
              return wire._string();
            }
            if (field == 'revision') return wire._revision();
            throw _invalid;
          });
          wire._end();
          if (_id(fields, identityKey) != (retire ? copy._id : book._id) ||
              fields['accessionCode'] != copy.accession) {
            throw _invalid;
          }
          return fields;
        } on DioException catch (error) {
          currentLease();
          throw switch (error.response?.statusCode) {
            401 => _signedOut,
            403 => _forbidden,
            _ => _unavailable,
          };
        } on FormatException {
          throw _invalid;
        }
      }

      Future<void> observe() async {
        await proveManager();
        // A school accession is immutable and unique. Reverify this
        // selected book/accession before dispatch, not by scanning a page.
        final observed = await readRecord(retire: false);
        if (write) {
          if (observed['status'] != 'ACTIVE' ||
              observed['revision'] != copy._revision) {
            throw _unavailable;
          }
          await proveManager();
        }
        final recorded = write ? await readRecord(retire: true) : observed;
        if (recorded['status'] != 'RETIRED' ||
            recorded['revision'] != copy._revision + 1) {
          throw _unavailable;
        }
        await proveManager();
      }

      return observe().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          if (!request.isCancelled) request.cancel();
          throw _unavailable;
        },
      );
    });
  }
}
