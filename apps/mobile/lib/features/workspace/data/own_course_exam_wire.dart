import 'dart:convert';

import 'learner_day_timetable_wire.dart' show isCanonicalLearnerTimetableDay;

const maxOwnCourseExamWireBytes = 64 * 1024;
const _maxEntries = 30;
const _invalid = FormatException('Invalid published examination schedule');
final _uuid = RegExp(
  r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
);
final _clock = RegExp(r'(?:[01][0-9]|2[0-3]):[0-5][0-9]');
final _unsafeLine = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]',
);
final _jsonString = RegExp(r'"(?:[^"\\]|\\[\s\S])*"');

final class OwnCourseExam {
  const OwnCourseExam._(
    this._courseId,
    this._id,
    this.title,
    this.examOn,
    this.startsAt,
    this.endsAt,
  );
  final String _courseId;
  final String _id;
  final String title;
  final String examOn;
  final String startsAt;
  final String endsAt;
}

final class OwnCourseExamSchedule {
  const OwnCourseExamSchedule._(
    this._courseId,
    this.fromSchoolDay,
    this.exams,
    this.truncated,
  );
  final String _courseId;
  final String fromSchoolDay;
  final List<OwnCourseExam> exams;
  final bool truncated;

  /// A result check may only use the exact selected row from this schedule.
  String? matchingOwnResultPath(
    String school,
    String course,
    OwnCourseExam selection,
  ) {
    final current = currentMatchFor(selection);
    if (!_matches(_uuid, school) ||
        course != _courseId ||
        current == null ||
        current.title != selection.title ||
        current.examOn != selection.examOn ||
        current.startsAt != selection.startsAt ||
        current.endsAt != selection.endsAt) {
      return null;
    }
    return '/api/v1/schools/$school/my-exams/${current._id}/result';
  }

  /// Only use a just-verified schedule for the current own course. An earlier
  /// row's display fields never act as identity or as a fallback.
  OwnCourseExam? currentMatchFor(OwnCourseExam selection) {
    if (selection._courseId != _courseId) return null;
    for (final exam in exams) {
      if (exam._id == selection._id) return exam;
    }
    return null;
  }
}

bool _matches(RegExp pattern, String value) =>
    pattern.matchAsPrefix(value)?.end == value.length;

/// Reads the closed, bounded response. The directory separately proves the
/// signed-in learner and private transport for the exact school and course.
OwnCourseExamSchedule parseOwnCourseExamSchedule(
  String raw, {
  required String courseId,
  required String subjectLabel,
}) {
  if (raw.length > maxOwnCourseExamWireBytes || !_matches(_uuid, courseId)) {
    throw _invalid;
  }
  final input = _Wire(raw);
  final root = input.object(
    4,
    (key) => switch (key) {
      'courseId' || 'fromSchoolDay' => input.string(),
      'truncated' => input.boolean(),
      'exams' => input.exams(),
      _ => throw _invalid,
    },
  );
  input.finish();
  final from = root['fromSchoolDay'] as String;
  final truncated = root['truncated'] as bool;
  final rows = root['exams'] as List<Map<String, String>>;
  if (root['courseId'] != courseId ||
      !isCanonicalLearnerTimetableDay(from) ||
      (truncated && rows.length != _maxEntries)) {
    throw _invalid;
  }
  final ids = <String>{};
  final exams = <OwnCourseExam>[];
  String? previous;
  for (final row in rows) {
    final id = row['id']!;
    final title = row['title']!;
    final subject = row['subjectLabel']!;
    final day = row['examOn']!;
    final start = row['startsAt']!;
    final end = row['endsAt']!;
    if (!_matches(_uuid, id) ||
        !ids.add(id) ||
        title.trim().isEmpty ||
        title.runes.length > 140 ||
        _unsafeLine.hasMatch(title) ||
        subject != subjectLabel ||
        subject.trim().isEmpty ||
        subject.runes.length > 100 ||
        _unsafeLine.hasMatch(subject) ||
        !isCanonicalLearnerTimetableDay(day) ||
        day.compareTo(from) < 0 ||
        !_matches(_clock, start) ||
        !_matches(_clock, end) ||
        start.compareTo(end) >= 0) {
      throw _invalid;
    }
    final order = '$day $start $id';
    if (previous != null && previous.compareTo(order) >= 0) throw _invalid;
    previous = order;
    exams.add(OwnCourseExam._(courseId, id, title, day, start, end));
  }
  return OwnCourseExamSchedule._(
    courseId,
    from,
    List.unmodifiable(exams),
    truncated,
  );
}

/// Only fixed-depth objects/arrays and known types are decoded. Reject
/// duplicate keys (even escaped aliases); jsonDecode alone overwrites them.
class _Wire {
  _Wire(this._source);
  final String _source;
  int _at = 0;

  Map<String, T> object<T>(int size, T Function(String) value) {
    require(0x7b);
    final result = <String, T>{};
    for (var i = 0; i < size; i++) {
      if (i > 0) require(0x2c);
      final key = string();
      if (result.containsKey(key)) throw _invalid;
      require(0x3a);
      result[key] = value(key);
    }
    require(0x7d);
    return result;
  }

  List<Map<String, String>> exams() {
    require(0x5b);
    final rows = <Map<String, String>>[];
    if (take(0x5d)) return rows;
    do {
      if (rows.length == _maxEntries) throw _invalid;
      rows.add(
        object(
          6,
          (key) => switch (key) {
            'id' ||
            'title' ||
            'subjectLabel' ||
            'examOn' ||
            'startsAt' ||
            'endsAt' => string(),
            _ => throw _invalid,
          },
        ),
      );
    } while (take(0x2c));
    require(0x5d);
    return rows;
  }

  String string() {
    whitespace();
    final match = _jsonString.matchAsPrefix(_source, _at);
    if (match == null) throw _invalid;
    _at = match.end;
    return jsonDecode(match[0]!) as String;
  }

  bool boolean() {
    whitespace();
    if (_source.startsWith('true', _at)) {
      _at += 4;
      return true;
    }
    if (_source.startsWith('false', _at)) {
      _at += 5;
      return false;
    }
    throw _invalid;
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
      final c = _source.codeUnitAt(_at);
      if (c != 0x20 && c != 0x09 && c != 0x0a && c != 0x0d) return;
      _at++;
    }
  }
}
