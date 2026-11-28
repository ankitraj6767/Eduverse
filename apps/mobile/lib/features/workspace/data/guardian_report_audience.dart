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
