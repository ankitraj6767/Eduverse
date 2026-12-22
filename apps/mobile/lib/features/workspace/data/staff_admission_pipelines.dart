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
