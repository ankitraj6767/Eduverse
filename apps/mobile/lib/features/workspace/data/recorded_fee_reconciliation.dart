/// Check consistency within one ledger response, never across fetched pages.
/// Reversed entries are historical evidence and do not contribute to paid.
bool recordedFeePageMatchesBalance({
  required BigInt recordedTotal,
  required Iterable<({BigInt amountMinor, bool reversed})> receipts,
  required bool completeFirstPage,
}) {
  if (recordedTotal.isNegative) return false;
  var active = BigInt.zero;
  for (final receipt in receipts) {
    if (receipt.amountMinor <= BigInt.zero) return false;
    if (!receipt.reversed) active += receipt.amountMinor;
    if (active > recordedTotal) return false;
  }
  return !completeFirstPage || active == recordedTotal;
}

/// Active receipts must carry an explicit null, while reversed receipts must
/// carry the server event instant. The directory supplies its existing
/// strict offset-aware decoder. Use UTC, not the device's calendar, for this
/// instant; the separately reported received-on date is a school date.
DateTime? recordedFeeReversalAt(
  Map<String, Object?> row,
  DateTime Function() readInstant,
) {
  final reversed = row['reversed'];
  if (reversed is! bool ||
      !row.containsKey('reversedAt') ||
      reversed != (row['reversedAt'] != null)) {
    throw const FormatException('Inconsistent recorded fee reversal');
  }
  return reversed ? readInstant().toUtc() : null;
}

/// Match the public reference for this exact receipt. The official writer
/// derives it from the canonical UUID, already validated by the directory.
bool recordedFeeReceiptReferenceMatches(
  String canonicalReceiptId,
  String reference,
) {
  if (canonicalReceiptId.length != 36 || reference.length != 37) return false;
  final compact = canonicalReceiptId.replaceAll('-', '').toUpperCase();
  return reference == 'RCPT-$compact';
}
