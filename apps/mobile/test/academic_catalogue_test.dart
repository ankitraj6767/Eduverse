import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'academic_browse_test.dart'
    show
        firstClassesPath,
        firstId,
        firstYear,
        membership,
        secondClassesPath,
        secondId,
        secondYear,
        yearsPath;
import 'my_children_test.dart' show membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _firstTerms = '$yearsPath/$firstId/terms';
const _firstSubjects = '$yearsPath/$firstId/subjects';
const _secondSubjects = '$yearsPath/$secondId/subjects';
const _term = {
  'id': '94491fc1-6fa5-4d37-949a-3ca6b8af939a',
  'label': 'Spring term',
  'startsOn': '2028-02-29',
  'endsOn': '2028-06-30',
};
const _subject = {
  'id': 'dc72a4ad-2d28-415f-8d2a-4994501fba18',
  'code': 'MATH-01',
  'label': 'Mathematics',
};

class _Raw extends DirectoryAdapter {
  _Raw(this.raw, super.reply);
  final String? Function(RequestOptions) raw;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final body = raw(request);
    if (body == null) return super.fetch(request, data, cancel);
    requests.add(request);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late Dio dio;
  late SchoolDirectory directory;
  late WorkspaceSession session;
  final school = SchoolMembership.fromJson(membership);
  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> enterYearPicker(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
    await signIn(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Academic years and classes'));
    await tester.pumpAndSettle();
  }

  test(
    'academics.read alone and genuine exact year proof; revalidates every read',
    () async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (
            200,
            [
              revoked
                  ? {
                      ...membership,
                      'permissions': ['students.read'],
                    }
                  : membership,
            ],
          ),
          yearsPath => (200, [firstYear]),
          _firstTerms => (200, [_term]),
          _firstSubjects => (200, [_subject]),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final year = (await directory.academicYears(school)).single;
      await expectLater(
        directory.academicCatalogueTerms(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': ['academics.read'],
          }),
          year,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      final terms = await directory.academicCatalogueTerms(
        school,
        year,
        cancel: CancelToken(),
      );
      expect(terms.single.label, 'Spring term');
      expect(terms.single.startsOn, DateTime.utc(2028, 2, 29));
      final subjects = await directory.academicCatalogueSubjects(
        school,
        year,
        cancel: CancelToken(),
      );
      expect(subjects.single.code, 'MATH-01');
      revoked = true;
      await expectLater(
        directory.academicCatalogueSubjects(
          school,
          year,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: false);
      await expectLater(
        directory.academicCatalogueTerms(school, year, cancel: CancelToken()),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.map((r) => r.path), [
        yearsPath,
        membershipPath,
        _firstTerms,
        membershipPath,
        _firstSubjects,
        membershipPath,
      ]);
      expect(
        adapter.requests
            .where((r) => r.path == _firstTerms || r.path == _firstSubjects)
            .every(
              (r) =>
                  r.method == 'GET' &&
                  !r.followRedirects &&
                  r.queryParameters.isEmpty &&
                  r.headers['Cache-Control'] == 'no-store',
            ),
        isTrue,
      );
    },
  );

  test(
    'exact fields and escaped duplicates; rejects outside year and invalid/duplicate subject',
    () async {
      Object? body;
      String? raw;
      final adapter = _Raw(
        (r) => r.path == _firstTerms || r.path == _firstSubjects ? raw : null,
        (r) => switch (r.path) {
          membershipPath => (200, [membership]),
          yearsPath => (200, [firstYear]),
          _firstTerms || _firstSubjects => (200, body),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final year = (await directory.academicYears(school)).single;
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      body = [
        {..._term, 'startsOn': '2028-02-28'},
      ];
      await expectLater(
        directory.academicCatalogueTerms(school, year, cancel: CancelToken()),
        invalid,
      );
      for (final bad in [
        [
          {..._subject, 'teacherId': 'not in the catalogue'},
        ],
        [
          {..._subject, 'code': 'not normalized'},
        ],
        [_subject, _subject],
        [
          _subject,
          {..._subject, 'id': firstId},
        ],
      ]) {
        body = bad;
        await expectLater(
          directory.academicCatalogueSubjects(
            school,
            year,
            cancel: CancelToken(),
          ),
          invalid,
        );
      }
      raw =
          r'[{"id":"dc72a4ad-2d28-415f-8d2a-4994501fba18","code":"MATH-01","co\u0064e":"MATH-02","label":"Mathematics"}]';
      await expectLater(
        directory.academicCatalogueSubjects(
          school,
          year,
          cancel: CancelToken(),
        ),
        invalid,
      );

      String escape(String value) => value.codeUnits
          .map((unit) => '\\u${unit.toRadixString(16).padLeft(4, '0')}')
          .join();
      final maximumWire =
          '[${List.generate(400, (i) {
            final id = 'dc72a4ad-2d28-415f-8d2a-${i.toString().padLeft(12, '0')}';
            final code = 'ABCDEFGHIJKLMNOPQRSTU${i.toString().padLeft(3, '0')}';
            return '{"${escape('id')}":"${escape(id)}",'
                '"${escape('code')}":"${escape(code)}",'
                '"${escape('label')}":"${escape('界' * 100)}"}';
          }).join(',')}]';
      expect(maximumWire.length, greaterThan(400 * 1024));
      raw = maximumWire;
      expect(
        await directory.academicCatalogueSubjects(
          school,
          year,
          cancel: CancelToken(),
        ),
        hasLength(400),
      );

      raw = '[]'.padRight(512 * 1024 + 1);
      final caller = CancelToken();
      await expectLater(
        directory.academicCatalogueSubjects(school, year, cancel: caller),
        invalid,
      );
      expect(caller.isCancelled, isFalse);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
    },
  );

  testWidgets(
    'terms and subjects load independently only after explicit choice',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [membership]),
          yearsPath => (200, [firstYear]),
          firstClassesPath => (200, []),
          _firstTerms => (200, [_term]),
          _firstSubjects => (200, [_subject]),
          _ => (404, null),
        },
      );
      await enterYearPicker(tester, adapter);
      await tester.tap(find.text('Year One'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.any(
          (r) => r.path == _firstTerms || r.path == _firstSubjects,
        ),
        isFalse,
      );
      await tester.tap(find.text('View academic terms'));
      await tester.pumpAndSettle();
      expect(find.text('Spring term'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(adapter.requests.any((r) => r.path == _firstSubjects), isFalse);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View academic subjects'));
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Code: MATH-01'), findsOneWidget);
      expect(find.text('Spring term'), findsNothing);
      expect(
        adapter.requests.any(
          (r) => r.path.contains('curriculum') || r.method != 'GET',
        ),
        isFalse,
      );
    },
  );

  testWidgets(
    'late prior-year subject result cannot paint the newly selected year',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [membership]),
          yearsPath => (200, [firstYear, secondYear]),
          firstClassesPath || secondClassesPath => (200, []),
          _firstSubjects => pending.future,
          _secondSubjects => (
            200,
            [
              {..._subject, 'code': 'SCI', 'label': 'Second-year science'},
            ],
          ),
          _ => (404, null),
        },
      );
      await enterYearPicker(tester, adapter);
      await tester.tap(find.text('Year One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View academic subjects'));
      await tester.pump();
      for (
        var i = 0;
        i < 25 && adapter.requests.last.path != _firstSubjects;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final held = adapter.requests.last;
      expect(held.path, _firstSubjects);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      expect(held.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Year Two'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View academic subjects'));
      await tester.pumpAndSettle();
      expect(find.text('Second-year science'), findsOneWidget);
      pending.complete((200, [_subject]));
      await tester.pumpAndSettle();
      expect(find.text('Mathematics'), findsNothing);
      expect(find.text('Second-year science'), findsOneWidget);
    },
  );
}
