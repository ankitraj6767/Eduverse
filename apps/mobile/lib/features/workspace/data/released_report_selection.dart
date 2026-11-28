typedef ReleasedReportSnapshotKey = ({
  String cursor,
  String yearId,
  String termId,
  int version,
  String termLabel,
  String templateLabel,
});

/// A released version names an immutable snapshot. Preserve the exact labels
/// from the selected summary rather than following drift in a reloaded page.
T? findReleasedReportSnapshot<T>(
  Iterable<T> refreshed,
  ReleasedReportSnapshotKey selected,
  ReleasedReportSnapshotKey Function(T) keyOf,
) {
  for (final candidate in refreshed) {
    if (keyOf(candidate) == selected) return candidate;
  }
  return null;
}
