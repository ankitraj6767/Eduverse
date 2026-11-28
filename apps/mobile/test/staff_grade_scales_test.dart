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
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _tile = 'Exam grading scales';
const _aList = '/api/v1/schools/$schoolId/exam-grading-scales';
const _bList = '/api/v1/schools/$anotherSchoolId/exam-grading-scales';
const _onlyRead = ['exams.read'];
final _a = {
  ...activeMember,
  'permissions': ['exams.manage'],
};
final _b = {
  ...otherMember,
  'permissions': ['exams.manage'],
};
final _reader = {...activeMember, 'permissions': _onlyRead};

String _id(int i) => 'dc72a4ad-2d28-415f-8d2a-${i.toString().padLeft(12, '0')}';
Map<String, Object?> _row(int i) => {
  'id': _id(i),
  'key': 'scale-$i',
  'label': 'School scale $i',
  'version': 2,
};
const _detail = '$_aList/dc72a4ad-2d28-415f-8d2a-000000000001';
Map<String, Object?> _exact() => {
  ..._row(1),
  'bands': [
    {'minimumPercent': 90.01, 'gradeLabel': 'Distinction'},
    {'minimumPercent': 33.5, 'gradeLabel': 'Pass'},
    {'minimumPercent': 0, 'gradeLabel': 'Below pass'},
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
    'management alone, exact catalogue provenance, cursor and fresh server scope',
    () async {
      var revoked = false;
      var disabled = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? _reader : _a, _b]),
          _aList when disabled => (403, null),
          _aList when r.queryParameters['after'] != null => (200, [_row(16)]),
          _aList => (200, List.generate(15, (i) => _row(i + 1))),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.staffGradeScales(
          SchoolMembership.fromJson(_reader),
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, isEmpty);
      final page = await directory.staffGradeScales(a, cancel: CancelToken());
      final selection = page.rows.first;
      await expectLater(
        directory.staffGradeScaleBands(b, selection, cancel: CancelToken()),
        denied,
      );
      await expectLater(
        directory.staffGradeScales(b, after: page.next, cancel: CancelToken()),
        denied,
      );
      expect(adapter.requests, hasLength(2));
      final bands = await directory.staffGradeScaleBands(
        a,
        selection,
        cancel: CancelToken(),
      );
      expect(bands.map((band) => band.minimumPercent), [
        '90.01%',
        '33.5%',
        '0%',
      ]);
      final last = await directory.staffGradeScales(
        a,
        after: page.next,
        cancel: CancelToken(),
      );
      expect(last.rows.single.label, 'School scale 16');
      expect(last.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'after': _id(15),
        'limit': 15,
      });
      disabled = true;
      await expectLater(
        directory.staffGradeScales(a, cancel: CancelToken()),
        denied,
      );
      revoked = true;
      await expectLater(
        directory.staffGradeScaleBands(a, selection, cancel: CancelToken()),
        denied,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: false);
      await expectLater(
        directory.staffGradeScaleBands(a, selection, cancel: CancelToken()),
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
    'strict immutable detail and finite exact fixed precision; malformed streams fail closed',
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
      final selection = (await directory.staffGradeScales(
        a,
        cancel: CancelToken(),
      )).rows.single;
      final valid = jsonEncode(_exact());
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      for (final candidate in [
        jsonEncode({..._exact(), 'version': 3}),
        jsonEncode({..._exact(), 'id': _id(2)}),
        jsonEncode({..._exact(), 'student': 'not permitted'}),
        valid.replaceFirst('90.01', '1e2'),
        valid.replaceFirst('90.01', '90. 01'),
        valid.replaceFirst('90.01', '90.001'),
        valid.replaceFirst('90.01', '100.01'),
        valid.replaceFirst('90.01', '33.50'),
        valid.replaceFirst('"minimumPercent":0', '"minimumPercent":1'),
        valid.replaceFirst(
          '"gradeLabel":',
          r'"grade\u004cabel":"Old","gradeLabel":',
        ),
        valid.padRight(48 * 1024 + 1),
      ]) {
        raw = candidate;
        final caller = CancelToken();
        await expectLater(
          directory.staffGradeScaleBands(a, selection, cancel: caller),
          invalid,
        );
        expect(caller.isCancelled, isFalse);
      }
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
      raw = valid.replaceFirst('90.01', '100.00').replaceFirst('33.5', '0.01');
      expect(
        (await directory.staffGradeScaleBands(
          a,
          selection,
          cancel: CancelToken(),
        )).map((band) => band.minimumPercent),
        ['100%', '0.01%', '0%'],
      );
    },
  );

  testWidgets(
    'read-only staff view recovers no cached thresholds on current revocation',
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
      await tester.tap(find.text('School scale 1'));
      await tester.pumpAndSettle();
      expect(find.text('Minimum: 90.01%'), findsOneWidget);
      expect(find.text('Distinction'), findsOneWidget);
      expect(find.text('Edit grading scale'), findsNothing);
      revoked = true;
      await tester.tap(find.text('Refresh thresholds'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Distinction'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(1));
    },
  );

  testWidgets(
    'changing school while exact detail awaits cancels and ignores late bands',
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
      await tester.tap(find.text('School scale 1'));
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
      expect(find.text('School scale 7'), findsOneWidget);
      expect(find.text('Distinction'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith(_bList))
            .map((r) => r.path),
        [_bList],
      );
    },
  );
}
