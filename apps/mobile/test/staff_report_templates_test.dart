import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile, Scrollable;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _tile = 'Report card templates';
const _aList = '/api/v1/schools/$schoolId/report-card-templates';
const _bList = '/api/v1/schools/$anotherSchoolId/report-card-templates';
const _onlyRead = ['reports.cards.publish'];
final _a = {
  ...activeMember,
  'permissions': ['reports.cards.template'],
};
final _b = {
  ...otherMember,
  'permissions': ['reports.cards.draft'],
};
final _reader = {...activeMember, 'permissions': _onlyRead};

String _id(int i) => 'dc72a4ad-2d28-415f-8d2a-${i.toString().padLeft(12, '0')}';
Map<String, Object?> _row(int i) => {
  'id': _id(i),
  'key': 'template-$i',
  'label': 'School template $i',
  'version': 2,
};
const _detail = '$_aList/dc72a4ad-2d28-415f-8d2a-000000000001';
Map<String, Object?> _exact() => {
  ..._row(1),
  'sections': [
    {'kind': 'EXAM_RESULTS', 'heading': 'My exam outcomes'},
    {'kind': 'TEACHER_REMARKS', 'heading': 'Progress notes'},
    {'kind': 'ATTENDANCE_SUMMARY', 'heading': 'Attendance record'},
  ],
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
  final a = SchoolMembership.fromJson(_a);
  final b = SchoolMembership.fromJson(_b);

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

  Future<void> open(WidgetTester tester, String school) async {
    await tester.tap(find.text(school));
    await tester.pumpAndSettle();
    final tile = find.text(_tile).hitTestable();
    await tester.scrollUntilVisible(
      tile,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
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
  }

  test(
    'template grant alone, exact catalogue provenance, cursor and fresh server scope',
    () async {
      var revoked = false;

      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? _reader : _a, _b]),

          _aList when r.queryParameters['after'] != null => (200, [_row(16)]),
          _aList => (200, List.generate(15, (i) => _row(i + 1))),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.staffReportTemplates(
          SchoolMembership.fromJson(_reader),
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, isEmpty);
      final page = await directory.staffReportTemplates(
        a,
        cancel: CancelToken(),
      );
      final selection = page.rows.first;
      await expectLater(
        directory.staffReportTemplateSections(
          b,
          selection,
          cancel: CancelToken(),
        ),
        denied,
      );
      await expectLater(
        directory.staffReportTemplates(
          b,
          after: page.next,
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, hasLength(2));
      final sections = await directory.staffReportTemplateSections(
        a,
        selection,
        cancel: CancelToken(),
      );
      expect(sections.map((section) => section.kind.label), [
        'Exam results',
        'Teacher remarks',
        'Attendance summary',
      ]);
      expect(sections.map((section) => section.heading), [
        'My exam outcomes',
        'Progress notes',
        'Attendance record',
      ]);
      final last = await directory.staffReportTemplates(
        a,
        after: page.next,
        cancel: CancelToken(),
      );
      expect(last.rows.single.label, 'School template 16');
      expect(last.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'after': _id(15),
        'limit': 15,
      });
      revoked = true;
      await expectLater(
        directory.staffReportTemplateSections(
          a,
          selection,
          cancel: CancelToken(),
        ),
        denied,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: false);
      await expectLater(
        directory.staffReportTemplateSections(
          a,
          selection,
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(1));
      expect(
        adapter.requests
            .where((r) => r.path == _aList || r.path == _detail)
            .every(
              (r) =>
                  r.method == 'GET' &&
                  !r.followRedirects &&
                  r.headers['Cache-Control'] == 'no-store',
            ),
        isTrue,
      );
    },
  );

  test(
    'strict immutable detail and ordered section kinds, rejecting malformed streams',
    () async {
      String? raw;
      final adapter = _Raw(
        (r) => r.path == _detail ? raw : null,
        (r) => switch (r.path) {
          membershipPath => (200, [_a]),
          _aList => (200, [_row(1)]),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final selection = (await directory.staffReportTemplates(
        a,
        cancel: CancelToken(),
      )).rows.single;
      final valid = jsonEncode(_exact());
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      for (final candidate in [
        jsonEncode({..._exact(), 'version': 3}),
        jsonEncode({..._exact(), 'id': _id(2)}),
        jsonEncode({..._exact(), 'student': 'not permitted'}),
        jsonEncode({..._exact(), 'sections': []}),
        valid.replaceFirst('EXAM_RESULTS', 'STUDENT_NAME'),
        valid.replaceFirst('EXAM_RESULTS', 'TEACHER_REMARKS'),
        valid.replaceFirst('My exam outcomes', 'a' * 91),
        valid.replaceFirst('My exam outcomes', r'first\u202Esecond'),
        valid.replaceFirst('"heading":', r'"head\u0069ng":"Old","heading":'),
        valid.padRight(48 * 1024 + 1),
      ]) {
        raw = candidate;
        final caller = CancelToken();
        await expectLater(
          directory.staffReportTemplateSections(a, selection, cancel: caller),
          invalid,
        );
        expect(caller.isCancelled, isFalse);
      }
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
      raw = valid;
      expect(
        (await directory.staffReportTemplateSections(
          a,
          selection,
          cancel: CancelToken(),
        )).map((section) => section.heading),
        ['My exam outcomes', 'Progress notes', 'Attendance record'],
      );
    },
  );

  testWidgets(
    'read-only staff view shows no old headings on current revocation',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? _reader : _a]),
          _aList => (200, [_row(1)]),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      expect(find.text('Version 2'), findsOneWidget);
      expect(adapter.requests.any((r) => r.path == _detail), isFalse);
      await tester.tap(find.text('School template 1'));
      await tester.pumpAndSettle();
      expect(find.text('Exam results'), findsOneWidget);
      expect(find.text('My exam outcomes'), findsOneWidget);
      expect(find.text('Edit template'), findsNothing);
      revoked = true;
      await tester.tap(find.text('Refresh template sections'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('My exam outcomes'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(1));
    },
  );

  testWidgets('Back restores the exact template catalogue page', (
    tester,
  ) async {
    final first = List.generate(15, (i) => _row(i + 1));
    final laterDetail = '$_aList/${_id(16)}';
    const back = 'Back to report card templates';
    var returned = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        membershipPath => (200, [_a]),
        _aList when r.queryParameters['after'] == _id(15) => (
          200,
          returned ? [_row(17)] : [_row(16), _row(17)],
        ),
        _aList when r.queryParameters['after'] == null => (200, first),
        _detail => (200, _exact()),
        _ when r.path == laterDetail => (
          200,
          {..._exact(), ..._row(16)},
        ),
        _ => (404, null),
      },
    );
    Future<void> choose(String label) async {
      final tile = find.text(label).hitTestable();
      await tester.scrollUntilVisible(
        tile,
        145,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }

    void expectReads(int from, String path, Map<String, Object> query) {
      final reads = adapter.requests.skip(from).toList();
      expect(reads.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', path),
      ]);
      expect(reads.last.queryParameters, query);
      expect(reads.every((r) => r.data == null), isTrue);
    }

    await mount(tester, adapter);
    await open(tester, 'Oak Grove');
    var from = adapter.requests.length;
    await choose('School template 1');
    expect(find.text('My exam outcomes'), findsOneWidget);
    expectReads(from, _detail, {});
    from = adapter.requests.length;
    await tester.tap(find.text(back));
    await tester.pumpAndSettle();
    expectReads(from, _aList, {'limit': 15});
    expect(find.text('Return to first page'), findsNothing);
    final oldTile = tester.widget<ListTile>(
      find.ancestor(
        of: find.text('School template 1'),
        matching: find.byType(ListTile),
      ),
    );
    final oldTap = oldTile.onTap!;

    from = adapter.requests.length;
    await choose('Next page');
    expectReads(from, _aList, {'limit': 15, 'after': _id(15)});
    expect(find.text('School template 16'), findsOneWidget);
    expect(find.text('School template 1'), findsNothing);

    final beforeStaleTap = adapter.requests.length;
    oldTap();
    await tester.pumpAndSettle();
    expect(adapter.requests, hasLength(beforeStaleTap));
    expect(find.text('School template 16'), findsOneWidget);
    expect(find.text(back), findsNothing);

    from = adapter.requests.length;
    await choose('School template 16');
    expect(find.text('My exam outcomes'), findsOneWidget);
    expectReads(from, laterDetail, {});
    expect(find.text(back), findsOneWidget);

    returned = true;
    from = adapter.requests.length;
    await tester.tap(find.text(back));
    await tester.pumpAndSettle();
    expectReads(from, _aList, {'limit': 15, 'after': _id(15)});
    expect(find.text('School template 17'), findsOneWidget);
    expect(find.text('School template 16'), findsNothing);
    expect(find.text('School template 1'), findsNothing);
    expect(find.text('My exam outcomes'), findsNothing);
    expect(find.text('Return to first page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('role loss on Back never falls back to page one', (
    tester,
  ) async {
    var revoked = false;
    final laterDetail = '$_aList/${_id(16)}';
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        membershipPath => (200, [revoked ? _reader : _a, _b]),
        _aList when r.queryParameters['after'] == _id(15) => (200, [_row(16)]),
        _aList => (200, List.generate(15, (i) => _row(i + 1))),
        _ when r.path == laterDetail => (200, {..._exact(), ..._row(16)}),
        _ => (404, null),
      },
    );
    await mount(tester, adapter);
    await open(tester, 'Oak Grove');
    final next = find.text('Next page').hitTestable();
    await tester.scrollUntilVisible(
      next,
      145,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(next);
    await tester.pumpAndSettle();
    await tester.tap(find.text('School template 16'));
    await tester.pumpAndSettle();
    expect(find.text('My exam outcomes'), findsOneWidget);

    revoked = true;
    final before = adapter.requests.length;
    await tester.tap(find.text('Back to report card templates'));
    await tester.pumpAndSettle();
    expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
      ('GET', membershipPath),
    ]);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('School template 16'), findsNothing);
    expect(find.text('School template 1'), findsNothing);
    expect(find.text('My exam outcomes'), findsNothing);
    expect(find.text('Return to first page'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'changing school while exact detail awaits cancels and ignores late headings',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a, _b]),
          _aList => (200, [_row(1)]),
          _detail => pending.future,
          _bList => (200, [_row(7)]),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.tap(find.text('School template 1'));
      await tester.pump();
      for (var i = 0; i < 25 && adapter.requests.last.path != _detail; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final held = adapter.requests.last;
      expect(held.path, _detail);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      expect(held.cancelToken?.isCancelled, isTrue);
      await open(tester, 'Cedar Creek');
      pending.complete((200, _exact()));
      await tester.pumpAndSettle();
      expect(find.text('School template 7'), findsOneWidget);
      expect(find.text('My exam outcomes'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith(_bList))
            .map((r) => r.path),
        [_bList],
      );
    },
  );
}
