import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/schools/data/public_academic_programs.dart';
import 'package:eduverse_mobile/features/schools/data/public_school_transport.dart';
import 'package:eduverse_mobile/features/schools/data/school_providers.dart';
import 'package:eduverse_mobile/features/schools/domain/school_brand.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'school_lookup_widget_test.dart' show FakeRepository, brand, search;

const _oak = '/api/v1/public/schools/oak-grove/academic-programs';
const _maple = '/api/v1/public/schools/maple-hill/academic-programs';
const _summary = 'Study music and arts.';
const _blocks = [
  {'kind': 'OVERVIEW', 'heading': 'Our school', 'body': 'Learning together.'},
  {
    'kind': 'PROGRAMS',
    'heading': 'Offerings',
    'items': [
      {'title': 'Arts', 'summary': _summary},
      {'title': 'B.Tech', 'summary': 'Study engineering.'},
    ],
  },
];

Map<String, Object> _page(String slug) => {
  'slug': slug,
  'title': 'Programs at ${slug == 'oak-grove' ? 'Oak' : 'Maple'}',
  'blocks': _blocks,
};

typedef _Wire = ({int status, String body, Map<String, List<String>> headers});
_Wire _reply(Object body, {int status = 200, String cache = 'no-store'}) => (
  status: status,
  body: body is String ? body : jsonEncode(body),
  headers: {
    'content-type': ['application/json;charset=UTF-8'],
    'cache-control': [cache],
  },
);

class _WireAdapter implements HttpClientAdapter {
  _WireAdapter(this.respond);
  final FutureOr<_Wire> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final answer = await respond(options);
    return ResponseBody.fromString(
      answer.body,
      answer.status,
      headers: answer.headers,
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_WireAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump();
}

void main() {
  final slug = SchoolSlug.tryParse('oak-grove')!;
  final invalid = throwsA(
    isA<SchoolFailure>().having(
      (e) => e.kind,
      'kind',
      SchoolFailureKind.invalidResponse,
    ),
  );

  test('exact unauthenticated no-store GET and ordered plain text', () async {
    final wire = _WireAdapter((_) => _reply(_page('oak-grove')));
    final dio = _dio(wire);
    addTearDown(dio.close);
    final page = await DioPublicAcademicProgramsRepository(
      dio,
    ).read(slug, cancelToken: CancelToken());
    expect(page.title, 'Programs at Oak');
    expect(page.blocks.map((b) => b.kind), ['OVERVIEW', 'PROGRAMS']);
    expect(page.blocks.last.items.map((p) => p.title), ['Arts', 'B.Tech']);
    final request = wire.requests.single;
    expect((request.method, request.path), ('GET', _oak));
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')));
    expect(request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')));
    expect(request.queryParameters, isEmpty);
    expect(request.followRedirects, isFalse);
    expect(request.data, isNull);
  });

  test('rejects foreign, private, incomplete and cacheable snapshots', () async {
    for (final reply in [
      _reply(_page('maple-hill')),
      _reply({..._page('oak-grove'), 'draftRevision': 1}),
      _reply({..._page('oak-grove'), 'title': 'contact@example.test'}),
      _reply({..._page('oak-grove'), 'blocks': [_blocks.first]}),
      _reply({..._page('oak-grove'), 'blocks': [_blocks.last, _blocks.last]}),
      _reply(_page('oak-grove'), cache: 'public'),
      _reply(
        '{"slug":"maple-hill","sl\\u0075g":"oak-grove",'
        '"title":"Test","blocks":${jsonEncode(_blocks)}}',
      ),
      (
        status: 200,
        body: jsonEncode(_page('oak-grove')),
        headers: {
          'content-type': ['text/html'],
          'cache-control': ['no-store'],
        },
      ),
      (
        status: 200,
        body: jsonEncode(_page('oak-grove')),
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-store'],
          'content-range': ['bytes 0-10/20'],
        },
      ),
      _reply(jsonEncode(_page('oak-grove')).padRight(32769)),
    ]) {
      final dio = _dio(_WireAdapter((_) => reply));
      addTearDown(dio.close);
      await expectLater(
        DioPublicAcademicProgramsRepository(
          dio,
        ).read(slug, cancelToken: CancelToken()),
        invalid,
      );
    }
  });

  testWidgets('open explicitly, refresh withdrawal, and never retain prior school',
      (tester) async {
    final brands = FakeRepository();
    final pending = Completer<_Wire>();
    var oakCalls = 0;
    final wire = _WireAdapter((request) {
      if (request.path == _oak) {
        return ++oakCalls == 1 ? _reply(_page('oak-grove')) : pending.future;
      }
      if (request.path == _maple) return _reply(_page('maple-hill'));
      return _reply({}, status: 404);
    });
    final dio = _dio(wire);
    addTearDown(dio.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        publicSchoolDioProvider.overrideWithValue(dio),
        schoolRepositoryProvider.overrideWithValue(brands),
      ],
      child: const EduverseApp(initialLocation: '/schools/oak-grove'),
    ));
    brands.responses.single.complete(
      brand('oak-grove', 'Oak Grove School', 0xff87461a),
    );
    await tester.pumpAndSettle();
    expect(wire.requests, isEmpty);
    await _tap(tester, 'Read published academic programs');
    await tester.pumpAndSettle();
    expect(find.text('Programs at Oak'), findsOneWidget);
    expect(find.text(_summary), findsOneWidget);
    await _tap(tester, 'Refresh academic programs');
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('Programs at Oak'), findsNothing);
    expect(find.text(_summary), findsNothing);
    pending.complete(_reply({}, status: 404));
    await tester.pumpAndSettle();
    expect(find.text('Published academic programs are unavailable.'),
        findsOneWidget);
    await _tap(tester, 'Find another school');
    await tester.pumpAndSettle();
    await search(tester, 'maple-hill');
    brands.responses.last.complete(
      brand('maple-hill', 'Maple Hill School', 0xff152d88),
    );
    await tester.pumpAndSettle();
    expect(wire.requests.map((r) => r.path), [_oak, _oak]);
    await _tap(tester, 'Read published academic programs');
    await tester.pumpAndSettle();
    expect(find.text('Programs at Oak'), findsNothing);
    expect(find.text('Programs at Maple'), findsOneWidget);
    expect(wire.requests.map((r) => r.path), [_oak, _oak, _maple]);
  });
}
