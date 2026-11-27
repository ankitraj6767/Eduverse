part of 'school_directory.dart';

const _categoryPageSize = 20;
const _categoryWireLimit = 32 * 1024;

typedef _CategoryScope = (
  Object authority,
  SchoolMembership school,
  int account,
  int foreground,
);

final class StaffHelpdeskCategoryCursor {
  const StaffHelpdeskCategoryCursor._(this._scope, this._last);
  final _CategoryScope _scope;
  final String _last;
}

final class StaffHelpdeskCategory {
  const StaffHelpdeskCategory._(this._id, this.code, this.label, this.enabled);
  final String _id;
  final String code;
  final String label;
  final bool enabled;
}

final class StaffHelpdeskCategoryPage {
  const StaffHelpdeskCategoryPage._(this.rows, this.next);
  final List<StaffHelpdeskCategory> rows;
  final StaffHelpdeskCategoryCursor? next;
}

extension StaffHelpdeskCategoryDirectory on SchoolDirectory {
  _CategoryScope _staffCategoryScope(SchoolMembership school) => (
    _staffHelpdeskCategoryAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<StaffHelpdeskCategoryPage> staffHelpdeskCategories(
    SchoolMembership school, {
    StaffHelpdeskCategoryCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _staffCategoryScope(school);
    bool current() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _staffCategoryScope(school);
    if (!school.canViewHelpdeskConfiguration ||
        (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    if (!current()) throw _signedOut;

    // A stale selected dashboard grant is never sufficient. Every page
    // independently rechecks the effective school grant and server capability.
    final members = await memberships(cancel: cancel, retryUnauthorized: false);
    if (!current()) throw _signedOut;
    if (!members.any(
      (m) => m.id == school.id && m.canViewHelpdeskConfiguration,
    )) {
      throw _forbidden;
    }
    final root = '/api/v1/schools/${school.id}/helpdesk';
    final capability = await _readStaffCategoryWire(
      '$root/capabilities',
      current: current,
      caller: cancel,
      parse: (body) => _StaffCategoryWire(body).capability(),
    );
    if (!current()) throw _signedOut;
    if (!capability) throw _forbidden;

    final rows = await _readStaffCategoryWire(
      '$root/categories',
      current: current,
      caller: cancel,
      query: {'limit': _categoryPageSize, 'after': ?after?._last},
      parse: (body) => _StaffCategoryWire(body).page(),
    );
    if (!current()) throw _signedOut;
    var previous = after?._last;
    final codes = <String>{};
    for (final row in rows) {
      if ((previous != null && row._id.compareTo(previous) <= 0) ||
          !codes.add(row.code)) {
        throw _invalid;
      }
      previous = row._id;
    }
    return StaffHelpdeskCategoryPage._(
      List.unmodifiable(rows),
      rows.length == _categoryPageSize
          ? StaffHelpdeskCategoryCursor._(scope, rows.last._id)
          : null,
    );
  }

  Future<T> _readStaffCategoryWire<T>(
    String path, {
    required bool Function() current,
    required CancelToken caller,
    required T Function(String) parse,
    Map<String, Object?>? query,
  }) async {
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
    caller.whenCancel.then<void>((_) {
      forward?.cancel();
    });
    try {
      final reply = await _dio.get<ResponseBody>(
        path,
        queryParameters: query,
        cancelToken: transport,
        options: Options(
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (status) => status == 200,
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
      final body = reply.data;
      if (body == null) throw _invalid;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!live()) {
          transport.cancel();
          throw _signedOut;
        }
        if (chunk.length > _categoryWireLimit - bytes.length) {
          transport.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!live()) throw _signedOut;
      return parse(utf8.decode(bytes, allowMalformed: false));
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

final class _StaffCategoryWire {
  _StaffCategoryWire(this._wire);
  final String _wire;
  int _at = 0;

  bool capability() {
    final fields = _object(
      3,
      (name) => switch (name) {
        'canRead' || 'canManage' || 'canConfigure' => _boolean(),
        _ => throw _invalid,
      },
    );
    _end();
    return fields['canConfigure'] == true;
  }

  List<StaffHelpdeskCategory> page() {
    _require(0x5b);
    final rows = <StaffHelpdeskCategory>[];
    if (!_take(0x5d)) {
      do {
        if (rows.length == _categoryPageSize) throw _invalid;
        final fields = _object(
          5,
          (name) => switch (name) {
            'id' || 'code' || 'label' => _string(),
            'enabled' => _boolean(),
            'revision' => _revision(),
            _ => throw _invalid,
          },
        );
        final code = _field(fields, 'code', 32);
        if (_helpdeskCode.stringMatch(code) != code) throw _invalid;
        rows.add(
          StaffHelpdeskCategory._(
            _id(fields),
            code,
            _helpdeskField(fields, 'label', 120),
            fields['enabled']! as bool,
          ),
        );
      } while (_take(0x2c));
      _require(0x5d);
    }
    _end();
    return rows;
  }

  Map<String, Object?> _object(int count, Object Function(String) read) {
    _require(0x7b);
    final fields = <String, Object?>{};
    for (var n = 0; n < count; n++) {
      if (n > 0) _require(0x2c);
      final key = _string();
      if (fields.containsKey(key)) throw _invalid;
      _require(0x3a);
      fields[key] = read(key);
    }
    _require(0x7d);
    return fields;
  }

  String _string() {
    _space();
    final start = _at;
    _require(0x22);
    while (_at < _wire.length) {
      final char = _wire.codeUnitAt(_at++);
      if (char == 0x22) {
        final text = jsonDecode(_wire.substring(start, _at));
        if (text is String) return text;
        throw _invalid;
      }
      if (char == 0x5c) _at++;
    }
    throw _invalid;
  }

  bool _boolean() {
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

  int _revision() {
    _space();
    final start = _at;
    while (_at < _wire.length) {
      final char = _wire.codeUnitAt(_at);
      if (char < 0x30 || char > 0x39) break;
      if (++_at - start > 16) throw _invalid;
    }
    final value = _wire.substring(start, _at);
    if (value.isEmpty || (value.length > 1 && value.startsWith('0'))) {
      throw _invalid;
    }
    final number = int.parse(value);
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

  void _end() {
    _space();
    if (_at != _wire.length) throw _invalid;
  }

  void _space() {
    while (_at < _wire.length) {
      final c = _wire.codeUnitAt(_at);
      if (c != 0x20 && c != 0x09 && c != 0x0a && c != 0x0d) return;
      _at++;
    }
  }
}
