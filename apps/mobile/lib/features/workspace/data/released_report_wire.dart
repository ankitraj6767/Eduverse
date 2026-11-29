import 'dart:convert';

const _invalidReportEnvelope = FormatException(
  'Invalid released report envelope',
);

final releasedResultJsonToken = RegExp(
  r'"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:,]|'
  r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null',
);

/// Reject ambiguous field identities before deciding what release this is.
/// A section heading or attendance count is just as exact as the report
/// header; ordinary JSON decoding silently keeps the last duplicate.
/// Keep raw exam decimals available for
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
  int? array;
  // Null scopes are arrays, which have no keys. Use a separate set for each
  // object so the same field remains legal in different attendance rows or
  // sections. The complete JSON grammar has already been checked.
  final scopes = <Set<String>?>[];
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i][0]!;
    if (token == '{') {
      scopes.add(<String>{});
    } else if (token == '[') {
      scopes.add(null);
    } else if (token == '}' || token == ']') {
      scopes.removeLast();
    } else if (token.startsWith('"') &&
        i + 2 < tokens.length &&
        tokens[i + 1][0] == ':') {
      final key = jsonDecode(token) as String;
      if (!scopes.last!.add(key)) throw _invalidReportEnvelope;
      if (scopes.length == 1 && key == 'exams') {
        if (tokens[i + 2][0] != '[') throw _invalidReportEnvelope;
        array = i + 2;
      }
    }
  }
  if (array == null) throw _invalidReportEnvelope;
  var depth = 0;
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
