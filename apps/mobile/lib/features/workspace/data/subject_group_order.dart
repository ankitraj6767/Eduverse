part of 'school_directory.dart';

enum SubjectGroupOrderOutcome { notSent, denied, uncertain, saved, observed }

class ReviewedSubjectGroupOrder {
  ReviewedSubjectGroupOrder._(this._base, this._desired, this._epoch);

  final Object? _epoch;
  Object? _owner;

  final SubjectGroupDetail _base;
  final List<GroupCatalogSubject> _desired;
  bool _started = false;
  bool _sent = false;
  bool get mayHaveSent => _sent;
}

bool _sameGroupOrder(List<GroupCatalogSubject> a, List<GroupCatalogSubject> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i]._id != b[i]._id ||
        a[i].code != b[i].code ||
        a[i].label != b[i].label) {
      return false;
    }
  }
  return true;
}

Map<String, Object?> _subjectGroupOrderWire(
  String raw, {
  required bool detail,
}) {
  final wire = _StaffCategoryWire(raw);
  final result = wire._object(
    detail ? 5 : 4,
    (field) => switch (field) {
      'code' || 'label' || 'state' => wire._string(),
      'revision' => wire._revision(),
      'subjects' when detail => _subjectGroupOrderMembers(wire),
      _ => throw _invalid,
    },
  );
  wire._end();
  return result;
}

List<Object?> _subjectGroupOrderMembers(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final rows = <Object?>[];
  do {
    if (rows.length == 16) throw _invalid;
    rows.add(
      wire._object(
        3,
        (field) => switch (field) {
          'id' || 'code' || 'label' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
  } while (wire._take(0x2c));
  wire._require(0x5d);
  return rows;
}

// Opaque same-account group fence shared by reorder and retirement. An
// uncertain exchange cannot authorize a competing action at a later revision.
final class _GroupActionFence {
  _GroupActionFence(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(SubjectGroupHeader header) =>
      Object.hash(salt, header._year._year._schoolId, header._year._year.id, header.code);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object? prior) {
    if (prior == null || !identical(epochs[key], prior) || pending.containsKey(key)) {
      return null;
    }
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object? owner) {
    if (owner != null && identical(pending[key], owner)) pending.remove(key);
  }
}
final _subjectGroupActionFences = Expando<_GroupActionFence>();

extension SubjectGroupOrderDirectory on SchoolDirectory {
  _GroupActionFence _groupActions() {
    var fence = _subjectGroupActionFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _GroupActionFence(_session.generation);
      _subjectGroupActionFences[this] = fence;
    }
    return fence;
  }
  void _assertGroupOrderScope(
    SchoolMembership school,
    SubjectGroupYear year,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canConfigureSubjectGroupOrder ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        year._year._discoveryScope != _academicDiscoveryScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveGroupOrderScope(
    SchoolMembership school,
    SubjectGroupYear year,
    CancelToken cancel,
  ) async {
    _assertGroupOrderScope(school, year, cancel);
    final rows = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((row) => row.id == school.id);
    _assertGroupOrderScope(school, year, cancel);
    if (rows.length != 1 || !rows.single.canConfigureSubjectGroupOrder) {
      throw _forbidden;
    }
  }

  Future<SubjectGroupDetail> _readExactGroupOrder(
    SchoolMembership school,
    SubjectGroupHeader selected,
    CancelToken cancel,
  ) async {
    final year = selected._year;
    await _proveGroupOrderScope(school, year, cancel);
    final detail = await _read(
      '${_subjectGroupsPath(school, year)}/${selected.code}',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 16384,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final fields = _subjectGroupOrderWire(raw, detail: true);
        return _parseSubjectGroupDetail(year, selected, fields);
      },
    );
    await _proveGroupOrderScope(school, year, cancel);
    return detail;
  }

  bool _sameGroupOrderBasis(
    SubjectGroupDetail base,
    SubjectGroupDetail current,
  ) =>
      identical(base.header._year, current.header._year) &&
      base.header.code == current.header.code &&
      base.header.label == current.header.label &&
      !base.header.retired &&
      !current.header.retired &&
      base.header._revision == current.header._revision &&
      _sameGroupOrder(base.subjects, current.subjects);

  Future<SubjectGroupDetail> openSubjectGroupOrder(
    SchoolMembership school,
    SubjectGroupDetail selected, {
    required CancelToken cancel,
  }) async {
    if (selected.header.retired ||
        selected.subjects.length < 2 ||
        selected.header._revision >= 9007199254740991) {
      throw _invalid;
    }
    final current = await _withStaffFollowupTransport(
      cancel,
      (request) => _readExactGroupOrder(school, selected.header, request),
    );
    if (!_sameGroupOrderBasis(selected, current)) throw _invalid;
    return current;
  }

  ReviewedSubjectGroupOrder reviewSubjectGroupOrder(
    SubjectGroupDetail base,
    List<GroupCatalogSubject> desired,
  ) {
    if (base.header.retired ||
        base.header._revision >= 9007199254740991 ||
        base.subjects.length < 2 ||
        desired.length != base.subjects.length ||
        desired.toSet().length != desired.length ||
        !desired.every(base.subjects.contains) ||
        _sameGroupOrder(base.subjects, desired)) {
      throw _invalid;
    }
    final fence = _groupActions();
    return ReviewedSubjectGroupOrder._(base, List.unmodifiable(desired), fence.epoch(fence.key(base.header)));
  }

  bool _groupOrderMatches(
    ReviewedSubjectGroupOrder review,
    SubjectGroupDetail detail,
  ) {
    final prior = review._base.header;
    return detail.header.code == prior.code &&
        detail.header.label == prior.label &&
        !detail.header.retired &&
        detail.header._revision == prior._revision + 1 &&
        _sameGroupOrder(detail.subjects, review._desired);
  }

  Future<SubjectGroupOrderOutcome> saveReviewedSubjectGroupOrder(
    SchoolMembership school,
    ReviewedSubjectGroupOrder review, {
    required CancelToken cancel,
  }) async {
    if (review._started) {
      return review._sent
          ? SubjectGroupOrderOutcome.uncertain
          : SubjectGroupOrderOutcome.notSent;
    }
    review._started = true;
    final base = review._base;
    final prior = base.header;
    final year = prior._year;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (!_sameGroupOrderBasis(
          base,
          await _readExactGroupOrder(school, prior, request),
        )) {
          return SubjectGroupOrderOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _assertGroupOrderScope(school, year, cancel);
          _assertGroupOrderScope(school, year, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        final fence = _groupActions(), key = fence.key(prior);
        final owner = fence.claim(key, review._epoch);
        if (owner == null) return SubjectGroupOrderOutcome.notSent;
        review._owner = owner;
        review._sent = true;
        final reply = await _dio.put<ResponseBody>(
          '${_subjectGroupsPath(school, year)}/${prior.code}',
          data: {
            'expectedRevision': prior._revision,
            'label': prior.label,
            'subjectIds': [for (final member in review._desired) member._id],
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
          maxBytes: 2048,
          ensureCurrent: live,
          abort: request.cancel,
        );
        final receipt = SubjectGroupHeader._parse(
          year,
          _subjectGroupOrderWire(raw, detail: false),
          detail: false,
        );
        if (receipt.code != prior.code ||
            receipt.label != prior.label ||
            receipt._revision != prior._revision + 1 ||
            receipt.retired ||
            !_groupOrderMatches(
              review,
              await _readExactGroupOrder(school, prior, request),
            )) {
          throw _invalid;
        }
        live();
        fence.finish(key, owner);
        return SubjectGroupOrderOutcome.saved;
      });
    } on DirectoryFailure catch (issue) {
      if (issue.kind == DirectoryFailureKind.forbidden ||
          issue.kind == DirectoryFailureKind.signInRequired) {
        return SubjectGroupOrderOutcome.denied;
      }
    } on DioException catch (issue) {
      final status = issue.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        return SubjectGroupOrderOutcome.denied;
      }
    } catch (_) {
      // A missing or contradictory receipt cannot justify another write.
    }
    return review._sent
        ? SubjectGroupOrderOutcome.uncertain
        : SubjectGroupOrderOutcome.notSent;
  }

  Future<SubjectGroupOrderOutcome> checkReviewedSubjectGroupOrder(
    SchoolMembership school,
    ReviewedSubjectGroupOrder review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return SubjectGroupOrderOutcome.notSent;
    final prior = review._base.header;
    try {
      final current = await _withStaffFollowupTransport(
        cancel,
        (request) => _readExactGroupOrder(school, prior, request),
      );
      _assertGroupOrderScope(school, prior._year, cancel);
      if (_groupOrderMatches(review, current)) {
        final fence = _groupActions();
        fence.finish(fence.key(prior), review._owner);
        return SubjectGroupOrderOutcome.observed;
      }
      return SubjectGroupOrderOutcome.uncertain;
    } on DirectoryFailure catch (issue) {
      if (issue.kind == DirectoryFailureKind.forbidden ||
          issue.kind == DirectoryFailureKind.signInRequired) {
        return SubjectGroupOrderOutcome.denied;
      }
    } catch (_) {
      // Stay neutral when current state cannot be verified.
    }
    return SubjectGroupOrderOutcome.uncertain;
  }
}

enum SubjectGroupRetirementOutcome { notSent, uncertain, recorded, observed }

final class ReviewedSubjectGroupRetirement {
  ReviewedSubjectGroupRetirement._(this._base, this._epoch);
  SubjectGroupDetail? _base;
  final Object _epoch;
  Object? _owner;
  bool _used = false;
  void forget() { _base = null; }
}

extension SubjectGroupRetirementDirectory on SchoolDirectory {
  bool canReviewSubjectGroupRetirement(SchoolMembership school, SubjectGroupDetail base) {
    if (!school.canConfigureSubjectGroupOrder || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || base.header.retired ||
        base.header._year._year._discoveryScope != _academicDiscoveryScope(school) ||
        base.header._revision >= 9007199254740991) {
      return false;
    }
    final fence = _groupActions();
    return !fence.pending.containsKey(fence.key(base.header));
  }

  Future<ReviewedSubjectGroupRetirement> reviewSubjectGroupRetirement(
    SchoolMembership school, SubjectGroupDetail base, {required CancelToken cancel}
  ) async {
    if (!canReviewSubjectGroupRetirement(school, base)) throw _forbidden;
    final fence = _groupActions(), key = fence.key(base.header), epoch = fence.epoch(key);
    if (epoch == null) throw _forbidden;
    final current = await _withStaffFollowupTransport(cancel,
        (request) => _readExactGroupOrder(school, base.header, request));
    if (!_sameGroupOrderBasis(base, current) || !identical(fence.epoch(key), epoch) ||
        fence.pending.containsKey(key)) {
      throw _forbidden;
    }
    return ReviewedSubjectGroupRetirement._(current, epoch);
  }

  bool _retirementMatches(SubjectGroupDetail base, SubjectGroupDetail detail) =>
      identical(base.header._year, detail.header._year) &&
      detail.header.code == base.header.code && detail.header.label == base.header.label &&
      detail.header.retired && detail.header._revision == base.header._revision + 1 &&
      _sameGroupOrder(detail.subjects, base.subjects);

  Future<SubjectGroupRetirementOutcome> retireReviewedSubjectGroup(
    SchoolMembership school, ReviewedSubjectGroupRetirement review, {required CancelToken cancel}
  ) async {
    final base = review._base;
    if (base == null || review._used) return SubjectGroupRetirementOutcome.notSent;
    var sent = false;
    try {
      if (!canReviewSubjectGroupRetirement(school, base)) return SubjectGroupRetirementOutcome.notSent;
      final prior = base.header, year = prior._year, fence = _groupActions(), key = fence.key(base.header);
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (!_sameGroupOrderBasis(base, await _readExactGroupOrder(school, prior, request))) {
          return SubjectGroupRetirementOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _assertGroupOrderScope(school, year, request);
          _assertGroupOrderScope(school, year, cancel);
          if (!_session.isCurrent(lease) || !identical(review._base, base)) throw _signedOut;
        }
        live();
        if (review._used) return SubjectGroupRetirementOutcome.notSent;
        final owner = fence.claim(key, review._epoch);
        if (owner == null) return SubjectGroupRetirementOutcome.notSent;
        review._owner = owner;
        review._used = true;
        sent = true;
        final response = await _dio.post<ResponseBody>(
          '${_subjectGroupsPath(school, year)}/${prior.code}/retire',
          data: {'expectedRevision': prior._revision},
          cancelToken: request, options: Options(followRedirects: false,
            responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}),
        );
        live();
        final body = response.data;
        if (response.statusCode != 200 || body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 2048, ensureCurrent: live, abort: request.cancel);
        final length = response.headers.value('content-length');
        if (length != null && response.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        final receipt = SubjectGroupHeader._parse(year, _subjectGroupOrderWire(raw, detail: false), detail: false);
        if (receipt.code != prior.code || receipt.label != prior.label ||
            receipt._revision != prior._revision + 1 || !receipt.retired ||
            !_retirementMatches(base, await _readExactGroupOrder(school, prior, request))) {
          throw _invalid;
        }
        live();
        fence.finish(key, owner);
        return SubjectGroupRetirementOutcome.recorded;
      });
    } catch (_) {
      return sent ? SubjectGroupRetirementOutcome.uncertain : SubjectGroupRetirementOutcome.notSent;
    }
  }

  Future<SubjectGroupRetirementOutcome> checkSubjectGroupRetirement(
    SchoolMembership school, ReviewedSubjectGroupRetirement review, {required CancelToken cancel}
  ) async {
    final base = review._base, owner = review._owner;
    if (base == null || owner == null) return SubjectGroupRetirementOutcome.uncertain;
    try {
      final current = await _withStaffFollowupTransport(cancel,
          (request) => _readExactGroupOrder(school, base.header, request));
      _assertGroupOrderScope(school, base.header._year, cancel);
      if (!identical(review._base, base) || !_retirementMatches(base, current)) {
        return SubjectGroupRetirementOutcome.uncertain;
      }
      final fence = _groupActions();
      fence.finish(fence.key(base.header), owner);
      return SubjectGroupRetirementOutcome.observed;
    } catch (_) {
      return SubjectGroupRetirementOutcome.uncertain;
    }
  }
}
