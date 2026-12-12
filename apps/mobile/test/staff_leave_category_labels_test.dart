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
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/staff-leave';
const _categories = '$_root/categories';
const _cap = '$_root/capabilities';
const _id = '81415000-0833-4038-8cdd-000000000042';
const _previous = '81415000-0833-4038-8cdd-000000000015';
const _put = '$_categories/$_id';
const _oldLabel = 'Synthetic day leave';
const _newLabel = 'Synthetic personal day leave';
const _entry = 'Manage leave category labels';
const _grant = 'leave.categories.manage';

class _LeaveLabelFixture extends DirectoryAdapter {
  _LeaveLabelFixture() : super((_) => (404, null));
  bool grant = true, allowed = true, enabled = true, saved = false;
  bool lose = false, ranged = false, wrongReceipt = false, lateDenied = false;
  bool disableAtPut = false, paged = false, noCommit = false;
  int revision = 2;
  Completer<void>? pending;
  List<RequestOptions> get writes =>
      requests.where((r) => r.method != 'GET').toList();
  Iterable<RequestOptions> get pages =>
      requests.where((r) => r.path == _categories);

  Map<String, Object?> row({String id = _id, String code = 'DAY'}) => {
    'id': id,
    'code': code,
    'label': saved ? _newLabel : _oldLabel,
    'enabled': enabled,
    'revision': revision,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(r);
    var status = 200;
    Object? body;
    if (r.path == membershipPath) {
      body = [
        {
          ...activeMember,
          'permissions': [
            if (grant && !(lateDenied && saved)) _grant else 'leave.review',
          ],
        },
      ];
    } else if (r.path == _cap) {
      body = {
        'canRequest': false,
        'canReview': !grant,
        'canConfigure': allowed,
        'schoolToday': '2028-02-14',
      };
    } else if (r.path == _categories) {
      body = paged && r.queryParameters['after'] == null
          ? [
              for (var i = 1; i <= 16; i++)
                row(
                  id: '81415000-0833-4038-8cdd-${i.toString().padLeft(12, '0')}',
                  code: 'DAY_$i',
                ),
            ]
          : [row()];
    } else if (r.path == _put && r.method == 'PUT') {
      await pending?.future;
      if (disableAtPut) {
        enabled = false;
        revision++;
      }
      if ((r.data as Map)['expectedRevision'] != revision) {
        status = 409;
      } else {
        if (!noCommit) {
          saved = true;
          revision++;
        }
        status = lose ? 503 : 200;
        body = row(id: wrongReceipt ? _previous : _id);
      }
    } else {
      status = 404;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json; charset=utf-8'],
        'cache-control': ['no-store'],
        if (ranged && r.path == _put) 'content-range': ['bytes 0-7/128'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _LeaveLabelFixture fixture;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    fixture = _LeaveLabelFixture();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final item = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      item,
      145,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(item);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> workspace(WidgetTester tester) async {
    await signIn();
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
    await tap(tester, 'Oak Grove');
    expect(find.text('School notices'), findsOneWidget);
  }

  Future<void> review(WidgetTester tester) async {
    await workspace(tester);
    expect(fixture.pages, isEmpty);
    await tap(tester, _entry);
    if (fixture.paged) await tap(tester, 'Next category page');
    await tap(tester, 'Rename label');
    await tester.enterText(find.byType(TextField), _newLabel);
    await tap(tester, 'Review new label');
    expect(find.text('Review this exact leave category'), findsOneWidget);
    expect(find.text('This category remains enabled.'), findsOneWidget);
    expect(fixture.writes, isEmpty);
  }

  testWidgets('configurer renames one enabled category from its exact page', (
    tester,
  ) async {
    fixture.paged = true;
    await review(tester);
    await tap(tester, 'Confirm label change');
    expect(find.text('Verified category label saved.'), findsOneWidget);
    final sent = fixture.writes.single;
    expect(sent.method, 'PUT');
    expect(sent.path, _put);
    expect(sent.data, {
      'label': _newLabel,
      'enabled': true,
      'expectedRevision': 2,
    });
    expect(
      fixture.pages
          .skip(1)
          .every((r) => r.queryParameters['after'] == _previous),
      isTrue,
    );
    await tap(tester, 'Back to category page');
    expect(find.text(_newLabel), findsOneWidget);
    expect(fixture.pages.last.queryParameters['after'], _previous);
    expect(
      fixture.requests.where(
        (r) => r.path.contains('/requests') || r.path.contains('/review'),
      ),
      isEmpty,
    );
  });

  testWidgets('disabled category provides no rename action', (tester) async {
    fixture.enabled = false;
    await workspace(tester);
    await tap(tester, _entry);
    expect(find.text('DAY · Disabled'), findsOneWidget);
    expect(find.text('Rename label'), findsNothing);
    expect(fixture.writes, isEmpty);
  });

  testWidgets(
    'review staff without category management sees no category entry',
    (tester) async {
      fixture.grant = false;
      await workspace(tester);
      await tester.scrollUntilVisible(
        find.text('Review staff leave').hitTestable(),
        145,
        maxScrolls: 100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(_entry), findsNothing);
      expect(fixture.pages, isEmpty);
    },
  );

  for (final drift in ['disabled', 'revision', 'grant', 'capability']) {
    testWidgets('$drift before the write blocks label change', (tester) async {
      await review(tester);
      fixture
        ..enabled = drift != 'disabled'
        ..revision = drift == 'revision' ? 3 : 2
        ..grant = drift != 'grant'
        ..allowed = drift != 'capability';
      await tap(tester, 'Confirm label change');
      expect(find.text('Verified category label saved.'), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final issue in [
    'late disable',
    'ranged',
    'lost',
    'wrong receipt',
    'late denied',
  ]) {
    testWidgets('$issue never falsely confirms or repeats change', (
      tester,
    ) async {
      await review(tester);
      fixture
        ..disableAtPut = issue == 'late disable'
        ..ranged = issue == 'ranged'
        ..lose = issue == 'lost'
        ..wrongReceipt = issue == 'wrong receipt'
        ..lateDenied = issue == 'late denied';
      await tap(tester, 'Confirm label change');
      expect(find.text('Verified category label saved.'), findsNothing);
      expect(find.text('Confirm label change'), findsNothing);
      if (issue == 'late denied') {
        expect(find.text('Check this exact category label'), findsNothing);
      } else {
        await tap(tester, 'Check this exact category label');
        expect(
          find.text('This exact category label is now recorded.'),
          issue == 'late disable' ? findsNothing : findsOneWidget,
        );
      }
      if (issue == 'late disable') expect(fixture.enabled, isFalse);
      if (issue == 'ranged') {
        expect(fixture.writes.single.cancelToken?.isCancelled, isTrue);
      }
      expect(fixture.writes, hasLength(1));
    });
  }

  test('two reviewed handles cannot replay possibly sent revision', () async {
    fixture
      ..lose = true
      ..noCommit = true;
    await signIn();
    final actor = (await directory.memberships()).single;
    final token = CancelToken();
    final row = (await directory.staffLeaveLabelCategories(
      actor,
      cancel: token,
    )).rows.single;
    Future<ReviewedStaffLeaveLabel> prepare() =>
        directory.reviewStaffLeaveLabel(actor, row, _newLabel, cancel: token);
    final a = await prepare(), b = await prepare();
    final outcomes = await Future.wait([
      directory.saveStaffLeaveLabel(actor, a, cancel: token),
      directory.saveStaffLeaveLabel(actor, b, cancel: token),
    ]);
    expect(
      outcomes,
      unorderedEquals([
        StaffLeaveLabelOutcome.uncertain,
        StaffLeaveLabelOutcome.notSent,
      ]),
    );
    expect(fixture.writes, hasLength(1));
  });

  testWidgets('app relock clears pending edit and any late confirmation', (
    tester,
  ) async {
    final delayed = Completer<void>();
    fixture.pending = delayed;
    await review(tester);
    await tap(tester, 'Confirm label change', settle: false);
    for (var i = 0; i < 45 && fixture.writes.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final sent = fixture.writes.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(sent.cancelToken?.isCancelled, isTrue);
    delayed.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Verified category label saved.'), findsNothing);
    expect(find.text(_newLabel), findsNothing);
    expect(fixture.writes, hasLength(1));
  });
}
