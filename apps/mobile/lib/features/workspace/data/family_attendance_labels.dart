/// Family attendance uses date~year UUID; the same year can recur on
/// different dates. Its display label comes from one academic_year join
/// per response, but labels may be renamed between separate reads.
bool familyAttendanceYearLabelsCoherent(
  Iterable<({String yearId, String label})> rows,
) {
  final labels = <String, String>{};
  for (final row in rows) {
    final prior = labels.putIfAbsent(row.yearId, () => row.label);
    if (prior != row.label) return false;
  }
  return true;
}
