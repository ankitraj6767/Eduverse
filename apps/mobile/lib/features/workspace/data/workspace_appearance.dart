part of 'school_directory.dart';

const _maxWorkspaceAppearanceBytes = 512;
final _workspaceAccent = RegExp(r'^#[a-fA-F0-9]{6}$');

extension WorkspaceAppearanceDirectory on SchoolDirectory {
  /// Decorative only, not a permission or substitute school identity.
  /// Any unproved or unsupported accent means the caller uses its base theme.
  Future<int?> workspaceSchoolAccent(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final account = _session.generation;
    final foreground = _session.protectedReadEpoch;
    bool active() =>
        !cancel.isCancelled &&
        _session.phase == SessionPhase.signedIn &&
        !_session.protectedReadsSuspended &&
        _session.generation == account &&
        _session.protectedReadEpoch == foreground;

    if (!active()) return null;
    try {
      final lease = await _session.access();
      bool current() => active() && _session.isCurrent(lease);
      if (!current()) return null;
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/workspace-appearance',
        cancelToken: cancel,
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
      final body = response.data;
      if (body == null) return null;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!current() ||
            chunk.length > _maxWorkspaceAppearanceBytes - bytes.length) {
          // Detaching the stream alone may leave Dio's upstream read running.
          if (!cancel.isCancelled) cancel.cancel();
          return null;
        }
        bytes.addAll(chunk);
      }
      if (!current()) return null;
      return _WorkspaceAppearanceJson(utf8.decode(bytes)).accentFor(school.id);
    } catch (_) {
      // A decoration failure never changes access or tries a public/admin
      // endpoint. A stale response likewise cannot supply a fallback accent.
      return null;
    }
  }
}

// Closed, flat three-field projection. Decode string tokens separately so
// equivalent escaped member names cannot be collapsed by a JSON Map.
final class _WorkspaceAppearanceJson {
  _WorkspaceAppearanceJson(this._text);

  final String _text;
  int _at = 0;

  int? accentFor(String expectedSchool) {
    _require(0x7b); // {
    final seen = <String>{};
    String? school;
    String? accent;
    for (var i = 0; i < 3; i++) {
      if (i != 0) _require(0x2c); // ,
      final key = _string();
      if (!seen.add(key)) return null;
      _require(0x3a); // :
      switch (key) {
        case 'schoolId':
          school = _string();
        case 'accent':
          accent = _string();
        case 'schemaVersion':
          _require(0x31); // Exact integer 1; separators reject all suffixes.
        default:
          return null;
      }
    }
    _require(0x7d); // }
    _skipWhitespace();
    if (_at != _text.length ||
        school != expectedSchool ||
        accent == null ||
        accent.length != 7 ||
        _workspaceAccent.stringMatch(accent) != accent) {
      return null;
    }
    return 0xff000000 | int.parse(accent.substring(1), radix: 16);
  }

  String _string() {
    _skipWhitespace();
    final start = _at;
    _require(0x22);
    while (_at < _text.length) {
      final token = _text.codeUnitAt(_at++);
      if (token == 0x22) {
        final value = jsonDecode(_text.substring(start, _at));
        if (value is! String) throw _invalid;
        return value;
      }
      if (token == 0x5c) _at++; // JSON decoder validates the complete escape.
    }
    throw _invalid;
  }

  void _require(int token) {
    _skipWhitespace();
    if (_at == _text.length || _text.codeUnitAt(_at++) != token) throw _invalid;
  }

  void _skipWhitespace() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}
