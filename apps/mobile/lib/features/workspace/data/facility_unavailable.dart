part of 'school_directory.dart';

const _manageFacilityCatalogue = 'facilities.catalog.manage';

enum FacilityUnavailableOutcome {
  recorded,
  observed,
  blocked,
  uncertain,
  notSent,
  denied,
}

final class FacilityUnavailableReview {
  FacilityUnavailableReview._(this.room);
  final PrivateFacility room;
  bool _started = false;
  bool _sent = false;
  bool get mayHaveSent => _sent;
}

final _facilityUnavailableAttempts =
    Expando<(int, Set<(String, _FacilityId, int)>)>();

extension FacilityUnavailableDirectory on SchoolDirectory {
  void _currentUnavailable(
    SchoolMembership school,
    PrivateFacility selected,
    CancelToken request,
  ) {
    if (request.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        selected._scope != _facilityScope(school) ||
        !school.canReviewFacilityUnavailable) {
      throw _forbidden;
    }
  }

  Future<T> _readUnavailableWire<T>(
    String path,
    CancelToken request, {
    required T Function(_StaffCategoryWire) parse,
  }) => _read(
    path,
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 2048,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final value = parse(wire);
      wire._end();
      return value;
    },
  );

  Future<void> _proveUnavailableCatalogue(
    SchoolMembership school,
    PrivateFacility selected,
    CancelToken request,
  ) async {
    _currentUnavailable(school, selected, request);
    final members = await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    _currentUnavailable(school, selected, request);
    final exact = members.where((row) => row.id == school.id).toList();
    if (exact.length != 1 ||
        exact.single.slug != school.slug ||
        !exact.single.canReviewFacilityUnavailable) {
      throw _forbidden;
    }
    final enabled = await _readUnavailableWire(
      '${_facilityRoot(school)}/capabilities',
      request,
      parse: (wire) {
        final fields = wire._object(
          7,
          (name) => switch (name) {
            'canReadCatalogue' ||
            'canManageCatalogue' ||
            'canReadReservations' ||
            'canBook' ||
            'canManageReservations' => wire._boolean(),
            'schoolToday' || 'timezone' => wire._string(),
            _ => throw _invalid,
          },
        );
        _date(fields, 'schoolToday');
        _facilityZone(fields);
        return fields['canReadCatalogue'] == true &&
            fields['canManageCatalogue'] == true;
      },
    );
    _currentUnavailable(school, selected, request);
    if (!enabled) throw _forbidden;
  }

  Future<PrivateFacility> _currentRoomForUnavailable(
    SchoolMembership school,
    PrivateFacility selected,
    CancelToken request,
  ) async {
    await _proveUnavailableCatalogue(school, selected, request);
    final room = await _readUnavailableWire(
      _facilityPath(school, selected._exact),
      request,
      parse: (wire) => wire._triageRoom(selected),
    );
    if (room._exact != selected._exact ||
        room.code != selected.code ||
        room.label != selected.label ||
        room.capacity != selected.capacity) {
      throw _invalid;
    }
    await _proveUnavailableCatalogue(school, selected, request);
    return room;
  }

  Future<FacilityUnavailableReview> reviewFacilityUnavailable(
    SchoolMembership school,
    PrivateFacility selected, {
    required CancelToken cancel,
  }) async {
    if (selected.state != FacilityState.available ||
        selected._revision >= _assetMaxRevision) {
      throw _forbidden;
    }
    final exact = await _currentRoomForUnavailable(school, selected, cancel);
    if (exact.state != FacilityState.available ||
        exact._revision != selected._revision) {
      throw _invalid;
    }
    return FacilityUnavailableReview._(exact);
  }

  bool _exactUnavailable(
    PrivateFacility record,
    FacilityUnavailableReview review,
  ) =>
      record.state == FacilityState.unavailable &&
      record._revision == review.room._revision + 1;

  Future<FacilityUnavailableOutcome> settleFacilityUnavailable(
    SchoolMembership school,
    FacilityUnavailableReview review, {
    required CancelToken cancel,
    bool observe = false,
  }) async {
    if (observe ? !review._sent : review._started) {
      return FacilityUnavailableOutcome.notSent;
    }
    if (!observe) review._started = true;
    final selected = review.room;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final current = await _currentRoomForUnavailable(
          school,
          selected,
          request,
        );
        if (observe) {
          return _exactUnavailable(current, review)
              ? FacilityUnavailableOutcome.observed
              : FacilityUnavailableOutcome.uncertain;
        }
        if (current.state != FacilityState.available ||
            current._revision != selected._revision) {
          return FacilityUnavailableOutcome.notSent;
        }
        final AccessLease lease;
        try {
          lease = await _session.access();
        } on NoWorkspaceSession {
          throw _signedOut;
        } catch (_) {
          throw _unavailable;
        }
        void checkCurrent() {
          _currentUnavailable(school, selected, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        checkCurrent();
        var attempts = _facilityUnavailableAttempts[this];
        if (attempts == null || attempts.$1 != _session.generation) {
          attempts = (_session.generation, <(String, _FacilityId, int)>{});
          _facilityUnavailableAttempts[this] = attempts;
        }
        if (!attempts.$2.add((
          school.id,
          selected._exact,
          selected._revision,
        ))) {
          return FacilityUnavailableOutcome.notSent;
        }
        review._sent = true;
        final response = await _dio.put<ResponseBody>(
          '${_facilityPath(school, selected._exact)}/state',
          data: {
            'state': 'UNAVAILABLE',
            'expectedRevision': selected._revision,
          },
          cancelToken: request,
          options: Options(
            contentType: Headers.jsonContentType,
            responseType: ResponseType.stream,
            validateStatus: (status) => status == 200,
            receiveDataWhenStatusError: false,
            followRedirects: false,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        checkCurrent();
        final body = response.data;
        if (body == null ||
            response.statusCode != 200 ||
            !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          return FacilityUnavailableOutcome.uncertain;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 512,
          ensureCurrent: checkCurrent,
          abort: request.cancel,
        );
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(
          2,
          (name) => switch (name) {
            'id' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(receipt) != selected._exact.$2 ||
            receipt['revision'] != selected._revision + 1) {
          return FacilityUnavailableOutcome.uncertain;
        }
        final result = await _currentRoomForUnavailable(
          school,
          selected,
          request,
        );
        return _exactUnavailable(result, review)
            ? FacilityUnavailableOutcome.recorded
            : FacilityUnavailableOutcome.uncertain;
      });
    } on DioException catch (error) {
      if (error.response?.statusCode == 409) {
        return FacilityUnavailableOutcome.blocked;
      }
      if (const [401, 403, 404].contains(error.response?.statusCode)) {
        return FacilityUnavailableOutcome.denied;
      }
      return review._sent
          ? FacilityUnavailableOutcome.uncertain
          : FacilityUnavailableOutcome.notSent;
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return FacilityUnavailableOutcome.denied;
      }
      return review._sent
          ? FacilityUnavailableOutcome.uncertain
          : FacilityUnavailableOutcome.notSent;
    } on FormatException {
      return review._sent
          ? FacilityUnavailableOutcome.uncertain
          : FacilityUnavailableOutcome.notSent;
    }
  }
}

enum FacilityCapacityOutcome {
  recorded,
  observed,
  uncertain,
  conflict,
  notSent,
  denied,
}

final class FacilityCapacityReview {
  FacilityCapacityReview._(this.room, this.capacity);

  final PrivateFacility room;
  final int capacity;
  bool _started = false;
  bool _sent = false;

  bool get mayHaveSent => _sent;
}

final _facilityCapacityAttempts =
    Expando<(int, Set<(String, _FacilityId, int)>)>();

extension FacilityCapacityDirectory on SchoolDirectory {
  FacilityCapacityReview? prepareFacilityCapacity(
    SchoolMembership school,
    PrivateFacility selected,
    int capacity,
  ) {
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        selected._scope != _facilityScope(school) ||
        !school.canReviewFacilityUnavailable ||
        selected.state == FacilityState.retired ||
        selected._revision >= _assetMaxRevision ||
        capacity < 1 ||
        capacity > 10000 ||
        capacity == selected.capacity) {
      return null;
    }
    return FacilityCapacityReview._(selected, capacity);
  }

  Future<PrivateFacility> _readRoomForCapacity(
    SchoolMembership school,
    PrivateFacility selected,
    CancelToken request,
  ) async {
    // This is precisely the independent read + manage proof used by the
    // existing catalogue state review, not a booking or maintenance grant.
    await _proveUnavailableCatalogue(school, selected, request);
    final exact = await _readUnavailableWire(
      _facilityPath(school, selected._exact),
      request,
      parse: (wire) => wire._triageRoom(selected),
    );
    if (exact._exact != selected._exact ||
        exact.code != selected.code ||
        exact.label != selected.label ||
        exact.state != selected.state) {
      throw _invalid;
    }
    await _proveUnavailableCatalogue(school, selected, request);
    return exact;
  }

  Future<FacilityCapacityOutcome> settleFacilityCapacity(
    SchoolMembership school,
    FacilityCapacityReview review, {
    required CancelToken cancel,
    bool observe = false,
  }) async {
    if (observe ? !review._sent : review._started) {
      return FacilityCapacityOutcome.notSent;
    }
    if (!observe) review._started = true;
    final selected = review.room;
    bool matches(PrivateFacility room) =>
        room._revision == selected._revision + 1 &&
        room.capacity == review.capacity;

    try {
      return await _withStaffFollowupTransport(cancel, (request) {
        Future<FacilityCapacityOutcome> complete() async {
          final latest = await _readRoomForCapacity(school, selected, request);
          if (observe) {
            return matches(latest)
                ? FacilityCapacityOutcome.observed
                : FacilityCapacityOutcome.uncertain;
          }
          if (latest._revision != selected._revision ||
              latest.capacity != selected.capacity) {
            return FacilityCapacityOutcome.notSent;
          }
          final AccessLease lease;
          try {
            lease = await _session.access();
          } on NoWorkspaceSession {
            throw _signedOut;
          } catch (_) {
            throw _unavailable;
          }
          void current() {
            _currentUnavailable(school, selected, request);
            if (!_session.isCurrent(lease)) throw _signedOut;
          }

          current();
          var attempts = _facilityCapacityAttempts[this];
          if (attempts == null || attempts.$1 != _session.generation) {
            attempts = (_session.generation, <(String, _FacilityId, int)>{});
            _facilityCapacityAttempts[this] = attempts;
          }
          if (attempts.$2.length >= 512 ||
              !attempts.$2.add((
                school.id,
                selected._exact,
                selected._revision,
              ))) {
            return FacilityCapacityOutcome.notSent;
          }
          review._sent = true;
          final reply = await _dio.put<ResponseBody>(
            '${_facilityPath(school, selected._exact)}/details',
            data: {
              'label': latest.label,
              'capacity': review.capacity,
              'expectedRevision': selected._revision,
            },
            cancelToken: request,
            options: Options(
              contentType: Headers.jsonContentType,
              responseType: ResponseType.stream,
              followRedirects: false,
              validateStatus: (status) => status == 200,
              receiveDataWhenStatusError: false,
              headers: {
                'Authorization': 'Bearer ${lease.token}',
                'Accept': 'application/json',
                'Cache-Control': 'no-store',
              },
            ),
          );
          current();
          final body = reply.data;
          if (reply.statusCode != 200 ||
              body == null ||
              !_staffFollowupPrivateReceipt(reply.headers)) {
            throw _invalid;
          }
          final wire = _StaffCategoryWire(
            await readBoundedUtf8Body(
              body.stream,
              maxBytes: 512,
              ensureCurrent: current,
              abort: request.cancel,
            ),
          );
          final receipt = wire._object(
            2,
            (key) => switch (key) {
              'id' => wire._string(),
              'revision' => wire._revision(),
              _ => throw _invalid,
            },
          );
          wire._end();
          if (_id(receipt) != selected._exact.$2 ||
              receipt['revision'] != selected._revision + 1) {
            throw _invalid;
          }
          final exact = await _readRoomForCapacity(school, selected, request);
          current();
          return matches(exact)
              ? FacilityCapacityOutcome.recorded
              : FacilityCapacityOutcome.uncertain;
        }

        return complete().timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            if (!request.isCancelled) request.cancel();
            throw _unavailable;
          },
        );
      });
    } on DioException catch (error) {
      if (const [401, 403, 404].contains(error.response?.statusCode)) {
        return FacilityCapacityOutcome.denied;
      }
      if (error.response?.statusCode == 409) {
        return FacilityCapacityOutcome.conflict;
      }
      return review._sent
          ? FacilityCapacityOutcome.uncertain
          : FacilityCapacityOutcome.notSent;
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.signInRequired ||
          error.kind == DirectoryFailureKind.forbidden) {
        return FacilityCapacityOutcome.denied;
      }
      return review._sent
          ? FacilityCapacityOutcome.uncertain
          : FacilityCapacityOutcome.notSent;
    } on FormatException {
      return review._sent
          ? FacilityCapacityOutcome.uncertain
          : FacilityCapacityOutcome.notSent;
    }
  }
}
