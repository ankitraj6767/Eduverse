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
    show AppLifecycleState, Offset, Scrollable, TextField;

import 'my_children_test.dart' show membershipPath, otherMember;
import 'workspace_directory_test.dart' show allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/helpdesk';
const _queue = '$_root/queue';
const _ticket = '1a0a1000-1200-4000-8000-000000000001';
const _otherTicket = '1a0a1000-1200-4000-8000-000000000002';
const _category = '1a0a1000-1200-4000-8000-000000000004';
const _request = '$_queue/$_ticket';
const _recovery = '$_request/recovery';
const _release = '$_request/own-claim-release';
const _recover = 'helpdesk.queue.recover';
const _notes = '$_request/messages';
const _title = 'Synthetic printer request';
const _neverDraw = 'Private fixture body: must not be displayed';
const _read = 'helpdesk.queue.read';
const _manage = 'helpdesk.queue.manage';

final _schoolWire = {
  ...allowedSchool,
  'permissions': [_read, _manage],
};
final _otherWire = {
  ...otherMember,
  'permissions': [_read, _manage],
};

class _HelpdeskWire implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  List<RequestOptions> get writes =>
      requests.where((request) => request.method == 'PUT').toList();
  bool reader = true, manager = true, enabled = true;
  bool recoverer = false, recoveryEligible = true, recoveryMissing = false;
  bool loseRecoveryReply = false, wrongRecoveryReceipt = false;
  bool disagreeRecoveryReadback = false, revokeOnRecovery = false;
  bool disagreeRecoveryOnWrite = false;
  bool uncertainRecoveryWithoutChange = false;
  int recoveryRevision = 3;
  bool claimed = false, loseReply = false, partial = false;
  bool loseReleaseReply=false,wrongReleaseReceipt=false,revokeAfterRelease=false;
  int? releasedRevision;
  List<RequestOptions> get releaseWrites=>requests.where((r)=>r.path==_release&&r.method=='POST').toList();
  bool duplicate = false, noCacheProof = false, foreign = false;
  bool wrongReceipt = false, disagreeAtReadback = false, capRange = false;
  int revision = 3;
  bool pagedNotes = false, repeatNote = false, notesRange = false;
  bool notesCombinedMedia = false, reassignAfterNotes = false;
  bool reviseAfterNotes = false;
  Completer<void>? delayedNotes;
  RequestOptions? noteRequest;

  Map<String, Object?> _note(int n) => {
    'id': '33e3ae16-ee9e-4095-812d-${n.toString().padLeft(12, '0')}',
    'sequence': n,
    'authorKind': n.isOdd ? 'MEMBER' : 'SUPPORT',
    'body': 'Synthetic follow-up $n',
    'createdAt': '2026-01-01T06:30:00+05:30',
  };
  String? resolvedNote;
  bool loseResolutionReply = false, rangeResolutionReply = false;
  bool wrongResolutionReadback = false, revokeOnResolutionReadback = false;
  List<RequestOptions> get resolutions => writes
      .where((request) => request.path == '$_request/resolution')
      .toList();

  Map<String, Object?> _row(String id, {required bool assigned}) => {
    'id': id,
    'categoryId': _category,
    'categoryLabel': 'Facilities',
    'title': _title,
    'body': _neverDraw,
    'state': assigned ? 'IN_PROGRESS' : 'OPEN',
    'resolution': null,
    'createdAt': '2026-01-01T00:00:00Z',
    'closedAt': null,
    'revision': assigned ? revision + 1 : revision,
    'assignedToMe': assigned,
  };

  ResponseBody _respond(
    Object? payload, {
    int status = 200,
    bool ranged = false,
    bool noStore = true,
    bool duplicate = false,
  }) {
    final encoded = jsonEncode(payload);
    final raw = duplicate
        ? encoded.replaceFirst(
            '"revision":$revision',
            '"revision":9,"revision":$revision',
          )
        : encoded;
    return ResponseBody.fromString(
      raw,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (noStore) 'cache-control': ['no-store'],
        if (ranged) 'content-range': ['bytes 0-99/200'],
      },
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    if (path == membershipPath) {
      return _respond([
        {
          ..._schoolWire,
          'permissions': [
            if (reader) _read,
            if (manager) _manage,
            if (recoverer) _recover,
          ],
        },
        _otherWire,
      ]);
    }
    if (path == '$_root/capabilities') {
      return _respond(
        {'canRead': reader, 'canManage': manager, 'canConfigure': false},
        status: enabled ? 200 : 404,
        ranged: capRange,
      );
    }
    if (path == _queue && request.method == 'GET') {
      return _respond(
        claimed ? [] : [_row(_ticket, assigned: false)],
        status: partial ? 206 : 200,
        noStore: !noCacheProof,
        duplicate: duplicate,
      );
    }

    if(path==_release){
      if(!manager)return _respond(null,status:403);
      if(request.method=='GET'){
        if(!claimed||disagreeAtReadback||resolvedNote!=null)return _respond(null,status:404);
        return _respond({'ticketId':_ticket,'reviewedRevision':revision+1});
      }
      if(request.method=='POST'){
        final body=request.data as Map<String,Object?>;
        if(!claimed||resolvedNote!=null||body['expectedRevision']!=revision+1)return _respond(null,status:409);
        expect(body.keys.toSet(),{'expectedRevision'});
        releasedRevision=revision+1;
        claimed=false;revision=releasedRevision!+1;
        if(revokeAfterRelease)manager=false;
        if(loseReleaseReply){
          throw DioException.connectionError(requestOptions:request,reason:'Synthetic interrupted own release');
        }
        return _respond({'ticketId':wrongReleaseReceipt?_otherTicket:_ticket,
          'reviewedRevision':releasedRevision,'recordedOpenRevision':releasedRevision!+1},status:201);
      }
    }
    if(path=='$_release/receipt/$releasedRevision'&&request.method=='GET'){
      if(!manager||releasedRevision==null)return _respond(null,status:404);
      return _respond({'ticketId':_ticket,'reviewedRevision':releasedRevision,
        'recordedOpenRevision':releasedRevision!+1});
    }
    if(path.endsWith('/own-claim-release'))return _respond(null,status:404);
    if (path == _recovery) {
      if (!recoverer) return _respond(null, status: 403);
      if (recoveryMissing) return _respond(null, status: 404);
      if (request.method == 'GET') {
        return _respond({
          'revision': recoveryRevision + (disagreeRecoveryReadback ? 1 : 0),
          'canReturnToQueue': recoveryEligible,
        });
      }
      if (request.method == 'PUT') {
        expect(request.data, {'expectedRevision': recoveryRevision});
        if (uncertainRecoveryWithoutChange) return _respond(null, status: 503);
        recoveryEligible = false;
        recoveryRevision++;
        disagreeRecoveryReadback = disagreeRecoveryOnWrite;
        if (revokeOnRecovery) recoverer = false;
        if (loseRecoveryReply) {
          return _respond(null, status: 503);
        }
        return _respond({
          'id': wrongRecoveryReceipt ? _otherTicket : _ticket,
          'state': 'OPEN',
          'revision': recoveryRevision,
        });
      }
      return _respond(null, status: 405);
    }
    if (path == _notes && request.method == 'GET') {
      expect(claimed, isTrue);
      expect(request.data, isNull);
      expect(request.queryParameters['limit'], 21);
      final after = request.queryParameters['after'];
      expect(after, anyOf(0, 20));
      final notes = [
        if (!pagedNotes)
          _note(1)
        else if (after == 0)
          for (var i = 1; i <= 21; i++) _note(i)
        else ...[_note(repeatNote ? 20 : 21), _note(22)],
      ];
      noteRequest = request;
      if (delayedNotes case final response?) await response.future;
      if (reassignAfterNotes) disagreeAtReadback = true;
      if (reviseAfterNotes) revision++;
      if (notesCombinedMedia) {
        return ResponseBody.fromString(
          jsonEncode(notes),
          200,
          headers: {
            'content-type': ['application/json; charset=utf-8, text/plain'],
            'cache-control': ['no-store'],
          },
        );
      }
      return _respond(notes, ranged: notesRange);
    }
    if (path == _request && request.method == 'GET') {
      final row = _row(foreign ? _otherTicket : _ticket, assigned: claimed);
      if (claimed && disagreeAtReadback) row['assignedToMe'] = false;
      if (resolvedNote case final note?) {
        row.addAll({
          'state': 'RESOLVED',
          'resolution': wrongResolutionReadback ? 'A different note' : note,
          'closedAt': '2026-01-01T00:05:00Z',
          'revision': revision + 2,
        });
        if (revokeOnResolutionReadback) manager = false;
      }
      return _respond(
        row,
        ranged: partial,
        noStore: !noCacheProof,
        duplicate: duplicate,
      );
    }
    if (path == '$_request/resolution' && request.method == 'PUT') {
      final body = request.data as Map<String, Object?>;
      if (!claimed ||
          resolvedNote != null ||
          body['expectedRevision'] != revision + 1) {
        return _respond({}, status: 409);
      }
      if (!manager || disagreeAtReadback) return _respond({}, status: 403);
      resolvedNote = body['resolution'] as String;
      if (loseResolutionReply) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Synthetic interrupted resolution response',
        );
      }
      return _respond({
        'id': wrongReceipt ? _otherTicket : _ticket,
        'revision': revision + 2,
        'state': 'RESOLVED',
        'assignedToMe': true,
      }, ranged: rangeResolutionReply);
    }
    if (path == '$_request/claim' && request.method == 'PUT') {
      claimed = true;
      if (loseReply) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Synthetic response interruption',
        );
      }
      return _respond({
        'id': wrongReceipt ? _otherTicket : _ticket,
        'revision': revision + 1,
        'state': 'IN_PROGRESS',
        'assignedToMe': true,
      });
    }
    throw StateError('Unexpected synthetic request: ${request.method} $path');
  }

  @override
  void close({bool force = false}) {}
}

Matcher _claimIssue(StaffHelpdeskClaimIssue issue) => throwsA(
  isA<StaffHelpdeskClaimFailure>().having(
    (error) => error.issue,
    'issue',
    issue,
  ),
);

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _HelpdeskWire adapter;
  final school = SchoolMembership.fromJson(_schoolWire);
  final other = SchoolMembership.fromJson(_otherWire);
  final manageOnly = SchoolMembership.fromJson({
    ..._schoolWire,
    'permissions': [_manage],
  });

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
    adapter = _HelpdeskWire();
    dio.httpClientAdapter = adapter;
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }


  final supervisor = SchoolMembership.fromJson({
    ..._schoolWire,
    'permissions': [_read, _recover],
  });

  test('known recovery is denied without the exact live grant', () async {
    await signIn();
    Future<StaffHelpdeskRecoveryReview?> inspect(SchoolMembership member) =>
        directory.reviewKnownStaffHelpdeskRecovery(
          member,
          _ticket,
          cancel: CancelToken(),
        );
    await expectLater(inspect(school), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests, isEmpty);
    expect(
      await directory.reviewKnownStaffHelpdeskRecovery(
        supervisor,
        'not-a-uuid',
        cancel: CancelToken(),
      ),
      isNull,
    );
    expect(adapter.requests, isEmpty);
    await expectLater(
      inspect(supervisor),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests.map((r) => r.path), [membershipPath]);
  });

  test('one confirmed return requires successor read-back', () async {
    adapter.recoverer = true;
    await signIn();
    final review = await directory.reviewKnownStaffHelpdeskRecovery(
      supervisor,
      _ticket,
      cancel: CancelToken(),
    );
    expect(review?.revision, 3);
    expect(adapter.writes, isEmpty);
    final result = await directory.returnKnownStaffHelpdeskToQueue(
      supervisor,
      review!,
      cancel: CancelToken(),
    );
    expect(result, StaffHelpdeskRecoveryOutcome.confirmed);
    expect(
      adapter.requests.where((r) => r.path == _recovery).map((r) => r.method),
      ['GET', 'GET', 'PUT', 'GET'],
    );
    expect(adapter.writes.single.data, {'expectedRevision': 3});
    expect(adapter.requests.where((r) => r.path == _queue), isEmpty);
  });

  for (final edge in ['missing-reply', 'wrong-ticket', 'newer-state', 'revoked']) {
    test('$edge never confirms or retries a return', () async {
      adapter.recoverer = true;
      await signIn();
      final review = (await directory.reviewKnownStaffHelpdeskRecovery(
        supervisor,
        _ticket,
        cancel: CancelToken(),
      ))!;
      if (edge == 'missing-reply') adapter.loseRecoveryReply = true;
      if (edge == 'wrong-ticket') adapter.wrongRecoveryReceipt = true;
      if (edge == 'newer-state') {
        // The response fixture advances twice after accepting the PUT.
        adapter.disagreeRecoveryOnWrite = true;
      }
      if (edge == 'revoked') adapter.revokeOnRecovery = true;
      for (var attempt = 0; attempt < 2; attempt++) {
        expect(
          await directory.returnKnownStaffHelpdeskToQueue(
            supervisor,
            review,
            cancel: CancelToken(),
          ),
          StaffHelpdeskRecoveryOutcome.unconfirmed,
        );
      }
      expect(adapter.writes, hasLength(1));
    });
  }


  test('uncertain return cannot be sent again after privacy resume', () async {
    adapter.recoverer = true;
    adapter.uncertainRecoveryWithoutChange = true;
    await signIn();
    Future<StaffHelpdeskRecoveryReview?> inspect() =>
        directory.reviewKnownStaffHelpdeskRecovery(
          supervisor,
          _ticket,
          cancel: CancelToken(),
        );
    final original = (await inspect())!;
    expect(
      await directory.returnKnownStaffHelpdeskToQueue(
        supervisor,
        original,
        cancel: CancelToken(),
      ),
      StaffHelpdeskRecoveryOutcome.unconfirmed,
    );
    // The authoritative fixture did not advance, so the fence rather than a
    // server revision change must prevent a same-reference retry on resume.
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(adapter.recoveryRevision, original.revision);
    expect(adapter.recoveryEligible, isTrue);
    expect(await inspect(), isNull);
    expect(
      await directory.returnKnownStaffHelpdeskToQueue(
        supervisor,
        original,
        cancel: CancelToken(),
      ),
      StaffHelpdeskRecoveryOutcome.unconfirmed,
    );
    expect(adapter.writes, hasLength(1));
  });

  testWidgets(
    'known helpdesk claim is not recovered by preview or privacy lock',
    (tester) async {
      adapter.recoverer = true;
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
      final entry = find.text('Staff helpdesk queue').hitTestable();
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.path == _recovery), isEmpty);
      await tester.tap(find.text('Review return of a known claim'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _ticket);
      await tester.tap(find.text('Review reference'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm exact return'), findsOneWidget);
      expect(find.text(_ticket), findsNothing);
      expect(find.text(_neverDraw), findsNothing);
      expect(adapter.writes, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'), findsOneWidget);
      expect(find.text('Confirm exact return'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Confirm exact return'), findsNothing);
      expect(adapter.writes, isEmpty);
    },
  );

  Future<StaffHelpdeskQueueItem> open() async =>
      (await directory.openStaffHelpdeskQueue(
        school,
        cancel: CancelToken(),
      )).items.single;

  Future<StaffHelpdeskClaimReview> review() async => directory
      .reviewStaffHelpdeskClaim(school, await open(), cancel: CancelToken());

  Future<StaffHelpdeskResolutionTarget> claimTarget() async =>
      directory.claimReviewedStaffHelpdeskTicket(
        school,
        await review(),
        cancel: CancelToken(),
      );

  Future<StaffHelpdeskResolutionReview> reviewResolution(
    StaffHelpdeskResolutionTarget target,
    String text,
  ) => directory.reviewOwnStaffHelpdeskResolution(
    school,
    target,
    text,
    cancel: CancelToken(),
  );

  Matcher resolutionIssue(StaffHelpdeskResolutionIssue issue) => throwsA(
    isA<StaffHelpdeskResolutionFailure>().having(
      (error) => error.issue,
      'issue',
      issue,
    ),
  );



  test('known prior own claim reviews exact native revision and releases without ticket detail or new claim',()async{
    adapter.claimed=true; // already owned in an earlier session, not a new claim
    await signIn();
    final review=await directory.reviewKnownOwnStaffHelpdeskRelease(school,_ticket,cancel:CancelToken());
    expect(review?.revision,4);
    expect(adapter.requests.where((r)=>r.path==_request||r.path==_queue),isEmpty);
    expect(adapter.writes,isEmpty);
    expect(adapter.releaseWrites,isEmpty);
    expect(await directory.confirmReviewedStaffOwnRelease(school,review!,cancel:CancelToken()),
      StaffOwnReleaseOutcome.recorded);
    expect(adapter.releaseWrites,hasLength(1));
    expect(adapter.requests.where((r)=>r.path=='$_release/receipt/4'),hasLength(1));
    expect(adapter.requests.where((r)=>r.path==_request||r.path==_queue),isEmpty);
    expect(adapter.writes,isEmpty);
  });

  test('known foreign or other actor, invalid UUID and revoked manager never reveal own revision or dispatch',()async{
    adapter.claimed=true;
    await signIn();
    expect(await directory.reviewKnownOwnStaffHelpdeskRelease(school,'not-a-uuid',cancel:CancelToken()),isNull);
    expect(adapter.requests,isEmpty);
    await expectLater(directory.reviewKnownOwnStaffHelpdeskRelease(school,_otherTicket,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    adapter.disagreeAtReadback=true;
    await expectLater(directory.reviewKnownOwnStaffHelpdeskRelease(school,_ticket,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    final reads=adapter.requests.where((r)=>r.path==_release).length;
    adapter.manager=false;
    await expectLater(directory.reviewKnownOwnStaffHelpdeskRelease(school,_ticket,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((r)=>r.path==_release),hasLength(reads));
    expect(adapter.releaseWrites,isEmpty);
    expect(adapter.writes,isEmpty);
    expect(adapter.requests.where((r)=>r.path==_request||r.path==_queue),isEmpty);
  });

  testWidgets('reopened known own claim clears UUID, explicit confirm then lost response permits only GET recovery',(tester)async{
    adapter.claimed=true;
    adapter.loseReleaseReply=true;
    await signIn();
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label)async{
      final target=find.text(label).hitTestable();
      await tester.scrollUntilVisible(target,120,scrollable:find.byType(Scrollable).first);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap('Oak Grove');
    await tap('Staff helpdesk queue');
    await tap('Review release of a known own claim');
    await tester.enterText(find.byType(TextField),_ticket);
    await tap('Inspect known own claim');
    expect(adapter.releaseWrites,isEmpty);
    expect(find.text(_ticket),findsNothing);
    expect(find.text(_title),findsNothing);
    expect(find.text(_neverDraw),findsNothing);
    expect(find.textContaining('Exact current own claim reviewed'),findsOneWidget);
    await tap('Confirm exact voluntary release');
    expect(adapter.releaseWrites,hasLength(1));
    expect(find.text('Confirm exact voluntary release'),findsNothing);
    await tap('Check recorded own release only');
    expect(adapter.releaseWrites,hasLength(1));
    expect(adapter.requests.where((r)=>r.path=='$_release/receipt/4'),hasLength(1));
    expect(find.textContaining('Matching historical own release evidence observed'),findsOneWidget);
    expect(find.textContaining('not proof that this ticket is currently open'),findsOneWidget);
    expect(adapter.writes,isEmpty);
  });

  testWidgets('own claimed ticket release requires explicit review and exact historical receipt',(tester)async{
    await signIn();
    await tester.pumpWidget(ProviderScope(overrides:[
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label)async{
      final target=find.text(label).hitTestable();
      await tester.scrollUntilVisible(target,120,scrollable:find.byType(Scrollable).first);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap('Oak Grove');
    await tap('Staff helpdesk queue');
    await tap('Review claim');
    await tap('Confirm exact claim');
    await tap('Review voluntary release of my claim');
    expect(adapter.releaseWrites,isEmpty);
    await tap('Confirm exact voluntary release');
    expect(adapter.releaseWrites,hasLength(1));
    expect(adapter.releaseWrites.single.data,{'expectedRevision':4});
    expect(find.text('Exact voluntary claim release recorded and independently verified.'),findsOneWidget);
    expect(find.textContaining('not proof that this ticket is currently open'),findsOneWidget);
    expect(find.text(_neverDraw),findsNothing);
    expect(adapter.requests.where((r)=>r.path=='$_release/receipt/4'),hasLength(1));
    expect(adapter.writes,hasLength(1)); // original claim only; no resolution or reassignment
  });

  test('lost own release fences competing claim and held resolution until exact GET-only evidence',()async{
    await signIn();
    final target=await claimTarget();
    final held=await reviewResolution(target,'Synthetic held resolution');
    final reviewed=await directory.reviewOwnStaffHelpdeskRelease(school,target,cancel:CancelToken());
    adapter.loseReleaseReply=true;
    expect(await directory.confirmReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
      StaffOwnReleaseOutcome.uncertain);
    expect(adapter.releaseWrites,hasLength(1));
    expect(directory.staffOwnReleaseBlocksTarget(school,target),isTrue);
    await expectLater(directory.resolveReviewedOwnStaffHelpdeskTicket(school,held,cancel:CancelToken()),
      throwsA(isA<StaffHelpdeskResolutionFailure>()));
    final openRow=await open();
    expect(directory.canOfferStaffHelpdeskClaim(school,openRow),isFalse);
    await expectLater(directory.reviewStaffHelpdeskClaim(school,openRow,cancel:CancelToken()),
      _claimIssue(StaffHelpdeskClaimIssue.notSent));
    final historical=await directory.checkReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken());
    expect(historical,StaffOwnReleaseOutcome.observed);
    expect(adapter.releaseWrites,hasLength(1));
    expect(adapter.resolutions,isEmpty);
    expect(directory.canOfferStaffHelpdeskClaim(school,openRow),isTrue);
    expect(await directory.confirmReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
      StaffOwnReleaseOutcome.notSent);
    expect(adapter.releaseWrites,hasLength(1));
  });

  test('stale own revision or current authority loss prevents release',()async{
    await signIn();
    final target=await claimTarget();
    final reviewed=await directory.reviewOwnStaffHelpdeskRelease(school,target,cancel:CancelToken());
    adapter.revision++;
    expect(await directory.confirmReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
      StaffOwnReleaseOutcome.notSent);
    adapter.revision--;
    adapter.manager=false;
    expect(await directory.confirmReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
      StaffOwnReleaseOutcome.notSent);
    expect(adapter.releaseWrites,isEmpty);
  });

  for(final revoke in [true,false]){
    test('foreign receipt or late grant loss remains uncertain without another release: $revoke',()async{
      await signIn();
      final target=await claimTarget();
      final reviewed=await directory.reviewOwnStaffHelpdeskRelease(school,target,cancel:CancelToken());
      adapter.wrongReleaseReceipt=!revoke;adapter.revokeAfterRelease=revoke;
      expect(await directory.confirmReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
        StaffOwnReleaseOutcome.uncertain);
      expect(adapter.releaseWrites,hasLength(1));
      if(revoke){
        expect(await directory.checkReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
          StaffOwnReleaseOutcome.uncertain);
      }
      expect(adapter.releaseWrites,hasLength(1));
    });
  }

  test('foreground relock clears exact release recovery token but keeps opaque same-account ticket fence',()async{
    await signIn();
    final target=await claimTarget();
    final reviewed=await directory.reviewOwnStaffHelpdeskRelease(school,target,cancel:CancelToken());
    adapter.loseReleaseReply=true;
    expect(await directory.confirmReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
      StaffOwnReleaseOutcome.uncertain);
    final epoch=session.suspendProtectedReads();
    reviewed.forget();
    await session.resumeProtectedReads(epoch,revalidate:false);
    final row=await open();
    expect(directory.canOfferStaffHelpdeskClaim(school,row),isFalse);
    expect(await directory.checkReviewedStaffOwnRelease(school,reviewed,cancel:CancelToken()),
      StaffOwnReleaseOutcome.uncertain);
    expect(adapter.releaseWrites,hasLength(1));
  });

  test('held release epoch cannot dispatch after a separate legacy resolution of same ticket',()async{
    await signIn();
    final target=await claimTarget();
    final release=await directory.reviewOwnStaffHelpdeskRelease(school,target,cancel:CancelToken());
    final held=await reviewResolution(target,'Synthetic resolution');
    await directory.resolveReviewedOwnStaffHelpdeskTicket(school,held,cancel:CancelToken());
    // Deliberately stale native own review fixture; local dispatch epoch
    // still prevents the earlier release from reaching transport.
    adapter.resolvedNote=null;
    expect(await directory.confirmReviewedStaffOwnRelease(school,release,cancel:CancelToken()),
      StaffOwnReleaseOutcome.notSent);
    expect(adapter.releaseWrites,isEmpty);
  });

  test(
    'exact own assignment resolution sends only one reviewed revision and note',
    () async {
      await signIn();
      final target = await claimTarget();
      final review = await reviewResolution(
        target,
        '  First line\r\nSecond line   ',
      );
      expect(review.note, 'First line\nSecond line');
      expect(review.revision, 4);
      expect(adapter.resolutions, isEmpty);
      final start = adapter.requests.length;
      await directory.resolveReviewedOwnStaffHelpdeskTicket(
        school,
        review,
        cancel: CancelToken(),
      );
      final writes = adapter.resolutions;
      expect(writes, hasLength(1));
      expect(writes.single.data, {
        'expectedRevision': 4,
        'resolution': review.note,
      });
      expect(writes.single.headers['Cache-Control'], 'no-store');
      expect(writes.single.followRedirects, isFalse);
      expect(adapter.requests.skip(start).map((r) => r.path), [
        membershipPath,
        '$_root/capabilities',
        _request,
        membershipPath,
        '$_root/capabilities',
        '$_request/resolution',
        membershipPath,
        '$_root/capabilities',
        _request,
        membershipPath,
        '$_root/capabilities',
      ]);
      await expectLater(
        directory.resolveReviewedOwnStaffHelpdeskTicket(
          school,
          review,
          cancel: CancelToken(),
        ),
        resolutionIssue(StaffHelpdeskResolutionIssue.alreadyAttempted),
      );
      expect(adapter.resolutions, hasLength(1));
      expect(
        adapter.requests
            .where((r) => r.path == _queue)
            .every((r) => r.queryParameters['state'] == 'OPEN'),
        isTrue,
      );
    },
  );

  test(
    'wrong school, stale owner and relock fail before any resolution write',
    () async {
      await signIn();
      final target = await claimTarget();
      final beforeInvalid = adapter.requests.length;
      await expectLater(
        reviewResolution(target, '\u0000'),
        resolutionIssue(StaffHelpdeskResolutionIssue.invalidNote),
      );
      expect(adapter.requests, hasLength(beforeInvalid));
      final review = await reviewResolution(target, 'Synthetic resolution');
      final beforeForeign = adapter.requests.length;
      await expectLater(
        directory.resolveReviewedOwnStaffHelpdeskTicket(
          other,
          review,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(beforeForeign));
      adapter.disagreeAtReadback = true;
      await expectLater(
        directory.resolveReviewedOwnStaffHelpdeskTicket(
          school,
          review,
          cancel: CancelToken(),
        ),
        resolutionIssue(StaffHelpdeskResolutionIssue.notSent),
      );
      adapter.disagreeAtReadback = false;
      adapter.revision++;
      await expectLater(
        directory.resolveReviewedOwnStaffHelpdeskTicket(
          school,
          review,
          cancel: CancelToken(),
        ),
        resolutionIssue(StaffHelpdeskResolutionIssue.notSent),
      );
      session.suspendProtectedReads();
      final beforeLocked = adapter.requests.length;
      await expectLater(
        directory.resolveReviewedOwnStaffHelpdeskTicket(
          school,
          review,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(beforeLocked));
      expect(adapter.resolutions, isEmpty);
    },
  );

  for (final outcome in ['lost', 'ranged', 'different note', 'late denial']) {
    test(
      '$outcome is inconclusive after dispatch and only permits exact observation',
      () async {
        await signIn();
        final target = await claimTarget();
        final review = await reviewResolution(target, 'Synthetic resolution');
        adapter.loseResolutionReply = outcome == 'lost';
        adapter.rangeResolutionReply = outcome == 'ranged';
        adapter.wrongResolutionReadback = outcome == 'different note';
        adapter.revokeOnResolutionReadback = outcome == 'late denial';
        await expectLater(
          directory.resolveReviewedOwnStaffHelpdeskTicket(
            school,
            review,
            cancel: CancelToken(),
          ),
          resolutionIssue(StaffHelpdeskResolutionIssue.unconfirmed),
        );
        expect(adapter.resolutions, hasLength(1));
        final before = adapter.requests.length;
        if (outcome == 'late denial') {
          await expectLater(
            directory.checkOwnStaffHelpdeskResolution(
              school,
              review,
              cancel: CancelToken(),
            ),
            failure(DirectoryFailureKind.forbidden),
          );
        } else {
          expect(
            await directory.checkOwnStaffHelpdeskResolution(
              school,
              review,
              cancel: CancelToken(),
            ),
            outcome == 'different note'
                ? StaffHelpdeskResolutionRecord.different
                : StaffHelpdeskResolutionRecord.recorded,
          );
        }
        expect(
          adapter.requests.skip(before).every((r) => r.method == 'GET'),
          isTrue,
        );
        expect(adapter.resolutions, hasLength(1));
      },
    );
  }

  test(
    'confirms only one CAS and reads the same next assigned revision',
    () async {
      await signIn();
      final item = await review();
      expect(adapter.writes, isEmpty);
      await directory.claimReviewedStaffHelpdeskTicket(
        school,
        item,
        cancel: CancelToken(),
      );
      final request = adapter.writes.single;
      expect(request.path, '$_request/claim');
      expect(request.data, {'expectedRevision': 3});
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.queryParameters, isEmpty);
      expect(
        adapter.requests.firstWhere((r) => r.path == _queue).queryParameters,
        {'state': 'OPEN', 'limit': 12},
      );
      final writeIndex = adapter.requests.indexOf(request);
      expect(
        adapter.requests
            .skip(writeIndex + 1)
            .where((r) => r.path == _request)
            .single
            .method,
        'GET',
      );
      await expectLater(
        directory.claimReviewedStaffHelpdeskTicket(
          school,
          item,
          cancel: CancelToken(),
        ),
        _claimIssue(StaffHelpdeskClaimIssue.alreadyAttempted),
      );
      expect(adapter.writes, hasLength(1));
    },
  );

  test('lost response leaves exact read-only recovery and one write', () async {
    await signIn();
    final item = await review();
    adapter.loseReply = true;
    await expectLater(
      directory.claimReviewedStaffHelpdeskTicket(
        school,
        item,
        cancel: CancelToken(),
      ),
      _claimIssue(StaffHelpdeskClaimIssue.unconfirmed),
    );
    final index = adapter.requests.length;
    expect(
      await directory.checkStaffHelpdeskClaim(
        school,
        item,
        cancel: CancelToken(),
      ),
      StaffHelpdeskClaimRecord.assigned,
    );
    expect(
      await directory.checkStaffHelpdeskClaim(
        school,
        item,
        cancel: CancelToken(),
      ),
      StaffHelpdeskClaimRecord.assigned,
    );
    expect(
      adapter.requests.skip(index).every((r) => r.method == 'GET'),
      isTrue,
    );
    await expectLater(
      directory.claimReviewedStaffHelpdeskTicket(
        school,
        item,
        cancel: CancelToken(),
      ),
      _claimIssue(StaffHelpdeskClaimIssue.alreadyAttempted),
    );
    expect(adapter.writes, hasLength(1));
  });

  test(
    'malformed receipt or disagreeing readback never proves an assignment',
    () async {
      await signIn();
      final item = await review();
      adapter.wrongReceipt = true;
      await expectLater(
        directory.claimReviewedStaffHelpdeskTicket(
          school,
          item,
          cancel: CancelToken(),
        ),
        _claimIssue(StaffHelpdeskClaimIssue.unconfirmed),
      );
      adapter.disagreeAtReadback = true;
      expect(
        await directory.checkStaffHelpdeskClaim(
          school,
          item,
          cancel: CancelToken(),
        ),
        StaffHelpdeskClaimRecord.different,
      );
      expect(adapter.writes, hasLength(1));
    },
  );

  test(
    'denies missing read, revoked live grant, foreign scope and stale selection before write',
    () async {
      await signIn();
      await expectLater(
        directory.openStaffHelpdeskQueue(manageOnly, cancel: CancelToken()),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, isEmpty);
      final item = await review();
      final index = adapter.requests.length;
      await expectLater(
        directory.claimReviewedStaffHelpdeskTicket(
          other,
          item,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(index));
      adapter.manager = false;
      await expectLater(
        directory.claimReviewedStaffHelpdeskTicket(
          school,
          item,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      adapter.manager = true;
      adapter.revision++;
      await expectLater(
        directory.claimReviewedStaffHelpdeskTicket(
          school,
          item,
          cancel: CancelToken(),
        ),
        _claimIssue(StaffHelpdeskClaimIssue.notSent),
      );
      expect(adapter.writes, isEmpty);
    },
  );

  test(
    'fails closed on incomplete, uncached, malformed, disabled or foreign answers',
    () async {
      await signIn();
      adapter.partial = true;
      await expectLater(open(), failure(DirectoryFailureKind.unavailable));
      adapter.partial = false;
      adapter.noCacheProof = true;
      await expectLater(open(), failure(DirectoryFailureKind.invalidResponse));
      adapter.noCacheProof = false;
      adapter.duplicate = true;
      await expectLater(open(), failure(DirectoryFailureKind.invalidResponse));
      adapter.duplicate = false;
      adapter.capRange = true;
      await expectLater(open(), failure(DirectoryFailureKind.invalidResponse));
      adapter.capRange = false;
      adapter.enabled = false;
      await expectLater(open(), failure(DirectoryFailureKind.forbidden));
      adapter.enabled = true;
      final item = await open();
      adapter.foreign = true;
      await expectLater(
        directory.reviewStaffHelpdeskClaim(school, item, cancel: CancelToken()),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.writes, isEmpty);
    },
  );

  test(
    'withholds action for a live read-only account and clears old review on foreground epoch',
    () async {
      await signIn();
      adapter.manager = false;
      final page = await directory.openStaffHelpdeskQueue(
        school,
        cancel: CancelToken(),
      );
      expect(page.canReviewClaims, isFalse);
      await expectLater(
        directory.reviewStaffHelpdeskClaim(
          school,
          page.items.single,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      adapter.manager = true;
      final item = await review();
      session.suspendProtectedReads();
      final index = adapter.requests.length;
      await expectLater(
        directory.claimReviewedStaffHelpdeskTicket(
          school,
          item,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(index));
      expect(adapter.writes, isEmpty);
    },
  );

  testWidgets(
    'staff route confirms separately; lost reply offers only a GET check',
    (tester) async {
      await signIn();
      adapter.loseReply = true;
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
      final entry = find.text('Staff helpdesk queue').hitTestable();
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);
      expect(find.text(_neverDraw), findsNothing);
      await tester.tap(find.text('Review claim'));
      await tester.pumpAndSettle();
      expect(adapter.writes, isEmpty);
      expect(find.text('Open · Revision 3'), findsOneWidget);
      await tester.tap(find.text('Confirm exact claim'));
      await tester.pumpAndSettle();
      expect(adapter.writes, hasLength(1));
      expect(find.text('Confirm exact claim'), findsNothing);
      expect(find.text(_neverDraw), findsNothing);
      await tester.tap(find.text('Check this exact claim'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'At the next revision, the ticket is in progress and assigned to you.',
        ),
        findsOneWidget,
      );
      expect(adapter.writes, hasLength(1));
    },
  );

  testWidgets(
    'resolution requires explicit reviewed note and uncertain submit is read-only',
    (tester) async {
      await signIn();
      adapter.loseResolutionReply = true;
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
      final entry = find.text('Staff helpdesk queue').hitTestable();
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review claim'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm exact claim'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm exact resolution'), findsNothing);
      await tester.enterText(
        find.byType(TextField),
        '  Synthetic explicit note  ',
      );
      await tester.tap(find.text('Review resolution'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic explicit note'), findsOneWidget);
      expect(find.text(_neverDraw), findsNothing);
      expect(adapter.resolutions, isEmpty);
      final confirm = find.text('Confirm exact resolution');
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(confirm, findsNothing);
      expect(find.text('Synthetic explicit note'), findsNothing);
      expect(adapter.resolutions, hasLength(1));
      await tester.tap(find.text('Check this exact resolution'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This check cannot tell which request changed it.'),
        findsOneWidget,
      );
      expect(adapter.resolutions, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'the verified exact own claim reads only a bounded current note page',
    () async {
      await signIn();
      adapter.pagedNotes = true;
      final target = await claimTarget();
      final writeCount = adapter.writes.length;
      adapter.requests.clear();
      final first = await directory.readClaimedStaffHelpdeskNotes(
        school,
        target,
        cancel: CancelToken(),
      );
      expect(first.notes, hasLength(20));
      expect(first.notes.last.sequence, 20);
      expect(first.notes.first.body, 'Synthetic follow-up 1');
      expect(first.notes.first.createdAt.toUtc(), DateTime.utc(2026, 1, 1, 1));
      expect(adapter.requests.map((request) => request.path), [
        membershipPath,
        '$_root/capabilities',
        _request,
        membershipPath,
        '$_root/capabilities',
        _notes,
        membershipPath,
        '$_root/capabilities',
        _request,
        membershipPath,
        '$_root/capabilities',
      ]);
      final cursor = first.next!;
      final second = await directory.readClaimedStaffHelpdeskNotes(
        school,
        target,
        after: cursor,
        cancel: CancelToken(),
      );
      expect(second.notes.map((note) => note.sequence), [21, 22]);
      expect(second.next, isNull);
      adapter.repeatNote = true;
      await expectLater(
        directory.readClaimedStaffHelpdeskNotes(
          school,
          target,
          after: cursor,
          cancel: CancelToken(),
        ),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(writeCount, 1);
      expect(adapter.writes, isEmpty);
    },
  );

  test(
    'incomplete private notes and a late reassignment never return bodies',
    () async {
      await signIn();
      final target = await claimTarget();
      Future<StaffClaimNotesPage> read() => directory
          .readClaimedStaffHelpdeskNotes(school, target, cancel: CancelToken());
      adapter.requests.clear();
      adapter.notesRange = true;
      await expectLater(read(), throwsA(isA<DirectoryFailure>()));
      expect(adapter.noteRequest!.path, _notes);
      adapter.notesRange = false;
      adapter.notesCombinedMedia = true;
      await expectLater(read(), throwsA(isA<DirectoryFailure>()));
      adapter.notesCombinedMedia = false;
      adapter.reassignAfterNotes = true;
      await expectLater(read(), throwsA(isA<DirectoryFailure>()));
      expect(adapter.requests.last.path, '$_root/capabilities');
      expect(
        adapter.requests.where((request) => request.path == _notes),
        hasLength(3),
      );
      await expectLater(read(), throwsA(isA<DirectoryFailure>()));
      expect(
        adapter.requests.where((request) => request.path == _notes),
        hasLength(3),
      );
      expect(adapter.writes, isEmpty);
    },
  );

  test(
    'a lost revision while reading cannot reopen notes for the old claim',
    () async {
      await signIn();
      final target = await claimTarget();
      adapter.requests.clear();
      adapter.reviseAfterNotes = true;
      Future<StaffClaimNotesPage> read() => directory
          .readClaimedStaffHelpdeskNotes(school, target, cancel: CancelToken());
      await expectLater(read(), throwsA(isA<DirectoryFailure>()));
      expect(adapter.requests.where((row) => row.path == _notes), hasLength(1));
      adapter.reviseAfterNotes = false;
      await expectLater(read(), throwsA(isA<DirectoryFailure>()));
      expect(adapter.requests.where((row) => row.path == _notes), hasLength(1));
      expect(adapter.writes, isEmpty);
    },
  );

  testWidgets(
    'the claimed request opens notes only by tap and relock drops a late page',
    (tester) async {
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
      Future<void> tap(String text) async {
        final target = find.text(text).hitTestable();
        for (var i = 0; i < 12 && target.evaluate().isEmpty; i++) {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -140),
          );
          await tester.pumpAndSettle();
        }
        expect(target, findsOneWidget);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Oak Grove');
      await tap('Staff helpdesk queue');
      await tap('Review claim');
      await tap('Confirm exact claim');
      expect(adapter.noteRequest, isNull);
      await tap('Read private follow-up notes');
      expect(find.text('Synthetic follow-up 1'), findsOneWidget);
      expect(find.text(_neverDraw), findsNothing);
      expect(find.text('Review resolution'), findsNothing);
      await tap('Back to this claimed request');

      Future<RequestOptions> startDelayedPage() async {
        adapter.delayedNotes = Completer<void>();
        adapter.noteRequest = null;
        await tester.tap(
          find.text('Read private follow-up notes').hitTestable(),
        );
        for (var i = 0; i < 40 && adapter.noteRequest == null; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        return adapter.noteRequest!;
      }

      final leaving = await startDelayedPage();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(leaving.cancelToken?.isCancelled, isTrue);
      adapter.delayedNotes!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Synthetic follow-up 1'), findsNothing);
      expect(find.text('Read private follow-up notes'), findsOneWidget);
      expect(adapter.requests.where((row) => row.path == _notes), hasLength(2));

      final pending = await startDelayedPage();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(pending.cancelToken?.isCancelled, isTrue);
      adapter.delayedNotes!.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Synthetic follow-up 1'), findsNothing);
      expect(find.text(_neverDraw), findsNothing);
      expect(
        adapter.requests.where((request) => request.path == _notes),
        hasLength(3),
      );
      expect(adapter.writes.single.path, '$_request/claim');
      expect(adapter.resolutions, isEmpty);
    },
  );
}
