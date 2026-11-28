import 'package:eduverse_mobile/features/workspace/data/offline_attendance_clock_window.dart';
import 'package:flutter_test/flutter_test.dart';

const _budget = Duration(minutes: 5);

void main() {
  late OfflineAttendanceBootMarker boot;
  late DateTime utc;

  setUp(() {
    boot = OfflineAttendanceBootMarker();
    utc = DateTime.utc(2026, 11, 27, 12);
  });

  OfflineAttendanceClockSample sample(
    int ticks,
    int wall, {
    OfflineAttendanceBootMarker? marker,
  }) => (
    boot: marker ?? boot,
    elapsed: Duration(seconds: ticks),
    utc: utc.add(Duration(seconds: wall)),
  );

  OfflineAttendanceClockWindow window({Duration maximumAge = _budget}) =>
      OfflineAttendanceClockWindow.start(
        anchor: sample(42, 0),
        maximumAge: maximumAge,
      )!;

  test('requires a valid same-process observation and a bounded age', () {
    final localTime = (boot: boot, elapsed: Duration.zero, utc: utc.toLocal());
    expect(
      OfflineAttendanceClockWindow.start(anchor: null, maximumAge: _budget),
      isNull,
    );
    expect(
      OfflineAttendanceClockWindow.start(
        anchor: localTime,
        maximumAge: _budget,
      ),
      isNull,
    );
    expect(
      OfflineAttendanceClockWindow.start(
        anchor: sample(-1, 0),
        maximumAge: _budget,
      ),
      isNull,
    );
    for (final invalid in [
      const Duration(microseconds: -1),
      Duration.zero,
      const Duration(hours: 24, microseconds: 1),
    ]) {
      expect(
        OfflineAttendanceClockWindow.start(
          anchor: sample(42, 0),
          maximumAge: invalid,
        ),
        isNull,
      );
    }
    expect(
      OfflineAttendanceClockWindow.start(
        anchor: sample(42, 0),
        maximumAge: const Duration(hours: 24),
      ),
      isNotNull,
    );
  });

  test('same-boot repeated observation is valid strictly before cutoff', () {
    final age = window();
    expect(age.allows(sample(42, 0)), isTrue);
    expect(age.allows(sample(42, 0)), isTrue);
    expect(age.allows(sample(341, 299)), isTrue);
    expect(age.allows(sample(342, 300)), isFalse);
    expect(age.allows(sample(341, 299)), isFalse);
  });

  test('remaining budget is the smaller exact amount of both clocks', () {
    final age = window();
    expect(age.remainingAt(sample(42, 0)), _budget);
    expect(age.remainingAt(sample(100, 60)), const Duration(seconds: 240));
    expect(age.remainingAt(sample(249, 61)), const Duration(seconds: 93));
    expect(age.remainingAt(sample(249, 61)), const Duration(seconds: 93));
    expect(age.remainingAt(sample(341, 299)), const Duration(seconds: 1));
    expect(age.remainingAt(sample(342, 299)), isNull);
    expect(age.remainingAt(sample(341, 299)), isNull);
  });

  test('remaining budget never leaves an invalid boot or clock open', () {
    final jump = window();
    expect(jump.remainingAt(sample(43, 299)), const Duration(seconds: 1));
    expect(jump.allows(sample(44, 298)), isFalse);
    expect(jump.remainingAt(sample(45, 299)), isNull);
    final another = window();
    expect(
      another.remainingAt(sample(43, 1, marker: OfflineAttendanceBootMarker())),
      isNull,
    );
    expect(another.remainingAt(sample(43, 1)), isNull);
  });

  test('wall-clock lag cannot extend the monotonic deadline', () {
    final age = window();
    expect(age.allows(sample(341, 0)), isTrue);
    expect(age.allows(sample(342, 0)), isFalse);
  });

  test('forward UTC jump only shortens the window and cannot be undone', () {
    final age = window();
    expect(age.allows(sample(43, 299)), isTrue);
    expect(age.allows(sample(44, 300)), isFalse);
    expect(age.allows(sample(45, 299)), isFalse);
  });

  test('huge forward UTC jump cannot wrap age and keep window open', () {
    // Each endpoint is valid. Their difference in microseconds exceeds the
    // native signed integer range.
    const endpointMilliseconds = 8640000000000000;
    final start = DateTime.fromMillisecondsSinceEpoch(
      -endpointMilliseconds,
      isUtc: true,
    );
    final end = DateTime.fromMillisecondsSinceEpoch(
      endpointMilliseconds,
      isUtc: true,
    );
    final age = OfflineAttendanceClockWindow.start(
      anchor: (boot: boot, elapsed: Duration.zero, utc: start),
      maximumAge: _budget,
    )!;
    expect(
      age.allows((boot: boot, elapsed: const Duration(seconds: 1), utc: end)),
      isFalse,
    );
    expect(
      age.allows((boot: boot, elapsed: Duration.zero, utc: start)),
      isFalse,
    );
  });

  test('UTC cutoff keeps microsecond precision across the epoch', () {
    const elapsed = Duration.zero;
    final start = DateTime.fromMicrosecondsSinceEpoch(-1, isUtc: true);
    final age = OfflineAttendanceClockWindow.start(
      anchor: (boot: boot, elapsed: elapsed, utc: start),
      maximumAge: const Duration(microseconds: 2),
    )!;
    for (final observation in [0, 1]) {
      expect(
        age.allows((
          boot: boot,
          elapsed: elapsed,
          utc: DateTime.fromMicrosecondsSinceEpoch(observation, isUtc: true),
        )),
        observation == 0,
      );
    }
  });

  test('monotonic rollback above the original anchor still closes', () {
    final age = window();
    expect(age.allows(sample(55, 20)), isTrue);
    expect(age.allows(sample(54, 21)), isFalse);
    expect(age.allows(sample(56, 22)), isFalse);
  });

  test('UTC rollback above the original anchor still closes', () {
    final age = window();
    expect(age.allows(sample(55, 20)), isTrue);
    expect(age.allows(sample(56, 19)), isFalse);
    expect(age.allows(sample(57, 21)), isFalse);
  });

  test(
    'another boot marker and then the original cannot reopen the window',
    () {
      final age = window();
      expect(age.allows(sample(43, 1)), isTrue);
      expect(
        age.allows(sample(44, 2, marker: OfflineAttendanceBootMarker())),
        isFalse,
      );
      expect(age.allows(sample(45, 3)), isFalse);
    },
  );

  test('missing or local-clock observations close an active window', () {
    final missing = window();
    expect(missing.allows(sample(43, 1)), isTrue);
    expect(missing.allows(null), isFalse);
    expect(missing.allows(sample(44, 2)), isFalse);

    final malformed = window();
    final now = sample(43, 1);
    expect(
      malformed.allows((
        boot: now.boot,
        elapsed: now.elapsed,
        utc: now.utc.toLocal(),
      )),
      isFalse,
    );
    expect(malformed.allows(now), isFalse);
  });
}
