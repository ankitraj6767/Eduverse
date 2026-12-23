import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'reviewed_class_catalogue_proof.dart';

/// Correspondence only, never local authorization.
abstract final class ManualTimetableProof {
  static final _nonce = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
  static bool nonce(String value) => value.length == 36 &&
      _nonce.stringMatch(value) == value;
  static bool _text(String value) {
    final units = value.codeUnits;
    for (var i = 0; i < units.length; i++) {
      final v = units[i];
      if (v == 0) return false;
      if (v >= 0xD800 && v <= 0xDBFF) {
        if (++i >= units.length || units[i] < 0xDC00 || units[i] > 0xDFFF) {
          return false;
        }
      } else if (v >= 0xDC00 && v <= 0xDFFF) {
        return false;
      }
    }
    return true;
  }
  static void _frame(BytesBuilder out, String? value) {
    if (value == null) {
      out.add((ByteData(4)..setInt32(0,-1,Endian.big)).buffer.asUint8List());
      return;
    }
    if (!_text(value)) throw const FormatException('Invalid proof text');
    final bytes = utf8.encode(value);
    out.add((ByteData(4)..setInt32(0,bytes.length,Endian.big)).buffer.asUint8List());
    out.add(bytes);
  }
  static BytesBuilder _scope(String domain,String actor,List<String> ids,String operation) {
    if (actor.trim().isEmpty || actor.length > 255 || ids.length != 4 ||
        !ids.every(ClassCatalogueProof.exactId) || !nonce(operation)) {
      throw const FormatException('Invalid proof scope');
    }
    final out = BytesBuilder(copy:false);
    for (final field in [domain,actor,...ids,operation]) {
      _frame(out,field);
    }
    return out;
  }
  static String _hex(List<int> bytes) =>
      bytes.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  static String fingerprint(String actor,List<String> scope,String operation,
      String first,String last,String subject,int weekday,int start,int end,String? room) {
    if (!ClassCatalogueProof.exactId(subject) || weekday < 1 || weekday > 7 ||
        start < 0 || end > 1439 || start >= end || (room != null && room.length > 100)) {
      throw const FormatException('Invalid period proof');
    }
    final out = _scope('eduverse:manual-timetable-review-v1',actor,scope,operation);
    // Native Locale.ROOT is authoritative. If Dart Unicode lowercasing differs,
    // the exact server fingerprint comparison denies confirmation.
    for (final field in [first,last,subject,'$weekday','$start','$end',null,room,room?.toLowerCase()]) {
      _frame(out,field);
    }
    return sha256.convert(out.takeBytes()).toString();
  }
  static String period(String actor,List<String> scope,String operation) {
    final out = _scope('eduverse:manual-timetable-period-v1',actor,scope,operation);
    final bytes = List<int>.of(sha256.convert(out.takeBytes()).bytes.take(16));
    bytes[6]=(bytes[6]&15)|128;
    bytes[8]=(bytes[8]&63)|128;
    final h=_hex(bytes);
    return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-'
        '${h.substring(16,20)}-${h.substring(20)}';
  }
}
