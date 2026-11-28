part of 'school_directory.dart';

final class AcademicCatalogueTerm {
  const AcademicCatalogueTerm._(this.label, this.startsOn, this.endsOn);

  final String label;
  final DateTime startsOn;
  final DateTime endsOn;
}

final class AcademicCatalogueSubject {
  const AcademicCatalogueSubject._(this.code, this.label);

  final String code;
  final String label;
}

// At most 400 subjects, each with 36+24+100 value units, 11 key units
// and under 48 syntax bytes. Six bytes per code unit still fits this cap.
const _academicCatalogueWireLimit = 512 * 1024;
final _academicCatalogueSubjectCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,23}$');

extension AcademicCatalogueDirectory on SchoolDirectory {
  Future<List<AcademicCatalogueTerm>> academicCatalogueTerms(
    SchoolMembership school,
    AcademicYear year, {
    required CancelToken cancel,
  }) => _readAcademicCatalogue(
    school,
    year,
    cancel,
    terms: true,
    parse: (row) {
      final start = _date(row, 'startsOn');
      final end = _date(row, 'endsOn');
      if (end.isBefore(start) ||
          start.isBefore(year.startsOn) ||
          end.isAfter(year.endsOn)) {
        throw _invalid;
      }
      return AcademicCatalogueTerm._(_field(row, 'label', 100), start, end);
    },
  );

  Future<List<AcademicCatalogueSubject>> academicCatalogueSubjects(
    SchoolMembership school,
    AcademicYear year, {
    required CancelToken cancel,
  }) {
    final codes = <String>{};
    return _readAcademicCatalogue(
      school,
      year,
      cancel,
      terms: false,
      parse: (row) {
        final code = _field(row, 'code', 24);
        if (_academicCatalogueSubjectCode.stringMatch(code) != code ||
            !codes.add(code)) {
          throw _invalid;
        }
        return AcademicCatalogueSubject._(code, _field(row, 'label', 100));
      },
    );
  }

  Future<List<T>> _readAcademicCatalogue<T>(
    SchoolMembership school,
    AcademicYear year,
    CancelToken cancel, {
    required bool terms,
    required T Function(Map<String, Object?>) parse,
  }) async {
    bool current() =>
        !_session.protectedReadsSuspended &&
        !cancel.isCancelled &&
        _session.phase == SessionPhase.signedIn &&
        year._discoveryScope == _academicDiscoveryScope(school);
    if (!school.canReadAcademics ||
        year._schoolId != school.id ||
        year._discoveryScope != _academicDiscoveryScope(school)) {
      throw _forbidden;
    }
    if (!current()) throw _signedOut;
    final members = await memberships(cancel: cancel, retryUnauthorized: false);
    if (!current()) throw _signedOut;
    if (!members.any(
      (member) => member.id == school.id && member.canReadAcademics,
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
    cancel.whenCancel.then<void>((_) {
      forward?.cancel();
    });
    try {
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${school.id}/academic-years/${year.id}/${terms ? 'terms' : 'subjects'}',
        cancelToken: transport,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          receiveDataWhenStatusError: false,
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
      final limit = terms ? 128 * 1024 : _academicCatalogueWireLimit;
      await for (final chunk in body.stream) {
        if (!live()) {
          transport.cancel();
          throw _signedOut;
        }
        if (chunk.length > limit - bytes.length) {
          transport.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!live()) throw _signedOut;
      final wire = _AcademicCatalogueWire(
        utf8.decode(bytes, allowMalformed: false),
      );
      return wire.read(
        terms
            ? const {'id', 'label', 'startsOn', 'endsOn'}
            : const {'id', 'label', 'code'},
        terms ? 100 : 400,
        parse,
      );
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

// The two supported wire shapes are arrays of flat objects with string values.
// Decode each key before uniqueness checking; reject surplus fields outright.
final class _AcademicCatalogueWire {
  _AcademicCatalogueWire(this._wire);
  final String _wire;
  int _at = 0;

  List<T> read<T>(
    Set<String> fields,
    int max,
    T Function(Map<String, Object?>) parse,
  ) {
    _require(0x5b);
    final rows = <T>[];
    final ids = <String>{};
    if (!_take(0x5d)) {
      do {
        if (rows.length == max) throw _invalid;
        _require(0x7b);
        final row = <String, Object?>{};
        do {
          final key = _string();
          if (!fields.contains(key) || row.containsKey(key)) throw _invalid;
          _require(0x3a);
          row[key] = _string();
        } while (_take(0x2c));
        _require(0x7d);
        if (row.length != fields.length || !ids.add(_id(row))) throw _invalid;
        rows.add(parse(row));
      } while (_take(0x2c));
      _require(0x5d);
    }
    _space();
    if (_at != _wire.length) throw _invalid;
    return List.unmodifiable(rows);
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
