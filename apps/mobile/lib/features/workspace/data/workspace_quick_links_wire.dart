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

/// Decode the exact ordered server list, not arbitrary URLs or metadata.
List<String> decodeWorkspaceQuickLinks(String body) {
  final envelope = _quickLinkEnvelope.firstMatch(body);
  if (envelope == null || envelope.end != body.length) return const [];
  try {
    final links = jsonDecode(envelope.group(1)!);
    if (links is! List<Object?> || links.length > _existingCodes.length) {
      return const [];
    }
    final seen = <String>{};
    for (final link in links) {
      if (link is! String ||
          !_existingCodes.contains(link) ||
          !seen.add(link)) {
        return const [];
      }
    }
    return List.unmodifiable(seen);
  } on FormatException {
    return const [];
  }
}
