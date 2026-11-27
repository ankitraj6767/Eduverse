import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/school_brand.dart';
import 'public_school_transport.dart';

class PublicFormKey {
  const PublicFormKey._(this.value);
  final String value;

  static final _pattern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
  static PublicFormKey? tryParse(String key) =>
      key.length <= 48 && _pattern.stringMatch(key) == key
      ? PublicFormKey._(key)
      : null;

  @override
  bool operator ==(Object other) =>
      other is PublicFormKey && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

class PublishedAdmissionForm {
  const PublishedAdmissionForm({required this.key, required this.title});
  final PublicFormKey key;
  final String title;

  factory PublishedAdmissionForm._parse(Map<String, Object?> data) {
    final key = PublicFormKey.tryParse(_readText(data['formKey'], 48));
    if (key == null) throw const FormatException('Invalid form key');
    return PublishedAdmissionForm(
      key: key,
      title: _readText(data['title'], 100),
    );
  }
}

class PublicAdmissionQuestion {
  const PublicAdmissionQuestion._({
    required this.key,
    required this.label,
    required this.required,
    required this.options,
  });
  final String key;
  final String label;
  final bool required;
  final List<String> options;
}

class PublicAdmissionForm {
  const PublicAdmissionForm._({
    required this.title,
    required this.guidance,
    required this.questions,
  });

  final String title;
  final String guidance;
  final List<PublicAdmissionQuestion> questions;
}

String _readText(Object? raw, int max, {bool allowEmpty = false}) {
  if (raw is! String ||
      raw.length > max ||
      (!allowEmpty && raw.trim().isEmpty)) {
    throw const FormatException('Invalid published form text');
  }
  return raw;
}

Map<String, Object?> _object(Object? raw) {
  if (raw is! Map<String, Object?>) {
    throw const FormatException('Invalid published form object');
  }
  return raw;
}

List<Object?> _list(Object? raw, int max, {int min = 0}) {
  if (raw is! List<Object?> || raw.length < min || raw.length > max) {
    throw const FormatException('Invalid published form list');
  }
  return raw;
}

abstract interface class PublicAdmissionFormsRepository {
  Future<List<PublishedAdmissionForm>> list(
    SchoolSlug slug, {
    required CancelToken cancelToken,
  });

  Future<PublicAdmissionForm> detail(
    SchoolSlug slug,
    PublicFormKey key, {
    required CancelToken cancelToken,
  });
}

class DioPublicAdmissionFormsRepository
    implements PublicAdmissionFormsRepository {
  const DioPublicAdmissionFormsRepository(this._dio);
  final Dio _dio;
  static final _questionKey = RegExp(r'^[a-z][a-z0-9-]{0,23}$');

  @override
  Future<List<PublishedAdmissionForm>> list(
    SchoolSlug slug, {
    required CancelToken cancelToken,
  }) => _get(
    slug,
    cancelToken,
    parse: (raw) {
      final forms = _list(raw, 100)
          .map((item) => PublishedAdmissionForm._parse(_object(item)))
          .toList(growable: false);
      if (forms.map((form) => form.key).toSet().length != forms.length) {
        throw const FormatException('Duplicate published forms');
      }
      return List.unmodifiable(forms);
    },
  );

  @override
  Future<PublicAdmissionForm> detail(
    SchoolSlug slug,
    PublicFormKey key, {
    required CancelToken cancelToken,
  }) => _get(
    slug,
    cancelToken,
    key: key,
    parse: (raw) {
      final data = _object(raw);
      final summary = PublishedAdmissionForm._parse(data);
      if (summary.key != key) {
        throw const FormatException('Unexpected form key');
      }
      final keys = <String>{};
      final questions = _list(data['questions'], 8).map((entry) {
        final question = _object(entry);
        final id = _readText(question['key'], 24);
        final required = question['required'];
        if (_questionKey.stringMatch(id) != id ||
            !keys.add(id) ||
            required is! bool) {
          throw const FormatException('Invalid published question');
        }
        final options = _list(
          question['options'],
          10,
          min: 2,
        ).map((option) => _readText(option, 60)).toList(growable: false);
        if (options.toSet().length != options.length) {
          throw const FormatException('Duplicate published options');
        }
        return PublicAdmissionQuestion._(
          key: id,
          label: _readText(question['label'], 100),
          required: required,
          options: List.unmodifiable(options),
        );
      });
      return PublicAdmissionForm._(
        title: summary.title,
        guidance: _readText(data['guidance'], 600, allowEmpty: true),
        questions: List.unmodifiable(questions),
      );
    },
  );

  Future<T> _get<T>(
    SchoolSlug slug,
    CancelToken cancelToken, {
    PublicFormKey? key,
    required T Function(Object?) parse,
  }) async {
    final path = '/api/v1/public/schools/${slug.value}/admission-forms';
    try {
      final response = await _dio.get<Object?>(
        key == null ? path : '$path/${key.value}',
        cancelToken: cancelToken,
        options: Options(
          followRedirects: false,
          headers: {'Cache-Control': 'no-store'},
        ),
      );
      return parse(response.data);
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

final publicAdmissionFormsRepositoryProvider =
    Provider.autoDispose<PublicAdmissionFormsRepository>(
      (ref) =>
          DioPublicAdmissionFormsRepository(ref.watch(publicSchoolDioProvider)),
    );

final publishedAdmissionFormsProvider = FutureProvider.autoDispose
    .family<List<PublishedAdmissionForm>, SchoolSlug>((ref, slug) {
      final token = CancelToken();
      ref.onDispose(token.cancel);
      return ref
          .watch(publicAdmissionFormsRepositoryProvider)
          .list(slug, cancelToken: token);
    }, retry: (_, _) => null);

typedef PublicFormScope = ({SchoolSlug slug, PublicFormKey key});

final publicAdmissionFormProvider = FutureProvider.autoDispose
    .family<PublicAdmissionForm, PublicFormScope>((ref, scope) {
      final token = CancelToken();
      ref.onDispose(token.cancel);
      return ref
          .watch(publicAdmissionFormsRepositoryProvider)
          .detail(scope.slug, scope.key, cancelToken: token);
    }, retry: (_, _) => null);
