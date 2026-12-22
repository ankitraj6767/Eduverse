part of 'school_directory.dart';

extension AcademicConfigurationComparisonGrant on SchoolMembership {
  bool get canCompareAcademicConfiguration =>
      permissions.contains('academics.read') &&
      permissions.contains('academics.manage');
}

enum AcademicConfigurationStatus {
  matched, sourceOnly, targetOnly, different;

  String get label => switch (this) {
    matched => 'Matching configuration',
    sourceOnly => 'Source year only',
    targetOnly => 'Target year only',
    different => 'Different stored values',
  };

  static AcademicConfigurationStatus _parse(Object? value) => switch (value) {
    'MATCHED' => matched,
    'SOURCE_ONLY' => sourceOnly,
    'TARGET_ONLY' => targetOnly,
    'DIFFERENT' => different,
    _ => throw _invalid,
  };
}

typedef ComparedConfigurationClass = ({
  String label,
  String section,
  AcademicConfigurationStatus status,
});
typedef ComparedConfigurationSubject = ({
  String code,
  String? sourceLabel,
  String? targetLabel,
  AcademicConfigurationStatus status,
});
typedef ComparedConfigurationTerm = ({
  String label,
  DateTime? sourceStartsOn,
  DateTime? sourceEndsOn,
  DateTime? targetStartsOn,
  DateTime? targetEndsOn,
  AcademicConfigurationStatus status,
});

final class AcademicConfigurationComparison {
  const AcademicConfigurationComparison._(
    this.source, this.target, this.classes, this.subjects, this.terms,
  );
  final AcademicYear source, target;
  final List<ComparedConfigurationClass> classes;
  final List<ComparedConfigurationSubject> subjects;
  final List<ComparedConfigurationTerm> terms;
}

final _comparisonControl = RegExp(r'[\p{Cc}\p{Cs}\p{Cf}]', unicode: true);
final _comparisonCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,23}$');
final _comparisonUuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

String _comparisonText(Object? raw, int max, {bool blank = false}) {
  if (raw is! String || raw.length > max ||
      (!blank && raw.trim().isEmpty) || _comparisonControl.hasMatch(raw)) {
    throw _invalid;
  }
  return raw;
}

String _comparisonId(Object? raw) {
  if (raw is! String || raw.length != 36 ||
      _comparisonUuid.stringMatch(raw) != raw ||
      raw == '00000000-0000-0000-0000-000000000000') {
    throw _invalid;
  }
  return raw;
}

void _checkComparisonStatus(
  AcademicConfigurationStatus status, bool source, bool target, bool same,
) {
  if (!source && !target) throw _invalid;
  final expected = !source
      ? AcademicConfigurationStatus.targetOnly
      : !target
      ? AcademicConfigurationStatus.sourceOnly
      : same
      ? AcademicConfigurationStatus.matched
      : AcademicConfigurationStatus.different;
  if (expected != status) throw _invalid;
}

extension AcademicConfigurationComparisonDirectory on SchoolDirectory {
  void _comparisonCurrent(
    SchoolMembership school, AcademicYear source, CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canCompareAcademicConfiguration ||
        source._schoolId != school.id ||
        source._discoveryScope != _academicDiscoveryScope(school) ||
        _session.protectedReadsSuspended ||
        _session.phase != SessionPhase.signedIn) {
      throw _forbidden;
    }
  }

  Future<void> _proveComparison(
    SchoolMembership school, AcademicYear source, CancelToken cancel,
  ) async {
    _comparisonCurrent(school, source, cancel);
    final members = await _readMemberships(
      cancel: cancel, retryUnauthorized: false,
      requireCompleteResponse: true, exactPrivateJson: true,
    );
    _comparisonCurrent(school, source, cancel);
    final exact = members.where((row) => row.id == school.id);
    if (exact.length != 1 || !exact.single.canCompareAcademicConfiguration) {
      throw _forbidden;
    }
  }

  Future<List<AcademicYear>> academicConfigurationTargets(
    SchoolMembership school, AcademicYear source, {required CancelToken cancel}
  ) => _withStaffFollowupTransport(cancel, (request) async {
    await _proveComparison(school, source, request);
    final years = await _read<List<AcademicYear>>(
      '/api/v1/schools/${school.id}/academic-years',
      cancel: request, retryUnauthorized: false,
      requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 512 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final rows = wire._comparisonArray(
          200, () => wire._comparisonYear(source._discoveryScope, school.id),
        );
        wire._end();
        if (rows.map((row) => row.id).toSet().length != rows.length ||
            !rows.any((row) => row.id == source.id)) {
          throw _invalid;
        }
        return List<AcademicYear>.unmodifiable(
          rows.where((row) => row.id != source.id),
        );
      },
    );
    await _proveComparison(school, source, request);
    return years;
  });

  Future<AcademicConfigurationComparison> compareAcademicConfiguration(
    SchoolMembership school, AcademicYear source, AcademicYear target,
    {required CancelToken cancel}
  ) => _withStaffFollowupTransport(cancel, (request) async {
    _comparisonCurrent(school, target, request);
    if (source.id == target.id) throw _invalid;
    await _proveComparison(school, source, request);
    final comparison = await _read<AcademicConfigurationComparison>(
      '/api/v1/schools/${school.id}/academic-years/${source.id}/configuration-comparison',
      query: {'targetYearId': target.id},
      cancel: request, retryUnauthorized: false,
      requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 2000000,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final value = wire._configurationComparison(
          source._discoveryScope, school.id, source.id, target.id,
        );
        wire._end();
        return value;
      },
    );
    await _proveComparison(school, source, request);
    _comparisonCurrent(school, target, request);
    return comparison;
  });
}

extension _AcademicConfigurationWire on _StaffCategoryWire {
  List<T> _comparisonArray<T>(int max, T Function() read) {
    _require(0x5b);
    final rows = <T>[];
    if (!_take(0x5d)) {
      do {
        if (rows.length == max) throw _invalid;
        rows.add(read());
      } while (_take(0x2c));
      _require(0x5d);
    }
    return List<T>.unmodifiable(rows);
  }

  String? _comparisonNullableString() {
    _space();
    if (_wire.startsWith('null', _at)) {
      _at += 4;
      return null;
    }
    return _string();
  }

  Map<String, Object?> _comparisonOptionalObject(
    Set<String> required, Set<String> optional,
  ) {
    _require(0x7b);
    final row = <String, Object?>{};
    if (!_take(0x7d)) {
      do {
        final key = _string();
        if (row.containsKey(key) || (!required.contains(key) &&
            !optional.contains(key))) {
          throw _invalid;
        }
        _require(0x3a);
        row[key] = required.contains(key) ? _string() : _comparisonNullableString();
      } while (_take(0x2c));
      _require(0x7d);
    }
    if (!required.every(row.containsKey)) throw _invalid;
    return row;
  }

  AcademicYear _comparisonYear(_AcademicDiscoveryScope scope, String school) {
    final row = _object(4, (key) => switch (key) {
      'id' || 'label' || 'startsOn' || 'endsOn' => _string(),
      _ => throw _invalid,
    });
    _comparisonId(row['id']);
    _comparisonText(row['label'], 100);
    return AcademicYear._parse(scope, school, row);
  }

  ComparedConfigurationClass _comparisonClass() {
    final row = _object(3, (key) => switch (key) {
      'label' || 'section' || 'status' => _string(),
      _ => throw _invalid,
    });
    final status = AcademicConfigurationStatus._parse(row['status']);
    if (status == AcademicConfigurationStatus.different) throw _invalid;
    return (
      label: _comparisonText(row['label'], 100),
      section: _comparisonText(row['section'], 80, blank: true),
      status: status,
    );
  }

  ComparedConfigurationSubject _comparisonSubject() {
    final row = _comparisonOptionalObject(
      {'code', 'status'}, {'sourceLabel', 'targetLabel'},
    );
    final code = _comparisonText(row['code'], 24);
    if (_comparisonCode.stringMatch(code) != code) throw _invalid;
    final source = row['sourceLabel'] == null
        ? null : _comparisonText(row['sourceLabel'], 100);
    final target = row['targetLabel'] == null
        ? null : _comparisonText(row['targetLabel'], 100);
    final status = AcademicConfigurationStatus._parse(row['status']);
    _checkComparisonStatus(status, source != null, target != null, source == target);
    return (code: code, sourceLabel: source, targetLabel: target, status: status);
  }

  ComparedConfigurationTerm _comparisonTerm() {
    final row = _comparisonOptionalObject(
      {'label', 'status'},
      {'sourceStartsOn', 'sourceEndsOn', 'targetStartsOn', 'targetEndsOn'},
    );
    DateTime? date(String key) => row[key] == null ? null : _date(row, key);
    final a = date('sourceStartsOn'), b = date('sourceEndsOn');
    final c = date('targetStartsOn'), d = date('targetEndsOn');
    bool valid(DateTime? start, DateTime? end) => start == null
        ? end == null : end != null && !end.isBefore(start);
    if (!valid(a, b) || !valid(c, d)) throw _invalid;
    final status = AcademicConfigurationStatus._parse(row['status']);
    _checkComparisonStatus(status, a != null, c != null, a == c && b == d);
    return (
      label: _comparisonText(row['label'], 100),
      sourceStartsOn: a, sourceEndsOn: b, targetStartsOn: c, targetEndsOn: d,
      status: status,
    );
  }

  void _comparisonBounds<T>(
    List<T> rows, int max, int Function(T, T) compare,
    AcademicConfigurationStatus Function(T) status,
  ) {
    var source = 0, target = 0;
    for (var i = 0; i < rows.length; i++) {
      final value = rows[i];
      if (i > 0 && compare(rows[i - 1], value) >= 0) throw _invalid;
      if (status(value) != AcademicConfigurationStatus.targetOnly) source++;
      if (status(value) != AcademicConfigurationStatus.sourceOnly) target++;
      if (source > max || target > max) throw _invalid;
    }
  }

  AcademicConfigurationComparison _configurationComparison(
    _AcademicDiscoveryScope scope, String school, String source, String target,
  ) {
    final row = _object(6, (key) => switch (key) {
      'schoolId' => _string(),
      'source' || 'target' => _comparisonYear(scope, school),
      'classes' => _comparisonArray(800, _comparisonClass),
      'subjects' => _comparisonArray(800, _comparisonSubject),
      'terms' => _comparisonArray(200, _comparisonTerm),
      _ => throw _invalid,
    });
    final left = row['source'] as AcademicYear;
    final right = row['target'] as AcademicYear;
    if (_comparisonId(row['schoolId']) != school ||
        left.id != source || right.id != target || left.id == right.id) {
      throw _forbidden;
    }
    final classes = row['classes'] as List<ComparedConfigurationClass>;
    final subjects = row['subjects'] as List<ComparedConfigurationSubject>;
    final terms = row['terms'] as List<ComparedConfigurationTerm>;
    _comparisonBounds(classes, 400, (a, b) {
      final label = a.label.compareTo(b.label);
      return label != 0 ? label : a.section.compareTo(b.section);
    }, (value) => value.status);
    _comparisonBounds(subjects, 400, (a, b) => a.code.compareTo(b.code),
        (value) => value.status);
    _comparisonBounds(terms, 100, (a, b) => a.label.compareTo(b.label),
        (value) => value.status);
    return AcademicConfigurationComparison._(left, right, classes, subjects, terms);
  }
}
