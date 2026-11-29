import 'dart:convert';

const _invalidReportEnvelope = FormatException(
  'Invalid released report envelope',
);

final releasedResultJsonToken = RegExp(
  r'"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:,]|'
  r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null',
);

/// Validate the outer JSON and unique top-level fields before the caller uses
/// them to decide what release this is. Keep raw exam decimals available for
/// the exact-release parser without formatting or rounding them.
(Map<String, Object?>, List<String>) parseReleasedReportEnvelope(String wire) {
  final data = jsonDecode(wire);
  if (data is! Map<String, Object?>) throw _invalidReportEnvelope;
  return (data, _rawExamRows(wire));
}

// The entire body is valid JSON before calling this helper. Extract only the
// direct object entries of the declared root exams array, keeping decimals
// untouched for the shared exam mark parser.
List<String> _rawExamRows(String wire) {
  final tokens = releasedResultJsonToken
      .allMatches(wire)
      .toList(growable: false);
  var depth = 0;
  int? array;
  final fields = <String>{};
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i][0]!;
    if (token == '{' || token == '[') {
      depth++;
    } else if (token == '}' || token == ']') {
      depth--;
    } else if (depth == 1 &&
        token.startsWith('"') &&
        i + 2 < tokens.length &&
        tokens[i + 1][0] == ':') {
      final key = jsonDecode(token) as String;
      if (!fields.add(key)) throw _invalidReportEnvelope;
      if (key == 'exams') {
        if (tokens[i + 2][0] != '[') throw _invalidReportEnvelope;
        array = i + 2;
      }
    }
  }
  if (array == null) throw _invalidReportEnvelope;
  depth = 0;
  final rows = <String>[];
  int? start;
  for (var i = array + 1; i < tokens.length; i++) {
    final part = tokens[i];
    final token = part[0];
    if (depth == 0) {
      if (token == ']') return rows;
      if (token == ',') continue;
      if (token != '{') throw _invalidReportEnvelope;
      start = part.start;
    }
    if (token == '{' || token == '[') {
      depth++;
    } else if (token == '}' || token == ']') {
      depth--;
      if (depth == 0) {
        rows.add(wire.substring(start!, part.end));
        if (rows.length > 100) throw _invalidReportEnvelope;
      }
    }
  }
  throw _invalidReportEnvelope;
}
