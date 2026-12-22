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
import 'package:material_ui/material_ui.dart';

import 'admissions_cases_test.dart' show membershipPath, casesPath, firstCasePath, historyPath,
    pipelinePath, pipelineId, caseAt, event, admissionsMember;
import 'workspace_directory_test.dart' show DirectoryAdapter;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _moves = '$firstCasePath/moves';
final _manager = {...admissionsMember, 'permissions': ['admissions.read', 'admissions.transition', 'admissions.decide']};
const _graph = {
  'id': pipelineId,
  'label': 'Synthetic immutable pipeline',
  'createdAt': '2026-01-01T00:00:00Z',
  'stages': [
    {'key': 'evidence', 'label': 'Documents requested', 'entryPoint': true, 'outcome': 'OPEN'},
    {'key': 'committee', 'label': 'Panel review', 'entryPoint': false, 'outcome': 'OPEN'},
    {'key': 'offer', 'label': 'Offer issued', 'entryPoint': false, 'outcome': 'ADMITTED'},
  ],
  'transitions': [
    {'fromStage': 'evidence', 'toStage': 'committee'},
    {'fromStage': 'evidence', 'toStage': 'offer'},
    {'fromStage': 'committee', 'toStage': 'offer'},
  ],
};
Map<String, Object?> _committee() => {...caseAt(1, revision: 1), 'stageKey': 'committee', 'stageLabel': 'Panel review'};
Map<String, Object?> _terminal([int revision = 2]) => caseAt(1, decided: true, revision: revision);

class _MoveWire extends DirectoryAdapter {
  _MoveWire() : super((_) => (404, null));
  bool decide = true, transition = true, lose = false, revokeAfterSend = false, wrongHistory = false;
  Map<String, List<String>>? receiptHeaders;
  Object currentGraph = _graph;
  Map<String, Object?> row = caseAt(1);
  List<Map<String, Object?>> history = [event(0)];
  final writes = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel) async {
    requests.add(request);
    ResponseBody response(Object? raw, [int status = 200]) => ResponseBody.fromString(jsonEncode(raw), status,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    if (request.path == membershipPath) {
      return response([{...admissionsMember, 'permissions': [
        'admissions.read', if (transition) 'admissions.transition', if (decide) 'admissions.decide',
      ]}]);
    }
    if (request.path == casesPath) return response([row]);
    if (request.path == firstCasePath) return response(row);
    if (request.path == pipelinePath) return response(currentGraph);
    if (request.path == historyPath) {
      final after = request.queryParameters['after'];
      if (after == null) return response(history);
      expect(request.queryParameters['limit'], 1);
      final rows = history.where((entry) => (entry['revision']! as int) > (after as int)).take(1).toList();
      return response(wrongHistory && rows.isNotEmpty ? [{...rows.single, 'previousStage': 'offer'}] : rows);
    }
    if (request.path == _moves && request.method == 'POST') {
      final body = request.data as Map<String, Object?>;
      final revision = body['expectedRevision']! as int, target = body['targetStage'];
      expect(revision, row['revision']);
      expect([ 'committee', 'offer'], contains(target));
      writes.add(request);
      final prior = row['stageKey'];
      row = target == 'committee' ? _committee() : _terminal(revision + 1);
      history.add({...event(revision + 1), 'previousStage': prior, 'nextStage': target});
      if (revokeAfterSend) transition = false;
      return lose ? response(null, 503) : receiptHeaders == null ? response(row) :
          ResponseBody.fromString(jsonEncode(row), 200, headers: receiptHeaders!);
    }
    return response(null, 404);
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _MoveWire wire;
  final school = SchoolMembership.fromJson(_manager);
  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    wire = _MoveWire();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))..httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() { session.dispose(); dio.close(force: true); });
  Future<void> signIn() async { await session.restore(); await session.signIn(); }
  Future<AdmissionCase> selected() async => (await directory.admissionCases(school)).cases.single;
  Future<AdmissionMoveOptions> options() async => directory.openAdmissionMove(school, await selected(), cancel: CancelToken());
  StaffAdmissionStage target(AdmissionMoveOptions choices, String label) => choices.targets.singleWhere((row) => row.label == label);

  test('exact configured OPEN edge records one move and immutable next history; terminal requires separate current grant', () async {
    await signIn();
    wire.decide = false;
    final choices = await options();
    expect(choices.targets.map((row) => row.label), ['Panel review']);
    final review = await directory.prepareAdmissionMove(school, choices, choices.targets.single, cancel: CancelToken());
    final held = await directory.prepareAdmissionMove(school, choices, choices.targets.single, cancel: CancelToken());
    expect(wire.writes, isEmpty);
    expect(await directory.confirmAdmissionMove(school, review, cancel: CancelToken()), AdmissionMoveOutcome.recorded);
    expect(await directory.confirmAdmissionMove(school, held, cancel: CancelToken()), AdmissionMoveOutcome.notSent);
    expect(await directory.confirmAdmissionMove(school, review, cancel: CancelToken()), AdmissionMoveOutcome.notSent);
    expect(wire.writes.single.data, {'targetStage': 'committee', 'expectedRevision': 0});
    expect(wire.requests.where((r) => r.path == historyPath).single.queryParameters, {'limit': 1, 'after': 0});
    expect((await options()).targets, isEmpty);
  });

  test('terminal decision is available only with fresh decide authority, never enrollment', () async {
    await signIn();
    final choices = await options();
    final reviewed = await directory.prepareAdmissionMove(school, choices, target(choices, 'Offer issued'), cancel: CancelToken());
    wire.decide = false;
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.notSent);
    expect(wire.writes, isEmpty);
    wire.decide = true;
    final fresh = await options();
    final authorized = await directory.prepareAdmissionMove(school, fresh, target(fresh, 'Offer issued'), cancel: CancelToken());
    expect(await directory.confirmAdmissionMove(school, authorized, cancel: CancelToken()), AdmissionMoveOutcome.recorded);
    expect(wire.writes.single.data, {'targetStage': 'offer', 'expectedRevision': 0});
    expect(wire.requests.where((r) => r.path.endsWith('/enrollment')), isEmpty);
  });

  test('lost move fences a distinct subsequent case action; later movement permits only exact historical next event', () async {
    await signIn();
    final choices = await options();
    final reviewed = await directory.prepareAdmissionMove(school, choices, target(choices, 'Panel review'), cancel: CancelToken());
    wire.lose = true;
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.uncertain);
    expect(directory.canPrepareAdmissionMove(school, await selected()), isFalse);
    wire.wrongHistory = true;
    expect(await directory.checkAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.uncertain);
    expect(directory.canPrepareAdmissionMove(school, await selected()), isFalse);
    wire.row = _terminal();
    wire.history.add(event(2));
    wire.wrongHistory = false;
    expect(await directory.checkAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.observed);
    expect(wire.writes, hasLength(1));
  });

  test('changed immutable graph, stale case, revoked transition and relock suppress another send', () async {
    await signIn();
    final choices = await options();
    final reviewed = await directory.prepareAdmissionMove(school, choices, target(choices, 'Panel review'), cancel: CancelToken());
    wire.currentGraph = {..._graph, 'label': 'Contradictory pipeline'};
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.notSent);
    wire.currentGraph = _graph;
    wire.row = _committee();
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.notSent);
    wire.row = caseAt(1);
    wire.transition = false;
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.notSent);
    expect(wire.writes, isEmpty);
    wire.transition = true;
    wire.revokeAfterSend = true;
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.uncertain);
    expect(await directory.checkAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    reviewed.forget();
    wire.transition = true;
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(directory.canPrepareAdmissionMove(school, await selected()), isFalse);
    expect(wire.writes, hasLength(1));
  });

  test('duplicate cache or aged receipt is uncertain and GET-only evidence can recover', () async {
    await signIn();
    final choices = await options();
    final reviewed = await directory.prepareAdmissionMove(school, choices, target(choices, 'Panel review'), cancel: CancelToken());
    wire.receiptHeaders = {'content-type': ['application/json'], 'cache-control': ['no-store', 'no-store'], 'age': ['1']};
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.uncertain);
    expect(directory.canPrepareAdmissionMove(school, await selected()), isFalse);
    expect(await directory.checkAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.observed);
    expect(wire.writes, hasLength(1));
  });

  test('held options and uncertain review cannot recover or resend after foreground epoch changes', () async {
    await signIn();
    final choices = await options();
    final reviewed = await directory.prepareAdmissionMove(school, choices, target(choices, 'Panel review'), cancel: CancelToken());
    wire.lose = true;
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(await directory.checkAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.uncertain);
    expect(await directory.confirmAdmissionMove(school, reviewed, cancel: CancelToken()), AdmissionMoveOutcome.notSent);
    expect(directory.canPrepareAdmissionMove(school, await selected()), isFalse);
    expect(wire.writes, hasLength(1));
  });

  testWidgets('selected case chooses configured stage, separate confirmation, lost response GET-only check', (tester) async {
    await signIn();
    await tester.pumpWidget(ProviderScope(overrides: [
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
    ], child: const EduverseApp(initialLocation: '/workspace')));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final found = find.text(label).hitTestable();
      if (found.evaluate().isEmpty) {
        await tester.scrollUntilVisible(found, 100, scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      }
      await tester.tap(found);
      await tester.pumpAndSettle();
    }
    await tap('Oak Grove');
    await tap('Admissions cases');
    await tap('Synthetic applicant 1');
    await tap('Review configured admission stage move');
    await tap('Review move to Panel review · Not decided');
    expect(find.text('Requested stage: Panel review'), findsOneWidget);
    expect(wire.writes, isEmpty);
    wire.lose = true;
    await tap('Confirm exact admission stage move');
    expect(find.text('Confirm exact admission stage move'), findsNothing);
    expect(find.textContaining('may already be recorded'), findsOneWidget);
    await tap('Check exact recorded stage transition only');
    expect(find.textContaining('does not prove which attempt'), findsOneWidget);
    expect(wire.writes, hasLength(1));
    await tap('Back to refreshed admission case');
    expect(find.text('Stage: Panel review'), findsOneWidget);
    expect(find.text('Check recorded enrollment'), findsNothing);
  });
}
