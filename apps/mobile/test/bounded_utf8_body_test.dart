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
}
