part of 'school_directory.dart';

enum AssetOutOfServiceOutcome { notSent, denied, uncertain, recorded, observed }

final class AssetOutOfServiceResult {
  const AssetOutOfServiceResult._(this.outcome, [this.schoolDay]);

  final AssetOutOfServiceOutcome outcome;
  final DateTime? schoolDay;
}

enum _AssetRegisterAction { outOfService, restore, retire }

/// Current exact asset and one immutable action. A known receipt can be
/// checked again without writing. An ambiguous request is never replayed.
final class AssetOutOfServiceReview {
  AssetOutOfServiceReview._(this.asset, this._action)
    : _operation = _newReviewedOperation();

  final _AssetRegisterAction _action;

  final SchoolAssetRecord asset;
  final String _operation;
  bool _started = false;
  bool _mayHaveSent = false;
  String? _receiptId;

  bool get mayHaveSent => _mayHaveSent;
  bool get restoresAvailability => _action == _AssetRegisterAction.restore;
  bool get retiresAsset => _action == _AssetRegisterAction.retire;
  bool get canCheckRecordedEvent =>
      _receiptId != null ||
      (_action != _AssetRegisterAction.outOfService && _mayHaveSent);
  SchoolAssetState get _target => switch (_action) {
    _AssetRegisterAction.outOfService => SchoolAssetState.outOfService,
    _AssetRegisterAction.restore => SchoolAssetState.available,
    _AssetRegisterAction.retire => SchoolAssetState.retired,
  };
  AssetOutOfServiceFence get fence =>
      AssetOutOfServiceFence._(asset._scope, asset._exact);
}

/// No-repeat marker while the ordinary asset register remains open.
final class AssetOutOfServiceFence {
  const AssetOutOfServiceFence._(this._scope, this._exact);
  final _AssetScope _scope;
  final _AssetIdentity _exact;

  bool matches(SchoolAssetRecord asset) =>
      asset._scope == _scope && asset._exact == _exact;
}

const _assetServiceNotSent = AssetOutOfServiceResult._(
  AssetOutOfServiceOutcome.notSent,
);
const _assetServiceDenied = AssetOutOfServiceResult._(
  AssetOutOfServiceOutcome.denied,
);
const _assetServiceUncertain = AssetOutOfServiceResult._(
  AssetOutOfServiceOutcome.uncertain,
);

// Restore and retire compete for the same out-of-service revision. Neither
// may follow a possibly sent change in the current account generation.
final class _AssetOutOfServiceRevisionAttempts {
  _AssetOutOfServiceRevisionAttempts(this.generation);
  final int generation;
  final targets = <(String, _AssetIdentity, int)>{};
}

final _assetServiceRevisionAttempts =
    Expando<_AssetOutOfServiceRevisionAttempts>();

extension AssetOutOfServiceDirectory on SchoolDirectory {
  void _assertAssetServiceScope(
    SchoolMembership school,
    _AssetScope scope,
    CancelToken request,
  ) {
    if (request.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        scope != _assetScope(school) ||
        !school.canReviewAssetOutOfService) {
      throw _forbidden;
    }
  }

  Future<void> _proveAssetServicePermission(
    SchoolMembership school,
    _AssetScope scope,
    CancelToken request,
  ) async {
    _assertAssetServiceScope(school, scope, request);
    final current = (await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((row) => row.id == school.id).firstOrNull;
    _assertAssetServiceScope(school, scope, request);
    if (current?.canReviewAssetOutOfService != true) throw _forbidden;
    final canManage = await _readAssetServiceWire(
      '${_assetsRoot(school)}/capabilities',
      request,
      parse: (wire) {
        final flags = wire._object(
          2,
          (name) => switch (name) {
            'canRead' || 'canManage' => wire._boolean(),
            _ => throw _invalid,
          },
        );
        return flags['canRead'] == true && flags['canManage'] == true;
      },
    );
    _assertAssetServiceScope(school, scope, request);
    if (!canManage) throw _forbidden;
  }

  Future<T> _readAssetServiceWire<T>(
    String path,
    CancelToken request, {
    Map<String, Object>? query,
    int maxBytes = 2048,
    required T Function(_StaffCategoryWire) parse,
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
      final result = parse(wire);
      wire._end();
      return result;
    },
  );

  Future<SchoolAssetRecord> _currentServiceableAsset(
    SchoolMembership school,
    SchoolAssetRecord selected,
    CancelToken request, {
    required bool restore,
  }) async {
    final scope = _assetScope(school);
    if (selected._scope != scope ||
        selected.state !=
            (restore
                ? SchoolAssetState.outOfService
                : SchoolAssetState.available) ||
        selected._revision >= _assetMaxRevision) {
      throw _forbidden;
    }
    await _proveAssetServicePermission(school, scope, request);
    final fresh = await _readAssetServiceWire(
      _exactAssetPath(school, selected._exact),
      request,
      parse: (wire) => SchoolAssetRecord._parse(
        scope,
        selected._exact.$1,
        wire._object(
          8,
          (name) => switch (name) {
            'id' ||
            'categoryId' ||
            'tag' ||
            'label' ||
            'categoryLabel' ||
            'state' ||
            'registeredOn' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        ),
      ),
    );
    _assertAssetServiceScope(school, scope, request);
    if (fresh._exact != selected._exact ||
        fresh.tag != selected.tag ||
        fresh.label != selected.label ||
        fresh.registeredCategoryLabel != selected.registeredCategoryLabel ||
        fresh.registeredOn != selected.registeredOn ||
        fresh.state != selected.state ||
        fresh._revision != selected._revision) {
      throw _invalid;
    }
    await _proveAssetServicePermission(school, scope, request);
    return fresh;
  }

  Future<AssetOutOfServiceReview> reviewAssetOutOfService(
    SchoolMembership school,
    SchoolAssetRecord selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final fresh = await _currentServiceableAsset(
      school,
      selected,
      request,
      restore: false,
    );
    return AssetOutOfServiceReview._(fresh, _AssetRegisterAction.outOfService);
  });

  Future<AssetOutOfServiceReview> reviewAssetReturnToService(
    SchoolMembership school,
    SchoolAssetRecord selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final fresh = await _currentServiceableAsset(
      school,
      selected,
      request,
      restore: true,
    );
    return AssetOutOfServiceReview._(fresh, _AssetRegisterAction.restore);
  });

  Future<AssetOutOfServiceReview> reviewAssetRetirement(
    SchoolMembership school,
    SchoolAssetRecord selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final fresh = await _currentServiceableAsset(
      school,
      selected,
      request,
      restore: true,
    );
    return AssetOutOfServiceReview._(fresh, _AssetRegisterAction.retire);
  });

  Future<AssetOutOfServiceResult> recordAssetOutOfService(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
  }) => _recordAssetState(
    school,
    review,
    cancel: cancel,
    action: _AssetRegisterAction.outOfService,
  );

  Future<AssetOutOfServiceResult> recordAssetReturnToService(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
  }) => _recordAssetState(
    school,
    review,
    cancel: cancel,
    action: _AssetRegisterAction.restore,
  );

  Future<AssetOutOfServiceResult> recordAssetRetirement(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
  }) => _recordAssetState(
    school,
    review,
    cancel: cancel,
    action: _AssetRegisterAction.retire,
  );

  Future<AssetOutOfServiceResult> _recordAssetState(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
    required _AssetRegisterAction action,
  }) async {
    if (action != review._action) return _assetServiceNotSent;
    final startsOutOfService = action != _AssetRegisterAction.outOfService;
    if (review._started) {
      return review._mayHaveSent
          ? _assetServiceUncertain
          : _assetServiceNotSent;
    }
    review._started = true;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final selected = review.asset;
        final scope = selected._scope;
        await _currentServiceableAsset(
          school,
          selected,
          request,
          restore: startsOutOfService,
        );
        final AccessLease lease;
        try {
          lease = await _session.access();
        } on NoWorkspaceSession {
          throw _signedOut;
        } catch (_) {
          throw _unavailable;
        }
        void current() {
          _assertAssetServiceScope(school, scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        try {
          current();
          if (startsOutOfService) {
            var history = _assetServiceRevisionAttempts[this];
            if (history == null || history.generation != _session.generation) {
              history = _AssetOutOfServiceRevisionAttempts(_session.generation);
              _assetServiceRevisionAttempts[this] = history;
            }
            if (!history.targets.add((
              school.id,
              selected._exact,
              selected._revision,
            ))) {
              return _assetServiceNotSent;
            }
          }
          review._mayHaveSent = true;
          final result = await _dio.post<ResponseBody>(
            '${_exactAssetPath(school, selected._exact)}/state-events',
            data: {
              'state': switch (action) {
                _AssetRegisterAction.outOfService => 'OUT_OF_SERVICE',
                _AssetRegisterAction.restore => 'AVAILABLE',
                _AssetRegisterAction.retire => 'RETIRED',
              },
              'expectedRevision': selected._revision,
              'operationId': review._operation,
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
          final body = result.data;
          if (result.statusCode != 201 ||
              body == null ||
              !_staffFollowupPrivateReceipt(result.headers)) {
            throw _invalid;
          }
          final raw = await readBoundedUtf8Body(
            body.stream,
            maxBytes: 512,
            ensureCurrent: current,
            abort: request.cancel,
          );
          final wire = _StaffCategoryWire(raw);
          final receipt = wire._object(
            2,
            (name) => switch (name) {
              'id' => wire._string(),
              'assetRevision' => wire._revision(),
              _ => throw _invalid,
            },
          );
          wire._end();
          if (receipt['assetRevision'] != selected._revision + 1) {
            throw _invalid;
          }
          review._receiptId = _id(receipt);
          current();
          return await _readRecordedAssetServiceEvent(school, review, request);
        } on DioException catch (error) {
          current();
          switch (error.response?.statusCode) {
            case 401:
              throw _signedOut;
            case 403:
            case 404:
              throw _forbidden;
            default:
              throw _unavailable;
          }
        } on FormatException {
          throw _invalid;
        }
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        review._receiptId = null;
        return _assetServiceDenied;
      }
      return review._mayHaveSent
          ? _assetServiceUncertain
          : _assetServiceNotSent;
    }
  }

  Future<AssetOutOfServiceResult> checkRecordedAssetOutOfService(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
  }) async {
    if (review._action != _AssetRegisterAction.outOfService ||
        review._receiptId == null) {
      return _assetServiceUncertain;
    }
    return _checkAssetState(
      school,
      review,
      cancel: cancel,
      allowObservation: false,
    );
  }

  Future<AssetOutOfServiceResult> checkRecordedAssetReturnToService(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
  }) async {
    if (!review.restoresAvailability || !review.canCheckRecordedEvent) {
      return _assetServiceUncertain;
    }
    return _checkAssetState(
      school,
      review,
      cancel: cancel,
      allowObservation: true,
    );
  }

  Future<AssetOutOfServiceResult> checkRecordedAssetRetirement(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
  }) async {
    if (!review.retiresAsset || !review.canCheckRecordedEvent) {
      return _assetServiceUncertain;
    }
    return _checkAssetState(
      school,
      review,
      cancel: cancel,
      allowObservation: true,
    );
  }

  Future<AssetOutOfServiceResult> _checkAssetState(
    SchoolMembership school,
    AssetOutOfServiceReview review, {
    required CancelToken cancel,
    required bool allowObservation,
  }) async {
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        await _proveAssetServicePermission(
          school,
          review.asset._scope,
          request,
        );
        return _readRecordedAssetServiceEvent(
          school,
          review,
          request,
          allowObservation: allowObservation,
        );
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        review._receiptId = null;
        return _assetServiceDenied;
      }
      return _assetServiceUncertain;
    }
  }

  Future<AssetOutOfServiceResult> _readRecordedAssetServiceEvent(
    SchoolMembership school,
    AssetOutOfServiceReview review,
    CancelToken cancel, {
    bool allowObservation = false,
  }) async {
    final selected = review.asset;
    final scope = selected._scope;
    final id = review._receiptId;
    if (id == null && !allowObservation) throw _invalid;
    _assertAssetServiceScope(school, scope, cancel);
    final recorded = await _readAssetServiceWire(
      '${_exactAssetPath(school, selected._exact)}/state-events',
      cancel,
      query: {'limit': 1, 'after': selected._revision},
      parse: (wire) {
        wire._require(0x5b);
        final event = SchoolAssetStateEvent._parse(
          wire._object(
            6,
            (name) => switch (name) {
              'id' ||
              'beforeState' ||
              'afterState' ||
              'changedOn' ||
              'changedAt' => wire._string(),
              'assetRevision' => wire._revision(),
              _ => throw _invalid,
            },
          ),
        );
        wire._require(0x5d);
        return event;
      },
    );
    if ((id != null && recorded._event != id) ||
        recorded._revision != selected._revision + 1 ||
        recorded.before != selected.state ||
        recorded.after != review._target) {
      throw _invalid;
    }
    await _proveAssetServicePermission(school, scope, cancel);
    review._receiptId = null;
    return AssetOutOfServiceResult._(
      id == null
          ? AssetOutOfServiceOutcome.observed
          : AssetOutOfServiceOutcome.recorded,
      recorded.schoolDay,
    );
  }
}
