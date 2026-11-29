typedef ReleasedCertificateIdentity = ({String id, String reference});

/// Certificates share an official reference namespace within the school.
/// Check only this exact issued page; do not retain prior private rows.
bool releasedCertificatePageHasCoherentIdentity(
  Iterable<ReleasedCertificateIdentity> rows, {
  String? afterId,
}) {
  var previous = afterId;
  final references = <String>{};
  for (final row in rows) {
    if ((previous != null && row.id.compareTo(previous) <= 0) ||
        !references.add(row.reference)) {
      return false;
    }
    previous = row.id;
  }
  return true;
}
