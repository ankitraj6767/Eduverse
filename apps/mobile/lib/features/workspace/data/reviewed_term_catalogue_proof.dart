import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'reviewed_subject_catalogue_proof.dart';

/// Native framing, not a local source of authority. The authenticated API
/// must still prove the exact current school, grants, scope and immutable save.
abstract final class TermCatalogueProof {
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static final _fingerprint = RegExp(r'^[0-9a-f]{64}$');

  static bool exactId(String value) => value.length == 36 &&
      _uuid.stringMatch(value) == value &&
      value != '00000000-0000-0000-0000-000000000000';
  static bool exactFingerprint(String value) =>
      value.length == 64 && _fingerprint.stringMatch(value) == value;

  static bool _validText(String value) {
    final units = value.codeUnits;
    for (var i = 0; i < units.length; i++) {
      final x = units[i];
      if (x == 0) return false;
      if (x >= 0xD800 && x <= 0xDBFF) {
        if (++i >= units.length || units[i] < 0xDC00 || units[i] > 0xDFFF) {
          return false;
        }
      } else if (x >= 0xDC00 && x <= 0xDFFF) {
        return false;
      }
    }
    return true;
  }

  /// Shared exact bearer correspondence only; the API still authenticates.
  static String bearerBinding(String bearer) => SubjectCatalogueProof.bearerBinding(bearer);
  static String actor(String bearer) => SubjectCatalogueProof.actor(bearer);

  static void _count(BytesBuilder b, int value) {
    final bytes = ByteData(4)..setUint32(0, value, Endian.big);
    b.add(bytes.buffer.asUint8List());
  }

  static void _field(BytesBuilder b, String value) {
    if (!_validText(value)) {throw const FormatException('Invalid proof field');}
    final bytes = utf8.encode(value);
    _count(b, bytes.length);
    b.add(bytes);
  }

  static List<int> _digest(String kind, String actor, String school,
      String source, String target, void Function(BytesBuilder) body) {
    if (actor.trim().isEmpty || actor.length > 255 ||
        ![school, source, target].every(exactId) || source == target) {
      throw const FormatException('Invalid proof scope');
    }
    final out = BytesBuilder(copy: false);
    for (final v in ['eduverse-academic-term-catalogue-plan-v1:$kind',
      actor, school, source, target]) {
      _field(out, v);
    }
    body(out);
    return sha256.convert(out.takeBytes()).bytes;
  }

  static String _hex(List<int> bytes) =>
      bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

  /// Each year is [id, label, startsOn, endsOn]; each term is [id, label, sourceStart, sourceEnd, targetStart, targetEnd].
  static String fingerprint(String actor, String school, List<String> source,
      List<String> target, String day, String timezone, List<List<String>> terms) {
    if (source.length != 4 || target.length != 4 || terms.isEmpty ||
        terms.length > 100 || terms.any((r) => r.length != 6)) {
      throw const FormatException('Invalid catalogue proof');
    }
    return _hex(_digest('review', actor, school, source[0], target[0], (b) {
      _field(b, day);
      _field(b, timezone);
      for (final v in [...source, ...target]) {
        _field(b, v);
      }
      _count(b, terms.length);
      for (final row in terms) {
        for (final v in row) {
          _field(b, v);
        }
      }
      _field(b, 'EMPTY_TARGET_TERM_CATALOGUE');
    }));
  }

  static String _derived(String kind, String actor, String school,
      String source, String target, String a, String b) {
    final bytes = List<int>.of(_digest(kind, actor, school, source, target, (out) {
      _field(out, a);
      _field(out, b);
    }).take(16));
    bytes[6] = (bytes[6] & 15) | 128;
    bytes[8] = (bytes[8] & 63) | 128;
    final h = _hex(bytes);
    return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-'
        '${h.substring(16,20)}-${h.substring(20)}';
  }

  static String operation(String actor, String school, String source,
      String target, String fingerprint) {
    if (!exactFingerprint(fingerprint)) {throw const FormatException('Invalid fingerprint');}
    return _derived('operation', actor, school, source, target, fingerprint, '');
  }

  static String destination(String actor, String school, String source,
      String target, String operation, String sourceTerm) {
    if (!exactId(operation) || !exactId(sourceTerm)) {
      throw const FormatException('Invalid term identity');
    }
    return _derived('destination', actor, school, source, target, operation, sourceTerm);
  }
}
