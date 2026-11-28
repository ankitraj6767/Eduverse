final _hhmm = RegExp(r'^([01][0-9]|2[0-3]):([0-5][0-9])$');
const _maximumOffset = Duration(hours: 18);

/// Recover the supplied schedule's offset from its school civil day, exact
/// wall-clock label and instant. It never consults the device's time zone or
/// claims to validate the school region's IANA rules.
int? conferenceUtcOffsetMinutes(
  DateTime serviceDay,
  String clock,
  DateTime instant,
) {
  if (!serviceDay.isUtc ||
      serviceDay.year < 1900 ||
      serviceDay.year > 9999 ||
      serviceDay !=
          DateTime.utc(serviceDay.year, serviceDay.month, serviceDay.day)) {
    return null;
  }
  final parts = _hhmm.firstMatch(clock);
  if (parts == null || parts.end != clock.length) return null;
  final civil = DateTime.utc(
    serviceDay.year,
    serviceDay.month,
    serviceDay.day,
    int.parse(parts[1]!),
    int.parse(parts[2]!),
  );
  if (instant.isBefore(civil.subtract(_maximumOffset)) ||
      instant.isAfter(civil.add(_maximumOffset))) {
    return null;
  }
  final offset = civil.difference(instant);
  return offset.inMicroseconds % Duration.microsecondsPerMinute == 0
      ? offset.inMinutes
      : null;
}

String conferenceUtcOffsetLabel(int startMinutes, int endMinutes) {
  String show(int minutes) {
    final distance = minutes.abs();
    final hours = (distance ~/ 60).toString().padLeft(2, '0');
    final remainder = (distance % 60).toString().padLeft(2, '0');
    return 'UTC${minutes < 0 ? '-' : '+'}$hours:$remainder';
  }

  return startMinutes == endMinutes
      ? 'School time offset: ${show(startMinutes)}'
      : 'School time offsets: ${show(startMinutes)} at start, ${show(endMinutes)} at end';
}
