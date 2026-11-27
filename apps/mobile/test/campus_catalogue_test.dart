import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/campuses';
const _caps = '$_root/capabilities';
final _exact = '$_root/${_id(1)}';
const _read = 'campuses.directory.read';
const _manage = 'campuses.directory.manage';
const _entry = 'Campus catalogue';
const _firstLabel = 'Synthetic North Campus';
const _retired = 'Archived Annex';
String _id(int n) => 'a5d237e9-6814-4b39-ae7e-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _member([List<String> grants = const [_read]]) => {
  ...activeMember,
  'permissions': grants,
};

Map<String, Object?> _campus(
  int n, {
  String? label,
  bool retired = false,
  int revision = 2,
}) => {
  'id': _id(n),
  'code': 'SITE_$n',
  'label': label ?? (n == 1 ? _firstLabel : 'Campus $n'),
  'state': retired ? 'RETIRED' : 'ACTIVE',
  'revision': revision,
};

Map<String, bool> _capability({bool read = true, bool manage = false}) => {
  'canRead': read,
  'canManage': manage,
};

(int, Object?) _normal(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member()]),
  _caps => (200, _capability()),
  _root => (200, [_campus(1), _campus(2, retired: true, label: _retired)]),
  _ when r.path == _exact => (200, _campus(1)),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late FakeAuth auth;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member());
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);
  final signedOut = failure(DirectoryFailureKind.signInRequired);

  setUp(() {
    auth = FakeAuth();
    session = WorkspaceSession(auth, MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> start(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<CampusCataloguePage> list() =>
      directory.campusCatalogue(school, cancel: CancelToken());

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      125,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool choose = true,
  }) async {
    await start(adapter);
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
    if (choose) await tap(tester, _entry);
  }

  test(
    'only exact READ and live capabilities prove same-school bounded summary and detail',
    () async {
      final adapter = DirectoryAdapter(_normal);
      await start(adapter);
      final page = await list();
      expect(page.records.map((x) => x.retired), [false, true]);
      expect(page.records.map((x) => x.label), [_firstLabel, _retired]);
      final detail = await directory.exactCampusCatalogueRecord(
        school,
        page.records.first,
        cancel: CancelToken(),
      );
      expect(detail.label, _firstLabel);
      expect(detail.code, 'SITE_1');
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _caps,
        _root,
        membershipPath,
        _caps,
        membershipPath,
        _caps,
        _exact,
        membershipPath,
        _caps,
      ]);
      expect(adapter.requests[2].queryParameters, {'limit': 30});
      expect(adapter.requests[7].queryParameters, isEmpty);
      for (final r in adapter.requests) {
        expect(r.method, 'GET');
        expect(r.data, isNull);
        expect(r.headers['Cache-Control'], 'no-store');
        expect(r.followRedirects, isFalse);
      }
    },
  );

  test(
    'manage-only, missing fresh school, missing independent capability, and no unauthorized retry',
    () async {
      var initial = [_read];
      var scopeExists = true;
      var capStatus = 403;
      var cap = _capability(read: false, manage: true);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [if (scopeExists) _member(initial)]),
          _caps => (capStatus, cap),
          _ => _normal(r),
        },
      );
      await start(adapter);
      await expectLater(
        directory.campusCatalogue(
          SchoolMembership.fromJson(_member([_manage])),
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests, isEmpty);
      await expectLater(list(), forbidden);
      capStatus = 200;
      await expectLater(list(), forbidden);
      initial = [_manage];
      await expectLater(list(), forbidden);
      scopeExists = false;
      await expectLater(list(), forbidden);
      expect(adapter.requests.where((r) => r.path == _root), isEmpty);
      expect(adapter.requests.where((r) => r.path == _caps), hasLength(2));
      scopeExists = true;
      initial = [_read, _manage];
      cap = _capability(manage: true);
      expect((await list()).records, hasLength(2));
      capStatus = 401;
      final before = adapter.requests.length;
      await expectLater(list(), signedOut);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        _caps,
      ]);
      expect(auth.refreshes, isEmpty);
    },
  );

  test(
    'cursor and exact handle cannot cross school, runtime or protected epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_campus(31)]
                    : List.generate(30, (i) => _campus(i + 1)),
              )
            : _normal(r),
      );
      await start(adapter);
      final first = await list();
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': [_read],
      });
      await expectLater(
        directory.campusCatalogue(
          other,
          after: first.next,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      await expectLater(
        directory.exactCampusCatalogueRecord(
          other,
          first.records.first,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(dio, session).exactCampusCatalogueRecord(
          school,
          first.records.first,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      final next = await directory.campusCatalogue(
        school,
        after: first.next,
        cancel: CancelToken(),
      );
      expect(next.records.single.code, 'SITE_31');
      expect(
        adapter.requests.where((r) => r.path == _root).last.queryParameters,
        {'limit': 30, 'after': _id(30)},
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.campusCatalogue(
          school,
          after: first.next,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      await expectLater(
        directory.exactCampusCatalogueRecord(
          school,
          first.records.first,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.path == _root), hasLength(2));
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
    },
  );

  test(
    'bounded strict projection and catalogue revision rules; denied or malformed data never fallback',
    () async {
      Object rows = [_campus(1)];
      Object detail = _campus(1);
      bool scopeLost = false;
      bool dropOnBody = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _root) return (200, rows);
        if (r.path == _caps && scopeLost) return (403, null);
        if (r.path == _exact) {
          if (dropOnBody) scopeLost = true;
          return (200, detail);
        }
        return _normal(r);
      });
      await start(adapter);
      for (final wrong in [
        List.generate(31, (i) => _campus(i + 1)),
        [_campus(2), _campus(1)],
        [_campus(1), _campus(1)],
        [
          _campus(1),
          {..._campus(2), 'code': 'SITE_1'},
        ],
        [
          {..._campus(1), 'code': 'lower'},
        ],
        [
          {..._campus(1), 'location': 'None'},
        ],
        [
          {..._campus(1), 'label': '../mailto:__'},
        ],
        [
          {..._campus(1), 'label': '—-'},
        ],
        [
          {..._campus(1), 'state': 'DEFAULT'},
        ],
        [
          {..._campus(1), 'revision': 2.0},
        ],
        [_campus(1, retired: true, revision: 0)],
      ]) {
        rows = wrong;
        await expectLater(list(), invalid);
      }
      rows = [_campus(1)];
      final selected = (await list()).records.single;
      Future<CampusCatalogueRecord> read(CampusCatalogueRecord value) =>
          directory.exactCampusCatalogueRecord(
            school,
            value,
            cancel: CancelToken(),
          );
      for (final wrong in [
        _campus(2),
        {..._campus(1), 'code': 'OTHER'},
        _campus(1, revision: 1),
        _campus(1, label: 'Changed same revision'),
        _campus(1, retired: true),
        _campus(
          1,
          retired: true,
          revision: 3,
          label: 'Cannot rename and retire in one revision',
        ),
      ]) {
        detail = wrong;
        await expectLater(read(selected), invalid);
      }
      detail = _campus(1, retired: true, revision: 3);
      final retired = await read(selected);
      expect(retired.retired, isTrue);
      detail = _campus(1, revision: 4);
      await expectLater(read(retired), invalid);
      detail = _campus(1, retired: true, revision: 3);
      dropOnBody = true;
      await expectLater(read(selected), forbidden);
      expect(adapter.requests.last.path, _caps);
    },
  );

  testWidgets(
    'read-only list and exact detail at large text never imply assignment or switching',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_normal);
      await open(tester, adapter);
      expect(
        find.textContaining('does not change the active school'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      await tap(tester, _firstLabel);
      expect(find.text('Campus catalogue record'), findsOneWidget);
      expect(find.text('Catalogue status: Active'), findsOneWidget);
      expect(find.text('Catalogue code: SITE_1'), findsOneWidget);
      expect(find.text('Switch campus'), findsNothing);
      expect(find.text('Open campus'), findsNothing);
      expect(find.text('Edit campus'), findsNothing);
      expect(find.text(_id(1)), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'second in-view refresh rejects a regression after accepted retirement',
    (tester) async {
      var response = _campus(1);
      final adapter = DirectoryAdapter(
        (r) => r.path == _exact ? (200, response) : _normal(r),
      );
      await open(tester, adapter);
      await tap(tester, _firstLabel);
      expect(find.text('Catalogue status: Active'), findsOneWidget);

      response = _campus(1, retired: true, revision: 3);
      await tap(tester, 'Refresh exact campus record');
      expect(find.text('Catalogue status: Retired'), findsOneWidget);

      // This would be accepted against the old list selection but not against
      // the retired revision just verified in this same detail view.
      response = _campus(1);
      await tap(tester, 'Refresh exact campus record');
      expect(
        find.text('The exact campus record could not be verified'),
        findsOneWidget,
      );
      expect(find.text('Catalogue status: Active'), findsNothing);
      expect(find.text('Catalogue status: Retired'), findsNothing);
      expect(find.text(_firstLabel), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(3));

      // Even a newer revision cannot reactivate an accepted retired record.
      response = _campus(1, revision: 4);
      await tap(tester, 'Try again');
      expect(
        find.text('The exact campus record could not be verified'),
        findsOneWidget,
      );
      expect(find.text('Catalogue status: Active'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(4));
    },
  );

  testWidgets(
    'manage-only cannot see a catalogue entry or probe school settings',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == membershipPath
            ? (
                200,
                [
                  _member([_manage]),
                ],
              )
            : _normal(r),
      );
      await open(tester, adapter, choose: false);
      expect(find.text(_entry), findsNothing);
      expect(adapter.requests.every((r) => r.path == membershipPath), isTrue);
    },
  );

  testWidgets(
    'late exact campus read cancels on lock and never restores the private catalogue',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _exact ? pending.future : _normal(r),
      );
      await open(tester, adapter);
      await tap(tester, _firstLabel, settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _exact; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _exact);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _campus(1)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_firstLabel), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
    },
  );
}
