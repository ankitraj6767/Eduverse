part of 'school_directory.dart';

const _staffExamPageSize = 15;
const _staffExamWireLimit = 96 * 1024;
typedef _StaffExamScope = (
  Object authority,
  SchoolMembership school,
  int account,
  int foreground,
);

enum StaffExamScheduleState {
  draft('Draft'),
  published('Published'),
  cancelled('Cancelled');

  const StaffExamScheduleState(this.label);
  final String label;
}

final class StaffExamScheduleEntry {
  const StaffExamScheduleEntry._(
    this._id, {
    required this.classLabel,
    required this.section,
    required this.subjectLabel,
    required this.title,
    required this.examOn,
    required this.startsAt,
    required this.endsAt,
    required this.room,
    required this.state,
  });

  final String _id;
  final String classLabel;
  final String section;
  final String subjectLabel;
  final String title;
  final DateTime examOn;
  final String startsAt;
  final String endsAt;
  final String? room;
  final StaffExamScheduleState state;
}

final class StaffExamScheduleCursor {
  const StaffExamScheduleCursor._(this._scope, this._last);
  final _StaffExamScope _scope;
  final String _last;
}

final class StaffExamSchedulePage {
  const StaffExamSchedulePage._(this.rows, this.next);
  final List<StaffExamScheduleEntry> rows;
  final StaffExamScheduleCursor? next;
}

extension StaffExamScheduleDirectory on SchoolDirectory {
  _StaffExamScope _staffExamScope(SchoolMembership school) => (
    _staffExamScheduleAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<StaffExamSchedulePage> staffExamSchedule(
    SchoolMembership school, {
    StaffExamScheduleCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffExamScope(school);
    bool current() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _staffExamScope(school);
    if (!school.canReadStaffExamSchedule ||
        (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    if (!current()) throw _signedOut;
    final members = await memberships(cancel: cancel, retryUnauthorized: false);
    if (!current()) throw _signedOut;
    if (!members.any((m) => m.id == school.id && m.canReadStaffExamSchedule)) {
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
    cancel.whenCancel.then<void>((_) {
      forward?.cancel();
    });
    final List<StaffExamScheduleEntry> rows;
    try {
      // The existing exact school endpoint owns the module and permission
      // check. No fallback to personal exams, staff marks or roster endpoints.
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/exam-sessions',
        queryParameters: {'limit': _staffExamPageSize, 'after': ?after?._last},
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
        if (chunk.length > _staffExamWireLimit - bytes.length) {
          transport.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!live()) throw _signedOut;
      rows = _StaffExamWire(utf8.decode(bytes, allowMalformed: false)).parse();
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

    var previous = after?._last;
    for (final row in rows) {
      if (previous != null && row._id.compareTo(previous) <= 0) throw _invalid;
      previous = row._id;
    }
    return StaffExamSchedulePage._(
      List.unmodifiable(rows),
      rows.length == _staffExamPageSize
          ? StaffExamScheduleCursor._(scope, rows.last._id)
          : null,
    );
  }
}

// Bound a single array of exact flat objects before decoding individual
// strings, so no marks/identity extensions or duplicate decoded keys survive.
final class _StaffExamWire {
  _StaffExamWire(this._wire);
  final String _wire;
  int _at = 0;

  List<StaffExamScheduleEntry> parse() {
    _require(0x5b);
    final rows = <StaffExamScheduleEntry>[];
    if (!_take(0x5d)) {
      do {
        if (rows.length == _staffExamPageSize) throw _invalid;
        rows.add(_row());
      } while (_take(0x2c));
      _require(0x5d);
    }
    _space();
    if (_at != _wire.length) throw _invalid;
    return rows;
  }

  StaffExamScheduleEntry _row() {
    _require(0x7b);
    final fields = <String, Object?>{};
    do {
      final key = _string();
      if (fields.containsKey(key)) throw _invalid;
      _require(0x3a);
      fields[key] = switch (key) {
        'id' ||
        'yearId' ||
        'termId' ||
        'classId' ||
        'subjectId' ||
        'classLabel' ||
        'section' ||
        'subjectLabel' ||
        'title' ||
        'examOn' ||
        'startsAt' ||
        'endsAt' ||
        'state' => _string(),
        'room' => _nullOrString(),
        'revision' => _revision(),
        _ => throw _invalid,
      };
    } while (_take(0x2c));
    _require(0x7d);
    // The current service emits room:null; OAS also permits no room key.
    if (fields.length != (fields.containsKey('room') ? 15 : 14)) throw _invalid;

    for (final key in ['yearId', 'termId', 'classId', 'subjectId']) {
      _id(fields, key);
    }
    final start = _clock(fields, 'startsAt');
    final end = _clock(fields, 'endsAt');
    if (start.compareTo(end) >= 0) throw _invalid;
    return StaffExamScheduleEntry._(
      _id(fields),
      classLabel: _field(fields, 'classLabel', 100),
      section: _field(fields, 'section', 80),
      subjectLabel: _field(fields, 'subjectLabel', 100),
      title: _field(fields, 'title', 140),
      examOn: _date(fields, 'examOn'),
      startsAt: start,
      endsAt: end,
      room: fields['room'] == null ? null : _field(fields, 'room', 100),
      state: switch (fields['state']) {
        'DRAFT' => StaffExamScheduleState.draft,
        'PUBLISHED' => StaffExamScheduleState.published,
        'CANCELLED' => StaffExamScheduleState.cancelled,
        _ => throw _invalid,
      },
    );
  }

  Object? _nullOrString() {
    _space();
    if (!_wire.startsWith('null', _at)) return _string();
    _at += 4;
    return null;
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

  int _revision() {
    _space();
    final start = _at;
    while (_at < _wire.length) {
      final ch = _wire.codeUnitAt(_at);
      if (ch < 0x30 || ch > 0x39) break;
      if (++_at - start > 16) throw _invalid;
    }
    final raw = _wire.substring(start, _at);
    if (raw.isEmpty || (raw.length > 1 && raw.startsWith('0'))) throw _invalid;
    final number = int.parse(raw);
    if (number > 9007199254740991) throw _invalid;
    return number;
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
}
