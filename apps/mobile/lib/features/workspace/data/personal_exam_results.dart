part of 'school_directory.dart';

enum ExamResultStatus {
  scored('Scored'),
  absent('Absent'),
  exempt('Exempt');

  const ExamResultStatus(this.label);
  final String label;
}

class ExamResultSelection {
  const ExamResultSelection._(this._scope, this._examId, this.title);
  final _PersonalExamScope _scope;
  final String _examId;
  final String title;
}

class ReleasedExamResult {
  const ReleasedExamResult._(
    this.version,
    this.status,
    this._points,
    this._maximum,
    this.gradeLabel,
  );

  final int version;
  final ExamResultStatus status;
  final int? _points;
  final int _maximum;
  final String? gradeLabel;

  String? get points => _points == null ? null : _showPoints(_points);
  String get maximumPoints => _showPoints(_maximum);

  /// Percentage of this released exam's points, not a grade or weighted mark.
  String? get percentageOfExamPoints {
    final earned = _points;
    if (status != ExamResultStatus.scored || earned == null) return null;
    // The parser bounds both operands to integer hundredths. Round once,
    // using the same arithmetic and boundary labels as the own Web view.
    final hundredths = (20000 * earned + _maximum) ~/ (2 * _maximum);
    if (hundredths == 0 && earned > 0) return '<0.01%';
    if (hundredths == 10000 && earned < _maximum) return '>99.99%';
    return '${_showPoints(hundredths)}%';
  }
}

String _showPoints(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

// Keep the original decimal token: decoding to a double would turn sufficiently
// small over-precision into a valid-looking score before validation.
final _pointsToken = RegExp(r'^([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$');

int _exactHundredths(String? token) {
  if (token == null || token.length > 32) throw _invalid;
  final match = _pointsToken.firstMatch(token);
  if (match == null || match.end != token.length) throw _invalid;
  final fraction = match[2] ?? '';
  final exponent = match[3] == null ? 0 : int.tryParse(match[3]!);
  if (exponent == null || exponent.abs() > 32) throw _invalid;
  final coefficient = BigInt.parse('${match[1]}$fraction');
  final shift = exponent + 2 - fraction.length;
  final scale = BigInt.from(10).pow(shift.abs());
  if (shift < 0 && coefficient.remainder(scale) != BigInt.zero) throw _invalid;
  final cents = shift < 0 ? coefficient ~/ scale : coefficient * scale;
  if (cents > BigInt.from(99999999)) throw _invalid;
  return cents.toInt();
}

ReleasedExamResult _parseReleasedExamResult(Object? wire) {
  if (wire is! String || wire.length > maxReleasedExamResultBytes) {
    throw _invalid;
  }
  final data = jsonDecode(wire);
  if (data is! Map<String, Object?>) throw _invalid;
  final version = data['version'];
  if (version is! int || version < 1 || version > 9007199254740991) {
    throw _invalid;
  }
  final mark = _parseExamMarkFields(data, _examFieldTokens(wire));
  return ReleasedExamResult._(
    version,
    mark.status,
    mark.points,
    mark.maximum,
    mark.grade,
  );
}

Map<String, String> _examFieldTokens(String wire) {
  // jsonDecode already validated the JSON structure. Scan only top-level
  // field tokens, ignoring quoted text and nested members, for exact operands.
  final tokens = releasedResultJsonToken
      .allMatches(wire)
      .map((m) => m[0]!)
      .toList();
  final fields = <String, String>{};
  var depth = 0;
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (token == '{' || token == '[') {
      depth++;
    } else if (token == '}' || token == ']') {
      depth--;
    } else if (depth == 1 &&
        token.startsWith('"') &&
        i + 2 < tokens.length &&
        tokens[i + 1] == ':') {
      final key = jsonDecode(token) as String;
      if (fields.containsKey(key)) throw _invalid;
      fields[key] = tokens[i + 2];
    }
  }
  return fields;
}

typedef _ExactExamMark = ({
  ExamResultStatus status,
  int? points,
  int maximum,
  String? grade,
});

_ExactExamMark _parseExamMarkFields(
  Map<String, Object?> data,
  Map<String, String> fields,
) {
  final status = switch (data['status']) {
    'SCORED' => ExamResultStatus.scored,
    'ABSENT' => ExamResultStatus.absent,
    'EXEMPT' => ExamResultStatus.exempt,
    _ => throw _invalid,
  };

  final maximum = _exactHundredths(fields['maximumPoints']);
  if (maximum < 1) throw _invalid;
  if (status == ExamResultStatus.scored) {
    final points = _exactHundredths(fields['points']);
    if (points > maximum) throw _invalid;
    final grade = data['gradeLabel'];
    if (grade != null &&
        (grade is! String || grade.trim().isEmpty || grade.length > 24)) {
      throw _invalid;
    }
    return (
      status: status,
      points: points,
      maximum: maximum,
      grade: grade as String?,
    );
  }
  if (data['points'] != null || data['gradeLabel'] != null) throw _invalid;
  return (status: status, points: null, maximum: maximum, grade: null);
}

extension PersonalExamResultsDirectory on SchoolDirectory {
  Future<ReleasedExamResult?> myExamResult(
    SchoolMembership school,
    ExamResultSelection selection, {
    CancelToken? cancel,
  }) async {
    final scope = _personalExamScope(school);
    if (selection._scope != scope) throw _forbidden;
    // A 404 here is loss of the student link. Do not try the result path.
    final student = await myStudent(school, cancel: cancel);
    if (scope != _personalExamScope(school) ||
        student._scope != _studentHomeworkScope(school)) {
      throw _forbidden;
    }
    return _read<ReleasedExamResult?>(
      '/api/v1/schools/${school.id}/my-exams/${selection._examId}/result',
      cancel: cancel,
      rawJsonByteLimit: maxReleasedExamResultBytes,
      requireCompleteResponse: true,
      onNotFound: () => null,
      parse: _parseReleasedExamResult,
    );
  }
}
