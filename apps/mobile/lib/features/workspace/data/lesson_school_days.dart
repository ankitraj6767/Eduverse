/// Eligible occurrences by calendar date only, not device time or school
/// closure status. The original exact plan lookup still checks authorization
/// and the current closure context.
final class AssignedLessonDays {
  const AssignedLessonDays._(this._first, this.length);

  final DateTime _first;
  final int length;

  static DateTime _civilDay(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);

  static AssignedLessonDays? within(
    DateTime termStartsOn,
    DateTime termEndsOn,
    int weekday,
  ) {
    if (weekday < DateTime.monday || weekday > DateTime.sunday) return null;
    final start = _civilDay(termStartsOn);
    final end = _civilDay(termEndsOn);
    final first = start.add(Duration(days: (weekday - start.weekday) % 7));
    if (first.isAfter(end)) return null;
    return AssignedLessonDays._(first, end.difference(first).inDays ~/ 7 + 1);
  }

  DateTime at(int index) {
    RangeError.checkValueInInterval(index, 0, length - 1, 'index');
    return _first.add(Duration(days: 7 * index));
  }

  int? indexOf(DateTime value) {
    final days = _civilDay(value).difference(_first).inDays;
    if (days < 0 || days % 7 != 0 || days ~/ 7 >= length) return null;
    return days ~/ 7;
  }
}
