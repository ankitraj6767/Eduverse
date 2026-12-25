import 'dart:async';

import 'package:eduverse_mobile/features/workspace/data/bounded_utf8_body.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'body failure is reported while subscription cleanup is pending',
    () async {
      final release = Completer<void>();
      final stream = StreamController<List<int>>(
        onCancel: () => release.future,
      );
      var aborts = 0;
      Object? failure;
      final result =
          readBoundedUtf8Body(
            stream.stream,
            maxBytes: 1,
            ensureCurrent: () {},
            abort: () => aborts++,
          ).then<void>(
            (value) => failure = 'Unexpected success',
            onError: (Object error, StackTrace _) => failure = error,
          );
      stream.add([65, 66]);
      try {
        // Drain events without releasing deliberately held subscription cleanup.
        await Future<void>.delayed(Duration.zero);
        expect(release.isCompleted, isFalse);
        expect(failure, isA<FormatException>());
        expect(aborts, 1);
      } finally {
        release.complete();
        await stream.close();
        await result;
      }
    },
  );

  test('silent body cancellation detaches before cleanup and discards partial bytes', () async {
    final cancelled = Completer<Object?>();
    final detached = Completer<void>();
    final release = Completer<void>();
    final stream = StreamController<List<int>>(onCancel: () {
      detached.complete();
      return release.future;
    });
    var current = true, aborts = 0;
    Object? failure;
    String? value;
    final result = readBoundedUtf8Body(stream.stream, maxBytes: 64,
      ensureCurrent: () { if (!current) throw StateError('Owner lost'); },
      abort: () => aborts++, cancellation: cancelled.future,
    ).then<void>((body) => value = body, onError: (Object error, StackTrace _) => failure = error);
    stream.add([65, 66]);
    await Future<void>.delayed(Duration.zero);
    current = false; cancelled.complete(null);
    try {
      await result.timeout(const Duration(seconds: 2));
      await detached.future.timeout(const Duration(seconds: 2));
      expect(release.isCompleted, isFalse);
      expect(failure, isA<StateError>());
      expect(value, isNull);
      expect(aborts, 1);
      stream.add([67, 68]);
      await Future<void>.delayed(Duration.zero);
      expect(value, isNull);
      expect(aborts, 1);
    } finally {
      release.complete(); await stream.close();
    }
  });

  test('later owner cancellation cannot abort a completed body', () async {
    final cancelled = Completer<Object?>();
    var aborts = 0;
    final result = await readBoundedUtf8Body(Stream.value([65]), maxBytes: 1,
      ensureCurrent: () {}, abort: () => aborts++, cancellation: cancelled.future);
    expect(result, 'A');
    cancelled.complete(null);
    await Future<void>.delayed(Duration.zero);
    expect(aborts, 0);
  });
}
