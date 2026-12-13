part of 'school_directory.dart';

enum SubjectGroupOrderOutcome { notSent, denied, uncertain, saved, observed }

class ReviewedSubjectGroupOrder {
  ReviewedSubjectGroupOrder._(this._base, this._desired);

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

typedef _GroupOrderFence = (String school, String year, String code, int rev);

final class _GroupOrderAttempts {
  _GroupOrderAttempts(this.generation, this.epoch);
  final int generation;
  final int epoch;
  final keys = <_GroupOrderFence>{};
}

final _subjectGroupOrderAttempts = Expando<_GroupOrderAttempts>();

extension SubjectGroupOrderDirectory on SchoolDirectory {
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
    return ReviewedSubjectGroupOrder._(base, List.unmodifiable(desired));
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
        var attempts = _subjectGroupOrderAttempts[this];
        if (attempts == null ||
            attempts.generation != _session.generation ||
            attempts.epoch != _session.protectedReadEpoch) {
          attempts = _GroupOrderAttempts(
            _session.generation,
            _session.protectedReadEpoch,
          );
          _subjectGroupOrderAttempts[this] = attempts;
        }
        if (!attempts.keys.add((
          school.id,
          year._year.id,
          prior.code,
          prior._revision,
        ))) {
          return SubjectGroupOrderOutcome.notSent;
        }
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
      return _groupOrderMatches(review, current)
          ? SubjectGroupOrderOutcome.observed
          : SubjectGroupOrderOutcome.uncertain;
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
