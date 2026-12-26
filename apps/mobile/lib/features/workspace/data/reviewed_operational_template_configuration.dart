part of 'school_directory.dart';

// A separate membership-change lane for an existing ACTIVE checklist
// template. Pure reorder remains in the existing reviewed order workflow.
// No day/mark/close/retire action or physical outcome is inferred.
enum RoutineTemplateConfigurationOutcome { notSent, uncertain, recorded, observed }

typedef _RoutineConfigurationKey = (String, RoutineKind, String, int);

final class ReviewedRoutineTemplateConfiguration {
  ReviewedRoutineTemplateConfiguration._(this._directory, this._school, this._lease,
      this._lifetime, this._attempts, this._key, this._before, this._desired);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AccessLease? _lease;
  final CancelToken _lifetime;
  _RoutineTemplateAttempts? _attempts;
  _RoutineConfigurationKey? _key;
  RoutineTemplate? _before;
  List<RoutineCode>? _desired;
  void Function()? _unregister;
  void Function()? _detachLifetime;
  CancelToken? _operation;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    final lease = _lease;
    if (_lifetime.isCancelled || lease == null || !_directory._session.isCurrentBearer(lease)) {
      forget();
    }
    return _before != null && _desired != null;
  }

  // Test-only ownership flag; never exposes the lease, key or bearer.
  bool get retainsRoutineConfigurationOwnershipForTesting => _lease != null || _key != null;

  RoutineKind? get kind => _current ? _before!.kind : null;
  int? get expectedRevision => _current ? _before!._revision : null;
  List<RoutineCode> get currentCodes => _current ? _before!._codes : const [];
  List<RoutineCode> get desiredCodes => _current ? _desired! : const [];
  bool get mayCheck => _current && _attempted && !_busy && !_finished && !_contradiction;

  void _watchLifetime() {
    // The caller's pending cancellation future keeps only a detachable callback,
    // not this review after explicit forget or another ownership loss.
    void Function()? forward = forget;
    _detachLifetime = () { forward = null; };
    unawaited(_lifetime.whenCancel.then<void>((_) => forward?.call()));
  }

  void forget() {
    _detachLifetime?.call();
    _detachLifetime = null;
    _unregister?.call();
    _unregister = null;
    _school = null;
    _lease = null;
    _attempts = null;
    _key = null;
    _before = null;
    _desired = null;
    final operation = _operation;
    _operation = null;
    if (operation != null && !operation.isCancelled) operation.cancel();
  }

  Future<T> _run<T>(CancelToken caller, Future<T> Function(CancelToken) action) async {
    if (caller.isCancelled || !_current || _operation != null) throw _forbidden;
    final operation = _operation = CancelToken();
    CancelToken? forward = operation;
    unawaited(caller.whenCancel.then<void>((_) => forward?.cancel()));
    try {
      return await Future.any<T>([
        action(operation),
        operation.whenCancel.then<T>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
    } finally {
      forward = null;
      if (identical(_operation, operation)) _operation = null;
    }
  }
}

extension RoutineTemplateConfigurationDirectory on SchoolDirectory {
  bool canReviewRoutineTemplateConfiguration(SchoolMembership school, RoutineTemplate selected) =>
      school.canReorderRoutineTemplates && selected.active &&
      selected._scope == _routineScope(school) && selected._revision < _routineRevisionMax &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended;

  _RoutineTemplateAttempts _routineConfigurationAttempts() {
    // Share only the existing exact revision attempt fence. Do not change
    // the original reorder adapter, its permission or permitted item set.
    var attempts = _routineTemplateAttempts[this];
    if (attempts == null || attempts.generation != _session.generation) {
      attempts = _RoutineTemplateAttempts(_session.generation);
      _routineTemplateAttempts[this] = attempts;
    }
    return attempts;
  }

  _RoutineConfigurationKey _routineConfigurationKey(SchoolMembership school, RoutineTemplate selected) =>
      (school.id, selected.kind, selected._key, selected._revision);

  bool _routineConfigurationAvailable(_RoutineTemplateAttempts attempts, _RoutineConfigurationKey key) =>
      attempts.keys.length < 2048 && !attempts.keys.contains(key);

  bool _routineConfigurationCurrent(SchoolMembership school, ReviewedRoutineTemplateConfiguration review) =>
      identical(review._directory, this) && identical(review._school, school) &&
      review._current && canReviewRoutineTemplateConfiguration(school, review._before!) &&
      identical(review._attempts, _routineConfigurationAttempts());

  Future<ReviewedRoutineTemplateConfiguration> reviewRoutineTemplateConfiguration(
      SchoolMembership school, RoutineTemplate selected, AccessLease selectionLease,
      List<RoutineCode> proposed, {required CancelToken cancel}) async {
    final desired = List<RoutineCode>.unmodifiable(proposed);
    final set = desired.toSet(), existing = selected._codes.toSet();
    if (desired.isEmpty || desired.length > RoutineCode.values.length ||
        set.length != desired.length ||
        (set.length == existing.length && set.containsAll(existing))) {
      throw _invalid;
    }
    if (cancel.isCancelled || !_session.isCurrentBearer(selectionLease) ||
        !canReviewRoutineTemplateConfiguration(school, selected)) {
      throw _forbidden;
    }
    _comparisonId(selected._key);
    final attempts = _routineConfigurationAttempts(), key = _routineConfigurationKey(school, selected);
    if (!_routineConfigurationAvailable(attempts, key)) throw _forbidden;
    final operation = CancelToken();
    CancelToken? forward = operation;
    void Function()? unregister;
    final RoutineTemplate exact;
    try {
      unregister = _session.registerAccessCleanup(selectionLease, operation.cancel);
      unawaited(cancel.whenCancel.then<void>((_) => forward?.cancel()));
      final reader = _RoutineConfigurationReader(this, school, selected, selectionLease, operation);
      exact = await Future.any<RoutineTemplate>([
        reader.exact(),
        operation.whenCancel.then<RoutineTemplate>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 15), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
    } on _RoutineConfigurationPointMissing {
      throw _invalid;
    } on NoWorkspaceSession {
      throw _signedOut;
    } finally {
      forward = null;
      unregister?.call();
      if (!operation.isCancelled) operation.cancel();
    }
    if (cancel.isCancelled || !_session.isCurrentBearer(selectionLease) ||
        !canReviewRoutineTemplateConfiguration(school, selected) || !_sameTemplateOrder(selected, exact) ||
        !identical(attempts, _routineConfigurationAttempts()) || !_routineConfigurationAvailable(attempts, key)) {
      throw _forbidden;
    }
    final review = ReviewedRoutineTemplateConfiguration._(this, school, selectionLease, cancel,
        attempts, key, exact, desired);
    try {
      review._unregister = _session.registerAccessCleanup(selectionLease, review.forget);
      review._watchLifetime();
      if (!canConfirmRoutineTemplateConfiguration(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  bool canConfirmRoutineTemplateConfiguration(SchoolMembership school, ReviewedRoutineTemplateConfiguration review) =>
      !review._attempted && !review._busy && !review._finished && !review._contradiction &&
      _routineConfigurationCurrent(school, review) &&
      review._attempts != null && review._key != null &&
      _routineConfigurationAvailable(review._attempts!, review._key!);

  Future<RoutineTemplateConfigurationOutcome> confirmRoutineTemplateConfiguration(
      SchoolMembership school, ReviewedRoutineTemplateConfiguration review,
      {required bool confirmed, required CancelToken cancel}) async {
    final before = review._before, desired = review._desired;
    final lease = review._lease, attempts = review._attempts, key = review._key;
    if (!confirmed || cancel.isCancelled || before == null || desired == null ||
        lease == null || attempts == null || key == null ||
        !canConfirmRoutineTemplateConfiguration(school, review)) {
      return RoutineTemplateConfigurationOutcome.notSent;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) async {
        final reader = _RoutineConfigurationReader(this, school, before, lease, operation);
        void current() {
          reader.current();
          if (!_routineConfigurationCurrent(school, review) || !identical(review._before, before) ||
              !identical(review._desired, desired)) {
            throw _forbidden;
          }
        }
        final exact = await reader.exact();
        current();
        if (!_sameTemplateOrder(before, exact)) throw _forbidden;
        final receipt = await reader.configure(desired, beforeSend: () {
          current();
          if (review._attempted || !identical(attempts, review._attempts) || key != review._key ||
              !_routineConfigurationAvailable(attempts, key) || !attempts.keys.add(key)) {
            throw _forbidden;
          }
          review._attempted = true;
        });
        current();
        if (receipt['id'] != before._key || receipt['state'] != 'ACTIVE' ||
            receipt['revision'] != before._revision + 1) {
          review._contradiction = true;
          throw _invalid;
        }
        await _observeRoutineConfiguration(reader, review, before, desired);
        current();
      });
      if (cancel.isCancelled || !_routineConfigurationCurrent(school, review) || review._contradiction) {
        return RoutineTemplateConfigurationOutcome.uncertain;
      }
      review._finished = true;
      return RoutineTemplateConfigurationOutcome.recorded;
    } catch (_) {
      return review._attempted ? RoutineTemplateConfigurationOutcome.uncertain : RoutineTemplateConfigurationOutcome.notSent;
    } finally {
      review._busy = false;
    }
  }

  Future<void> _observeRoutineConfiguration(_RoutineConfigurationReader reader,
      ReviewedRoutineTemplateConfiguration review, RoutineTemplate before, List<RoutineCode> desired) async {
    if (!_routineConfigurationCurrent(reader.school, review) || review._contradiction) throw _forbidden;
    final RoutineTemplate exact;
    try {
      exact = await reader.exact();
    } on _RoutineConfigurationPointMissing {
      review._contradiction = true;
      throw _invalid;
    }
    reader.current();
    if (!_routineConfigurationCurrent(reader.school, review) || !identical(before, review._before) ||
        !identical(desired, review._desired)) {
      throw _forbidden;
    }
    if (exact._key != before._key || !exact.active || exact._revision != before._revision + 1 ||
        exact._version != before._version + 1 || !_sameRoutineCodes(exact._codes, desired)) {
      // Only an exact unchanged original is not contradictory. Neither an
      // earlier row nor any different version or order can later be proof.
      if (!_sameTemplateOrder(before, exact)) review._contradiction = true;
      throw _invalid;
    }
  }

  Future<RoutineTemplateConfigurationOutcome> checkRoutineTemplateConfiguration(
      SchoolMembership school, ReviewedRoutineTemplateConfiguration review, {required CancelToken cancel}) async {
    final before = review._before, desired = review._desired, lease = review._lease;
    if (before == null || desired == null || lease == null || cancel.isCancelled || !review.mayCheck ||
        !_routineConfigurationCurrent(school, review)) {
      return RoutineTemplateConfigurationOutcome.uncertain;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) async {
        final reader = _RoutineConfigurationReader(this, school, before, lease, operation);
        await _observeRoutineConfiguration(reader, review, before, desired);
      });
      if (cancel.isCancelled || !_routineConfigurationCurrent(school, review) || review._contradiction) {
        return RoutineTemplateConfigurationOutcome.uncertain;
      }
      review._finished = true;
      return RoutineTemplateConfigurationOutcome.observed;
    } catch (_) {
      return RoutineTemplateConfigurationOutcome.uncertain;
    } finally {
      review._busy = false;
    }
  }
}

final class _RoutineConfigurationPointMissing implements Exception {
  const _RoutineConfigurationPointMissing();
}

final class _RoutineConfigurationReader {
  _RoutineConfigurationReader(this.directory, this.school, this.selected, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final RoutineTemplate selected;
  final AccessLease lease;
  final CancelToken request;
  String get root => '/api/v1/schools/${_comparisonId(school.id)}/operational-checklists';

  void current() {
    if (request.isCancelled || !directory._session.isCurrentBearer(lease) ||
        !directory.canReviewRoutineTemplateConfiguration(school, selected)) {
      throw _forbidden;
    }
  }

  Future<void> prove() async {
    current();
    final members = await directory._readMemberships(cancel: request,
        retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    current();
    final matches = members.where((member) => member.id == school.id);
    if (members.map((member) => _comparisonId(member.id)).toSet().length != members.length ||
        matches.length != 1 || matches.single.slug.value != school.slug.value ||
        matches.single.displayName != school.displayName || !matches.single.canReorderRoutineTemplates) {
      throw _forbidden;
    }
    final wire = _StaffCategoryWire(await read('$root/capabilities'));
    final caps = wire._object(5, (key) => switch (key) {
      'canRead' || 'canConfigure' || 'canComplete' || 'canClose' => wire._boolean(),
      'schoolToday' => wire._string(), _ => throw _invalid,
    });
    wire._end();
    current();
    if (caps['canRead'] != true || caps['canConfigure'] != true ||
        _date(caps, 'schoolToday') != selected.schoolDay) {
      throw _forbidden;
    }
  }

  Future<RoutineTemplate> exact() async {
    await prove();
    final wire = _StaffCategoryWire(await read('$root/templates'));
    final rows = wire._routineOrderTemplates(selected);
    wire._end();
    final matches = rows.where((row) => row.kind == selected.kind);
    await prove();
    current();
    if (matches.isEmpty) throw const _RoutineConfigurationPointMissing();
    if (matches.length != 1) throw _invalid;
    return matches.single;
  }

  Future<Map<String, Object?>> configure(List<RoutineCode> desired,
      {required void Function() beforeSend}) async {
    current();
    final wire = _StaffCategoryWire(await read('$root/templates/${selected.kind._wire}',
        data: {'itemCodes': desired.map((code) => code._wire).toList(), 'expectedRevision': selected._revision},
        beforeSend: beforeSend));
    final receipt = wire._object(3, (key) => switch (key) {
      'id' || 'state' => wire._string(), 'revision' => wire._revision(), _ => throw _invalid,
    });
    wire._end();
    return receipt;
  }

  Future<String> read(String path, {Map<String, Object?>? data, void Function()? beforeSend}) async {
    ResponseBody? remaining;
    const bound = 8192;
    try {
      current();
      if (data != null) {
        if (path != '$root/templates/${selected.kind._wire}' || beforeSend == null) throw _invalid;
        beforeSend();
      } else if (path != '$root/capabilities' && path != '$root/templates') {
        throw _invalid;
      }
      final reply = await directory._dio.request<ResponseBody>(path, data: data, cancelToken: request,
          options: Options(method: data == null ? 'GET' : 'PUT', responseType: ResponseType.stream,
              followRedirects: false, receiveDataWhenStatusError: false, validateStatus: (code) => code == 200,
              contentType: data == null ? null : Headers.jsonContentType,
              headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
      remaining = reply.data;
      current();
      final body = remaining, envelope = _assignedCourseDraftEnvelope(reply.headers, bound);
      if (body == null || reply.statusCode != 200) throw _invalid;
      remaining = null;
      final raw = await _readRoutineConfigurationBody(body.stream, bound, request, current);
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {401 => _signedOut, 403 || 404 => _forbidden, _ => _unavailable};
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        if (!request.isCancelled) request.cancel();
        unawaited(_detachRoutineConfigurationBody(body));
      }
    }
  }
}

Future<void> _detachRoutineConfigurationBody(ResponseBody body) async {
  try {
    final subscription = body.stream.listen((_) {}, onError: (Object _) {});
    await subscription.cancel();
  } catch (_) {
    // The invalid response has already been aborted.
  }
}

Future<String> _readRoutineConfigurationBody(Stream<List<int>> stream, int maximum,
    CancelToken owner, void Function() current) {
  final result = Completer<String>();
  final bytes = <int>[];
  StreamSubscription<List<int>>? subscription;
  void Function()? onCancellation;

  void detach() {
    final active = subscription;
    subscription = null;
    if (active != null) unawaited(_detachRoutineConfigurationSubscription(active));
  }

  void fail(Object error, StackTrace stack) {
    if (result.isCompleted) return;
    onCancellation = null;
    bytes.clear();
    result.completeError(error, stack);
    if (!owner.isCancelled) owner.cancel();
    detach();
  }

  try {
    current();
    onCancellation = () => fail(_signedOut, StackTrace.current);
    unawaited(owner.whenCancel.then<void>((_) => onCancellation?.call()));
    subscription = stream.listen((chunk) {
      if (result.isCompleted) return;
      try {
        current();
        if (chunk.length > maximum - bytes.length) throw _invalid;
        bytes.addAll(chunk);
      } catch (error, stack) {
        fail(error, stack);
      }
    }, onError: fail, onDone: () {
      if (result.isCompleted) return;
      try {
        current();
        final raw = utf8.decode(bytes);
        bytes.clear();
        onCancellation = null;
        result.complete(raw);
        detach();
      } catch (error, stack) {
        fail(error, stack);
      }
    });
    // Some stream implementations complete during listen itself.
    if (result.isCompleted) detach();
  } catch (error, stack) {
    fail(error, stack);
  }
  return result.future;
}

Future<void> _detachRoutineConfigurationSubscription(StreamSubscription<List<int>> subscription) async {
  try {
    await subscription.cancel();
  } catch (_) {
    // The exact owner was aborted. Never wait for hostile cleanup.
  }
}

// Initial creation is deliberately separate from existing-template editing.
// The zero-revision fence uses a kind and no template ID; it cannot collide
// with an existing-template attempt, which has a canonical UUID and revision.
final class ReviewedRoutineTemplateCreation {
  ReviewedRoutineTemplateCreation._(this._directory, this._school, this._lease,
      this._lifetime, this._attempts, this._key, this._day, this._kind, this._desired);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AccessLease? _lease;
  final CancelToken _lifetime;
  _RoutineTemplateAttempts? _attempts;
  _RoutineConfigurationKey? _key;
  DateTime? _day;
  RoutineKind? _kind;
  String? _receiptId;
  List<RoutineCode>? _desired;
  void Function()? _unregister;
  void Function()? _detachLifetime;
  CancelToken? _operation;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    final lease = _lease;
    if (_lifetime.isCancelled || lease == null || !_directory._session.isCurrentBearer(lease)) {
      forget();
    }
    return _day != null && _kind != null && _desired != null;
  }

  // Test-only ownership flag; never exposes the lease, key or bearer.
  bool get retainsRoutineCreationOwnershipForTesting => _lease != null || _key != null;

  RoutineKind? get kind => _current ? _kind : null;
  int? get expectedRevision => _current ? 0 : null;
  List<RoutineCode> get desiredCodes => _current ? _desired! : const [];
  bool get mayCheck => _current && _attempted && !_busy && !_finished && !_contradiction;

  void _watchLifetime() {
    // The caller's pending cancellation future keeps only a detachable callback,
    // not this review after explicit forget or another ownership loss.
    void Function()? forward = forget;
    _detachLifetime = () { forward = null; };
    unawaited(_lifetime.whenCancel.then<void>((_) => forward?.call()));
  }

  void forget() {
    _detachLifetime?.call();
    _detachLifetime = null;
    _unregister?.call();
    _unregister = null;
    _school = null;
    _lease = null;
    _attempts = null;
    _key = null;
    _day = null;
    _kind = null;
    _receiptId = null;
    _desired = null;
    final operation = _operation;
    _operation = null;
    if (operation != null && !operation.isCancelled) operation.cancel();
  }

  Future<T> _run<T>(CancelToken caller, Future<T> Function(CancelToken) action) async {
    if (caller.isCancelled || !_current || _operation != null) throw _forbidden;
    final operation = _operation = CancelToken();
    CancelToken? forward = operation;
    unawaited(caller.whenCancel.then<void>((_) => forward?.cancel()));
    try {
      return await Future.any<T>([
        action(operation),
        operation.whenCancel.then<T>((_) => throw _signedOut),
      ]).timeout(const Duration(seconds: 30), onTimeout: () {
        if (!operation.isCancelled) operation.cancel();
        throw _unavailable;
      });
    } finally {
      forward = null;
      if (identical(_operation, operation)) _operation = null;
    }
  }
}


extension RoutineTemplateCreationDirectory on SchoolDirectory {
  bool canReviewRoutineTemplateCreation(SchoolMembership school) =>
      school.canReorderRoutineTemplates && _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended;

  bool _creationCurrent(SchoolMembership school, ReviewedRoutineTemplateCreation review) =>
      identical(review._directory, this) && identical(review._school, school) &&
      review._current && canReviewRoutineTemplateCreation(school) &&
      identical(review._attempts, _routineConfigurationAttempts());

  Future<ReviewedRoutineTemplateCreation> reviewRoutineTemplateCreation(
      SchoolMembership school, RoutineCatalogue catalogue, RoutineKind kind,
      AccessLease lease, List<RoutineCode> proposed, {required CancelToken cancel}) async {
    final desired = List<RoutineCode>.unmodifiable(proposed);
    if (desired.isEmpty || desired.length > RoutineCode.values.length ||
        desired.toSet().length != desired.length ||
        catalogue.templates.any((row) => row.kind == kind)) {
      throw _invalid;
    }
    if (cancel.isCancelled || !_session.isCurrentBearer(lease) ||
        !canReviewRoutineTemplateCreation(school)) {
      throw _forbidden;
    }
    _comparisonId(school.id);
    final attempts = _routineConfigurationAttempts();
    final key = (school.id, kind, '', 0);
    if (!_routineConfigurationAvailable(attempts, key)) throw _forbidden;
    final review = ReviewedRoutineTemplateCreation._(this, school, lease, cancel,
        attempts, key, catalogue.schoolDay, kind, desired);
    try {
      review._unregister = _session.registerAccessCleanup(lease, review.forget);
      review._watchLifetime();
      final existing = await review._run(cancel, (operation) =>
          _RoutineCreationReader(this, school, kind, catalogue.schoolDay, lease, operation, review.forget).exact());
      if (existing != null || !canConfirmRoutineTemplateCreation(school, review)) throw _forbidden;
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    } catch (_) {
      review.forget();
      rethrow;
    }
  }

  bool canConfirmRoutineTemplateCreation(SchoolMembership school, ReviewedRoutineTemplateCreation review) =>
      !review._attempted && !review._busy && !review._finished && !review._contradiction &&
      _creationCurrent(school, review) &&
      review._attempts != null && review._key != null &&
      _routineConfigurationAvailable(review._attempts!, review._key!);

  Future<RoutineTemplateConfigurationOutcome> confirmRoutineTemplateCreation(
      SchoolMembership school, ReviewedRoutineTemplateCreation review,
      {required bool confirmed, required CancelToken cancel}) async {
    final day = review._day, kind = review._kind, desired = review._desired;
    final lease = review._lease, attempts = review._attempts, key = review._key;
    if (!confirmed || cancel.isCancelled || day == null || kind == null ||
        desired == null || lease == null || attempts == null || key == null ||
        !canConfirmRoutineTemplateCreation(school, review)) {
      return RoutineTemplateConfigurationOutcome.notSent;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) async {
        final reader = _RoutineCreationReader(this, school, kind, day, lease, operation, review.forget);
        void current() {
          reader.current();
          if (!_creationCurrent(school, review) || review._kind != kind ||
              !identical(review._desired, desired)) {
            throw _forbidden;
          }
        }
        final existing = await reader.exact();
        current();
        if (existing != null) throw _forbidden;
        final receipt = await reader.configure(desired, beforeSend: () {
          current();
          if (review._attempted || !identical(attempts, review._attempts) || key != review._key ||
              !_routineConfigurationAvailable(attempts, key) || !attempts.keys.add(key)) {
            throw _forbidden;
          }
          review._attempted = true;
        });
        current();
        try {
          if (receipt['state'] != 'ACTIVE' || receipt['revision'] != 1) throw _invalid;
          review._receiptId = _comparisonId(_id(receipt));
        } catch (_) {
          review._contradiction = true;
          rethrow;
        }
        await _observeRoutineCreation(reader, review, desired);
        current();
      });
      if (cancel.isCancelled || !_creationCurrent(school, review) || review._contradiction) {
        return RoutineTemplateConfigurationOutcome.uncertain;
      }
      review._finished = true;
      return RoutineTemplateConfigurationOutcome.recorded;
    } catch (_) {
      return review._attempted ? RoutineTemplateConfigurationOutcome.uncertain : RoutineTemplateConfigurationOutcome.notSent;
    } finally {
      review._busy = false;
    }
  }

  Future<void> _observeRoutineCreation(_RoutineCreationReader reader,
      ReviewedRoutineTemplateCreation review, List<RoutineCode> desired) async {
    if (!_creationCurrent(reader.school, review) || review._contradiction) throw _forbidden;
    final exact = await reader.exact();
    reader.current();
    if (!_creationCurrent(reader.school, review) || !identical(desired, review._desired)) throw _forbidden;
    // A missing kind does not establish failure. A differing exact record
    // is contradictory and can never be used as proof of this proposal.
    if (exact == null) throw _invalid;
    if (!exact.active || exact._revision != 1 || exact._version != 1 ||
        !_sameRoutineCodes(exact._codes, desired) ||
        (review._receiptId != null && exact._key != review._receiptId)) {
      review._contradiction = true;
      throw _invalid;
    }
  }

  Future<RoutineTemplateConfigurationOutcome> checkRoutineTemplateCreation(
      SchoolMembership school, ReviewedRoutineTemplateCreation review, {required CancelToken cancel}) async {
    final day = review._day, kind = review._kind, desired = review._desired, lease = review._lease;
    if (day == null || kind == null || desired == null || lease == null ||
        cancel.isCancelled || !review.mayCheck || !_creationCurrent(school, review)) {
      return RoutineTemplateConfigurationOutcome.uncertain;
    }
    review._busy = true;
    try {
      await review._run(cancel, (operation) async {
        final reader = _RoutineCreationReader(this, school, kind, day, lease, operation, review.forget);
        await _observeRoutineCreation(reader, review, desired);
      });
      if (cancel.isCancelled || !_creationCurrent(school, review) || review._contradiction) {
        return RoutineTemplateConfigurationOutcome.uncertain;
      }
      review._finished = true;
      return RoutineTemplateConfigurationOutcome.observed;
    } catch (_) {
      return RoutineTemplateConfigurationOutcome.uncertain;
    } finally {
      review._busy = false;
    }
  }
}
final class _RoutineCreationReader {
  _RoutineCreationReader(this.directory, this.school, this.kind, this.day, this.lease, this.request, this.onDenied);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final RoutineKind kind;
  final DateTime day;
  final AccessLease lease;
  final CancelToken request;
  final void Function() onDenied;
  String get root => '/api/v1/schools/${_comparisonId(school.id)}/operational-checklists';

  void current() {
    if (request.isCancelled || !directory._session.isCurrentBearer(lease) ||
        !directory.canReviewRoutineTemplateCreation(school)) {
      onDenied();
      throw _forbidden;
    }
  }

  Future<void> prove() async {
    current();
    final List<SchoolMembership> members;
    try {
      members = await directory._readMemberships(cancel: request,
          retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        onDenied();
      }
      rethrow;
    }
    current();
    final matches = members.where((member) => member.id == school.id);
    if (members.map((member) => _comparisonId(member.id)).toSet().length != members.length ||
        matches.length != 1 || matches.single.slug.value != school.slug.value ||
        matches.single.displayName != school.displayName || !matches.single.canReorderRoutineTemplates) {
      onDenied();
      throw _forbidden;
    }
    final wire = _StaffCategoryWire(await read('$root/capabilities'));
    final caps = wire._object(5, (key) => switch (key) {
      'canRead' || 'canConfigure' || 'canComplete' || 'canClose' => wire._boolean(),
      'schoolToday' => wire._string(), _ => throw _invalid,
    });
    wire._end();
    current();
    if (caps['canRead'] != true || caps['canConfigure'] != true ||
        _date(caps, 'schoolToday') != day) {
      onDenied();
      throw _forbidden;
    }
  }

  Future<RoutineTemplate?> exact() async {
    await prove();
    final wire = _StaffCategoryWire(await read('$root/templates'));
    final rows = wire._boundedRoutineList(RoutineKind.values.length, () {
      final row = wire._object(6, (key) => switch (key) {
        'id' || 'state' || 'kind' => wire._string(),
        'revision' || 'version' => wire._revision(),
        'itemCodes' => wire._boundedRoutineList(RoutineCode.values.length, wire._string),
        _ => throw _invalid,
      });
      _comparisonId(_id(row));
      return RoutineTemplate._parse(directory._routineScope(school), day, row);
    });
    if (rows.map((row) => row.kind).toSet().length != rows.length ||
        rows.map((row) => row._key).toSet().length != rows.length) {
      throw _invalid;
    }
    wire._end();
    final matches = rows.where((row) => row.kind == kind);
    await prove();
    current();
    if (matches.isEmpty) return null;
    if (matches.length != 1) throw _invalid;
    return matches.single;
  }

  Future<Map<String, Object?>> configure(List<RoutineCode> desired,
      {required void Function() beforeSend}) async {
    current();
    final wire = _StaffCategoryWire(await read('$root/templates/${kind._wire}',
        data: {'itemCodes': desired.map((code) => code._wire).toList(), 'expectedRevision': 0},
        beforeSend: beforeSend));
    final receipt = wire._object(3, (key) => switch (key) {
      'id' || 'state' => wire._string(), 'revision' => wire._revision(), _ => throw _invalid,
    });
    wire._end();
    return receipt;
  }

  Future<String> read(String path, {Map<String, Object?>? data, void Function()? beforeSend}) async {
    ResponseBody? remaining;
    const bound = 8192;
    try {
      current();
      if (data != null) {
        if (path != '$root/templates/${kind._wire}' || beforeSend == null) throw _invalid;
        beforeSend();
      } else if (path != '$root/capabilities' && path != '$root/templates') {
        throw _invalid;
      }
      final reply = await directory._dio.request<ResponseBody>(path, data: data, cancelToken: request,
          options: Options(method: data == null ? 'GET' : 'PUT', responseType: ResponseType.stream,
              followRedirects: false, receiveDataWhenStatusError: false, validateStatus: (code) => code == 200,
              contentType: data == null ? null : Headers.jsonContentType,
              headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
      remaining = reply.data;
      current();
      final body = remaining, envelope = _assignedCourseDraftEnvelope(reply.headers, bound);
      if (body == null || reply.statusCode != 200) throw _invalid;
      remaining = null;
      final raw = await _readRoutineConfigurationBody(body.stream, bound, request, current);
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } on DioException catch (error) {
      current();
      if (const [401, 403, 404].contains(error.response?.statusCode)) onDenied();
      throw switch (error.response?.statusCode) {401 => _signedOut, 403 || 404 => _forbidden, _ => _unavailable};
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        if (!request.isCancelled) request.cancel();
        unawaited(_detachRoutineConfigurationBody(body));
      }
    }
  }
}

