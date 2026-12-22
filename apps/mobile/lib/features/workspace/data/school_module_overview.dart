part of 'school_directory.dart';

extension SchoolModuleOverviewGrant on SchoolMembership {
  bool get canReadSchoolModuleOverview =>
      permissions.contains('schools.modules.manage');
}

typedef SchoolModuleSetting = ({String key, bool enabled, int revision});

final _overviewModuleKey = RegExp(r'^[a-z][a-z0-9_-]{0,39}$');

List<SchoolModuleSetting> _readSchoolModuleSettings(String raw) {
  final wire = _StaffCategoryWire(raw);
  final settings = <SchoolModuleSetting>[];
  final keys = <String>{};
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (settings.length == 100) throw _invalid;
      final fields = wire._object(
        3,
        (name) => switch (name) {
          'key' => wire._string(),
          'enabled' => wire._boolean(),
          'revision' => wire._revision(),
          _ => throw _invalid,
        },
      );
      final key = fields['key']! as String;
      if (_overviewModuleKey.stringMatch(key) != key || !keys.add(key)) {
        throw _invalid;
      }
      settings.add((
        key: key,
        enabled: fields['enabled']! as bool,
        revision: fields['revision']! as int,
      ));
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  return List.unmodifiable(settings);
}

extension SchoolModuleOverviewDirectory on SchoolDirectory {
  Future<List<SchoolModuleSetting>> readSchoolModuleOverview(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final account = _session.generation;
    final foreground = _session.protectedReadEpoch;
    void ensureCurrent() {
      if (cancel.isCancelled) throw _unavailable;
      if (!school.canReadSchoolModuleOverview ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _session.generation != account ||
          _session.protectedReadEpoch != foreground) {
        throw _forbidden;
      }
    }

    Future<void> reprove() async {
      ensureCurrent();
      final memberships = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      final target = memberships.where((member) => member.id == school.id);
      if (target.length != 1 || !target.single.canReadSchoolModuleOverview) {
        throw _forbidden;
      }
    }

    await reprove();
    final settings = await _read(
      '/api/v1/schools/${school.id}/modules',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 16 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readSchoolModuleSettings(raw);
      },
    );
    await reprove();
    return settings;
  }
}

const _maxReviewModuleBeforeRevision = 9007199254740990;

enum ReviewedModuleChangeOutcome { notSent, uncertain, recorded, observed }

typedef _ModuleChangeScope = (SchoolMembership, int, int);

final class ReviewedSchoolModuleChange {
  ReviewedSchoolModuleChange._(this._scope, this.setting, this._operation, this._epoch);
  final _ModuleChangeScope _scope;
  final SchoolModuleSetting setting;
  String? _operation;
  final Object _epoch;
  Object? _owner;
  bool _used = false;
  bool get desired => !setting.enabled;
  void forget() { _operation = null; }
}

final class _ModuleChangeFence {
  _ModuleChangeFence(this.generation);
  final int generation;
  final _salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final _epochs = <int, Object>{};
  final _pending = <int, Object>{};
  int key(SchoolMembership school, String module) => Object.hash(_salt, school.id, module);
  Object? epoch(int key) {
    if (_epochs.containsKey(key)) return _epochs[key];
    if (_epochs.length >= 2048) return null;
    return _epochs[key] = Object();
  }
  Object? claim(int key, Object prior) {
    if (!identical(_epochs[key], prior) || _pending.containsKey(key)) return null;
    final owner = Object();
    _pending[key] = owner;
    _epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(_pending[key], owner)) _pending.remove(key);
  }
}
final _moduleChangeFences = Expando<_ModuleChangeFence>();

extension ReviewedSchoolModuleChangeDirectory on SchoolDirectory {
  _ModuleChangeScope _moduleChangeScope(SchoolMembership school) =>
      (school, _session.generation, _session.protectedReadEpoch);
  _ModuleChangeFence _moduleChangeFence() {
    var result = _moduleChangeFences[this];
    if (result == null || result.generation != _session.generation) {
      result = _ModuleChangeFence(_session.generation);
      _moduleChangeFences[this] = result;
    }
    return result;
  }
  void _requireReviewedModuleScope(SchoolMembership school, _ModuleChangeScope scope, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReadSchoolModuleOverview ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended ||
        scope != _moduleChangeScope(school)) {
      throw _forbidden;
    }
  }
  Future<void> _proveReviewedModuleScope(SchoolMembership school, _ModuleChangeScope scope, CancelToken cancel) async {
    _requireReviewedModuleScope(school, scope, cancel);
    final rows = await _readMemberships(cancel: cancel, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    _requireReviewedModuleScope(school, scope, cancel);
    final match = rows.where((member) => member.id == school.id);
    if (match.length != 1 || !match.single.canReadSchoolModuleOverview) throw _forbidden;
  }
  bool canReviewModuleChange(SchoolMembership school, SchoolModuleSetting setting) {
    if (!school.canReadSchoolModuleOverview || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || setting.revision < 0 ||
        setting.revision > _maxReviewModuleBeforeRevision ||
        _overviewModuleKey.stringMatch(setting.key) != setting.key) {
      return false;
    }
    final fence = _moduleChangeFence(), key = fence.key(school, setting.key);
    return !fence._pending.containsKey(key);
  }
  String _reviewedModulePath(SchoolMembership school, String key) =>
      '/api/v1/schools/${school.id}/modules/$key/reviewed-change';
  String _strictModuleOperation(Object? value) {
    if (value is! String || value.length != 36 || _uuid.stringMatch(value) != value ||
        value == '00000000-0000-0000-0000-000000000000') {
      throw _invalid;
    }
    return value;
  }
  Future<String> _readModuleChangeReview(SchoolMembership school, _ModuleChangeScope scope,
      SchoolModuleSetting setting, CancelToken cancel) async {
    await _proveReviewedModuleScope(school, scope, cancel);
    final id = await _read<String>(_reviewedModulePath(school, setting.key),
      cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw), row = wire._object(5, (key) => switch (key) {
          'module' || 'operationId' => wire._string(),
          'beforeEnabled' || 'targetEnabled' => wire._boolean(),
          'beforeRevision' => wire._revision(),
          _ => throw _invalid,
        });
        wire._end();
        if (row['module'] != setting.key || row['beforeEnabled'] != setting.enabled ||
            row['beforeRevision'] != setting.revision || row['targetEnabled'] != !setting.enabled) {
          throw _invalid;
        }
        return _strictModuleOperation(row['operationId']);
      });
    await _proveReviewedModuleScope(school, scope, cancel);
    return id;
  }
  void _exactModuleReceipt(String raw, SchoolModuleSetting setting, String operation) {
    final wire = _StaffCategoryWire(raw), row = wire._object(6, (key) => switch (key) {
      'module' || 'operationId' => wire._string(),
      'beforeEnabled' || 'recordedEnabled' => wire._boolean(),
      'beforeRevision' || 'recordedRevision' => wire._revision(),
      _ => throw _invalid,
    });
    wire._end();
    if (row['module'] != setting.key || _strictModuleOperation(row['operationId']) != operation ||
        row['beforeEnabled'] != setting.enabled || row['beforeRevision'] != setting.revision ||
        row['recordedEnabled'] != !setting.enabled || row['recordedRevision'] != setting.revision + 1) {
      throw _invalid;
    }
  }
  Future<void> _readModuleChangeReceipt(SchoolMembership school, ReviewedSchoolModuleChange review,
      String operation, CancelToken cancel) async {
    await _proveReviewedModuleScope(school, review._scope, cancel);
    final setting = review.setting;
    final path = '${_reviewedModulePath(school, setting.key)}/receipt/$operation/'
        '${setting.revision}/${setting.enabled}/${review.desired}';
    await _read<bool>(path, cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024, onNotFound: () => throw _unavailable, parse: (raw) {
        if (raw is! String) throw _invalid;
        _exactModuleReceipt(raw, setting, operation);
        return true;
      });
    await _proveReviewedModuleScope(school, review._scope, cancel);
  }
  Future<ReviewedSchoolModuleChange> reviewModuleChange(SchoolMembership school, SchoolModuleSetting setting,
      {required CancelToken cancel}) async {
    if (!canReviewModuleChange(school, setting)) throw _forbidden;
    final scope = _moduleChangeScope(school), fence = _moduleChangeFence(), key = fence.key(school, setting.key);
    final epoch = fence.epoch(key);
    if (epoch == null) throw _forbidden;
    final operation = await _readModuleChangeReview(school, scope, setting, cancel);
    if (!identical(fence.epoch(key), epoch) || fence._pending.containsKey(key)) throw _forbidden;
    return ReviewedSchoolModuleChange._(scope, setting, operation, epoch);
  }
  Future<ReviewedModuleChangeOutcome> confirmModuleChange(SchoolMembership school, ReviewedSchoolModuleChange review,
      {required CancelToken cancel}) async {
    final operation = review._operation, setting = review.setting;
    if (operation == null || review._used) return ReviewedModuleChangeOutcome.notSent;
    var sent = false;
    try {
      if (!canReviewModuleChange(school, setting)) return ReviewedModuleChangeOutcome.notSent;
      final fence = _moduleChangeFence(), key = fence.key(school, setting.key);
      if (await _readModuleChangeReview(school, review._scope, setting, cancel) != operation) {
        return ReviewedModuleChangeOutcome.notSent;
      }
      return await _withStaffFollowupTransport(cancel, (request) async {
        final lease = await _session.access();
        void current() {
          _requireReviewedModuleScope(school, review._scope, request);
          if (cancel.isCancelled || !_session.isCurrent(lease) || review._operation != operation) throw _signedOut;
        }
        current();
        if (review._used) return ReviewedModuleChangeOutcome.notSent;
        final owner = fence.claim(key, review._epoch);
        if (owner == null) return ReviewedModuleChangeOutcome.notSent;
        review._owner = owner;
        review._used = true;
        sent = true;
        final reply = await _dio.post<ResponseBody>(_reviewedModulePath(school, setting.key),
          data: {'operationId': operation, 'beforeEnabled': setting.enabled,
            'beforeRevision': setting.revision, 'enabled': review.desired},
          cancelToken: request, options: Options(followRedirects: false,
            responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (code) => code == 201 || code == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        current();
        final body = reply.data;
        if ((reply.statusCode != 201 && reply.statusCode != 200) || body == null ||
            !_staffFollowupPrivateReceipt(reply.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 1024, ensureCurrent: current, abort: request.cancel);
        final length = reply.headers.value('content-length');
        if (length != null && reply.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        _exactModuleReceipt(raw, setting, operation);
        await _readModuleChangeReceipt(school, review, operation, request);
        current();
        fence.finish(key, owner);
        return reply.statusCode == 201 ? ReviewedModuleChangeOutcome.recorded : ReviewedModuleChangeOutcome.observed;
      });
    } catch (_) {
      return sent ? ReviewedModuleChangeOutcome.uncertain : ReviewedModuleChangeOutcome.notSent;
    }
  }
  Future<ReviewedModuleChangeOutcome> checkModuleChange(SchoolMembership school, ReviewedSchoolModuleChange review,
      {required CancelToken cancel}) async {
    final operation = review._operation, owner = review._owner;
    if (operation == null || owner == null) return ReviewedModuleChangeOutcome.uncertain;
    try {
      await _readModuleChangeReceipt(school, review, operation, cancel);
      if (review._operation != operation) return ReviewedModuleChangeOutcome.uncertain;
      final fence = _moduleChangeFence();
      fence.finish(fence.key(school, review.setting.key), owner);
      return ReviewedModuleChangeOutcome.observed;
    } catch (_) {
      return ReviewedModuleChangeOutcome.uncertain;
    }
  }
}
