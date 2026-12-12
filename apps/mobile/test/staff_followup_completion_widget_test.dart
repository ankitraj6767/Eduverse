import 'dart:async';
import 'dart:collection';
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
    show AppLifecycleState, FilledButton, Scrollable, Size;

import 'my_children_test.dart' show membershipPath;
import 'support/staff_followup_create_trace.dart' show followupTraceJson;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, issued, now;

const _root = '/api/v1/schools/$schoolId/staff-followups';
const _cap = '$_root/capabilities';
const _mine = '$_root/mine';
const _id = '3baed394-76d5-41ed-8568-000000000001';
const _exact = '$_mine/$_id';
const _state = '$_exact/state';
const _reviewLabel = 'Review marking complete';
const _completeLabel = 'Mark complete in list';
const _label = 'Check shared equipment';
const _completeSuccess = 'Marked complete in your list';
const _reviewDismiss = 'Review dismissal';
const _dismissAction = 'Dismiss in list';
const _dismissSuccess = 'Dismissed in your list';
const _warning = 'Leave this update?';
const _leave = 'Leave and check my follow-ups';
const _observedAction = 'Check this exact follow-up';
const _back = 'Back to follow-up details';
const _clock = {
  'schoolToday': '2028-03-01',
  'latestDueOn': '2028-05-30',
  'timezone': 'Asia/Kathmandu',
};
const _open = {
  'id': _id,
  'kind': 'CHECK_SHARED_EQUIPMENT',
  'priority': 'HIGH',
  'dueOn': '2028-02-29',
  'timezone': 'America/Los_Angeles',
  'state': 'OPEN',
  'revision': 1,
};
final _closed = {..._open, 'state': 'COMPLETED', 'revision': 2};
final _dismissed = {..._open, 'state': 'DISMISSED', 'revision': 2};
const _receipt = {'id': _id, 'state': 'COMPLETED', 'revision': 2};
const _dismissReceipt = {'id': _id, 'state': 'DISMISSED', 'revision': 2};

typedef _Step = ({
  String method,
  String path,
  FutureOr<ResponseBody> Function(RequestOptions) respond,
});

_Step _c([int status = 200]) => (
  method: 'GET',
  path: _cap,
  respond: (_) => followupTraceJson(status, _clock),
);
_Step _e([
  Object? row = _open,
  int status = 200,
  Map<String, List<String>> headers = const {},
]) => (
  method: 'GET',
  path: _exact,
  respond: (_) => followupTraceJson(status, row, overrides: headers),
);
_Step _put([int status = 200]) => (
  method: 'PUT',
  path: _state,
  respond: (_) => followupTraceJson(status, _receipt),
);
_Step _waiting(
  String path,
  String method,
  Completer<RequestOptions> sent,
  Completer<ResponseBody> received,
) => (
  method: method,
  path: path,
  respond: (request) {
    sent.complete(request);
    return received.future;
  },
);
List<_Step> _list([Object? row = _open]) => [
  _c(),
  (method: 'GET', path: _mine, respond: (_) => followupTraceJson(200, [row])),
  _c(),
];
List<_Step> _detail([Object? row = _open]) => [_c(), _e(row), _c()];
List<_Step> _preflight() => [_c(), _e()];

final class _Probe implements HttpClientAdapter {
  _Probe(
    Iterable<_Step> script, {
    this.hasGrant = true,
    this.allowPriorDetailFinalProof = false,
    this.expectedTerminal = 'COMPLETED',
  }) : _steps = Queue.of(script);
  final Queue<_Step> _steps;
  final bool hasGrant;
  final bool allowPriorDetailFinalProof;
  final String expectedTerminal;
  int priorFinalProofs = 0;
  final _violations = <Object>[];
  int puts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    final _Step step;
    try {
      expect(request.uri.origin, 'https://api.example.test');
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.headers['Accept'], 'application/json');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(request.cancelToken, isNotNull);
      expect(
        request.queryParameters,
        request.path == _mine ? {'limit': 30} : {},
      );
      if (request.path == membershipPath) {
        expect(request.method, 'GET');
        expect(body, isNull);
        return followupTraceJson(200, [
          {
            ...allowedSchool,
            'permissions': [if (hasGrant) 'staff_followups.own'],
          },
        ]);
      }
      if (_steps.isEmpty &&
          allowPriorDetailFinalProof &&
          request.path == _cap &&
          request.method == 'GET') {
        priorFinalProofs++;
        return followupTraceJson(200, _clock);
      }
      expect(_steps, isNotEmpty, reason: 'Unexpected extra request');
      step = _steps.removeFirst();
      expect(request.path, step.path);
      expect(request.method, step.method);
      if (step.method == 'PUT') {
        expect(++puts, 1, reason: 'Never re-PUT a terminal update');
        expect(request.responseType, ResponseType.stream);
        expect(request.receiveDataWhenStatusError, isFalse);
        final wire = BytesBuilder();
        await for (final chunk in body!) {
          expect(wire.length + chunk.length, lessThanOrEqualTo(256));
          wire.add(chunk);
        }
        expect(jsonDecode(utf8.decode(wire.takeBytes())), {
          'expectedRevision': 1,
          'state': expectedTerminal,
        });
      } else {
        expect(body, isNull);
      }
    } catch (error) {
      _violations.add(error);
      rethrow;
    }
    return step.respond(request);
  }

  void done({required int writes}) {
    expect(_violations, isEmpty);
    expect(
      _steps,
      isEmpty,
      reason: 'Scoped proof did not reach expected terminal',
    );
    expect(puts, writes);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Dio dio;
  late WorkspaceSession session;

  setUp(() {
    final auth = FakeAuth()
      ..onRefresh = (_) => issued('access-initial', refresh: 'refresh-initial');
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(auth, MemoryVault(), now: () => now);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label).hitTestable();
    if (button.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        button,
        90,
        maxScrolls: 30,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> openList(
    WidgetTester tester,
    _Probe transport, {
    bool allowed = true,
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
    if (allowed) await tap(tester, 'My operational follow-ups');
  }

  Future<void> openReview(WidgetTester tester, _Probe trace) async {
    await openList(tester, trace);
    expect(find.text(_reviewLabel), findsNothing);
    await tap(tester, _label);
    expect(find.text('My follow-up details'), findsOneWidget);
    expect(find.text(_reviewLabel), findsOneWidget);
    await tap(tester, _reviewLabel);
    expect(find.text('Review marking complete'), findsOneWidget);
    expect(find.text(_completeLabel), findsOneWidget);
    expect(trace.puts, 0);
  }

  void noIdentifiers() {
    expect(find.textContaining(_id), findsNothing);
    expect(find.bySemanticsLabel(RegExp(RegExp.escape(_id))), findsNothing);
  }

  testWidgets(
    'verified open detail offers an explicit review, then exactly one PUT at 320px',
    (tester) async {
      final late = Completer<ResponseBody>();
      final started = Completer<RequestOptions>();
      final trace = _Probe([
        ..._list(),
        ..._detail(),
        ..._detail(),
        ..._preflight(),
        _put(),
        _e(_closed),
        _waiting(_cap, 'GET', started, late),
      ]);
      await openList(tester, trace);
      expect(find.text(_reviewLabel), findsNothing);
      await tap(tester, _label);
      expect(find.text('My follow-up details'), findsOneWidget);
      // Direct stock-red assertion before any other new UI operation.
      expect(find.text(_reviewLabel), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(320, 805));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpAndSettle();
      await tap(tester, _reviewLabel);
      expect(trace.puts, 0);
      expect(find.bySemanticsLabel(RegExp(_reviewLabel)), findsOneWidget);
      final disclaimer = find
          .textContaining('does not verify that the work was done')
          .hitTestable();
      if (disclaimer.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          disclaimer,
          90,
          maxScrolls: 10,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(disclaimer, findsOneWidget);
      final button = find
          .widgetWithText(FilledButton, _completeLabel)
          .hitTestable();
      if (button.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          button,
          90,
          maxScrolls: 10,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(started.isCompleted, isTrue);
      expect(trace.puts, 1);
      expect(find.text(_completeSuccess), findsNothing);
      expect(find.text(_completeLabel), findsNothing);
      noIdentifiers();
      late.complete(followupTraceJson(200, _clock));
      await tester.pumpAndSettle();
      expect(find.text(_completeSuccess), findsOneWidget);
      expect(find.text('Recorded state: Completed'), findsOneWidget);
      expect(tester.takeException(), isNull);
      noIdentifiers();
      trace.done(writes: 1);
    },
  );

  testWidgets('terminal row and absent grant never show a complete action', (
    tester,
  ) async {
    final trace = _Probe([..._list(_closed), ..._detail(_closed)]);
    await openList(tester, trace);
    await tap(tester, _label);
    expect(find.text('Recorded state: Completed'), findsOneWidget);
    expect(find.text(_reviewLabel), findsNothing);
    expect(find.text(_completeLabel), findsNothing);
    expect(find.text(_reviewDismiss), findsNothing);
    expect(find.text(_dismissAction), findsNothing);
    trace.done(writes: 0);
  });

  testWidgets(
    'no own grant cannot enter the private tool or its completion controls',
    (tester) async {
      final trace = _Probe([], hasGrant: false);
      await openList(tester, trace, allowed: false);
      expect(find.text('My operational follow-ups'), findsNothing);
      expect(find.text(_reviewLabel), findsNothing);
      expect(find.text(_reviewDismiss), findsNothing);
      expect(find.text(_dismissAction), findsNothing);
      trace.done(writes: 0);
    },
  );

  testWidgets(
    'complete private 200 exposes the exact OPEN detail with C/E/C only',
    (tester) async {
      final trace = _Probe([..._list(), ..._detail()]);
      await openList(tester, trace);
      await tap(tester, _label);
      expect(find.text('My follow-up details'), findsOneWidget);
      expect(find.text('Recorded state: Open'), findsOneWidget);
      noIdentifiers();
      trace.done(writes: 0);
    },
  );

  for (final (name, detail) in [
    ('partial', _e(_open, 206)),
    (
      'range on 200',
      _e(_open, 200, {
        'content-range': ['items 0-0/2'],
      }),
    ),
    (
      'no no-store',
      _e(_open, 200, {
        'cache-control': ['private'],
      }),
    ),
    ('denied', _e(_open, 403)),
  ]) {
    testWidgets(
      '$name exact OPEN detail never shows record or review authoring',
      (tester) async {
        final trace = _Probe([
          ..._list(),
          _c(),
          detail,
        ], allowPriorDetailFinalProof: true);
        await openList(tester, trace);
        await tap(tester, _label);
        expect(find.text('My follow-up details'), findsNothing);
        expect(find.text('Recorded state: Open'), findsNothing);
        expect(find.text(_reviewLabel), findsNothing);
        expect(find.text(_completeLabel), findsNothing);
        expect(find.text(_reviewDismiss), findsNothing);
        expect(find.text(_dismissAction), findsNothing);
        trace.done(writes: 0);
      },
    );
  }

  for (final (name, row, text) in [
    ('completed', _closed, 'Recorded state: Completed'),
    ('dismissed', _dismissed, 'Recorded state: Dismissed'),
    ('still open', _open, 'Recorded state: Open'),
  ]) {
    testWidgets(
      'ambiguous 409 $name displays observed current state without another PUT',
      (tester) async {
        final trace = _Probe([
          ..._list(),
          ..._detail(),
          ..._detail(),
          ..._preflight(),
          _put(409),
          _e(row),
          _c(),
        ]);
        await openReview(tester, trace);
        await tap(tester, _completeLabel);
        expect(find.text(_completeSuccess), findsNothing);
        expect(find.text(_completeLabel), findsNothing);
        expect(find.text('Retry this same reviewed request'), findsNothing);
        await tap(tester, _observedAction);
        expect(find.text('Current recorded follow-up'), findsOneWidget);
        expect(find.text(text), findsOneWidget);
        expect(find.text(_completeSuccess), findsNothing);
        expect(find.text(_completeLabel), findsNothing);
        expect(find.text(_reviewLabel), findsNothing);
        noIdentifiers();
        trace.done(writes: 1);
      },
    );
  }

  testWidgets(
    'network timeout cannot offer a repeat PUT; observation stays neutral',
    (tester) async {
      final trace = _Probe([
        ..._list(),
        ..._detail(),
        ..._detail(),
        ..._preflight(),
        (
          method: 'PUT',
          path: _state,
          respond: (RequestOptions request) {
            throw DioException(
              requestOptions: request,
              type: DioExceptionType.receiveTimeout,
            );
          },
        ),
        _e(_dismissed),
        _c(),
      ]);
      await openReview(tester, trace);
      await tap(tester, _completeLabel);
      expect(find.text(_completeSuccess), findsNothing);
      expect(find.text(_completeLabel), findsNothing);
      await tap(tester, _observedAction);
      expect(find.text('Current recorded follow-up'), findsOneWidget);
      expect(find.text('Recorded state: Dismissed'), findsOneWidget);
      expect(find.text(_completeSuccess), findsNothing);
      trace.done(writes: 1);
    },
  );

  testWidgets(
    'leaving an unconfirmed review without sending remains read-only',
    (tester) async {
      final trace = _Probe([
        ..._list(),
        ..._detail(),
        ..._detail(),
        ..._detail(),
      ]);
      await openReview(tester, trace);
      await tap(tester, _back);
      expect(find.text(_warning), findsNothing);
      expect(find.text('My follow-up details'), findsOneWidget);
      expect(find.text(_reviewLabel), findsOneWidget);
      expect(find.text(_completeLabel), findsNothing);
      trace.done(writes: 0);
    },
  );

  testWidgets(
    'connection loss then observed OPEN keeps the healthy exact detail read-only for this visit',
    (tester) async {
      final trace = _Probe([
        ..._list(),
        ..._detail(),
        ..._detail(),
        ..._preflight(),
        (
          method: 'PUT',
          path: _state,
          respond: (RequestOptions request) {
            throw DioException(
              requestOptions: request,
              type: DioExceptionType.connectionError,
            );
          },
        ),
        _e(),
        _c(),
        ..._detail(),
      ]);
      await openReview(tester, trace);
      await tap(tester, _completeLabel);
      await tap(tester, _observedAction);
      expect(find.text('Current recorded follow-up'), findsOneWidget);
      expect(find.text('Recorded state: Open'), findsOneWidget);
      expect(find.text(_completeSuccess), findsNothing);
      await tap(tester, _back);
      expect(find.text('My follow-up details'), findsOneWidget);
      expect(find.text('Recorded state: Open'), findsOneWidget);
      expect(find.text('Refresh exact follow-up'), findsOneWidget);
      expect(find.text(_reviewLabel), findsNothing);
      expect(find.text(_completeLabel), findsNothing);
      noIdentifiers();
      expect(
        find.textContaining('Completion review is paused for this visit'),
        findsOneWidget,
      );
      expect(find.text(_reviewDismiss), findsNothing);
      expect(find.text(_dismissAction), findsNothing);
      trace.done(writes: 1);
    },
  );

  for (final (at, postflight) in [
    ('exact', [_e(_open, 403)]),
    ('final', [_e(_closed), _c(403)]),
  ]) {
    testWidgets(
      'late $at 403 keeps possible-write warning but no repeat action after return',
      (tester) async {
        final trace = _Probe([
          ..._list(),
          ..._detail(),
          ..._detail(),
          ..._preflight(),
          _put(),
          ...postflight,
          ..._list(),
          ..._detail(),
        ]);
        await openReview(tester, trace);
        await tap(tester, _completeLabel);
        expect(find.text('Follow-up update unavailable'), findsOneWidget);
        expect(find.text(_completeSuccess), findsNothing);
        expect(find.text(_observedAction), findsNothing);
        expect(find.text(_label), findsNothing);
        await tap(tester, _back);
        expect(find.text(_warning), findsOneWidget);
        expect(find.textContaining('may already be recorded'), findsOneWidget);
        await tap(tester, _leave);
        expect(
          find.textContaining('The previous update may already be recorded'),
          findsOneWidget,
        );
        await tap(tester, _label);
        expect(find.text('Recorded state: Open'), findsOneWidget);
        expect(find.text(_reviewLabel), findsNothing);
        expect(find.text(_completeLabel), findsNothing);
        noIdentifiers();
        expect(find.text(_reviewDismiss), findsNothing);
        expect(find.text(_dismissAction), findsNothing);
        trace.done(writes: 1);
      },
    );
  }

  testWidgets(
    'final proof wins over a stale leave warning and old callback is inert',
    (tester) async {
      final traceStarted = Completer<RequestOptions>();
      final late = Completer<ResponseBody>();
      final trace = _Probe([
        ..._list(),
        ..._detail(),
        ..._detail(),
        ..._preflight(),
        _put(),
        _e(_closed),
        _waiting(_cap, 'GET', traceStarted, late),
      ]);
      await openReview(tester, trace);
      await tap(tester, _completeLabel);
      expect(traceStarted.isCompleted, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text(_warning), findsOneWidget);
      final staleLeave = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, _leave))
          .onPressed!;
      late.complete(followupTraceJson(200, _clock));
      await tester.pumpAndSettle();
      expect(find.text(_warning), findsNothing);
      expect(find.text(_completeSuccess), findsOneWidget);
      staleLeave();
      await tester.pumpAndSettle();
      expect(find.text(_completeSuccess), findsOneWidget);
      expect(find.text(_completeLabel), findsNothing);
      trace.done(writes: 1);
    },
  );

  testWidgets(
    'relock before final proof masks update and ignores the late result',
    (tester) async {
      final sent = Completer<RequestOptions>();
      final late = Completer<ResponseBody>();
      final trace = _Probe([
        ..._list(),
        ..._detail(),
        ..._detail(),
        ..._preflight(),
        _put(),
        _e(_closed),
        _waiting(_cap, 'GET', sent, late),
      ]);
      await openReview(tester, trace);
      await tap(tester, _completeLabel);
      expect(sent.isCompleted, isTrue);
      final request = await sent.future;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'), findsOneWidget);
      expect(request.cancelToken?.isCancelled, isTrue);
      expect(find.text(_completeSuccess), findsNothing);
      expect(find.text(_label), findsNothing);
      late.complete(followupTraceJson(200, _clock));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_completeSuccess), findsNothing);
      expect(find.text(_completeLabel), findsNothing);
      noIdentifiers();
      trace.done(writes: 1);
    },
  );
  group('separate own Dismiss review', () {
    _Step dismissalReceipt() => (
      method: 'PUT',
      path: _state,
      respond: (_) => followupTraceJson(200, _dismissReceipt),
    );

    Future<void> openDismissReview(WidgetTester tester, _Probe trace) async {
      await openList(tester, trace);
      expect(find.text(_reviewDismiss), findsNothing);
      await tap(tester, _label);
      expect(find.text('My follow-up details'), findsOneWidget);
      expect(find.text(_reviewDismiss), findsOneWidget);
      expect(find.text(_reviewLabel), findsOneWidget);
      await tap(tester, _reviewDismiss);
      expect(find.text(_reviewDismiss), findsOneWidget);
      expect(find.text(_dismissAction), findsOneWidget);
      expect(find.text(_completeLabel), findsNothing);
      expect(trace.puts, 0);
    }

    testWidgets(
      'exact OPEN detail has a separate Dismiss review and one retained dismissal at 320px',
      (tester) async {
        final sent = Completer<RequestOptions>();
        final pending = Completer<ResponseBody>();
        final trace = _Probe([
          ..._list(),
          ..._detail(),
          ..._detail(),
          ..._preflight(),
          dismissalReceipt(),
          _e(_dismissed),
          _waiting(_cap, 'GET', sent, pending),
          ..._detail(_dismissed),
        ], expectedTerminal: 'DISMISSED');
        await openList(tester, trace);
        expect(find.text(_reviewDismiss), findsNothing);
        await tap(tester, _label);
        expect(find.text('My follow-up details'), findsOneWidget);
        // Real prior UI red: no separate action at this exact, authorized detail.
        expect(find.text(_reviewDismiss), findsOneWidget);
        final staleComplete = tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, _reviewLabel),
            )
            .onPressed!;
        tester.platformDispatcher.textScaleFactorTestValue = 1.55;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.binding.setSurfaceSize(const Size(320, 805));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpAndSettle();
        await tap(tester, _reviewDismiss);
        staleComplete();
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(RegExp(_reviewDismiss)), findsOneWidget);
        expect(find.text(_completeLabel), findsNothing);
        final keeps = find
            .textContaining('keeps the follow-up in your history')
            .hitTestable();
        if (keeps.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            keeps,
            90,
            maxScrolls: 10,
            scrollable: find.byType(Scrollable).first,
          );
        }
        expect(keeps, findsOneWidget);
        final button = find
            .widgetWithText(FilledButton, _dismissAction)
            .hitTestable();
        if (button.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            button,
            90,
            maxScrolls: 10,
            scrollable: find.byType(Scrollable).first,
          );
        }
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(sent.isCompleted, isTrue);
        expect(trace.puts, 1);
        expect(find.text(_dismissSuccess), findsNothing);
        expect(find.text(_dismissAction), findsNothing);
        noIdentifiers();
        pending.complete(followupTraceJson(200, _clock));
        await tester.pumpAndSettle();
        expect(find.text(_dismissSuccess), findsOneWidget);
        expect(find.text('Recorded state: Dismissed'), findsOneWidget);
        expect(find.text(_completeSuccess), findsNothing);
        await tap(tester, _back);
        expect(find.text('My follow-up details'), findsOneWidget);
        expect(find.text('Recorded state: Dismissed'), findsOneWidget);
        expect(find.text(_reviewDismiss), findsNothing);
        expect(find.text(_reviewLabel), findsNothing);
        expect(tester.takeException(), isNull);
        noIdentifiers();
        trace.done(writes: 1);
      },
    );

    testWidgets(
      'Back-before-Dismiss is read-only and the retired confirm callback cannot send',
      (tester) async {
        final trace = _Probe([
          ..._list(),
          ..._detail(),
          ..._detail(),
          ..._detail(),
        ]);
        await openDismissReview(tester, trace);
        final staleDismiss = tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, _dismissAction),
            )
            .onPressed!;
        await tap(tester, _back);
        staleDismiss();
        await tester.pumpAndSettle();
        expect(find.text('My follow-up details'), findsOneWidget);
        expect(find.text(_warning), findsNothing);
        expect(find.text(_reviewDismiss), findsOneWidget);
        expect(find.text(_reviewLabel), findsOneWidget);
        trace.done(writes: 0);
      },
    );

    testWidgets('denied Dismiss review hides choices and sends no PUT', (
      tester,
    ) async {
      final trace = _Probe([..._list(), ..._detail(), _c(403)]);
      await openList(tester, trace);
      await tap(tester, _label);
      await tap(tester, _reviewDismiss);
      expect(find.text('Follow-up update unavailable'), findsOneWidget);
      expect(find.text(_label), findsNothing);
      expect(find.text(_dismissAction), findsNothing);
      expect(find.text(_completeLabel), findsNothing);
      expect(find.text(_dismissSuccess), findsNothing);
      noIdentifiers();
      trace.done(writes: 0);
    });

    testWidgets(
      'ambiguous Dismiss then OPEN observation keeps healthy exact read and blocks both actions',
      (tester) async {
        final trace = _Probe([
          ..._list(),
          ..._detail(),
          ..._detail(),
          ..._preflight(),
          (
            method: 'PUT',
            path: _state,
            respond: (RequestOptions request) {
              throw DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              );
            },
          ),
          _e(),
          _c(),
          ..._detail(),
        ], expectedTerminal: 'DISMISSED');
        await openDismissReview(tester, trace);
        await tap(tester, _dismissAction);
        expect(find.text(_dismissSuccess), findsNothing);
        expect(find.text(_dismissAction), findsNothing);
        await tap(tester, _observedAction);
        expect(find.text('Current recorded follow-up'), findsOneWidget);
        expect(find.text('Recorded state: Open'), findsOneWidget);
        expect(find.text(_dismissSuccess), findsNothing);
        await tap(tester, _back);
        expect(find.text('My follow-up details'), findsOneWidget);
        expect(find.text('Recorded state: Open'), findsOneWidget);
        expect(find.text('Refresh exact follow-up'), findsOneWidget);
        expect(find.text(_reviewDismiss), findsNothing);
        expect(find.text(_reviewLabel), findsNothing);
        expect(find.text(_dismissAction), findsNothing);
        expect(find.text(_completeLabel), findsNothing);
        noIdentifiers();
        trace.done(writes: 1);
      },
    );

    for (final (type, row, text) in [
      ('same', _dismissed, 'Recorded state: Dismissed'),
      ('opposite', _closed, 'Recorded state: Completed'),
    ]) {
      testWidgets(
        'Dismiss 409 $type terminal observation does not claim which action happened',
        (tester) async {
          final trace = _Probe([
            ..._list(),
            ..._detail(),
            ..._detail(),
            ..._preflight(),
            _put(409),
            _e(row),
            _c(),
          ], expectedTerminal: 'DISMISSED');
          await openDismissReview(tester, trace);
          await tap(tester, _dismissAction);
          expect(find.text(_dismissAction), findsNothing);
          expect(find.text(_completeLabel), findsNothing);
          await tap(tester, _observedAction);
          expect(find.text('Current recorded follow-up'), findsOneWidget);
          expect(find.text(text), findsOneWidget);
          expect(find.text(_dismissSuccess), findsNothing);
          expect(find.text(_completeSuccess), findsNothing);
          noIdentifiers();
          trace.done(writes: 1);
        },
      );
    }

    for (final (where, steps) in [
      ('exact', [_e(_open, 403)]),
      ('final', [_e(_dismissed), _c(403)]),
    ]) {
      testWidgets(
        'late Dismiss $where denial hides record and warning exit blocks both actions',
        (tester) async {
          final trace = _Probe([
            ..._list(),
            ..._detail(),
            ..._detail(),
            ..._preflight(),
            dismissalReceipt(),
            ...steps,
            ..._list(),
            ..._detail(),
          ], expectedTerminal: 'DISMISSED');
          await openDismissReview(tester, trace);
          await tap(tester, _dismissAction);
          expect(find.text('Follow-up update unavailable'), findsOneWidget);
          expect(find.text(_dismissSuccess), findsNothing);
          expect(find.text(_observedAction), findsNothing);
          expect(find.text(_label), findsNothing);
          await tap(tester, _back);
          expect(find.text(_warning), findsOneWidget);
          expect(
            find.textContaining('may already be recorded'),
            findsOneWidget,
          );
          await tap(tester, _leave);
          await tap(tester, _label);
          expect(find.text('Recorded state: Open'), findsOneWidget);
          expect(find.text(_reviewDismiss), findsNothing);
          expect(find.text(_reviewLabel), findsNothing);
          noIdentifiers();
          trace.done(writes: 1);
        },
      );
    }

    for (final lock in [false, true]) {
      testWidgets(
        'delayed final Dismiss proof ${lock ? 'cannot show after relock' : 'retires stale Leave'}',
        (tester) async {
          final sent = Completer<RequestOptions>();
          final pending = Completer<ResponseBody>();
          final trace = _Probe([
            ..._list(),
            ..._detail(),
            ..._detail(),
            ..._preflight(),
            dismissalReceipt(),
            _e(_dismissed),
            _waiting(_cap, 'GET', sent, pending),
          ], expectedTerminal: 'DISMISSED');
          await openDismissReview(tester, trace);
          await tap(tester, _dismissAction);
          expect(sent.isCompleted, isTrue);
          if (lock) {
            final request = await sent.future;
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await tester.pumpAndSettle();
            expect(find.text('Workspace hidden'), findsOneWidget);
            expect(request.cancelToken?.isCancelled, isTrue);
            pending.complete(followupTraceJson(200, _clock));
            await tester.pumpAndSettle();
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
            await tester.pumpAndSettle();
            expect(find.text(_dismissSuccess), findsNothing);
            expect(find.text(_reviewDismiss), findsNothing);
            expect(find.text(_label), findsNothing);
          } else {
            await tap(tester, _back);
            expect(find.text(_warning), findsOneWidget);
            final staleLeave = tester
                .widget<FilledButton>(find.widgetWithText(FilledButton, _leave))
                .onPressed!;
            pending.complete(followupTraceJson(200, _clock));
            await tester.pumpAndSettle();
            staleLeave();
            await tester.pumpAndSettle();
            expect(find.text(_warning), findsNothing);
            expect(find.text(_dismissSuccess), findsOneWidget);
            expect(find.text(_completeSuccess), findsNothing);
          }
          noIdentifiers();
          trace.done(writes: 1);
        },
      );
    }
  });
}
