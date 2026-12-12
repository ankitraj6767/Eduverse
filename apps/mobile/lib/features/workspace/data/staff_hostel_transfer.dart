part of 'school_directory.dart';

extension StaffHostelTransferGrant on SchoolMembership {
  bool get canReviewStaffHostelTransfer =>
      canReadPlacements && permissions.contains('hostel.allocations.manage');
}

const _staffHostelTransferPageSize = 12;

final class StaffHostelTransferBed {
  const StaffHostelTransferBed._(
    this._building,
    this._room,
    this._bed,
    this.building,
    this.room,
    this.code,
  );
  final String _building, _room, _bed;
  final String building, room, code;
  bool _sameBed(StaffHostelTransferBed other) =>
      _building == other._building &&
      _room == other._room &&
      _bed == other._bed &&
      building == other.building &&
      room == other.room &&
      code == other.code;
  bool _otherRoom(StaffHostelTransferBed other) =>
      _bed != other._bed &&
      (_building != other._building || _room != other._room);
}

final class _StaffHostelAllocation {
  const _StaffHostelAllocation(this.id, this.bed, this.day);
  final String id;
  final StaffHostelTransferBed bed;
  final DateTime day;
  bool _sameAllocation(_StaffHostelAllocation other) =>
      id == other.id && day == other.day && bed._sameBed(other.bed);
}

final class StaffHostelTransferPage {
  const StaffHostelTransferPage._(
    this._student,
    this._source,
    this.options,
    this._next,
  );
  final StudentPlacementLink _student;
  final _StaffHostelAllocation _source;
  final List<StaffHostelTransferBed> options;
  final String? _next;
  bool get hasNext => _next != null;
  StaffHostelTransferBed get source => _source.bed;
  DateTime get allocatedOn => _source.day;
}

final class StaffHostelTransferReview {
  StaffHostelTransferReview._(this._page, this.destination);
  final StaffHostelTransferPage _page;
  final StaffHostelTransferBed destination;
  StaffHostelTransferBed get source => _page.source;
  bool _started = false;
  bool _sent = false;
  _StaffHostelAllocation? _receipt;
}

enum StaffHostelTransferOutcome { notSent, uncertain, recorded, observed }

final class _StaffHostelTransferAttempts {
  _StaffHostelTransferAttempts(this.generation);
  final int generation;
  final learners = <(String, String)>{};
}

final _staffHostelTransfers = Expando<_StaffHostelTransferAttempts>();

_StaffCategoryWire _staffHostelWire(Object? raw) {
  if (raw is! String) throw _invalid;
  return _StaffCategoryWire(raw);
}

String? _staffHostelBedPredecessor(String id) {
  final number = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (number == BigInt.zero) return null;
  final digits = (number - BigInt.one).toRadixString(16).padLeft(32, '0');
  return '${digits.substring(0, 8)}-${digits.substring(8, 12)}'
      '-${digits.substring(12, 16)}-${digits.substring(16, 20)}'
      '-${digits.substring(20)}';
}

StaffHostelTransferBed _staffHostelBed(Map<String, Object?> row) {
  final code = _graduationLabel(row['bedCode'], 32);
  if (!RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$').hasMatch(code)) throw _invalid;
  return StaffHostelTransferBed._(
    _id(row, 'buildingId'),
    _id(row, 'roomId'),
    _id(row, 'bedId'),
    _graduationLabel(row['buildingLabel'], 120),
    _graduationLabel(row['roomLabel'], 120),
    code,
  );
}

Object _staffHostelReadBedField(_StaffCategoryWire wire, String key) =>
    switch (key) {
      'buildingId' ||
      'roomId' ||
      'bedId' ||
      'buildingLabel' ||
      'roomLabel' ||
      'bedCode' => wire._string(),
      _ => throw _invalid,
    };

_StaffHostelAllocation _staffHostelActiveAllocation(Object? raw) {
  final wire = _staffHostelWire(raw);
  final row = wire._object(
    10,
    (key) => switch (key) {
      'id' || 'allocatedOn' => wire._string(),
      'active' => wire._boolean(),
      'releasedOn' => wire._staffClaimOptionalString(),
      _ => _staffHostelReadBedField(wire, key),
    },
  );
  wire._end();
  if (row['active'] != true || !identical(row['releasedOn'], _staffClaimNull)) {
    throw _invalid;
  }
  return _StaffHostelAllocation(
    _id(row),
    _staffHostelBed(row),
    _date(row, 'allocatedOn'),
  );
}

extension StaffHostelTransferDirectory on SchoolDirectory {
  String _staffHostelRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/hostel';

  String _staffHostelAllocationPath(
    SchoolMembership school,
    StudentPlacementLink student,
  ) => '${_staffHostelRoot(school)}/students/${student._studentId}/allocation';

  void _requireStaffHostelTransfer(
    SchoolMembership school,
    StudentPlacementLink student,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canReviewStaffHostelTransfer ||
        student._scope != _placementScope(school)) {
      throw _forbidden;
    }
  }

  Future<T> _staffHostelTransferRead<T>(
    String path,
    CancelToken cancel,
    T Function(Object?) parse, {
    Map<String, Object>? query,
    int bound = 4096,
  }) => _read(
    path,
    query: query,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: bound,
    parse: parse,
  );

  Future<void> _proveStaffHostelTransfer(
    SchoolMembership school,
    StudentPlacementLink student,
    CancelToken cancel,
  ) async {
    _requireStaffHostelTransfer(school, student, cancel);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _requireStaffHostelTransfer(school, student, cancel);
    final matches = memberships.where((candidate) => candidate.id == school.id);
    if (matches.length != 1 || !matches.single.canReviewStaffHostelTransfer) {
      throw _forbidden;
    }
    await _staffHostelTransferRead(
      '${_staffHostelRoot(school)}/allocation-capabilities',
      cancel,
      (raw) {
        _staffHostelPositiveFlag(raw, 'canManage');
      },
      bound: 512,
    );
    _requireStaffHostelTransfer(school, student, cancel);
  }

  void _staffHostelPositiveFlag(Object? raw, String name) {
    final wire = _staffHostelWire(raw);
    final row = wire._object(1, (key) {
      if (key != name) throw _invalid;
      return wire._boolean();
    });
    wire._end();
    if (row[name] != true) throw _forbidden;
  }

  Future<_StaffHostelAllocation> _staffHostelCurrent(
    SchoolMembership school,
    StudentPlacementLink student,
    CancelToken cancel,
  ) => _staffHostelTransferRead(
    _staffHostelAllocationPath(school, student),
    cancel,
    _staffHostelActiveAllocation,
  );

  Future<void> _staffHostelEligible(
    SchoolMembership school,
    StudentPlacementLink student,
    CancelToken cancel,
  ) => _staffHostelTransferRead(
    '${_staffHostelAllocationPath(school, student)}-options',
    cancel,
    (raw) {
      _staffHostelPositiveFlag(raw, 'eligible');
    },
    bound: 512,
  );

  Future<List<StaffHostelTransferBed>> _staffHostelAvailable(
    SchoolMembership school,
    CancelToken cancel,
    int limit,
    String? after,
  ) => _staffHostelTransferRead(
    '${_staffHostelRoot(school)}/available-beds',
    cancel,
    (raw) {
      final wire = _staffHostelWire(raw);
      final rows = <StaffHostelTransferBed>[];
      var previous = after;
      wire._require(0x5b);
      if (!wire._take(0x5d)) {
        do {
          if (rows.length >= limit) throw _invalid;
          final bed = _staffHostelBed(
            wire._object(6, (key) => _staffHostelReadBedField(wire, key)),
          );
          if (previous != null && bed._bed.compareTo(previous) <= 0) {
            throw _invalid;
          }
          rows.add(bed);
          previous = bed._bed;
        } while (wire._take(0x2c));
        wire._require(0x5d);
      }
      wire._end();
      return rows;
    },
    query: {'limit': limit, 'after': ?after},
    bound: 16 * 1024,
  );

  Future<StaffHostelTransferPage> openStaffHostelTransfer(
    SchoolMembership school,
    StudentPlacementLink student, {
    StaffHostelTransferPage? nextFrom,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    _requireStaffHostelTransfer(school, student, request);
    if (nextFrom != null &&
        (!identical(nextFrom._student, student) || !nextFrom.hasNext)) {
      throw _forbidden;
    }
    await _proveStaffHostelTransfer(school, student, request);
    final source = await _staffHostelCurrent(school, student, request);
    if (nextFrom != null && !source._sameAllocation(nextFrom._source)) {
      throw _invalid;
    }
    await _staffHostelEligible(school, student, request);
    final beds = await _staffHostelAvailable(
      school,
      request,
      _staffHostelTransferPageSize + 1,
      nextFrom?._next,
    );
    final reviewed = await _staffHostelCurrent(school, student, request);
    if (!source._sameAllocation(reviewed)) throw _invalid;
    await _staffHostelEligible(school, student, request);
    await _proveStaffHostelTransfer(school, student, request);
    return StaffHostelTransferPage._(
      student,
      source,
      List.unmodifiable(
        beds.take(_staffHostelTransferPageSize).where(source.bed._otherRoom),
      ),
      beds.length > _staffHostelTransferPageSize
          ? beds[_staffHostelTransferPageSize - 1]._bed
          : null,
    );
  });

  Future<void> _reviewHostelTransfer(
    SchoolMembership school,
    StaffHostelTransferReview review,
    CancelToken cancel,
  ) async {
    final target = review._page._student;
    final source = review._page._source;
    final selected = review.destination;
    if (!source.bed._otherRoom(selected)) throw _invalid;
    await _proveStaffHostelTransfer(school, target, cancel);
    if (!(await _staffHostelCurrent(
      school,
      target,
      cancel,
    ))._sameAllocation(source)) {
      throw _invalid;
    }
    await _staffHostelEligible(school, target, cancel);
    final exact = await _staffHostelAvailable(
      school,
      cancel,
      1,
      _staffHostelBedPredecessor(selected._bed),
    );
    if (exact.length != 1 || !exact.single._sameBed(selected)) throw _invalid;
    if (!(await _staffHostelCurrent(
      school,
      target,
      cancel,
    ))._sameAllocation(source)) {
      throw _invalid;
    }
    await _staffHostelEligible(school, target, cancel);
    await _proveStaffHostelTransfer(school, target, cancel);
  }

  Future<StaffHostelTransferReview> reviewStaffHostelTransfer(
    SchoolMembership school,
    StaffHostelTransferPage page,
    StaffHostelTransferBed bed, {
    required CancelToken cancel,
  }) async {
    if (!page.options.any((item) => identical(item, bed))) throw _forbidden;
    final review = StaffHostelTransferReview._(page, bed);
    await _withStaffFollowupTransport(
      cancel,
      (request) => _reviewHostelTransfer(school, review, request),
    );
    _requireStaffHostelTransfer(school, page._student, cancel);
    return review;
  }

  bool _matchesHostelTransferDestination(
    StaffHostelTransferReview review,
    _StaffHostelAllocation row,
  ) =>
      row.id != review._page._source.id &&
      row.bed._sameBed(review.destination) &&
      !row.day.isBefore(review._page._source.day);

  Future<bool> _observeHostelTransfer(
    SchoolMembership school,
    StaffHostelTransferReview review,
    CancelToken cancel,
  ) async {
    final student = review._page._student;
    await _proveStaffHostelTransfer(school, student, cancel);
    final current = await _staffHostelCurrent(school, student, cancel);
    await _proveStaffHostelTransfer(school, student, cancel);
    return _matchesHostelTransferDestination(review, current) &&
        (review._receipt?._sameAllocation(current) ?? true);
  }

  Future<StaffHostelTransferOutcome> saveStaffHostelTransfer(
    SchoolMembership school,
    StaffHostelTransferReview review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? StaffHostelTransferOutcome.uncertain
          : StaffHostelTransferOutcome.notSent;
    }
    review._started = true;
    final student = review._page._student;
    final key = (school.id, student._studentId);
    try {
      await _withStaffFollowupTransport(cancel, (request) async {
        await _reviewHostelTransfer(school, review, request);
        final lease = await _session.access();
        void live() {
          _requireStaffHostelTransfer(school, student, cancel);
          _requireStaffHostelTransfer(school, student, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var history = _staffHostelTransfers[this];
        if (history == null || history.generation != _session.generation) {
          history = _StaffHostelTransferAttempts(_session.generation);
          _staffHostelTransfers[this] = history;
        }
        if (!history.learners.add(key)) throw _invalid;
        final destination = review.destination;
        review._sent = true;
        final response = await _dio.post<ResponseBody>(
          '${_staffHostelAllocationPath(school, student)}/${review._page._source.id}/transfer',
          data: {
            'buildingId': destination._building,
            'roomId': destination._room,
            'bedId': destination._bed,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 201,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        live();
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          if (body != null) await body.stream.listen((_) {}).cancel();
          throw _invalid;
        }
        final frame = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 4096,
          ensureCurrent: live,
          abort: () => request.cancel(),
        );
        final receipt = _staffHostelActiveAllocation(frame);
        if (!_matchesHostelTransferDestination(review, receipt)) throw _invalid;
        review._receipt = receipt;
        if (!await _observeHostelTransfer(school, review, request)) {
          throw _invalid;
        }
      });
      _requireStaffHostelTransfer(school, student, cancel);
      return StaffHostelTransferOutcome.recorded;
    } catch (_) {
      return review._sent
          ? StaffHostelTransferOutcome.uncertain
          : StaffHostelTransferOutcome.notSent;
    }
  }

  Future<StaffHostelTransferOutcome> checkStaffHostelTransfer(
    SchoolMembership school,
    StaffHostelTransferReview review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return StaffHostelTransferOutcome.notSent;
    try {
      final matched = await _withStaffFollowupTransport(
        cancel,
        (request) => _observeHostelTransfer(school, review, request),
      );
      _requireStaffHostelTransfer(school, review._page._student, cancel);
      return matched
          ? StaffHostelTransferOutcome.observed
          : StaffHostelTransferOutcome.uncertain;
    } catch (_) {
      return StaffHostelTransferOutcome.uncertain;
    }
  }
}
