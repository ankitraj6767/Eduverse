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
    show AppLifecycleState, Scrollable, Size, TextField;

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

final _retirePath = '$_exact/retirement';
final _labelPath = '$_exact/label';
const _newLabel = 'Synthetic North Site';

class _RetirementWire extends DirectoryAdapter {
  _RetirementWire() : super(_normal);
  bool manage = true, retired = false;
  bool drop = false, lost = false, range = false, rejectReceipt = false;
  bool revokeAfterSend = false;
  int revision = 2;
  String? changedLabel;
  String acceptedLabel = _newLabel;
  String? canonicalLabel;
  Completer<void>? pending;

  List<RequestOptions> get writes =>
      requests.where((entry) => entry.method != 'GET').toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    final entitled =
        manage && !(revokeAfterSend && (retired || changedLabel != null));
    var status = 200;
    Object? result;
    if (path == membershipPath) {
      result = [
        _member([_read, if (entitled) _manage]),
      ];
    } else if (path == _caps) {
      result = _capability(manage: entitled);
    } else if (path == _root) {
      result = [
        _campus(1, retired: retired, revision: revision),
        _campus(2, retired: true, label: _retired),
      ];
    } else if (path == _exact) {
      result = _campus(
        1,
        label: changedLabel,
        retired: retired,
        revision: revision,
      );
    } else if (path == _labelPath && request.method == 'PUT') {
      expect(request.data, {'label': acceptedLabel, 'expectedRevision': revision});
      if (!drop) {
        changedLabel = canonicalLabel ?? acceptedLabel;
        revision++;
      }
      if (lost || drop) {
        status = 503;
      } else {
        result = {'id': _id(rejectReceipt ? 2 : 1), 'revision': revision};
      }
    } else if (path == _retirePath && request.method == 'PUT') {
      await pending?.future;
      if (!drop) {
        retired = true;
        revision++;
      }
      if (lost || drop) {
        status = 503;
      } else {
        result = {'id': _id(rejectReceipt ? 2 : 1), 'revision': revision};
      }
    } else {
      status = 404;
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      status,
      headers: {
        'content-type': ['application/json'],
        'cache-control': ['no-store'],
        if (range && path == _retirePath) 'content-range': ['bytes 0-30/55'],
      },
    );
  }
}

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

  testWidgets('campus label change requires a separate exact confirmation', (
    tester,
  ) async {
    final adapter = _RetirementWire();
    await open(tester, adapter);
    await tap(tester, _firstLabel);
    await tap(tester, 'Change campus catalogue label');
    await tester.enterText(find.byType(TextField), _newLabel);
    await tap(tester, 'Review new label');
    expect(find.text('Review campus label change'), findsOneWidget);
    expect(find.text('Catalogue code: SITE_1'), findsOneWidget);
    expect(adapter.writes, isEmpty);
    await tap(tester, 'Confirm this campus label change');
    expect(find.text('Campus label change verified'), findsOneWidget);
    expect(adapter.writes.single.path, _labelPath);
    expect(adapter.writes.single.data, {'label': _newLabel, 'expectedRevision': 2});
    expect(adapter.requests.last.path, _caps);
  });

  testWidgets('lost campus label receipt offers only exact read-back', (
    tester,
  ) async {
    final adapter = _RetirementWire()..lost = true;
    await open(tester, adapter);
    await tap(tester, _firstLabel);
    await tap(tester, 'Change campus catalogue label');
    await tester.enterText(find.byType(TextField), _newLabel);
    await tap(tester, 'Review new label');
    await tap(tester, 'Confirm this campus label change');
    expect(
      find.text('Campus label change could not be confirmed'),
      findsOneWidget,
    );
    expect(find.text('Confirm this campus label change'), findsNothing);
    expect(adapter.writes, hasLength(1));
    await tap(tester, 'Check this exact campus label');
    expect(find.text('This exact record has the reviewed label'), findsOneWidget);
    expect(adapter.writes, hasLength(1));
  });

  testWidgets('late label manage loss hides the proposed label and recheck', (
    tester,
  ) async {
    final adapter = _RetirementWire()..revokeAfterSend = true;
    await open(tester, adapter);
    await tap(tester, _firstLabel);
    await tap(tester, 'Change campus catalogue label');
    await tester.enterText(find.byType(TextField), _newLabel);
    await tap(tester, 'Review new label');
    await tap(tester, 'Confirm this campus label change');
    expect(find.text('This campus record is unavailable'), findsOneWidget);
    expect(find.text('Catalogue code: SITE_1'), findsNothing);
    expect(find.textContaining(_newLabel), findsNothing);
    expect(find.text('Check this exact campus label'), findsNothing);
    expect(adapter.writes.single.path, _labelPath);
    expect(adapter.requests.last.path, membershipPath);
  });

  test('canonical label readback does not claim a different spelling', () async {
    final adapter = _RetirementWire()
      ..acceptedLabel = 'Cafe\u0301 Site'
      ..canonicalLabel = 'Caf\u00e9 Site';
    await start(adapter);
    final actor = SchoolMembership.fromJson(_member([_read, _manage]));
    final life = CancelToken();
    final page = await directory.campusCatalogue(actor, cancel: life);
    final review = await directory.reviewCampusLabelChange(
      actor, page.records.first, adapter.acceptedLabel, cancel: life,
    );
    expect(
      await directory.sendCampusLabelChange(actor, review, cancel: life),
      CampusLabelChangeOutcome.unconfirmed,
    );
    expect(
      await directory.checkCampusLabelChange(actor, review, cancel: life),
      CampusLabelChangeOutcome.unconfirmed,
    );
    expect(adapter.writes.single.path, _labelPath);
  });

  test('a non-decimal numeral alone cannot start campus label review', () async {
    final adapter = _RetirementWire();
    await start(adapter);
    final actor = SchoolMembership.fromJson(_member([_read, _manage]));
    final life = CancelToken();
    final page = await directory.campusCatalogue(actor, cancel: life);
    final reads = adapter.requests.length;
    await expectLater(
      directory.reviewCampusLabelChange(
        actor, page.records.first, '\u2164', cancel: life,
      ),
      invalid,
    );
    expect(adapter.requests, hasLength(reads));
  });

  test('an uncertain label mutation fences retirement of the same revision', () async {
    final adapter = _RetirementWire()..drop = true;
    await start(adapter);
    final actor = SchoolMembership.fromJson(_member([_read, _manage]));
    final life = CancelToken();
    final page = await directory.campusCatalogue(actor, cancel: life);
    final target = page.records.first;
    final rename = await directory.reviewCampusLabelChange(
      actor, target, _newLabel, cancel: life,
    );
    final retire = await directory.reviewCampusRetirement(
      actor, target, cancel: life,
    );
    expect(
      await directory.sendCampusLabelChange(actor, rename, cancel: life),
      CampusLabelChangeOutcome.unconfirmed,
    );
    expect(
      await directory.retireReviewedCampus(actor, retire, cancel: life),
      CampusRetirementOutcome.notSent,
    );
    expect(adapter.writes.single.path, _labelPath);
  });

  testWidgets('a campus reader does not get the label editor', (tester) async {
    final adapter = _RetirementWire()..manage = false;
    await open(tester, adapter);
    await tap(tester, _firstLabel);
    expect(find.text('Change campus catalogue label'), findsNothing);
    expect(adapter.writes, isEmpty);
  });

  testWidgets('manager reviews and retires one exact campus catalogue record', (
    tester,
  ) async {
    final adapter = _RetirementWire();
    await open(tester, adapter);
    await tap(tester, _firstLabel);
    expect(find.text('Review terminal campus retirement'), findsOneWidget);
    await tap(tester, 'Review terminal campus retirement');
    expect(find.text(_firstLabel), findsOneWidget);
    expect(find.text('Catalogue code: SITE_1'), findsOneWidget);
    expect(find.textContaining('Assigned-catalogue readers'), findsOneWidget);
    expect(
      find.textContaining('does not edit users or linked records'),
      findsOneWidget,
    );
    expect(adapter.writes, isEmpty);
    await tap(tester, 'Cancel campus retirement review');
    expect(adapter.writes, isEmpty);
    await tap(tester, 'Review terminal campus retirement');
    await tap(tester, 'Retire this exact campus record');
    expect(find.text('Campus catalogue record retired'), findsOneWidget);
    expect(adapter.writes.single.path, _retirePath);
    expect(adapter.writes.single.queryParameters, isEmpty);
    expect(adapter.writes.single.data, {'expectedRevision': 2});
    expect(
      adapter.requests.where((entry) => entry.path == _root),
      hasLength(1),
    );
  });

  for (final kind in ['lost', 'ranged', 'wrong-row']) {
    testWidgets(
      'campus $kind receipt only permits exact read-only observation',
      (tester) async {
        final adapter = _RetirementWire()
          ..lost = kind == 'lost'
          ..range = kind == 'ranged'
          ..rejectReceipt = kind == 'wrong-row';
        await open(tester, adapter);
        await tap(tester, _firstLabel);
        await tap(tester, 'Review terminal campus retirement');
        await tap(tester, 'Retire this exact campus record');
        expect(
          find.text('Campus retirement could not be confirmed'),
          findsOneWidget,
        );
        expect(find.text('Campus catalogue record retired'), findsNothing);
        final since = adapter.requests.length;
        await tap(tester, 'Check this exact campus record');
        expect(
          find.text('This exact campus record is retired'),
          findsOneWidget,
        );
        expect(find.textContaining('not which request'), findsOneWidget);
        final recovery = adapter.requests.skip(since);
        expect(recovery.every((entry) => entry.method == 'GET'), isTrue);
        expect(recovery.where((entry) => entry.path == _exact), hasLength(1));
        expect(adapter.writes, hasLength(1));
      },
    );
  }

  testWidgets('stale selected campus revision cannot be retired', (
    tester,
  ) async {
    final adapter = _RetirementWire();
    await open(tester, adapter);
    await tap(tester, _firstLabel);
    await tap(tester, 'Review terminal campus retirement');
    adapter.revision++;
    await tap(tester, 'Retire this exact campus record');
    expect(find.text('No new retirement request was sent'), findsOneWidget);
    expect(adapter.writes, isEmpty);
  });

  testWidgets('late campus manage loss conceals review and result', (
    tester,
  ) async {
    final adapter = _RetirementWire()..revokeAfterSend = true;
    await open(tester, adapter);
    await tap(tester, _firstLabel);
    await tap(tester, 'Review terminal campus retirement');
    await tap(tester, 'Retire this exact campus record');
    expect(
      find.text('This exact campus record is unavailable'),
      findsOneWidget,
    );
    expect(find.text('Check this exact campus record'), findsNothing);
    expect(find.text(_firstLabel), findsNothing);
    expect(adapter.writes, hasLength(1));
  });

  test(
    'uncertain same campus CAS cannot be repeated on another review',
    () async {
      final adapter = _RetirementWire()..drop = true;
      await start(adapter);
      final actor = SchoolMembership.fromJson(_member([_read, _manage]));
      final life = CancelToken();
      final page = await directory.campusCatalogue(actor, cancel: life);
      final target = page.records.first;
      final a = await directory.reviewCampusRetirement(
        actor,
        target,
        cancel: life,
      );
      final b = await directory.reviewCampusRetirement(
        actor,
        target,
        cancel: life,
      );
      final outcomes = await Future.wait([
        directory.retireReviewedCampus(actor, a, cancel: life),
        directory.retireReviewedCampus(actor, b, cancel: life),
      ]);
      expect(
        outcomes,
        unorderedEquals([
          CampusRetirementOutcome.unconfirmed,
          CampusRetirementOutcome.notSent,
        ]),
      );
      final back = await directory.reviewCampusRetirement(
        actor,
        target,
        cancel: life,
      );
      expect(
        await directory.retireReviewedCampus(actor, back, cancel: life),
        CampusRetirementOutcome.notSent,
      );
      expect(adapter.writes.single.path, _retirePath);
    },
  );

  testWidgets(
    'locking cancels pending campus retirement and hides late result',
    (tester) async {
      final pending = Completer<void>();
      final adapter = _RetirementWire()..pending = pending;
      await open(tester, adapter);
      await tap(tester, _firstLabel);
      await tap(tester, 'Review terminal campus retirement');
      await tap(tester, 'Retire this exact campus record', settle: false);
      for (var i = 0; i < 45 && adapter.writes.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final request = adapter.writes.single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Campus catalogue record retired'), findsNothing);
      expect(find.text(_firstLabel), findsNothing);
      expect(adapter.writes, hasLength(1));
    },
  );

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
