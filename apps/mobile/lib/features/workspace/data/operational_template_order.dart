part of 'school_directory.dart';

extension TemplateOrderGrant on SchoolMembership {
  bool get canReorderRoutineTemplates =>
      canReadOperationalChecklists &&
      permissions.contains('operational_checklists.configure');
}

extension OrderedRoutineTemplate on RoutineTemplate {
  List<RoutineCode> get orderedCodes => _codes;
}

final class ReviewedRoutineTemplateOrder {
  ReviewedRoutineTemplateOrder._(this._before, this.codes);
  final RoutineTemplate _before;
  final List<RoutineCode> codes;
  bool _started = false;
  bool _sent = false;
  bool get mayHaveSent => _sent;
}

enum RoutineTemplateOrderResult { notSent, denied, uncertain, saved, observed }

final class _RoutineTemplateAttempts {
  _RoutineTemplateAttempts(this.generation);
  final int generation;
  final keys = <(String, RoutineKind, String, int)>{};
}

final _routineTemplateAttempts = Expando<_RoutineTemplateAttempts>();

extension StaffRoutineTemplateOrder on SchoolDirectory {
  void _assertTemplateOrder(
    SchoolMembership school,
    RoutineTemplate template,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReorderRoutineTemplates ||
        !template.active ||
        template._scope != _routineScope(school) ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _forbidden;
    }
  }

  Future<T> _templateOrderRead<T>(
    String path,
    CancelToken cancel,
    T Function(_StaffCategoryWire) parse,
  ) => _read(
    path,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 8 * 1024,
    parse: (body) {
      if (body is! String) throw _invalid;
      final wire = _StaffCategoryWire(body);
      final result = parse(wire);
      wire._end();
      return result;
    },
  );

  Future<void> _proveTemplateOrder(
    SchoolMembership school,
    RoutineTemplate template,
    CancelToken cancel,
  ) async {
    _assertTemplateOrder(school, template, cancel);
    final memberships = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((row) => row.id == school.id);
    if (memberships.length != 1 ||
        !memberships.single.canReorderRoutineTemplates) {
      throw _forbidden;
    }
    final caps = await _templateOrderRead(
      '${_routineRoot(school)}/capabilities',
      cancel,
      (wire) => wire._object(
        5,
        (key) => switch (key) {
          'canRead' ||
          'canConfigure' ||
          'canComplete' ||
          'canClose' => wire._boolean(),
          'schoolToday' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
    _assertTemplateOrder(school, template, cancel);
    if (caps['canRead'] != true || caps['canConfigure'] != true) {
      throw _forbidden;
    }
    if (_date(caps, 'schoolToday') != template.schoolDay) throw _invalidDate;
  }

  Future<RoutineTemplate> _exactTemplateOrder(
    SchoolMembership school,
    RoutineTemplate selected,
    CancelToken cancel,
  ) async {
    await _proveTemplateOrder(school, selected, cancel);
    final rows = await _templateOrderRead(
      '${_routineRoot(school)}/templates',
      cancel,
      (wire) => wire._routineOrderTemplates(selected),
    );
    final matches = rows.where((row) => row.kind == selected.kind);
    if (matches.length != 1 || matches.single._key != selected._key) {
      throw _invalid;
    }
    await _proveTemplateOrder(school, selected, cancel);
    return matches.single;
  }

  bool _sameTemplateOrder(RoutineTemplate a, RoutineTemplate b) =>
      a._scope == b._scope &&
      a._key == b._key &&
      a.kind == b.kind &&
      a.active == b.active &&
      a._revision == b._revision &&
      a._version == b._version &&
      _sameRoutineCodes(a._codes, b._codes);

  Future<ReviewedRoutineTemplateOrder> reviewRoutineTemplateOrder(
    SchoolMembership school,
    RoutineTemplate template,
    List<RoutineCode> desired, {
    required CancelToken cancel,
  }) async {
    final copy = List<RoutineCode>.unmodifiable(desired);
    if (template._revision >= _routineRevisionMax ||
        copy.length != template._codes.length ||
        copy.toSet().length != copy.length ||
        !copy.toSet().containsAll(template._codes) ||
        _sameRoutineCodes(copy, template._codes)) {
      throw _invalid;
    }
    final exact = await _withStaffFollowupTransport(
      cancel,
      (request) => _exactTemplateOrder(school, template, request),
    );
    _assertTemplateOrder(school, template, cancel);
    if (!_sameTemplateOrder(template, exact)) throw _invalid;
    return ReviewedRoutineTemplateOrder._(template, copy);
  }

  bool _matchesTemplateOrder(
    ReviewedRoutineTemplateOrder review,
    RoutineTemplate exact,
  ) =>
      exact.active &&
      exact._revision == review._before._revision + 1 &&
      exact._version == review._before._version + 1 &&
      _sameRoutineCodes(exact._codes, review.codes);

  Future<RoutineTemplateOrderResult> saveRoutineTemplateOrder(
    SchoolMembership school,
    ReviewedRoutineTemplateOrder review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? RoutineTemplateOrderResult.uncertain
          : RoutineTemplateOrderResult.notSent;
    }
    review._started = true;
    final before = review._before;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final current = await _exactTemplateOrder(school, before, request);
        if (!_sameTemplateOrder(before, current)) {
          return RoutineTemplateOrderResult.notSent;
        }
        final lease = await _session.access();
        void live() {
          _assertTemplateOrder(school, before, cancel);
          _assertTemplateOrder(school, before, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var attempts = _routineTemplateAttempts[this];
        if (attempts == null || attempts.generation != _session.generation) {
          attempts = _RoutineTemplateAttempts(_session.generation);
          _routineTemplateAttempts[this] = attempts;
        }
        if (!attempts.keys.add((
          school.id,
          before.kind,
          before._key,
          before._revision,
        ))) {
          return RoutineTemplateOrderResult.notSent;
        }
        review._sent = true;
        final reply = await _dio.put<ResponseBody>(
          '${_routineRoot(school)}/templates/${before.kind._wire}',
          data: {
            'itemCodes': review.codes.map((code) => code._wire).toList(),
            'expectedRevision': before._revision,
          },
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
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: live,
          abort: request.cancel,
        );
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(
          3,
          (key) => switch (key) {
            'id' || 'state' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(receipt) != before._key ||
            receipt['state'] != 'ACTIVE' ||
            receipt['revision'] != before._revision + 1 ||
            !_matchesTemplateOrder(
              review,
              await _exactTemplateOrder(school, before, request),
            )) {
          throw _invalid;
        }
        live();
        return RoutineTemplateOrderResult.saved;
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return RoutineTemplateOrderResult.denied;
      }
      return review._sent
          ? RoutineTemplateOrderResult.uncertain
          : RoutineTemplateOrderResult.notSent;
    } on DioException catch (error) {
      if (const [401, 403, 404].contains(error.response?.statusCode)) {
        return RoutineTemplateOrderResult.denied;
      }
      return review._sent
          ? RoutineTemplateOrderResult.uncertain
          : RoutineTemplateOrderResult.notSent;
    } catch (_) {
      return review._sent
          ? RoutineTemplateOrderResult.uncertain
          : RoutineTemplateOrderResult.notSent;
    }
  }

  Future<RoutineTemplateOrderResult> checkRoutineTemplateOrder(
    SchoolMembership school,
    ReviewedRoutineTemplateOrder review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return RoutineTemplateOrderResult.notSent;
    final before = review._before;
    try {
      final exact = await _withStaffFollowupTransport(
        cancel,
        (request) => _exactTemplateOrder(school, before, request),
      );
      _assertTemplateOrder(school, before, cancel);
      return _matchesTemplateOrder(review, exact)
          ? RoutineTemplateOrderResult.observed
          : RoutineTemplateOrderResult.uncertain;
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return RoutineTemplateOrderResult.denied;
      }
      return RoutineTemplateOrderResult.uncertain;
    } catch (_) {
      return RoutineTemplateOrderResult.uncertain;
    }
  }
}

extension _RoutineOrderWire on _StaffCategoryWire {
  List<T> _boundedRoutineList<T>(int bound, T Function() next) {
    _require(0x5b);
    final rows = <T>[];
    if (!_take(0x5d)) {
      do {
        if (rows.length == bound) throw _invalid;
        rows.add(next());
      } while (_take(0x2c));
      _require(0x5d);
    }
    return rows;
  }

  List<RoutineTemplate> _routineOrderTemplates(RoutineTemplate template) {
    final rows = _boundedRoutineList(RoutineKind.values.length, () {
      final row = _object(
        6,
        (key) => switch (key) {
          'id' || 'state' || 'kind' => _string(),
          'revision' || 'version' => _revision(),
          'itemCodes' => _boundedRoutineList(
            RoutineCode.values.length,
            _string,
          ),
          _ => throw _invalid,
        },
      );
      return RoutineTemplate._parse(template._scope, template.schoolDay, row);
    });
    if (rows.map((row) => row.kind).toSet().length != rows.length ||
        rows.map((row) => row._key).toSet().length != rows.length) {
      throw _invalid;
    }
    return rows;
  }
}
