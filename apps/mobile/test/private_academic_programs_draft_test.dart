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
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _path = '/api/v1/schools/$schoolId/website/pages/academic-programs/draft';
const _entry = 'Read private Academic Programs draft';
const _heading = 'Private Academic Programs draft';
const _load = 'Load saved draft';
const _refresh = 'Recheck saved draft';
const _retry = 'Check this same draft again';
const _bad =
    'The saved Academic Programs draft could not be verified. No draft content is shown.';
const _empty = 'There is no saved Academic Programs draft.';
const _title = 'Fictional private program review';
const _blocks = [
  {
    'kind': 'OVERVIEW',
    'heading': 'Overview',
    'body': 'Course work in the fictional school.',
  },
  {
    'kind': 'PROGRAMS',
    'heading': 'Programs',
    'items': [
      {'title': 'B.Tech', 'summary': 'A fictional technology program.'},
      {'title': 'B.Sc', 'summary': 'A fictional science program.'},
    ],
  },
  {
    'kind': 'LEARNING_APPROACH',
    'heading': 'Learning approach',
    'body': 'In class and in small groups.',
  },
];
Map<String, Object?> _saved([int revision = 7]) => {
  'revision': revision,
  'draft': {'title': _title, 'blocks': _blocks},
};
final _grant = {
  ...activeMember,
  'permissions': ['website.pages.draft'],
};

class _ProgramsWire extends DirectoryAdapter {
  _ProgramsWire() : super((_) => (404, null));
  bool granted = true, revokeAfterRead = false, noStore = true, ranged = false;
  int status = 200;
  Object? payload = _saved();
  String? raw;
  Completer<void>? wait;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    expect(request.method, 'GET');
    expect(data, isNull);
    if (request.path == membershipPath) {
      return ResponseBody.fromString(
        jsonEncode([granted ? _grant : activeMember]),
        200,
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-store'],
        },
      );
    }
    expect(request.path, _path);
    expect(request.queryParameters, isEmpty);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.followRedirects, isFalse);
    await wait?.future;
    if (revokeAfterRead) granted = false;
    return ResponseBody.fromString(
      raw ?? (payload == null ? '' : jsonEncode(payload)),
      status,
      headers: {
        'content-type': ['application/json'],
        if (noStore) 'cache-control': ['no-store'],
        if (ranged) 'content-range': ['items 0-1/2'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _ProgramsWire wire;
  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    wire = _ProgramsWire();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> openSchool(WidgetTester tester) async {
    await session.restore();
    await session.signIn();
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
    await tester.scrollUntilVisible(
      find.text('School notices').hitTestable(),
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Iterable<String> pathSince(int start) =>
      wire.requests.skip(start).map((r) => r.path);
  void expectNoDraft() {
    expect(find.text(_title), findsNothing);
    expect(find.text('B.Tech'), findsNothing);
    expect(find.text(_empty), findsNothing);
  }

  testWidgets(
    'existing school author explicitly reads the exact saved Academic Programs draft',
    (tester) async {
      await openSchool(tester);
      // Named stock: the normal signed school has no such private read entry.
      expect(find.text(_entry), findsOneWidget);
      await press(tester, _entry);
      expect(find.text(_heading), findsOneWidget);
      expect(wire.requests.where((r) => r.path == _path), isEmpty);
      final start = wire.requests.length;
      await press(tester, _load);
      expect(find.text('Saved draft revision 7'), findsOneWidget);
      expect(find.text(_title), findsOneWidget);
      expect(find.text('B.Tech'), findsOneWidget);
      expect(find.text('B.Sc'), findsOneWidget);
      expect(find.text('A fictional science program.'), findsOneWidget);
      expect(find.text('Publish'), findsNothing);
      expect(find.text('Edit private draft'), findsNothing);
      expect(pathSince(start), [membershipPath, _path, membershipPath]);
      wire.payload = _saved(8);
      await press(tester, _refresh);
      expect(find.text('Saved draft revision 8'), findsOneWidget);
      expect(find.text('Saved draft revision 7'), findsNothing);
    },
  );

  testWidgets(
    'partial and mismatched revision clear private content before manual exact recovery',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      await press(tester, _load);
      expect(find.text(_title), findsOneWidget);
      for (final mode in [0, 1, 2, 3]) {
        wire.ranged = mode == 1;
        wire.noStore = mode != 2;
        wire.status = mode == 0 ? 206 : 200;
        wire.payload = mode == 3 ? {'revision': 7, 'draft': null} : _saved(8);
        final start = wire.requests.length;
        await press(tester, mode == 0 ? _refresh : _retry);
        expect(find.text(_bad), findsOneWidget);
        expectNoDraft();
        expect(pathSince(start), [membershipPath, _path]);
      }
      wire.payload = {'revision': 0, 'draft': null};
      final start = wire.requests.length;
      await press(tester, _retry);
      expect(find.text(_empty), findsOneWidget);
      expect(find.text(_bad), findsNothing);
      expect(pathSince(start), [membershipPath, _path, membershipPath]);
    },
  );

  testWidgets(
    'late grants and initial denial never render or substitute draft text',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      wire.revokeAfterRead = true;
      final first = wire.requests.length;
      await press(tester, _load);
      expect(find.text(_bad), findsOneWidget);
      expectNoDraft();
      expect(pathSince(first), [membershipPath, _path, membershipPath]);
      final second = wire.requests.length;
      await press(tester, _retry);
      expect(find.text(_bad), findsOneWidget);
      expectNoDraft();
      expect(pathSince(second), [membershipPath]);
    },
  );

  testWidgets(
    'relock cancels an in-flight draft and does not restore old content',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      final pending = wire.wait = Completer<void>();
      await press(tester, _load, settle: false);
      for (
        var i = 0;
        i < 8 && !wire.requests.any((r) => r.path == _path);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(wire.requests.where((r) => r.path == _path), hasLength(1));
      expect(find.text(_title), findsNothing);
      final sent = wire.requests.singleWhere((r) => r.path == _path);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(sent.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectNoDraft();
      expect(find.text('Saved draft revision 7'), findsNothing);
    },
  );

  testWidgets(
    'untrusted content cannot populate the signed private working copy',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      var first = true;
      for (final alternate in [
        '{"revision":7,"revision":8,"draft":null}',
        jsonEncode({
          'revision': 1,
          'draft': {
            'title': _title,
            'blocks': [_blocks[0]],
          },
        }),
        jsonEncode({
          'revision': 1,
          'draft': {'title': 'https://fixture.invalid', 'blocks': _blocks},
        }),
        jsonEncode({
          'revision': 0,
          'draft': {'title': _title, 'blocks': _blocks},
        }),
      ]) {
        wire.raw = alternate;
        await press(tester, first ? _load : _retry);
        first = false;
        expect(find.text(_bad), findsOneWidget);
        expectNoDraft();
      }
    },
  );
}
