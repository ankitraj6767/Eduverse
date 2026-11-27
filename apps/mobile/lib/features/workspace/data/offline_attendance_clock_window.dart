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

  bool _utcAgeExceeded(DateTime now) {
    final start = _anchor.utc;
    // Opposite DateTime endpoints can differ by more than the native signed
    // microsecond range. Millisecond subtraction is safe across that range.
    // The coarse guard is deliberately far above the maximum allowed age,
    // so accepted values still use the exact microsecond boundary below.
    if (now.millisecondsSinceEpoch - start.millisecondsSinceEpoch >
        Duration.millisecondsPerDay * 2) {
      return true;
    }
    return now.difference(start) >= _maximumAge;
  }

  static bool _valid(OfflineAttendanceClockSample sample) =>
      !sample.elapsed.isNegative && sample.utc.isUtc;

  /// Invalid, regressed, changed-boot, or expired observations permanently
  /// close this window. UTC can shorten the monotonic budget, never extend
  /// it. Expiry at the upper bound is exclusive; repeated identical samples
  /// are allowed. This cannot detect rollback between observations.
  bool allows(OfflineAttendanceClockSample? sample) {
    if (_closed) return false;
    if (sample == null ||
        !_valid(sample) ||
        !identical(sample.boot, _anchor.boot) ||
        sample.elapsed < _last.elapsed ||
        sample.utc.isBefore(_last.utc) ||
        sample.elapsed - _anchor.elapsed >= _maximumAge ||
        _utcAgeExceeded(sample.utc)) {
      _closed = true;
      return false;
    }
    _last = sample;
    return true;
  }
}
