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
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart'
    show
        activeMember,
        child,
        childrenPath,
        fullPage,
        membershipPath,
        otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/my-conferences';
const _cap = '$_root/capabilities';
String _linked(int n) => '$_root/children/${child(n)['studentId']}';
String _slots(int n) => '${_linked(n)}/slots';
String _reservations(int n) => '${_linked(n)}/reservations';
String _slotId(int n) =>
    '9294af8f-daf0-4c8a-a00e-${n.toString().padLeft(12, '0')}';
String _reservationId(int n) =>
    '1fdc463c-dd4e-474f-9c99-${n.toString().padLeft(12, '0')}';
String _book(int child, int slot) =>
    '${_slots(child)}/${_slotId(slot)}/reservation';
String _cancel(int child, int booking) =>
    '${_reservations(child)}/${_reservationId(booking)}/cancel';
Map<String, Object?> _slot(int n) => {
  'id': _slotId(n),
  'label': 'Synthetic meeting $n',
  'facilitatorLabel': 'Synthetic facilitator',
  'startsAt': '2028-02-29T03:30:00Z',
  'endsAt': '2028-02-29T03:50:00Z',
  'serviceOn': '2028-02-29',
  'localStart': '09:00',
  'localEnd': '09:20',
  'timezone': 'Asia/Kolkata',
};
Map<String, Object?> _reservation(
  int n, {
  bool active = true,
  bool canCancel = true,
}) => {
  ..._slot(n),
  'id': _reservationId(n),
  'active': active,
  'canCancel': canCancel,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  childrenPath => (200, [child(1), child(2)]),
  _cap => (200, {'enabled': true}),
  _ when r.path == _slots(1) => (200, [_slot(1)]),
  _ when r.path == _reservations(1) => (200, [_reservation(1)]),
  _ when r.path == _book(1, 1) && r.method == 'POST' => (201, _reservation(1)),
  _ when r.path == _cancel(1, 1) && r.method == 'PUT' => (
    200,
    _reservation(1, active: false, canCancel: false),
  ),
  _ => (404, null),
};

Matcher issue(ConferenceActionIssue value) => throwsA(
  isA<ConferenceActionFailure>().having((row) => row.issue, 'issue', value),
);


final _movePath='${_reservations(1)}/${_reservationId(1)}/reschedule/${_slotId(2)}';
Map<String,Object?> _moveTarget()=>{..._slot(2),'startsAt':'2028-02-29T04:00:00Z',
  'endsAt':'2028-02-29T04:20:00Z','localStart':'09:30','localEnd':'09:50'};
class _MoveAdapter extends DirectoryAdapter {
  _MoveAdapter():super(_standard);
  bool moved=false,lost=false,revoked=false,revokeAfterSend=false,foreignReceipt=false,cancelled=false;
  int posts=0;
  String fingerprint='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  Map<String,Object?> receipt({bool foreign=false})=>{
    'originalBookingId':_reservationId(1),'destinationBookingId':_reservationId(2),
    'source':_slot(1),'target':foreign?_slot(3):_moveTarget(),'destinationCancelled':cancelled,
  };
  @override
  Future<ResponseBody> fetch(RequestOptions options,Stream<Uint8List>? data,Future<void>? cancel)async{
    requests.add(options);
    final path=options.path;
    (int,Object?) result;
    if(path==_movePath&&options.method=='POST'){
      posts++;moved=true;
      if(revokeAfterSend)revoked=true;
      if(lost)throw DioException(requestOptions:options,type:DioExceptionType.connectionError);
      result=(201,receipt(foreign:foreignReceipt));
    }else if(path==_movePath){
      result=(200,{'originalBookingId':_reservationId(1),'source':_slot(1),'target':_moveTarget(),
        'fingerprint':fingerprint,'recordedReceipt':moved?receipt():null});
    }else if(path==childrenPath&&revoked){
      result=(200,[child(2)]);
    }else if(path==_slots(1)){
      result=(200,[_moveTarget()]);
    }else{
      result=_standard(options);
    }
    return ResponseBody.fromString(jsonEncode(result.$2),result.$1,headers:{
      'content-type':['application/json'],'cache-control':['no-store'],
    });
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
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

  Future<(GuardianConferenceAccess, ConferenceChild)> authorized(
    DirectoryAdapter adapter,
  ) async {
    dio.httpClientAdapter = adapter;
    await signIn();
    final access = await directory.conferenceAccess(school);
    final child = (await directory.conferenceChildren(
      school,
      access,
    )).children.first;
    return (access, child);
  }

  Future<void> tapList(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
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
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tapList(tester, 'Class conferences');
  }

  Future<void> choose(WidgetTester tester, String lane) async {
    await tapList(tester, 'Linked child 1');
    await tapList(tester, lane);
  }


  Future<(GuardianConferenceAccess,ConferenceChild,ConferenceChoice,ConferenceChoice)> exactMove(_MoveAdapter adapter)async{
    final(access,chosen)=await authorized(adapter);
    final source=(await directory.guardianConferencePage(school,access,chosen,ConferenceLane.reservations)).choices.single;
    final target=(await directory.guardianConferencePage(school,access,chosen,ConferenceLane.slots)).choices.single;
    return(access,chosen,source,target);
  }

  testWidgets('exact replacement selected, reviewed and confirmed once with historical marker', (tester)async{
    final adapter=_MoveAdapter();
    await open(tester,adapter);
    await choose(tester,'My reservations');
    await tapList(tester,'Review reschedule');
    await tapList(tester,'Review this replacement slot');
    expect(adapter.posts,0);
    await tapList(tester,'Confirm this exact conference reschedule');
    expect(adapter.posts,1);
    expect(find.textContaining('matching historical marker observed'),findsOneWidget);
    expect(find.textContaining('not proof of a current or upcoming appointment'),findsOneWidget);
    final sent=adapter.requests.singleWhere((r)=>r.path==_movePath&&r.method=='POST');
    final body=sent.data is String?jsonDecode(sent.data as String):sent.data;
    expect(body,{'expectedFingerprint':adapter.fingerprint});
    expect(sent.followRedirects,isFalse);
    expect(adapter.requests.where((r)=>r.path==_movePath&&r.method=='GET'),hasLength(3));
  });

  test('lost move fences both linked existing actions until exact GET-only historical recovery',()async{
    final adapter=_MoveAdapter();
    final(access,chosen,source,target)=await exactMove(adapter);
    final review=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
    adapter.lost=true;
    final result=await directory.applyReviewedGuardianConferenceMove(school,review,cancel:CancelToken());
    expect(result.outcome,ReviewedConferenceMoveOutcome.uncertain);
    expect(adapter.posts,1);
    expect(directory.guardianConferenceMoveBlocksAction(school,chosen,source),isTrue);
    expect(directory.guardianConferenceMoveBlocksAction(school,chosen,target),isTrue);
    for(final selection in [source,target]){
      await expectLater(directory.applyGuardianConferenceAction(school,access,chosen,selection,cancel:CancelToken()),
          issue(ConferenceActionIssue.notSent));
    }
    expect(adapter.requests.where((r)=>r.method!='GET'),hasLength(1));
    final recovered=await directory.checkReviewedGuardianConferenceMove(school,review,cancel:CancelToken());
    expect(recovered.outcome,ReviewedConferenceMoveOutcome.observed);
    expect(directory.guardianConferenceMoveBlocksAction(school,chosen,source),isFalse);
    expect(directory.guardianConferenceMoveBlocksAction(school,chosen,target),isFalse);
    expect((await directory.applyReviewedGuardianConferenceMove(school,review,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.notSent);
    expect(adapter.posts,1);
  });

  test('stale proof or linked child revoke stops replacement dispatch',()async{
    final adapter=_MoveAdapter();
    final(access,chosen,source,target)=await exactMove(adapter);
    final review=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
    adapter.fingerprint='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    expect((await directory.applyReviewedGuardianConferenceMove(school,review,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.notSent);
    final fresh=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
    adapter.revoked=true;
    expect((await directory.applyReviewedGuardianConferenceMove(school,fresh,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.notSent);
    expect(adapter.posts,0);
  });

  for(final revoke in [true,false]){
    test('foreign marker or late link loss withholds successful move and resend: $revoke',()async{
      final adapter=_MoveAdapter();
      final(access,chosen,source,target)=await exactMove(adapter);
      final review=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
      adapter.revokeAfterSend=revoke;adapter.foreignReceipt=!revoke;
      expect((await directory.applyReviewedGuardianConferenceMove(school,review,cancel:CancelToken())).outcome,
          ReviewedConferenceMoveOutcome.uncertain);
      expect(directory.guardianConferenceMoveBlocksAction(school,chosen,source),isTrue);
      expect(adapter.posts,1);
      if(revoke){
        expect((await directory.checkReviewedGuardianConferenceMove(school,review,cancel:CancelToken())).outcome,
            ReviewedConferenceMoveOutcome.uncertain);
      }
      expect(adapter.posts,1);
    });
  }

  test('historical cancelled destination marker never offers another reschedule write',()async{
    final adapter=_MoveAdapter()..moved=true;
    adapter.cancelled=true;
    final(access,chosen,source,target)=await exactMove(adapter);
    final review=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
    expect(review.recorded,isTrue);
    expect(review.destinationCancelled,isTrue);
    expect(review.canConfirm,isFalse);
    expect((await directory.applyReviewedGuardianConferenceMove(school,review,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.notSent);
    expect(adapter.posts,0);
  });


  test('stale held move cannot send after a different reviewed move verified in same account scope',()async{
    final adapter=_MoveAdapter();
    final(access,chosen,source,target)=await exactMove(adapter);
    final first=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
    final held=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
    expect((await directory.applyReviewedGuardianConferenceMove(school,first,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.recorded);
    adapter.moved=false; // synthetic stale old marker response
    expect((await directory.applyReviewedGuardianConferenceMove(school,held,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.notSent);
    expect(adapter.posts,1);
  });

  test('foreground relock retains opaque same-account unresolved source and target fence',()async{
    final adapter=_MoveAdapter();
    final(access,chosen,source,target)=await exactMove(adapter);
    final review=await directory.prepareGuardianConferenceMove(school,access,chosen,source,target,cancel:CancelToken());
    adapter.lost=true;
    expect((await directory.applyReviewedGuardianConferenceMove(school,review,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.uncertain);
    final epoch=session.suspendProtectedReads();
    review.forget();
    await session.resumeProtectedReads(epoch,revalidate:false);
    final newAccess=await directory.conferenceAccess(school);
    final newChild=(await directory.conferenceChildren(school,newAccess)).children.first;
    final newSource=(await directory.guardianConferencePage(school,newAccess,newChild,ConferenceLane.reservations)).choices.single;
    final newTarget=(await directory.guardianConferencePage(school,newAccess,newChild,ConferenceLane.slots)).choices.single;
    expect(directory.guardianConferenceMoveBlocksAction(school,newChild,newSource),isTrue);
    expect(directory.guardianConferenceMoveBlocksAction(school,newChild,newTarget),isTrue);
    expect((await directory.checkReviewedGuardianConferenceMove(school,review,cancel:CancelToken())).outcome,
        ReviewedConferenceMoveOutcome.uncertain);
    expect(adapter.posts,1);
  });

  test(
    'school date, local clock and opaque exact slot cursor come from server',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _slots(1)
            ? (
                200,
                r.queryParameters['after'] == null
                    ? List.generate(50, (i) => _slot(i + 1))
                    : [_slot(51)],
              )
            : _standard(r),
      );
      final (access, child) = await authorized(adapter);
      final first = await directory.guardianConferencePage(
        school,
        access,
        child,
        ConferenceLane.slots,
      );
      final next = await directory.guardianConferencePage(
        school,
        access,
        child,
        ConferenceLane.slots,
        after: first.next,
      );
      final schedule = next.choices.single.schedule;
      expect(schedule.serviceOn, DateTime.utc(2028, 2, 29));
      expect(schedule.localStart, '09:00');
      expect(schedule.localEnd, '09:20');
      expect(schedule.timezone, 'Asia/Kolkata');
      expect(next.verifiedChildName, 'Linked child 1');
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _cap,
        childrenPath,
        _cap,
        childrenPath,
        _slots(1),
        _cap,
        childrenPath,
        _slots(1),
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _slotId(50),
      });
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
    },
  );

  test(
    'guardian leaf is exact even from later page; revoke skips sensitive listing',
    () async {
      var lost = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            fullPage(),
          ),
          childrenPath => (200, lost ? [child(52)] : [child(51)]),
          _ when r.path == _slots(51) => (200, [_slot(1)]),
          _ => _standard(r),
        },
      );
      final (access, _) = await authorized(adapter);
      final first = await directory.conferenceChildren(school, access);
      final second = await directory.conferenceChildren(
        school,
        access,
        after: first.next,
      );
      final selected = second.children.single;
      final page = await directory.guardianConferencePage(
        school,
        access,
        selected,
        ConferenceLane.slots,
      );
      expect(page.verifiedChildName, 'Linked child 51');
      expect(
        adapter.requests[adapter.requests.length - 2].queryParameters['after'],
        child(50)['studentId'],
      );
      lost = true;
      await expectLater(
        directory.applyGuardianConferenceAction(
          school,
          access,
          selected,
          page.choices.single,
          cancel: CancelToken(),
        ),
        issue(ConferenceActionIssue.denied),
      );
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(adapter.requests.where((r) => r.path == _slots(51)), hasLength(1));
    },
  );

  test(
    'cursor, selection, action and school cannot cross learner, lane, directory or epoch',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _slots(1)
            ? (200, List.generate(50, (i) => _slot(i + 1)))
            : _standard(r),
      );
      final (access, _) = await authorized(adapter);
      final children = (await directory.conferenceChildren(
        school,
        access,
      )).children;
      final first = await directory.guardianConferencePage(
        school,
        access,
        children.first,
        ConferenceLane.slots,
      );
      final count = adapter.requests.length;
      final deny = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.guardianConferencePage(
          school,
          access,
          children.last,
          ConferenceLane.slots,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        directory.guardianConferencePage(
          school,
          access,
          children.first,
          ConferenceLane.reservations,
          after: first.next,
        ),
        deny,
      );
      await expectLater(
        directory.guardianConferencePage(
          SchoolMembership.fromJson(otherMember),
          access,
          children.first,
          ConferenceLane.slots,
        ),
        deny,
      );
      await expectLater(
        SchoolDirectory(dio, session).guardianConferencePage(
          school,
          access,
          children.first,
          ConferenceLane.slots,
        ),
        deny,
      );
      await expectLater(
        directory.applyGuardianConferenceAction(
          school,
          access,
          children.last,
          first.choices.first,
          cancel: CancelToken(),
        ),
        issue(ConferenceActionIssue.denied),
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.applyGuardianConferenceAction(
          school,
          access,
          children.first,
          first.choices.first,
          cancel: CancelToken(),
        ),
        issue(ConferenceActionIssue.denied),
      );
      expect(adapter.requests.length, count);
    },
  );

  test(
    'exact reproof before one no-body POST and PUT, including repeat-book 200',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _book(1, 1) ? (200, _reservation(1)) : _standard(r),
      );
      final (access, child) = await authorized(adapter);
      final slots = await directory.guardianConferencePage(
        school,
        access,
        child,
        ConferenceLane.slots,
      );
      final reservations = await directory.guardianConferencePage(
        school,
        access,
        child,
        ConferenceLane.reservations,
      );
      expect(reservations.choices.single.canCancel, isTrue);
      await directory.applyGuardianConferenceAction(
        school,
        access,
        child,
        slots.choices.single,
        cancel: CancelToken(),
      );
      expect(
        adapter.requests.skip(adapter.requests.length - 4).map((r) => r.path),
        [_cap, childrenPath, _slots(1), _book(1, 1)],
      );
      await directory.applyGuardianConferenceAction(
        school,
        access,
        child,
        reservations.choices.single,
        cancel: CancelToken(),
      );
      expect(
        adapter.requests.skip(adapter.requests.length - 4).map((r) => r.path),
        [_cap, childrenPath, _reservations(1), _cancel(1, 1)],
      );
      final writes = adapter.requests.where((r) => r.method != 'GET').toList();
      expect(writes.map((r) => r.method), ['POST', 'PUT']);
      expect(writes.every((r) => r.data == null && !r.followRedirects), isTrue);
    },
  );

  test('stale slot or now-ongoing reservation causes no mutation', () async {
    var mode = 0;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        _ when r.path == _slots(1) && mode == 1 => (200, []),
        _ when r.path == _slots(1) && mode == 2 => (
          200,
          [
            {..._slot(1), 'localStart': '09:01'},
          ],
        ),
        _ when r.path == _reservations(1) && mode == 3 => (
          200,
          [_reservation(1, canCancel: false)],
        ),
        _ => _standard(r),
      },
    );
    final (access, child) = await authorized(adapter);
    final slots = await directory.guardianConferencePage(
      school,
      access,
      child,
      ConferenceLane.slots,
    );
    final reservations = await directory.guardianConferencePage(
      school,
      access,
      child,
      ConferenceLane.reservations,
    );
    for (final state in [1, 2, 3]) {
      mode = state;
      final reviewed = state == 3
          ? reservations.choices.single
          : slots.choices.single;
      await expectLater(
        directory.applyGuardianConferenceAction(
          school,
          access,
          child,
          reviewed,
          cancel: CancelToken(),
        ),
        issue(ConferenceActionIssue.stale),
      );
    }
    expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
  });

  test(
    'conflict, unavailable module or uncertain response never replays action',
    () async {
      var code = 409;
      var module = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when !module => (403, null),
          _ when r.path == _book(1, 1) => (
            code,
            {..._reservation(1), 'canCancel': 'unknown'},
          ),
          _ => _standard(r),
        },
      );
      final (access, child) = await authorized(adapter);
      final reviewed = (await directory.guardianConferencePage(
        school,
        access,
        child,
        ConferenceLane.slots,
      )).choices.single;
      Future<void> action() => directory.applyGuardianConferenceAction(
        school,
        access,
        child,
        reviewed,
        cancel: CancelToken(),
      );
      module = false;
      await expectLater(action(), issue(ConferenceActionIssue.denied));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      module = true;
      for (final (status, expected) in [
        (409, ConferenceActionIssue.stale),
        (401, ConferenceActionIssue.signedOut),
        (403, ConferenceActionIssue.denied),
        (404, ConferenceActionIssue.stale),
        (503, ConferenceActionIssue.unconfirmed),
        (201, ConferenceActionIssue.unconfirmed),
      ]) {
        code = status;
        final before = adapter.requests.where((r) => r.method != 'GET').length;
        await expectLater(action(), issue(expected));
        expect(
          adapter.requests.where((r) => r.method != 'GET').length,
          before + 1,
        );
      }
    },
  );

  test(
    'invalid dates/clocks/durations, duplicate ids and booking privacy contract fail closed',
    () async {
      final (access, child) = await authorized(DirectoryAdapter(_standard));
      for (final payload in [
        [_slot(1), _slot(1)],
        [_slot(2), _slot(1)],
        [
          {..._slot(1), 'serviceOn': '2027-02-29'},
        ],
        [
          {..._slot(1), 'localEnd': '24:00'},
        ],
        [
          {..._slot(1), 'endsAt': '2028-02-29T05:50:00Z'},
        ],
        [
          {..._slot(1), 'timezone': 'UTC +05:30'},
        ],
        [
          {..._slot(1), 'facilitatorLabel': 'Bad\u0000name'},
        ],
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _slots(1) ? (200, payload) : _standard(r),
        );
        await expectLater(
          directory.guardianConferencePage(
            school,
            access,
            child,
            ConferenceLane.slots,
          ),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _reservations(1)
            ? (200, [_reservation(1)..remove('canCancel')])
            : _standard(r),
      );
      await expectLater(
        directory.guardianConferencePage(
          school,
          access,
          child,
          ConferenceLane.reservations,
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
    },
  );

  test(
    'same-hour overlap shows both offsets; impossible labels fail closed',
    () async {
      var slot = {
        ..._slot(1),
        'startsAt': '2028-11-05T05:45:00Z',
        'endsAt': '2028-11-05T06:15:00Z',
        'serviceOn': '2028-11-05',
        'localStart': '01:45',
        'localEnd': '01:15',
        'timezone': 'America/New_York',
      };
      final adapter = DirectoryAdapter(
        (r) => r.path == _slots(1) ? (200, [slot]) : _standard(r),
      );
      final (access, child) = await authorized(adapter);
      final page = await directory.guardianConferencePage(
        school,
        access,
        child,
        ConferenceLane.slots,
      );
      expect(
        page.choices.single.schedule.utcOffsetLabel,
        'School time offsets: UTC-04:00 at start, UTC-05:00 at end',
      );
      slot = {...slot, 'serviceOn': '2028-11-09'};
      await expectLater(
        directory.guardianConferencePage(
          school,
          access,
          child,
          ConferenceLane.slots,
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
    },
  );

  testWidgets('default-off exposes no child chooser or listing', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _cap ? (200, {'enabled': false}) : _standard(r),
    );
    await open(tester, adapter);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Choose a linked child'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
  });

  testWidgets(
    'booking and cancellation each require explicit review and confirmation',
    (tester) async {
      var hasBooking = false;
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'POST') hasBooking = true;
        if (r.method == 'PUT') hasBooking = false;
        if (r.path == _reservations(1) && !hasBooking) return (200, []);
        return _standard(r);
      });
      await open(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _slots(1)), isEmpty);
      await choose(tester, 'Available conference slots');
      expect(find.text('09:00 to 09:20 · Asia/Kolkata'), findsOneWidget);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      await tapList(tester, 'Review reservation');
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tapList(tester, 'Review reservation');
      await tapList(tester, 'Confirm reservation');
      expect(
        find.text('The school confirmed your reservation.'),
        findsOneWidget,
      );
      await tapList(tester, 'Review cancellation');
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
      await tapList(tester, 'Confirm cancellation');
      expect(
        find.text('The school confirmed your cancellation.'),
        findsOneWidget,
      );
      expect(find.text('No current reservations are listed.'), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_book(1, 1), _cancel(1, 1)],
      );
    },
  );

  testWidgets(
    'ongoing reservation has no cancellation or other guardian payload',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _reservations(1)
            ? (
                200,
                [
                  {
                    ..._reservation(1, canCancel: false),
                    'studentId': 'Private ID',
                    'attendee': 'Unrelated guardian',
                  },
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter);
      await choose(tester, 'My reservations');
      expect(find.text('Synthetic meeting 1'), findsOneWidget);
      expect(find.text('Review cancellation'), findsNothing);
      expect(find.text('Private ID'), findsNothing);
      expect(find.text('Unrelated guardian'), findsNothing);
      expect(find.text('Add to calendar'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  test(
    'one exact reservation read uses only the linked scope and bounded cursor',
    () async {
      var afterRead = false;
      var revokeAfter = false;
      var reply = <Map<String, Object?>>[_reservation(1, canCancel: false)];
      var replyCode = 200;
      final adapter = DirectoryAdapter((r) {
        if (r.path == childrenPath && revokeAfter && afterRead) {
          return (200, [child(2)]);
        }
        if (r.path == _reservations(1) && r.queryParameters['limit'] == 1) {
          afterRead = true;
          return (replyCode, reply);
        }
        return _standard(r);
      });
      dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
        if (response.requestOptions.path == _cap ||
            response.requestOptions.queryParameters['limit'] == 1) {
          response.headers.set('Cache-Control', 'no-store');
        }
        handler.next(response);
      }));
      final (access, selectedChild) = await authorized(adapter);
      final selected = (await directory.guardianConferencePage(
        school, access, selectedChild, ConferenceLane.reservations,
      )).choices.single;
      final slot = (await directory.guardianConferencePage(
        school, access, selectedChild, ConferenceLane.slots,
      )).choices.single;
      Future<GuardianConferenceReservationStatus> check(
        [ConferenceChoice? target]
      ) => directory.checkGuardianConferenceReservation(
        school, access, selectedChild, target ?? selected, cancel: CancelToken(),
      );

      adapter.requests.clear();
      await expectLater(check(slot), failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests, isEmpty);
      final current = await check();
      expect(current.schedule?.label, 'Synthetic meeting 1');
      expect(current.canCancel, isFalse);
      expect(adapter.requests.map((r) => r.path),
          [_cap, childrenPath, _reservations(1), _cap, childrenPath]);
      final exactGet = adapter.requests[2];
      expect(exactGet.queryParameters, {'limit': 1, 'after': _reservationId(0)});
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);

      reply = [_reservation(2)];
      expect((await check()).schedule, isNull);
      reply = [];
      expect((await check()).schedule, isNull);
      reply = [_reservation(1), _reservation(2)];
      await expectLater(check(), failure(DirectoryFailureKind.invalidResponse));
      reply = [_reservation(1)];
      replyCode = 206;
      await expectLater(check(), failure(DirectoryFailureKind.invalidResponse));
      replyCode = 200;
      afterRead = false;
      revokeAfter = true;
      await expectLater(check(), failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(adapter.requests.where((r) => r.path == _reservations(2)), isEmpty);
    },
  );

  testWidgets(
    'ongoing reservation can be checked without showing an old result',
    (tester) async {
      var missing = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reservations(1)) {
          if (r.queryParameters['limit'] == 1 && missing) return (200, []);
          return (200, [_reservation(1, canCancel: false)]);
        }
        return _standard(r);
      });
      dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
        if (response.requestOptions.path == _cap ||
            response.requestOptions.queryParameters['limit'] == 1) {
          response.headers.set('Cache-Control', 'no-store');
        }
        handler.next(response);
      }));
      await open(tester, adapter);
      await choose(tester, 'My reservations');
      await tapList(tester, 'Check reservation');
      expect(find.text('Current reservation status'), findsOneWidget);
      expect(find.text('Synthetic meeting 1'), findsOneWidget);
      expect(find.text('Review cancellation'), findsNothing);
      missing = true;
      await tapList(tester, 'Check this reservation again');
      expect(find.text('This exact reservation could not be verified as current.'),
          findsOneWidget);
      expect(find.text('Synthetic meeting 1'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      final points = adapter.requests.where((r) => r.queryParameters['limit'] == 1);
      expect(points.map((r) => r.path), [_reservations(1), _reservations(1)]);
      expect(points.every((r) => r.queryParameters['after'] == _reservationId(0)), isTrue);
    },
  );

  testWidgets(
    'unconfirmed action asks for own read-only reconciliation without retrying',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST' ? (503, null) : _standard(r),
      );
      await open(tester, adapter);
      await choose(tester, 'Available conference slots');
      await tapList(tester, 'Review reservation');
      await tapList(tester, 'Confirm reservation');
      expect(
        find.text('The conference change could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('The school confirmed your reservation.'), findsNothing);
      await tester.tap(find.text('Check my reservations'));
      await tester.pumpAndSettle();
      expect(find.text('My reservations'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
    },
  );

  testWidgets(
    'unconfirmed reservation recovery refuses a removed child and never switches to a sibling',
    (tester) async {
      var firstChildRevoked = false;
      final adapter = DirectoryAdapter((request) {
        if (request.path == _book(1, 1) && request.method == 'POST') {
          return (503, null);
        }
        if (request.path == childrenPath && firstChildRevoked) {
          return (200, [child(2)]);
        }
        if (request.path == _reservations(2)) {
          return (200, [_reservation(2)]);
        }
        return _standard(request);
      });
      await open(tester, adapter);
      await choose(tester, 'Available conference slots');
      await tapList(tester, 'Review reservation');
      await tapList(tester, 'Confirm reservation');
      expect(
        find.text('The conference change could not be confirmed'),
        findsOneWidget,
      );
      expect(adapter.requests.last.path, _book(1, 1));

      firstChildRevoked = true;
      final recoveryStart = adapter.requests.length;
      await tester.tap(find.text('Check my reservations'));
      await tester.pumpAndSettle();

      final denied = adapter.requests.skip(recoveryStart).toList();
      expect(denied.map((request) => request.path), [_cap, childrenPath]);
      expect(denied.map((request) => request.method), ['GET', 'GET']);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('No current reservations are listed.'), findsNothing);
      expect(find.text('The school confirmed your reservation.'), findsNothing);
      expect(find.text('Synthetic meeting 1'), findsNothing);
      expect(find.text('Synthetic meeting 2'), findsNothing);

      Future<void> back() async {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }

      await back();
      await back();
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Linked child 1'), findsNothing);
      expect(
        adapter.requests.where((request) => request.path == _reservations(2)),
        isEmpty,
      );
      await tapList(tester, 'Linked child 2');
      await tapList(tester, 'My reservations');

      expect(find.text('Synthetic meeting 2'), findsOneWidget);
      expect(find.text('Synthetic meeting 1'), findsNothing);
      expect(find.text('The school confirmed your reservation.'), findsNothing);
      final historyReads = adapter.requests
          .where(
            (request) =>
                request.path == _reservations(1) ||
                request.path == _reservations(2),
          )
          .toList();
      expect(historyReads.map((request) => request.path), [_reservations(2)]);
      expect(historyReads.single.method, 'GET');
      expect(
        historyReads.single.headers['Authorization'],
        'Bearer access-initial',
      );
      expect(
        adapter.requests
            .where((request) => request.method != 'GET')
            .map((request) => (request.method, request.path)),
        [('POST', _book(1, 1))],
      );
    },
  );

  testWidgets(
    'workspace lock cancels a pending action and ignores late confirmation and no replay',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST' ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await choose(tester, 'Available conference slots');
      await tapList(tester, 'Review reservation');
      await tapList(tester, 'Confirm reservation', settle: false);
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      final old = adapter.requests.last;
      expect(old.path, _book(1, 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((201, _reservation(1)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('The school confirmed your reservation.'), findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
    },
  );
}
