import 'package:dio/dio.dart';

import '../domain/school_brand.dart';

abstract interface class SchoolRepository {
  Future<SchoolBrand> fetchBrand(SchoolSlug slug, {CancelToken? cancelToken});
}

class DioSchoolRepository implements SchoolRepository {
  const DioSchoolRepository(this._dio);

  final Dio _dio;

  @override
  Future<SchoolBrand> fetchBrand(
    SchoolSlug slug, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<Object?>(
        '/api/v1/public/schools/${slug.value}',
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data is! Map<String, Object?>) {
        throw const SchoolFailure(SchoolFailureKind.invalidResponse);
      }
      final brand = SchoolBrand.fromJson(data);
      if (brand.slug != slug) {
        throw const SchoolFailure(SchoolFailureKind.invalidResponse);
      }
      return brand;
    } on FormatException {
      throw const SchoolFailure(SchoolFailureKind.invalidResponse);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) rethrow;
      if (error.response?.statusCode == 404) {
        throw const SchoolFailure(SchoolFailureKind.notFound);
      }
      throw const SchoolFailure(SchoolFailureKind.unavailable);
    }
  }
}
