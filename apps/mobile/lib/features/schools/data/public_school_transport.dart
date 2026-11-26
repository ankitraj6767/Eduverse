import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api_origin.dart';
import '../domain/school_brand.dart';

final publicSchoolDioProvider = Provider.autoDispose<Dio>((ref) {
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
    return dio;
  } on FormatException {
    throw const SchoolFailure(SchoolFailureKind.configuration);
  }
});
