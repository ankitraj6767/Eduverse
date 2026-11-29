/// Exact ID order and uniquely actionable references for one page only.
/// The issued invoice's stored reference is unique per school. Do not
/// case-fold display references, derive them from ID, or retain older pages.
bool issuedInvoicePageHasCoherentIdentity(
  Iterable<({String id, String reference})> page, {
  String? afterId,
}) {
  var previous = afterId;
  final references = <String>{};
  for (final entry in page) {
    if ((previous != null && entry.id.compareTo(previous) <= 0) ||
        !references.add(entry.reference)) {
      return false;
    }
    previous = entry.id;
  }
  return true;
}
