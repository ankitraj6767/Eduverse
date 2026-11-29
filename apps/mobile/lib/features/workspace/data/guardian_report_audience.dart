/// Resolve a report-list label from the current linked-child page only.
/// [verifiedFamilyScope] must come from the directory's in-session scope check;
/// this pure part of the rule is not itself proof of guardian authority.
String? verifiedLinkedReportChildName({
  required bool verifiedFamilyScope,
  required String selectedChildId,
  required Iterable<({String id, String displayName})> linkedChildren,
}) {
  if (!verifiedFamilyScope) return null;
  for (final child in linkedChildren) {
    if (child.id == selectedChildId) return child.displayName;
  }
  return null;
}

/// Match an exact in-memory row from the issued child page. Labels, even
/// identical names, cannot select another row. This only allows navigation;
/// the directory must still revalidate the exact child on the source page.
bool canLinkReportFromCurrentChildPage<T extends Object, S extends Object>({
  required bool live,
  required S? issuedScope,
  required S currentScope,
  required Iterable<T> issuedRows,
  required T selected,
}) =>
    live &&
    issuedScope == currentScope &&
    issuedRows.any((row) => identical(row, selected));
