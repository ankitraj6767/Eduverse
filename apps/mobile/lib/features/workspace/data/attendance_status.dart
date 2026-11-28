enum AttendanceStatus {
  present('Present'),
  absent('Absent'),
  late('Late'),
  excused('Excused');

  const AttendanceStatus(this.label);
  final String label;
}

/// Tallies one response page only. Missing dates and unreturned records are
/// outside the input and never added to the absent count.
Map<AttendanceStatus, int> attendancePageStatusCounts(
  Iterable<AttendanceStatus> marks,
) {
  final counts = {for (final status in AttendanceStatus.values) status: 0};
  for (final mark in marks) {
    counts[mark] = counts[mark]! + 1;
  }
  return Map.unmodifiable(counts);
}
