import 'dart:convert';

// Generous for two short ASCII values, including JSON escaping/whitespace.
const verifiedApplicantStatusMaxBytes = 1024;

const _space = r'[ \t\r\n]*';
const _quoted = r'"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"';
final _statusBody = RegExp(
  '$_space\\{$_space($_quoted)$_space:$_space($_quoted)$_space,'
  '$_space($_quoted)$_space:$_space($_quoted)$_space\\}$_space',
);
const _invalidStatusBody = FormatException(
  'Invalid verified status projection',
);

/// Decode only the exact, bounded two-string proof. Generic JSON object
/// decoding collapses repeated keys, even when the key spelling is escaped.
({String outcome, String submittedAt}) decodeVerifiedApplicantStatus(
  Object? wire,
) {
  if (wire is! String || wire.length > verifiedApplicantStatusMaxBytes) {
    throw _invalidStatusBody;
  }
  final match = _statusBody.matchAsPrefix(wire);
  if (match == null || match.end != wire.length) throw _invalidStatusBody;

  String field(int index) => jsonDecode(match[index]!) as String;
  return switch ((field(1), field(3))) {
    ('outcome', 'submittedAt') => (outcome: field(2), submittedAt: field(4)),
    ('submittedAt', 'outcome') => (outcome: field(4), submittedAt: field(2)),
    _ => throw _invalidStatusBody,
  };
}
