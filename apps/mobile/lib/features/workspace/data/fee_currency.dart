class FeeCurrency {
  const FeeCurrency._(this.code, this.minorDigits);

  final String code;
  final int minorDigits;

  static final _isoCode = RegExp(r'^[A-Z]{3}$');

  static FeeCurrency? tryParse(Object? code, Object? digits) =>
      code is String &&
          _isoCode.stringMatch(code) == code &&
          digits is int &&
          digits >= 0 &&
          digits <= 3
      ? FeeCurrency._(code, digits)
      : null;

  /// The financial API uses exact integers. Keep the code visible and never
  /// convert to floating point, even while formatting.
  String formatMinor(int amountMinor) {
    final scale = switch (minorDigits) {
      0 => 1,
      1 => 10,
      2 => 100,
      _ => 1000,
    };
    final abs = amountMinor.abs();
    final whole = (abs ~/ scale).toString();
    final grouped = whole.replaceAllMapped(
      RegExp(r'\B(?=(?:[0-9]{3})+(?![0-9]))'),
      (_) => ',',
    );
    final fraction = minorDigits == 0
        ? ''
        : '.${(abs % scale).toString().padLeft(minorDigits, '0')}';
    final sign = amountMinor < 0 ? '−' : '';
    return '$code $sign$grouped$fraction';
  }
}
