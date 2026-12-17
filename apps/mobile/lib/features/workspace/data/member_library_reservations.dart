part of 'school_directory.dart';

class LibraryReservationCursor {
  const LibraryReservationCursor._(this._scope, this._child, this._last);
  final _LibraryScope _scope;
  final String? _child;
  final String _last;
}

enum LibraryReservationState {
  waiting('Waiting'),
  ready('Ready'),
  cancelled('Cancelled'),
  fulfilled('Fulfilled'),
  expired('Expired');

  const LibraryReservationState(this.label);
  final String label;
}

class MemberLibraryReservation {
  const MemberLibraryReservation._(
    this._key,
    this._book,
    this._scope,
    this._before,
    this._own,
    this._revision,
    this.title,
    this.state,
    this.position,
    this.expiresOn,
  );
  final String _key;
  final String _book;
  final _LibraryScope _scope;
  final LibraryReservationCursor? _before;
  final bool _own;
  final int _revision;
  final String title;
  final LibraryReservationState state;
  final int? position;
  final DateTime expiresOn;

  LibraryReservationCursor? get ownHistoryCursor => _own ? _before : null;

  bool get canReviewCancellation => canCheckCurrentHold;

  bool get canCheckCurrentHold =>
      _own &&
      _revision == 0 &&
      (state == LibraryReservationState.waiting ||
          state == LibraryReservationState.ready);

  static MemberLibraryReservation _parse(
    Map<String, Object?> json,
    _LibraryScope scope,
    LibraryReservationCursor? before, {
    required bool own,
  }) {
    if (json.length != 7) throw _invalid;
    final title = _field(json, 'title', 180);
    final expires = _date(json, 'expiresOn');
    final state = switch (json['state']) {
      'WAITING' => LibraryReservationState.waiting,
      'READY' => LibraryReservationState.ready,
      'CANCELLED' => LibraryReservationState.cancelled,
      'FULFILLED' => LibraryReservationState.fulfilled,
      'EXPIRED' => LibraryReservationState.expired,
      _ => throw _invalid,
    };
    final position = json['position'];
    final revision = json['revision'];
    final live =
        state == LibraryReservationState.ready ||
        state == LibraryReservationState.waiting;
    if (!json.containsKey('position') ||
        _libraryControls.hasMatch(title) ||
        (position != null &&
            (position is! int ||
                position < 1 ||
                position > 9007199254740991 ||
                !live)) ||
        (state == LibraryReservationState.ready && position == null) ||
        (revision is! int || revision < 0 || revision > 1) ||
        (live && revision != 0) ||
        ((state == LibraryReservationState.fulfilled ||
                state == LibraryReservationState.cancelled) &&
            revision != 1)) {
      throw _invalid;
    }
    return MemberLibraryReservation._(
      _id(json),
      _id(json, 'bookId'),
      scope,
      before,
      own,
      revision,
      title,
      state,
      position as int?,
      expires,
    );
  }
}

class MemberLibraryReservationsPage {
  const MemberLibraryReservationsPage._(this.rows, this.next);
  final List<MemberLibraryReservation> rows;
  final LibraryReservationCursor? next;
}

class LibraryReservationAccess {
  const LibraryReservationAccess._(this.canReadOwn, this.canReadLinked);
  final bool canReadOwn;
  final bool canReadLinked;
}

extension MemberLibraryReservationsDirectory on SchoolDirectory {
  String _memberReservationPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-library/reservations';

  Future<LibraryReservationAccess> libraryReservationAccess(
    SchoolMembership school,
    LibraryCatalogAccess access, {
    CancelToken? cancel,
  }) async {
    final scope = _libraryScope(school);
    if (access._scope != scope) throw _forbidden;
    await _verifyLibraryLoanAccess(school, scope, cancel);
    final result = await _getObject(
      '${_memberReservationPath(school)}/capabilities',
      cancel: cancel,
      parse: (row) {
        final own = row['enabled'];
        final children = row['canReadLinkedChildren'];
        if (row.length != 2 || own is! bool || children is! bool) {
          throw _invalid;
        }
        return LibraryReservationAccess._(own, children);
      },
    );
    if (scope != _libraryScope(school)) throw _forbidden;
    return result;
  }

  Future<LibraryLoanChildrenPage> libraryReservationChildren(
    SchoolMembership school,
    LibraryCatalogAccess access, {
    LibraryLoanChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _libraryScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final grants = await libraryReservationAccess(
      school,
      access,
      cancel: cancel,
    );
    if (!grants.canReadLinked) throw _forbidden;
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

  Future<MemberLibraryReservationsPage> memberLibraryReservations(
    SchoolMembership school,
    LibraryCatalogAccess access, {
    LibraryLoanChild? child,
    LibraryReservationCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _libraryScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._child != child?._student))) {
      throw _forbidden;
    }
    final grants = await libraryReservationAccess(
      school,
      access,
      cancel: cancel,
    );
    final root = _memberReservationPath(school);
    final String path;
    if (child == null) {
      if (!grants.canReadOwn) throw _forbidden;
      final proof = await myStudent(school, cancel: cancel);
      if (proof._scope != _studentHomeworkScope(school)) throw _forbidden;
      path = root;
    } else {
      if (!grants.canReadLinked) throw _forbidden;
      // The own-learner capability is not a guardian grant. Prove the
      // selected child again; the exact API also checks the opt-in and link.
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
      path = '$root/children/${child._student}';
    }
    if (scope != _libraryScope(school)) throw _forbidden;
    final request = cancel ?? CancelToken();
    final List<MemberLibraryReservation> rows;
    try {
      // A native page contains at most 50 short, bounded reservation rows.
      // Reject an incomplete or non-private envelope before reading the body.
      rows = await _read<List<MemberLibraryReservation>>(
        path,
        query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
        cancel: request,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 128 * 1024,
        parse: (body) {
          if (body is! String) throw _invalid;
          final data = jsonDecode(body);
          if (data is! List<Object?> ||
              data.length > SchoolDirectory.pageSize) {
            throw _invalid;
          }
          return data.map((row) {
            if (row is! Map<String, Object?>) throw _invalid;
            return MemberLibraryReservation._parse(
              row,
              scope,
              after,
              own: child == null,
            );
          }).toList(growable: false);
        },
      );
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.invalidResponse &&
          !request.isCancelled) {
        request.cancel();
      }
      rethrow;
    }
    if (scope != _libraryScope(school)) throw _forbidden;
    var last = after?._last;
    for (final row in rows) {
      if (last != null && row._key.compareTo(last) <= 0) throw _invalid;
      last = row._key;
    }
    return MemberLibraryReservationsPage._(
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? LibraryReservationCursor._(scope, child?._student, rows.last._key)
          : null,
    );
  }
}
