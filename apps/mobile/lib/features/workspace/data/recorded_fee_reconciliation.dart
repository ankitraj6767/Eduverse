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
