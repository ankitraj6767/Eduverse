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
    show AppLifecycleState, FilledButton, Scrollable, Size, TextField;

import 'my_children_test.dart' show membershipPath;
import 'support/staff_followup_create_trace.dart';
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, issued, now;

const _root = '/api/v1/schools/$schoolId/staff-followups';
const _cap = '$_root/capabilities';
const _mine = '$_root/mine';
const _recordId = '3baed394-76d5-41ed-8568-000000000001';
const _exact = '$_mine/$_recordId';
const _schoolClock = {
  'schoolToday': '2028-02-28',
  'latestDueOn': '2028-05-28',
  'timezone': 'Asia/Kathmandu',
};
const _immutablePost = {
  'kind': 'CHECK_SHARED_EQUIPMENT',
  'priority': 'HIGH',
  'dueOn': '2028-02-29',
  'expectedSchoolDay': '2028-02-28',
  'expectedTimezone': 'Asia/Kathmandu',
};
const _record = {
  'id': _recordId,
  'kind': 'CHECK_SHARED_EQUIPMENT',
  'priority': 'HIGH',
  'dueOn': '2028-02-29',
  'timezone': 'Asia/Kathmandu',
  'state': 'OPEN',
  'revision': 1,
};
final _terminal = {..._record, 'state': 'COMPLETED', 'revision': 2};

FollowupCreateTraceStep _capability([int status = 200]) => (
  method: 'GET',
  path: _cap,
  reply: (_) => followupTraceJson(status, _schoolClock),
);
FollowupCreateTraceStep _post([int status = 201, Object? data = _record]) => (
  method: 'POST',
  path: _mine,
  reply: (_) => followupTraceJson(status, data),
);
FollowupCreateTraceStep _exactRow([int status = 200, Object? data = _record]) =>
    (
      method: 'GET',
      path: _exact,
      reply: (_) => followupTraceJson(status, data),
    );

const _twoListProofs = 2;

/// Supplies only the ordinary verified list/picker GETs. All other requests,
/// including each capability, exact lookup and serialized POST, use the
/// independently checked transport script.
final class _ViewTransport implements HttpClientAdapter {
  _ViewTransport(
    List<FollowupCreateTraceStep> script, {
    this.hasGrant = true,
    this.records = const [],
  }) : flow = StaffFollowupCreateTrace(
         school: schoolId,
         bearer: 'access-initial',
         reviewed: _immutablePost,
         script: script,
       );

  final StaffFollowupCreateTrace flow;
  final bool hasGrant;
  final List<Object?> records;
  final invalidReads = <Object>[];
  int listReads = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions req,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (req.method == 'GET' &&
        (req.path == membershipPath || req.path == _mine)) {
      try {
        expect(req.uri.origin, 'https://api.example.test');
        expect(req.followRedirects, isFalse);
        expect(req.headers['Authorization'], 'Bearer access-initial');
        expect(req.headers['Cache-Control'], 'no-store');
        expect(data, isNull);
        if (req.path == membershipPath) {
          expect(req.queryParameters, isEmpty);
          return followupTraceJson(200, [
            {
              ...allowedSchool,
              'permissions': [if (hasGrant) 'staff_followups.own'],
            },
          ]);
        }
        expect(req.queryParameters, {'limit': 30});
        listReads++;
        return followupTraceJson(200, records);
      } catch (error) {
        invalidReads.add(error);
        rethrow;
      }
    }
    return flow.fetch(req, data, cancel);
  }

  void done({required int posts, int lists = 1}) {
    expect(invalidReads, isEmpty);
    expect(listReads, lists);
    flow.expectFinished(expectedPosts: posts);
  }

  @override
  void close({bool force = false}) => flow.close(force: force);
}

void main() {
  late WorkspaceSession session;
  late DateTime clock;
  late Dio dio;

  setUp(() {
    final auth = FakeAuth()
      ..onRefresh = (_) => issued('access-initial', refresh: 'refresh-initial');
    clock = now;
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  List<FollowupCreateTraceStep> initialList() =>
      List.generate(_twoListProofs, (_) => _capability());

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final finder = find.text(label).hitTestable();
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        100,
        maxScrolls: 35,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.tap(finder);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> open(
    WidgetTester tester,
    _ViewTransport transport, {
    bool followups = true,
  }) async {
    dio.httpClientAdapter = transport;
    await session.restore();
    await session.signIn();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, SchoolDirectory(dio, session)),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Oak Grove');
    if (followups) await tap(tester, 'My operational follow-ups');
  }

  Future<void> fill(WidgetTester tester, {String due = '2028-02-29'}) async {
    await tap(tester, 'Check shared equipment');
    await tap(tester, 'High');
    final field = find.byType(TextField);
    if (field.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        field,
        100,
        maxScrolls: 20,
        scrollable: find.byType(Scrollable).first,
      );
    } else {
      await tester.ensureVisible(field);
    }
    await tester.enterText(field, due);
    await tester.pumpAndSettle();
  }

  Future<void> review(WidgetTester tester) async {
    await tap(tester, 'New follow-up');
    await fill(tester);
    await tap(tester, 'Review follow-up');
    expect(find.text('Review private follow-up'), findsOneWidget);
    expect(find.text('Due school date: 2028-02-29'), findsOneWidget);
    expect(find.text('School time zone: Asia/Kathmandu'), findsOneWidget);
  }

  void noReceipt() {
    expect(find.text('Follow-up recorded'), findsNothing);
    expect(find.text('This follow-up was already recorded'), findsNothing);
    expect(find.textContaining(_recordId), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(RegExp.escape(_recordId))),
      findsNothing,
    );
  }

  testWidgets(
    'authorized input, review and exact confirmation work at 320px with large text',
    (tester) async {
      final finalCap = Completer<ResponseBody>();
      final transport = _ViewTransport([
        ...initialList(),
        _capability(),
        _capability(),
        _post(),
        _exactRow(200, _terminal),
        (method: 'GET', path: _cap, reply: (_) => finalCap.future),
      ]);
      await open(tester, transport);
      expect(find.text('New follow-up'), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(320, 805));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpAndSettle();
      await tap(tester, 'New follow-up');
      expect(find.text('New private follow-up'), findsOneWidget);
      expect(find.text('Create follow-up'), findsNothing);
      expect(transport.flow.posts, 0);
      await fill(tester, due: '2028-02-30');
      await tap(tester, 'Review follow-up');
      expect(find.textContaining('Enter a valid school date'), findsOneWidget);
      expect(transport.flow.posts, 0);
      await tester.enterText(find.byType(TextField), '2028-02-29');
      await tap(tester, 'Review follow-up');
      expect(find.text('Review private follow-up'), findsOneWidget);
      expect(find.text('Priority: High'), findsOneWidget);
      expect(find.text('Due school date: 2028-02-29'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Review private follow-up')),
        findsOneWidget,
      );
      final button = find
          .widgetWithText(FilledButton, 'Create follow-up')
          .hitTestable();
      if (button.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          button,
          95,
          maxScrolls: 10,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(button, findsOneWidget);
      await tester.tap(button);
      // The action is still mounted until the next frame.
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(transport.flow.posts, 1);
      _expectPending();
      noReceipt();
      expect(find.text('Create follow-up'), findsNothing);
      finalCap.complete(followupTraceJson(200, _schoolClock));
      await tester.pumpAndSettle();
      expect(find.text('Follow-up recorded'), findsOneWidget);
      expect(find.text('Recorded state: Completed'), findsOneWidget);
      expect(find.textContaining(_recordId), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(_recordId))),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      transport.done(posts: 1);
    },
  );

  testWidgets('no authoring without existing own grant', (tester) async {
    final transport = _ViewTransport([], hasGrant: false);
    await open(tester, transport, followups: false);
    expect(find.text('My operational follow-ups'), findsNothing);
    expect(find.text('New follow-up'), findsNothing);
    transport.done(posts: 0, lists: 0);
  });

  testWidgets('a denied list never exposes a create affordance', (
    tester,
  ) async {
    final transport = _ViewTransport([_capability(403)]);
    await open(tester, transport);
    expect(find.text('New follow-up'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    transport.done(posts: 0, lists: 0);
  });

  testWidgets(
    'definite preflight no-send returns to a new review without an ambiguity warning',
    (tester) async {
      final transport = _ViewTransport([
        ...initialList(),
        _capability(),
        _capability(206),
        ...initialList(),
      ]);
      await open(tester, transport);
      await review(tester);
      await tap(tester, 'Create follow-up');
      expect(find.textContaining('This request was not sent.'), findsOneWidget);
      expect(find.text('Check whether this follow-up was recorded'), findsNothing);
      await tap(tester, 'Back to my follow-ups');
      expect(find.text('Leave this follow-up?'), findsNothing);
      expect(find.text('New follow-up'), findsOneWidget);
      transport.done(posts: 0, lists: 2);
    },
  );

  testWidgets(
    'incomplete new capability never uses default clock, editor or write',
    (tester) async {
      final transport = _ViewTransport([...initialList(), _capability(206)]);
      await open(tester, transport);
      await tap(tester, 'New follow-up');
      expect(find.textContaining('This request was not sent.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Review follow-up'), findsNothing);
      noReceipt();
      transport.done(posts: 0);
    },
  );

  testWidgets(
    'unknown shows one deliberate read-only observation and existing result',
    (tester) async {
      final transport = _ViewTransport([
        ...initialList(),
        _capability(),
        _capability(),
        _post(503),
        (method:'POST',path:'$_mine/creation-observation',reply:(_)=>followupTraceJson(200,_terminal)),
        _exactRow(200, _terminal),
      ]);
      await open(tester, transport);
      await review(tester);
      expect(transport.flow.posts, 0);
      await tap(tester, 'Create follow-up');
      expect(find.textContaining('We could not confirm'), findsOneWidget);
      expect(
        find.textContaining('This checks the original operation without sending it again.'),
        findsOneWidget,
      );
      expect(find.text('Check this exact follow-up'), findsNothing);
      expect(find.text('Create follow-up'), findsNothing);
      noReceipt();
      await tap(tester, 'Check whether this follow-up was recorded');
      expect(find.text('This follow-up was already recorded'), findsOneWidget);
      expect(find.text('Recorded state: Completed'), findsOneWidget);
      expect(find.text('Check whether this follow-up was recorded'), findsNothing);
      transport.done(posts: 2);
    },
  );

  testWidgets('held observation expires before response and cannot revive after clock rollback', (tester) async {
    var listening=false,detached=false, delivered=0;
    final held=StreamController<Uint8List>.broadcast(onListen:(){listening=true;},onCancel:(){detached=true;});
    final transport=_ViewTransport([
      ...initialList(),_capability(),_capability(),_post(503),
      (method:'POST',path:'$_mine/creation-observation',reply:(_)=>ResponseBody(
        held.stream.map((chunk) { delivered++; return chunk; }),200,headers:{'content-type':['application/json'],'cache-control':['no-store']})),
    ]);
    await open(tester,transport);
    await review(tester);
    await tap(tester,'Create follow-up');
    await tap(tester,'Check whether this follow-up was recorded',settle:false);
    // The trace drains the serialized request body before yielding headers.
    // Wait in guarded widget pumps for actual response-stream subscription.
    for (var i = 0; i < 40 && !listening; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(transport.flow.requests.last.path, '$_mine/creation-observation');
    expect(transport.flow.posts, 2);
    expect(listening,isTrue);
    held.add(Uint8List.fromList(utf8.encode('{"id":')));
    for (var i = 0; i < 30 && delivered == 0; i++) {
      await tester.pump();
    }
    expect(delivered, 1);
    clock=now.add(const Duration(minutes:6));
    await tester.pump(const Duration(seconds:1));
    for (var i = 0; i < 30 && !detached; i++) {
      await tester.pump();
    }
    expect(detached,isTrue);
    expect(held.hasListener, isFalse);
    expect(transport.flow.requests.last.cancelToken?.isCancelled,isTrue);
    expect(find.text('Create follow-up'),findsNothing);
    expect(find.text('Check whether this follow-up was recorded'),findsNothing);
    clock=now;
    held.add(Uint8List.fromList(utf8.encode('"$_recordId"}')));
    final closed = Completer<void>();
    unawaited(held.close().then<void>((_) => closed.complete()));
    for (var i = 0; i < 30 && !closed.isCompleted; i++) {
      await tester.pump();
    }
    expect(closed.isCompleted, isTrue);
    await tester.pumpAndSettle();
    expect(delivered, 1);
    expect(find.text('Recorded state: Completed'),findsNothing);
    expect(find.text('This follow-up was already recorded'),findsNothing);
    transport.done(posts:2);
  });

  testWidgets('observed receipt expires and clock rollback does not revive it', (tester) async {
    final transport = _ViewTransport([
      ...initialList(),_capability(),_capability(),_post(503),
      (method:'POST',path:'$_mine/creation-observation',reply:(_)=>followupTraceJson(200,_terminal)),
      _exactRow(200,_terminal),
    ]);
    await open(tester,transport);
    await review(tester);
    await tap(tester,'Create follow-up');
    await tap(tester,'Check whether this follow-up was recorded');
    expect(find.text('Recorded state: Completed'),findsOneWidget);
    clock=now.add(const Duration(minutes:6));
    await tester.pump(const Duration(seconds:1));
    expect(find.text('Recorded state: Completed'),findsNothing);
    expect(find.text('Create follow-up'),findsNothing);
    clock=now;
    await tester.pump(const Duration(seconds:1));
    expect(find.text('Recorded state: Completed'),findsNothing);
    transport.done(posts:2);
  });

  testWidgets(
    'known candidate recovery is exact GET only, no unwanted edit or POST',
    (tester) async {
      final transport = _ViewTransport([
        ...initialList(),
        _capability(),
        _capability(),
        _post(),
        _exactRow(206),
        _exactRow(),
        _capability(),
      ]);
      await open(tester, transport);
      await review(tester);
      await tap(tester, 'Create follow-up');
      expect(
        find.textContaining('Checking again does not send it again.'),
        findsOneWidget,
      );
      expect(find.text('Check whether this follow-up was recorded'), findsNothing);
      expect(find.text('Edit choices'), findsNothing);
      noReceipt();
      await tap(tester, 'Check this exact follow-up');
      expect(find.text('Follow-up recorded'), findsOneWidget);
      transport.done(posts: 1);
    },
  );

  for (final status in [401, 403, 404]) {
    testWidgets(
      'final access loss $status removes all choices and receipt after exactly one write',
      (tester) async {
        final transport = _ViewTransport([
          ...initialList(),
          _capability(),
          _capability(),
          _post(),
          _exactRow(),
          _capability(status),
        ]);
        await open(tester, transport);
        await review(tester);
        await tap(tester, 'Create follow-up');
        expect(find.text('Follow-up unavailable'), findsOneWidget);
        expect(find.text('Category: Check shared equipment'), findsNothing);
        expect(find.text('Check whether this follow-up was recorded'), findsNothing);
        expect(find.text('Check this exact follow-up'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        noReceipt();
        transport.done(posts: 1);
      },
    );
  }

  for (final deniedAt in ['own GET', 'final capability']) {
    testWidgets(
      'denied $deniedAt after a write blocks a fresh attempt in this pane',
      (tester) async {
        final transport = _ViewTransport([
          ...initialList(),
          _capability(),
          _capability(),
          _post(),
          if (deniedAt == 'own GET')
            _exactRow(403)
          else ...[
            _exactRow(),
            _capability(403),
          ],
          ...initialList(),
        ]);
        await open(tester, transport);
        await review(tester);
        await tap(tester, 'Create follow-up');
        expect(find.text('Follow-up unavailable'), findsOneWidget);
        expect(find.text('Category: Check shared equipment'), findsNothing);
        expect(find.text('Check whether this follow-up was recorded'), findsNothing);
        expect(find.text('Check this exact follow-up'), findsNothing);
        noReceipt();
        await tap(tester, 'Back to my follow-ups');
        expect(find.text('Leave this follow-up?'), findsOneWidget);
        expect(find.textContaining('may already be recorded'), findsOneWidget);
        expect(find.text('New follow-up'), findsNothing);
        await tap(tester, 'Leave and check my follow-ups');
        expect(
          find.textContaining('The previous request may already be recorded'),
          findsOneWidget,
        );
        expect(find.text('No follow-ups match this view.'), findsOneWidget);
        expect(find.text('New follow-up'), findsNothing);
        noReceipt();
        transport.done(posts: 1, lists: 2);
      },
    );
  }

  testWidgets(
    'verified completion clears an old leave prompt without hiding the receipt',
    (tester) async {
      final gate = Completer<ResponseBody>();
      final transport = _ViewTransport([
        ...initialList(),
        _capability(),
        _capability(),
        _post(),
        _exactRow(),
        (method: 'GET', path: _cap, reply: (_) => gate.future),
      ]);
      await open(tester, transport);
      await review(tester);
      await tap(tester, 'Create follow-up');
      await tap(tester, 'Back to my follow-ups');
      expect(find.text('Leave this follow-up?'), findsOneWidget);
      final staleLeave = tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Leave and check my follow-ups'),
          )
          .onPressed!;
      gate.complete(followupTraceJson(200, _schoolClock));
      await tester.pumpAndSettle();
      expect(find.text('Leave this follow-up?'), findsNothing);
      expect(find.text('Follow-up recorded'), findsOneWidget);
      staleLeave();
      await tester.pumpAndSettle();
      expect(find.text('Follow-up recorded'), findsOneWidget);
      expect(find.text('New follow-up'), findsNothing);
      transport.done(posts: 1);
    },
  );

  testWidgets(
    'explicit Back warns about an unresolved request and returns for a read only',
    (tester) async {
      final transport = _ViewTransport(
        [
          ...initialList(),
          _capability(),
          _capability(),
          _post(503),
          ...initialList(),
        ],
        records: [_record],
      );
      await open(tester, transport);
      await review(tester);
      await tap(tester, 'Create follow-up');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Leave this follow-up?'), findsOneWidget);
      expect(
        find.textContaining('Leaving does not undo the request.'),
        findsOneWidget,
      );
      expect(find.text('Check whether this follow-up was recorded'), findsNothing);
      await tap(tester, 'Stay here');
      expect(find.text('Check whether this follow-up was recorded'), findsOneWidget);
      await tap(tester, 'Back to my follow-ups');
      await tap(tester, 'Leave and check my follow-ups');
      expect(
        find.textContaining('The previous request may already be recorded'),
        findsOneWidget,
      );
      expect(find.text('New follow-up'), findsNothing);
      expect(find.text('Check shared equipment'), findsOneWidget);
      transport.done(posts: 1, lists: 2);
    },
  );

  testWidgets(
    'final capability arriving after relock cannot redisplay a receipt',
    (tester) async {
      final gate = Completer<ResponseBody>();
      final transport = _ViewTransport([
        ...initialList(),
        _capability(),
        _capability(),
        _post(),
        _exactRow(),
        (method: 'GET', path: _cap, reply: (_) => gate.future),
        ...initialList(),
        _capability(),
      ]);
      await open(tester, transport);
      await review(tester);
      await tap(tester, 'Create follow-up');
      _expectPending();
      expect(transport.flow.requests.last.path, _cap);
      final pending = transport.flow.requests.last.cancelToken;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'), findsOneWidget);
      expect(pending?.isCancelled, isTrue);
      noReceipt();
      expect(find.text('Review private follow-up'), findsNothing);
      gate.complete(followupTraceJson(200, _schoolClock));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      noReceipt();
      await tap(tester, 'Oak Grove');
      await tap(tester, 'My operational follow-ups');
      await tap(tester, 'New follow-up');
      expect(find.text('New private follow-up'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );
      expect(find.text('Create follow-up'), findsNothing);
      transport.done(posts: 1, lists: 2);
    },
  );

  testWidgets(
    'sign out during pending POST destroys editor, retry and late result',
    (tester) async {
      final gate = Completer<ResponseBody>();
      final transport = _ViewTransport([
        ...initialList(),
        _capability(),
        _capability(),
        (method: 'POST', path: _mine, reply: (_) => gate.future),
      ]);
      await open(tester, transport);
      await review(tester);
      await tap(tester, 'Create follow-up');
      _expectPending();
      expect(transport.flow.posts, 1);
      final request = transport.flow.requests.last.cancelToken;
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your workspace'), findsOneWidget);
      expect(request?.isCancelled, isTrue);
      gate.complete(followupTraceJson(201, _record));
      await tester.pumpAndSettle();
      noReceipt();
      expect(find.text('Check whether this follow-up was recorded'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      transport.done(posts: 1);
    },
  );
}

void _expectPending() =>
    expect(find.text('Saving and checking the follow-up.'), findsOneWidget);
