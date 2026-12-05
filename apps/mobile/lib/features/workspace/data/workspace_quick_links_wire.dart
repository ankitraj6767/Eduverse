import 'dart:convert';

// The server emits one flat object with one field and no content records.
// Check that envelope before decoding; Map decoding alone drops repeated
// keys, including equivalent escaped keys. Unsupported schema stays hidden.
final _quickLinkEnvelope = RegExp(
  r'^[ \t\r\n]*\{[ \t\r\n]*"links"[ \t\r\n]*:[ \t\r\n]*'
  r'(\[[^\[\]{}]*\])[ \t\r\n]*\}[ \t\r\n]*$',
);
const _existingCodes = {
  'ACADEMIC_SETUP',
  'CURRICULUM',
  'EXAM_CALENDAR',
  'SCHOOL_CALENDAR',
};

/// Only the reviewed staff exam destination has an equivalent mobile mapping.
bool hasPinnedStaffExamSchedule(String body) {
  final envelope = _quickLinkEnvelope.firstMatch(body);
  if (envelope == null || envelope.end != body.length) return false;
  try {
    final links = jsonDecode(envelope.group(1)!);
    if (links is! List<Object?> || links.length > _existingCodes.length) {
      return false;
    }
    final seen = <String>{};
    for (final link in links) {
      if (link is! String ||
          !_existingCodes.contains(link) ||
          !seen.add(link)) {
        return false;
      }
    }
    return seen.contains('EXAM_CALENDAR');
  } on FormatException {
    return false;
  }
}
