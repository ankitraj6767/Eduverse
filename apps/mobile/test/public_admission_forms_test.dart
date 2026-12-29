import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/schools/data/public_admission_forms.dart';
import 'package:eduverse_mobile/features/schools/data/public_school_transport.dart';
import 'package:eduverse_mobile/features/schools/data/school_providers.dart';
import 'package:eduverse_mobile/features/schools/domain/school_brand.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'brand_contract_test.dart' show TestAdapter;
import 'school_lookup_widget_test.dart' show FakeRepository, brand, search;

const _base = '/api/v1/public/schools/oak-grove/admission-forms';
const _form = {'formKey': 'grade-one', 'title': 'Grade 1 intake'};
const _question = {
  'key': 'transport',
  'label': 'Do you need transportation?',
  'required': true,
  'options': ['Yes', 'No'],
};
const _detail = {
  ..._form,
  'guidance': 'Contact the admissions office about required records.',
  'questions': [_question],
};

Widget _app(Dio transport, FakeRepository brandRepo, [String? location]) =>
    ProviderScope(
      overrides: [
        publicSchoolDioProvider.overrideWithValue(transport),
        schoolRepositoryProvider.overrideWithValue(brandRepo),
      ],
      child: EduverseApp(initialLocation: location),
    );

Dio _transport() => Dio(
  BaseOptions(baseUrl: 'https://api.eduverse.example', followRedirects: false),
);

Future<void> _wait(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  final slug = SchoolSlug.tryParse('oak-grove')!;
  final key = PublicFormKey.tryParse('grade-one')!;

  test('accepts canonical route keys only', () {
    for (final invalid in [
      '',
      '..',
      'new/path',
      'A-form',
      'a%2Fb',
      'a--b',
      'a\n',
      'b' * 49,
    ]) {
      expect(PublicFormKey.tryParse(invalid), isNull, reason: invalid);
    }
  });

  test(
    'both requests are scoped anonymous GETs with no body or query',
    () async {
      final dio = _transport();
      addTearDown(dio.close);
      final data = DioPublicAdmissionFormsRepository(dio);
      final list = TestAdapter(200, [_form]);
      dio.httpClientAdapter = list;
      expect(
        (await data.list(slug, cancelToken: CancelToken())).single.title,
        'Grade 1 intake',
      );
      expect(list.request.path, _base);

      final detail = TestAdapter(200, _detail);
      dio.httpClientAdapter = detail;
      final result = await data.detail(slug, key, cancelToken: CancelToken());
      expect(detail.request.path, '$_base/grade-one');
      expect(result.questions.single.options, ['Yes', 'No']);
      for (final request in [list.request, detail.request]) {
        expect(request.method, 'GET');
        expect(
          request.headers.keys.map((key) => key.toLowerCase()),
          isNot(contains('authorization')),
        );
        expect(
          request.headers.keys.map((key) => key.toLowerCase()),
          isNot(contains('cookie')),
        );
        expect(request.data, isNull);
        expect(request.queryParameters, isEmpty);
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'rejects duplicate and invalid keys and malformed public detail',
    () async {
      final dio = _transport();
      addTearDown(dio.close);
      final data = DioPublicAdmissionFormsRepository(dio);
      final badReply = isA<SchoolFailure>().having(
        (e) => e.kind,
        'kind',
        SchoolFailureKind.invalidResponse,
      );
      for (final body in [
        [_form, _form],
        [
          {..._form, 'formKey': '../workspace'},
        ],
        List.filled(101, _form),
      ]) {
        dio.httpClientAdapter = TestAdapter(200, body);
        await expectLater(
          data.list(slug, cancelToken: CancelToken()),
          throwsA(badReply),
        );
      }
      for (final body in [
        {..._detail, 'formKey': 'grade-two'},
        {
          ..._detail,
          'questions': [_question, _question],
        },
        {
          ..._detail,
          'questions': [
            {
              ..._question,
              'options': ['Yes', 'Yes'],
            },
          ],
        },
        {
          ..._detail,
          'questions': [
            {..._question, 'required': 'true'},
          ],
        },
      ]) {
        dio.httpClientAdapter = TestAdapter(200, body);
        await expectLater(
          data.detail(slug, key, cancelToken: CancelToken()),
          throwsA(badReply),
        );
      }
    },
  );

  test('keyset pages stay scoped and do not accept legacy or looping pages', () async {
    final dio = _transport();
    addTearDown(dio.close);
    final repository = DioPublicAdmissionFormsRepository(dio);
    final after = PublicFormKey.tryParse('form-100')!;
    final valid = TestAdapter(200, {
      'items': [{'formKey': 'form-101', 'title': 'Later form'}],
      'nextAfter': null,
    });
    dio.httpClientAdapter = valid;
    final page = await repository.page(slug, after: after, cancelToken: CancelToken());
    expect(valid.request.path, _base);
    expect(valid.request.queryParameters, {'pagination': 'keyset', 'after': 'form-100'});
    expect(page.items.single.key.value, 'form-101');
    expect(page.nextAfter, isNull);
    for (final body in <Object>[
      [_form],
      {
        'items': [{..._form, 'formKey': 'form-100'}],
        'nextAfter': null,
      },
      {
        'items': [{..._form, 'formKey': 'form-099'}],
        'nextAfter': null,
      },
      {'items': [], 'nextAfter': 'form-100'},
    ]) {
      dio.httpClientAdapter = TestAdapter(200, body);
      await expectLater(
        repository.page(slug, after: after, cancelToken: CancelToken()),
        throwsA(isA<SchoolFailure>().having(
          (error) => error.kind, 'kind', SchoolFailureKind.invalidResponse,
        )),
      );
    }
  });

  testWidgets('shows a branded read-only preview on a narrow screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 650);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final brandRepo = FakeRepository();
    final dio = _transport();
    addTearDown(dio.close);
    final list = TestAdapter(200, {'items': [_form], 'nextAfter': null});
    dio.httpClientAdapter = list;
    await tester.pumpWidget(_app(dio, brandRepo));
    await search(tester, 'oak-grove');
    expect(find.text('Browse admission forms'), findsNothing);
    brandRepo.responses.single.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    final button = find.text('Browse admission forms');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(list.request.path, _base);
    expect(list.request.queryParameters, {'pagination': 'keyset'});
    expect(find.text('Admission forms'), findsOneWidget);

    final detail = TestAdapter(200, _detail);
    dio.httpClientAdapter = detail;
    await tester.tap(find.text('Grade 1 intake'));
    await tester.pumpAndSettle();
    expect(detail.request.path, '$_base/grade-one');
    expect(find.text('Oak Grove School'), findsOneWidget);
    expect(
      find.text('Read-only preview. Nothing is collected or submitted here.'),
      findsOneWidget,
    );
    expect(find.text('Application guidance'), findsOneWidget);
    await tester.ensureVisible(find.text('• No'));
    expect(find.text('1. Do you need transportation?'), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(Radio<bool>), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('direct links wait for a published school before loading forms', (
    tester,
  ) async {
    final brandRepo = FakeRepository();
    final dio = _transport();
    addTearDown(dio.close);
    final paths = <String>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          paths.add(options.path);
          handler.resolve(
            Response(requestOptions: options, data: [], statusCode: 200),
          );
        },
      ),
    );
    await tester.pumpWidget(
      _app(dio, brandRepo, '/schools/oak-grove/admission-forms/grade-one'),
    );
    await _wait(tester);
    expect(paths, isEmpty);
    brandRepo.responses.single.completeError(
      const SchoolFailure(SchoolFailureKind.notFound),
    );
    await tester.pumpAndSettle();
    expect(paths, isEmpty);
    expect(find.text('School not available'), findsOneWidget);
  });

  testWidgets('a later list retries the exact cursor and preserves it on detail return', (
    tester,
  ) async {
    final brandRepo = FakeRepository();
    final dio = _transport();
    addTearDown(dio.close);
    final queries = <Map<String, dynamic>>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == _base) {
            queries.add(Map.of(options.queryParameters));
            if (queries.length == 1) {
              handler.reject(DioException(
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 503),
                type: DioExceptionType.badResponse,
              ));
              return;
            }
            handler.resolve(Response(
              requestOptions: options,
              data: {'items': [_form], 'nextAfter': null},
              statusCode: 200,
            ));
          } else {
            expect(options.path, '$_base/grade-one');
            expect(options.queryParameters, isEmpty);
            handler.resolve(Response(
              requestOptions: options,
              data: _detail,
              statusCode: 200,
            ));
          }
        },
      ),
    );
    await tester.pumpWidget(
      _app(dio, brandRepo, '/schools/oak-grove/admission-forms?after=form-100'),
    );
    await _wait(tester);
    brandRepo.responses.single.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    expect(find.text('Grade 1 intake'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grade 1 intake'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back to admission forms'));
    await tester.pumpAndSettle();
    expect(find.text('Grade 1 intake'), findsOneWidget);
    expect(queries.length, greaterThanOrEqualTo(2));
    expect(queries, everyElement({'pagination': 'keyset', 'after': 'form-100'}));
  });

  testWidgets('distinguishes an empty list from a withdrawn form', (
    tester,
  ) async {
    final brandRepo = FakeRepository();
    final dio = _transport();
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == _base) {
            handler.resolve(
              Response(
                requestOptions: options,
                data: {'items': [], 'nextAfter': null},
                statusCode: 200,
              ),
            );
          } else {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 404),
                type: DioExceptionType.badResponse,
              ),
            );
          }
        },
      ),
    );
    await tester.pumpWidget(
      _app(dio, brandRepo, '/schools/oak-grove/admission-forms/grade-one'),
    );
    await _wait(tester);
    brandRepo.responses.single.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    expect(find.text('This form is no longer available'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to admission forms'));
    await tester.pumpAndSettle();
    expect(find.text('No published forms'), findsOneWidget);
  });

  testWidgets(
    'leaving a form cancels its pending GET without affecting the list',
    (tester) async {
      final brandRepo = FakeRepository();
      final dio = _transport();
      addTearDown(dio.close);
      CancelToken? detailToken;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path == _base) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  data: {'items': [_form], 'nextAfter': null},
                  statusCode: 200,
                ),
              );
            } else {
              detailToken = options.cancelToken;
              // Leave the request pending until the page releases its provider.
            }
          },
        ),
      );
      await tester.pumpWidget(
        _app(dio, brandRepo, '/schools/oak-grove/admission-forms'),
      );
      await _wait(tester);
      brandRepo.responses.single.complete(
        brand('oak-grove', 'Oak Grove School', 0xff87461a),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grade 1 intake'));
      await _wait(tester);
      expect(find.text('Loading admission form preview'), findsOneWidget);
      expect(detailToken?.isCancelled, isFalse);
      await tester.tap(find.byTooltip('Back to admission forms'));
      await tester.pumpAndSettle();
      expect(detailToken?.isCancelled, isTrue);
      expect(find.text('Grade 1 intake'), findsOneWidget);
      expect(find.text('Loading admission form preview'), findsNothing);
    },
  );
  testWidgets('foreground rechecks school before an exact withdrawn form', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final brandRepo = FakeRepository();
    final dio = _transport();
    addTearDown(dio.close);
    final reads = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(onRequest: (options, handler) {
        reads.add(options);
        if (reads.length == 1) {
          handler.resolve(Response(
            requestOptions: options,
            data: _detail,
            statusCode: 200,
          ));
        } else {
          handler.reject(DioException(
            requestOptions: options,
            response: Response(requestOptions: options, statusCode: 404),
            type: DioExceptionType.badResponse,
          ));
        }
      }),
    );
    await tester.pumpWidget(
      _app(dio, brandRepo, '/schools/oak-grove/admission-forms/grade-one'),
    );
    await _wait(tester);
    brandRepo.responses.single.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    expect(find.text('Grade 1 intake'), findsOneWidget);
    expect(find.text('Open private application'), findsOneWidget);
    expect(reads.length, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _wait(tester);
    expect(brandRepo.responses.length, 2);
    expect(reads.length, 1);
    expect(find.text('Grade 1 intake'), findsNothing);
    expect(find.text('Open private application'), findsNothing);
    brandRepo.responses.last.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    expect(reads.length, 2);
    expect(reads.map((request) => request.path), everyElement('$_base/grade-one'));
    expect(reads.map((request) => request.method), everyElement('GET'));
    expect(find.text('This form is no longer available'), findsOneWidget);
    expect(find.text('Open private application'), findsNothing);
  });

  testWidgets('foreground checks the exact school before loading later forms', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final brandRepo = FakeRepository();
    final dio = _transport();
    addTearDown(dio.close);
    final reads = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(onRequest: (options, handler) {
        reads.add(options);
        handler.resolve(Response(
          requestOptions: options,
          data: {'items': [_form], 'nextAfter': null},
          statusCode: 200,
        ));
      }),
    );
    await tester.pumpWidget(
      _app(dio, brandRepo, '/schools/oak-grove/admission-forms?after=form-100'),
    );
    await _wait(tester);
    brandRepo.responses.single.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    expect(find.text('Grade 1 intake'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _wait(tester);
    expect(reads.length, 1);
    expect(find.text('Grade 1 intake'), findsNothing);
    brandRepo.responses.last.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    expect(reads.length, 2);
    expect(reads.map((request) => request.queryParameters),
        everyElement({'pagination': 'keyset', 'after': 'form-100'}));
    expect(find.text('Grade 1 intake'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _wait(tester);
    expect(reads.length, 2);
    brandRepo.responses.last.completeError(
      const SchoolFailure(SchoolFailureKind.notFound),
    );
    await tester.pumpAndSettle();
    expect(reads.length, 2);
    expect(find.text('School not available'), findsOneWidget);
    expect(find.text('Grade 1 intake'), findsNothing);
  });

}
