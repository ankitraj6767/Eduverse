import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_origin.dart';
import '../domain/school_brand.dart';
import 'school_repository.dart';

final schoolRepositoryProvider = Provider.autoDispose<SchoolRepository>((ref) {
  try {
    final api = ApiOrigin.parse(
      const String.fromEnvironment('EDU_API_ORIGIN'),
      allowDevelopmentHttp: kDebugMode,
    );
    final dio = Dio(
      BaseOptions(
        baseUrl: api.toString(),
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
        followRedirects: false,
        headers: {'Accept': 'application/json'},
      ),
    );
    ref.onDispose(() => dio.close(force: true));
    return DioSchoolRepository(dio);
  } on FormatException {
    throw const SchoolFailure(SchoolFailureKind.configuration);
  }
});

final schoolBrandProvider = FutureProvider.autoDispose
    .family<SchoolBrand, SchoolSlug>((ref, slug) {
      final cancellation = CancelToken();
      ref.onDispose(cancellation.cancel);
      return ref
          .watch(schoolRepositoryProvider)
          .fetchBrand(slug, cancelToken: cancellation);
    }, retry: (_, _) => null);
