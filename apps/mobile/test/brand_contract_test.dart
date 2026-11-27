import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/core/api_origin.dart';
import 'package:eduverse_mobile/design_system/edu_brand_palette.dart';
import 'package:eduverse_mobile/features/schools/data/school_repository.dart';
import 'package:eduverse_mobile/features/schools/domain/school_brand.dart';
import 'package:flutter_test/flutter_test.dart';

const profile = {
  'slug': 'oak-grove',
  'displayName': 'Oak Grove',
  'brandColor': '#87461A',
  'timezone': 'Asia/Kolkata',
  'locale': 'en-IN',
};

class TestAdapter implements HttpClientAdapter {
  TestAdapter(this.status, this.body);
  final int status;
  final Object? body;
  late RequestOptions request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final slug = SchoolSlug.tryParse(' Oak-Grove ')!;

  test(
    'accepts normalized official school codes and rejects unusable paths',
    () {
      expect(slug.value, 'oak-grove');
      for (final candidate in [
        '',
        '../admin',
        'a/b',
        'x--y',
        '-x',
        'x%2Fy',
        'a' * 64,
      ]) {
        expect(SchoolSlug.tryParse(candidate), isNull, reason: candidate);
      }
    },
  );

  test('requires a trusted HTTPS origin except for explicit local debug', () {
    expect(
      ApiOrigin.parse(
        'https://api.eduverse.example/',
        allowDevelopmentHttp: false,
      ).host,
      'api.eduverse.example',
    );
    expect(
      ApiOrigin.parse('http://10.0.2.2:8080', allowDevelopmentHttp: true).port,
      8080,
    );
    for (final input in [
      '',
      'http://10.0.2.2',
      'https://x.example/path',
      'https://user@x.example',
      'https://x.example?token=s',
    ]) {
      expect(
        () => ApiOrigin.parse(input, allowDevelopmentHttp: false),
        throwsFormatException,
      );
    }
    expect(
      () =>
          ApiOrigin.parse('http://school.example', allowDevelopmentHttp: true),
      throwsFormatException,
    );
  });

  test(
    'loads the precise backend public contract without issuing auth',
    () async {
      final adapter = TestAdapter(200, profile);
      final dio = Dio(BaseOptions(baseUrl: 'https://api.eduverse.example'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final brand = await DioSchoolRepository(dio).fetchBrand(slug);

      expect(adapter.request.method, 'GET');
      expect(adapter.request.path, '/api/v1/public/schools/oak-grove');
      expect(adapter.request.headers, isNot(contains('Authorization')));
      expect(brand.displayName, 'Oak Grove');
      expect(brand.brandColor, 0xff87461a);
      expect(brand.timezone, 'Asia/Kolkata');
      expect(brand.locale, 'en-IN');
    },
  );

  test(
    'uses only the built-in accent for unusable cosmetic branding',
    () async {
      for (final cosmetic in <Object?, Object?>{
        null: null,
        'malformed': '#unknown',
        'explicit null': null,
        'alpha': '#7787461A',
        'wrong type': 0xff87461a,
        'unsupported representation': {'version': 2, 'seed': '#87461A'},
      }.entries) {
        final payload = Map<String, Object?>.of(profile)..remove('brandColor');
        if (cosmetic.key != null) payload['brandColor'] = cosmetic.value;
        final dio = Dio(BaseOptions(baseUrl: 'https://api.eduverse.example'))
          ..httpClientAdapter = TestAdapter(200, payload);
        addTearDown(dio.close);
        final brand = await DioSchoolRepository(dio).fetchBrand(slug);
        expect(
          brand.brandColor,
          eduDefaultBrandArgb,
          reason: '${cosmetic.key}',
        );
        expect(brand.slug, slug);
        expect(brand.displayName, 'Oak Grove');
        expect(brand.timezone, 'Asia/Kolkata');
        expect(brand.locale, 'en-IN');
      }
    },
  );

  test(
    'maps not found, availability and invalid branding distinctly',
    () async {
      for (final (status, body, expected) in [
        (404, {}, SchoolFailureKind.notFound),
        (503, {}, SchoolFailureKind.unavailable),
        (
          200,
          {...profile, 'slug': '../outside', 'brandColor': null},
          SchoolFailureKind.invalidResponse,
        ),
        (
          200,
          {...profile, 'displayName': '', 'brandColor': null},
          SchoolFailureKind.invalidResponse,
        ),
        (
          200,
          {...profile, 'timezone': ' ', 'brandColor': null},
          SchoolFailureKind.invalidResponse,
        ),
        (
          200,
          {...profile, 'locale': 17, 'brandColor': null},
          SchoolFailureKind.invalidResponse,
        ),
        (
          200,
          {...profile, 'slug': 'other-school', 'brandColor': null},
          SchoolFailureKind.invalidResponse,
        ),
        (200, null, SchoolFailureKind.invalidResponse),
      ]) {
        final dio = Dio(BaseOptions(baseUrl: 'https://api.eduverse.example'))
          ..httpClientAdapter = TestAdapter(status, body);
        addTearDown(dio.close);
        await expectLater(
          DioSchoolRepository(dio).fetchBrand(slug),
          throwsA(isA<SchoolFailure>().having((e) => e.kind, 'kind', expected)),
        );
      }
    },
  );
}
