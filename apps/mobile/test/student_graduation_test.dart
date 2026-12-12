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

const _draftGrant = 'graduation.draft';
final _draftMember = {
  ..._member,
  'permissions': [..._grants, _draftGrant],
};
final _draftSchool = SchoolMembership.fromJson(_draftMember);
final _context = '$_graduation/context';
final _knownDraft = '$_graduation/$_id';

class _PrivateDraftWire extends DirectoryAdapter {
  _PrivateDraftWire() : super(_standard);

  bool wrote = false, grant = true;
  bool loseReceipt = false, rangeReceipt = false, rangeReadback = false;
  bool dropBeforeRecording = false;
  bool recordDrift = false, denyAfterRecord = false;
  bool contextRange = false, contextNoCache = false, alreadyRecorded = false;
  String day = '2028-03-01', zone = 'Asia/Kolkata';
  String? contextClass;
  List<RequestOptions> get posts =>
      requests.where((request) => request.method == 'POST').toList();

  ResponseBody answer(
    Object? body, {
    int code = 200,
    bool ranged = false,
    bool cacheable = false,
  }) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
      if (!cacheable) 'cache-control': ['no-store'],
      if (ranged) 'content-range': ['bytes 0-16/64'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    if (path == membershipPath) {
      return answer([grant ? _draftMember : _member]);
    }
    if (path == _cap) {
      return answer({..._capability(), 'canDraft': grant, 'schoolToday': day});
    }
    if (path == _context) {
      return answer(
        {
          'academicYearId': firstId,
          'classId': contextClass ?? firstClassId,
          'academicYearLabel': _place['yearLabel'],
          'classLabel': _place['classLabel'],
          'section': _place['section'],
          'schoolToday': day,
          'timezone': zone,
        },
        ranged: contextRange,
        cacheable: contextNoCache,
      );
    }
    if (path == _graduation && options.method == 'POST') {
      if (wrote || alreadyRecorded) return answer({}, code: 409);
      if (dropBeforeRecording) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Synthetic send with no observation',
        );
      }
      wrote = true;
      if (loseReceipt) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Synthetic lost reply',
        );
      }
      return answer(
        {'id': _id, 'state': 'DRAFT', 'revision': 1},
        code: 201,
        ranged: rangeReceipt,
      );
    }
    if (path == _graduation || path == _knownDraft) {
      if (!wrote && !alreadyRecorded) return answer({}, code: 404);
      if (denyAfterRecord) grant = false;
      return answer({
        ..._record(released: false),
        'academicYearLabel': _place['yearLabel'],
        'classLabel': _place['classLabel'],
        'section': _place['section'],
        'draftedOn': recordDrift ? '2028-02-29' : day,
      }, ranged: rangeReadback);
    }
    final (code, body) = _standard(options);
    return answer(body, code: code);
  }
}

final _cancelActions = '$_knownDraft/actions';
final _cancelPost = '$_knownDraft/cancel';
final _managerMember = {
  ..._member,
  'permissions': [..._grants, 'graduation.release'],
};

class _CancellationWire extends _PrivateDraftWire {
  bool manager = false, actionable = true, changed = false, receiptLost = false;
  bool releaseRace = false, wrongExact = false, noExact = false;
  bool revokedBeforeWrite = false,
      deniedAfterWrite = false,
      rangeActions = false;
  bool rangeConfirmation = false,
      raceAtCommit = false,
      droppedBeforeCommit = false;
  Completer<void>? pendingPost;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    if (path == membershipPath) {
      return answer([
        if (revokedBeforeWrite || (changed && deniedAfterWrite))
          _member
        else if (manager)
          _managerMember
        else
          _draftMember,
      ]);
    }
    if (path == _cap) {
      return answer({
        ..._capability(),
        'canDraft': !manager,
        'canRelease': manager,
      });
    }
    if (path == _graduation) {
      return changed ? answer({}, code: 404) : answer(_record(released: false));
    }
    if (path == _knownDraft) {
      if (noExact) return answer({}, code: 404);
      return answer({
        ..._record(released: releaseRace),
        if (changed) ...{
          'state': 'CANCELLED',
          'revision': 2,
          'releasedOn': null,
        },
        if (wrongExact) ...{'id': _second['id']},
      }, ranged: changed && rangeConfirmation);
    }
    if (path == _cancelActions) {
      return answer({
        'canCancel': actionable,
        'canRelease': manager,
        'schoolToday': manager ? '2028-03-01' : null,
        'timezone': manager ? 'Asia/Kolkata' : null,
      }, ranged: rangeActions);
    }
    if (path == _cancelPost && options.method == 'POST') {
      await pendingPost?.future;
      if (raceAtCommit) {
        releaseRace = true;
        return answer({}, code: 409);
      }
      if (droppedBeforeCommit) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Synthetic failure before commit',
        );
      }
      changed = true;
      if (receiptLost) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Synthetic lost reply',
        );
      }
      return answer({'id': _id, 'state': 'CANCELLED', 'revision': 2});
    }
    final (code, body) = _standard(options);
    return answer(body, code: code);
  }
}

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

  Future<StudentPlacement> draftPlacement(_PrivateDraftWire adapter) async {
    await signIn(adapter);
    final learner = (await directory.students(_draftSchool)).students.first;
    return (await directory.studentPlacements(
      _draftSchool,
      learner.placement!,
    )).single;
  }

  Future<(SchoolMembership, StudentPlacementLink, StudentGraduationRecord)>
  cancellationRecord(_CancellationWire adapter) async {
    await signIn(adapter);
    final member = SchoolMembership.fromJson(
      adapter.manager ? _managerMember : _draftMember,
    );
    final learner = (await directory.students(member))
        .students
        .first
        .placement!;
    final draft = (await directory.graduationForKnownStudent(member, learner))!;
    return (member, learner, draft);
  }

  for (final manager in [false, true]) {
    test(
      'review and cancel the exact private draft with the ${manager ? 'manager' : 'author'} grant',
      () async {
        final adapter = _CancellationWire()..manager = manager;
        final (member, learner, draft) = await cancellationRecord(adapter);
        final lifetime = CancelToken();
        final reviewed = await directory.reviewPrivateGraduationCancellation(
          member,
          learner,
          draft,
          cancel: lifetime,
        );
        expect(adapter.posts, isEmpty);
        expect(reviewed.academicYearLabel, 'Original academic year');
        final result = await directory.cancelReviewedPrivateGraduation(
          member,
          reviewed,
          cancel: lifetime,
        );
        expect(result, PrivateGraduationCancellation.cancelled);
        expect(adapter.posts.single.path, _cancelPost);
        expect(adapter.posts.single.data, {'expectedRevision': 1});
        final requests = adapter.requests
            .skipWhile((r) => r.method != 'POST')
            .skip(1);
        expect(
          requests.any((r) => r.path == _knownDraft && r.method == 'GET'),
          isTrue,
        );
        expect(requests.any((r) => r.path == _graduation), isFalse);
      },
    );
  }

  test(
    'lost receipt is never retried; exact read can observe terminal state',
    () async {
      final adapter = _CancellationWire()..receiptLost = true;
      final (member, learner, draft) = await cancellationRecord(adapter);
      final lifetime = CancelToken();
      final reviewed = await directory.reviewPrivateGraduationCancellation(
        member,
        learner,
        draft,
        cancel: lifetime,
      );
      expect(
        await directory.cancelReviewedPrivateGraduation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      expect(
        await directory.cancelReviewedPrivateGraduation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      adapter.noExact = true;
      expect(
        await directory.checkPrivateGraduationCancellation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      adapter.noExact = false;
      adapter.rangeConfirmation = true;
      expect(
        await directory.checkPrivateGraduationCancellation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      adapter.rangeConfirmation = false;
      expect(
        await directory.checkPrivateGraduationCancellation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.observed,
      );
      expect(adapter.posts, hasLength(1));
      expect(
        adapter.requests
            .skipWhile((r) => r.method != 'POST')
            .skip(1)
            .any((r) => r.path == _graduation),
        isFalse,
      );
    },
  );

  test(
    'a release that wins the commit race never confirms cancellation',
    () async {
      final adapter = _CancellationWire()..raceAtCommit = true;
      final (member, learner, draft) = await cancellationRecord(adapter);
      final lifetime = CancelToken();
      final reviewed = await directory.reviewPrivateGraduationCancellation(
        member,
        learner,
        draft,
        cancel: lifetime,
      );
      expect(
        await directory.cancelReviewedPrivateGraduation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      expect(
        await directory.checkPrivateGraduationCancellation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      expect(adapter.releaseRace, isTrue);
      expect(adapter.posts, hasLength(1));
    },
  );

  test('another review of the same pending revision cannot replay an uncertain POST', () async {
    final adapter = _CancellationWire()..droppedBeforeCommit = true;
    final (member, learner, draft) = await cancellationRecord(adapter);
    final original = CancelToken(), reopened = CancelToken();
    final first = await directory.reviewPrivateGraduationCancellation(
      member,
      learner,
      draft,
      cancel: original,
    );
    expect(
      await directory.cancelReviewedPrivateGraduation(
        member,
        first,
        cancel: original,
      ),
      PrivateGraduationCancellation.unconfirmed,
    );
    final second = await directory.reviewPrivateGraduationCancellation(
      member,
      learner,
      draft,
      cancel: reopened,
    );
    expect(
      await directory.cancelReviewedPrivateGraduation(
        member,
        second,
        cancel: reopened,
      ),
      PrivateGraduationCancellation.notSent,
    );
    expect(adapter.posts, hasLength(1));
  });

  for (final stoppedBy in [
    'release',
    'mismatch',
    'revoked',
    'cannot cancel',
    'range',
  ]) {
    test(
      '$stoppedBy after review prevents dispatch; no substitute record or write',
      () async {
        final adapter = _CancellationWire();
        final (member, learner, draft) = await cancellationRecord(adapter);
        final lifetime = CancelToken();
        final reviewed = await directory.reviewPrivateGraduationCancellation(
          member,
          learner,
          draft,
          cancel: lifetime,
        );
        adapter.releaseRace = stoppedBy == 'release';
        adapter.wrongExact = stoppedBy == 'mismatch';
        adapter.revokedBeforeWrite = stoppedBy == 'revoked';
        adapter.actionable = stoppedBy != 'cannot cancel';
        adapter.rangeActions = stoppedBy == 'range';
        expect(
          await directory.cancelReviewedPrivateGraduation(
            member,
            reviewed,
            cancel: lifetime,
          ),
          PrivateGraduationCancellation.notSent,
        );
        expect(adapter.posts, isEmpty);
      },
    );
  }

  test(
    'selected learner proof is not transferrable; late denial never confirms',
    () async {
      final adapter = _CancellationWire()..deniedAfterWrite = true;
      final (member, learner, draft) = await cancellationRecord(adapter);
      final other = (await directory.students(member)).students.last.placement!;
      final lifetime = CancelToken();
      final before = adapter.requests.length;
      await expectLater(
        directory.reviewPrivateGraduationCancellation(
          member,
          other,
          draft,
          cancel: lifetime,
        ),
        forbidden,
      );
      expect(adapter.requests, hasLength(before));
      final reviewed = await directory.reviewPrivateGraduationCancellation(
        member,
        learner,
        draft,
        cancel: lifetime,
      );
      expect(
        await directory.cancelReviewedPrivateGraduation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      expect(
        await directory.checkPrivateGraduationCancellation(
          member,
          reviewed,
          cancel: lifetime,
        ),
        PrivateGraduationCancellation.unconfirmed,
      );
      expect(adapter.posts, hasLength(1));
    },
  );

  testWidgets(
    'selected learner can review private draft cancellation without releasing it',
    (tester) async {
      final adapter = _CancellationWire();
      await open(tester, adapter);
      await tap(tester, 'View graduation record');
      expect(find.text('Draft record · Not released'), findsOneWidget);
      await tap(tester, 'Review cancellation of this draft');
      expect(find.text('Confirm draft cancellation'), findsOneWidget);
      expect(adapter.posts, isEmpty);
      await tap(tester, 'Cancel this private draft');
      expect(find.text('Draft cancellation recorded'), findsOneWidget);
      expect(adapter.posts.single.path, _cancelPost);
      expect(find.text('Released record'), findsNothing);
    },
  );

  testWidgets('uncertain cancellation offers only exact read-only recovery', (
    tester,
  ) async {
    final adapter = _CancellationWire()..receiptLost = true;
    await open(tester, adapter);
    await tap(tester, 'View graduation record');
    await tap(tester, 'Review cancellation of this draft');
    await tap(tester, 'Cancel this private draft');
    expect(find.text('Cancellation could not be confirmed'), findsOneWidget);
    expect(find.text('Cancel this private draft'), findsNothing);
    await tap(tester, 'Check recorded status');
    expect(find.text('Draft cancellation recorded'), findsOneWidget);
    expect(
      find.textContaining('This status check did not send a change'),
      findsOneWidget,
    );
    expect(adapter.posts, hasLength(1));
  });

  testWidgets(
    'relock cancels pending draft cancellation without showing a late result',
    (tester) async {
      final pending = Completer<void>();
      final adapter = _CancellationWire()..pendingPost = pending;
      await open(tester, adapter);
      await tap(tester, 'View graduation record');
      await tap(tester, 'Review cancellation of this draft');
      await tap(tester, 'Cancel this private draft', settle: false);
      for (var frame = 0; frame < 40 && adapter.posts.isEmpty; frame++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final post = adapter.posts.single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(post.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Draft cancellation recorded'), findsNothing);
      expect(find.text('Confirm draft cancellation'), findsNothing);
      expect(find.text('Check recorded status'), findsNothing);
      expect(adapter.posts, hasLength(1));
    },
  );

  test(
    'reviewed exact school day and placement dispatch one private draft with exact readback',
    () async {
      final adapter = _PrivateDraftWire();
      final placement = await draftPlacement(adapter);
      final review = await directory.reviewPrivateGraduationDraft(
        _draftSchool,
        placement,
        cancel: CancelToken(),
      );
      expect(review.schoolDay, DateTime.utc(2028, 3, 1));
      expect(review.timezone, 'Asia/Kolkata');
      expect(review.classLabel, _place['classLabel']);
      expect(adapter.posts, isEmpty);
      expect(
        await directory.savePrivateGraduationDraft(
          _draftSchool,
          review,
          cancel: CancelToken(),
        ),
        PrivateGraduationDraftOutcome.recorded,
      );
      expect(adapter.posts.single.path, _graduation);
      expect(adapter.posts.single.data, {
        'academicYearId': firstId,
        'classId': firstClassId,
        'expectedSchoolDay': '2028-03-01',
        'expectedTimezone': 'Asia/Kolkata',
      });
      expect(adapter.posts.single.followRedirects, isFalse);
      expect(
        adapter.requests.where((r) => r.path == _knownDraft).single.method,
        'GET',
      );
      expect(
        adapter.requests
            .where((r) => r.path == _context)
            .every(
              (r) =>
                  r.queryParameters['academicYearId'] == firstId &&
                  r.queryParameters['classId'] == firstClassId,
            ),
        isTrue,
      );
      expect(
        await directory.savePrivateGraduationDraft(
          _draftSchool,
          review,
          cancel: CancelToken(),
        ),
        PrivateGraduationDraftOutcome.uncertain,
      );
      expect(adapter.posts, hasLength(1));
    },
  );

  test(
    'a second explicit review after ambiguous dispatch must not send another POST',
    () async {
      final adapter = _PrivateDraftWire()..dropBeforeRecording = true;
      final selected = await draftPlacement(adapter);
      final first = await directory.reviewPrivateGraduationDraft(
        _draftSchool,
        selected,
        cancel: CancelToken(),
      );
      expect(
        await directory.savePrivateGraduationDraft(
          _draftSchool,
          first,
          cancel: CancelToken(),
        ),
        PrivateGraduationDraftOutcome.uncertain,
      );
      expect(
        await directory.checkPrivateGraduationDraft(
          _draftSchool,
          first,
          cancel: CancelToken(),
        ),
        PrivateGraduationDraftOutcome.uncertain,
      );
      final second = await directory.reviewPrivateGraduationDraft(
        _draftSchool,
        selected,
        cancel: CancelToken(),
      );
      expect(
        await directory.savePrivateGraduationDraft(
          _draftSchool,
          second,
          cancel: CancelToken(),
        ),
        PrivateGraduationDraftOutcome.notSent,
      );
      expect(adapter.posts, hasLength(1));
    },
  );

  test(
    'only locally permitted and freshly proved draft staff can preview',
    () async {
      final adapter = _PrivateDraftWire();
      final selected = await draftPlacement(adapter);
      final before = adapter.requests.length;
      await expectLater(
        directory.reviewPrivateGraduationDraft(
          school,
          selected,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests, hasLength(before));
      adapter.grant = false;
      await expectLater(
        directory.reviewPrivateGraduationDraft(
          _draftSchool,
          selected,
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests.where((r) => r.path == _context), isEmpty);
      expect(adapter.posts, isEmpty);
    },
  );

  for (final change in [
    'day',
    'timezone',
    'scope',
    'range',
    'public cache',
    'existing',
    'relock',
  ]) {
    test('$change after initial review never dispatches a draft', () async {
      final adapter = _PrivateDraftWire();
      final placement = await draftPlacement(adapter);
      final review = await directory.reviewPrivateGraduationDraft(
        _draftSchool,
        placement,
        cancel: CancelToken(),
      );
      if (change == 'day') adapter.day = '2028-03-02';
      if (change == 'timezone') adapter.zone = 'Asia/Colombo';
      if (change == 'scope') {
        adapter.contextClass = 'bf68ea46-38ad-4cbd-8318-4d864a11baff';
      }
      if (change == 'range') adapter.contextRange = true;
      if (change == 'public cache') adapter.contextNoCache = true;
      if (change == 'existing') adapter.alreadyRecorded = true;
      if (change == 'relock') session.suspendProtectedReads();
      expect(
        await directory.savePrivateGraduationDraft(
          _draftSchool,
          review,
          cancel: CancelToken(),
        ),
        PrivateGraduationDraftOutcome.notSent,
      );
      expect(adapter.posts, isEmpty);
    });
  }

  for (final failure in [
    'lost',
    'ranged receipt',
    'ranged readback',
    'stored date',
    'late denial',
  ]) {
    test('$failure is uncertain with only neutral private readback', () async {
      final adapter = _PrivateDraftWire();
      final placement = await draftPlacement(adapter);
      final review = await directory.reviewPrivateGraduationDraft(
        _draftSchool,
        placement,
        cancel: CancelToken(),
      );
      adapter.loseReceipt = failure == 'lost';
      adapter.rangeReceipt = failure == 'ranged receipt';
      adapter.rangeReadback = failure == 'ranged readback';
      adapter.recordDrift = failure == 'stored date';
      adapter.denyAfterRecord = failure == 'late denial';
      expect(
        await directory.savePrivateGraduationDraft(
          _draftSchool,
          review,
          cancel: CancelToken(),
        ),
        PrivateGraduationDraftOutcome.uncertain,
      );
      final start = adapter.requests.length;
      final valid = failure == 'lost' || failure == 'ranged receipt';
      expect(
        await directory.checkPrivateGraduationDraft(
          _draftSchool,
          review,
          cancel: CancelToken(),
        ),
        valid
            ? PrivateGraduationDraftOutcome.observed
            : PrivateGraduationDraftOutcome.uncertain,
      );
      expect(
        adapter.requests.skip(start).every((r) => r.method == 'GET'),
        isTrue,
      );
      if (valid) {
        expect(
          adapter.requests.skip(start).where((r) => r.path == _graduation),
          hasLength(1),
        );
        expect(adapter.requests.where((r) => r.path == _knownDraft), isEmpty);
      }
      expect(adapter.posts, hasLength(1));
    });
  }

  testWidgets(
    'known draft-author can review private graduation draft from selected placement',
    (tester) async {
      final adapter = _PrivateDraftWire()..loseReceipt = true;
      await open(tester, adapter);
      expect(find.text('Current placement'), findsOneWidget);
      expect(find.text('Review private graduation draft'), findsOneWidget);
      await tap(tester, 'Review private graduation draft');
      expect(find.textContaining('Asia/Kolkata'), findsOneWidget);
      expect(adapter.posts, isEmpty);
      await tap(tester, 'Confirm private graduation draft');
      expect(adapter.posts, hasLength(1));
      expect(find.text('Confirm private graduation draft'), findsNothing);
      await tap(tester, 'Check current draft');
      expect(
        find.textContaining('cannot tell which request created it'),
        findsOneWidget,
      );
      expect(adapter.posts, hasLength(1));
      expect(find.textContaining(_id), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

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
