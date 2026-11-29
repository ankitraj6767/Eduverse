/// A weekly timetable is the projection of one academic year. Subjects may
/// recur, but one exact identity has one code/label, and each code identifies
/// only one exact subject. Labels themselves need not be unique.
bool timetableSubjectIdentityIsCoherent(
  Iterable<({String id, String code, String label})> periods,
) {
  final bySubject = <String, (String, String)>{};
  final codeOwners = <String, String>{};
  for (final period in periods) {
    final metadata = (period.code, period.label);
    if (bySubject.putIfAbsent(period.id, () => metadata) != metadata ||
        codeOwners.putIfAbsent(period.code, () => period.id) != period.id) {
      return false;
    }
  }
  return true;
}
