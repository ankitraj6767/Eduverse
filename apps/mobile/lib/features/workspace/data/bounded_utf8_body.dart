import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// Collect only an explicitly bounded response body, checking that the
/// async reader's original scope is still current before retaining bytes.
Future<String> readBoundedUtf8Body(
  Stream<List<int>> stream, {
  required int maxBytes,
  required void Function() ensureCurrent,
  required void Function() abort,
  Future<Object?>? cancellation,
}) {
  final bytes = BytesBuilder();
  final result = Completer<String>();
  StreamSubscription<List<int>>? subscription;
  void Function()? forwardCancellation;

  void detach() {
    if (subscription case final active?) {
      unawaited(_detachBoundedBody(active));
      subscription = null;
    }
  }

  void fail(Object error, StackTrace stackTrace) {
    if (result.isCompleted) return;
    forwardCancellation = null;
    bytes.clear();
    // Abort the upstream request, but do not wait for the downstream
    // subscription's cancellation future to report this read's failure.
    // A response pipe can delay that cleanup in its own event loop.
    try {
      abort();
    } catch (_) {
      // Cleanup must not replace the original protected read failure.
    }
    result.completeError(error, stackTrace);
    detach();
  }

  try {
    ensureCurrent();
    if (cancellation != null) {
      // Keep only a detachable callback in the signal's future. On terminal
      // completion it no longer owns the reader, buffer or subscription.
      forwardCancellation = () {
        try {
          ensureCurrent();
          throw StateError('Bounded response cancelled');
        } catch (error, stackTrace) {
          fail(error, stackTrace);
        }
      };
      unawaited(cancellation.then<void>((_) => forwardCancellation?.call(),
        onError: (Object _, StackTrace _) => forwardCancellation?.call()));
    }
    subscription = stream.listen(
      (chunk) {
        if (result.isCompleted) return;
        try {
          ensureCurrent();
          if (chunk.length > maxBytes - bytes.length) {
            throw const FormatException('Response exceeds bounded UTF-8 body');
          }
          bytes.add(chunk);
        } catch (error, stackTrace) {
          fail(error, stackTrace);
        }
      },
      onError: fail,
      onDone: () {
        if (result.isCompleted) return;
        try {
          ensureCurrent();
          final decoded = utf8.decode(bytes.takeBytes());
          forwardCancellation = null;
          subscription = null;
          result.complete(decoded);
        } catch (error, stackTrace) {
          fail(error, stackTrace);
        }
      },
    );
    // A custom stream could complete synchronously during listen.
    if (result.isCompleted) detach();
  } catch (error, stackTrace) {
    fail(error, stackTrace);
  }
  return result.future;
}

Future<void> _detachBoundedBody(
  StreamSubscription<List<int>> subscription,
) async {
  try {
    await subscription.cancel();
  } catch (_) {
    // Upstream abort was already requested; do not replace the original error.
  }
}
