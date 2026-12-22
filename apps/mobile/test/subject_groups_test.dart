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
    show AppLifecycleState, FilledButton, Scrollable, Size;

import 'academic_browse_test.dart'
    show
        firstClass,
        firstClassesPath,
        firstId,
        firstYear,
        secondYear,
        yearsPath;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'subject_groups.read';
const _academic = 'academics.read';
const _root = '$yearsPath/$firstId/subject-groups';
const _code = 'CORE_SCI';
const _exact = '$_root/$_code';
const _label = 'Core Sciences';
const _updated = 'Applied Sciences';
const _physics = 'Applied physics';
const _biology = 'Botany';
String _id(int n) => '10f1dc71-9b52-439f-96cf-${n.toString().padLeft(12, '0')}';
String _codeFor(int n) => 'GROUP_${n.toString().padLeft(3, '0')}';

Map<String, Object?> _member([
  List<String> grants = const [_academic, _grant],
]) => {...allowedSchool, 'permissions': grants};
Map<String, Object?> _group({
  String code = _code,
  String label = _label,
  int rev = 1,
  String state = 'ACTIVE',
}) => {'code': code, 'label': label, 'state': state, 'revision': rev};
Map<String, Object?> _subject(int n, String code, String label) => {
  'id': _id(n),
  'code': code,
  'label': label,
};
List<Map<String, Object?>> _subjects() => [
  _subject(5, 'PHY', _physics),
  _subject(4, 'BOT', _biology),
];
Map<String, Object?> _detail({
  Map<String, Object?>? header,
  List<Object?>? subjects,
}) => {...(header ?? _group()), 'subjects': subjects ?? _subjects()};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member()]),
  yearsPath => (200, [firstYear, secondYear]),
  firstClassesPath => (200, [firstClass]),
  _root => (200, [_group()]),
  _exact => (200, _detail()),
  _ => (404, null),
};

class _PrivateSubjectOrderAdapter extends DirectoryAdapter {
  _PrivateSubjectOrderAdapter(super.reply, {this.rangedReceipt = false});

  final bool rangedReceipt;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final (status, body) = await reply(request);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
        if (rangedReceipt && request.method == 'PUT')
          'content-range': ['bytes 0-19/49'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member());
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

  Future<SubjectGroupYear> year() async => directory.subjectGroupYear(
    school,
    (await directory.academicYears(school)).first,
  );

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
    bool view = true,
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
    for (final label in [
      'Oak Grove',
      'Academic years and classes',
      'Year One',
    ]) {
      await tap(tester, label);
    }
    if (view) await tap(tester, 'View subject groups');
  }

  test(
    'exact year list and safe selected detail preserve configured non-sorted subject order',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final selected = await year();
      final first = (await directory.subjectGroups(
        school,
        selected,
      )).groups.single;
      final detail = await directory.subjectGroupDetail(
        school,
        selected,
        first,
      );
      expect(detail.header.label, _label);
      expect(detail.subjects.map((r) => r.code), ['PHY', 'BOT']);
      expect(detail.subjects.map((r) => r.label), [_physics, _biology]);
      expect(adapter.requests.map((r) => r.path), [
        yearsPath,
        membershipPath,
        _root,
        membershipPath,
        membershipPath,
        _exact,
        membershipPath,
      ]);
      expect(adapter.requests[2].queryParameters, {'limit': 30});
      expect(adapter.requests[5].queryParameters, isEmpty);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.data, isNull);
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
      }
    },
  );

  test(
    'cursor and header scoped to exact selected year, school and active discovery epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _root
            ? (
                200,
                r.queryParameters.containsKey('after')
                    ? [_group(code: _codeFor(31))]
                    : List.generate(30, (i) => _group(code: _codeFor(i + 1))),
              )
            : _standard(r),
      );
      await signIn(adapter);
      final years = await directory.academicYears(school);
      final first = directory.subjectGroupYear(school, years.first);
      final second = directory.subjectGroupYear(school, years.last);
      final reminted = directory.subjectGroupYear(school, years.first);
      final page = await directory.subjectGroups(school, first);
      for (final scope in [second, reminted]) {
        await expectLater(
          directory.subjectGroups(school, scope, after: page.next),
          forbidden,
        );
        await expectLater(
          directory.subjectGroupDetail(school, scope, page.groups.first),
          forbidden,
        );
      }
      final next = await directory.subjectGroups(
        school,
        first,
        after: page.next,
      );
      expect(next.groups.single.code, _codeFor(31));
      expect(
        adapter.requests.where((r) => r.path == _root).last.queryParameters,
        {'limit': 30, 'after': _codeFor(30)},
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      expect(() => directory.subjectGroupYear(school, years.first), forbidden);
      await expectLater(
        directory.subjectGroups(school, first, after: page.next),
        forbidden,
      );
      expect(
        adapter.requests.where((r) => r.path.startsWith(_root)),
        hasLength(2),
      );
    },
  );

  test(
    'both independent grants current on both sides; off module or stale scope is unavailable',
    () async {
      var revoked = false;
      var after = false;
      var code = 200;
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath && revoked) {
          return (
            200,
            [
              _member([_academic]),
            ],
          );
        }
        if (r.path == _root) {
          if (after) revoked = true;
          return (code, [_group()]);
        }
        return _standard(r);
      });
      await signIn(adapter);
      final yearChoice = (await directory.academicYears(school)).first;
      final read = directory.subjectGroupYear(school, yearChoice);
      final manageOnly = SchoolMembership.fromJson(
        _member([_academic, 'subject_groups.manage']),
      );
      expect(
        () => directory.subjectGroupYear(manageOnly, yearChoice),
        forbidden,
      );
      revoked = true;
      await expectLater(directory.subjectGroups(school, read), forbidden);
      expect(adapter.requests.where((r) => r.path == _root), isEmpty);
      revoked = false;
      code = 403;
      await expectLater(directory.subjectGroups(school, read), forbidden);
      code = 200;
      after = true;
      await expectLater(directory.subjectGroups(school, read), forbidden);
      expect(adapter.requests.last.path, membershipPath);
    },
  );

  test(
    'bounded canonical closed projections and grow-only group versions',
    () async {
      Object list = [_group()];
      Object detail = _detail();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _root => (200, list),
          _exact => (200, detail),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final selected = await year();
      for (final malformed in [
        [_group(code: 'beta'), _group()],
        [_group(code: 'Z'), _group(code: 'A')],
        [_group(), _group()],
        [_group(label: 'www.example.com')],
        [_group(label: 'tabs\there')],
        [_group(state: 'RETIRED', rev: 1)],
        [_group(state: 'REOPENED')],
        [
          {..._group(), 'students': []},
        ],
        List.generate(31, (i) => _group(code: _codeFor(i + 1))),
      ]) {
        list = malformed;
        await expectLater(directory.subjectGroups(school, selected), invalid);
      }
      list = [_group(rev: 2)];
      final row = (await directory.subjectGroups(
        school,
        selected,
      )).groups.single;
      for (final malformed in [
        _detail(header: _group(rev: 1)),
        _detail(header: _group(rev: 2, label: _updated)),
        _detail(header: _group(rev: 2, state: 'RETIRED')),
        _detail(header: _group(code: 'OTHER', rev: 3)),
        _detail(header: _group(rev: 3), subjects: []),
        _detail(
          header: _group(rev: 3),
          subjects: List.generate(17, (i) => _subject(i, 'S$i', 'Subject $i')),
        ),
        _detail(
          header: _group(rev: 3),
          subjects: [_subject(1, 'P', 'One'), _subject(1, 'Q', 'Two')],
        ),
        _detail(
          header: _group(rev: 3),
          subjects: [_subject(1, 'P', 'One'), _subject(2, 'P', 'Two')],
        ),
        _detail(
          header: _group(rev: 3),
          subjects: [
            {..._subject(1, 'P', 'One'), 'learner': 'Hidden'},
          ],
        ),
      ]) {
        detail = malformed;
        await expectLater(
          directory.subjectGroupDetail(school, selected, row),
          invalid,
        );
      }
      detail = _detail(
        header: _group(rev: 3, label: _updated, state: 'RETIRED'),
      );
      final updated = await directory.subjectGroupDetail(school, selected, row);
      expect(updated.header.label, _updated);
      expect(updated.header.retired, isTrue);
      list = [_group(rev: 3, label: _updated, state: 'RETIRED')];
      final alreadyRetired = (await directory.subjectGroups(
        school,
        selected,
      )).groups.single;
      detail = _detail(header: _group(rev: 4, state: 'RETIRED'));
      await expectLater(
        directory.subjectGroupDetail(school, selected, alreadyRetired),
        invalid,
      );
    },
  );

  testWidgets(
    'works from selected staff year without roster, access is preview only at enlarged text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(find.text('Subject groups'), findsOneWidget);
      expect(find.text('Year One'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      await tap(tester, _label);
      for (final label in ['1. $_physics', '2. $_biology']) {
        await tester.scrollUntilVisible(
          find.text(label).hitTestable(),
          90,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(find.text(_id(5)), findsNothing);
      expect(find.text('Edit group'), findsNothing);
      expect(find.text('Review subject order'), findsNothing);
      expect(
        adapter.requests.where(
          (r) => r.path.endsWith('/students') || r.path.endsWith('/subjects'),
        ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unrelated grant keeps academic list usable without exposing a group action',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == membershipPath
            ? (
                200,
                [
                  _member([_academic, 'subject_groups.manage']),
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter, view: false);
      expect(find.text('Year One'), findsOneWidget);
      expect(find.text('Grade One'), findsOneWidget);
      expect(find.text('View subject groups'), findsNothing);
      expect(adapter.requests.where((r) => r.path.startsWith(_root)), isEmpty);
    },
  );

  for (final result in [
    'saved',
    'unknown',
    'unknown-still-open',
    'ranged-receipt',
    'stale',
    'revoked',
    'relocked',
  ]) {
    testWidgets('exact existing subject order: $result', (tester) async {
      var granted = true;
      var saved = false;
      var stale = false;
      final pending = Completer<(int, Object?)>();
      final adapter = _PrivateSubjectOrderAdapter((request) {
        if (request.path == membershipPath) {
          return (
            200,
            [
              _member([
                _academic,
                _grant,
                if (granted) 'academics.manage',
                if (granted) 'subject_groups.manage',
              ]),
            ],
          );
        }
        if (request.path == _exact && request.method == 'PUT') {
          expect(request.data, {
            'expectedRevision': 1,
            'label': _label,
            'subjectIds': [_id(4), _id(5)],
          });
          saved = result != 'unknown-still-open';
          if (result == 'revoked') granted = false;
          if (result == 'relocked') return pending.future;
          return result == 'unknown' || result == 'unknown-still-open'
              ? (503, null)
              : (200, _group(rev: 2));
        }
        if (request.path == _exact && stale) {
          return (200, _detail(header: _group(rev: 2)));
        }
        if (request.path == _exact && saved) {
          return (
            200,
            _detail(
              header: _group(rev: 2),
              subjects: _subjects().reversed.toList(),
            ),
          );
        }
        return _standard(request);
      }, rangedReceipt: result == 'ranged-receipt');
      await open(tester, adapter);
      await tap(tester, _label);
      expect(find.text('1. $_physics'), findsOneWidget);
      expect(find.text('Review subject order'), findsOneWidget);
      await tap(tester, 'Review subject order');
      final reviewChanged = find.widgetWithText(
        FilledButton,
        'Review changed subject order',
      );
      expect(tester.widget<FilledButton>(reviewChanged).onPressed, isNull);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tester.tap(find.byTooltip('Move BOT up'));
      await tester.pumpAndSettle();
      expect(find.text('1. $_biology'), findsOneWidget);
      await tap(tester, 'Review changed subject order');
      expect(find.text('Previously recorded order'), findsOneWidget);
      expect(find.text('Order to record'), findsOneWidget);
      expect(find.text(_id(4)), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);

      if (result == 'stale') stale = true;
      await tap(
        tester,
        'Record reviewed subject order',
        settle: result != 'relocked',
      );
      if (result == 'stale') {
        expect(
          find.textContaining('This review sent no change'),
          findsOneWidget,
        );
        expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
        expect(
          find.text('The reviewed subject order is recorded.'),
          findsNothing,
        );
        return;
      }
      if (result == 'relocked') {
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        final sent = adapter.requests.singleWhere((r) => r.method == 'PUT');
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        expect(sent.cancelToken?.isCancelled, isTrue);
        pending.complete((200, _group(rev: 2)));
        await tester.pumpAndSettle();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(find.text('Order to record'), findsNothing);
        expect(
          find.text('The reviewed subject order is recorded.'),
          findsNothing,
        );
        expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
        return;
      }
      expect(
        adapter.requests.where((r) => r.method == 'PUT').map((r) => r.path),
        [_exact],
      );
      expect(
        adapter.requests.where(
          (r) => r.path.endsWith('/students') || r.path.endsWith('/subjects'),
        ),
        isEmpty,
      );
      if (result == 'saved') {
        expect(
          find.text('The reviewed subject order is recorded.'),
          findsOneWidget,
        );
      } else if (result == 'unknown' ||
          result == 'ranged-receipt' ||
          result == 'unknown-still-open') {
        expect(find.textContaining('may already be recorded'), findsOneWidget);
        expect(find.text('Record reviewed subject order'), findsNothing);
        final afterPut = adapter.requests.indexWhere((r) => r.method == 'PUT');
        expect(adapter.requests.skip(afterPut + 1), isEmpty);
        await tap(tester, 'Check exact recorded order');
        if (result == 'unknown-still-open') {
          expect(
            find.textContaining('does not prove which attempt'),
            findsNothing,
          );
          await tap(tester, 'Back to subject group');
          await tap(tester, 'Leave review');
          await tap(tester, 'Review subject order');
          await tester.tap(find.byTooltip('Move BOT up'));
          await tester.pumpAndSettle();
          await tap(tester, 'Review changed subject order');
          await tap(tester, 'Record reviewed subject order');
          expect(
            find.textContaining('This review sent no change'),
            findsOneWidget,
          );
        } else {
          expect(
            find.textContaining('does not prove which attempt'),
            findsOneWidget,
          );
        }
        expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      } else {
        expect(
          find.textContaining('Access could not be verified'),
          findsOneWidget,
        );
        expect(
          find.text('The reviewed subject order is recorded.'),
          findsNothing,
        );
        expect(find.text('Order to record'), findsNothing);
      }
    });
  }

  final manager = SchoolMembership.fromJson(
    _member([_academic, _grant, 'academics.manage', 'subject_groups.manage']),
  );
  Future<SubjectGroupDetail> exactManagerGroup() async {
    final chosen = directory.subjectGroupYear(manager, (await directory.academicYears(manager)).first);
    final group = (await directory.subjectGroups(manager, chosen)).groups.single;
    return directory.subjectGroupDetail(manager, chosen, group);
  }

  test('retirement is explicit one-shot, verifies exact frozen order, invalidates held reorder', () async {
    var retired = false;
    final adapter = _PrivateSubjectOrderAdapter((r) {
      if (r.path == membershipPath) return (200, [_member([_academic, _grant, 'academics.manage', 'subject_groups.manage'])]);
      if (r.path == '$_exact/retire' && r.method == 'POST') {
        expect(r.data, {'expectedRevision': 1});
        retired = true;
        return (200, _group(rev: 2, state: 'RETIRED'));
      }
      if (r.path == _exact && retired) return (200, _detail(header: _group(rev: 2, state: 'RETIRED')));
      return _standard(r);
    });
    await signIn(adapter);
    final detail = await exactManagerGroup();
    final heldOrder = directory.reviewSubjectGroupOrder(detail, detail.subjects.reversed.toList());
    final review = await directory.reviewSubjectGroupRetirement(manager, detail, cancel: CancelToken());
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    expect(await directory.retireReviewedSubjectGroup(manager, review, cancel: CancelToken()), SubjectGroupRetirementOutcome.recorded);
    expect(await directory.retireReviewedSubjectGroup(manager, review, cancel: CancelToken()), SubjectGroupRetirementOutcome.notSent);
    expect(await directory.saveReviewedSubjectGroupOrder(manager, heldOrder, cancel: CancelToken()), SubjectGroupOrderOutcome.notSent);
    expect(adapter.requests.where((r) => r.method != 'GET').map((r) => r.path), ['$_exact/retire']);
  });

  test('uncertain retirement fences reorder, wrong frozen selection never clears fence; GET recovery only', () async {
    var retired = false, showRetired = false, wrongOrder = false;
    final adapter = _PrivateSubjectOrderAdapter((r) {
      if (r.path == membershipPath) return (200, [_member([_academic, _grant, 'academics.manage', 'subject_groups.manage'])]);
      if (r.path == '$_exact/retire' && r.method == 'POST') {
        retired = true;
        return (503, null);
      }
      if (r.path == _exact && retired && showRetired) {
        return (200, _detail(header: _group(rev: 2, state: 'RETIRED'),
          subjects: wrongOrder ? _subjects().reversed.toList() : _subjects()));
      }
      return _standard(r);
    });
    await signIn(adapter);
    final detail = await exactManagerGroup();
    final review = await directory.reviewSubjectGroupRetirement(manager, detail, cancel: CancelToken());
    final heldOrder = directory.reviewSubjectGroupOrder(detail, detail.subjects.reversed.toList());
    expect(await directory.retireReviewedSubjectGroup(manager, review, cancel: CancelToken()), SubjectGroupRetirementOutcome.uncertain);
    expect(directory.canReviewSubjectGroupRetirement(manager, detail), isFalse);
    expect(await directory.saveReviewedSubjectGroupOrder(manager, heldOrder, cancel: CancelToken()), SubjectGroupOrderOutcome.notSent);
    showRetired = true;
    wrongOrder = true;
    expect(await directory.checkSubjectGroupRetirement(manager, review, cancel: CancelToken()), SubjectGroupRetirementOutcome.uncertain);
    expect(directory.canReviewSubjectGroupRetirement(manager, detail), isFalse);
    wrongOrder = false;
    expect(await directory.checkSubjectGroupRetirement(manager, review, cancel: CancelToken()), SubjectGroupRetirementOutcome.observed);
    expect(adapter.requests.where((r) => r.method != 'GET').map((r) => r.path), ['$_exact/retire']);
  });

  test('uncertain legacy reorder fences held retirement even after foreground epoch resets', () async {
    final adapter = _PrivateSubjectOrderAdapter((r) {
      if (r.path == membershipPath) return (200, [_member([_academic, _grant, 'academics.manage', 'subject_groups.manage'])]);
      if (r.path == _exact && r.method == 'PUT') return (503, null);
      return _standard(r);
    });
    await signIn(adapter);
    final detail = await exactManagerGroup();
    final held = await directory.reviewSubjectGroupRetirement(manager, detail, cancel: CancelToken());
    final order = directory.reviewSubjectGroupOrder(detail, detail.subjects.reversed.toList());
    expect(await directory.saveReviewedSubjectGroupOrder(manager, order, cancel: CancelToken()), SubjectGroupOrderOutcome.uncertain);
    expect(await directory.retireReviewedSubjectGroup(manager, held, cancel: CancelToken()), SubjectGroupRetirementOutcome.notSent);
    final epoch = session.suspendProtectedReads();
    held.forget();
    await session.resumeProtectedReads(epoch, revalidate: false);
    final fresh = await exactManagerGroup();
    expect(directory.canReviewSubjectGroupRetirement(manager, fresh), isFalse);
    expect(adapter.requests.where((r) => r.method != 'GET').map((r) => r.path), [_exact]);
  });

  testWidgets('terminal retirement shows exact review, confirms once, keeps lost receipt read-only', (tester) async {
    var retired = false;
    final adapter = _PrivateSubjectOrderAdapter((r) {
      if (r.path == membershipPath) return (200, [_member([_academic, _grant, 'academics.manage', 'subject_groups.manage'])]);
      if (r.path == '$_exact/retire' && r.method == 'POST') {
        expect(r.data, {'expectedRevision': 1});
        retired = true;
        return (503, null);
      }
      if (r.path == _exact && retired) return (200, _detail(header: _group(rev: 2, state: 'RETIRED')));
      return _standard(r);
    });
    await open(tester, adapter);
    await tap(tester, _label);
    await tap(tester, 'Review subject group retirement');
    expect(find.textContaining('This code cannot be reused'), findsOneWidget);
    expect(find.textContaining(_physics), findsOneWidget);
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    await tap(tester, 'Confirm exact subject group retirement');
    expect(find.text('Confirm exact subject group retirement'), findsNothing);
    expect(find.textContaining('may already be recorded'), findsOneWidget);
    await tap(tester, 'Check exact recorded retirement');
    expect(find.textContaining('does not prove which attempt'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method != 'GET').map((r) => r.path), ['$_exact/retire']);
  });

  testWidgets('app lock cancels exact detail and suppresses a late response', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter(
      (r) => r.path == _exact ? pending.future : _standard(r),
    );
    await open(tester, adapter, view: false);
    await tap(tester, 'View subject groups');
    await tap(tester, _label, settle: false);
    for (var i = 0; i < 25 && adapter.requests.last.path != _exact; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final request = adapter.requests.last;
    expect(request.path, _exact);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete((200, _detail()));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('1. $_physics'), findsNothing);
    expect(find.text(_label), findsNothing);
    expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
  });
}
