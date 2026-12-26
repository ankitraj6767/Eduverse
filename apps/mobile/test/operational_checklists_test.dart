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
    show AppLifecycleState, FilledButton, Scrollable, Size, SizedBox, TextField;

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

const _history = '$_day/history';
const _historyAction = 'View recorded item changes';
const _unverifiedHistory = 'Recorded item changes could not be verified';
const _emptyHistory = 'No item checks or undos were recorded.';

Map<String, Object?> _historyWire({
  int revision = 14,
  int after = 1,
  bool closed = false,
}) {
  final last = revision - (closed ? 1 : 0);
  return {
    'id': _runId,
    'kind': 'OPENING',
    'day': _today,
    'templateVersion': 1,
    'state': closed ? 'CLOSED' : 'OPEN',
    'revision': revision,
    'changes': [
      for (var i = after + 1; i <= last && i <= after + 12; i++)
        {'revision': i, 'code': 'SHARED_AREAS_READY', 'checked': i.isEven},
    ],
    'nextAfter': last - after > 12 ? after + 12 : null,
  };
}

class _HistoryAdapter extends DirectoryAdapter {
  _HistoryAdapter(
    super.reply, {
    this.historyHeaders = const {
      'content-type': ['application/json'],
      'cache-control': ['no-store'],
    },
  });

  final Map<String, List<String>> historyHeaders;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (status, wire) = await reply(options);
    final isHistory = options.path.endsWith('/history');
    if (isHistory) {
      expect(options.method, 'GET');
      expect(options.data, isNull);
      expect(data, isNull);
      expect(options.headers['Cache-Control'], 'no-store');
      expect(options.followRedirects, isFalse);
      expect(options.responseType, ResponseType.stream);
    }
    return ResponseBody.fromString(
      isHistory && wire is String
          ? wire
          : wire == null
          ? ''
          : jsonEncode(wire),
      status,
      headers: isHistory
          ? historyHeaders
          : const {
              'content-type': ['application/json'],
              'cache-control': ['no-store'],
            },
    );
  }
}

const _closeDo = '$_day/close';
const _closeGrant = 'operational_checklists.close';
const _closeReviewLabel = 'Review close routine';
const _closeConfirmLabel = 'Confirm close routine';
final _closer = {
  ..._member,
  'permissions': [_read, _closeGrant],
};

class _RoutineClosureWire extends DirectoryAdapter {
  _RoutineClosureWire() : super(_standard);
  bool grant = true, capability = true, checked = true;
  bool closed = false, lostReply = false, brokenReceipt = false;
  bool dropWithoutCommit = false;
  bool foreignRun = false, revokedAfterClose = false;
  int revision = 4;
  String today = _today;
  Completer<void>? pendingWrite;
  List<RequestOptions> get writes =>
      requests.where((option) => option.method != 'GET').toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    var status = 200;
    final Object? body;
    if (path == membershipPath) {
      body = [grant && !(closed && revokedAfterClose) ? _closer : _member];
    } else if (path == _cap) {
      body = {
        ..._capability(complete: false, day: today),
        'canClose': capability,
      };
    } else if (path == _day) {
      body = {
        ..._run(revision: revision, checked: checked, closed: closed),
        if (foreignRun) 'id': _templateId,
      };
    } else if (path == _closeDo && options.method == 'POST') {
      await pendingWrite?.future;
      if (!dropWithoutCommit) {
        closed = true;
        revision++;
      }
      status = lostReply || dropWithoutCommit ? 503 : 200;
      body = lostReply || dropWithoutCommit
          ? null
          : {
              'id': brokenReceipt ? _templateId : _runId,
              'revision': revision,
              'state': 'CLOSED',
            };
    } else {
      final fallback = _standard(options);
      status = fallback.$1;
      body = fallback.$2;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: const {
        'content-type': ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }
}

const _orderPath = '$_templates/OPENING';
const _orderEntry = 'Reorder Opening routine';
const _orderReview = 'Review template order';
const _orderConfirm = 'Confirm template order';
const _configure = 'operational_checklists.configure';
const _codesBefore = ['SHARED_AREAS_READY', 'CLASSROOM_LAYOUT_READY'];
const _codesAfter = ['CLASSROOM_LAYOUT_READY', 'SHARED_AREAS_READY'];

class _RoutineOrderFixture extends DirectoryAdapter {
  _RoutineOrderFixture() : super(_standard);
  bool grant = true, capability = true, active = true;
  bool commit = true, saved = false, unknown = false, partial = false;
  bool wrongReceipt = false, revokeAfter = false, wrongReadback = false;
  bool initialClosing = false, closingCreated = false;
  List<String> closingCodes = [];
  int revision = 1;
  List<String> resultingCodes = _codesAfter;
  String today = _today;
  Completer<void>? pendingWrite, pendingCatalogue, pendingRotatedCatalogue;
  List<RequestOptions> get writes =>
      requests.where((request) => request.method != 'GET').toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    var status = 200;
    Object? body;
    if (options.path == membershipPath) {
      body = [
        {
          ..._member,
          'permissions': [
            _read,
            if (grant && !(saved && revokeAfter)) _configure,
          ],
        },
      ];
    } else if (options.path == _cap) {
      body = {..._capability(day: today), 'canConfigure': capability};
    } else if (options.path == _templates) {
      body = [
        _template(
          version: revision,
          active: active,
          codes: saved && !wrongReadback ? resultingCodes : _codesBefore,
        ),
        if (initialClosing && closingCreated) {
          ..._template(version: 1, codes: closingCodes),
          'id': _runId, 'kind': 'CLOSING',
        },
      ];
      // Freeze the response under the bearer that dispatched it, then hold
      // it independently of any new-bearer catalogue request.
      if (options.headers['Authorization'] == 'Bearer access-initial') {
        await pendingCatalogue?.future;
      } else {
        await pendingRotatedCatalogue?.future;
      }
    } else if (options.path == _day) {
      body = {
        ..._run(),
        'items': [
          for (final code in _codesBefore) {'code': code, 'checked': false},
        ],
      };
    } else if (initialClosing && options.path == '$_templates/CLOSING' && options.method == 'PUT') {
      expect(closingCreated, isFalse);
      final wire = options.data as Map;
      expect(wire['expectedRevision'], 0);
      closingCodes = List<String>.from(wire['itemCodes'] as List);
      closingCreated = true;
      body = {'id': _runId, 'revision': 1, 'state': 'ACTIVE'};
    } else if (options.path == _orderPath && options.method == 'PUT') {
      await pendingWrite?.future;
      if (commit) {
        saved = true;
        revision++;
      }
      status = unknown ? 503 : 200;
      body = {
        'id': wrongReceipt ? _runId : _templateId,
        'revision': revision,
        'state': 'ACTIVE',
      };
    } else {
      status = 404;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json; charset=utf-8'],
        'cache-control': ['no-store'],
        if (partial && options.path == _orderPath)
          'content-range': ['bytes 0-3/99'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late DateTime clock;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    clock = now;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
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

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool useDay = true,
    bool settleCatalogue = true,
  }) async {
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
    await tap(tester, 'Operational checklists', settle: settleCatalogue);
    if (useDay) await tap(tester, 'Opening routine');
  }

  testWidgets(
    'past school day is explicit, exact, and cannot start or edit a routine',
    (tester) async {
      const date = '2028-02-28';
      const past = '$_templates/OPENING/days/$date';
      final adapter = _HistoryAdapter(
        (r) => r.path == past
            ? (200, {..._run(checked: true, revision: 2), 'day': date})
            : _standard(r),
      );
      await open(tester, adapter, useDay: false);
      final before = adapter.requests.length;
      await tap(tester, 'Check a past school day · Opening routine');
      final field = find.byType(TextField);
      final action = find.widgetWithText(
        FilledButton,
        'Check recorded checklist',
      );
      await tester.enterText(field, '2028-02-30');
      await tester.pump();
      expect(tester.widget<FilledButton>(action).onPressed, isNull);
      await tester.enterText(field, _today);
      await tester.pump();
      expect(tester.widget<FilledButton>(action).onPressed, isNull);
      await tester.enterText(field, date);
      await tester.pump();
      expect(adapter.requests, hasLength(before));
      await tap(tester, 'Check recorded checklist');
      expect(
        find.text('Frozen template version 1 · Not closed'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Shared areas ready'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Shared areas ready'), findsOneWidget);
      expect(find.text('Review start routine'), findsNothing);
      expect(find.text('Review undo · Shared areas ready'), findsNothing);
      expect(find.text(_historyAction), findsNothing);
      expect(find.text(_runId), findsNothing);
      final calls = adapter.requests.skip(before).toList();
      expect(calls.map((r) => (r.method, r.path)), [
        ('GET', _cap),
        ('GET', past),
        ('GET', _cap),
      ]);
      expect(calls.every((r) => r.data == null), isTrue);
      await tester.scrollUntilVisible(
        field,
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, '2028-02-27');
      await tester.pump();
      expect(find.text('Shared areas ready'), findsNothing);
      expect(adapter.requests.length, before + calls.length);
      await tap(tester, 'Check recorded checklist');
      expect(
        find.text('No routine was opened for this exact school date.'),
        findsOneWidget,
      );
      expect(find.text('Shared areas ready'), findsNothing);
      expect(
        adapter.requests.skip(before + calls.length).map((r) => r.path),
        [_cap, '$_templates/OPENING/days/2028-02-27', _cap],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final losingGrant in [false, true]) {
    testWidgets('past checklist history stays exact and read-only: $losingGrant', (
      tester,
    ) async {
      const date = '2028-02-28';
      const past = '$_templates/OPENING/days/$date';
      const history = '$past/history';
      const historyAction = 'View recorded item changes for this date';
      var historySeen = false;
      final adapter = _HistoryAdapter((r) {
        if (r.path == history) {
          historySeen = true;
          return (200, {..._historyWire(revision: 2), 'day': date});
        }
        return switch (r.path) {
          past => (200, {..._run(checked: true, revision: 2), 'day': date}),
          _cap when historySeen && losingGrant =>
            (200, _capability(read: false)),
          _ => _standard(r),
        };
      });
      await open(tester, adapter, useDay: false);
      await tap(tester, 'Check a past school day · Opening routine');
      expect(find.text(historyAction), findsNothing);
      await tester.enterText(find.byType(TextField), date);
      await tester.pump();
      await tap(tester, 'Check recorded checklist');
      expect(adapter.requests.where((r) => r.path == history), isEmpty);
      final before = adapter.requests.length;
      await tap(tester, historyAction);
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', _cap),
        ('GET', history),
        ('GET', past),
        ('GET', _cap),
      ]);
      expect(adapter.requests[before + 1].queryParameters, {
        'run': _runId,
        'revision': 2,
      });
      expect(
        find.text('Checked · Revision 2'),
        losingGrant ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Recorded item changes could not be verified'),
        losingGrant ? findsOneWidget : findsNothing,
      );
      expect(find.text(_runId), findsNothing);
      expect(find.text('Review start routine'), findsNothing);
      final beforeBack = adapter.requests.length;
      await tap(tester, 'Back to the past date');
      expect(adapter.requests, hasLength(beforeBack));
      expect(find.text(date), findsOneWidget);
      expect(find.text(historyAction), findsNothing);
      expect(find.text('Shared areas ready'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _day), isEmpty);
    });
  }

  for (final fault in ['permission loss', 'day rollover', 'wrong result day']) {
    test('past routine withholds a row on $fault', () async {
      const date = '2028-02-28';
      const past = '$_templates/OPENING/days/$date';
      var rowReturned = false;
      final adapter = _HistoryAdapter(
        (r) => switch (r.path) {
          past => (
            200,
            {
              ..._run(),
              'day': fault == 'wrong result day' ? '2028-02-27' : date,
            },
          ),
          _cap when rowReturned => (
            200,
            _capability(
              read: fault != 'permission loss',
              day: fault == 'day rollover' ? '2028-03-01' : _today,
            ),
          ),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final template = (await directory.operationalRoutines(school))
          .templates
          .single;
      final before = adapter.requests.length;
      // Flip freshness only after the exact historical GET has been recorded.
      final observing = _HistoryAdapter((r) {
        final response = adapter.reply(r);
        if (r.path == past) rowReturned = true;
        return response;
      });
      dio.httpClientAdapter = observing;
      await expectLater(
        directory.pastOperationalRoutineDay(
          school,
          template,
          DateTime.utc(2028, 2, 28),
          cancel: CancelToken(),
        ),
        failure(switch (fault) {
          'permission loss' => DirectoryFailureKind.forbidden,
          'day rollover' => DirectoryFailureKind.invalidDate,
          _ => DirectoryFailureKind.invalidResponse,
        }),
      );
      expect(adapter.requests, hasLength(before));
      expect(observing.requests.map((r) => (r.method, r.path)), [
        ('GET', _cap),
        ('GET', past),
        if (fault != 'wrong result day') ('GET', _cap),
      ]);
    });
  }

  testWidgets(
    'frozen item checks are explicit, paged, read-only and stale history requires reopening',
    (tester) async {
      var stale = false;
      final adapter = _HistoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (
            200,
            [
              {
                ..._member,
                'permissions': [_read],
              },
            ],
          ),
          _day => (
            200,
            _run(revision: stale ? 15 : 14, checked: true, closed: stale),
          ),
          _history when stale => (409, null),
          _history => (
            200,
            _historyWire(after: r.queryParameters['after'] as int? ?? 1),
          ),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      expect(find.text('Review undo · Shared areas ready'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _history), isEmpty);
      await tap(tester, _historyAction);
      expect(find.text('Checked · Revision 2'), findsOneWidget);
      expect(find.text(_emptyHistory), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path == _history)
            .single
            .queryParameters,
        {'run': _runId, 'revision': 14},
      );
      await tap(tester, 'Next page');
      expect(find.text('Checked · Revision 14'), findsOneWidget);
      expect(find.text('Checked · Revision 2'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _history).last.queryParameters,
        {'run': _runId, 'revision': 14, 'after': 13},
      );
      await tap(tester, 'Back to current routine');
      await tap(tester, _historyAction);
      stale = true;
      await tap(tester, 'Next page');
      expect(find.text(_unverifiedHistory), findsOneWidget);
      expect(find.text(_emptyHistory), findsNothing);
      expect(find.text('Checked · Revision 2'), findsNothing);
      expect(find.text('Next page'), findsNothing);
      await tap(tester, 'Back to current routine');
      expect(
        find.text('Closed · Read-only · Frozen template version 1'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _history), hasLength(4));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'unstarted day has no history action; verified revision one is empty',
    (tester) async {
      var started = false;
      final adapter = _HistoryAdapter(
        (r) => switch (r.path) {
          _day when !started => (404, null),
          _history => (200, _historyWire(revision: 1)),
          _ => _standard(r),
        },
      );
      await open(tester, adapter);
      expect(find.text(_historyAction), findsNothing);
      expect(adapter.requests.where((r) => r.path == _history), isEmpty);
      started = true;
      await tap(tester, 'Refresh routine');
      await tap(tester, _historyAction);
      expect(find.text(_emptyHistory), findsOneWidget);
      expect(find.text(_unverifiedHistory), findsNothing);
    },
  );

  test(
    'continuation requires exact selection and terminal replay matches current item bits',
    () async {
      final adapter = _HistoryAdapter(
        (r) => switch (r.path) {
          _day => (200, _run(revision: 15, checked: true, closed: true)),
          _history => (
            200,
            _historyWire(
              revision: 15,
              after: r.queryParameters['after'] as int? ?? 1,
              closed: true,
            ),
          ),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final view = await selected();
      final first = await directory.operationalRoutineHistory(
        school,
        view,
        cancel: CancelToken(),
      );
      expect(
        first.changes.map((v) => v.revision),
        List.generate(12, (i) => i + 2),
      );
      final end = await directory.operationalRoutineHistory(
        school,
        view,
        cancel: CancelToken(),
        after: first.next,
      );
      expect(end.changes.single.revision, 14);
      expect(end.changes.single.checked, isTrue);
      expect(end.next, isNull);
      final distinct = await selected();
      final before = adapter.requests.length;
      await expectLater(
        directory.operationalRoutineHistory(
          school,
          distinct,
          after: first.next,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      await expectLater(
        directory.operationalRoutineHistory(
          SchoolMembership.fromJson(otherMember),
          view,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'rejects partial, duplicate, nonalternating or wrong-manifest item evidence',
    () async {
      final adapter = _HistoryAdapter(
        (r) => r.path == _day ? (200, _run(revision: 3)) : _standard(r),
      );
      await signIn(adapter);
      final view = await selected();
      final valid = _historyWire(revision: 3);
      final rows = valid['changes'] as List<Map<String, Object?>>;
      final canonical = jsonEncode(valid);
      for (final wire in [
        {...valid, 'id': _templateId},
        {...valid, 'templateVersion': 2},
        {...valid, 'revision': 3.0},
        {...valid, 'nextAfter': 2},
        {...valid, 'changes': rows.take(1).toList()},
        {
          ...valid,
          'changes': [
            {...rows[0], 'checked': false},
            rows[1],
          ],
        },
        {
          ...valid,
          'changes': [
            {...rows[0], 'code': 'EQUIPMENT_STORED'},
            rows[1],
          ],
        },
        {
          ...valid,
          'changes': [
            {...rows[0], 'actor': 'Do not expose'},
            rows[1],
          ],
        },
        canonical.replaceFirst('"revision":3', r'"revision":3,"revision":3'),
      ]) {
        dio.httpClientAdapter = _HistoryAdapter(
          (r) => r.path == _history ? (200, wire) : _standard(r),
        );
        await expectLater(
          directory.operationalRoutineHistory(
            school,
            view,
            cancel: CancelToken(),
          ),
          invalid,
        );
      }
      dio.httpClientAdapter = _HistoryAdapter(
        (r) => r.path == _history ? (206, valid) : _standard(r),
      );
      await expectLater(
        directory.operationalRoutineHistory(
          school,
          view,
          cancel: CancelToken(),
        ),
        invalid,
      );
      dio.httpClientAdapter = _HistoryAdapter(
        (r) => r.path == _history ? (200, valid) : _standard(r),
        historyHeaders: const {
          'content-type': ['application/json'],
          'cache-control': ['public, no-store'],
        },
      );
      await expectLater(
        directory.operationalRoutineHistory(
          school,
          view,
          cancel: CancelToken(),
        ),
        invalid,
      );
    },
  );

  test(
    'discard exact history when rechecked day or read authority changes',
    () async {
      var responseArrived = false;
      var changeDay = true;
      final adapter = _HistoryAdapter(
        (r) => switch (r.path) {
          _history => (
            200,
            (responseArrived = true) ? _historyWire(revision: 3) : null,
          ),
          _day when responseArrived && changeDay => (
            200,
            _run(revision: 4, checked: true),
          ),
          _day => (200, _run(revision: 3)),
          _cap when responseArrived && !changeDay => (
            200,
            _capability(read: false),
          ),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final view = await selected();
      await expectLater(
        directory.operationalRoutineHistory(
          school,
          view,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(
        adapter.requests.map((r) => r.path).skip(adapter.requests.length - 3),
        [_cap, _history, _day],
      );
      responseArrived = false;
      changeDay = false;
      await expectLater(
        directory.operationalRoutineHistory(
          school,
          view,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(
        adapter.requests.map((r) => r.path).skip(adapter.requests.length - 4),
        [_cap, _history, _day, _cap],
      );
    },
  );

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
    'independent close grant can close a fully checked exact routine',
    (tester) async {
      final fixture = _RoutineClosureWire();
      await open(tester, fixture);
      expect(find.text('Open · Frozen template version 1'), findsOneWidget);
      expect(find.text('Review undo · Shared areas ready'), findsNothing);
      expect(find.text(_closeReviewLabel), findsOneWidget);
      await tap(tester, _closeReviewLabel);
      expect(
        find.textContaining('does not certify safety or send a notice'),
        findsOneWidget,
      );
      expect(fixture.writes, isEmpty);
      await tap(tester, _closeConfirmLabel);
      expect(find.text('Routine closure recorded'), findsOneWidget);
      expect(fixture.writes.single.path, _closeDo);
      expect(fixture.writes.single.method, 'POST');
      expect(fixture.writes.single.data, {'expectedRevision': 4});
      await tap(tester, 'Back to current routine');
      expect(
        find.text('Closed · Read-only · Frozen template version 1'),
        findsOneWidget,
      );
      expect(find.text(_closeReviewLabel), findsNothing);
    },
  );

  for (final cannot in ['unmanaged', 'unchecked', 'already closed']) {
    testWidgets('routine $cannot has no closure control', (tester) async {
      final fixture = _RoutineClosureWire()
        ..grant = cannot != 'unmanaged'
        ..checked = cannot != 'unchecked'
        ..closed = cannot == 'already closed';
      await open(tester, fixture);
      expect(find.text(_closeReviewLabel), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final drift in [
    'foreign run',
    'revision',
    'school date',
    'revoked',
    'unchecked',
    'closed',
  ]) {
    testWidgets('changed $drift after review does not send a closure', (
      tester,
    ) async {
      final fixture = _RoutineClosureWire();
      await open(tester, fixture);
      await tap(tester, _closeReviewLabel);
      fixture.foreignRun = drift == 'foreign run';
      if (drift == 'revision') fixture.revision++;
      if (drift == 'school date') fixture.today = '2028-03-01';
      fixture.capability = drift != 'revoked';
      fixture.checked = drift != 'unchecked';
      fixture.closed = drift == 'closed';
      await tap(tester, _closeConfirmLabel);
      expect(find.text('Routine closure recorded'), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final brokenReceipt in [false, true]) {
    testWidgets(
      '${brokenReceipt ? 'wrong receipt' : 'lost receipt'} only offers exact read-only recovery',
      (tester) async {
        final fixture = _RoutineClosureWire()
          ..lostReply = !brokenReceipt
          ..brokenReceipt = brokenReceipt;
        await open(tester, fixture);
        await tap(tester, _closeReviewLabel);
        await tap(tester, _closeConfirmLabel);
        expect(find.text('Routine closure is unconfirmed'), findsOneWidget);
        expect(find.text(_closeConfirmLabel), findsNothing);
        fixture.foreignRun = true;
        await tap(tester, 'Check this exact routine');
        expect(find.text('Routine closure is unconfirmed'), findsOneWidget);
        fixture.foreignRun = false;
        await tap(tester, 'Check this exact routine');
        expect(
          find.text('This exact routine is recorded as closed'),
          findsOneWidget,
        );
        expect(
          find.textContaining('not which request closed it'),
          findsOneWidget,
        );
        expect(fixture.writes, hasLength(1));
      },
    );
  }

  test(
    'two reviewed handles cannot replay the same uncertain closure',
    () async {
      final fixture = _RoutineClosureWire()..dropWithoutCommit = true;
      final closer = SchoolMembership.fromJson(_closer);
      await signIn(fixture);
      final template = (await directory.operationalRoutines(
        closer,
      )).templates.single;
      final view = await directory.operationalRoutineDay(closer, template);
      final token = CancelToken();
      final first = await directory.reviewOperationalRoutineClosure(
        closer,
        view,
        cancel: token,
      );
      final second = await directory.reviewOperationalRoutineClosure(
        closer,
        view,
        cancel: token,
      );
      final outcomes = await Future.wait([
        directory.closeReviewedOperationalRoutine(closer, first, cancel: token),
        directory.closeReviewedOperationalRoutine(
          closer,
          second,
          cancel: token,
        ),
      ]);
      expect(
        outcomes,
        unorderedEquals([
          RoutineCloseOutcome.uncertain,
          RoutineCloseOutcome.notSent,
        ]),
      );
      expect(fixture.writes, hasLength(1));
    },
  );

  testWidgets('access revoked after exact closed response hides outcome', (
    tester,
  ) async {
    final fixture = _RoutineClosureWire()..revokedAfterClose = true;
    await open(tester, fixture);
    await tap(tester, _closeReviewLabel);
    await tap(tester, _closeConfirmLabel);
    expect(find.text('Routine access could not be verified'), findsOneWidget);
    expect(find.text('Routine closure recorded'), findsNothing);
    expect(find.text('This exact routine is recorded as closed'), findsNothing);
    expect(fixture.writes, hasLength(1));
  });

  testWidgets('relock suppresses in-flight closure and its late reply', (
    tester,
  ) async {
    final pending = Completer<void>();
    final fixture = _RoutineClosureWire()..pendingWrite = pending;
    await open(tester, fixture);
    await tap(tester, _closeReviewLabel);
    await tap(tester, _closeConfirmLabel, settle: false);
    for (var frame = 0; frame < 40 && fixture.writes.isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final sent = fixture.writes.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(sent.cancelToken?.isCancelled, isTrue);
    pending.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Routine closure recorded'), findsNothing);
    expect(find.text(_closeConfirmLabel), findsNothing);
    expect(fixture.writes, hasLength(1));
  });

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

  Future<void> prepareOrder(
    WidgetTester tester,
    _RoutineOrderFixture fixture,
  ) async {
    await open(tester, fixture, useDay: false);
    expect(find.text('Opening routine'), findsOneWidget);
    await tap(tester, _orderEntry);
    expect(fixture.requests.where((r) => r.path == _day), isEmpty);
    await tester.tap(find.byTooltip('Move Shared areas ready down'));
    await tester.pumpAndSettle();
    expect(find.text('1. Classroom layout ready'), findsOneWidget);
    await tap(tester, _orderReview);
    expect(find.text('Review this exact template order'), findsOneWidget);
    expect(fixture.writes, isEmpty);
  }

  testWidgets(
    'operational configurer reorders only the exact active template',
    (tester) async {
      final fixture = _RoutineOrderFixture();
      await prepareOrder(tester, fixture);
      await tap(tester, _orderConfirm);
      expect(find.text('Verified template order saved.'), findsOneWidget);
      final request = fixture.writes.single;
      expect(request.method, 'PUT');
      expect(request.path, _orderPath);
      expect(request.data, {'itemCodes': _codesAfter, 'expectedRevision': 1});
      expect(fixture.requests.where((r) => r.path == _day), isEmpty);
      await tap(tester, 'Back to routines');
      await tap(tester, 'Opening routine');
      expect(find.textContaining('Frozen template version 1'), findsOneWidget);
      await tester.runAsync(() async {
        final actor = (await directory.memberships()).single;
        final current = (await directory.operationalRoutines(
          actor,
        )).templates.single;
        expect(current.orderedCodes, [
          RoutineCode.layout,
          RoutineCode.sharedAreas,
        ]);
        final original = await directory.operationalRoutineDay(actor, current);
        expect(original.day!.items.map((item) => item.code), [
          RoutineCode.sharedAreas,
          RoutineCode.layout,
        ]);
      });
      expect(fixture.requests.where((r) => r.method != 'GET'), hasLength(1));
    },
  );

  for (final unavailable in ['read-only', 'retired']) {
    testWidgets('$unavailable template has no reorder action', (tester) async {
      final fixture = _RoutineOrderFixture()
        ..grant = unavailable != 'read-only'
        ..active = unavailable != 'retired';
      await open(tester, fixture, useDay: false);
      expect(find.text('Opening routine'), findsOneWidget);
      expect(find.text(_orderEntry), findsNothing);
      expect(find.text('Change items · Opening routine'), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final drift in ['day', 'revision', 'retired', 'grant', 'capability']) {
    testWidgets('$drift after review prevents template reorder', (
      tester,
    ) async {
      final fixture = _RoutineOrderFixture();
      await prepareOrder(tester, fixture);
      fixture
        ..today = drift == 'day' ? '2028-03-01' : _today
        ..revision = drift == 'revision' ? 2 : 1
        ..active = drift != 'retired'
        ..grant = drift != 'grant'
        ..capability = drift != 'capability';
      await tap(tester, _orderConfirm);
      expect(find.text('Verified template order saved.'), findsNothing);
      expect(find.text(_orderConfirm), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final issue in [
    'lost',
    'ranged',
    'wrong receipt',
    'wrong readback',
    'revoked',
  ]) {
    testWidgets(
      '$issue cannot falsely acknowledge a new order or repeat the write',
      (tester) async {
        final fixture = _RoutineOrderFixture();
        await prepareOrder(tester, fixture);
        fixture
          ..unknown = issue == 'lost'
          ..partial = issue == 'ranged'
          ..wrongReceipt = issue == 'wrong receipt'
          ..wrongReadback = issue == 'wrong readback'
          ..revokeAfter = issue == 'revoked';
        await tap(tester, _orderConfirm);
        expect(find.text('Verified template order saved.'), findsNothing);
        expect(find.text(_orderConfirm), findsNothing);
        if (issue == 'ranged') {
          expect(fixture.writes.single.cancelToken?.isCancelled, isTrue);
        }
        if (issue != 'revoked') {
          await tap(tester, 'Check this exact template');
          expect(
            find.text('This exact order is recorded on the template.'),
            issue == 'wrong readback' ? findsNothing : findsOneWidget,
          );
        } else {
          expect(find.text('Check this exact template'), findsNothing);
        }
        expect(fixture.writes, hasLength(1));
      },
    );
  }

  test(
    'template reorder rejects added members and never repeats a possibly sent revision',
    () async {
      final fixture = _RoutineOrderFixture()
        ..unknown = true
        ..commit = false;
      await signIn(fixture);
      final actor = (await directory.memberships()).single;
      final row = (await directory.operationalRoutines(actor)).templates.single;
      final token = CancelToken();
      await expectLater(
        directory.reviewRoutineTemplateOrder(actor, row, [
          RoutineCode.sharedAreas,
          RoutineCode.equipment,
        ], cancel: token),
        invalid,
      );
      Future<ReviewedRoutineTemplateOrder> prepare() =>
          directory.reviewRoutineTemplateOrder(
            actor,
            row,
            row.orderedCodes.reversed.toList(),
            cancel: token,
          );
      final a = await prepare(), b = await prepare();
      final dispositions = await Future.wait([
        directory.saveRoutineTemplateOrder(actor, a, cancel: token),
        directory.saveRoutineTemplateOrder(actor, b, cancel: token),
      ]);
      expect(
        dispositions,
        unorderedEquals([
          RoutineTemplateOrderResult.uncertain,
          RoutineTemplateOrderResult.notSent,
        ]),
      );
      expect(fixture.writes, hasLength(1));
    },
  );

  testWidgets(
    'template reorder relock cancels the operation and hides the late result',
    (tester) async {
      final pending = Completer<void>();
      final fixture = _RoutineOrderFixture()..pendingWrite = pending;
      await prepareOrder(tester, fixture);
      await tap(tester, _orderConfirm, settle: false);
      for (var frame = 0; frame < 45 && fixture.writes.isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final sent = fixture.writes.single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(sent.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Verified template order saved.'), findsNothing);
      expect(find.text(_orderConfirm), findsNothing);
      expect(fixture.writes, hasLength(1));
    },
  );
  testWidgets('missing kind can be explicitly reviewed and created once from the catalogue', (tester) async {
    final fixture = _RoutineOrderFixture()..initialClosing = true;
    Future<void> press(String label) async {
      final target = find.text(label);
      final scrollable = find.byType(Scrollable).first;
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 145, maxScrolls: 80, scrollable: scrollable);
      }
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }
    try {
      await open(tester, fixture, useDay: false);
      expect(find.text('Create Opening routine template'), findsNothing);
      await press('Create Closing routine template');
      expect(fixture.writes, isEmpty);
      await press('Shared areas ready');
      await press('Equipment stored');
      expect(fixture.writes, isEmpty);
      await press('Review new template');
      expect(fixture.writes, isEmpty);
      final confirm = find.widgetWithText(FilledButton, 'Confirm initial template');
      await tester.scrollUntilVisible(confirm, 145, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await press('I confirm the reviewed kind and ordered items');
      await press('Confirm initial template');
      expect(find.text('The exact initial template was verified as recorded.'), findsOneWidget);
      expect(fixture.writes, hasLength(1));
      expect(fixture.writes.single.path, '$_templates/CLOSING');
      expect(fixture.writes.single.data, {
        'expectedRevision': 0, 'itemCodes': ['SHARED_AREAS_READY', 'EQUIPMENT_STORED'],
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  const membershipEntry = 'Change items · Opening routine';
  const membershipReview = 'Review template item changes';
  const membershipConfirm = 'Confirm template items once';
  const memberCodes = ['SHARED_AREAS_READY', 'CLASSROOM_LAYOUT_READY', 'EQUIPMENT_STORED'];

  Future<void> prepareMembership(WidgetTester tester, _RoutineOrderFixture fixture) async {
    fixture.resultingCodes = memberCodes;
    await open(tester, fixture, useDay: false);
    await tap(tester, membershipEntry);
    final before = fixture.requests.length;
    await tap(tester, 'Equipment stored');
    expect(fixture.requests, hasLength(before));
    await tap(tester, membershipReview);
    expect(fixture.writes, isEmpty);
    await tester.scrollUntilVisible(find.text(membershipConfirm), 145,
      scrollable: find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,membershipConfirm)).onPressed,isNull);
    await tap(tester, 'Confirm changing exactly these future template items', step: -145);
  }

  testWidgets('separate membership review records one exact CAS and preserves opened day items', (tester) async {
    final fixture = _RoutineOrderFixture();
    try {
      await prepareMembership(tester, fixture);
      await tap(tester, membershipConfirm);
      expect(find.text('Verified template item change recorded.'), findsOneWidget);
      expect(fixture.writes.single.path,_orderPath);
      expect(fixture.writes.single.method,'PUT');
      expect(fixture.writes.single.data,{'expectedRevision':1,'itemCodes':memberCodes});
      expect(fixture.requests.where((r)=>r.path==_day),isEmpty);
      await tap(tester,'Back to routines');
      await tap(tester,'Opening routine');
      expect(find.textContaining('Frozen template version 1'),findsOneWidget);
      await tester.runAsync(() async {
        final actor=(await directory.memberships()).single;
        final current=(await directory.operationalRoutines(actor)).templates.single;
        expect(current.orderedCodes,[RoutineCode.sharedAreas,RoutineCode.layout,RoutineCode.equipment]);
        final old=await directory.operationalRoutineDay(actor,current);
        expect(old.day!.items.map((item)=>item.code),[RoutineCode.sharedAreas,RoutineCode.layout]);
      });
      expect(fixture.writes,hasLength(1));
    } finally { await tester.pumpWidget(const SizedBox.shrink()); }
  });


  testWidgets('empty and unchanged membership cannot enter review or send', (tester) async {
    final fixture=_RoutineOrderFixture();
    try {
      await open(tester,fixture,useDay:false);
      await tap(tester,membershipEntry);
      final before=fixture.requests.length;
      await tap(tester,'Shared areas ready');
      await tap(tester,'Classroom layout ready');
      await tester.scrollUntilVisible(find.text(membershipReview),145,
        scrollable:find.byType(Scrollable).first);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,membershipReview)).onPressed,isNull);
      await tap(tester,'Classroom layout ready',step:-145);
      await tap(tester,'Shared areas ready',step:-145);
      await tester.scrollUntilVisible(find.text(membershipReview),145,
        scrollable:find.byType(Scrollable).first);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,membershipReview)).onPressed,isNull);
      expect(fixture.requests,hasLength(before));
      expect(fixture.writes,isEmpty);
    } finally { await tester.pumpWidget(const SizedBox.shrink()); }
  });

  testWidgets('membership loss is read-only recovery and cannot resend', (tester) async {
    final fixture = _RoutineOrderFixture()..unknown=true;
    try {
      await prepareMembership(tester,fixture);
      await tap(tester,membershipConfirm);
      expect(find.text('The change could not be confirmed. Do not resend this template revision.'),findsOneWidget);
      expect(find.text(membershipConfirm),findsNothing);
      final before=fixture.writes.length;
      await tap(tester,'Check exact template items only');
      expect(find.text('The exact new items and order are recorded. This read does not prove which request changed them.'),findsOneWidget);
      expect(fixture.writes,hasLength(before));
      expect(before,1);
      expect(fixture.requests.where((r)=>r.path==_day),isEmpty);
    } finally { await tester.pumpWidget(const SizedBox.shrink()); }
  });

  testWidgets('membership review then current capability loss sends nothing', (tester) async {
    final fixture = _RoutineOrderFixture();
    try {
      await prepareMembership(tester, fixture);
      fixture.capability=false;
      await tap(tester,membershipConfirm);
      expect(find.text('No template change was sent. Reload the current template before editing.'),findsOneWidget);
      expect(fixture.writes,isEmpty);
      expect(find.text(membershipConfirm),findsNothing);
    } finally { await tester.pumpWidget(const SizedBox.shrink()); }
  });

  testWidgets('membership held write loses owned lease and never displays late receipt', (tester) async {
    final pending=Completer<void>();
    final fixture=_RoutineOrderFixture()..pendingWrite=pending;
    try {
      await prepareMembership(tester, fixture);
      await tap(tester,membershipConfirm,settle:false);
      for(var frame=0;frame<45&&fixture.writes.isEmpty;frame++){
        await tester.pump(const Duration(milliseconds:25));
      }
      final sent=fixture.writes.single;
      session.suspendProtectedReads();
      expect(sent.cancelToken?.isCancelled,isTrue);
      await tester.pumpAndSettle();
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Verified template item change recorded.'),findsNothing);
      expect(find.text(membershipConfirm),findsNothing);
      expect(fixture.writes,hasLength(1));
    } finally {
      if(!pending.isCompleted)pending.complete();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('same-generation bearer rotation during held catalogue never offers its stale membership selection', (tester) async {
    final oldReply=Completer<void>(), newReply=Completer<void>();
    final fixture=_RoutineOrderFixture()
      ..pendingCatalogue=oldReply
      ..pendingRotatedCatalogue=newReply;
    try {
      await open(tester,fixture,useDay:false,settleCatalogue:false);
      for(var frame=0;frame<45 && !fixture.requests.any((r)=>r.path==_templates);frame++){
        await tester.pump(const Duration(milliseconds:25));
      }
      final oldRequest=fixture.requests.singleWhere((r)=>r.path==_templates);
      final oldLease=await session.access();
      expect(oldRequest.headers['Authorization'],'Bearer ${oldLease.token}');
      expect(find.text(membershipEntry),findsNothing);
      final account=session.generation, epoch=session.protectedReadEpoch;
      final rotated=await session.access(rejected:oldLease);
      expect(session.generation,account);
      expect(session.protectedReadEpoch,epoch);
      expect(session.isCurrentBearer(oldLease),isFalse);
      expect(session.isCurrentBearer(rotated),isTrue);
      expect(rotated.token,isNot(oldLease.token));
      // No new frame or new current catalogue reply was required to retire
      // the old bearer. A late old response cannot create a selection.
      expect(fixture.writes,isEmpty);
      oldReply.complete();
      for(var frame=0;frame<20;frame++){
        await tester.pump(const Duration(milliseconds:25));
      }
      expect(find.text(membershipEntry),findsNothing);
      expect(find.text('Change routine template items'),findsNothing);
      expect(fixture.writes,isEmpty);
      for(final request in fixture.requests.where((r)=>r.path==_templates&&r!=oldRequest)){
        expect(request.headers['Authorization'],'Bearer ${rotated.token}');
      }
    } finally {
      if(!oldReply.isCompleted)oldReply.complete();
      if(!newReply.isCompleted)newReply.complete();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('idle exact lease expiry refuses stale pre-frame confirmation and clears membership proposal', (tester) async {
    final fixture=_RoutineOrderFixture();
    try {
      await prepareMembership(tester,fixture);
      await tester.scrollUntilVisible(find.text(membershipConfirm),145,
        scrollable:find.byType(Scrollable).first);
      final confirm=tester.widget<FilledButton>(find.widgetWithText(FilledButton,membershipConfirm)).onPressed;
      expect(confirm,isNotNull);
      final lease=await session.access();
      final account=session.generation, epoch=session.protectedReadEpoch;
      clock=clock.add(const Duration(days:1));
      expect(session.generation,account);
      expect(session.protectedReadEpoch,epoch);
      expect(session.isCurrentBearer(lease),isFalse);
      final before=fixture.requests.length;
      // Invoke the old rendered callback before any repaint. It must
      // synchronously refuse an expired lease rather than dispatching.
      confirm!();
      expect(fixture.requests,hasLength(before));
      expect(fixture.writes,isEmpty);
      await tester.pump(const Duration(seconds:1));
      await tester.pumpAndSettle();
      expect(find.text(membershipConfirm),findsNothing);
      expect(find.text('Review the exact template version and ordered membership'),findsNothing);
      expect(find.text('New items'),findsNothing);
      expect(find.text('3. Equipment stored'),findsNothing);
      expect(fixture.writes,isEmpty);
    } finally { await tester.pumpWidget(const SizedBox.shrink()); }
  });

}
