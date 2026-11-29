typedef LibraryRecoveryHold = ({
  String edition,
  bool ownScope,
  bool queueState,
  int? rank,
});

/// A ranked own hold proves one is currently recorded for this edition.
/// It does not identify which operation created the hold, and a page without
/// a matching row does not prove there are no holds.
bool currentLibraryHoldOnRecoveryPage(
  String reviewedEdition,
  Iterable<LibraryRecoveryHold> rows,
) => rows.any(
  (row) =>
      row.edition == reviewedEdition &&
      row.ownScope &&
      row.queueState &&
      (row.rank ?? 0) > 0,
);
