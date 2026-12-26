import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/staff_followup_create_trace.dart';
import 'workspace_directory_test.dart' show allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, issued, now;

const _root = '/api/v1/schools/$schoolId/staff-followups';
const _mine = '$_root/mine';
const _id = '3baed394-76d5-41ed-8568-000000000001';
const _exact = '$_mine/$_id';
const _grant = 'staff_followups.own';
const _clock = {
  'schoolToday': '2028-02-28',
  'latestDueOn': '2028-05-28',
  'timezone': 'Asia/Kathmandu',
};
const _changedClock = {
  'schoolToday': '2028-02-29',
  'latestDueOn': '2028-05-29',
  'timezone': 'America/Los_Angeles',
};
const _review = {
  'kind': 'CHECK_SHARED_EQUIPMENT',
  'priority': 'HIGH',
  'dueOn': '2028-02-29',
  'expectedSchoolDay': '2028-02-28',
  'expectedTimezone': 'Asia/Kathmandu',
};
const _open = {
  'id': _id,
  'kind': 'CHECK_SHARED_EQUIPMENT',
  'priority': 'HIGH',
  'dueOn': '2028-02-29',
  'timezone': 'Asia/Kathmandu',
  'state': 'OPEN',
  'revision': 1,
};
final _closed = {..._open, 'state': 'COMPLETED', 'revision': 2};
const _ranged = {
  'content-range': ['items 0-0/2'],
};

FollowupCreateTraceStep _cap([
  Object? value = _clock,
  int status = 200,
  Map<String, List<String>> overrides = const {},
]) => (
  method: 'GET',
  path: '$_root/capabilities',
  reply: (_) => followupTraceJson(status, value, overrides: overrides),
);

FollowupCreateTraceStep _post([
  int status = 201,
  Object? row = _open,
  Map<String, List<String>> overrides = const {},
]) => (
  method: 'POST',
  path: _mine,
  reply: (_) => followupTraceJson(status, row, overrides: overrides),
);

FollowupCreateTraceStep _read([int status = 200, Object? row = _open]) =>
    (method: 'GET', path: _exact, reply: (_) => followupTraceJson(status, row));

FollowupCreateTraceStep _postWire(
  List<int> bytes, {
  Map<String, List<String>> headers = const {
    'content-type': ['application/json'],
    'cache-control': ['no-store'],
  },
}) => (
  method: 'POST',
  path: _mine,
  reply: (_) => ResponseBody.fromBytes(bytes, 201, headers: headers),
);

FollowupCreateTraceStep _member([bool granted=true]) => (
  method: 'GET', path: '/api/v1/me/schools',
  reply: (_) => followupTraceJson(200,[{...allowedSchool,'permissions':[if(granted) _grant]}]),
);
FollowupCreateTraceStep _observe([int status=200,Object? row=_open]) => (
  method:'POST',path:'$_mine/creation-observation',reply:(_)=>followupTraceJson(status,row),
);
Matcher _issue(StaffFollowupCreateIssue expected) => throwsA(same(expected));

void main() {
  late WorkspaceSession session;
  late FakeAuth auth;
  late SchoolDirectory directory;
  late CancelToken lifetime;
  late Dio dio;
  final school = SchoolMembership.fromJson({
    ...allowedSchool,
    'permissions': [_grant],
  });
  final wrongSchool = SchoolMembership.fromJson({
    ...allowedSchool,
    'id': '1cb2f972-f312-4234-b392-cd2a7ff69c6b',
    'permissions': [_grant],
  });
  final noGrant = SchoolMembership.fromJson({
    ...allowedSchool,
    'permissions': [],
  });

  setUp(() async {
    auth = FakeAuth();
    session = WorkspaceSession(auth, MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
    lifetime = CancelToken();
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    if (!lifetime.isCancelled) lifetime.cancel();
    session.dispose();
    dio.close(force: true);
  });

  StaffFollowupCreateTrace trace(List<FollowupCreateTraceStep> steps) {
    final adapter = StaffFollowupCreateTrace(
      school: schoolId,
      bearer: 'access-initial',
      reviewed: _review,
      script: steps,
    );
    dio.httpClientAdapter = adapter;
    return adapter;
  }

  ReviewedStaffFollowupCreate? draft(
    StaffFollowupCreateWindow limits,
    String day,
  ) => ReviewedStaffFollowupCreate.review(
    limits,
    kind: StaffFollowupKind.equipment,
    priority: StaffFollowupPriority.high,
    dueOn: day,
  );

  Future<ReviewedStaffFollowupCreate> review() async => draft(
    await directory.prepareOwnStaffFollowupCreate(school, lifetime: lifetime),
    '2028-02-29',
  )!;

  test(
    'review has exact server school dates, no write and no invalid date default',
    () async {
      final adapter = trace([_cap()]);
      final limits = await directory.prepareOwnStaffFollowupCreate(
        school,
        lifetime: lifetime,
      );
      expect(limits.schoolToday, DateTime.utc(2028, 2, 28));
      expect(limits.latestDueOn, DateTime.utc(2028, 5, 28));
      expect(limits.timezone, 'Asia/Kathmandu');
      for (final day in ['2028-02-28', '2028-02-29', '2028-05-28']) {
        expect(draft(limits, day)?.dueOn, isNotNull);
      }
      for (final day in [
        '',
        '2028-02-27',
        '2028-02-30',
        '2028-05-29',
        '2028-3-01',
        ' 2028-02-29',
      ]) {
        expect(draft(limits, day), isNull);
      }
      adapter.expectFinished(expectedPosts: 0);
    },
  );

  test(
    'no capability or writes without existing permission or from other school/directory',
    () async {
      final adapter = trace([_cap()]);
      await expectLater(
        directory.prepareOwnStaffFollowupCreate(noGrant, lifetime: lifetime),
        failure(DirectoryFailureKind.forbidden),
      );
      final draft = await review();
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.denied),
      );
      await expectLater(
        directory.createReviewedOwnStaffFollowup(wrongSchool, draft),
        _issue(StaffFollowupCreateIssue.denied),
      );
      adapter.expectFinished(expectedPosts: 0);
    },
  );

  test(
    'the reviewed send claims synchronously; success needs own GET and final capability',
    () async {
      final incoming = Completer<void>();
      final first = Completer<ResponseBody>();
      final postIncoming = Completer<void>();
      final postGate = Completer<ResponseBody>();
      final adapter = trace([
        _cap(),
        (
          method: 'GET',
          path: '$_root/capabilities',
          reply: (_) {
            incoming.complete();
            return first.future;
          },
        ),
        (
          method: 'POST',
          path: _mine,
          reply: (_) {
            postIncoming.complete();
            return postGate.future;
          },
        ),
        _read(200, _closed),
        _cap(_changedClock),
      ]);
      final draft = await review();
      final result = directory.createReviewedOwnStaffFollowup(school, draft);
      await incoming.future;
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      first.complete(followupTraceJson(200, _clock));
      await postIncoming.future;
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      await expectLater(
        directory.observeReviewedOwnStaffFollowupCreation(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      postGate.complete(followupTraceJson(201, _open));
      final verified = await result;
      expect(verified.disposition, StaffFollowupCreateDisposition.recorded);
      expect(verified.record.state, StaffFollowupState.completed);
      expect(verified.record.dueOn, DateTime.utc(2028, 2, 29));
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      adapter.expectFinished(expectedPosts: 1);
    },
  );

  for (final (name, second, expected) in [
    (
      'rolled day and zone',
      _cap(_changedClock),
      StaffFollowupCreateIssue.stale,
    ),
    ('partial', _cap(_clock, 206), StaffFollowupCreateIssue.notSent),
    ('range', _cap(_clock, 200, _ranged), StaffFollowupCreateIssue.notSent),
    (
      'bad window',
      _cap({..._clock, 'latestDueOn': '2028-05-27'}),
      StaffFollowupCreateIssue.notSent,
    ),
    (
      'no-store missing',
      _cap(_clock, 200, {
        'cache-control': ['private'],
      }),
      StaffFollowupCreateIssue.notSent,
    ),
    ('scope denied', _cap(_clock, 403), StaffFollowupCreateIssue.denied),
    ('sign-in denied', _cap(_clock, 401), StaffFollowupCreateIssue.denied),
  ]) {
    test('preflight $name prevents any write', () async {
      final adapter = trace([_cap(), second]);
      final draft = await review();
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(expected),
      );
      await expectLater(
        directory.observeReviewedOwnStaffFollowupCreation(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      adapter.expectFinished(expectedPosts: 0);
    });
  }

  final validWire = jsonEncode(_open);
  for (final (name, ambiguous) in [
    ('queued', _post(202)),
    ('partial', _post(206)),
    ('ranged', _post(201, _open, _ranged)),
    (
      'cacheable',
      _post(201, _open, {
        'cache-control': ['public, no-store'],
      }),
    ),
    (
      'non-UTF8 media',
      _post(201, _open, {
        'content-type': ['application/json; charset=latin1'],
      }),
    ),
    ('wrong fields', _post(201, {..._open, 'priority': 'NORMAL'})),
    ('201 terminal', _post(201, _closed)),
    ('wrong revision', _post(201, {..._open, 'revision': 1.0})),
    (
      'extra row fields',
      _post(201, {..._open, 'staffSubject': 'not expected'}),
    ),
    (
      'aliased duplicate key',
      _postWire(
        utf8.encode(
          validWire.replaceFirst(
            '"revision":1',
            r'"rev\u0069sion":2,"revision":1',
          ),
        ),
      ),
    ),
    ('empty stream', _postWire([])),
    ('invalid UTF8', _postWire([255, 254])),
    ('oversized stream', _postWire(List.filled(8193, 32))),
    (
      'timeout',
      (
        method: 'POST',
        path: _mine,
        reply: (RequestOptions req) => throw DioException(
          requestOptions: req,
          type: DioExceptionType.receiveTimeout,
        ),
      ),
    ),
  ]) {
    test(
      '$name receipt is unconfirmed and cannot select an exact GET',
      () async {
        final adapter = trace([_cap(), _cap(), ambiguous]);
        final draft = await review();
        await expectLater(
          directory.createReviewedOwnStaffFollowup(school, draft),
          _issue(StaffFollowupCreateIssue.observeRecordedOperation),
        );
        await expectLater(
          directory.checkReviewedOwnStaffFollowup(school, draft),
          _issue(StaffFollowupCreateIssue.unconfirmed),
        );
        await expectLater(
          directory.createReviewedOwnStaffFollowup(school, draft),
          _issue(StaffFollowupCreateIssue.unconfirmed),
        );
        adapter.expectFinished(expectedPosts: 1);
      },
    );
  }

  test(
    'read-only observation reuses exact original body with historical clock',
    () async {
      final adapter = trace([
        _cap(),
        _cap(),
        _post(503),
        _member(),
        _observe(200, _closed),
        _read(200, _closed),
        _member(),
      ]);
      final draft = await review();
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.observeRecordedOperation),
      );
      final result = await directory.observeReviewedOwnStaffFollowupCreation(
        school,
        draft,
      );
      expect(
        result.disposition,
        StaffFollowupCreateDisposition.previouslyRecorded,
      );
      expect(result.record.state, StaffFollowupState.completed);
      await expectLater(
        directory.observeReviewedOwnStaffFollowupCreation(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      adapter.expectFinished(expectedPosts: 2);
    },
  );

  test(
    'unavailable observation does not establish whether the operation committed',
    () async {
      final adapter = trace([
        _cap(),
        _cap(),
        _post(503),
        _member(),
        _observe(404),
      ]);
      final draft = await review();
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.observeRecordedOperation),
      );
      await expectLater(directory.observeReviewedOwnStaffFollowupCreation(school,draft),
        _issue(StaffFollowupCreateIssue.unconfirmed));
      await expectLater(directory.createReviewedOwnStaffFollowup(school,draft),
        _issue(StaffFollowupCreateIssue.unconfirmed));
      adapter.expectFinished(expectedPosts: 2);
    },
  );

  test(
    'invalid observation neither establishes success nor authorizes another POST',
    () async {
      final adapter = trace([
        _cap(),
        _cap(),
        _post(503),
        _member(),
        _observe(201),
      ]);
      final draft = await review();
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.observeRecordedOperation),
      );
      await expectLater(
        directory.observeReviewedOwnStaffFollowupCreation(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      await expectLater(
        directory.observeReviewedOwnStaffFollowupCreation(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      adapter.expectFinished(expectedPosts: 2);
    },
  );

  test('late observation membership loss suppresses current receipt', () async {
    final adapter=trace([_cap(),_cap(),_post(503),_member(),_observe(),_read(),_member(false)]);
    final draft=await review();
    await expectLater(directory.createReviewedOwnStaffFollowup(school,draft),_issue(StaffFollowupCreateIssue.observeRecordedOperation));
    await expectLater(directory.observeReviewedOwnStaffFollowupCreation(school,draft),_issue(StaffFollowupCreateIssue.denied));
    await expectLater(directory.createReviewedOwnStaffFollowup(school,draft),_issue(StaffFollowupCreateIssue.unconfirmed));
    adapter.expectFinished(expectedPosts:2);
  });
  for(final rotate in [false,true]){
    test('held post-header observation detaches after raw suspension or intermediate and reused bearer: $rotate', () async {
      final listening=Completer<void>(),detached=Completer<void>();
      final held=StreamController<Uint8List>(onListen:()=>listening.complete(),onCancel:()=>detached.complete());
      final adapter=trace([_cap(),_cap(),_post(503),_member(),(
        method:'POST',path:'$_mine/creation-observation',
        reply:(_)=>ResponseBody(held.stream,200,headers:{'content-type':['application/json'],'cache-control':['no-store']}),
      )]);
      final draft=await review();
      await expectLater(directory.createReviewedOwnStaffFollowup(school,draft),_issue(StaffFollowupCreateIssue.observeRecordedOperation));
      final lease=await session.access();
      final pending=directory.observeReviewedOwnStaffFollowupCreation(school,draft);
      final rejected=expectLater(pending,_issue(StaffFollowupCreateIssue.denied));
      await listening.future.timeout(const Duration(seconds:2));
      held.add(Uint8List.fromList(utf8.encode('{"id":')));
      await Future<void>.delayed(Duration.zero);
      int? epoch;
      if(rotate){
        auth.onRefresh=(_)=>issued('synthetic-followup-intermediate',refresh:'refresh-initial');
        final rotated=await session.access(rejected:lease);
        auth.onRefresh=(_)=>issued(lease.token,refresh:'refresh-initial');
        final reused=await session.access(rejected:rotated);
        expect(reused.token,lease.token);expect(session.isCurrentBearer(lease),isFalse);
      }else{epoch=session.suspendProtectedReads();}
      await detached.future.timeout(const Duration(seconds:2));
      await rejected.timeout(const Duration(seconds:2));
      expect(adapter.requests.last.cancelToken?.isCancelled,isTrue);
      expect(lifetime.isCancelled,isFalse);
      held.add(Uint8List.fromList(utf8.encode('"$_id"}')));
      await held.close().timeout(const Duration(seconds:2));
      if(epoch!=null)await session.resumeProtectedReads(epoch,revalidate:true);
      expect(draft.observationCurrent,isFalse);
      await expectLater(directory.observeReviewedOwnStaffFollowupCreation(school,draft),throwsA(isA<StaffFollowupCreateIssue>()));
      adapter.expectFinished(expectedPosts:2);
    });
  }
  for (final status in [401, 403, 404]) {
    test('POST $status fails closed without refreshing or retrying', () async {
      final adapter = trace([_cap(), _cap(), _post(status)]);
      final draft = await review();
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.denied),
      );
      await expectLater(
        directory.observeReviewedOwnStaffFollowupCreation(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      adapter.expectFinished(expectedPosts: 1);
    });
  }

  for (final (name, interrupted) in [
    ('exact GET outage', [_read(503)]),
    ('exact GET partial', [_read(206)]),
    ('final capability partial', [_read(), _cap(_clock, 200, _ranged)]),
  ]) {
    test(
      '$name after a known receipt offers only same exact read recovery',
      () async {
        final adapter = trace([
          _cap(),
          _cap(),
          _post(),
          ...interrupted,
          _read(),
          _cap(),
        ]);
        final draft = await review();
        await expectLater(
          directory.createReviewedOwnStaffFollowup(school, draft),
          _issue(StaffFollowupCreateIssue.checkExactFollowup),
        );
        await expectLater(
          directory.observeReviewedOwnStaffFollowupCreation(school, draft),
          _issue(StaffFollowupCreateIssue.unconfirmed),
        );
        final result = await directory.checkReviewedOwnStaffFollowup(
          school,
          draft,
        );
        expect(result.disposition, StaffFollowupCreateDisposition.recorded);
        adapter.expectFinished(expectedPosts: 1);
      },
    );
  }

  for (final (name, receipt, rest, expected) in [
    (
      'different exact ID',
      _post(),
      [
        _read(200, {..._open, 'id': '3baed394-76d5-41ed-8568-000000000002'}),
      ],
      StaffFollowupCreateIssue.unconfirmed,
    ),
    (
      'changed exact immutable field',
      _post(),
      [
        _read(200, {..._open, 'timezone': 'Etc/UTC'}),
      ],
      StaffFollowupCreateIssue.unconfirmed,
    ),
    (
      'terminal reversal',
      _post(200, _closed),
      [_read()],
      StaffFollowupCreateIssue.unconfirmed,
    ),
    (
      'other terminal state',
      _post(200, _closed),
      [
        _read(200, {..._closed, 'state': 'DISMISSED'}),
      ],
      StaffFollowupCreateIssue.unconfirmed,
    ),
    (
      'denied exact access',
      _post(),
      [_read(403)],
      StaffFollowupCreateIssue.denied,
    ),
    (
      'missing exact access',
      _post(),
      [_read(404)],
      StaffFollowupCreateIssue.denied,
    ),
    (
      'capability revoked after exact access',
      _post(),
      [_read(), _cap(_clock, 403)],
      StaffFollowupCreateIssue.denied,
    ),
  ]) {
    test('$name never displays or reloads a different record', () async {
      final adapter = trace([_cap(), _cap(), receipt, ...rest]);
      final draft = await review();
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(expected),
      );
      await expectLater(
        directory.checkReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.unconfirmed),
      );
      adapter.expectFinished(expectedPosts: 1);
    });
  }

  test(
    'same review cannot resume after the protected epoch changes and restores',
    () async {
      final adapter = trace([_cap(), _cap()]);
      final draft = await review();
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: false);
      await expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.denied),
      );
      final fresh = await review();
      expect(fresh, isNot(same(draft)));
      adapter.expectFinished(expectedPosts: 0);
    },
  );

  for (final stage in ['preflight', 'post', 'exact', 'final capability']) {
    test(
      'late $stage response after relock cannot continue or show content',
      () async {
        final started = Completer<void>();
        final gate = Completer<ResponseBody>();
        Future<ResponseBody> pending(RequestOptions _) {
          started.complete();
          return gate.future;
        }

        final adapter = trace([
          _cap(),
          if (stage == 'preflight')
            (method: 'GET', path: '$_root/capabilities', reply: pending)
          else
            _cap(),
          if (stage == 'post')
            (method: 'POST', path: _mine, reply: pending)
          else if (stage != 'preflight')
            _post(),
          if (stage == 'exact') (method: 'GET', path: _exact, reply: pending),
          if (stage == 'final capability') ...[
            _read(),
            (method: 'GET', path: '$_root/capabilities', reply: pending),
          ],
        ]);
        final draft = await review();
        final rejected = expectLater(
          directory.createReviewedOwnStaffFollowup(school, draft),
          _issue(StaffFollowupCreateIssue.denied),
        );
        await started.future;
        session.suspendProtectedReads();
        gate.complete(
          stage == 'preflight' || stage == 'final capability'
              ? followupTraceJson(200, _clock)
              : followupTraceJson(stage == 'post' ? 201 : 200, _open),
        );
        await rejected;
        adapter.expectFinished(expectedPosts: stage == 'preflight' ? 0 : 1);
      },
    );
  }

  test(
    'closing pane during exact read aborts and forbids later attempts with its review',
    () async {
      final started = Completer<void>();
      final gate = Completer<ResponseBody>();
      final adapter = trace([
        _cap(),
        _cap(),
        _post(),
        (
          method: 'GET',
          path: _exact,
          reply: (_) {
            started.complete();
            return gate.future;
          },
        ),
      ]);
      final draft = await review();
      final rejected = expectLater(
        directory.createReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.denied),
      );
      await started.future;
      lifetime.cancel();
      gate.complete(followupTraceJson(200, _open));
      await rejected;
      await expectLater(
        directory.checkReviewedOwnStaffFollowup(school, draft),
        _issue(StaffFollowupCreateIssue.denied),
      );
      adapter.expectFinished(expectedPosts: 1);
    },
  );
}
