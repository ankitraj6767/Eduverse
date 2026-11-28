import 'dart:convert';
import 'dart:typed_data';

/// Collect only an explicitly bounded response body, checking that the
/// async reader's original scope is still current before retaining bytes.
Future<String> readBoundedUtf8Body(
  Stream<List<int>> stream, {
  required int maxBytes,
  required void Function() ensureCurrent,
  required void Function() abort,
}) async {
  final bytes = BytesBuilder();
  try {
    ensureCurrent();
    await for (final chunk in stream) {
      ensureCurrent();
      if (chunk.length > maxBytes - bytes.length) {
        throw const FormatException('Response exceeds bounded UTF-8 body');
      }
      bytes.add(chunk);
    }
    ensureCurrent();
    return utf8.decode(bytes.takeBytes());
  } catch (_) {
    // Cancellation is also needed to abandon the HTTP adapter's upstream
    // pipe, not only this downstream subscription.
    abort();
    rethrow;
  }
}
