/// An unwired, memory-only time-window guard. This does not obtain trusted
/// time, prove a boot session or authorization, or survive process restart.
library;

/// Identity-only marker for the same observer/boot within one process.
/// An ordinary caller can construct this; it is not device or boot evidence.
final class OfflineAttendanceBootMarker {}

typedef OfflineAttendanceClockSample = ({
  OfflineAttendanceBootMarker boot,
  Duration elapsed,
  DateTime utc,
});

final class OfflineAttendanceClockWindow {
  OfflineAttendanceClockWindow._(this._anchor, this._maximumAge)
    : _last = _anchor;

  /// The caller supplies a conservatively early anchor and an independently
  /// approved maximum age already bounded by the authoritative school-local
  /// day cutoff. Do not derive that policy from the local UTC clock, or use a
  /// newly minted marker to restore an old window. Neither clock input is
  /// currently backed by a trusted observer.
  static OfflineAttendanceClockWindow? start({
    required OfflineAttendanceClockSample? anchor,
    required Duration maximumAge,
  }) {
    if (anchor == null ||
        !_valid(anchor) ||
        maximumAge <= Duration.zero ||
        maximumAge > const Duration(hours: 24)) {
      return null;
    }
    return OfflineAttendanceClockWindow._(anchor, maximumAge);
  }

  final OfflineAttendanceClockSample _anchor;
  final Duration _maximumAge;
  OfflineAttendanceClockSample _last;
  bool _closed = false;

  Duration? _remainingFromUtc(DateTime now) {
    final start = _anchor.utc;
    // Opposite DateTime endpoints can differ by more than the native signed
    // microsecond range. Millisecond subtraction is safe across that range.
    // The coarse guard is deliberately far above the maximum allowed age,
    // so accepted values still use the exact microsecond boundary below.
    if (now.millisecondsSinceEpoch - start.millisecondsSinceEpoch >
        Duration.millisecondsPerDay * 2) {
      return null;
    }
    final age = now.difference(start);
    return age >= _maximumAge ? null : _maximumAge - age;
  }

  static bool _valid(OfflineAttendanceClockSample sample) =>
      !sample.elapsed.isNegative && sample.utc.isUtc;

  /// Whether this observation still permits the window. It uses the same
  /// consuming observation as [remainingAt].
  bool allows(OfflineAttendanceClockSample? sample) =>
      remainingAt(sample) != null;

  /// The smaller remaining budget of the two clocks in this observation.
  /// This is an upper bound for a future adapter, not proof of a trusted
  /// clock, expiry policy, or authorization. Sample again at each boundary.
  /// Use it only to shorten an existing deadline, never to renew or extend it.
  ///
  /// Invalid, regressed, changed-boot, or expired samples permanently close
  /// the window. Expiry is exclusive; repeated identical samples are allowed.
  /// This cannot detect rollback between observations.
  Duration? remainingAt(OfflineAttendanceClockSample? sample) {
    if (_closed) return null;
    if (sample == null ||
        !_valid(sample) ||
        !identical(sample.boot, _anchor.boot) ||
        sample.elapsed < _last.elapsed ||
        sample.utc.isBefore(_last.utc)) {
      return _close();
    }
    final elapsedAge = sample.elapsed - _anchor.elapsed;
    if (elapsedAge >= _maximumAge) return _close();
    final utcRemaining = _remainingFromUtc(sample.utc);
    if (utcRemaining == null) return _close();

    _last = sample;
    final elapsedRemaining = _maximumAge - elapsedAge;
    return utcRemaining < elapsedRemaining ? utcRemaining : elapsedRemaining;
  }

  Duration? _close() {
    _closed = true;
    return null;
  }
}
