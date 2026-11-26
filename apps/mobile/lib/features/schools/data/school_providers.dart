import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/school_brand.dart';
import 'public_school_transport.dart';
import 'school_repository.dart';

final schoolRepositoryProvider = Provider.autoDispose<SchoolRepository>(
  (ref) => DioSchoolRepository(ref.watch(publicSchoolDioProvider)),
);

final schoolBrandProvider = FutureProvider.autoDispose
    .family<SchoolBrand, SchoolSlug>((ref, slug) {
      final cancellation = CancelToken();
      ref.onDispose(cancellation.cancel);
      return ref
          .watch(schoolRepositoryProvider)
          .fetchBrand(slug, cancelToken: cancellation);
    }, retry: (_, _) => null);
