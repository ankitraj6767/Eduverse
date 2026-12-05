part of 'school_directory.dart';

/// An edition seen in the learner reservation catalogue. Its original search
/// and page provenance are private and cannot be reconstructed from a raw ID.
class LibraryReservableBook {
  const LibraryReservableBook._(
    this._scope,
    this._search,
    this._before,
    this.book,
  );
  final _LibraryScope _scope;
  final LibraryCatalogSearch _search;
  final LibraryCatalogCursor? _before;
  final MemberLibraryBook book;
}

class LibraryReservableBooksPage {
  const LibraryReservableBooksPage._(this.rows, this.next);
  final List<LibraryReservableBook> rows;
  final LibraryCatalogCursor? next;
}

class ReviewedLibraryReserve {
  const ReviewedLibraryReserve._(this.selection, this._operation);
  final LibraryReservableBook selection;
  final String _operation;

  bool hasCurrentHoldOn(MemberLibraryReservationsPage page) =>
      currentLibraryHoldOnRecoveryPage(
        selection.book._cursor,
        page.rows.map(
          (row) => (
            edition: row._book,
            ownScope: row._own && row._scope == selection._scope,
            queueState:
                row.state == LibraryReservationState.waiting ||
                row.state == LibraryReservationState.ready,
            rank: row.position,
          ),
        ),
      );

  static ReviewedLibraryReserve? review(LibraryReservableBook selection) {
    if (selection.book.activeCopies <= 0) return null;
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final op =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    return ReviewedLibraryReserve._(selection, op);
  }
}

class ReviewedLibraryCancellation {
  const ReviewedLibraryCancellation._(this.reservation);
  final MemberLibraryReservation reservation;

  static ReviewedLibraryCancellation? review(
    MemberLibraryReservation reservation,
  ) => reservation.canReviewCancellation
      ? ReviewedLibraryCancellation._(reservation)
      : null;
}

enum LibraryReservationWriteIssue {
  denied,
  signedOut,
  stale,
  notSent,
  unconfirmed,
}

class LibraryReservationWriteFailure implements Exception {
  const LibraryReservationWriteFailure(this.issue);
  final LibraryReservationWriteIssue issue;
}

const _libraryReservationDenied = LibraryReservationWriteFailure(
  LibraryReservationWriteIssue.denied,
);
const _libraryReservationStale = LibraryReservationWriteFailure(
  LibraryReservationWriteIssue.stale,
);

extension MemberLibraryReservationActions on SchoolDirectory {
  Future<void> _verifyOwnReservationAccess(
    SchoolMembership school,
    LibraryCatalogAccess access,
    CancelToken? cancel,
  ) async {
    final scope = _libraryScope(school);
    final grants = await libraryReservationAccess(
      school,
      access,
      cancel: cancel,
    );
    if (!grants.canReadOwn || scope != _libraryScope(school)) throw _forbidden;
    final proof = await myStudent(school, cancel: cancel);
    if (scope != _libraryScope(school) ||
        proof._scope != _studentHomeworkScope(school)) {
      throw _forbidden;
    }
  }

  Future<LibraryReservableBooksPage> libraryReservableBooks(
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
    await _verifyOwnReservationAccess(school, access, cancel);
    final page = await memberLibraryCatalog(
      school,
      access,
      search,
      after: after,
      cancel: cancel,
    );
    if (scope != _libraryScope(school)) throw _forbidden;
    return LibraryReservableBooksPage._(
      List.unmodifiable(
        page.books.map(
          (book) => LibraryReservableBook._(scope, search, after, book),
        ),
      ),
      page.next,
    );
  }

  String _reservationBookPath(SchoolMembership school, String book) =>
      '/api/v1/schools/${school.id}/my-library/books/$book/reservations';

  Future<void> reserveMemberLibraryBook(
    SchoolMembership school,
    LibraryCatalogAccess access,
    ReviewedLibraryReserve review, {
    required CancelToken cancel,
  }) async {
    final scope = _libraryScope(school);
    final selected = review.selection;
    final book = selected.book;
    if (access._scope != scope || selected._scope != scope) {
      throw _libraryReservationDenied;
    }
    await _writeMemberLibraryReservation(
      school,
      scope,
      cancel,
      preflight: () async {
        final verified = await libraryReservableBooks(
          school,
          access,
          selected._search,
          after: selected._before,
          cancel: cancel,
        );
        if (!verified.rows.any(
          (row) =>
              row.book._cursor == book._cursor &&
              row.book.title == book.title &&
              row.book.author == book.author &&
              row.book.isbn == book.isbn &&
              row.book.activeCopies > 0,
        )) {
          throw _libraryReservationStale;
        }
      },
      path: _reservationBookPath(school, book._cursor),
      method: 'POST',
      payload: {'operationId': review._operation},
      verifyReceipt: (_, revision) => revision == 0,
    );
  }

  Future<void> cancelMemberLibraryReservation(
    SchoolMembership school,
    LibraryCatalogAccess access,
    ReviewedLibraryCancellation review, {
    required CancelToken cancel,
  }) async {
    final scope = _libraryScope(school);
    final selected = review.reservation;
    if (access._scope != scope ||
        selected._scope != scope ||
        !selected.canReviewCancellation) {
      throw _libraryReservationDenied;
    }
    await _writeMemberLibraryReservation(
      school,
      scope,
      cancel,
      preflight: () async {
        final fresh = await memberLibraryReservations(
          school,
          access,
          after: selected._before,
          cancel: cancel,
        );
        if (!fresh.rows.any(
          (row) =>
              row._key == selected._key &&
              row._book == selected._book &&
              row.title == selected.title &&
              row.expiresOn == selected.expiresOn &&
              row.state == selected.state &&
              row._revision == selected._revision &&
              row.canReviewCancellation,
        )) {
          throw _libraryReservationStale;
        }
      },
      path:
          '${_reservationBookPath(school, selected._book)}/${selected._key}/cancellation',
      method: 'PUT',
      payload: {'expectedRevision': selected._revision},
      verifyReceipt: (id, revision) =>
          id == selected._key && revision == selected._revision + 1,
    );
  }

  /// Inspect the retained record for this reviewed cancellation without
  /// re-sending it or attributing the current state to the attempted request.
  Future<MemberLibraryReservation?> ownCancellationRecord(
    SchoolMembership school,
    LibraryCatalogAccess access,
    ReviewedLibraryCancellation review, {
    required CancelToken cancel,
  }) => currentOwnLibraryReservation(
    school,
    access,
    review.reservation,
    cancel: cancel,
  );

  /// Rechecks an explicitly selected own hold, never a linked learner's row
  /// or a cancellation request. A missing exact record does not prove why.
  Future<MemberLibraryReservation?> currentOwnLibraryReservation(
    SchoolMembership school,
    LibraryCatalogAccess access,
    MemberLibraryReservation selected, {
    required CancelToken cancel,
  }) async {
    final scope = _libraryScope(school);
    if (!selected.canCheckCurrentHold ||
        selected._scope != scope ||
        access._scope != scope) {
      throw _forbidden;
    }
    await _verifyOwnReservationAccess(school, access, cancel);
    // History uses the same PostgreSQL UUID ordering as the own-loan list.
    final after = _memberLoanPredecessor(selected._key);
    final record = await _read<MemberLibraryReservation?>(
      _memberReservationPath(school),
      query: {'limit': 1, 'after': ?after},
      cancel: cancel,
      requireCompleteResponse: true,
      retryUnauthorized: false,
      rawJsonByteLimit: 8192,
      parse: (body) {
        if (body is! String) throw _invalid;
        final wire = jsonDecode(body);
        if (wire is! List<Object?> || wire.length > 1) throw _invalid;
        if (wire.isEmpty) return null;
        final row = wire.single;
        if (row is! Map<String, Object?>) throw _invalid;
        final observed = MemberLibraryReservation._parse(
          row,
          scope,
          selected._before,
          own: true,
        );
        if (observed._key != selected._key) return null;
        if (observed._book != selected._book ||
            observed.expiresOn != selected.expiresOn) {
          throw _invalid;
        }
        return observed;
      },
    );
    await _verifyOwnReservationAccess(school, access, cancel);
    if (scope != _libraryScope(school)) throw _forbidden;
    if (cancel.isCancelled) throw _unavailable;
    return record;
  }

  Future<void> _writeMemberLibraryReservation(
    SchoolMembership school,
    _LibraryScope scope,
    CancelToken cancel, {
    required Future<void> Function() preflight,
    required String path,
    required String method,
    required Map<String, Object?> payload,
    required bool Function(String, int) verifyReceipt,
  }) async {
    const signedOut = LibraryReservationWriteFailure(
      LibraryReservationWriteIssue.signedOut,
    );
    const notSent = LibraryReservationWriteFailure(
      LibraryReservationWriteIssue.notSent,
    );
    const unknown = LibraryReservationWriteFailure(
      LibraryReservationWriteIssue.unconfirmed,
    );
    final AccessLease lease;
    try {
      if (cancel.isCancelled || scope != _libraryScope(school)) throw signedOut;
      await preflight();
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden => _libraryReservationDenied,
        DirectoryFailureKind.signInRequired => signedOut,
        _ => notSent,
      };
    } on LibraryReservationWriteFailure {
      rethrow;
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        scope == _libraryScope(school) &&
        _session.isCurrent(lease);
    if (!current()) throw signedOut;
    try {
      final reply = await _dio.request<Object?>(
        path,
        data: payload,
        cancelToken: cancel,
        options: Options(
          method: method,
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (code) =>
              code == 200 || (method == 'POST' && code == 201),
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      final body = reply.data;
      if (body is! Map<String, Object?> || body.length != 2) throw unknown;
      final rev = body['revision'];
      if (rev is! int || !verifyReceipt(_id(body), rev)) throw unknown;
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        401 => signedOut,
        403 => _libraryReservationDenied,
        400 || 404 || 409 => _libraryReservationStale,
        _ => unknown,
      };
    } on LibraryReservationWriteFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unknown;
    }
  }
}
