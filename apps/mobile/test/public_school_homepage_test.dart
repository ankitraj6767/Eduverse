import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/schools/data/public_school_homepage.dart';
import 'package:eduverse_mobile/features/schools/data/public_school_transport.dart';
import 'package:eduverse_mobile/features/schools/data/school_providers.dart';
import 'package:eduverse_mobile/features/schools/domain/school_brand.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'brand_contract_test.dart' show TestAdapter;
import 'school_lookup_widget_test.dart' show FakeRepository, brand, search;
import 'workspace_directory_test.dart' show DirectoryAdapter;

const _oak = '/api/v1/public/schools/oak-grove/homepage';
const _maple = '/api/v1/public/schools/maple-hill/homepage';
const _published = [
  {
    'kind': 'FAQ',
    'heading': 'Common questions',
    'entries': [
      {'question': 'When is the open day?', 'answer': 'In early October.'},
    ],
  },
  {
    'kind': 'ABOUT',
    'heading': 'About our school',
    'body': 'A school focused on music and the arts.',
  },
  {
    'kind': 'ADMISSIONS',
    'heading': 'Preparing to apply',
    'body': 'Admission forms are available separately.',
  },
];

Object _page(String slug, [List<Object?> blocks = _published]) => {
  'slug': slug,
  'blocks': blocks,
};

Dio _dio() => Dio(BaseOptions(baseUrl: 'https://api.example.test'));

Widget _app(Dio dio, FakeRepository brands) => ProviderScope(
  overrides: [
    publicSchoolDioProvider.overrideWithValue(dio),
    schoolRepositoryProvider.overrideWithValue(brands),
  ],
  child: const EduverseApp(initialLocation: '/schools/oak-grove'),
);

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump();
}

class _RawAdapter extends DirectoryAdapter {
  _RawAdapter(this.body) : super((_) => (500, null));
  final Object body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final headers = {
      Headers.contentTypeHeader: ['application/json'],
    };
    return switch (body) {
      final String text => ResponseBody.fromString(text, 200, headers: headers),
      final List<int> bytes => ResponseBody.fromBytes(
        bytes,
        200,
        headers: headers,
      ),
      _ => throw StateError('Expected a raw synthetic response'),
    };
  }
}

void main() {
  final slug = SchoolSlug.tryParse('oak-grove')!;
  final failure = throwsA(
    isA<SchoolFailure>().having(
      (error) => error.kind,
      'kind',
      SchoolFailureKind.invalidResponse,
    ),
  );

  test(
    'reads only exact anonymous no-store GET and keeps wire order',
    () async {
      final dio = _dio();
      addTearDown(dio.close);
      final adapter = TestAdapter(200, _page('oak-grove'));
      dio.httpClientAdapter = adapter;
      final blocks = await DioPublicSchoolHomepageRepository(
        dio,
      ).read(slug, cancelToken: CancelToken());
      expect(blocks.map((block) => block.kind), [
        PublishedSchoolBlockKind.faq,
        PublishedSchoolBlockKind.about,
        PublishedSchoolBlockKind.admissions,
      ]);
      expect(blocks.first.entries.single.answer, 'In early October.');
      final request = adapter.request;
      expect((request.method, request.path), ('GET', _oak));
      expect(request.headers['Cache-Control'], 'no-store');
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')),
      );
      expect(request.queryParameters, isEmpty);
      expect(request.data, isNull);
      expect(request.followRedirects, isFalse);
    },
  );

  test(
    'rejects foreign scope, unknown/draft fields, text links and block overflow',
    () async {
      final dio = _dio();
      addTearDown(dio.close);
      final repository = DioPublicSchoolHomepageRepository(dio);
      for (final body in [
        _page('maple-hill'),
        {'slug': 'oak-grove', 'blocks': [], 'draft': _published},
        _page('oak-grove', [_published[0], _published[0]]),
        _page('oak-grove', [..._published, _published[0]]),
        _page('oak-grove', [
          {'kind': 'NEWS', 'heading': 'News', 'body': 'News'},
        ]),
        for (final text in [
          '<b>Markup</b>',
          'Visit https://example.test',
          'A\u202dB',
          'X' * 601,
        ])
          _page('oak-grove', [
            {..._published[1], 'body': text},
          ]),
        _page('oak-grove', [
          {..._published[0], 'entries': []},
        ]),
        _page('oak-grove', [
          {
            ..._published[0],
            'entries': List.filled(7, {
              'question': 'When?',
              'answer': 'Later.',
            }),
          },
        ]),
      ]) {
        dio.httpClientAdapter = TestAdapter(200, body);
        await expectLater(
          repository.read(slug, cancelToken: CancelToken()),
          failure,
        );
      }
    },
  );

  test(
    'matches published edge spacing and preserves no-break spaces',
    () async {
      final dio = _dio();
      addTearDown(dio.close);
      dio.httpClientAdapter = TestAdapter(
        200,
        _page('oak-grove', [
          {
            'kind': 'ABOUT',
            'heading': ' \u3000About school\u205f ',
            'body': '\u00a0\u2007\u202f',
          },
        ]),
      );
      final repository = DioPublicSchoolHomepageRepository(dio);
      final result = await repository.read(slug, cancelToken: CancelToken());
      expect(result.single.heading, 'About school');
      expect(result.single.body, '\u00a0\u2007\u202f');
      dio.httpClientAdapter = TestAdapter(
        200,
        _page('oak-grove', [
          {'kind': 'ABOUT', 'heading': 'About', 'body': ' \u3000\u205f '},
        ]),
      );
      await expectLater(
        repository.read(slug, cancelToken: CancelToken()),
        failure,
      );
    },
  );

  test(
    'bounded UTF-8 rejects duplicate keys, including escaped equivalents',
    () async {
      final dio = _dio();
      addTearDown(dio.close);
      final repository = DioPublicSchoolHomepageRepository(dio);
      for (final body in [
        r'{"slug":"maple-hill","sl\u0075g":"oak-grove","blocks":[]}',
        r'{"slug":"oak-grove","blocks":[{"kind":"ABOUT","heading":"One","head\u0069ng":"Two","body":"Text"}]}',
      ]) {
        dio.httpClientAdapter = _RawAdapter(body);
        await expectLater(
          repository.read(slug, cancelToken: CancelToken()),
          failure,
        );
      }
      dio.httpClientAdapter = _RawAdapter([0xff]);
      await expectLater(
        repository.read(slug, cancelToken: CancelToken()),
        failure,
      );
      const valid = '{"blocks":[],"slug":"oak-grove"}';
      dio.httpClientAdapter = _RawAdapter(valid.padRight(32768));
      expect(await repository.read(slug, cancelToken: CancelToken()), isEmpty);
      final overflow = _RawAdapter(valid.padRight(32769));
      dio.httpClientAdapter = overflow;
      await expectLater(
        repository.read(slug, cancelToken: CancelToken()),
        failure,
      );
      expect(overflow.requests.single.cancelToken?.isCancelled, isTrue);
    },
  );

  testWidgets(
    'explicit open then withdrawal refresh hides all stale text and preserves admissions',
    (tester) async {
      final dio = _dio();
      addTearDown(dio.close);
      final brands = FakeRepository();
      final refresh = Completer<(int, Object?)>();
      var requests = 0;
      final wire = DirectoryAdapter((r) {
        if (r.path != _oak) return (404, null);
        return ++requests == 1 ? (200, _page('oak-grove')) : refresh.future;
      });
      dio.httpClientAdapter = wire;
      await tester.pumpWidget(_app(dio, brands));
      brands.responses.single.complete(
        brand('oak-grove', 'Oak Grove School', 0xff87461a),
      );
      await tester.pumpAndSettle();
      expect(wire.requests, isEmpty);
      await _tap(tester, 'Read published school information');
      await tester.pumpAndSettle();
      expect(find.text('In early October.'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Common questions')).dy,
        lessThan(tester.getTopLeft(find.text('About our school')).dy),
      );
      expect(find.text('Browse admission forms'), findsOneWidget);

      await _tap(tester, 'Refresh school information');
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.text('About our school'), findsNothing);
      expect(find.text('In early October.'), findsNothing);
      expect(wire.requests.map((r) => r.path), [_oak, _oak]);
      refresh.complete((200, _page('oak-grove', [])));
      await tester.pumpAndSettle();
      expect(
        find.text('No school information is currently published here.'),
        findsOneWidget,
      );
      expect(find.text('Preparing to apply'), findsNothing);
      expect(find.text('Browse admission forms'), findsOneWidget);
    },
  );

  testWidgets(
    'switch of branded school cancels pending old published information',
    (tester) async {
      final dio = _dio();
      addTearDown(dio.close);
      final brands = FakeRepository();
      final oldWire = Completer<(int, Object?)>();
      final wire = DirectoryAdapter(
        (r) => switch (r.path) {
          _oak => oldWire.future,
          _maple => (
            200,
            _page('maple-hill', [
              {
                'kind': 'ABOUT',
                'heading': 'About Maple Hill',
                'body': 'Our focus is languages.',
              },
            ]),
          ),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = wire;
      await tester.pumpWidget(_app(dio, brands));
      brands.responses.single.complete(
        brand('oak-grove', 'Oak Grove School', 0xff87461a),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'Read published school information');
      await tester.pump(const Duration(milliseconds: 30));
      final first = wire.requests.single;
      expect(first.path, _oak);

      await _tap(tester, 'Find another school');
      await tester.pumpAndSettle();
      expect(first.cancelToken?.isCancelled, isTrue);
      await search(tester, 'maple-hill');
      brands.responses.last.complete(
        brand('maple-hill', 'Maple Hill School', 0xff152d88),
      );
      await tester.pumpAndSettle();
      expect(wire.requests, hasLength(1));
      await _tap(tester, 'Read published school information');
      await tester.pumpAndSettle();
      expect(find.text('About Maple Hill'), findsOneWidget);

      oldWire.complete((200, _page('oak-grove')));
      await tester.pumpAndSettle();
      expect(find.text('About our school'), findsNothing);
      expect(find.text('About Maple Hill'), findsOneWidget);
      expect(wire.requests.map((r) => (r.method, r.path)), [
        ('GET', _oak),
        ('GET', _maple),
      ]);
    },
  );
}
