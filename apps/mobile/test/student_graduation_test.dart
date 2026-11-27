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

import 'academic_browse_test.dart' show firstId;
import 'class_roster_test.dart' show firstClassId, member, studentAt;
import 'my_children_test.dart' show membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _staffGrant = 'graduation.read';
const _students = '/api/v1/schools/$schoolId/students';
const _cap = '/api/v1/schools/$schoolId/graduation/capabilities';
final _first = studentAt(1);
final _second = studentAt(2);
final _placement = '$_students/${_first['id']}/placements';
final _graduation = '$_students/${_first['id']}/graduation';
final _otherGraduation = '$_students/${_second['id']}/graduation';
const _id = '10274131-70d2-43c0-9c66-384276b91c25';
const _grants = ['academics.read', 'students.read', _staffGrant];
final _member = {...member, 'permissions': _grants};
const _place = {
  'yearId': firstId,
  'yearLabel': 'Current placement',
  'startsOn': '2028-01-01',
  'endsOn': '2028-12-31',
  'classId': firstClassId,
  'classLabel': 'New class',
  'section': 'North',
};
Map<String, Object?> _capability({bool allowed = true}) => {
  'canRead': allowed,
  'canDraft': true,
  'canRelease': true,
  'schoolToday': '2028-03-01',
};
Map<String, Object?> _record({bool released = true}) => {
  'id': _id,
  'academicYearId': firstId,
  'classId': firstClassId,
  'academicYearLabel': 'Original academic year',
  'classLabel': 'Original class',
  'section': 'East',
  'draftedOn': '2028-02-29',
  'releasedOn': released ? '2028-03-01' : null,
  'state': released ? 'RELEASED' : 'DRAFT',
  'revision': released ? 2 : 1,
};
(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _students => (200, [_first, _second]),
  _cap => (200, _capability()),
  _ when r.path == _placement => (200, [_place]),
  _ when r.path == _graduation => (200, _record()),
  _ when r.path == _otherGraduation => (200, _record(released: false)),
  _ => (404, null),
};

void main() {
  late FakeAuth auth;
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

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

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<List<StudentSummary>> selected() async =>
      (await directory.students(school)).students;

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      145,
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
    await tap(tester, 'Student directory');
    await tap(tester, _first['displayName']!);
  }

  test(
    'only previously selected exact current school learner path; no roster or writes',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final learners = await selected();
      final first = await directory.graduationForKnownStudent(
        school,
        learners[0].placement!,
      );
      final second = await directory.graduationForKnownStudent(
        school,
        learners[1].placement!,
      );
      expect(first!.released, isTrue);
      expect(first.draftedOn, DateTime.utc(2028, 2, 29));
      expect(first.releasedOn, DateTime.utc(2028, 3, 1));
      expect(first.academicYearLabel, 'Original academic year');
      expect(second!.released, isFalse);
      expect(adapter.requests.map((r) => r.path), [
        _students,
        membershipPath,
        _cap,
        _graduation,
        membershipPath,
        _cap,
        membershipPath,
        _cap,
        _otherGraduation,
        membershipPath,
        _cap,
      ]);
      expect(
        adapter.requests
            .skip(1)
            .every(
              (r) =>
                  r.method == 'GET' &&
                  !r.followRedirects &&
                  r.headers['Cache-Control'] == 'no-store' &&
                  r.queryParameters.isEmpty &&
                  r.data == null,
            ),
        isTrue,
      );
    },
  );

  test(
    'negative capability, loss of picker grant, other school or epoch never reaches exact record',
    () async {
      var lost = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath when lost => (
            200,
            [
              {
                ..._member,
                'permissions': ['students.read', _staffGrant],
              },
            ],
          ),
          _cap => (200, _capability(allowed: false)),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final learner = (await selected()).first.placement!;
      final count = adapter.requests.length;
      await expectLater(
        directory.graduationForKnownStudent(
          SchoolMembership.fromJson(member),
          learner,
        ),
        forbidden,
      );
      await expectLater(
        directory.graduationForKnownStudent(
          SchoolMembership.fromJson({...otherMember, 'permissions': _grants}),
          learner,
        ),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).graduationForKnownStudent(school, learner),
        forbidden,
      );
      expect(adapter.requests, hasLength(count));
      await expectLater(
        directory.graduationForKnownStudent(school, learner),
        forbidden,
      );
      expect(adapter.requests.last.path, _cap);
      lost = true;
      await expectLater(
        directory.graduationForKnownStudent(school, learner),
        forbidden,
      );
      expect(adapter.requests.last.path, membershipPath);
      session.suspendProtectedReads();
      await expectLater(
        directory.graduationForKnownStudent(school, learner),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.path == _graduation), isEmpty);
    },
  );

  test(
    'partial/expanded private projection and cancelled current record reject',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final learner = (await selected()).first.placement!;
      for (final body in [
        {..._record(), 'staffSubject': 'Hidden name'},
        {..._record(), 'state': 'CANCELLED'},
        {..._record(), 'revision': 1},
        {..._record(), 'releasedOn': '2028-02-28'},
        {..._record(), 'academicYearId': 'not-a-uuid'},
        {..._record(), 'section': 'East\u202e'},
        {..._record(released: false)}..remove('releasedOn'),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _graduation ? (200, body) : _standard(r),
        );
        await expectLater(
          directory.graduationForKnownStudent(school, learner),
          invalid,
        );
      }
    },
  );

  test(
    'once scoped 401 is accepted as sign-in required; no replay or refresh lookup',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _graduation ? (401, null) : _standard(r),
      );
      await signIn(adapter);
      final learner = (await selected()).first.placement!;
      await expectLater(
        directory.graduationForKnownStudent(school, learner),
        failure(DirectoryFailureKind.signInRequired),
      );
      expect(
        adapter.requests.where((r) => r.path == _graduation),
        hasLength(1),
      );
      expect(adapter.requests.last.path, _graduation);
    },
  );

  test(
    'absence is safe empty only while post-read capability still permits',
    () async {
      var postDenied = false;
      var sent = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _graduation) {
          sent = true;
          return (404, null);
        }
        if (r.path == _cap && sent && postDenied) {
          return (200, _capability(allowed: false));
        }
        return _standard(r);
      });
      await signIn(adapter);
      final learner = (await selected()).first.placement!;
      expect(
        await directory.graduationForKnownStudent(school, learner),
        isNull,
      );
      sent = false;
      postDenied = true;
      await expectLater(
        directory.graduationForKnownStudent(school, learner),
        forbidden,
      );
      expect(adapter.requests.last.path, _cap);
    },
  );

  testWidgets(
    'narrow read from previously selected student only shows historic record, no changes',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(find.text('Placement history'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.contains('graduation')),
        isEmpty,
      );
      await tap(tester, 'View graduation record');
      expect(find.text('Released record'), findsOneWidget);
      expect(find.textContaining('Historical record only'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Released on:').hitTestable(),
        115,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('Recorded class: Original class · Section East'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Drafted on: Tuesday, February 29, 2028'),
        findsOneWidget,
      );
      expect(find.text(_first['displayName']!), findsNothing);
      expect(find.textContaining(_first['studentNumber']!), findsNothing);
      expect(find.text(_id), findsNothing);
      expect(find.text('Graduated'), findsNothing);
      expect(find.text('Release'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(adapter.requests.where((r) => r.path == _students), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('negative current capability shows only denial, no record read', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _cap ? (200, _capability(allowed: false)) : _standard(r),
    );
    await open(tester, adapter);
    await tap(tester, 'View graduation record');
    expect(
      find.text('Graduation record access is unavailable'),
      findsOneWidget,
    );
    expect(find.text('Released record'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _graduation), isEmpty);
  });

  testWidgets(
    'lock cancels protected read and clears selected record on resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _graduation ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'View graduation record', settle: false);
      for (
        var i = 0;
        i < 25 && adapter.requests.last.path != _graduation;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _graduation);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _record()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Released record'), findsNothing);
      expect(find.text('View graduation record'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _graduation),
        hasLength(1),
      );
    },
  );
  testWidgets(
    'a selected learner does not create a graduation entry without the staff grant',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == membershipPath ? (200, [member]) : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text('Placement history'), findsOneWidget);
      expect(find.text('View graduation record'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path.contains('graduation')),
        isEmpty,
      );
    },
  );
}
