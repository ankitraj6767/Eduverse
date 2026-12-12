part of 'school_directory.dart';

const _staffHoldPageSize = 20;

extension StaffReservationQueueGrant on SchoolMembership {
  bool get canReadStaffReservationQueue =>
      canReadStaffLibraryCatalog &&
      permissions.contains('library_reservations.staff.read');
}

final class StaffReservationQueueCursor {
  const StaffReservationQueueCursor._(this._book, this._after);
  final StaffCatalogBook _book;
  final int _after;
}

final class StaffReservationQueueStatus {
  const StaffReservationQueueStatus._(
    this.position,
    this.ready,
    this.expiresOn,
  );
  final int position;
  final bool ready;
  final DateTime expiresOn;
}

typedef StaffReservationQueuePage = ({
  List<StaffReservationQueueStatus> statuses,
  StaffReservationQueueCursor? next,
});

extension StaffReservationQueueDirectory on SchoolDirectory {
  Future<T> _readStaffHoldWire<T>(
    String path,
    CancelToken request,
    T Function(_StaffCategoryWire) parse, {
    Map<String, Object>? query,
    int maxBytes = 4096,
  }) => _read(
    path,
    query: query,
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: maxBytes,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final value = parse(wire);
      wire._end();
      return value;
    },
  );

  Future<void> _proveStaffHoldQueue(
    SchoolMembership school,
    StaffCatalogBook book,
    CancelToken request, {
    required bool afterRows,
  }) async {
    final scope = book._scope;
    _assertStaffCatalogScope(school, scope, request);
    if (!school.canReadStaffReservationQueue ||
        book.state != StaffCatalogBookState.published) {
      throw _forbidden;
    }
    final members = (await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((entry) => entry.id == school.id);
    if (members.length != 1 || !members.single.canReadStaffReservationQueue) {
      throw _forbidden;
    }
    Future<void> requireQueueCapability() async {
      final canRead = await _readStaffHoldWire(
        '/api/v1/schools/${school.id}/library/reservation-capabilities',
        request,
        (wire) {
          final flags = wire._object(
            2,
            (key) => switch (key) {
              'canRead' || 'canManage' => wire._boolean(),
              _ => throw _invalid,
            },
          );
          return flags['canRead'] == true;
        },
        maxBytes: 1024,
      );
      if (!canRead) throw _forbidden;
    }

    if (!afterRows) await requireQueueCapability();
    final provenBook = await _readStaffHoldWire(
      '${_staffBooksPath(school)}/${book._id}',
      request,
      (wire) {
        final row = wire._object(
          8,
          (key) => switch (key) {
            'id' || 'title' || 'state' => wire._string(),
            'author' || 'isbn' => wire._staffClaimOptionalString(),
            'revision' ||
            'activeCopies' ||
            'availableCopies' => wire._revision(),
            _ => throw _invalid,
          },
        );
        for (final key in ['author', 'isbn']) {
          if (identical(row[key], _staffClaimNull)) row[key] = null;
        }
        return _parseStaffCatalogBook(row, scope);
      },
    );
    _assertStaffCatalogScope(school, scope, request);
    if (!provenBook._sameRecord(book)) throw _forbidden;
    // Check the independent queue gate last after reading rows, so a grant
    // lost during the catalogue proof cannot let its earlier gate stand.
    if (afterRows) await requireQueueCapability();
    _assertStaffCatalogScope(school, scope, request);
  }

  Future<StaffReservationQueuePage> staffReservationQueue(
    SchoolMembership school,
    StaffCatalogBook book, {
    StaffReservationQueueCursor? after,
    required CancelToken cancel,
  }) async {
    if (after != null && !identical(after._book, book)) throw _forbidden;
    final page = await _withStaffFollowupTransport(cancel, (request) async {
      await _proveStaffHoldQueue(school, book, request, afterRows: false);
      final result = await _readStaffHoldWire(
        '${_staffBooksPath(school)}/${book._id}/reservations',
        request,
        (wire) => _parseStaffReservationQueue(wire, book, after),
        query: {'limit': _staffHoldPageSize + 1, 'after': ?after?._after},
        maxBytes: 16 * 1024,
      );
      await _proveStaffHoldQueue(school, book, request, afterRows: true);
      return result;
    });
    _assertStaffCatalogScope(school, book._scope, cancel);
    return page;
  }
}

StaffReservationQueuePage _parseStaffReservationQueue(
  _StaffCategoryWire wire,
  StaffCatalogBook book,
  StaffReservationQueueCursor? after,
) {
  final ids = <String>{}, borrowers = <String>{};
  final states = <StaffReservationQueueStatus>[];
  var previousCursor = after?._after ?? 0;
  int? previousPosition = after == null ? 0 : null;
  var seenWaiting = false;
  var visibleCursor = 0;
  var more = false;
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (more) throw _invalid;
      final row = wire._object(
        7,
        (key) => switch (key) {
          'id' || 'studentId' || 'state' || 'expiresOn' => wire._string(),
          'cursor' || 'position' || 'revision' => wire._revision(),
          _ => throw _invalid,
        },
      );
      final cursor = _staffCatalogInteger(row['cursor']);
      final position = _staffCatalogInteger(row['position']);
      final ready = switch (row['state']) {
        'READY' => true,
        'WAITING' => false,
        _ => throw _invalid,
      };
      final expiration = _date(row, 'expiresOn');
      if (row['revision'] != 0 ||
          cursor <= previousCursor ||
          position < 1 ||
          (previousPosition != null && position != previousPosition + 1) ||
          (ready && seenWaiting) ||
          !ids.add(_id(row)) ||
          !borrowers.add(_id(row, 'studentId'))) {
        throw _invalid;
      }
      previousCursor = cursor;
      previousPosition = position;
      seenWaiting = seenWaiting || !ready;
      // Bound the existing native wire identities to local validation only.
      // The page, its rows, the cursor and the widget expose no borrower or
      // reservation identifiers. The lookahead row is never displayed.
      if (states.length == _staffHoldPageSize) {
        more = true;
      } else {
        visibleCursor = cursor;
        states.add(StaffReservationQueueStatus._(position, ready, expiration));
      }
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  return (
    statuses: List.unmodifiable(states),
    next: more ? StaffReservationQueueCursor._(book, visibleCursor) : null,
  );
}
