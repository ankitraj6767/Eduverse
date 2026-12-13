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
    show AppLifecycleState, Scrollable, Size;

import 'academic_browse_test.dart'
    show firstClass, firstClassesPath, firstYear, yearsPath;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _capability = '/api/v1/schools/$schoolId/conference-capabilities';
final _slots = '$firstClassesPath/${firstClass['id']}/conference-slots';
const _manage = 'conferences.slots.manage';
const _assigned = 'conferences.slots.assigned';
const _entry = 'Review recorded conference slots';
const _title = 'Recorded class conference slots';
const _utc = '2028-02-29 04:30 UTC to 2028-02-29 04:50 UTC';
const _zone = 'Asia/Kolkata';
const _participantCanary = 'PRIVATE SYNTHETIC FACILITATOR';
const _briefCanary = 'PRIVATE SYNTHETIC SLOT LABEL';

String _id(int ordinal) =>
    'a1000000-0000-4000-8000-${ordinal.toString().padLeft(12, '0')}';

Map<String, Object?> _slot(
  int n, {
  bool reserved = false,
  String state = 'OPEN',
}) => {
  'id': _id(n),
  'label': _briefCanary,
  'facilitatorLabel': _participantCanary,
  'startsAt': '2028-02-29T10:00:00+05:30',
  'endsAt': '2028-02-29T10:20:00+05:30',
  'timezone': _zone,
  'revision': n,
  'state': state,
  'reserved': reserved,
};

ResponseBody _wire(
  Object? value, {
  int status = 200,
  bool ranged = false,
  bool private = true,
}) => ResponseBody.fromString(
  jsonEncode(value),
  status,
  headers: {
    'content-type': ['application/json'],
    if (private) 'cache-control': ['no-store'],
    if (ranged) 'content-range': ['bytes 0-9/10'],
  },
);

class _ScheduleWire implements HttpClientAdapter {
  _ScheduleWire({this.permissions = const ['academics.read', _manage]});

  List<String> permissions;
  bool finalDeny = false;
  bool managerBranch = true;
  bool denyBranchAfter = false;
  int slotReads = 0;
  final calls = <RequestOptions>[];
  FutureOr<ResponseBody> Function(RequestOptions)? onSlots;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(request);
    if (request.method != 'GET') return _wire(null, status: 405);
    if (request.path == _slots) {
      slotReads++;
      return await (onSlots?.call(request) ??
          _wire([_slot(1, reserved: true)]));
    }
    return switch (request.path) {
      _memberships => _wire([
        {
          ...allowedSchool,
          'permissions': finalDeny && slotReads > 0
              ? ['academics.read', _assigned]
              : permissions,
        },
      ]),
      yearsPath => _wire([firstYear]),
      firstClassesPath => _wire([firstClass]),
      _capability => _wire({
        'canPlanForOthers':
            managerBranch && !(denyBranchAfter && slotReads > 0),
        'timezone': _zone,
      }),
      _ => _wire(null, status: 404),
    };
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
    int maxScrolls = 20,
  }) async {
    final target = find.text(text).hitTestable();
    if (target.evaluate().isEmpty) {
      try {
        await tester.scrollUntilVisible(
          target,
          100,
          maxScrolls: maxScrolls,
          scrollable: find.byType(Scrollable).first,
        );
      } on StateError {
        fail('Could not find "$text" in the exact academic class tools.');
      }
    }
    expect(target, findsOneWidget);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> toClass(WidgetTester tester, _ScheduleWire api) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    addTearDown(() {
      session.dispose();
      dio.close(force: true);
    });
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
    for (final label in [
      'Oak Grove',
      'Academic years and classes',
      'Year One',
      'Grade One',
    ]) {
      await tap(tester, label);
    }
  }

  testWidgets(
    'manager explicitly reads the same selected class conference records and returns',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(340, 675);
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _ScheduleWire(
        permissions: const ['academics.read', 'students.read', _manage],
      );
      api.onSlots = (r) => r.queryParameters['after'] == _id(20)
          ? _wire([_slot(21, state: 'CANCELLED')])
          : _wire(List.generate(21, (i) => _slot(i + 1, reserved: i == 0)));
      await toClass(tester, api);
      expect(find.text('Class roster'), findsOneWidget);
      expect(api.slotReads, 0);
      expect(api.calls.where((r) => r.path == _capability), isEmpty);
      api.calls.clear();
      await tap(tester, _entry);
      expect(find.text(_title), findsOneWidget);
      final firstRecord = find.text(_utc).hitTestable();
      if (firstRecord.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          firstRecord,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(firstRecord, findsWidgets);
      expect(find.textContaining('Recorded reserved'), findsOneWidget);
      expect(find.textContaining(_participantCanary), findsNothing);
      expect(find.textContaining(_briefCanary), findsNothing);
      expect(find.textContaining(_id(1)), findsNothing);
      expect(api.calls.map((r) => (r.method, r.path)), [
        ('GET', _memberships),
        ('GET', _capability),
        ('GET', _slots),
        ('GET', _memberships),
        ('GET', _capability),
      ]);
      final point = api.calls[2];
      expect(point.queryParameters, {'limit': 21});
      expect(point.headers['Cache-Control'], 'no-store');
      expect(point.followRedirects, isFalse);
      expect(point.data, isNull);
      await tap(tester, 'Next page', maxScrolls: 65);
      expect(api.calls.where((r) => r.path == _slots).last.queryParameters, {
        'limit': 21,
        'after': _id(20),
      });
      final cancelled = find.textContaining('Recorded cancelled').hitTestable();
      if (cancelled.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          cancelled,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(cancelled, findsOneWidget);
      expect(find.textContaining('Recorded reserved'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Grade One'), findsOneWidget);
      expect(find.text(_title), findsNothing);
      expect(api.slotReads, 2);
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mode in [
    'assigned-only',
    'capability',
    'final',
    'final-branch',
    'partial',
    'partial-status',
    'duplicate',
    'empty',
  ]) {
    testWidgets('conference projection remains scoped or neutral: $mode', (
      tester,
    ) async {
      final api = _ScheduleWire();
      if (mode == 'assigned-only') {
        api.permissions = ['academics.read', 'students.read', _assigned];
      }
      await toClass(tester, api);
      if (mode == 'assigned-only') {
        expect(find.text(_entry), findsNothing);
        expect(api.slotReads, 0);
        return;
      }
      api.managerBranch = mode != 'capability';
      api.finalDeny = mode == 'final';
      api.denyBranchAfter = mode == 'final-branch';
      api.onSlots = (_) => switch (mode) {
        'partial' => _wire([_slot(1, reserved: true)], ranged: true),
        'partial-status' => _wire([_slot(1, reserved: true)], status: 206),
        'duplicate' => _wire([_slot(1, reserved: true), _slot(1)]),
        'empty' => _wire([]),
        _ => _wire([_slot(1, reserved: true)]),
      };
      await tap(tester, _entry);
      expect(api.slotReads, mode == 'capability' ? 0 : 1);
      expect(find.text(_utc), findsNothing);
      expect(find.textContaining(_participantCanary), findsNothing);
      if (mode == 'empty') {
        expect(
          find.text('No conference records were returned on this page.'),
          findsOneWidget,
        );
      } else {
        expect(
          find.text('No conference records were returned on this page.'),
          findsNothing,
        );
      }
      if (mode == 'partial') {
        expect(
          find.text(
            'The selected class conference records could not be verified',
          ),
          findsOneWidget,
        );
        api.onSlots = null;
        await tap(tester, 'Try again');
        expect(find.text(_utc), findsOneWidget);
      }
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
    });
  }

  testWidgets('relock cancels the exact manager class conference page', (
    tester,
  ) async {
    final api = _ScheduleWire();
    final pending = Completer<ResponseBody>();
    api.onSlots = (_) => pending.future;
    await toClass(tester, api);
    await tap(tester, _entry, settle: false);
    for (var i = 0; i < 30 && api.slotReads == 0; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    final request = api.calls.last;
    expect(request.path, _slots);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete(_wire([_slot(1, reserved: true)]));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_utc), findsNothing);
    expect(api.slotReads, 1);
  });
}
