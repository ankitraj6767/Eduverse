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

import 'academic_browse_test.dart' show firstId, secondId;
import 'class_roster_test.dart' show firstClassId, member, studentAt;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, issued, now;

const _grant = 'placement_provenance.read';
const _all = ['academics.read', 'academics.manage', 'students.read', _grant];
const _students = '/api/v1/schools/$schoolId/students';
final _first = studentAt(1);
final _other = studentAt(2);
String _history(Map<String, String> student) =>
    '$_students/${student['id']}/placements';
String _path(String year, String item, Map<String, String> student) =>
    '/api/v1/schools/$schoolId/academic-years/$year/classes/$item/students/${student['id']}/placement-provenance';
final _exact = _path(firstId, firstClassId, _first);
final _otherExact = _path(firstId, firstClassId, _other);
const _laterClass = '220ebd61-9840-4986-998b-5f3705cfad48';
final _laterExact = _path(secondId, _laterClass, _first);
const _lastPlacement = '2030-04-13T07:15:46.123456789+05:45';
const _promoted = '2031-03-15T02:30:00-04:00';
const _from = '2028-02-29';
const _to = '2029-02-28';
const _laterFrom = '2029-03-01';
const _laterTo = '2030-02-28';
const _past = {
  'yearId': firstId,
  'yearLabel': 'Prior academic year',
  'startsOn': _from,
  'endsOn': _to,
  'classId': firstClassId,
  'classLabel': 'Prior class',
  'section': 'North',
};
const _later = {
  'yearId': secondId,
  'yearLabel': 'Later academic year',
  'startsOn': _laterFrom,
  'endsOn': _laterTo,
  'classId': _laterClass,
  'classLabel': 'Later class',
  'section': 'West',
};
Map<String, Object?> _member([List<String> grants = _all]) => {
  ...member,
  'permissions': grants,
};
Map<String, Object?> _record({
  String? outgoing = _promoted,
  String start = _from,
  String end = _to,
}) => {
  'schoolToday': '2031-03-19',
  'timezone': 'Asia/Kathmandu',
  'academicYearStartsOn': start,
  'academicYearEndsOn': end,
  'placementRecordedAt': _lastPlacement,
  'outgoingPromotionRecordedAt': outgoing,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member()]),
  _students => (200, [_first, _other]),
  _ when r.path == _history(_first) || r.path == _history(_other) => (
    200,
    [_later, _past],
  ),
  _ when r.path == _exact || r.path == _otherExact => (200, _record()),
  _ when r.path == _laterExact => (
    200,
    _record(start: _laterFrom, end: _laterTo, outgoing: null),
  ),
  _ => (404, null),
};

void main() {
  late WorkspaceSession session;
  late FakeAuth auth;
  late DateTime clock;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member());
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    auth=FakeAuth();clock=now;
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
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

  Future<(StudentPlacementLink, List<StudentPlacement>)> choose() async {
    final selected = (await directory.students(
      school,
    )).students.first.placement!;
    return (selected, await directory.studentPlacements(school, selected));
  }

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
    bool chooseDetails = false,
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
    await tap(tester, 'Student directory');
    await tap(tester, _first['displayName']!);
    if (chooseDetails) await tap(tester, 'View recorded placement details');
  }

  test(
    'exact school, emitted year/class and selected learner; preserves offsets and fractional precision',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final (learner, rows) = await choose();
      final record = await directory.readPlacementProvenance(
        school,
        learner,
        rows.last,
      );
      expect(record.placementTimestamp, _lastPlacement);
      expect(record.outgoingPromotionTimestamp, _promoted);
      expect(record.schoolToday, DateTime.utc(2031, 3, 19));
      expect(record.timezone, 'Asia/Kathmandu');
      expect(record.academicYearStart, DateTime.utc(2028, 2, 29));
      expect(adapter.requests.map((r) => r.path), [
        _students,
        _history(_first),
        membershipPath,
        _exact,
        membershipPath,
      ]);
      final read = adapter.requests[3];
      expect(read.method, 'GET');
      expect(read.queryParameters, isEmpty);
      expect(read.data, isNull);
      expect(read.followRedirects, isFalse);
      expect(read.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'null remains absence of exact outgoing record, not inferred from a later placement',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _exact ? (200, _record(outgoing: null)) : _standard(r),
      );
      await signIn(adapter);
      final (learner, rows) = await choose();
      expect(rows.map((r) => r.yearLabel), [
        _later['yearLabel'],
        _past['yearLabel'],
      ]);
      final record = await directory.readPlacementProvenance(
        school,
        learner,
        rows.last,
      );
      expect(record.outgoingPromotionTimestamp, isNull);
      expect(adapter.requests.where((r) => r.path == _laterExact), isEmpty);
    },
  );

  test(
    'different learner, school, discovery origin and app-lock epoch cannot re-use exact row',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final (learner, rows) = await choose();
      final renewed = (await directory.students(school)).students;
      final otherDirectory = SchoolDirectory(dio, session);
      final otherSchool = SchoolMembership.fromJson({
        ..._member(),
        'id': '25ae1571-a96c-40ed-8529-a25617d67576',
      });
      final row = rows.last;
      for (final other in renewed) {
        await expectLater(
          directory.readPlacementProvenance(school, other.placement!, row),
          forbidden,
        );
      }
      await expectLater(
        directory.readPlacementProvenance(otherSchool, learner, row),
        forbidden,
      );
      await expectLater(
        otherDirectory.readPlacementProvenance(school, learner, row),
        forbidden,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.readPlacementProvenance(school, learner, row),
        forbidden,
      );
      expect(
        adapter.requests.where((r) => r.path.endsWith('/placement-provenance')),
        isEmpty,
      );
    },
  );

  test(
    'loss of any required grant before/after blocks exact lookup or discards the response',
    () async {
      List<String>? removed;
      var revokeOnBody = false;
      var sawBody = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath &&
            removed != null &&
            (!revokeOnBody || sawBody)) {
          return (200, [_member(removed)]);
        }
        if (r.path == _exact) sawBody = true;
        return _standard(r);
      });
      await signIn(adapter);
      final (learner, rows) = await choose();
      for (final permission in _all) {
        removed = _all.where((value) => value != permission).toList();
        await expectLater(
          directory.readPlacementProvenance(school, learner, rows.last),
          forbidden,
        );
      }
      expect(sawBody, isFalse);
      revokeOnBody = true;
      await expectLater(
        directory.readPlacementProvenance(school, learner, rows.last),
        forbidden,
      );
      expect(sawBody, isTrue);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
    },
  );

  test(
    'invalid dates/offsets, unrelated details and mismatching placement window fail closed',
    () async {
      Map<String, Object?> payload = _record();
      final adapter = DirectoryAdapter(
        (r) => r.path == _exact ? (200, payload) : _standard(r),
      );
      await signIn(adapter);
      final (learner, rows) = await choose();
      for (final wrong in [
        {..._record(), 'targetClassId': _laterClass},
        {..._record()}..remove('outgoingPromotionRecordedAt'),
        {..._record(), 'schoolToday': '2031-02-29'},
        {..._record(), 'timezone': 'Asia/Kathmandu\nUnexpected'},
        _record(start: _laterFrom, end: _laterTo),
        {..._record(), 'placementRecordedAt': '2030-04-31T07:15:46+05:45'},
        {..._record(), 'placementRecordedAt': '2030-04-13T07:15:46'},
        {..._record(), 'placementRecordedAt': '2030-04-13T07:15:46+18:01'},
        {..._record(), 'outgoingPromotionRecordedAt': 1},
      ]) {
        payload = wrong;
        await expectLater(
          directory.readPlacementProvenance(school, learner, rows.last),
          invalid,
        );
      }
    },
  );

  test(
    'unknown record or disabled module is the same refusal, with no fallback or replay',
    () async {
      var status = 404;
      final adapter = DirectoryAdapter(
        (r) => r.path == _exact ? (status, _record()) : _standard(r),
      );
      await signIn(adapter);
      final (learner, rows) = await choose();
      for (final code in [404, 403, 401]) {
        status = code;
        final start = adapter.requests.length;
        await expectLater(
          directory.readPlacementProvenance(school, learner, rows.last),
          code == 401
              ? failure(DirectoryFailureKind.signInRequired)
              : forbidden,
        );
        expect(adapter.requests.skip(start).map((r) => r.path), [
          membershipPath,
          _exact,
        ]);
      }
    },
  );

  testWidgets(
    'only explicitly chosen row opens private facts at large text, with no target or actions',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/placement-provenance')),
        isEmpty,
      );
      await tap(tester, 'View recorded placement details');
      expect(find.text('Recorded placement details'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path == _laterExact),
        hasLength(1),
      );
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      expect(
        find.textContaining('School zone: Asia/Kathmandu'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text(_lastPlacement).hitTestable(),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.scrollUntilVisible(
        find
            .text('No outgoing promotion record was found for this placement.')
            .hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(_laterClass), findsNothing);
      expect(find.text('Promote student'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'permission omission hides action on existing placement history',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == membershipPath
            ? (
                200,
                [
                  _member(['academics.read', 'students.read', _grant]),
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text('Placement history'), findsOneWidget);
      expect(find.text('View recorded placement details'), findsNothing);
      expect(
        adapter.requests.where(
          (r) => r.path == _exact || r.path == _laterExact,
        ),
        isEmpty,
      );
    },
  );

  testWidgets('revoked permission on refresh removes exact timestamps', (
    tester,
  ) async {
    var gone = false;
    final adapter = DirectoryAdapter(
      (r) => gone && r.path == membershipPath
          ? (
              200,
              [
                _member([
                  'academics.read',
                  'students.read',
                  'academics.manage',
                ]),
              ],
            )
          : _standard(r),
    );
    await open(tester, adapter, chooseDetails: true);
    expect(find.text(_lastPlacement), findsOneWidget);
    gone = true;
    await tap(tester, 'Refresh exact placement record');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text(_lastPlacement), findsNothing);
    expect(adapter.requests.where((r) => r.path == _laterExact), hasLength(1));
  });

  testWidgets('app lock cancels exact request; late output never returns', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter(
      (r) => r.path == _laterExact ? pending.future : _standard(r),
    );
    await open(tester, adapter);
    await tap(tester, 'View recorded placement details', settle: false);
    for (var i = 0; i < 25 && adapter.requests.last.path != _laterExact; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final read = adapter.requests.last;
    expect(read.path, _laterExact);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(read.cancelToken?.isCancelled, isTrue);
    pending.complete((200, _record(start: _laterFrom, end: _laterTo)));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_lastPlacement), findsNothing);
    expect(find.text('Recorded placement details'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _laterExact), hasLength(1));
  });

  test('known promotion link accepts only explicitly selected same-learner pair and stored timestamp', () async {
    final link='$_exact/promotion-link/$secondId/$_laterClass';
    Object? raw={'promotionRecordedAt':_promoted};
    final adapter=_PrivateLinkAdapter((r)=>r.path==link?(200,raw):_standard(r));
    await signIn(adapter);
    final (learner,rows)=await choose();
    final lease=await session.access();
    final target=rows.first,source=rows.last;
    final start=adapter.requests.length;
    final observed=await directory.readKnownPlacementPromotionLink(school,learner,source,target,lease,cancel:CancelToken());
    expect(observed.recordedAt,_promoted);
    expect(adapter.requests.skip(start).map((r)=>r.path),[membershipPath,link,membershipPath]);
    final request=adapter.requests[start+1];
    expect(request.method,'GET');expect(request.data,isNull);expect(request.queryParameters,isEmpty);
    expect(request.headers['Authorization'],'Bearer ${lease.token}');
    expect(request.headers['Cache-Control'],'no-store');expect(request.followRedirects,isFalse);
    raw={'promotionRecordedAt':null};
    expect((await directory.readKnownPlacementPromotionLink(school,learner,source,target,lease,cancel:CancelToken())).recordedAt,isNull);
    for(final invalidReply in [
      {'promotionRecordedAt':_promoted,'targetClassId':_laterClass},
      {'promotionRecordedAt':'2031-03-15T02:30:00'},
      {'other':null},
    ]){
      raw=invalidReply;
      await expectLater(directory.readKnownPlacementPromotionLink(school,learner,source,target,lease,cancel:CancelToken()),invalid);
    }
    final before=adapter.requests.length;
    await expectLater(directory.readKnownPlacementPromotionLink(school,learner,source,source,lease,cancel:CancelToken()),forbidden);
    expect(adapter.requests.length,before);
  });

  test('known promotion link hides stale results on late grant loss, wrong learner and app lock', () async {
    final link='$_exact/promotion-link/$secondId/$_laterClass';
    var revoked=false, sent=false;
    final adapter=_PrivateLinkAdapter((r){
      if(r.path==link){sent=true;return (200,{'promotionRecordedAt':_promoted});}
      if(r.path==membershipPath&&revoked&&sent)return (200,[_member(_all.where((p)=>p!=_grant).toList())]);
      return _standard(r);
    });
    await signIn(adapter);
    final (learner,rows)=await choose();
    final lease=await session.access();
    final other=(await directory.students(school)).students.last.placement!;
    final otherRows=await directory.studentPlacements(school,other);
    var start=adapter.requests.length;
    await expectLater(directory.readKnownPlacementPromotionLink(school,learner,rows.last,otherRows.first,lease,cancel:CancelToken()),forbidden);
    expect(adapter.requests.length,start);
    revoked=true;
    await expectLater(directory.readKnownPlacementPromotionLink(school,learner,rows.last,rows.first,lease,cancel:CancelToken()),forbidden);
    expect(sent,isTrue);
    start=adapter.requests.length;
    session.suspendProtectedReads();
    await expectLater(directory.readKnownPlacementPromotionLink(school,learner,rows.last,rows.first,lease,cancel:CancelToken()),forbidden);
    expect(adapter.requests.length,start);
  });

  testWidgets('selects two existing history rows before one exact read, no target discovery', (tester) async {
    final link='$_exact/promotion-link/$secondId/$_laterClass';
    final adapter=_PrivateLinkAdapter((r)=>r.path==link?(200,{'promotionRecordedAt':_promoted}):_standard(r));
    await open(tester,adapter);
    expect(adapter.requests.where((r)=>r.path.contains('/promotion-link/')),isEmpty);
    await tap(tester,'Check recorded promotion link');
    await tap(tester,'Source: Prior academic year · Prior class · Section North');
    await tap(tester,'Target: Later academic year · Later class · Section West');
    expect(adapter.requests.where((r)=>r.path.contains('/promotion-link/')),isEmpty);
    await tap(tester,'Check this exact pair');
    expect(find.text(_promoted),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==link),hasLength(1));
    expect(adapter.requests.where((r)=>r.path.contains('/promotion-link/')),hasLength(1));
    expect(find.text(_laterClass),findsNothing);
    await tap(tester,'Close promotion link check');
    expect(find.text(_promoted),findsNothing);
  });

  for(final rotation in [true,false]){
    test('held exact pair body detaches on raw lock or bearer rotation and original raw-text reuse: $rotation',()async{
      final link='$_exact/promotion-link/$secondId/$_laterClass';
      final listening=Completer<void>(),detached=Completer<void>();
      final stream=StreamController<Uint8List>(
        onListen:()=>listening.complete(),onCancel:()=>detached.complete());
      final adapter=_HeldLinkAdapter(link,stream);
      await signIn(adapter);
      final (learner,rows)=await choose();
      final lease=await session.access();
      final caller=CancelToken();
      final pending=directory.readKnownPlacementPromotionLink(school,learner,rows.last,rows.first,lease,cancel:caller);
      final rejected=expectLater(pending,throwsA(isA<DirectoryFailure>()));
      await listening.future.timeout(const Duration(seconds:2));
      stream.add(Uint8List.fromList(utf8.encode('{"promotionRecordedAt":')));
      await Future<void>.delayed(Duration.zero);
      int? epoch;
      if(rotation){
        auth.onRefresh=(_)=>issued('synthetic-rotated-pair-access');
        final rotated=await session.access(rejected:lease);
        auth.onRefresh=(_)=>issued(lease.token);
        final reused=await session.access(rejected:rotated);
        expect(reused.token,lease.token);
        expect(session.isCurrentBearer(lease),isFalse);
      }else{
        epoch=session.suspendProtectedReads();
      }
      expect(adapter.requests.singleWhere((r)=>r.path==link).cancelToken?.isCancelled,isTrue);
      expect(caller.isCancelled,isFalse);
      await detached.future.timeout(const Duration(seconds:2));
      await rejected.timeout(const Duration(seconds:2));
      stream.add(Uint8List.fromList(utf8.encode('"$_promoted"}')));
      await stream.close().timeout(const Duration(seconds:2));
      if(epoch!=null)await session.resumeProtectedReads(epoch,revalidate:true);
      final count=adapter.requests.length;
      await expectLater(directory.readKnownPlacementPromotionLink(school,learner,rows.last,rows.first,lease,cancel:CancelToken()),forbidden);
      expect(adapter.requests.length,count);
      expect(adapter.requests.where((r)=>r.path==link),hasLength(1));
    });
  }

  testWidgets('observed expiry on exact-pair rebuild retires result irreversibly before timer', (tester) async {
    final link='$_exact/promotion-link/$secondId/$_laterClass';
    final adapter=_PrivateLinkAdapter((r)=>r.path==link?(200,{'promotionRecordedAt':_promoted}):_standard(r));
    await open(tester,adapter);
    await tap(tester,'Check recorded promotion link');
    await tap(tester,'Source: Prior academic year · Prior class · Section North');
    await tap(tester,'Target: Later academic year · Later class · Section West');
    await tap(tester,'Check this exact pair');
    expect(find.text(_promoted),findsOneWidget);
    final count=adapter.requests.length;
    final pane=find.byWidgetPredicate((widget)=>widget.runtimeType.toString()=='_KnownPlacementPromotionLinkAction');
    expect(pane,findsOneWidget);
    clock=now.add(const Duration(minutes:6));
    // Force an actual build before advancing the periodic timer.
    tester.element(pane).markNeedsBuild();
    await tester.pump();
    expect(find.text(_promoted),findsNothing);
    expect(find.text('Check this exact pair'),findsNothing);
    clock=now;
    await tester.pump();
    expect(find.text(_promoted),findsNothing);
    expect(find.text('Check recorded promotion link'),findsNothing);
    expect(adapter.requests.length,count);
    expect(adapter.requests.where((r)=>r.path==link),hasLength(1));
  });

}

class _PrivateLinkAdapter extends DirectoryAdapter {
  _PrivateLinkAdapter(super.reply);
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    final response=await super.fetch(options,data,cancel);
    response.headers['cache-control']=['no-store'];
    return response;
  }
}

class _HeldLinkAdapter extends _PrivateLinkAdapter {
  _HeldLinkAdapter(this.path,this.stream):super(_standard);
  final String path;
  final StreamController<Uint8List> stream;
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    if(options.path!=path)return super.fetch(options,data,cancel);
    requests.add(options);
    return ResponseBody(stream.stream,200,headers:{
      'content-type':['application/json'],'cache-control':['no-store'],
    });
  }
}
