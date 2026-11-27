import '../../../design_system/edu_brand_palette.dart';

class SchoolSlug {
  const SchoolSlug._(this.value);

  static final _pattern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
  final String value;

  static SchoolSlug? tryParse(String input) {
    final value = input.trim().toLowerCase();
    return value.length <= 63 && _pattern.hasMatch(value)
        ? SchoolSlug._(value)
        : null;
  }

  @override
  bool operator ==(Object other) => other is SchoolSlug && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

class SchoolBrand {
  const SchoolBrand({
    required this.slug,
    required this.displayName,
    required this.brandColor,
    required this.timezone,
    required this.locale,
  });

  final SchoolSlug slug;
  final String displayName;
  final int brandColor;
  final String timezone;
  final String locale;

  static final _hex = RegExp(r'^#[0-9a-fA-F]{6}$');

  factory SchoolBrand.fromJson(Map<String, Object?> json) {
    String read(String key, int maxLength) {
      final value = json[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > maxLength) {
        throw FormatException('Invalid school brand field: $key');
      }
      return value;
    }

    final slug = SchoolSlug.tryParse(read('slug', 63));
    if (slug == null) {
      throw const FormatException('Invalid school identifier');
    }

    // Accent color is decorative only. Never substitute identity or reuse the
    // color of a different school when this client's format is unsupported.
    final color = json['brandColor'];
    final argb = color is String && color.length == 7 && _hex.hasMatch(color)
        ? 0xff000000 | int.parse(color.substring(1), radix: 16)
        : eduDefaultBrandArgb;

    return SchoolBrand(
      slug: slug,
      displayName: read('displayName', 160),
      brandColor: argb,
      timezone: read('timezone', 64),
      locale: read('locale', 35),
    );
  }
}

enum SchoolFailureKind { notFound, unavailable, invalidResponse, configuration }

class SchoolFailure implements Exception {
  const SchoolFailure(this.kind);
  final SchoolFailureKind kind;
}
