part of 'school_directory.dart';

extension OperationalRoutineClosureGrant on SchoolMembership {
  bool get canCloseOperationalRoutine =>
      canReadOperationalChecklists &&
      permissions.contains('operational_checklists.close');
}

enum RoutineCloseOutcome { notSent, denied, uncertain, closed, observed }

final class ReviewedRoutineClosure {
  ReviewedRoutineClosure._(this._view);
  final RoutineDayView _view;
  bool _started = false;
  bool _sent = false;

  RoutineKind get kind => _view.template.kind;
  DateTime get schoolDay => _view.template.schoolDay;
  int get templateVersion => _view.day!.templateVersion;
  List<RoutineItem> get checkedItems => _view.day!.items;
  bool get mayHaveSent => _sent;

  static bool isEligible(RoutineDayView view) {
    final day = view.day;
    return day != null &&
        !day.closed &&
        day._revision < _routineRevisionMax &&
        day.items.isNotEmpty &&
        day.items.every((row) => row.checked);
  }
}

final class _RoutineCloseAttempts {
  _RoutineCloseAttempts(this.generation);
  final int generation;
  final keys = <(String, String, int)>{};
}

final _routineCloseAttempts = Expando<_RoutineCloseAttempts>();

extension StaffOperationalRoutineClosure on SchoolDirectory {
  void _assertRoutineClose(
    SchoolMembership school,
    RoutineTemplate template,
    CancelToken request,
  ) {
    if (request.isCancelled) throw _unavailable;
    if (!school.canCloseOperationalRoutine ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        template._scope != _routineScope(school)) {
      throw _forbidden;
    }
  }

  Future<T> _readClosureObject<T>(
    String path,
    CancelToken request,
    T Function(Map<String, Object?>) parse, {
    int maxBytes = 4096,
  }) => _read(
    path,
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: maxBytes,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      return parse(_routineHistoryObject(raw));
    },
  );

  Future<void> _proveRoutineClose(
    SchoolMembership school,
    RoutineTemplate template,
    CancelToken request,
  ) async {
    _assertRoutineClose(school, template, request);
    final members = (await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((member) => member.id == school.id);
    if (members.length != 1 || !members.single.canCloseOperationalRoutine) {
      throw _forbidden;
    }
    final today = await _readClosureObject(
      '${_routineRoot(school)}/capabilities',
      request,
      (row) {
        if (row.length != 5 ||
            row['canRead'] is! bool ||
            row['canComplete'] is! bool ||
            row['canConfigure'] is! bool ||
            row['canClose'] is! bool) {
          throw _invalid;
        }
        if (row['canRead'] != true || row['canClose'] != true) throw _forbidden;
        return _date(row, 'schoolToday');
      },
      maxBytes: 1024,
    );
    _assertRoutineClose(school, template, request);
    if (today != template.schoolDay) throw _invalidDate;
  }

  Future<bool> _observeRoutineClosure(
    SchoolMembership school,
    RoutineDayView view,
    CancelToken request, {
    required bool closed,
  }) async {
    final template = view.template;
    final prior = view.day;
    if (prior == null || !ReviewedRoutineClosure.isEligible(view)) return false;
    await _proveRoutineClose(school, template, request);
    final exact = await _readClosureObject(
      _routinePath(school, template),
      request,
      (row) => RoutineDay._parse(template, row),
    );
    await _proveRoutineClose(school, template, request);
    return exact._key == prior._key &&
        exact.templateVersion == prior.templateVersion &&
        exact.closed == closed &&
        exact._revision == prior._revision + (closed ? 1 : 0) &&
        exact.items.length == prior.items.length &&
        Iterable<int>.generate(prior.items.length).every(
          (i) =>
              exact.items[i].code == prior.items[i].code &&
              exact.items[i].checked == prior.items[i].checked,
        );
  }

  Future<ReviewedRoutineClosure> reviewOperationalRoutineClosure(
    SchoolMembership school,
    RoutineDayView view, {
    required CancelToken cancel,
  }) async {
    if (!ReviewedRoutineClosure.isEligible(view)) throw _forbidden;
    final exact = await _withStaffFollowupTransport(
      cancel,
      (request) => _observeRoutineClosure(school, view, request, closed: false),
    );
    _assertRoutineClose(school, view.template, cancel);
    if (!exact) throw _invalid;
    return ReviewedRoutineClosure._(view);
  }

  Future<RoutineCloseOutcome> closeReviewedOperationalRoutine(
    SchoolMembership school,
    ReviewedRoutineClosure review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? RoutineCloseOutcome.uncertain
          : RoutineCloseOutcome.notSent;
    }
    review._started = true;
    final view = review._view;
    final template = view.template;
    final prior = view.day!;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (!await _observeRoutineClosure(
          school,
          view,
          request,
          closed: false,
        )) {
          return RoutineCloseOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _assertRoutineClose(school, template, cancel);
          _assertRoutineClose(school, template, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var attempts = _routineCloseAttempts[this];
        if (attempts == null || attempts.generation != _session.generation) {
          attempts = _RoutineCloseAttempts(_session.generation);
          _routineCloseAttempts[this] = attempts;
        }
        if (!attempts.keys.add((school.id, prior._key, prior._revision))) {
          return RoutineCloseOutcome.notSent;
        }
        review._sent = true;
        final reply = await _dio.post<ResponseBody>(
          '${_routinePath(school, template)}/close',
          data: {'expectedRevision': prior._revision},
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        live();
        final body = reply.data;
        if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          if (body != null) await body.stream.listen((_) {}).cancel();
          throw _invalid;
        }
        final text = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: live,
          abort: request.cancel,
        );
        final receipt = _routineHistoryObject(text);
        if (receipt.length != 3 ||
            _id(receipt) != prior._key ||
            receipt['state'] != 'CLOSED' ||
            _routineRevision(receipt, 'revision') != prior._revision + 1 ||
            !await _observeRoutineClosure(
              school,
              view,
              request,
              closed: true,
            )) {
          throw _invalid;
        }
        live();
        return RoutineCloseOutcome.closed;
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return RoutineCloseOutcome.denied;
      }
      return review._sent
          ? RoutineCloseOutcome.uncertain
          : RoutineCloseOutcome.notSent;
    } on DioException catch (error) {
      if (const [401, 403, 404].contains(error.response?.statusCode)) {
        return RoutineCloseOutcome.denied;
      }
      return review._sent
          ? RoutineCloseOutcome.uncertain
          : RoutineCloseOutcome.notSent;
    } catch (_) {
      return review._sent
          ? RoutineCloseOutcome.uncertain
          : RoutineCloseOutcome.notSent;
    }
  }

  Future<RoutineCloseOutcome> checkOperationalRoutineClosure(
    SchoolMembership school,
    ReviewedRoutineClosure review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return RoutineCloseOutcome.notSent;
    try {
      final found = await _withStaffFollowupTransport(
        cancel,
        (request) =>
            _observeRoutineClosure(school, review._view, request, closed: true),
      );
      _assertRoutineClose(school, review._view.template, cancel);
      return found
          ? RoutineCloseOutcome.observed
          : RoutineCloseOutcome.uncertain;
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return RoutineCloseOutcome.denied;
      }
      return RoutineCloseOutcome.uncertain;
    } catch (_) {
      return RoutineCloseOutcome.uncertain;
    }
  }
}
