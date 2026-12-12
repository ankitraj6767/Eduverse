part of 'school_directory.dart';

const _physicalIssuePageSize = 20;

typedef _IssueSelectionPage = (_StaffCirculationScope scope, String? after);

final class StaffLibraryIssueCursor {
  const StaffLibraryIssueCursor._(this._page, this._copies, this._last);
  final _IssueSelectionPage _page;
  final bool _copies;
  final String _last;
}

final class StaffLibraryIssuePage<T> {
  const StaffLibraryIssuePage._(this.rows, this.next);
  final List<T> rows;
  final StaffLibraryIssueCursor? next;
}

final class StaffLibraryIssueCopy {
  const StaffLibraryIssueCopy._(
    this._page,
    this._book,
    this._copy,
    this.title,
    this.accession,
  );
  final _IssueSelectionPage _page;
  final String _book;
  final String _copy;
  final String title;
  final String accession;

  bool samePhysicalCopy(StaffLibraryIssueCopy other) =>
      _page.$1 == other._page.$1 &&
      _book == other._book &&
      _copy == other._copy;

  bool _matches(StaffLibraryIssueCopy other) =>
      _page == other._page &&
      _book == other._book &&
      _copy == other._copy &&
      title == other.title &&
      accession == other.accession;
}

final class StaffLibraryIssueBorrower {
  const StaffLibraryIssueBorrower._(this._page, this._learner, this.name);
  final _IssueSelectionPage _page;
  final String _learner;
  final String name;

  /// The existing staff circulation Web review uses this same short suffix
  /// to distinguish borrowers with similar names. It is not a credential.
  String get reference => _learner.substring(_learner.length - 8);

  bool _matches(StaffLibraryIssueBorrower other) =>
      _page == other._page && _learner == other._learner && name == other.name;
}

final class StaffLibraryIssueReview {
  StaffLibraryIssueReview._(
    this.copy,
    this.borrower,
    this.schoolToday,
    this.dueOn,
  ) : _operation = _newReviewedOperation();

  final StaffLibraryIssueCopy copy;
  final StaffLibraryIssueBorrower borrower;
  final DateTime schoolToday;
  final DateTime dueOn;
  final String _operation;
  bool _started = false;
  bool _mayHaveSent = false;
  StaffCirculationLoan? _candidate;

  bool get mayHaveSent => _mayHaveSent;
  bool get canCheckRecordedLoan => _candidate != null;
}

enum StaffLibraryIssueOutcome { notSent, denied, uncertain, recorded }

extension StaffLibraryIssueDirectory on SchoolDirectory {
  void _assertStaffLibraryIssue(
    SchoolMembership school,
    _StaffCirculationScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (!_currentStaffCirculation(school, scope, cancel) ||
        !school.canManageStaffCirculation) {
      throw _forbidden;
    }
  }

  Future<T> _readLibraryIssueWire<T>(
    String path,
    CancelToken cancel, {
    Map<String, Object>? query,
    required int bound,
    required T Function(_StaffCategoryWire) parse,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: bound,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final reader = _StaffCategoryWire(raw);
      final value = parse(reader);
      reader._end();
      return value;
    },
  );

  Future<DateTime> _proveStaffLibraryIssue(
    SchoolMembership school,
    _StaffCirculationScope scope,
    CancelToken cancel,
  ) async {
    _assertStaffLibraryIssue(school, scope, cancel);
    final member = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((entry) => entry.id == school.id).firstOrNull;
    _assertStaffLibraryIssue(school, scope, cancel);
    if (member?.canManageStaffCirculation != true) throw _forbidden;
    final capability = await _readLibraryIssueWire(
      '${_staffCirculationRoot(school)}/loan-capabilities',
      cancel,
      bound: 512,
      parse: (wire) => wire._object(
        3,
        (name) => switch (name) {
          'canIssue' || 'canRead' => wire._boolean(),
          'schoolToday' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
    _assertStaffLibraryIssue(school, scope, cancel);
    if (capability['canIssue'] != true || capability['canRead'] != true) {
      throw _forbidden;
    }
    return _date(capability, 'schoolToday');
  }

  String _issuePlain(Map<String, Object?> fields, String name, int limit) {
    final value = _field(fields, name, limit);
    if (_curriculumControls.hasMatch(value)) throw _invalid;
    return value;
  }

  Future<StaffLibraryIssuePage<T>> _libraryIssuePage<T>(
    SchoolMembership school,
    _IssueSelectionPage page,
    CancelToken cancel, {
    required bool copies,
    required int fields,
    required T Function(Map<String, Object?>) row,
    required String Function(T) identity,
  }) async {
    final (scope, after) = page;
    _assertStaffLibraryIssue(school, scope, cancel);
    final path = copies ? 'lendable-copies' : 'borrowers';
    final result = await _readLibraryIssueWire(
      '${_staffCirculationRoot(school)}/$path',
      cancel,
      query: {'limit': _physicalIssuePageSize, 'after': ?after},
      bound: 48 * 1024,
      parse: (wire) {
        final rows = <T>[];
        var last = after;
        wire._require(0x5b);
        if (!wire._take(0x5d)) {
          do {
            if (rows.length == _physicalIssuePageSize) throw _invalid;
            final item = row(wire._object(fields, (_) => wire._string()));
            final id = identity(item);
            if (last != null && id.compareTo(last) <= 0) throw _invalid;
            last = id;
            rows.add(item);
          } while (wire._take(0x2c));
          wire._require(0x5d);
        }
        return StaffLibraryIssuePage._(
          List<T>.unmodifiable(rows),
          rows.length == _physicalIssuePageSize
              ? StaffLibraryIssueCursor._(page, copies, last!)
              : null,
        );
      },
    );
    _assertStaffLibraryIssue(school, scope, cancel);
    return result;
  }

  Future<StaffLibraryIssuePage<StaffLibraryIssueCopy>> _issueCopies(
    SchoolMembership school,
    _IssueSelectionPage page,
    CancelToken cancel,
  ) => _libraryIssuePage(
    school,
    page,
    cancel,
    copies: true,
    fields: 4,
    row: (fields) {
      final accession = _issuePlain(fields, 'accessionCode', 40);
      if (_staffAccession.stringMatch(accession) != accession) throw _invalid;
      return StaffLibraryIssueCopy._(
        page,
        _id(fields, 'bookId'),
        _id(fields, 'copyId'),
        _issuePlain(fields, 'title', 180),
        accession,
      );
    },
    identity: (copy) => copy._copy,
  );

  Future<StaffLibraryIssuePage<StaffLibraryIssueBorrower>> _issueBorrowers(
    SchoolMembership school,
    _IssueSelectionPage page,
    CancelToken cancel,
  ) => _libraryIssuePage(
    school,
    page,
    cancel,
    copies: false,
    fields: 2,
    row: (fields) => StaffLibraryIssueBorrower._(
      page,
      _id(fields, 'studentId'),
      _issuePlain(fields, 'studentName', 160),
    ),
    identity: (borrower) => borrower._learner,
  );

  _IssueSelectionPage _newIssuePage(
    SchoolMembership school,
    bool copies,
    StaffLibraryIssueCursor? after,
  ) {
    final scope = _staffCirculationScope(school);
    if (after != null && (after._page.$1 != scope || after._copies != copies)) {
      throw _forbidden;
    }
    return (scope, after?._last);
  }

  Future<StaffLibraryIssuePage<StaffLibraryIssueCopy>> staffLibraryIssueCopies(
    SchoolMembership school, {
    StaffLibraryIssueCursor? after,
    required CancelToken cancel,
  }) async {
    final page = _newIssuePage(school, true, after);
    await _proveStaffLibraryIssue(school, page.$1, cancel);
    final rows = await _issueCopies(school, page, cancel);
    await _proveStaffLibraryIssue(school, page.$1, cancel);
    return rows;
  }

  Future<StaffLibraryIssuePage<StaffLibraryIssueBorrower>>
  staffLibraryIssueBorrowers(
    SchoolMembership school, {
    StaffLibraryIssueCursor? after,
    required CancelToken cancel,
  }) async {
    final page = _newIssuePage(school, false, after);
    final day = await _proveStaffLibraryIssue(school, page.$1, cancel);
    final rows = await _issueBorrowers(school, page, cancel);
    if (day != await _proveStaffLibraryIssue(school, page.$1, cancel)) {
      throw _invalid;
    }
    return rows;
  }

  Future<DateTime> _recheckStaffLibraryIssue(
    SchoolMembership school,
    StaffLibraryIssueCopy copy,
    StaffLibraryIssueBorrower borrower,
    DateTime dueOn,
    CancelToken cancel,
  ) async {
    final scope = _staffCirculationScope(school);
    if (copy._page.$1 != scope || borrower._page.$1 != scope) {
      throw _forbidden;
    }
    final schoolDay = await _proveStaffLibraryIssue(school, scope, cancel);
    final due = DateTime.utc(dueOn.year, dueOn.month, dueOn.day);
    if (due != dueOn ||
        due.year > 9999 ||
        due.isBefore(schoolDay) ||
        due.isAfter(schoolDay.add(const Duration(days: 365)))) {
      throw _invalid;
    }
    final copies = await _issueCopies(school, copy._page, cancel);
    final borrowers = await _issueBorrowers(school, borrower._page, cancel);
    final visibleBorrowers = borrowers.rows.where(
      (entry) =>
          entry.name == borrower.name && entry.reference == borrower.reference,
    );
    if (!copies.rows.any(copy._matches) ||
        visibleBorrowers.length != 1 ||
        !borrower._matches(visibleBorrowers.single) ||
        schoolDay != await _proveStaffLibraryIssue(school, scope, cancel)) {
      throw _invalid;
    }
    return schoolDay;
  }

  Future<StaffLibraryIssueReview> reviewPhysicalLibraryIssue(
    SchoolMembership school,
    StaffLibraryIssueCopy copy,
    StaffLibraryIssueBorrower borrower, {
    required DateTime dueOn,
    required CancelToken cancel,
  }) => _withStaffLibraryReturnTransport(cancel, (request) async {
    final day = await _recheckStaffLibraryIssue(
      school,
      copy,
      borrower,
      dueOn,
      request,
    );
    return StaffLibraryIssueReview._(copy, borrower, day, dueOn);
  });

  Future<StaffLibraryIssueOutcome> recordReviewedPhysicalLibraryIssue(
    SchoolMembership school,
    StaffLibraryIssueReview review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._mayHaveSent
          ? StaffLibraryIssueOutcome.uncertain
          : StaffLibraryIssueOutcome.notSent;
    }
    review._started = true;
    try {
      return await _withStaffLibraryReturnTransport(cancel, (request) async {
        final scope = review.copy._page.$1;
        final day = await _recheckStaffLibraryIssue(
          school,
          review.copy,
          review.borrower,
          review.dueOn,
          request,
        );
        if (day != review.schoolToday) throw _invalid;
        final AccessLease lease;
        try {
          lease = await _session.access();
        } on NoWorkspaceSession {
          throw _signedOut;
        } catch (_) {
          throw _unavailable;
        }
        void current() {
          _assertStaffLibraryIssue(school, scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        try {
          current();
          review._mayHaveSent = true;
          final response = await _dio.post<ResponseBody>(
            '${_staffCirculationRoot(school)}/books/${review.copy._book}'
            '/copies/${review.copy._copy}/loans',
            data: {
              'operationId': review._operation,
              'studentId': review.borrower._learner,
              'dueOn': _schoolDatePath(review.dueOn),
            },
            cancelToken: request,
            options: Options(
              contentType: Headers.jsonContentType,
              responseType: ResponseType.stream,
              receiveDataWhenStatusError: false,
              followRedirects: false,
              validateStatus: (status) => status == 201,
              headers: {
                'Authorization': 'Bearer ${lease.token}',
                'Accept': 'application/json',
                'Cache-Control': 'no-store',
              },
            ),
          );
          current();
          final body = response.data;
          if (response.statusCode != 201 ||
              body == null ||
              !_staffFollowupPrivateReceipt(response.headers)) {
            request.cancel();
            throw _invalid;
          }
          final raw = await readBoundedUtf8Body(
            body.stream,
            maxBytes: 4096,
            ensureCurrent: current,
            abort: request.cancel,
          );
          final loan = StaffCirculationLoan._parse(
            scope,
            _StaffCirculationJson(raw).parse(_StaffCirculationWire.detail),
          );
          _assertIssueLoan(review, loan);
          review._candidate = loan;
          current();
          await _proveRecordedLibraryIssue(school, review, request);
          return StaffLibraryIssueOutcome.recorded;
        } on DioException catch (error) {
          current();
          throw switch (error.response?.statusCode) {
            401 => _signedOut,
            403 || 404 => _forbidden,
            _ => _unavailable,
          };
        } on FormatException {
          throw _invalid;
        } on DirectoryFailure {
          rethrow;
        } catch (_) {
          current();
          throw _unavailable;
        }
      });
    } on DirectoryFailure catch (error) {
      if (_staffLibraryReturnDenied(error)) {
        review._candidate = null;
        return StaffLibraryIssueOutcome.denied;
      }
      return review._mayHaveSent
          ? StaffLibraryIssueOutcome.uncertain
          : StaffLibraryIssueOutcome.notSent;
    }
  }

  void _assertIssueLoan(
    StaffLibraryIssueReview review,
    StaffCirculationLoan loan,
  ) {
    if (loan._scope != review.copy._page.$1 ||
        loan._identity.$2 != review.copy._book ||
        loan._identity.$3 != review.copy._copy ||
        loan._identity.$4 != review.borrower._learner ||
        loan.title != review.copy.title ||
        loan.accessionCode != review.copy.accession ||
        loan.borrower != review.borrower.name ||
        loan.issuedOn != review.schoolToday ||
        loan.dueOn != review.dueOn ||
        loan.returnedOn != null) {
      throw _invalid;
    }
  }

  Future<void> _proveRecordedLibraryIssue(
    SchoolMembership school,
    StaffLibraryIssueReview review,
    CancelToken cancel,
  ) async {
    final candidate = review._candidate;
    if (candidate == null) throw _invalid;
    await _proveStaffLibraryIssue(school, candidate._scope, cancel);
    final loan = await _read(
      '${_staffCirculationRoot(school)}/loans/${candidate._identity.$1}',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return StaffCirculationLoan._parse(
          candidate._scope,
          _StaffCirculationJson(raw).parse(_StaffCirculationWire.detail),
        );
      },
    );
    _assertIssueLoan(review, loan);
    if (loan._identity != candidate._identity) throw _invalid;
    await _proveStaffLibraryIssue(school, candidate._scope, cancel);
    review._candidate = null;
  }

  Future<StaffLibraryIssueOutcome> checkRecordedLibraryIssue(
    SchoolMembership school,
    StaffLibraryIssueReview review, {
    required CancelToken cancel,
  }) async {
    if (review._candidate == null) return StaffLibraryIssueOutcome.uncertain;
    try {
      await _withStaffLibraryReturnTransport(
        cancel,
        (request) => _proveRecordedLibraryIssue(school, review, request),
      );
      return StaffLibraryIssueOutcome.recorded;
    } on DirectoryFailure catch (error) {
      if (_staffLibraryReturnDenied(error)) {
        review._candidate = null;
        return StaffLibraryIssueOutcome.denied;
      }
      return StaffLibraryIssueOutcome.uncertain;
    }
  }
}
