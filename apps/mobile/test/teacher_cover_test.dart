import 'dart:async';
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

const _base = '/api/v1/schools/$schoolId';
const _cap = '$_base/timetable-substitutions/capabilities';
const _mine = '$_base/my-timetable-substitutions';
const _profile = '$_mine/profile';
const _today = '2028-02-29';
const _permission = 'timetable_substitutions.cover';
final _member = {
  ...activeMember,
  'permissions': [_permission],
};
String _id(int n) => 'd5faf405-46c1-4d93-835f-${n.toString().padLeft(12, '0')}';

Map<String, Object?> _capability({
  String day = _today,
  String timezone = 'Asia/Kolkata',
  bool cover = true,
}) => {
  'canRead': false,
  'canDraft': false,
  'canPublish': false,
  'canCover': cover,
  'schoolToday': day,
  'timezone': timezone,
};
Map<String, Object?> _ownProfile({bool? enabled = true, int number = 900}) => {
  'id': enabled == null ? null : _id(number),
  'label': enabled == null ? null : 'Synthetic teacher display label',
  'enabled': enabled ?? false,
};
Map<String, Object?> _cover(int n) => {
  'id': _id(n),
  'yearId': _id(901),
  'classId': _id(902),
  'termId': _id(903),
  'periodId': _id(904),
  'coverOn': _today,
  'startsAt': '09:05',
  'endsAt': '09:55',
  'timezone': 'Asia/Kathmandu',
  'subjectLabel': 'Synthetic math cover',
  'classLabel': 'Class Cedar',
};

String _point(String id) =>
    '$_mine/occurrences/${_id(901)}/${_id(902)}/'
    '${_id(903)}/${_id(904)}/$_today/$id';

class _CoverProofAdapter extends DirectoryAdapter {
  _CoverProofAdapter(super.reply);

  String? pointCacheControl = 'no-store';
  bool rangedPoint = false, rangedList = false;
  int? stalledListStatus;
  StreamController<Uint8List>? stalledBody;
  final stalledCleanup = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path == _mine && stalledListStatus != null) {
      requests.add(options);
      final body = StreamController<Uint8List>(
        onCancel: () => stalledCleanup.future,
      );
      stalledBody = body;
      body.add(Uint8List.fromList([91])); // '[' with no end or continuation.
      return ResponseBody(
        body.stream,
        stalledListStatus!,
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-store'],
        },
      );
    }
    final response = await super.fetch(options, data, cancel);
    final point = options.path.startsWith('$_mine/occurrences/');
    final cacheControl = point ? pointCacheControl : 'no-store';
    if (cacheControl != null) {
      response.headers['cache-control'] = [cacheControl];
    }
    if ((point && rangedPoint) || (options.path == _mine && rangedList)) {
      response.headers['Content-Range'] = ['bytes 0-4/10'];
    }
    return response;
  }
}

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _cap => (200, _capability()),
  _profile => (200, _ownProfile()),
  _mine => (200, [_cover(1)]),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);
  final staleDate = failure(DirectoryFailureKind.invalidDate);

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

  Future<TeacherCoverDates> todayDates() async => TeacherCoverDates.review(
    await directory.teacherCoverWindow(school),
    _today,
    _today,
  )!;

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      155,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool show = true,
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
    if (show) await tap(tester, 'My teacher cover');
  }

  test('reviewed self cover enable and disable each send one exact preference', () async {
    bool? enabled;
    final adapter = _CoverProofAdapter((r) {
      if (r.path == _profile) {
        if (r.method == 'PUT') {
          final data = r.data as Map<String, Object?>;
          expect(data.keys, ['enabled']);
          enabled = data['enabled'] as bool;
        }
        return (200, _ownProfile(enabled: enabled));
      }
      return _standard(r);
    });
    await signIn(adapter);
    final life = CancelToken();
    for (final desired in [true, false]) {
      final window = await directory.teacherCoverWindow(school);
      final before = adapter.requests.where((r) => r.method == 'PUT').length;
      final review = await directory.reviewCoverPreference(school, window,
        enabled: desired, cancel: life);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(before));
      expect(await directory.confirmCoverPreference(school, review, cancel: life),
        CoverPreferenceOutcome.recorded);
      expect(await directory.confirmCoverPreference(school, review, cancel: life),
        CoverPreferenceOutcome.notSent);
      final writes = adapter.requests.where((r) => r.method == 'PUT').toList();
      expect(writes, hasLength(before + 1));
      expect(writes.last.path, _profile);
      expect(writes.last.data, {'enabled': desired});
      expect(writes.last.followRedirects, isFalse);
      expect(writes.last.headers['Cache-Control'], 'no-store');
    }
    expect(adapter.requests.where((r) => r.path == _mine), isEmpty);
  });

  test('cover preference current authority loss before confirm sends no write', () async {
    var allowed = true;
    final adapter = _CoverProofAdapter((r) {
      if (r.path == membershipPath && !allowed) return (200, [activeMember]);
      if (r.path == _profile) return (200, _ownProfile(enabled: false));
      return _standard(r);
    });
    await signIn(adapter);
    final life = CancelToken();
    final window = await directory.teacherCoverWindow(school);
    final review = await directory.reviewCoverPreference(school, window,
      enabled: true, cancel: life);
    allowed = false;
    expect(await directory.confirmCoverPreference(school, review, cancel: life),
      CoverPreferenceOutcome.notSent);
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  for (final condition in ['receipt', 'readback']) {
    test('uncertain cover preference $condition never resends', () async {
      var wrote = false;
      final adapter = _CoverProofAdapter((r) {
        if (r.path == _profile) {
          if (r.method == 'PUT') {
            wrote = true;
            return (200, condition == 'receipt'
              ? {..._ownProfile(), 'extra': 'unexpected'} : _ownProfile());
          }
          return (200, _ownProfile(enabled: false,
            number: wrote && condition == 'readback' ? 901 : 900));
        }
        return _standard(r);
      });
      await signIn(adapter);
      final life = CancelToken();
      final window = await directory.teacherCoverWindow(school);
      final review = await directory.reviewCoverPreference(school, window,
        enabled: true, cancel: life);
      expect(await directory.confirmCoverPreference(school, review, cancel: life),
        CoverPreferenceOutcome.uncertain);
      expect(await directory.confirmCoverPreference(school, review, cancel: life),
        CoverPreferenceOutcome.notSent);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    });
  }

  test('relock invalidates reviewed cover preference before write', () async {
    final adapter = _CoverProofAdapter((r) => r.path == _profile
      ? (200, _ownProfile(enabled: false)) : _standard(r));
    await signIn(adapter);
    final life = CancelToken();
    final window = await directory.teacherCoverWindow(school);
    final review = await directory.reviewCoverPreference(school, window,
      enabled: true, cancel: life);
    session.suspendProtectedReads();
    expect(await directory.confirmCoverPreference(school, review, cancel: life),
      CoverPreferenceOutcome.notSent);
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  testWidgets('cover preference needs explicit separate confirmation', (tester) async {
    var enabled = false;
    final adapter = _CoverProofAdapter((r) {
      if (r.path == _profile) {
        if (r.method == 'PUT') enabled = true;
        return (200, _ownProfile(enabled: enabled));
      }
      return _standard(r);
    });
    await open(tester, adapter);
    await tap(tester, 'Review cover preference');
    expect(find.text('Enable my cover profile'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    await tap(tester, 'Confirm this cover preference');
    expect(find.text('Exact cover preference verified.'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
  });

  test(
    'independent exact cover grant and current capability must precede profile',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap
            ? (200, {..._capability(cover: false), 'canRead': true})
            : _standard(r),
      );
      await signIn(adapter);
      expect(school.canReadAcademics, isFalse);
      expect(school.canReadOwnTeacherCover, isTrue);
      final staffReader = SchoolMembership.fromJson({
        ...activeMember,
        'permissions': ['timetable_substitutions.read'],
      });
      await expectLater(directory.teacherCoverWindow(staffReader), forbidden);
      expect(adapter.requests, isEmpty);
      await expectLater(directory.teacherCoverWindow(school), forbidden);
      expect(adapter.requests.map((r) => r.path), [_cap]);
    },
  );

  test('absent or disabled own profile yields no verified dates', () async {
    bool? enabled;
    final adapter = DirectoryAdapter(
      (r) => r.path == _profile
          ? (200, _ownProfile(enabled: enabled))
          : _standard(r),
    );
    await signIn(adapter);
    final absent = await directory.teacherCoverWindow(school);
    expect(absent.profileEnabled, isFalse);
    expect(TeacherCoverDates.review(absent, _today, _today), isNull);
    enabled = false;
    final disabled = await directory.teacherCoverWindow(school);
    expect(disabled.profileEnabled, isFalse);
    expect(TeacherCoverDates.review(disabled, _today, _today), isNull);
    expect(adapter.requests.map((r) => r.path), [
      _cap,
      _profile,
      _cap,
      _profile,
    ]);
  });

  test(
    'bounded school dates, opaque page cursor and exact published scope, with no writes',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _cover(i + 1))
                    : [_cover(51)],
              )
            : _standard(r),
      );
      await signIn(adapter);
      final window = await directory.teacherCoverWindow(school);
      expect(window.earliest, DateTime.utc(2028, 1, 30));
      expect(window.latest, DateTime.utc(2028, 3, 30));
      expect(TeacherCoverDates.review(window, '2028-01-30', _today), isNotNull);
      expect(TeacherCoverDates.review(window, _today, '2028-03-30'), isNotNull);
      expect(
        TeacherCoverDates.review(window, '2028-01-30', '2028-03-01'),
        isNull,
      );
      expect(TeacherCoverDates.review(window, _today, '2028-03-31'), isNull);
      expect(TeacherCoverDates.review(window, '2027-02-29', _today), isNull);
      expect(TeacherCoverDates.review(window, '2028-03-01', _today), isNull);
      final dates = TeacherCoverDates.review(window, _today, _today)!;
      final first = await directory.myTeacherCover(school, dates);
      final next = await directory.myTeacherCover(
        school,
        dates,
        after: first.next,
      );
      final cover = next.occurrences.single;
      expect(next.next, isNull);
      expect(cover.coverOn, DateTime.utc(2028, 2, 29));
      expect(cover.startsAt, '09:05');
      expect(cover.endsAt, '09:55');
      expect(cover.timezone, 'Asia/Kathmandu');
      expect(cover.subject, 'Synthetic math cover');
      expect(cover.classLabel, 'Class Cedar');
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _profile,
        _cap,
        _profile,
        _mine,
        _cap,
        _profile,
        _cap,
        _profile,
        _mine,
        _cap,
        _profile,
      ]);
      expect(adapter.requests[9].queryParameters, {
        'from': _today,
        'to': _today,
        'limit': 50,
        'after': _id(50),
      });
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
    },
  );

  test(
    'cursor cannot cross ranges, directory, tenant, or app lock epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine
            ? (200, List.generate(50, (i) => _cover(i + 1)))
            : _standard(r),
      );
      await signIn(adapter);
      final window = await directory.teacherCoverWindow(school);
      final dates = TeacherCoverDates.review(window, _today, _today)!;
      final otherDates = TeacherCoverDates.review(
        window,
        _today,
        '2028-03-01',
      )!;
      final page = await directory.myTeacherCover(school, dates);
      final before = adapter.requests.length;
      await expectLater(
        directory.myTeacherCover(school, otherDates, after: page.next),
        forbidden,
      );
      await expectLater(
        directory.myTeacherCover(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': [_permission],
          }),
          dates,
        ),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(dio, session).myTeacherCover(school, dates),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(directory.myTeacherCover(school, dates), forbidden);
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'malformed local schedule, oversized/unsorted and staff projection fail closed',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final dates = await todayDates();
      for (final rows in [
        [_cover(1), _cover(1)],
        [_cover(2), _cover(1)],
        List.generate(51, (i) => _cover(i + 1)),
        [
          {..._cover(1), 'teacherSubject': 'unrelated account'},
        ],
        [
          {..._cover(1), 'coverOn': '2028-03-01'},
        ],
        [
          {..._cover(1), 'startsAt': '09:05+05:45'},
        ],
        [
          {..._cover(1), 'endsAt': '09:00'},
        ],
        [
          {..._cover(1), 'timezone': '<not a zone>'},
        ],
        [
          {..._cover(1), 'subjectLabel': 'Math\u202e'},
        ],
        [
          {..._cover(1), 'periodId': 'unknown'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _mine ? (200, rows) : _standard(r),
        );
        await expectLater(directory.myTeacherCover(school, dates), invalid);
      }
    },
  );

  test(
    'profile substitution and school day rollover during read suppress the returned rows',
    () async {
      var state = 0;
      late DirectoryAdapter adapter;
      adapter = DirectoryAdapter((r) {
        if (r.path == _mine) state++;
        if (r.path == _profile && state == 1) {
          return (200, _ownProfile(number: 911));
        }
        if (r.path == _cap && state == 3) {
          return (200, _capability(day: '2028-03-01'));
        }
        return _standard(r);
      });
      await signIn(adapter);
      final dates = await todayDates();
      await expectLater(directory.myTeacherCover(school, dates), forbidden);
      expect(adapter.requests.last.path, _profile);
      state = 2;
      await expectLater(directory.myTeacherCover(school, dates), staleDate);
      expect(adapter.requests.last.path, _profile);
    },
  );

  testWidgets('family/reader has no entry and queries no cover endpoints', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == membershipPath ? (200, [activeMember]) : _standard(r),
    );
    await open(tester, adapter, show: false);
    await tap(tester, 'Canteen menus');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('My teacher cover'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path.contains('substitutions')),
      isEmpty,
    );
  });

  testWidgets('disabled profile renders no date or writes', (tester) async {
    final adapter = DirectoryAdapter(
      (r) =>
          r.path == _profile ? (200, _ownProfile(enabled: null)) : _standard(r),
    );
    await open(tester, adapter);
    expect(find.textContaining('cover profile is not enabled'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(adapter.requests.map((r) => r.path), [
      membershipPath,
      _cap,
      _profile,
    ]);
  });

  testWidgets(
    'large-text flow shows dated class and subject, time, but not staff identities or actions',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _cap,
        _profile,
      ]);
      await tap(tester, 'Show my confirmed cover');
      await tester.scrollUntilVisible(
        find.textContaining('09:05 to 09:55 · Asia/Kathmandu').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Synthetic math cover'), findsOneWidget);
      expect(find.text('Class: Class Cedar'), findsOneWidget);
      expect(
        find.text('Tuesday, February 29, 2028 (school date)'),
        findsOneWidget,
      );
      expect(find.text('Synthetic teacher display label'), findsNothing);
      expect(find.text(_id(902)), findsNothing);
      expect(find.text('Claim'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('partial cover page is unavailable, not an empty schedule', (
    tester,
  ) async {
    var complete = false;
    final adapter = _CoverProofAdapter((request) {
      if (request.path == _mine) {
        return complete ? (200, <Object?>[]) : (206, <Object?>[]);
      }
      return _standard(request);
    });
    await open(tester, adapter);
    await tap(tester, 'Show my confirmed cover');
    expect(
      find.text('Confirmed teacher cover could not be loaded'),
      findsOneWidget,
    );
    expect(
      find.text('No confirmed cover is visible for these dates.'),
      findsNothing,
    );
    final original = adapter.requests.where((r) => r.path == _mine).single;
    complete = true;
    await tap(tester, 'Try again');
    expect(
      find.text('No confirmed cover is visible for these dates.'),
      findsOneWidget,
    );
    final attempts = adapter.requests.where((r) => r.path == _mine).toList();
    expect(attempts, hasLength(2));
    expect(attempts.last.queryParameters, original.queryParameters);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('ranged cover page hides rows and retries the same cursor', (
    tester,
  ) async {
    final exactRow = {..._cover(51), 'subjectLabel': 'Synthetic later cover'};
    final adapter = _CoverProofAdapter((request) {
      if (request.path != _mine) return _standard(request);
      return request.queryParameters['after'] == null
          ? (200, List.generate(50, (index) => _cover(index + 1)))
          : (200, [exactRow]);
    });
    await open(tester, adapter);
    await tap(tester, 'Show my confirmed cover');
    adapter.rangedList = true;
    await tap(tester, 'Next page');
    expect(
      find.text('Confirmed teacher cover could not be loaded'),
      findsOneWidget,
    );
    expect(find.text('Synthetic later cover'), findsNothing);
    expect(find.text('Synthetic math cover'), findsNothing);
    final original = adapter.requests.where((r) => r.path == _mine).last;
    expect(original.queryParameters['after'], _id(50));
    adapter.rangedList = false;
    await tap(tester, 'Try again');
    await tester.scrollUntilVisible(
      find.text('Synthetic later cover').hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Synthetic later cover'), findsOneWidget);
    final attempts = adapter.requests.where((r) => r.path == _mine).toList();
    expect(attempts, hasLength(3));
    expect(attempts.last.queryParameters, original.queryParameters);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  for (final status in [206, 200]) {
    testWidgets(
      'stalled cover body $status never holds cleanup or shows absence',
      (tester) async {
        final adapter = _CoverProofAdapter(_standard)
          ..stalledListStatus = status;
        addTearDown(() {
          adapter.stalledCleanup.complete();
          if (adapter.stalledBody case final body?) unawaited(body.close());
        });
        await open(tester, adapter);
        await tap(tester, 'Show my confirmed cover', settle: false);
        for (var i = 0; i < 25 && adapter.stalledBody == null; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(adapter.stalledBody, isNotNull);
        if (status == 200) await tester.pump(const Duration(seconds: 16));
        await tester.pumpAndSettle();
        expect(
          find.text('Confirmed teacher cover could not be loaded'),
          findsOneWidget,
        );
        expect(
          find.text('No confirmed cover is visible for these dates.'),
          findsNothing,
        );
        expect(adapter.stalledCleanup.isCompleted, isFalse);
        final request = adapter.requests.where((r) => r.path == _mine).single;
        expect(request.cancelToken?.isCancelled, isTrue);
      },
    );
  }

  testWidgets('denied own cover retains hard access denial, not a retry', (
    tester,
  ) async {
    final adapter = _CoverProofAdapter(
      (request) => request.path == _mine ? (403, null) : _standard(request),
    );
    await open(tester, adapter);
    await tap(tester, 'Show my confirmed cover');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(
      find.text('No confirmed cover is visible for these dates.'),
      findsNothing,
    );
    expect(adapter.requests.where((r) => r.path == _mine), hasLength(1));
  });

  testWidgets(
    'app lock cancels pending coverage and does not restore private rows after resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _mine ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Show my confirmed cover', settle: false);
      for (var i = 0; i < 20 && adapter.requests.last.path != _mine; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _mine);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [_cover(1)]));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic math cover'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _mine), hasLength(1));
    },
  );

  test('exact cover recheck proves one whole private occurrence GET', () async {
    const rowId = '00000000-0000-0000-0001-000000000000';
    final original = {..._cover(1), 'id': rowId};
    final exact = _point(rowId);
    final adapter = _CoverProofAdapter((r) {
      if (r.path == exact) {
        return (200, {...original, 'subjectLabel': 'Fresh exact cover'});
      }
      if (r.path == _mine) return (200, [original]);
      return _standard(r);
    });
    await signIn(adapter);
    final dates = await todayDates();
    final list = await directory.myTeacherCover(school, dates);
    final requests = adapter.requests.length;
    final fresh = await directory.recheckOwnTeacherCover(
      school,
      dates,
      list.occurrences.single,
    );
    expect(fresh?.subject, 'Fresh exact cover');
    final point = adapter.requests.skip(requests).toList();
    expect(point.map((r) => r.path), [_cap, _profile, exact, _cap, _profile]);
    expect(point[2].queryParameters, isEmpty);
    expect(point.every((r) => r.method == 'GET' && !r.followRedirects), isTrue);
  });

  test(
    'incomplete, public and wrong occurrence bodies never qualify',
    () async {
      const zero = '00000000-0000-0000-0000-000000000000';
      final original = {..._cover(1), 'id': zero};
      final exact = _point(zero);
      (int, Object?) answer = (200, original);
      final adapter = _CoverProofAdapter((r) {
        if (r.path == exact) {
          expect(r.queryParameters, isEmpty);
          return answer;
        }
        if (r.path == _mine) return (200, [original]);
        return _standard(r);
      });
      await signIn(adapter);
      final dates = await todayDates();
      final list = await directory.myTeacherCover(school, dates);
      final item = list.occurrences.single;
      Future<OwnTeacherCover?> recheck() =>
          directory.recheckOwnTeacherCover(school, dates, item);
      expect(await recheck(), isNotNull);
      answer = (206, original);
      await expectLater(recheck(), invalid);
      answer = (200, original);
      adapter.rangedPoint = true;
      await expectLater(recheck(), invalid);
      adapter.rangedPoint = false;
      for (final cache in [null, 'public, no-store', 'x="a,no-store,b"']) {
        adapter.pointCacheControl = cache;
        await expectLater(recheck(), invalid);
      }
      adapter.pointCacheControl = 'private, no-store';
      for (final body in [
        [original],
        {...original, 'termId': _id(995)},
        {...original, 'coverOn': '2028-03-01'},
        {...original, 'endsAt': '10:05'},
        {...original, 'teacherSubject': 'not the selected recipient'},
        _cover(2),
      ]) {
        answer = (200, body);
        await expectLater(recheck(), invalid);
      }
      answer = (404, null);
      expect(await recheck(), isNull);
      adapter.pointCacheControl = null;
      await expectLater(recheck(), invalid);
    },
  );

  test('exact scope fails without fallback or auth retry', () async {
    final exact = _point(_id(1));
    final adapter = _CoverProofAdapter(
      (r) => r.path == exact ? (401, null) : _standard(r),
    );
    await signIn(adapter);
    final dates = await todayDates();
    final selected = (await directory.myTeacherCover(
      school,
      dates,
    )).occurrences.single;
    final unrelated = TeacherCoverDates.review(
      await directory.teacherCoverWindow(school),
      _today,
      '2028-03-01',
    )!;
    final before = adapter.requests.length;
    await expectLater(
      directory.recheckOwnTeacherCover(school, unrelated, selected),
      forbidden,
    );
    expect(adapter.requests.length, before);
    await expectLater(
      directory.recheckOwnTeacherCover(school, dates, selected),
      failure(DirectoryFailureKind.signInRequired),
    );
    expect(adapter.requests.skip(before).map((r) => r.path), [
      _cap,
      _profile,
      exact,
    ]);
  });

  test(
    'late capability loss prevents a valid point response from rendering',
    () async {
      var mayCover = true;
      final exact = _point(_id(1));
      final adapter = _CoverProofAdapter((r) {
        if (r.path == _cap) return (200, _capability(cover: mayCover));
        if (r.path == exact) {
          mayCover = false;
          return (200, _cover(1));
        }
        return _standard(r);
      });
      await signIn(adapter);
      final dates = await todayDates();
      final listed = await directory.myTeacherCover(school, dates);
      final before = adapter.requests.length;
      await expectLater(
        directory.recheckOwnTeacherCover(
          school,
          dates,
          listed.occurrences.single,
        ),
        forbidden,
      );
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        _profile,
        exact,
        _cap,
      ]);
    },
  );

  testWidgets(
    'exact recheck clears the range row and a missing occurrence does not infer cancellation',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final exact = _point(_id(1));
      final adapter = _CoverProofAdapter(
        (r) => r.path == exact ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'Show my confirmed cover');
      await tap(tester, 'Check this occurrence', settle: false);
      await tester.pump();
      expect(find.text('Synthetic math cover'), findsNothing);
      pending.complete((404, null));
      await tester.pumpAndSettle();
      expect(find.text('Cover occurrence'), findsOneWidget);
      expect(
        find.text(
          'This occurrence could not be verified as your confirmed cover.',
        ),
        findsOneWidget,
      );
      expect(find.text('Synthetic math cover'), findsNothing);
      expect(adapter.requests.where((r) => r.path == exact), hasLength(1));
    },
  );
}
