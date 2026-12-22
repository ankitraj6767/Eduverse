part of 'school_directory.dart';

typedef _CampusCatalogueScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

const _campusPageSize = 30;
final _campusCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$');
final _campusLabel = RegExp(r"^[\p{L}\p{M}\p{N} .,'’()&_–—-]+$", unicode: true);
final _campusLabelMeaningful = RegExp(r'[\p{L}\p{N}]', unicode: true);

class CampusCatalogueRecord {
  const CampusCatalogueRecord._(
    this._scope,
    this._key,
    this.code,
    this.label,
    this.retired,
    this._revision,
  );
  final _CampusCatalogueScope _scope;
  final String _key;
  final String code;
  final String label;
  final bool retired;
  final int _revision;

  static CampusCatalogueRecord _parse(
    _CampusCatalogueScope scope,
    Map<String, Object?> raw,
  ) {
    if (raw.length != 5) throw _invalid;
    final code = _field(raw, 'code', 32);
    final label = _field(raw, 'label', 200);
    final revision = raw['revision'];
    final retired = switch (raw['state']) {
      'ACTIVE' => false,
      'RETIRED' => true,
      _ => throw _invalid,
    };
    if (revision is! int ||
        revision < (retired ? 1 : 0) ||
        revision > 9007199254740991 ||
        _campusCode.stringMatch(code) != code ||
        _campusLabel.stringMatch(label) != label ||
        !_campusLabelMeaningful.hasMatch(label) ||
        label.runes.length > 100 ||
        label.trim() != label) {
      throw _invalid;
    }
    return CampusCatalogueRecord._(
      scope,
      _id(raw),
      code,
      label,
      retired,
      revision,
    );
  }
}

class CampusCatalogueCursor {
  const CampusCatalogueCursor._(this._scope, this._last);
  final _CampusCatalogueScope _scope;
  final String _last;
}

class CampusCataloguePage {
  const CampusCataloguePage._(this.records, this.next);
  final List<CampusCatalogueRecord> records;
  final CampusCatalogueCursor? next;
}

extension CampusCatalogueDirectory on SchoolDirectory {
  _CampusCatalogueScope _campusCatalogueScope(SchoolMembership school) => (
    _campusCatalogueAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _campusRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/campuses';

  Future<void> _proveCampusCatalogue(
    SchoolMembership school,
    _CampusCatalogueScope scope,
    CancelToken cancel,
  ) async {
    bool current() =>
        !_session.protectedReadsSuspended &&
        !cancel.isCancelled &&
        school.canReadCampusCatalogue &&
        scope == _campusCatalogueScope(school);
    if (!current()) throw _forbidden;
    final read = await _read(
      '/api/v1/me/schools',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! List) throw _invalid;
        final seen = <String>{};
        var allowed = false;
        for (final item in raw) {
          if (item is! Map<String, Object?>) throw _invalid;
          final member = SchoolMembership.fromJson(item);
          if (!seen.add(member.id)) throw _invalid;
          if (member.id == school.id) allowed = member.canReadCampusCatalogue;
        }
        return allowed;
      },
    );
    if (!current() || !read) throw _forbidden;
    await _read(
      '${_campusRoot(school)}/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! Map<String, Object?> ||
            raw.length != 2 ||
            raw['canRead'] is! bool ||
            raw['canManage'] is! bool) {
          throw _invalid;
        }
        if (raw['canRead'] != true) throw _forbidden;
        return true;
      },
    );
    if (!current()) throw _forbidden;
  }

  Future<CampusCataloguePage> campusCatalogue(
    SchoolMembership school, {
    CampusCatalogueCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _campusCatalogueScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    await _proveCampusCatalogue(school, scope, cancel);
    final rows = await _read<List<CampusCatalogueRecord>>(
      _campusRoot(school),
      query: {'limit': _campusPageSize, 'after': ?after?._last},
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! List || raw.length > _campusPageSize) throw _invalid;
        final records = <CampusCatalogueRecord>[];
        final codes = <String>{};
        var last = after?._last;
        for (final item in raw) {
          if (item is! Map<String, Object?>) throw _invalid;
          final row = CampusCatalogueRecord._parse(scope, item);
          if ((last != null && row._key.compareTo(last) <= 0) ||
              !codes.add(row.code)) {
            throw _invalid;
          }
          last = row._key;
          records.add(row);
        }
        return List<CampusCatalogueRecord>.unmodifiable(records);
      },
    );
    await _proveCampusCatalogue(school, scope, cancel);
    return CampusCataloguePage._(
      rows,
      rows.length == _campusPageSize
          ? CampusCatalogueCursor._(scope, rows.last._key)
          : null,
    );
  }

  Future<CampusCatalogueRecord> exactCampusCatalogueRecord(
    SchoolMembership school,
    CampusCatalogueRecord selected, {
    required CancelToken cancel,
  }) async {
    final scope = selected._scope;
    await _proveCampusCatalogue(school, scope, cancel);
    final row = await _read(
      '${_campusRoot(school)}/${selected._key}',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (raw) {
        if (raw is! Map<String, Object?>) throw _invalid;
        return CampusCatalogueRecord._parse(scope, raw);
      },
    );
    if (row._key != selected._key ||
        row.code != selected.code ||
        row._revision < selected._revision ||
        (selected.retired && row._revision != selected._revision) ||
        (row._revision == selected._revision &&
            (row.retired != selected.retired || row.label != selected.label)) ||
        (!selected.retired &&
            row.retired &&
            row._revision == selected._revision + 1 &&
            row.label != selected.label)) {
      throw _invalid;
    }
    await _proveCampusCatalogue(school, scope, cancel);
    return row;
  }
}

extension CampusRetirementGrant on SchoolMembership {
  bool get canReviewCampusRetirement =>
      canReadCampusCatalogue &&
      permissions.contains('campuses.directory.manage');
}

extension CampusRetirementSelection on CampusCatalogueRecord {
  bool get canReviewRetirement => !retired && _revision < 9007199254740991;
}

final class ReviewedCampusRetirement {
  ReviewedCampusRetirement._(this._target);
  final CampusCatalogueRecord _target;
  bool _begun = false, _sent = false;

  String get code => _target.code;
  String get label => _target.label;
}

enum CampusRetirementOutcome { notSent, denied, unconfirmed, retired, observed }

final class _CampusRetirementAttempts {
  _CampusRetirementAttempts(this.generation);
  final int generation;
  final keys = <(String, String, int)>{};
}

final _campusRetirementAttempts = Expando<_CampusRetirementAttempts>();

extension CampusRetirementDirectory on SchoolDirectory {
  void _assertCampusRetirement(
    SchoolMembership school,
    _CampusCatalogueScope scope,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReviewCampusRetirement ||
        _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        scope != _campusCatalogueScope(school)) {
      throw _forbidden;
    }
  }

  Future<T> _campusRetirementGet<T>(
    String path,
    CancelToken request,
    T Function(_StaffCategoryWire) parse,
  ) => _read(
    path,
    cancel: request,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 4096,
    parse: (raw) {
      if (raw is! String) throw _invalid;
      final wire = _StaffCategoryWire(raw);
      final value = parse(wire);
      wire._end();
      return value;
    },
  );

  Future<void> _proveCampusRetirement(
    SchoolMembership school,
    _CampusCatalogueScope scope,
    CancelToken request,
  ) async {
    _assertCampusRetirement(school, scope, request);
    final rows = (await _readMemberships(
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((entry) => entry.id == school.id);
    if (rows.length != 1 || !rows.single.canReviewCampusRetirement) {
      throw _forbidden;
    }
    final capabilities = await _campusRetirementGet(
      '${_campusRoot(school)}/capabilities',
      request,
      (wire) => wire._object(
        2,
        (k) => switch (k) {
          'canRead' || 'canManage' => wire._boolean(),
          _ => throw _invalid,
        },
      ),
    );
    _assertCampusRetirement(school, scope, request);
    if (capabilities['canRead'] != true || capabilities['canManage'] != true) {
      throw _forbidden;
    }
  }

  Future<CampusCatalogueRecord> _readCampusRetirement(
    SchoolMembership school,
    CampusCatalogueRecord target,
    CancelToken request, {
    String? expectedLabel,
  }) async {
    await _proveCampusRetirement(school, target._scope, request);
    final row = await _campusRetirementGet(
      '${_campusRoot(school)}/${target._key}',
      request,
      (wire) => CampusCatalogueRecord._parse(
        target._scope,
        wire._object(
          5,
          (k) => switch (k) {
            'id' || 'code' || 'label' || 'state' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        ),
      ),
    );
    await _proveCampusRetirement(school, target._scope, request);
    if (row._key != target._key ||
        row.code != target.code ||
        row.label != (expectedLabel ?? target.label)) {
      throw _invalid;
    }
    return row;
  }

  bool _sameCampusRetirementBefore(
    CampusCatalogueRecord expected,
    CampusCatalogueRecord actual,
  ) => !actual.retired && actual._revision == expected._revision;

  bool _sameCampusRetirementAfter(
    CampusCatalogueRecord expected,
    CampusCatalogueRecord actual,
  ) => actual.retired && actual._revision == expected._revision + 1;

  Future<ReviewedCampusRetirement> reviewCampusRetirement(
    SchoolMembership school,
    CampusCatalogueRecord selected, {
    required CancelToken cancel,
  }) async {
    if (!selected.canReviewRetirement) throw _invalid;
    final current = await _withStaffFollowupTransport(
      cancel,
      (request) => _readCampusRetirement(school, selected, request),
    );
    _assertCampusRetirement(school, selected._scope, cancel);
    if (!_sameCampusRetirementBefore(selected, current)) throw _invalid;
    return ReviewedCampusRetirement._(current);
  }

  Future<CampusRetirementOutcome> retireReviewedCampus(
    SchoolMembership school,
    ReviewedCampusRetirement reviewed, {
    required CancelToken cancel,
  }) async {
    if (reviewed._begun) return CampusRetirementOutcome.notSent;
    reviewed._begun = true;
    final target = reviewed._target;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final current = await _readCampusRetirement(school, target, request);
        if (!_sameCampusRetirementBefore(target, current)) {
          return CampusRetirementOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _assertCampusRetirement(school, target._scope, cancel);
          _assertCampusRetirement(school, target._scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var attempts = _campusRetirementAttempts[this];
        if (attempts == null || attempts.generation != _session.generation) {
          attempts = _CampusRetirementAttempts(_session.generation);
          _campusRetirementAttempts[this] = attempts;
        }
        if (!attempts.keys.add((school.id, target._key, target._revision))) {
          return CampusRetirementOutcome.notSent;
        }
        reviewed._sent = true;
        final response = await _dio.put<ResponseBody>(
          '${_campusRoot(school)}/${target._key}/retirement',
          data: {'expectedRevision': target._revision},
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
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 4096,
          ensureCurrent: live,
          abort: request.cancel,
        );
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(
          2,
          (k) => switch (k) {
            'id' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(receipt) != target._key ||
            receipt['revision'] != target._revision + 1 ||
            !_sameCampusRetirementAfter(
              target,
              await _readCampusRetirement(school, target, request),
            )) {
          throw _invalid;
        }
        live();
        return CampusRetirementOutcome.retired;
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return CampusRetirementOutcome.denied;
      }
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        return CampusRetirementOutcome.denied;
      }
    } catch (_) {
      // Only the exact dispatch boundary can make the result uncertain.
    }
    return reviewed._sent
        ? CampusRetirementOutcome.unconfirmed
        : CampusRetirementOutcome.notSent;
  }

  Future<CampusRetirementOutcome> checkReviewedCampusRetirement(
    SchoolMembership school,
    ReviewedCampusRetirement reviewed, {
    required CancelToken cancel,
  }) async {
    if (!reviewed._sent) return CampusRetirementOutcome.notSent;
    final target = reviewed._target;
    try {
      final actual = await _withStaffFollowupTransport(
        cancel,
        (request) => _readCampusRetirement(school, target, request),
      );
      _assertCampusRetirement(school, target._scope, cancel);
      if (_sameCampusRetirementAfter(target, actual)) {
        return CampusRetirementOutcome.observed;
      }
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return CampusRetirementOutcome.denied;
      }
    } catch (_) {
      // An unchecked or absent row cannot prove retirement.
    }
    return CampusRetirementOutcome.unconfirmed;
  }
}

final class ReviewedCampusLabelChange {
  ReviewedCampusLabelChange._(this._target, this.proposedLabel);
  final CampusCatalogueRecord _target;
  bool _begun = false, _sent = false;

  String get currentLabel => _target.label;
  String get code => _target.code;
  final String proposedLabel;
}

enum CampusLabelChangeOutcome {
  notSent,
  denied,
  unconfirmed,
  verified,
  observed,
}

// Java requires at least one Letter or Decimal_Digit, not every Number.
final _campusLabelInputMeaningful = RegExp(r'[\p{L}\p{Nd}]', unicode: true);

extension CampusLabelChangeDirectory on SchoolDirectory {
  Future<ReviewedCampusLabelChange> reviewCampusLabelChange(
    SchoolMembership school,
    CampusCatalogueRecord selected,
    String label, {
    required CancelToken cancel,
  }) async {
    final proposed = label.trim();
    if (!selected.canReviewRetirement ||
        proposed == selected.label ||
        proposed.runes.length > 100 ||
        _campusLabel.stringMatch(proposed) != proposed ||
        !_campusLabelInputMeaningful.hasMatch(proposed)) {
      throw _invalid;
    }
    final current = await _withStaffFollowupTransport(
      cancel,
      (request) => _readCampusRetirement(school, selected, request),
    );
    _assertCampusRetirement(school, selected._scope, cancel);
    if (!_sameCampusRetirementBefore(selected, current)) throw _invalid;
    return ReviewedCampusLabelChange._(current, proposed);
  }

  Future<CampusLabelChangeOutcome> sendCampusLabelChange(
    SchoolMembership school,
    ReviewedCampusLabelChange reviewed, {
    required CancelToken cancel,
  }) async {
    if (reviewed._begun) return CampusLabelChangeOutcome.notSent;
    reviewed._begun = true;
    final target = reviewed._target;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final before = await _readCampusRetirement(school, target, request);
        if (!_sameCampusRetirementBefore(target, before)) {
          return CampusLabelChangeOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _assertCampusRetirement(school, target._scope, cancel);
          _assertCampusRetirement(school, target._scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var attempts = _campusRetirementAttempts[this];
        if (attempts == null || attempts.generation != _session.generation) {
          attempts = _CampusRetirementAttempts(_session.generation);
          _campusRetirementAttempts[this] = attempts;
        }
        // One attempted mutation per exact campus revision, including retirement.
        if (!attempts.keys.add((school.id, target._key, target._revision))) {
          return CampusLabelChangeOutcome.notSent;
        }
        reviewed._sent = true;
        final response = await _dio.put<ResponseBody>(
          '${_campusRoot(school)}/${target._key}/label',
          data: {
            'label': reviewed.proposedLabel,
            'expectedRevision': target._revision,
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
        final body = response.data;
        if (body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 4096,
          ensureCurrent: live,
          abort: request.cancel,
        );
        final wire = _StaffCategoryWire(raw);
        final receipt = wire._object(
          2,
          (key) => switch (key) {
            'id' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        final next = target._revision + 1;
        if (_id(receipt) != target._key || receipt['revision'] != next) {
          throw _invalid;
        }
        final after = await _readCampusRetirement(
          school,
          target,
          request,
          expectedLabel: reviewed.proposedLabel,
        );
        live();
        if (after.retired || after._revision != next) throw _invalid;
        return CampusLabelChangeOutcome.verified;
      });
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return CampusLabelChangeOutcome.denied;
      }
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        return CampusLabelChangeOutcome.denied;
      }
    } catch (_) {
      // The dispatch boundary distinguishes no send from unknown disposition.
    }
    return reviewed._sent
        ? CampusLabelChangeOutcome.unconfirmed
        : CampusLabelChangeOutcome.notSent;
  }

  Future<CampusLabelChangeOutcome> checkCampusLabelChange(
    SchoolMembership school,
    ReviewedCampusLabelChange reviewed, {
    required CancelToken cancel,
  }) async {
    if (!reviewed._sent) return CampusLabelChangeOutcome.notSent;
    final target = reviewed._target;
    try {
      final actual = await _withStaffFollowupTransport(
        cancel,
        (request) => _readCampusRetirement(
          school,
          target,
          request,
          expectedLabel: reviewed.proposedLabel,
        ),
      );
      _assertCampusRetirement(school, target._scope, cancel);
      if (!actual.retired && actual._revision == target._revision + 1) {
        return CampusLabelChangeOutcome.observed;
      }
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.forbidden ||
          error.kind == DirectoryFailureKind.signInRequired) {
        return CampusLabelChangeOutcome.denied;
      }
    } catch (_) {
      // This is a read-only check, never a replacement write.
    }
    return CampusLabelChangeOutcome.unconfirmed;
  }
}

extension AssignedCampusPermission on SchoolMembership {
  bool get canReadAssignedCampus =>
      permissions.contains('campus_access.assigned.read');
}

final _assignedCampusUuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

final class AssignedCampusReference {
  const AssignedCampusReference._(this._value);
  final String _value;

  static AssignedCampusReference? tryParse(String raw) =>
      raw.length == 36 &&
          _assignedCampusUuid.stringMatch(raw) == raw &&
          raw != '00000000-0000-0000-0000-000000000000'
      ? AssignedCampusReference._(raw)
      : null;
}

typedef AssignedCampusLabel = ({String code, String label});

extension ExactAssignedCampusDirectory on SchoolDirectory {
  Future<AssignedCampusLabel> exactAssignedCampus(
    SchoolMembership school,
    AssignedCampusReference reference, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _campusCatalogueScope(school);
    void ensureCurrent() {
      if (request.isCancelled) throw _unavailable;
      if (!school.canReadAssignedCampus ||
          scope != _campusCatalogueScope(school) ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended) {
        throw _forbidden;
      }
    }

    Future<void> proveMemberGrant() async {
      ensureCurrent();
      final schools = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      if (!schools.any(
        (row) => row.id == school.id && row.canReadAssignedCampus,
      )) {
        throw _forbidden;
      }
    }

    await proveMemberGrant();
    final campus = await _read<AssignedCampusLabel>(
      '/api/v1/schools/${school.id}/my-campus-access/${reference._value}',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 2048,
      parse: (wire) {
        if (wire is! String) throw _invalid;
        final decoder = _StaffCategoryWire(wire);
        final row = decoder._object(
          3,
          (key) => switch (key) {
            'id' || 'code' || 'label' => decoder._string(),
            _ => throw _invalid,
          },
        );
        decoder._end();
        if (_id(row) != reference._value) throw _forbidden;
        final code = _field(row, 'code', 32);
        final label = _field(row, 'label', 200);
        if (_campusCode.stringMatch(code) != code ||
            _campusLabel.stringMatch(label) != label ||
            !_campusLabelMeaningful.hasMatch(label) ||
            label.runes.length > 100 ||
            label.trim() != label) {
          throw _invalid;
        }
        return (code: code, label: label);
      },
    );
    await proveMemberGrant();
    return campus;
  });
}


extension CampusGrantReceiptPermission on SchoolMembership {
  bool get canReadCampusGrantReceipt =>
      permissions.contains('campus_access.grants.manage');
}

final class CampusGrantReceiptReference {
  const CampusGrantReceiptReference._(this._campus, this._grant);
  final String _campus;
  final String _grant;

  static CampusGrantReceiptReference? tryParse(String campus, String grant) {
    final first = AssignedCampusReference.tryParse(campus);
    final second = AssignedCampusReference.tryParse(grant);
    if (first == null || second == null) return null;
    return CampusGrantReceiptReference._(first._value, second._value);
  }
}

/// Stored revocation flag only; a non-revoked receipt is not an entitlement.
enum RecordedCampusGrantRevocation { revoked, notRecorded }

extension ExactCampusGrantReceiptDirectory on SchoolDirectory {
  Future<RecordedCampusGrantRevocation> exactCampusGrantReceipt(
    SchoolMembership school,
    CampusGrantReceiptReference reference, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final scope = _campusCatalogueScope(school);
    void ensureCurrent() {
      if (request.isCancelled) throw _unavailable;
      if (!school.canReadCampusGrantReceipt ||
          scope != _campusCatalogueScope(school) ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended) {
        throw _forbidden;
      }
    }

    Future<void> proveManager() async {
      ensureCurrent();
      final memberships = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      final exact = memberships.where((row) => row.id == school.id);
      if (exact.length != 1 || !exact.single.canReadCampusGrantReceipt) {
        throw _forbidden;
      }
    }

    await proveManager();
    // The exact native route checks both school opt-ins and the manager in
    // the same snapshot as the grant receipt. No discovery route is needed.
    final result = await _read<RecordedCampusGrantRevocation>(
      '/api/v1/schools/${school.id}/campuses/${reference._campus}'
      '/access-grants/${reference._grant}',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024,
      parse: (wire) {
        if (wire is! String) throw _invalid;
        final decoder = _StaffCategoryWire(wire);
        final row = decoder._object(
          2,
          (key) => switch (key) {
            'id' => decoder._string(),
            'revoked' => decoder._boolean(),
            _ => throw _invalid,
          },
        );
        decoder._end();
        if (_id(row) != reference._grant) throw _forbidden;
        return row['revoked'] == true
            ? RecordedCampusGrantRevocation.revoked
            : RecordedCampusGrantRevocation.notRecorded;
      },
    );
    await proveManager();
    return result;
  });
}
