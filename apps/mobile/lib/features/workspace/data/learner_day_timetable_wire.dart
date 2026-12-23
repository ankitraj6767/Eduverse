import 'dart:convert';

const maxLearnerDayTimetableWireBytes = 768 * 1024;
const _maxPeriods = 500;
const _invalid = FormatException('Invalid recorded regular-period projection');

final _dateShape = RegExp(r'[0-9]{4}-[0-9]{2}-[0-9]{2}');
final _uuid = RegExp(
  r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
);
final _subjectCode = RegExp(r'[A-Z0-9][A-Z0-9_-]{0,23}');
final _clock = RegExp(r'(?:[01][0-9]|2[0-3]):[0-5][0-9]');
final _unsafeLabel = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]',
);
final _jsonString = RegExp(r'"(?:[^"\\]|\\[\s\S])*"');

bool _matches(RegExp pattern, String value) =>
    pattern.matchAsPrefix(value)?.end == value.length;

/// Validates a civil-date token without reading any device clock or timezone.
bool isCanonicalLearnerTimetableDay(String value) {
  if (!_matches(_dateShape, value)) return false;
  final y = int.parse(value.substring(0, 4));
  final m = int.parse(value.substring(5, 7));
  final d = int.parse(value.substring(8, 10));
  if (y < 1900) return false;
  final normalized = DateTime.utc(y, m, d);
  return normalized.year == y && normalized.month == m && normalized.day == d;
}

final class LearnerRegularPeriod {
  const LearnerRegularPeriod._(
    this.id,
    this.subjectCode,
    this.subjectLabel,
    this.startsAt,
    this.endsAt,
  );
  final String id;
  final String subjectCode;
  final String subjectLabel;
  final String startsAt;
  final String endsAt;
}

final class LearnerRecordedDay {
  const LearnerRecordedDay._(
    this.schoolId,
    this.on,
    this.yearId,
    this.classId,
    this.termId,
    this.regularPeriods,
  );

  final String schoolId;
  final String on;
  final String yearId;
  final String classId;
  final String termId;
  final List<LearnerRegularPeriod> regularPeriods;
}

/// Decodes the closed C49 projection. The caller must separately prove the
/// active same-school learner relationship and complete private HTTP response.
LearnerRecordedDay parseLearnerRecordedDay(
  String wire, {
  required String schoolId,
  required String on,
}) {
  if (!isCanonicalLearnerTimetableDay(on)) throw _invalid;
  return _parseLearnerRecordedDay(wire,schoolId:schoolId,expectedOn:on);
}

/// Only for the separate server-authoritative Today endpoint. There is no
/// local/default date; the canonical returned civil day is the date at check.
LearnerRecordedDay parseLearnerRecordedToday(String wire,{required String schoolId}) {
  final result=_parseLearnerRecordedDay(wire,schoolId:schoolId);
  const nil='00000000-0000-0000-0000-000000000000';
  if ([result.schoolId,result.yearId,result.classId,result.termId,
      ...result.regularPeriods.map((p)=>p.id)].contains(nil)) {
    throw _invalid;
  }
  return result;
}

LearnerRecordedDay _parseLearnerRecordedDay(String wire,{
  required String schoolId,String? expectedOn,
}) {
  if (wire.length > maxLearnerDayTimetableWireBytes || !_matches(_uuid,schoolId)) {
    throw _invalid;
  }
  final input = _LearnerDayWire(wire);
  final root = input.object(
    6,
    (key) => switch (key) {
      'schoolId' || 'on' || 'yearId' || 'classId' || 'termId' => input.string(),
      'regularPeriods' => input.periods(),
      _ => throw _invalid,
    },
  );
  input.finish();
  final returnedOn=root['on'] as String;
  if (root['schoolId']!=schoolId||!isCanonicalLearnerTimetableDay(returnedOn)||
      (expectedOn!=null&&returnedOn!=expectedOn)) {
    throw _invalid;
  }
  return LearnerRecordedDay._(
    schoolId,
    returnedOn,
    _identifier(root['yearId']),
    _identifier(root['classId']),
    _identifier(root['termId']),
    root['regularPeriods'] as List<LearnerRegularPeriod>,
  );
}

String _identifier(Object? value) {
  if (value is! String || !_matches(_uuid, value)) throw _invalid;
  return value;
}

class _LearnerDayWire {
  _LearnerDayWire(this._source);
  final String _source;
  int _at = 0;

  Map<String, Object> object(int size, Object Function(String) value) {
    require(0x7b);
    final map = <String, Object>{};
    for (var index = 0; index < size; index++) {
      if (index > 0) require(0x2c);
      final name = string();
      if (map.containsKey(name)) throw _invalid;
      require(0x3a);
      map[name] = value(name);
    }
    require(0x7d);
    return map;
  }

  List<LearnerRegularPeriod> periods() {
    require(0x5b);
    final rows = <LearnerRegularPeriod>[];
    final ids = <String>{};
    if (take(0x5d)) return const [];
    do {
      if (rows.length == _maxPeriods) throw _invalid;
      final map = object(
        5,
        (key) => switch (key) {
          'id' ||
          'subjectCode' ||
          'subjectLabel' ||
          'startsAt' ||
          'endsAt' => string(),
          _ => throw _invalid,
        },
      );
      final id = _identifier(map['id']);
      final code = map['subjectCode'] as String;
      final label = map['subjectLabel'] as String;
      final starts = map['startsAt'] as String;
      final ends = map['endsAt'] as String;
      if (!ids.add(id) ||
          !_matches(_subjectCode, code) ||
          label.trim().isEmpty ||
          label.runes.length > 100 ||
          _unsafeLabel.hasMatch(label) ||
          !_matches(_clock, starts) ||
          !_matches(_clock, ends) ||
          starts.compareTo(ends) >= 0) {
        throw _invalid;
      }
      if (rows.isNotEmpty) {
        final prior = rows.last;
        final startOrder = starts.compareTo(prior.startsAt);
        final endOrder = ends.compareTo(prior.endsAt);
        if (startOrder < 0 ||
            (startOrder == 0 &&
                (endOrder < 0 ||
                    (endOrder == 0 && id.compareTo(prior.id) <= 0)))) {
          throw _invalid;
        }
      }
      rows.add(LearnerRegularPeriod._(id, code, label, starts, ends));
    } while (take(0x2c));
    require(0x5d);
    return List.unmodifiable(rows);
  }

  String string() {
    whitespace();
    final match = _jsonString.matchAsPrefix(_source, _at);
    if (match == null) throw _invalid;
    _at = match.end;
    return jsonDecode(match[0]!) as String;
  }

  void finish() {
    whitespace();
    if (_at != _source.length) throw _invalid;
  }

  void require(int token) {
    if (!take(token)) throw _invalid;
  }

  bool take(int token) {
    whitespace();
    if (_at >= _source.length || _source.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void whitespace() {
    while (_at < _source.length) {
      final char = _source.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}
