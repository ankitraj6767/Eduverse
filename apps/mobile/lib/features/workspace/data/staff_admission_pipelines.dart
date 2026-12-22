part of 'school_directory.dart';

typedef _PipelineScope = (Object, SchoolMembership, int, int);

// For each of up to 100 list rows, 100 label code units, the UUID (36),
// validated offset timestamp (48) and property names (16) occupy at most
// six bytes per unit if entirely escaped, plus under 64 syntax bytes.
// Detail: 24 stage objects plus 96 bounded directed edges are smaller.
const _pipelineWireLimit = 192 * 1024;

final class StaffAdmissionPipelineLink {
  const StaffAdmissionPipelineLink._(
    this._scope,
    this._id,
    this._label,
    this._createdAt,
  );
  final _PipelineScope _scope;
  final String _id;
  final String _label;
  final DateTime _createdAt;
}

final class StaffAdmissionPipelineSummary {
  const StaffAdmissionPipelineSummary._(this.link, this.label);
  final StaffAdmissionPipelineLink link;
  final String label;
}

final class StaffAdmissionStage {
  const StaffAdmissionStage._(this._key, this.label, this.entry, this.outcome);
  final String _key;
  final String label;
  final bool entry;
  final AdmissionOutcome outcome;
}

final class StaffAdmissionPipeline {
  const StaffAdmissionPipeline._(this.label, this.stages, this.transitions);
  final String label;
  final List<StaffAdmissionStage> stages;
  final List<(StaffAdmissionStage, StaffAdmissionStage)> transitions;

  List<StaffAdmissionStage> configuredNextStages(StaffAdmissionStage stage) =>
      configuredAdmissionDestinations(stages, transitions, stage);

  String stageLabel(StaffAdmissionStage stage) =>
      stages.where((item) => item.label == stage.label).length > 1
      ? '${stage.label} (${stage._key})'
      : stage.label;
}

extension StaffAdmissionPipelinesDirectory on SchoolDirectory {
  _PipelineScope _pipelineScope(SchoolMembership school) => (
    _staffAdmissionPipelineAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<List<StaffAdmissionPipelineSummary>> staffAdmissionPipelines(
    SchoolMembership school, {
    required CancelToken cancel,
  }) {
    final scope = _pipelineScope(school);
    return _readPipelines(school, scope, cancel, null, (wire) {
      final rows = wire.rows(scope);
      return List.unmodifiable(rows);
    });
  }

  Future<StaffAdmissionPipeline> staffAdmissionPipeline(
    SchoolMembership school,
    StaffAdmissionPipelineLink link, {
    required CancelToken cancel,
  }) async {
    final scope = _pipelineScope(school);
    if (link._scope != scope) throw _forbidden;
    return _readPipelines(
      school,
      scope,
      cancel,
      link._id,
      (wire) => wire.detail(link),
    );
  }

  Future<T> _readPipelines<T>(
    SchoolMembership school,
    _PipelineScope scope,
    CancelToken cancel,
    String? id,
    T Function(_PipelineWire) parse,
  ) async {
    bool current() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _pipelineScope(school);
    if (!school.canReadStaffAdmissionPipelines) throw _forbidden;
    if (!current()) throw _signedOut;
    final members = await memberships(cancel: cancel, retryUnauthorized: false);
    if (!current()) throw _signedOut;
    if (!members.any(
      (m) => m.id == school.id && m.canReadStaffAdmissionPipelines,
    )) {
      throw _forbidden;
    }
    final AccessLease lease;
    try {
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw _signedOut;
    } catch (_) {
      throw _unavailable;
    }
    bool live() => current() && _session.isCurrent(lease);
    if (!live()) throw _signedOut;

    final transport = CancelToken();
    CancelToken? forward = transport;
    cancel.whenCancel.then<void>((_) => forward?.cancel());
    try {
      final path = '/api/v1/schools/${school.id}/admission-pipelines';
      final response = await _dio.get<ResponseBody>(
        id == null ? path : '$path/$id',
        cancelToken: transport,
        options: Options(
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (code) => code == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!live()) {
        transport.cancel();
        throw _signedOut;
      }
      final body = response.data;
      if (body == null) throw _invalid;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!live()) {
          transport.cancel();
          throw _signedOut;
        }
        if (chunk.length > _pipelineWireLimit - bytes.length) {
          transport.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!live()) throw _signedOut;
      return parse(_PipelineWire(utf8.decode(bytes, allowMalformed: false)));
    } on DioException catch (error) {
      if (!live()) throw _signedOut;
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      forward = null;
    }
  }
}


typedef StaffAdmissionFormPublication = ({
  String title,
  String key,
  bool enabled,
  int questionCount,
});

extension StaffAdmissionFormPublicationDirectory on SchoolDirectory {
  Future<List<StaffAdmissionFormPublication>> staffAdmissionFormPublication(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final scope = (
      _session.generation,
      _session.protectedReadEpoch,
    );
    const grant = 'admissions.configure';
    void requireCurrent() {
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          cancel.isCancelled ||
          scope != (_session.generation, _session.protectedReadEpoch)) {
        throw _signedOut;
      }
    }

    Future<void> requireGrant() async {
      requireCurrent();
      final current = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      requireCurrent();
      if (!current.any(
        (row) => row.id == school.id && row.permissions.contains(grant),
      )) {
        throw _forbidden;
      }
    }

    if (!school.permissions.contains(grant)) throw _forbidden;
    await requireGrant();

    final rows = await _read<List<StaffAdmissionFormPublication>>(
      '/api/v1/schools/${school.id}/admission-forms',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      // Native limit: 100 forms with eight 10-choice questions. Covers
      // maximum UTF-16 fields even if every code unit is JSON escaped.
      rawJsonByteLimit: 4 * 1024 * 1024,
      parse: (wire) {
        requireCurrent();
        if (wire is! String) throw _invalid;
        return _PipelineWire(wire).formPublication();
      },
    );
    await requireGrant();
    return rows;
  }
}

// A bounded closed grammar, rejecting unknown and duplicate decoded keys.
final class _PipelineWire {
  _PipelineWire(this._wire);
  final String _wire;
  int _at = 0;

  List<StaffAdmissionPipelineSummary> rows(_PipelineScope scope) {
    final seen = <String>{};
    final rows = _array(100, () {
      final summary = _object({
        'id': _string,
        'label': _string,
        'createdAt': _string,
      });
      final id = _id(summary);
      if (!seen.add(id)) throw _invalid;
      final label = _field(summary, 'label', 100);
      return StaffAdmissionPipelineSummary._(
        StaffAdmissionPipelineLink._(
          scope,
          id,
          label,
          _directoryInstant(summary, 'createdAt'),
        ),
        label,
      );
    });
    _end();
    return rows;
  }


  List<StaffAdmissionFormPublication> formPublication() {
    final seenIds = <String>{};
    final seenKeys = <String>{};
    final formKey = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
    final questionKey = RegExp(r'^[a-z][a-z0-9-]{0,23}$');
    final rows = _array(100, () {
      final seenQuestions = <String>{};
      final row = _object({
        'id': _string,
        'pipelineId': _string,
        'formKey': _string,
        'title': _string,
        'guidance': () {
          if (_string().length > 600) throw _invalid;
          return null;
        },
        'questions': () => _array(8, () {
          final question = _object({
            'key': _string,
            'label': _string,
            'required': _bool,
            'options': () => _array(10, () {
              final option = _string();
              if (option.trim().isEmpty || option.length > 60) throw _invalid;
              return null;
            }).length,
          });
          final key = question['key'] as String;
          final count = question['options'] as int;
          _field(question, 'label', 100);
          if (!questionKey.hasMatch(key) ||
              !seenQuestions.add(key) ||
              count < 2) {
            throw _invalid;
          }
          return null;
        }).length,
        'enabled': _bool,
        'revision': _formRevision,
      });
      final id = _id(row);
      final key = _field(row, 'formKey', 48);
      _id(row, 'pipelineId');
      if (!seenIds.add(id) || !formKey.hasMatch(key) || !seenKeys.add(key)) {
        throw _invalid;
      }
      return (
        title: _field(row, 'title', 100),
        key: key,
        enabled: row['enabled'] as bool,
        questionCount: row['questions'] as int,
      );
    });
    _end();
    return List.unmodifiable(rows);
  }

  int _formRevision() {
    _space();
    final start = _at;
    while (_at < _wire.length) {
      final code = _wire.codeUnitAt(_at);
      if (code < 0x30 || code > 0x39) break;
      if (_at - start == 16) throw _invalid;
      _at++;
    }
    final digits = _wire.substring(start, _at);
    final number = int.tryParse(digits);
    if (number == null ||
        (digits.length > 1 && digits.startsWith('0')) ||
        number > 9007199254740991) {
      throw _invalid;
    }
    return number;
  }

  StaffAdmissionPipeline detail(StaffAdmissionPipelineLink link) => _detail(link._id, link: link);

  // A case already binds its exact immutable pipeline; no catalogue discovery.
  StaffAdmissionPipeline detailForKnownCase(String id) => _detail(id);

  StaffAdmissionPipeline _detail(String id, {StaffAdmissionPipelineLink? link}) {
    final seen = <String, StaffAdmissionStage>{};
    final edges = <(String, String)>{};
    final fields = _object({
      'id': _string,
      'label': _string,
      'createdAt': _string,
      'stages': () => _array(24, () {
        final row = _object({
          'key': _string,
          'label': _string,
          'entryPoint': _bool,
          'outcome': _string,
        });
        final key = _stageKey(row, 'key');
        if (seen.containsKey(key)) throw _invalid;
        return seen[key] = StaffAdmissionStage._(
          key,
          _field(row, 'label', 100),
          row['entryPoint']! as bool,
          switch (row['outcome']) {
            'OPEN' => AdmissionOutcome.open,
            'ADMITTED' => AdmissionOutcome.admitted,
            'REJECTED' => AdmissionOutcome.rejected,
            'WITHDRAWN' => AdmissionOutcome.withdrawn,
            _ => throw _invalid,
          },
        );
      }),
      'transitions': () => _array(96, () {
        final row = _object({'fromStage': _string, 'toStage': _string});
        final pair = (_stageKey(row, 'fromStage'), _stageKey(row, 'toStage'));
        if (!edges.add(pair)) throw _invalid;
        return pair;
      }),
    });
    _end();
    final label = _field(fields, 'label', 100);
    final createdAt = _directoryInstant(fields, 'createdAt');
    if (_id(fields) != id ||
        (link != null && (label != link._label || !createdAt.isAtSameMomentAs(link._createdAt)))) {
      throw _invalid;
    }
    final entry = seen.values.where((stage) => stage.entry).toList();
    final terminal = seen.values
        .where((stage) => stage.outcome != AdmissionOutcome.open)
        .map((stage) => stage._key)
        .toSet();
    if (entry.length != 1 ||
        terminal.isEmpty ||
        entry.single.outcome != AdmissionOutcome.open ||
        edges.isEmpty) {
      throw _invalid;
    }
    final forward = <String, Set<String>>{};
    final reverse = <String, Set<String>>{};
    final transitions = <(StaffAdmissionStage, StaffAdmissionStage)>[];
    for (final (from, to) in edges) {
      final left = seen[from];
      final right = seen[to];
      if (left == null ||
          right == null ||
          from == to ||
          terminal.contains(from)) {
        throw _invalid;
      }
      (forward[from] ??= {}).add(to);
      (reverse[to] ??= {}).add(from);
      transitions.add((left, right));
    }
    if (_reachable({entry.single._key}, forward) != seen.length ||
        _reachable(terminal, reverse) != seen.length) {
      throw _invalid;
    }
    return StaffAdmissionPipeline._(
      label,
      List.unmodifiable(seen.values),
      List.unmodifiable(transitions),
    );
  }

  static int _reachable(Set<String> roots, Map<String, Set<String>> graph) {
    final nodes = [...roots];
    final visited = {...roots};
    for (var i = 0; i < nodes.length; i++) {
      for (final child in graph[nodes[i]] ?? const <String>{}) {
        if (visited.add(child)) nodes.add(child);
      }
    }
    return visited.length;
  }

  List<T> _array<T>(int max, T Function() item) {
    _require(0x5b);
    final values = <T>[];
    if (!_take(0x5d)) {
      do {
        if (values.length == max) throw _invalid;
        values.add(item());
      } while (_take(0x2c));
      _require(0x5d);
    }
    return values;
  }

  Map<String, Object?> _object(Map<String, Object? Function()> read) {
    _require(0x7b);
    final fields = <String, Object?>{};
    do {
      final key = _string();
      final value = read[key];
      if (value == null || fields.containsKey(key)) throw _invalid;
      _require(0x3a);
      fields[key] = value();
    } while (_take(0x2c));
    _require(0x7d);
    if (fields.length != read.length) throw _invalid;
    return fields;
  }

  String _string() {
    _space();
    final start = _at;
    _require(0x22);
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at++);
      if (ch == 0x22) {
        final value = jsonDecode(_wire.substring(start, _at));
        if (value is String) return value;
        throw _invalid;
      }
      if (ch == 0x5c) _at++;
    }
    throw _invalid;
  }

  bool _bool() {
    _space();
    if (_wire.startsWith('true', _at)) {
      _at += 4;
      return true;
    }
    if (_wire.startsWith('false', _at)) {
      _at += 5;
      return false;
    }
    throw _invalid;
  }

  bool _take(int token) {
    _space();
    if (_at == _wire.length || _wire.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void _require(int token) {
    if (!_take(token)) throw _invalid;
  }

  void _space() {
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at);
      if (ch != 0x20 && ch != 0x09 && ch != 0x0a && ch != 0x0d) return;
      _at++;
    }
  }

  void _end() {
    _space();
    if (_at != _wire.length) throw _invalid;
  }
}

extension StaffAdmissionIntakeGrant on SchoolMembership {
  bool get canReviewStaffAdmissionIntake => permissions.contains('admissions.read') && permissions.contains('admissions.intake');
}
enum StaffIntakeOutcome { notSent, uncertain, recorded, observed }
final class StaffIntakeScope {
  const StaffIntakeScope._(this._selection, this._entry, this._entryLabel, this._token);
  final StaffAdmissionPipelineLink _selection;
  final String _entry, _entryLabel, _token;
  String get pipelineLabel => _selection._label;
  String get entryLabel => _entryLabel;
}
final class ReviewedStaffIntake {
  ReviewedStaffIntake._(this._scope, this._input, this._fingerprint, this.operationId, this._epoch);
  final StaffIntakeScope _scope;
  (String, String)? _input;
  String? _fingerprint;
  final String operationId;
  final Object _epoch;
  bool _used = false;
  Object? _owner;
  String get reference => _input?.$1 ?? '';
  String get applicantName => _input?.$2 ?? '';
  void forget() { _input = null; _fingerprint = null; }
}
final class _StaffIntakeFence {
  _StaffIntakeFence(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  final ops = <(String, String, String), (int, Object)>{};
  int key(String school, String reference) => Object.hash(salt, school, reference);
  (String, String, String) opKey(String school, String pipeline, String operation) => (school, pipeline, operation);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object before, (String, String, String) operation) {
    if (!identical(epochs[key], before) || pending.containsKey(key) ||
        ops.containsKey(operation) || ops.length >= 2048) {
      return null;
    }
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    ops[operation] = (key, owner);
    return owner;
  }
  void finish((String, String, String) operation, {Object? owner}) {
    final item = ops[operation];
    if (item == null || (owner != null && !identical(item.$2, owner))) return;
    if (identical(pending[item.$1], item.$2)) pending.remove(item.$1);
    ops.remove(operation);
  }
}
final _staffIntakeFences = Expando<_StaffIntakeFence>();
final _staffIntakeNonce = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
bool isStaffIntakeOperation(String value) => _staffIntakeNonce.stringMatch(value) == value;
final _staffIntakeCase = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
final _staffIntakeFingerprint = RegExp(r'^[0-9a-f]{64}$');
final _staffIntakeReference = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$');
final _javaIntakeStrip = RegExp(r'^[\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$');
String _staffIntakeName(String name) {
  if (name.isEmpty || name.length > 160) throw _invalid;
  final units = name.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final cp = units[i];
    if (cp <= 0x1f || (cp >= 0x7f && cp <= 0x9f)) throw _invalid;
    if (cp >= 0xd800 && cp <= 0xdbff) {
      if (i + 1 >= units.length || units[++i] < 0xdc00 || units[i] > 0xdfff) throw _invalid;
    } else if (cp >= 0xdc00 && cp <= 0xdfff) {
      throw _invalid;
    }
  }
  final stripped = name.replaceAll(_javaIntakeStrip, '');
  if (stripped.isEmpty) throw _invalid;
  return stripped;
}
bool _staffIntakePrivateReceipt(Headers headers) {
  if (!_staffFollowupPrivateReceipt(headers)) return false;
  List<String> values(String name) => headers.map.entries.where((e) => e.key.toLowerCase() == name)
      .expand((e) => e.value).toList(growable: false);
  final directives = values('cache-control').expand((v) => v.split(',')).map((v) => v.trim().toLowerCase()).toList(growable: false);
  final age = values('age'), encoding = values('content-encoding'), length = values('content-length');
  return values('cache-control').length == 1 && directives.toSet().length == directives.length &&
      (age.isEmpty || (age.length == 1 && age.single.trim() == '0')) &&
      (encoding.isEmpty || (encoding.length == 1 && const {'identity', 'gzip'}.contains(encoding.single.trim().toLowerCase()))) &&
      (length.isEmpty || (length.length == 1 && RegExp(r'^(0|[1-9][0-9]{0,15})$').hasMatch(length.single.trim())));
}

extension ReviewedStaffIntakeDirectory on SchoolDirectory {
  _StaffIntakeFence _intakeFence() {
    var fence = _staffIntakeFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _StaffIntakeFence(_session.generation);
      _staffIntakeFences[this] = fence;
    }
    return fence;
  }
  void _requireIntake(SchoolMembership school, StaffAdmissionPipelineLink link, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReviewStaffAdmissionIntake || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || link._scope != _pipelineScope(school)) {
      throw _forbidden;
    }
  }
  Future<AccessLease> _intakeLease(SchoolMembership school, StaffAdmissionPipelineLink link, CancelToken cancel, String token) async {
    _requireIntake(school, link, cancel);
    final lease = await _session.access();
    _requireIntake(school, link, cancel);
    if (!_session.isCurrent(lease) || lease.token != token) throw _signedOut;
    return lease;
  }
  Future<void> _proveIntake(SchoolMembership school, StaffAdmissionPipelineLink link, String token, CancelToken cancel) async {
    await _intakeLease(school, link, cancel, token);
    final rows = await _readMemberships(cancel: cancel, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    await _intakeLease(school, link, cancel, token);
    final exact = rows.where((r) => r.id == school.id);
    if (exact.length != 1 || !exact.single.canReviewStaffAdmissionIntake) throw _forbidden;
  }
  String _intakePath(SchoolMembership school, StaffAdmissionPipelineLink link) =>
      '/api/v1/schools/${school.id}/admission-pipelines/${link._id}/staff-intake';

  Future<T> _intakeGet<T>(SchoolMembership school, StaffIntakeScope scope, String path,
      CancelToken cancel, T Function(_StaffCategoryWire) parse) async {
    final link = scope._selection, lease = await _intakeLease(school, scope._selection, cancel, scope._token);
    void live() {
      _requireIntake(school, link, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    live();
    final Response<ResponseBody> response;
    try {
      response = await _dio.get<ResponseBody>(path, cancelToken: cancel,
        options: Options(followRedirects: false, responseType: ResponseType.stream, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
    } on DioException catch (error) {
      live();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    }
    live();
    final body = response.data;
    if (response.statusCode != 200 || body == null || !_staffIntakePrivateReceipt(response.headers)) {
      cancel.cancel();
      throw _invalid;
    }
    final raw = await readBoundedUtf8Body(body.stream, maxBytes: 8192, ensureCurrent: live, abort: cancel.cancel);
    final length = response.headers.value('content-length'), encoding = response.headers.value('content-encoding')?.trim().toLowerCase();
    if (length != null && (encoding == null || encoding == 'identity') && int.tryParse(length.trim()) != utf8.encode(raw).length) {
      throw _invalid;
    }
    await _intakeLease(school, link, cancel, scope._token);
    final wire = _StaffCategoryWire(raw), result = parse(wire);
    wire._end();
    return result;
  }
  Future<void> _intakeAvailable(SchoolMembership school, StaffIntakeScope scope, CancelToken cancel) async {
    final link = scope._selection;
    await _proveIntake(school, link, scope._token, cancel);
    await _intakeGet<bool>(school, scope, '${_intakePath(school, link)}/availability', cancel, (wire) {
      final row = wire._object(4, (_) => wire._string());
      if (row['schoolId'] != school.id || row['pipelineId'] != link._id ||
          row['entryStage'] != scope._entry || row['entryStageLabel'] != scope._entryLabel) {
        throw _invalid;
      }
      return true;
    });
    await _proveIntake(school, link, scope._token, cancel);
    _requireIntake(school, link, cancel);
  }
  Future<StaffIntakeScope> openStaffIntake(SchoolMembership school, StaffAdmissionPipelineLink link,
      {required CancelToken cancel}) async {
    _requireIntake(school, link, cancel);
    final lease = await _session.access();
    final token = lease.token;
    await _proveIntake(school, link, token, cancel);
    final pipeline = await _read<StaffAdmissionPipeline>('/api/v1/schools/${school.id}/admission-pipelines/${link._id}',
      cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: _pipelineWireLimit, parse: (raw) {
        if (raw is! String) throw _invalid;
        return _PipelineWire(raw).detail(link);
      });
    final entries = pipeline.stages.where((row) => row.entry);
    if (entries.length != 1 || entries.single.outcome != AdmissionOutcome.open) throw _invalid;
    final scope = StaffIntakeScope._(link, entries.single._key, entries.single.label, token);
    await _intakeAvailable(school, scope, cancel);
    await _intakeLease(school, link, cancel, token);
    return scope;
  }
  Future<String> _intakePost(SchoolMembership school, StaffIntakeScope scope, CancelToken cancel, String suffix,
      Map<String, Object?> payload, {required Set<int> statuses, void Function()? onSend}) async {
    final link = scope._selection;
    final lease = await _intakeLease(school, link, cancel, scope._token);
    void live() {
      _requireIntake(school, link, cancel);
      if (!_session.isCurrent(lease)) throw _signedOut;
    }
    live();
    onSend?.call();
    final response = await _dio.post<ResponseBody>('${_intakePath(school, link)}/$suffix',
        data: payload, cancelToken: cancel,
        options: Options(followRedirects: false, responseType: ResponseType.stream, receiveDataWhenStatusError: false,
          validateStatus: (status) => statuses.contains(status), contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
    live();
    final body = response.data;
    if (body == null || !statuses.contains(response.statusCode) || !_staffIntakePrivateReceipt(response.headers)) {
      cancel.cancel();
      throw _invalid;
    }
    final raw = await readBoundedUtf8Body(body.stream, maxBytes: 8192, ensureCurrent: live, abort: cancel.cancel);
    final length = response.headers.value('content-length'), encoding = response.headers.value('content-encoding')?.trim().toLowerCase();
    if (length != null && (encoding == null || encoding == 'identity') && int.tryParse(length.trim()) != utf8.encode(raw).length) {
      throw _invalid;
    }
    await _intakeLease(school, link, cancel, scope._token);
    return raw;
  }
  Future<ReviewedStaffIntake> reviewStaffIntake(SchoolMembership school, StaffIntakeScope scope,
      String reference, String applicant, {required CancelToken cancel}) async {
    final ref = reference, name = _staffIntakeName(applicant), link = scope._selection;
    if (_staffIntakeReference.stringMatch(ref) != ref) throw _invalid;
    _requireIntake(school, link, cancel);
    final fence = _intakeFence(), key = fence.key(school.id, ref), epoch = fence.epoch(key);
    if (epoch == null || fence.pending.containsKey(key)) throw _forbidden;
    return _withStaffFollowupTransport(cancel, (request) async {
      await _intakeAvailable(school, scope, request);
      final wire = _StaffCategoryWire(await _intakePost(school, scope, request, 'review',
          {'reference': ref, 'applicantName': name}, statuses: {200}));
      final row = wire._object(9, (_) => wire._string());
      wire._end();
      final fingerprint = row['expectedFingerprint'], operation = row['operationId'];
      if (row['schoolId'] != school.id || row['pipelineId'] != link._id ||
          row['pipelineLabel'] != link._label || row['entryStage'] != scope._entry || row['entryStageLabel'] != scope._entryLabel ||
          row['reference'] != ref || row['applicantName'] != name || fingerprint is! String ||
          _staffIntakeFingerprint.stringMatch(fingerprint) != fingerprint || operation is! String || _staffIntakeNonce.stringMatch(operation) != operation) {
        throw _invalid;
      }
      await _intakeAvailable(school, scope, request);
      await _intakeLease(school, link, cancel, scope._token);
      if (!identical(fence.epoch(key), epoch) || fence.pending.containsKey(key)) throw _forbidden;
      return ReviewedStaffIntake._(scope, (ref, name), fingerprint, operation, epoch);
    });
  }
  String _parseIntakeReceipt(_StaffCategoryWire wire, SchoolMembership school, StaffIntakeScope scope, String operation) {
    final row = wire._object(6, (key) => key == 'recordedRevision' ? wire._revision() : wire._string());
    final caseId = row['caseId'];
    if (row['schoolId'] != school.id || row['pipelineId'] != scope._selection._id || row['recordedEntryStage'] != scope._entry ||
        row['recordedRevision'] != 0 || row['operationId'] != operation || caseId is! String || _staffIntakeCase.stringMatch(caseId) != caseId) {
      throw _invalid;
    }
    return caseId;
  }
  Future<String> _intakeReceipt(SchoolMembership school, StaffIntakeScope scope, String operation, CancelToken request) async {
    await _intakeAvailable(school, scope, request);
    final caseId = await _intakeGet<String>(school, scope, '${_intakePath(school, scope._selection)}/receipts/$operation', request,
        (wire) => _parseIntakeReceipt(wire, school, scope, operation));
    await _intakeAvailable(school, scope, request);
    return caseId;
  }
  Future<StaffIntakeOutcome> confirmStaffIntake(SchoolMembership school, ReviewedStaffIntake review,
      {required CancelToken cancel}) async {
    final input = review._input, fingerprint = review._fingerprint;
    final scope = review._scope, link = scope._selection;
    if (input == null || fingerprint == null || review._used) return StaffIntakeOutcome.notSent;
    var sent = false;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        await _intakeAvailable(school, scope, request);
        final fence = _intakeFence(), key = fence.key(school.id, input.$1), op = fence.opKey(school.id, link._id, review.operationId);
        final raw = await _intakePost(school, scope, request, 'confirm',
          {'reference': input.$1, 'applicantName': input.$2, 'expectedFingerprint': fingerprint, 'operationId': review.operationId},
          statuses: {200, 201}, onSend: () {
            _requireIntake(school, link, cancel);
            if (review._used || review._input != input || review._fingerprint != fingerprint) throw _forbidden;
            final owner = fence.claim(key, review._epoch, op);
            if (owner == null) throw _forbidden;
            review._owner = owner;
            review._used = true;
            sent = true;
          });
        final wire = _StaffCategoryWire(raw), receipt = _parseIntakeReceipt(wire, school, scope, review.operationId);
        wire._end();
        final fresh = await _intakeReceipt(school, scope, review.operationId, request);
        await _intakeLease(school, link, cancel, scope._token);
        if (fresh != receipt) throw _invalid;
        fence.finish(op, owner: review._owner);
        return StaffIntakeOutcome.recorded;
      });
    } catch (_) {
      return sent ? StaffIntakeOutcome.uncertain : StaffIntakeOutcome.notSent;
    } finally {
      if (sent) review.forget();
    }
  }
  Future<StaffIntakeOutcome> checkStaffIntakeReceipt(SchoolMembership school, StaffIntakeScope scope, String operation,
      {required CancelToken cancel}) async {
    if (_staffIntakeNonce.stringMatch(operation) != operation) return StaffIntakeOutcome.uncertain;
    try {
      await _withStaffFollowupTransport(cancel, (request) => _intakeReceipt(school, scope, operation, request));
      await _intakeLease(school, scope._selection, cancel, scope._token);
      final fence = _intakeFence();
      fence.finish(fence.opKey(school.id, scope._selection._id, operation));
      return StaffIntakeOutcome.observed;
    } catch (_) {
      return StaffIntakeOutcome.uncertain;
    }
  }
}
