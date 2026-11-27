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

const _root = '/api/v1/schools/$schoolId/operational-checklists';
const _cap = '$_root/capabilities';
const _templates = '$_root/templates';
const _today = '2028-02-29';
const _day = '$_templates/OPENING/days/$_today';
const _start = '$_day/start';
const _check = '$_day/items/SHARED_AREAS_READY';
const _read = 'operational_checklists.read';
const _complete = 'operational_checklists.complete';
const _templateId = '10274131-70d2-43c0-9c66-384276b91c25';
const _runId = '1a274131-70d2-43c0-9c66-384276b91c25';
final _member = {
  ...activeMember,
  'permissions': [_read, _complete],
};
Map<String, Object?> _capability({
  bool complete = true,
  bool read = true,
  String day = _today,
}) => {
  'canRead': read,
  'canConfigure': true,
  'canComplete': complete,
  'canClose': true,
  'schoolToday': day,
};
Map<String, Object?> _template({
  int version = 1,
  bool active = true,
  List<String> codes = const ['SHARED_AREAS_READY'],
}) => {
  'id': _templateId,
  'kind': 'OPENING',
  'revision': version + (active ? 0 : 1),
  'version': version,
  'state': active ? 'ACTIVE' : 'RETIRED',
  'itemCodes': codes,
};
Map<String, Object?> _run({
  int revision = 1,
  bool checked = false,
  bool closed = false,
}) => {
  'id': _runId,
  'kind': 'OPENING',
  'day': _today,
  'templateVersion': 1,
  'state': closed ? 'CLOSED' : 'OPEN',
  'revision': revision,
  'items': [
    {'code': 'SHARED_AREAS_READY', 'checked': checked},
  ],
};
Map<String, Object?> _receipt(int revision) => {
  'id': _runId,
  'revision': revision,
  'state': 'OPEN',
};
(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _cap => (200, _capability()),
  _templates => (200, [_template()]),
  _day => (200, _run()),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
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

  Future<RoutineDayView> selected() async => directory.operationalRoutineDay(
    school,
    (await directory.operationalRoutines(school)).templates.single,
  );

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
    double step = 145,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      step,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tap(tester, 'Operational checklists');
    await tap(tester, 'Opening routine');
  }

  test(
    'read and complete are independent; write-only cannot discover templates',
    () async {
      var canRead = false;
      final adapter = DirectoryAdapter(
        (r) =>
            r.path == _cap ? (200, _capability(read: canRead)) : _standard(r),
      );
      await signIn(adapter);
      final onlyComplete = SchoolMembership.fromJson({
        ..._member,
        'permissions': [_complete],
      });
      await expectLater(directory.operationalRoutines(onlyComplete), forbidden);
      expect(adapter.requests, isEmpty);
      await expectLater(directory.operationalRoutines(school), forbidden);
      expect(adapter.requests.map((r) => r.path), [_cap]);
      canRead = true;
      final onlyRead = SchoolMembership.fromJson({
        ..._member,
        'permissions': [_read],
      });
      final category = (await directory.operationalRoutines(
        onlyRead,
      )).templates.single;
      final read = await directory.operationalRoutineDay(onlyRead, category);
      expect(read.canEdit, isFalse);
      expect(ReviewedRoutineChange.change(read, read.day!.items.first), isNull);
      expect(read.day!.items.first.code, RoutineCode.sharedAreas);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'retired newer head does not replace the exact opened day manifest',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _templates
            ? (
                200,
                [
                  _template(
                    version: 3,
                    active: false,
                    codes: ['MATERIALS_RETURNED'],
                  ),
                ],
              )
            : _standard(r),
      );
      await signIn(adapter);
      final view = await selected();
      expect(view.template.schoolDay, DateTime.utc(2028, 2, 29));
      expect(view.template.active, isFalse);
      expect(view.day!.templateVersion, 1);
      expect(view.day!.items.single.code, RoutineCode.sharedAreas);
      expect(view.canStart, isFalse);
      expect(view.canEdit, isTrue);
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _templates,
        _cap,
        _cap,
        _templates,
        _day,
        _cap,
      ]);
    },
  );

  test(
    'same scope one start, then exact GET proves receipt with frozen day',
    () async {
      var started = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _day && !started) return (404, null);
        if (r.path == _start) {
          started = true;
          return (200, _receipt(1));
        }
        return _standard(r);
      });
      await signIn(adapter);
      final view = await selected();
      expect(view.day, isNull);
      final review = ReviewedRoutineChange.start(view)!;
      final first = directory.saveOperationalRoutineChange(
        school,
        review,
        cancel: CancelToken(),
      );
      await expectLater(
        directory.saveOperationalRoutineChange(
          school,
          review,
          cancel: CancelToken(),
        ),
        throwsA(RoutineWriteIssue.denied),
      );
      final receipt = await first;
      final run = await directory.operationalRoutineDay(
        school,
        view.template,
        receipt: receipt,
      );
      expect(run.day!.items.single.checked, isFalse);
      final write = adapter.requests.singleWhere((r) => r.method != 'GET');
      expect(write.path, _start);
      expect(write.method, 'PUT');
      expect(write.data, {'expectedRevision': 1});
      expect(write.followRedirects, isFalse);
      expect(write.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'stale day, changed revision, wrong school, and lost completion stop before write',
    () async {
      var stage = '';
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap && stage == 'midnight') {
          return (200, _capability(day: '2028-03-01'));
        }
        if (r.path == _cap && stage == 'denied') {
          return (200, _capability(complete: false));
        }
        if (r.path == _day && stage == 'newer') {
          return (200, _run(revision: 2, checked: true));
        }
        return _standard(r);
      });
      await signIn(adapter);
      for (final (scenario, issue) in [
        ('midnight', RoutineWriteIssue.stale),
        ('newer', RoutineWriteIssue.stale),
        ('denied', RoutineWriteIssue.denied),
      ]) {
        stage = '';
        final view = await selected();
        final review = ReviewedRoutineChange.change(
          view,
          view.day!.items.first,
        )!;
        stage = scenario;
        await expectLater(
          directory.saveOperationalRoutineChange(
            school,
            review,
            cancel: CancelToken(),
          ),
          throwsA(issue),
        );
      }
      stage = '';
      final view = await selected();
      final review = ReviewedRoutineChange.change(view, view.day!.items.first)!;
      await expectLater(
        directory.saveOperationalRoutineChange(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': [_read, _complete],
          }),
          review,
          cancel: CancelToken(),
        ),
        throwsA(RoutineWriteIssue.denied),
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.operationalRoutineDay(school, view.template),
        forbidden,
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'malformed frozen projection rejects extra identity, duplicate/unknown codes, untrue closed and invalid date',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final choice = (await directory.operationalRoutines(
        school,
      )).templates.single;
      for (final bad in [
        {..._run(), 'employee': 'Private name'},
        {
          ..._run(),
          'items': [
            {'code': 'INVALID', 'checked': false},
          ],
        },
        {
          ..._run(),
          'items': List.filled(2, {
            'code': 'SHARED_AREAS_READY',
            'checked': false,
          }),
        },
        _run(revision: 2, closed: true),
        {..._run(), 'day': '2028-03-01'},
        {..._run(), 'templateVersion': 2},
        _run(checked: true),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _day ? (200, bad) : _standard(r),
        );
        await expectLater(
          directory.operationalRoutineDay(school, choice),
          invalid,
        );
      }
    },
  );

  testWidgets(
    'explicit check and undo wire single exact states, not a safety attestation',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var checked = false;
      var revision = 1;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _day) {
          return (200, _run(revision: revision, checked: checked));
        }
        if (r.path == _check && r.method == 'PUT') {
          checked = (r.data as Map)['state'] == 'CHECKED';
          return (200, _receipt(++revision));
        }
        return _standard(r);
      });
      await open(tester, adapter);
      expect(find.textContaining('Frozen template version 1'), findsOneWidget);
      expect(
        find.text('Routine completion is not safety certification.'),
        findsOneWidget,
      );
      await tap(tester, 'Review check · Shared areas ready');
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tap(tester, 'Confirm: Mark item checked');
      await tap(tester, 'Review undo · Shared areas ready');
      await tap(tester, 'Confirm: Undo checked item');
      await tester.scrollUntilVisible(
        find.text('Not checked').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Not checked'), findsOneWidget);
      expect(find.text('Close routine'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.data),
        [
          {'expectedRevision': 1, 'state': 'CHECKED'},
          {'expectedRevision': 2, 'state': 'UNCHECKED'},
        ],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ambiguous check reloads only, without any replay or optimistic mark',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _check ? (503, null) : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Review check · Shared areas ready');
      await tap(tester, 'Confirm: Mark item checked');
      expect(find.text('Routine change is unconfirmed'), findsOneWidget);
      expect(find.text('Checked'), findsNothing);
      await tap(tester, 'Reload routine');
      expect(find.text('Not checked'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
      expect(adapter.requests.last.path, _cap);
    },
  );

  testWidgets(
    'background cancels exact pending update without restoring private run or review',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _check ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Review check · Shared areas ready');
      await tap(tester, 'Confirm: Mark item checked', settle: false);
      for (var i = 0; i < 30 && adapter.requests.last.path != _check; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _check);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _receipt(2)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Opening routine'), findsNothing);
      expect(find.text('Checked'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
    },
  );
  test(
    'same revision contradictory GET is not trusted after a valid item receipt',
    () async {
      var stage = 0;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _check => (200, _receipt(2)),
          _day when stage == 1 => (200, _run(revision: 2, checked: false)),
          _day when stage == 2 => (200, _run(revision: 3, checked: false)),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final before = await selected();
      final review = ReviewedRoutineChange.change(
        before,
        before.day!.items.single,
      )!;
      final receipt = await directory.saveOperationalRoutineChange(
        school,
        review,
        cancel: CancelToken(),
      );
      stage = 1;
      await expectLater(
        directory.operationalRoutineDay(
          school,
          before.template,
          receipt: receipt,
        ),
        invalid,
      );
      stage = 2;
      final later = await directory.operationalRoutineDay(
        school,
        before.template,
        receipt: receipt,
      );
      expect(later.day!.items.single.checked, isFalse);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  testWidgets(
    'starting today needs explicit review and reloads the authoritative run',
    (tester) async {
      var started = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _day && !started) return (404, null);
        if (r.path == _start) {
          started = true;
          return (200, _receipt(1));
        }
        return _standard(r);
      });
      await open(tester, adapter);
      expect(find.text('Not started for this school day.'), findsOneWidget);
      await tap(tester, 'Review start routine');
      expect(
        find.text('Routine completion is not safety certification.'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      await tap(tester, 'Confirm: Start today’s routine');
      expect(
        find.textContaining('Open · Frozen template version 1'),
        findsOneWidget,
      );
      expect(find.text('Not started for this school day.'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method == 'PUT').single.path,
        _start,
      );
      expect(adapter.requests.last.path, _cap);
    },
  );
}
