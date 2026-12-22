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

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _a = '/api/v1/schools/$schoolId/workspace-quick-links/configuration';
const _b =
    '/api/v1/schools/$anotherSchoolId/workspace-quick-links/configuration';
const _entry = 'Review saved dashboard shortcuts';
const _refresh = 'Refresh saved dashboard shortcuts';
const _error = 'Could not verify the saved layout. No shortcuts are shown.';
const _order = [
  'SCHOOL_CALENDAR',
  'EXAM_CALENDAR',
  'ACADEMIC_SETUP',
  'CURRICULUM',
];
const _grant = ['workspace_quick_links.configure'];
final _configuredA = {...activeMember, 'permissions': _grant};
final _configuredB = {...otherMember, 'permissions': _grant};
final _viewer = {
  ...activeMember,
  'permissions': ['workspace_quick_links.read'],
};

Map<String, Object> _snapshot(int revision, List<String> links) => {
  'revision': revision,
  'links': links,
};

class _ConfigurationWire extends DirectoryAdapter {
  _ConfigurationWire() : super((_) => (404, null));

  bool allowA = true, allowB = true, revokeAfterA = false, ranged = false;
  bool duplicateMember = false;
  bool loseWrite = false, wrongReceipt = false, revokeAfterWrite = false;
  final writes = <RequestOptions>[];
  String? cache = 'no-store';
  String media = 'application/json';
  int status = 200;
  String? raw;
  Completer<void>? holdA;
  Object schoolA = _snapshot(7, _order);
  Object schoolB = _snapshot(0, []);

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    if (request.method == 'PUT') {
      expect(request.path, _a);
      expect(request.followRedirects, isFalse);
      expect(request.queryParameters, isEmpty);
      expect(request.headers['Cache-Control'], 'no-store');
      final value = request.data as Map<String, Object?>;
      final revision = value['expectedRevision']! as int;
      final links = (value['links']! as List).cast<String>();
      writes.add(request);
      schoolA = _snapshot(revision + 1, links);
      if (revokeAfterWrite) allowA = false;
      return ResponseBody.fromString(
        jsonEncode(loseWrite ? null : wrongReceipt ? _snapshot(revision + 2, links) : schoolA),
        loseWrite ? 503 : 200,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']},
      );
    }
    expect(request.method, 'GET');
    expect(request.followRedirects, isFalse);
    expect(request.queryParameters, isEmpty);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(data, isNull);
    if (request.path == membershipPath) {
      return ResponseBody.fromString(
        jsonEncode([
          allowA ? _configuredA : activeMember,
          allowB ? _configuredB : otherMember,
          if (duplicateMember) _configuredA,
        ]),
        200,
        headers: {
          'cache-control': ['no-cache, no-store, max-age=0, must-revalidate'],
          'content-type': ['application/json'],
        },
      );
    }
    expect([_a, _b], contains(request.path));
    if (request.path == _a) {
      await holdA?.future;
      if (revokeAfterA) allowA = false;
    }
    return ResponseBody.fromString(
      raw ?? jsonEncode(request.path == _a ? schoolA : schoolB),
      status,
      headers: {
        'content-type': [media],
        if (cache case final value?) 'cache-control': [value],
        if (ranged) 'content-range': ['items 0-0/2'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _ConfigurationWire wire;
  final schoolA = SchoolMembership.fromJson(_configuredA);
  final schoolB = SchoolMembership.fromJson(_configuredB);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    wire = _ConfigurationWire();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> login() async {
    await session.restore();
    await session.signIn();
  }

  Future<WorkspaceQuickLinkConfiguration> read(SchoolMembership school) =>
      directory.readWorkspaceQuickLinkConfiguration(
        school,
        cancel: CancelToken(),
      );

  Iterable<String> paths(int from) =>
      wire.requests.skip(from).map((request) => request.path);

  Future<void> mount(WidgetTester tester) async {
    await login();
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

  Future<void> selectSchool(
    WidgetTester tester,
    Map<String, Object?> row,
  ) async {
    await tester.tap(find.text(row['displayName']! as String));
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
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  const desired = [ConfiguredWorkspaceTool.curriculum, ConfiguredWorkspaceTool.academicSetup];

  test('exact changed closed order saves once, independent observed readback, stale prepared review never sends', () async {
    await login();
    final base = await read(schoolA);
    final review = await directory.reviewWorkspaceQuickLinks(schoolA, base, desired, cancel: CancelToken());
    final stale = await directory.reviewWorkspaceQuickLinks(schoolA, base, desired, cancel: CancelToken());
    expect(wire.writes, isEmpty);
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.recorded);
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolA, stale, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.notSent);
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.notSent);
    expect(wire.writes.single.data, {'expectedRevision': 7, 'links': ['CURRICULUM', 'ACADEMIC_SETUP']});
    final current = await read(schoolA);
    final fresh = await directory.reviewWorkspaceQuickLinks(schoolA, current, [], cancel: CancelToken());
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolA, fresh, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.recorded);
    expect(wire.writes.last.data, {'expectedRevision': 8, 'links': []});
  });

  test('no-op, duplicate, wrong school and current revoked grant cannot write', () async {
    await login();
    final base = await read(schoolA);
    await expectLater(directory.reviewWorkspaceQuickLinks(schoolA, base, base.links, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    await expectLater(directory.reviewWorkspaceQuickLinks(schoolA, base, [desired.first, desired.first], cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    final review = await directory.reviewWorkspaceQuickLinks(schoolA, base, desired, cancel: CancelToken());
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolB, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.notSent);
    wire.allowA = false;
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.notSent);
    expect(wire.writes, isEmpty);
  });

  test('lost write blocks distinct order and only exact readback removes fence', () async {
    await login();
    final base = await read(schoolA);
    final review = await directory.reviewWorkspaceQuickLinks(schoolA, base, desired, cancel: CancelToken());
    wire.loseWrite = true;
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.uncertain);
    final current = await read(schoolA);
    expect(directory.canReviewWorkspaceQuickLinks(schoolA, current), isFalse);
    await expectLater(directory.reviewWorkspaceQuickLinks(schoolA, current, [], cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    wire.schoolA = _snapshot(8, ['ACADEMIC_SETUP', 'CURRICULUM']);
    expect(await directory.checkWorkspaceQuickLinkReview(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.uncertain);
    expect(directory.canReviewWorkspaceQuickLinks(schoolA, current), isFalse);
    wire.schoolA = _snapshot(8, ['CURRICULUM', 'ACADEMIC_SETUP']);
    expect(await directory.checkWorkspaceQuickLinkReview(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.observed);
    expect(directory.canReviewWorkspaceQuickLinks(schoolA, current), isTrue);
    expect(wire.writes, hasLength(1));
  });

  test('late revoked or malformed write has no recorded claim; relock retains same-account pending fence', () async {
    await login();
    final base = await read(schoolA);
    final review = await directory.reviewWorkspaceQuickLinks(schoolA, base, desired, cancel: CancelToken());
    wire.wrongReceipt = true;
    wire.revokeAfterWrite = true;
    expect(await directory.saveReviewedWorkspaceQuickLinks(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.uncertain);
    expect(await directory.checkWorkspaceQuickLinkReview(schoolA, review, cancel: CancelToken()), WorkspaceQuickLinkWriteOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    review.forget();
    wire.allowA = true;
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(directory.canReviewWorkspaceQuickLinks(schoolA, await read(schoolA)), isFalse);
    expect(wire.writes, hasLength(1));
  });

  testWidgets('closed shortcut order requires separate review and confirmation, uncertain result is read-only', (tester) async {
    await mount(tester);
    await selectSchool(tester, activeMember);
    await press(tester, _entry);
    await press(tester, 'Edit saved shortcut order');
    await press(tester, 'Curriculum');
    await press(tester, 'Review proposed shortcut order');
    expect(find.text('Previously saved order'), findsOneWidget);
    expect(find.text('Proposed school order'), findsOneWidget);
    expect(wire.writes, isEmpty);
    wire.loseWrite = true;
    await press(tester, 'Confirm exact shortcut order');
    expect(find.text('Confirm exact shortcut order'), findsNothing);
    expect(find.textContaining('may already be recorded'), findsOneWidget);
    await press(tester, 'Check exact saved shortcut order');
    expect(find.textContaining('does not prove which attempt'), findsOneWidget);
    expect(wire.writes, hasLength(1));
    expect(wire.requests.every((r) => [membershipPath, _a].contains(r.path)), isTrue);
  });

  test('configure-only reads one exact saved list in school order', () async {
    await login();
    final first = await read(schoolA);
    expect(first.revision, 7);
    expect(first.links, [
      ConfiguredWorkspaceTool.schoolCalendar,
      ConfiguredWorkspaceTool.examCalendar,
      ConfiguredWorkspaceTool.academicSetup,
      ConfiguredWorkspaceTool.curriculum,
    ]);
    expect(paths(0), [membershipPath, _a, membershipPath]);

    final start = wire.requests.length;
    final empty = await read(schoolB);
    expect(empty.revision, 0);
    expect(empty.links, isEmpty);
    expect(paths(start), [membershipPath, _b, membershipPath]);

    final denied = wire.requests.length;
    await expectLater(
      read(SchoolMembership.fromJson(_viewer)),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(paths(denied), isEmpty);
  });

  test(
    'missing, duplicated or revoked exact membership never returns a configuration',
    () async {
      await login();
      wire.allowA = false;
      await expectLater(read(schoolA), throwsA(isA<DirectoryFailure>()));
      expect(paths(0), [membershipPath]);
      wire
        ..allowA = true
        ..duplicateMember = true;
      final duplicate = wire.requests.length;
      await expectLater(read(schoolA), throwsA(isA<DirectoryFailure>()));
      expect(paths(duplicate), [membershipPath]);
      wire
        ..duplicateMember = false
        ..revokeAfterA = true;
      final revoked = wire.requests.length;
      await expectLater(read(schoolA), throwsA(isA<DirectoryFailure>()));
      expect(paths(revoked), [membershipPath, _a, membershipPath]);
    },
  );

  test('strict wire rejects wrong, duplicate and oversized shapes', () async {
    await login();
    final invalid = [
      '{}',
      '{"revision":0,"links":["ACADEMIC_SETUP"]}',
      '{"revision":1,"links":["CUSTOM"]}',
      '{"revision":1,"links":["CURRICULUM","CURRICULUM"]}',
      '{"revision":1,"links":[],"url":"fixture"}',
      r'{"revision":1,"links":["CURRICULUM"],"lin\u006bs":[]}',
      '{"revision":1,"revision":2,"links":[]}',
      '{"revision":1.0,"links":[]}',
      '{"revision":9007199254740992,"links":[]}',
      '{"revision":-1,"links":[]}',
      '{"revision":1,"links":[1]}',
      '{"revision":1,"links":[]} null',
      ' '.padRight(1025),
    ];
    for (final payload in invalid) {
      wire.raw = payload;
      final start = wire.requests.length;
      await expectLater(
        read(schoolA),
        throwsA(isA<DirectoryFailure>()),
        reason: payload.length < 100 ? payload : 'bounded body',
      );
      expect(paths(start), [membershipPath, _a]);
    }
    wire.raw = '{"links":[],"revision":9007199254740991}';
    final savedEmpty = await read(schoolA);
    expect(savedEmpty.revision, 9007199254740991);
    expect(savedEmpty.links, isEmpty);
  });

  test('unverified transport never returns a saved order', () async {
    await login();
    final invalid = <(String?, int, bool, String)>[
      (null, 200, false, 'application/json'),
      ('no-cache', 200, false, 'application/json'),
      ('public,no-store', 200, false, 'application/json'),
      ('no-store, max-age=30', 200, false, 'application/json'),
      ('no-store', 206, false, 'application/json'),
      ('no-store', 200, true, 'application/json'),
      ('no-store', 200, false, 'text/html'),
      ('no-store', 403, false, 'application/json'),
      ('no-store', 503, false, 'application/json'),
    ];
    for (final (cache, status, ranged, media) in invalid) {
      wire
        ..cache = cache
        ..status = status
        ..ranged = ranged
        ..media = media;
      final start = wire.requests.length;
      await expectLater(read(schoolA), throwsA(isA<DirectoryFailure>()));
      expect(paths(start), [membershipPath, _a]);
    }
  });

  testWidgets(
    'configured labels in order, changed revision on fresh read, and neutral error',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 780);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await mount(tester);
      await selectSchool(tester, activeMember);
      final start = wire.requests.length;
      expect(paths(0), [membershipPath]);
      await press(tester, _entry);

      expect(paths(start), [membershipPath, _a, membershipPath]);
      expect(find.text('Saved layout revision 7'), findsOneWidget);
      expect(
        find.textContaining('not the tools you can currently open'),
        findsOneWidget,
      );
      for (final label in [
        '1. School calendar events',
        '2. School exam calendar',
        '3. Academic setup',
        '4. Curriculum',
      ]) {
        final visible = find.text(label).hitTestable();
        if (visible.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            visible,
            100,
            maxScrolls: 20,
            scrollable: find.byType(Scrollable).first,
          );
        }
        expect(visible, findsOneWidget);
      }
      // The longer qualification and fourth saved row may require scrolling
      // on this compact phone. Return to the same visible refresh control.
      final refresh = find.text(_refresh).hitTestable();
      if (refresh.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          refresh,
          -100,
          maxScrolls: 20,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(find.text('Save'), findsNothing);
      expect(tester.takeException(), isNull);

      wire.schoolA = _snapshot(8, ['CURRICULUM', 'ACADEMIC_SETUP']);
      await press(tester, _refresh);
      expect(find.text('Saved layout revision 8'), findsOneWidget);
      expect(find.text('1. Curriculum'), findsOneWidget);
      expect(find.text('2. Academic setup'), findsOneWidget);
      expect(find.text('1. School calendar events'), findsNothing);

      wire.raw = ' '.padRight(1025);
      await press(tester, _refresh);
      expect(find.text(_error), findsOneWidget);
      expect(find.text('Saved layout revision 8'), findsNothing);
      expect(find.text('1. Curriculum'), findsNothing);

      wire
        ..raw = null
        ..schoolA = _snapshot(9, []);
      await press(tester, _refresh);
      expect(find.text('Saved layout revision 9'), findsOneWidget);
      expect(
        find.text('No shortcuts are configured in this saved layout.'),
        findsOneWidget,
      );
      expect(find.text(_error), findsNothing);
    },
  );

  testWidgets(
    'switch cancels the old school response and new school has its own empty state',
    (tester) async {
      final lateA = wire.holdA = Completer<void>();
      await mount(tester);
      await selectSchool(tester, activeMember);
      await press(tester, _entry, settle: false);
      for (var i = 0; i < 16 && !wire.requests.any((r) => r.path == _a); i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final request = wire.requests.singleWhere((r) => r.path == _a);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await selectSchool(tester, otherMember);
      await press(tester, _entry);
      expect(
        find.text('No shortcut order has been configured for this school.'),
        findsOneWidget,
      );
      lateA.complete();
      await tester.pumpAndSettle();
      expect(find.text('1. School calendar events'), findsNothing);
      expect(find.text('Saved layout revision 0'), findsOneWidget);
    },
  );

  testWidgets('private rows are forgotten when the app is locked', (
    tester,
  ) async {
    await mount(tester);
    await selectSchool(tester, activeMember);
    await press(tester, _entry);
    expect(find.text('Saved layout revision 7'), findsOneWidget);
    final before = wire.requests.where((r) => r.path == _a).length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Saved layout revision 7'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Saved layout revision 7'), findsNothing);
    expect(wire.requests.where((r) => r.path == _a), hasLength(before));
  });
}
