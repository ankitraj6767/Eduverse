part of 'school_directory.dart';

typedef _TemplateScope = (Object, SchoolMembership, int, int);

final class StaffReportTemplate {
  const StaffReportTemplate._(
    this._scope,
    this._id,
    this._key,
    this.label,
    this.version,
  );
  final _TemplateScope _scope;
  final String _id;
  final String _key;
  final String label;
  final int version;
}

enum StaffReportSectionKind {
  examResults('Exam results'),
  attendanceSummary('Attendance summary'),
  teacherRemarks('Teacher remarks'),
  principalRemarks('Principal remarks');

  const StaffReportSectionKind(this.label);
  final String label;
}

final class StaffReportSection {
  const StaffReportSection._(this.kind, this.heading);

  final StaffReportSectionKind kind;
  final String heading;
}

final class StaffReportTemplatesCursor {
  const StaffReportTemplatesCursor._(this._scope, this._id);
  final _TemplateScope _scope;
  final String _id;
}

final class StaffReportTemplatesPage {
  const StaffReportTemplatesPage._(
    this.rows,
    this.next,
    this.sourcePageCursor,
  );
  final List<StaffReportTemplate> rows;
  final StaffReportTemplatesCursor? next;
  final StaffReportTemplatesCursor? sourcePageCursor;
}

final _templateKey = RegExp(r'^[a-z][a-z0-9-]{0,39}$');
final _templateControls = RegExp(r'[\p{Cc}\p{Cf}]', unicode: true);
const _templatePageSize = 15;
// 15 fully escaped rows x (UUID 36, key 40, label 120 and field
// names 17 at six bytes each, plus punctuation and integer version).
// An exact detail with at most four 90-unit headings is smaller.
const _templateWireMax = 48 * 1024;

extension StaffReportTemplatesDirectory on SchoolDirectory {
  _TemplateScope _templateScope(SchoolMembership school) => (
    _staffReportTemplatesAuthority,
    school,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<StaffReportTemplatesPage> staffReportTemplates(
    SchoolMembership school, {
    StaffReportTemplatesCursor? after,
    required CancelToken cancel,
  }) async {
    final scope = _templateScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    return _readReportTemplate(
      school,
      scope,
      cancel,
      query: {'limit': _templatePageSize, 'after': ?after?._id},
      parse: (wire) {
        final rows = wire.summaries(scope);
        var previous = after?._id;
        for (final row in rows) {
          if (previous != null && row._id.compareTo(previous) <= 0) {
            throw _invalid;
          }
          previous = row._id;
        }
        return StaffReportTemplatesPage._(
          List.unmodifiable(rows),
          rows.length == _templatePageSize
              ? StaffReportTemplatesCursor._(scope, rows.last._id)
              : null,
          after,
        );
      },
    );
  }

  Future<List<StaffReportSection>> staffReportTemplateSections(
    SchoolMembership school,
    StaffReportTemplate template, {
    required CancelToken cancel,
  }) async {
    final scope = _templateScope(school);
    if (template._scope != scope) throw _forbidden;
    return _readReportTemplate(
      school,
      scope,
      cancel,
      id: template._id,
      parse: (wire) => wire.sections(template),
    );
  }

  Future<T> _readReportTemplate<T>(
    SchoolMembership school,
    _TemplateScope scope,
    CancelToken cancel, {
    String? id,
    Map<String, Object>? query,
    required T Function(_TemplateWire) parse,
  }) async {
    bool current() =>
        !cancel.isCancelled &&
        !_session.protectedReadsSuspended &&
        _session.phase == SessionPhase.signedIn &&
        scope == _templateScope(school);
    if (!school.canReadStaffReportTemplates) throw _forbidden;
    if (!current()) throw _signedOut;
    final members = await memberships(cancel: cancel, retryUnauthorized: false);
    if (!current()) throw _signedOut;
    if (!members.any(
      (m) => m.id == school.id && m.canReadStaffReportTemplates,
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
      final path = '/api/v1/schools/${school.id}/report-card-templates';
      final response = await _dio.get<ResponseBody>(
        id == null ? path : '$path/$id',
        queryParameters: query,
        cancelToken: transport,
        options: Options(
          responseType: ResponseType.stream,
          validateStatus: (code) => code == 200,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Cache-Control': 'no-store',
            'Accept': 'application/json',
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
        if (chunk.length > _templateWireMax - bytes.length) {
          transport.cancel();
          throw _invalid;
        }
        bytes.addAll(chunk);
      }
      if (!live()) throw _signedOut;
      return parse(_TemplateWire(utf8.decode(bytes, allowMalformed: false)));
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

final class _TemplateWire {
  _TemplateWire(this._wire);
  final String _wire;
  int _at = 0;

  Map<String, Object? Function()> get _summaryFields => {
    'id': _string,
    'key': _string,
    'label': _string,
    'version': _version,
  };

  StaffReportTemplate _summary(_TemplateScope scope, Map<String, Object?> row) {
    final key = _field(row, 'key', 40);
    if (_templateKey.stringMatch(key) != key) throw _invalid;
    return StaffReportTemplate._(
      scope,
      _id(row),
      key,
      _plain(row, 'label', 120),
      row['version']! as int,
    );
  }

  List<StaffReportTemplate> summaries(_TemplateScope scope) {
    final keys = <String>{};
    final rows = _array(_templatePageSize, () {
      final row = _summary(scope, _object(_summaryFields));
      if (!keys.add(row._key)) throw _invalid;
      return row;
    });
    _end();
    return rows;
  }

  List<StaffReportSection> sections(StaffReportTemplate selected) {
    final seen = <StaffReportSectionKind>{};
    final fields = _object({
      ..._summaryFields,
      'sections': () => _array(4, () {
        final entry = _object({'kind': _string, 'heading': _string});
        final kind = switch (entry['kind']) {
          'EXAM_RESULTS' => StaffReportSectionKind.examResults,
          'ATTENDANCE_SUMMARY' => StaffReportSectionKind.attendanceSummary,
          'TEACHER_REMARKS' => StaffReportSectionKind.teacherRemarks,
          'PRINCIPAL_REMARKS' => StaffReportSectionKind.principalRemarks,
          _ => throw _invalid,
        };
        if (!seen.add(kind)) throw _invalid;
        return StaffReportSection._(kind, _plain(entry, 'heading', 90));
      }),
    });
    _end();
    final detail = _summary(selected._scope, fields);
    if (detail._id != selected._id ||
        detail._key != selected._key ||
        detail.label != selected.label ||
        detail.version != selected.version ||
        seen.isEmpty) {
      throw _invalid;
    }
    return List.unmodifiable(fields['sections']! as List<StaffReportSection>);
  }

  String _plain(Map<String, Object?> row, String name, int max) {
    final value = _field(row, name, max);
    if (_templateControls.hasMatch(value)) throw _invalid;
    return value;
  }

  int _version() {
    final value = int.parse(_digits(16));
    if (value < 1 || value > 9007199254740991) throw _invalid;
    return value;
  }

  String _digits(int max) {
    _space();
    final start = _at;
    while (_at < _wire.length) {
      final unit = _wire.codeUnitAt(_at);
      if (unit < 0x30 || unit > 0x39) break;
      if (++_at - start > max) throw _invalid;
    }
    final value = _wire.substring(start, _at);
    if (value.isEmpty || (value.length > 1 && value.startsWith('0'))) {
      throw _invalid;
    }
    return value;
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
