typedef PlacementHistoryIdentity = ({
  String yearId,
  String classId,
  DateTime startsOn,
});

/// In one school's history, a year has at most one placement for the known
/// student, and a class ID belongs to exactly one year. Year windows may
/// overlap and this never interprets them as active enrollment intervals.
bool isConsistentPlacementHistory(Iterable<PlacementHistoryIdentity> history) {
  final years = <String>{};
  final classes = <String>{};
  PlacementHistoryIdentity? previous;
  for (final row in history) {
    if (!years.add(row.yearId) ||
        years.length > 100 ||
        !classes.add(row.classId) ||
        (previous != null &&
            (row.startsOn.isAfter(previous.startsOn) ||
                (row.startsOn == previous.startsOn &&
                    row.yearId.compareTo(previous.yearId) <= 0)))) {
      return false;
    }
    previous = row;
  }
  return true;
}
