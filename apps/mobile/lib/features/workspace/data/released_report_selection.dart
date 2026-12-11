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

/// An explicit own or linked-child request for an already reverified report pointer.
/// A different route, including an older server's legacy route, is not a
/// substitute for this exact read.
final class ExactReleasedReportRead {
  const ExactReleasedReportRead._(this.path, this._cursor, this._version);

  final String path;
  final String _cursor;
  final int _version;

  Map<String, String> get headers => {
    'X-Eduverse-Report-Cursor': _cursor,
    'X-Eduverse-Report-Version': _version.toString(),
  };
}

ExactReleasedReportRead exactReleasedReportRead(
  String reportPath,
  ReleasedReportSnapshotKey verified,
) => ExactReleasedReportRead._(
  '$reportPath/exact',
  verified.cursor,
  verified.version,
);

/// Retain an issued page cursor only, never the page's private rows. A later
/// page can be reloaded after Back; the directory still proves its audience.
({C after, int page})? releasedReportReturnPage<C extends Object>(
  C? issuedAfter,
  int page,
) => issuedAfter == null || page <= 1 ? null : (after: issuedAfter, page: page);
