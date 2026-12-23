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
    show AppLifecycleState, ListTile, Scrollable, TextField;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _title = 'Admissions pipelines';
const _listA = '/api/v1/schools/$schoolId/admission-pipelines';
const _formsA = '/api/v1/schools/$schoolId/admission-forms';
const _formAction = 'Review form publication';
const _formTitle = 'Synthetic publication title';
const _privateQuestion = 'Question text not displayed';
const _privateGuidance = 'Guidance text not displayed';
const _listB = '/api/v1/schools/$anotherSchoolId/admission-pipelines';
const _idA = '9855ed36-4095-4cbf-b374-2f1c85048c87';
const _detailA = '$_listA/$_idA';
const _date = '2028-02-29T01:10:00.123456+05:30';
final _a = {
  ...activeMember,
  'permissions': ['admissions.configure'],
};
final _b = {
  ...otherMember,
  'permissions': ['admissions.read'],
};
final _unrelated = {
  ...activeMember,
  'permissions': ['admissions.enroll', 'students.read'],
};

Map<String, Object?> _summary({
  String id = _idA,
  String label = 'Primary entry',
}) => {'id': id, 'label': label, 'createdAt': _date};

Map<String, Object?> _form() => {
  'id': 'bbc0da63-ca1e-44b4-be32-35978501ae21',
  'pipelineId': _idA,
  'formKey': 'synthetic-form',
  'title': _formTitle,
  'guidance': _privateGuidance,
  'questions': [
    {
      'key': 'contact-route',
      'label': _privateQuestion,
      'required': true,
      'options': ['Option one', 'Option two'],
    },
  ],
  'enabled': true,
  'revision': 4,
};

Map<String, Object?> _stage(
  String key,
  String label, {
  bool entry = false,
  String outcome = 'OPEN',
}) => {'key': key, 'label': label, 'entryPoint': entry, 'outcome': outcome};

Map<String, String> _edge(String from, String to) => {
  'fromStage': from,
  'toStage': to,
};

Map<String, Object?> _detail() => {
  ..._summary(),
  'stages': [
    _stage('received', 'Received', entry: true),
    _stage('review', 'Staff review'),
    _stage('admitted', 'Offer', outcome: 'ADMITTED'),
  ],
  'transitions': [
    _edge('received', 'review'),
    _edge('review', 'admitted'),
    _edge('review', 'received'),
  ],
};

class _Raw extends DirectoryAdapter {
  _Raw(this.raw, super.reply);
  final String? Function(RequestOptions) raw;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final body = raw(request);
    if (body == null) return super.fetch(request, data, cancel);
    requests.add(request);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }
}

const _intake = '$_detailA/staff-intake';
final _intakeMember = {...activeMember, 'permissions': ['admissions.read', 'admissions.intake']};
class _IntakeWire extends DirectoryAdapter {
  _IntakeWire() : super((_) => (404, null));
  bool available = true, granted = true, lose = false, wrongReceipt = false, foreignReview = false;
  bool revokeAfterConfirm = false;
  Map<String, List<String>>? availabilityHeaders, receiptHeaders;
  int nonce = 0;
  String? saved;
  final confirms = <RequestOptions>[];
  String get operation => '12345678-1111-4000-8000-${nonce.toString().padLeft(12, '0')}';
  Map<String, Object?> receipt(String op) => {
    'schoolId': schoolId, 'pipelineId': _idA, 'caseId': '12345678-1111-8000-8000-000000000001',
    'recordedEntryStage': 'received', 'recordedRevision': 0, 'operationId': op,
  };
  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel) async {
    requests.add(request);
    ResponseBody response(Object? body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    if (request.path == membershipPath) return response([granted ? _intakeMember : {...activeMember, 'permissions': ['admissions.read']}]);
    if (request.path == _listA) return response([_summary()]);
    if (request.path == _detailA) return response(_detail());
    if (request.path == '$_intake/availability') {
      if (!available) return response(null, 404);
      final body = {'schoolId': schoolId, 'pipelineId': _idA, 'entryStage': 'received', 'entryStageLabel': 'Received'};
      return availabilityHeaders == null ? response(body) : ResponseBody.fromString(jsonEncode(body), 200, headers: availabilityHeaders!);
    }
    if (request.path == '$_intake/review' && request.method == 'POST') {
      nonce++;
      final input = request.data as Map<String, Object?>;
      return response({
        'schoolId': schoolId, 'pipelineId': foreignReview ? anotherSchoolId : _idA, 'pipelineLabel': 'Primary entry',
        'entryStage': 'received', 'entryStageLabel': 'Received', 'reference': input['reference'], 'applicantName': input['applicantName'],
        'expectedFingerprint': List.filled(64, 'a').join(), 'operationId': operation,
      });
    }
    if (request.path == '$_intake/confirm' && request.method == 'POST') {
      confirms.add(request);
      final input = request.data as Map<String, Object?>;
      saved = input['operationId']! as String;
      if (revokeAfterConfirm) granted = false;
      if (lose) return response(null, 503);
      return response(wrongReceipt ? {...receipt(saved!), 'caseId': '12345678-1111-8000-8000-000000000002'} : receipt(saved!), 201);
    }
    if (request.path.startsWith('$_intake/receipts/')) {
      if (request.path != '$_intake/receipts/$saved' || saved == null) return response(null, 404);
      final body = receipt(saved!);
      return receiptHeaders == null ? response(body) : ResponseBody.fromString(jsonEncode(body), 200, headers: receiptHeaders!);
    }
    return response(null, 404);
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  final a = SchoolMembership.fromJson(_a);
  final b = SchoolMembership.fromJson(_b);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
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

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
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
  }

  Future<void> open(WidgetTester tester, String school) async {
    await tester.tap(find.text(school));
    await tester.pumpAndSettle();
    final tile = find.text(_title).hitTestable();
    await tester.scrollUntilVisible(
      tile,
      175,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }


  test('review normalizes exact synthetic intake and sends one confirmed operation then exact GET receipt', () async {
    final wire = _IntakeWire();
    await signIn(wire);
    final manager = SchoolMembership.fromJson(_intakeMember);
    final link = (await directory.staffAdmissionPipelines(manager, cancel: CancelToken())).single.link;
    final scope = await directory.openStaffIntake(manager, link, cancel: CancelToken());
    final review = await directory.reviewStaffIntake(manager, scope, 'CASE-1', '  Synthetic Applicant  ', cancel: CancelToken());
    final held = await directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken());
    expect(review.applicantName, 'Synthetic Applicant');
    expect(wire.confirms, isEmpty);
    expect(await directory.confirmStaffIntake(manager, review, cancel: CancelToken()), StaffIntakeOutcome.recorded);
    expect(await directory.confirmStaffIntake(manager, held, cancel: CancelToken()), StaffIntakeOutcome.notSent);
    expect(wire.confirms.single.data, {'reference': 'CASE-1', 'applicantName': 'Synthetic Applicant',
      'expectedFingerprint': List.filled(64, 'a').join(), 'operationId': review.operationId});
    expect(review.applicantName, isEmpty);
    expect(wire.requests.where((r) => r.path.contains('/receipts/')).single.method, 'GET');
    expect(wire.requests.every((r) => !r.path.contains('CASE-1') && !r.path.contains('Synthetic Applicant')), isTrue);
  });

  test('default-off availability, malformed review or revoked intake blocks creation', () async {
    final wire = _IntakeWire()..available = false;
    await signIn(wire);
    final manager = SchoolMembership.fromJson(_intakeMember);
    final link = (await directory.staffAdmissionPipelines(manager, cancel: CancelToken())).single.link;
    await expectLater(directory.openStaffIntake(manager, link, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    wire.available = true;
    final scope = await directory.openStaffIntake(manager, link, cancel: CancelToken());
    wire.foreignReview = true;
    await expectLater(directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    wire.foreignReview = false;
    await expectLater(directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Bad\u0000name', cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    final review = await directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken());
    wire.granted = false;
    expect(await directory.confirmStaffIntake(manager, review, cancel: CancelToken()), StaffIntakeOutcome.notSent);
    expect(wire.confirms, isEmpty);
  });

  test('lost confirmation blocks competing reference review across foreground relock; exact known GET only recovery', () async {
    final wire = _IntakeWire()..lose = true;
    await signIn(wire);
    final manager = SchoolMembership.fromJson(_intakeMember);
    Future<StaffIntakeScope> openScope() async {
      final link = (await directory.staffAdmissionPipelines(manager, cancel: CancelToken())).single.link;
      return directory.openStaffIntake(manager, link, cancel: CancelToken());
    }
    final scope = await openScope();
    final review = await directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken());
    expect(await directory.confirmStaffIntake(manager, review, cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    expect(review.applicantName, isEmpty);
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(await directory.checkStaffIntakeReceipt(manager, scope, review.operationId, cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    final fresh = await openScope();
    await expectLater(directory.reviewStaffIntake(manager, fresh, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(await directory.checkStaffIntakeReceipt(manager, fresh, '12345678-1111-4000-8000-000000000099', cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    expect(await directory.checkStaffIntakeReceipt(manager, fresh, review.operationId, cancel: CancelToken()), StaffIntakeOutcome.observed);
    expect(wire.confirms, hasLength(1));
  });

  test('contradictory POST case UUID and late authority loss never claim confirmed create', () async {
    final wire = _IntakeWire()..wrongReceipt = true;
    await signIn(wire);
    final manager = SchoolMembership.fromJson(_intakeMember);
    final link = (await directory.staffAdmissionPipelines(manager, cancel: CancelToken())).single.link;
    final scope = await directory.openStaffIntake(manager, link, cancel: CancelToken());
    final review = await directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken());
    expect(await directory.confirmStaffIntake(manager, review, cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    expect(await directory.checkStaffIntakeReceipt(manager, scope, review.operationId, cancel: CancelToken()), StaffIntakeOutcome.observed);
    final next = await directory.reviewStaffIntake(manager, scope, 'CASE-2', 'Synthetic Applicant', cancel: CancelToken());
    wire.revokeAfterConfirm = true;
    expect(await directory.confirmStaffIntake(manager, next, cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    expect(await directory.checkStaffIntakeReceipt(manager, scope, next.operationId, cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    expect(wire.confirms, hasLength(2));
  });

  test('availability and historical GET reject duplicate cache, age, identity length and unknown encoding', () async {
    final wire = _IntakeWire();
    await signIn(wire);
    final manager = SchoolMembership.fromJson(_intakeMember);
    final link = (await directory.staffAdmissionPipelines(manager, cancel: CancelToken())).single.link;
    final malformed = [
      {'cache-control': ['no-store', 'no-store']},
      {'age': ['10']},
      {'content-length': ['1'], 'content-encoding': ['identity']},
      {'content-encoding': ['br']},
    ];
    for (final headers in malformed) {
      wire.availabilityHeaders = {'content-type': ['application/json'], 'cache-control': ['no-store'], ...headers};
      await expectLater(directory.openStaffIntake(manager, link, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    }
    wire.availabilityHeaders = null;
    final scope = await directory.openStaffIntake(manager, link, cancel: CancelToken());
    final review = await directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken());
    wire.lose = true;
    expect(await directory.confirmStaffIntake(manager, review, cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    for (final headers in malformed) {
      wire.receiptHeaders = {'content-type': ['application/json'], 'cache-control': ['no-store'], ...headers};
      expect(await directory.checkStaffIntakeReceipt(manager, scope, review.operationId, cancel: CancelToken()), StaffIntakeOutcome.uncertain);
    }
    await expectLater(directory.reviewStaffIntake(manager, scope, 'CASE-1', 'Synthetic Applicant', cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    wire.receiptHeaders = null;
    expect(await directory.checkStaffIntakeReceipt(manager, scope, review.operationId, cancel: CancelToken()), StaffIntakeOutcome.observed);
    expect(wire.confirms, hasLength(1));
  });

  testWidgets('staff intake pane requires native availability and explicit normalized confirmation', (tester) async {
    final wire = _IntakeWire();
    await mount(tester, wire);
    await open(tester, 'Oak Grove');
    await tester.tap(find.text('Primary entry').hitTestable());
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final button = find.text(label).hitTestable();
      await tester.scrollUntilVisible(button, 140, maxScrolls: 40, scrollable: find.byType(Scrollable).first);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    await tap('Open reviewed staff admission intake');
    await tester.enterText(find.byType(TextField).at(0), 'CASE-1');
    await tester.enterText(find.byType(TextField).at(1), 'Synthetic Applicant');
    await tap('Review normalized intake details');
    expect(wire.confirms, isEmpty);
    expect(find.text('Applicant name: Synthetic Applicant'), findsOneWidget);
    await tap('Confirm one reviewed admission case');
    expect(find.textContaining('original admission case creation receipt was verified'), findsOneWidget);
    expect(find.text('Applicant name: Synthetic Applicant'), findsNothing);
    expect(wire.confirms, hasLength(1));
  });

  testWidgets('current stage counts require explicit selected existing pipeline read', (tester) async {
    const summaryPath='$_detailA/recorded-stage-summary';
    final member={...activeMember,'permissions':['admissions.read']};
    final adapter=DirectoryAdapter((r)=>switch(r.path){
      membershipPath=>(200,[member]),
      _listA=>(200,[_summary()]),
      _detailA=>(200,_detail()),
      summaryPath=>(200,{'schoolId':schoolId,'pipelineId':_idA,'recordedCaseCount':3,
        'stages':[
          {'stageKey':'received','stageLabel':'Received','outcome':'OPEN','recordedCaseCount':2},
          {'stageKey':'review','stageLabel':'Staff review','outcome':'OPEN','recordedCaseCount':0},
          {'stageKey':'admitted','stageLabel':'Offer','outcome':'ADMITTED','recordedCaseCount':1},
        ]}),
      _=>(404,null),
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');h.next(r);
    }));
    await mount(tester,adapter);
    await open(tester,'Oak Grove');
    await tester.tap(find.text('Primary entry').hitTestable());await tester.pumpAndSettle();
    Future<void> press(String label,{double step=120}) async {
      final target=find.text(label);
      await tester.scrollUntilVisible(target,step,scrollable:find.byType(Scrollable).first);
      await tester.pump();
      expect(target.hitTestable(),findsOneWidget);
      await tester.tap(target.hitTestable());await tester.pumpAndSettle();
    }
    await press('Recorded admission stage summary');
    expect(adapter.requests.where((r)=>r.path==summaryPath),isEmpty);
    await press('Check current recorded stage counts');
    final exact=adapter.requests.where((r)=>r.path==summaryPath).single;
    expect(exact.method,'GET');expect(exact.queryParameters,isEmpty);
    expect(find.text('Total recorded cases: 3'),findsOneWidget);
    final known=find.text('Staff review');
    await tester.scrollUntilVisible(known,120,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    final row=find.ancestor(of:known,matching:find.byType(ListTile));
    expect(find.descendant(of:row,matching:find.text('0')),findsOneWidget);
    await press('Return to selected pipeline',step:-140);
    expect(find.text('Primary entry'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==summaryPath),hasLength(1));
    expect(adapter.requests.where((r)=>r.path.contains('/admission-cases')),isEmpty);
    expect(adapter.requests.every((r)=>r.method=='GET'),isTrue);
  });

  test('form publication binds exact current configure grant', () async {
    var allow = true;
    var revokeOnResponse = false;
    var malformed = false;
    final adapter = _Raw(
      (r) {
        if (r.path == membershipPath) {
          return jsonEncode([allow ? _a : _unrelated, _b]);
        }
        if (r.path != _formsA) return null;
        if (revokeOnResponse) allow = false;
        final wire = jsonEncode([_form()]);
        return malformed
            ? wire.replaceFirst(
                '"enabled":true',
                '"enabled":true,"enabled":false',
              )
            : wire;
      },
      (_) => (404, null),
    );
    await signIn(adapter);
    Future<List<StaffAdmissionFormPublication>> load(SchoolMembership school) =>
        directory.staffAdmissionFormPublication(school, cancel: CancelToken());

    await expectLater(load(b), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests, isEmpty);
    allow = false;
    await expectLater(load(a), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.map((r) => r.path), [membershipPath]);

    allow = true;
    final published = (await load(a)).single;
    expect(
      published,
      (title: _formTitle, key: 'synthetic-form', enabled: true, questionCount: 1),
    );
    expect(adapter.requests.skip(1).map((r) => (r.method, r.path)), [
      ('GET', membershipPath),
      ('GET', _formsA),
      ('GET', membershipPath),
    ]);
    malformed = true;
    await expectLater(load(a), failure(DirectoryFailureKind.invalidResponse));
    malformed = false;
    revokeOnResponse = true;
    await expectLater(load(a), failure(DirectoryFailureKind.forbidden));
  });

  testWidgets(
    'form inventory is explicit, redacted, and discarded on actual lifecycle',
    (tester) async {
      final adapter = _Raw(
        (r) => switch (r.path) {
          membershipPath => jsonEncode([_a, _b]),
          _formsA => jsonEncode([_form()]),
          _ => null,
        },
        (r) => switch (r.path) {
          _listA => (200, [_summary()]),
          _listB => (200, []),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      expect(adapter.requests.where((r) => r.path == _formsA), isEmpty);
      await tester.tap(find.text(_formAction));
      await tester.pumpAndSettle();
      expect(find.text(_formTitle), findsOneWidget);
      expect(
        find.textContaining('Published · 1 configured question'),
        findsOneWidget,
      );
      expect(find.text(_privateQuestion), findsNothing);
      expect(find.text(_privateGuidance), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Workspace hidden'), findsOneWidget);
      expect(find.text(_formTitle), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_formTitle), findsNothing);
      await open(tester, 'Cedar Creek');
      expect(find.text(_formAction), findsNothing);
      expect(adapter.requests.where((r) => r.path == _formsA), hasLength(1));
    },
  );

  test(
    'list links bind exact membership and epoch; effective server grants rechecked',
    () async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? _unrelated : _a, _b]),
          _listA => (200, [_summary()]),
          _detailA => (200, _detail()),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.staffAdmissionPipelines(
          SchoolMembership.fromJson(_unrelated),
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, isEmpty);
      final row = (await directory.staffAdmissionPipelines(
        a,
        cancel: CancelToken(),
      )).single;
      for (final school in [b, SchoolMembership.fromJson(_a)]) {
        await expectLater(
          directory.staffAdmissionPipeline(
            school,
            row.link,
            cancel: CancelToken(),
          ),
          denied,
        );
      }
      expect(adapter.requests.map((r) => r.path), [membershipPath, _listA]);
      final detail = await directory.staffAdmissionPipeline(
        a,
        row.link,
        cancel: CancelToken(),
      );
      expect(detail.stages.map((stage) => stage.label), [
        'Received',
        'Staff review',
        'Offer',
      ]);
      expect(detail.transitions.map((e) => (e.$1.label, e.$2.label)), [
        ('Received', 'Staff review'),
        ('Staff review', 'Offer'),
        ('Staff review', 'Received'),
      ]);
      final review = detail.stages[1];
      expect(detail.configuredNextStages(review).map(detail.stageLabel), [
        'Received',
        'Offer',
      ]);
      expect(detail.configuredNextStages(detail.stages.last), isEmpty);
      revoked = true;
      await expectLater(
        directory.staffAdmissionPipeline(a, row.link, cancel: CancelToken()),
        denied,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: false);
      await expectLater(
        directory.staffAdmissionPipeline(a, row.link, cancel: CancelToken()),
        denied,
      );
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _listA,
        membershipPath,
        _detailA,
        membershipPath,
      ]);
      expect(
        adapter.requests
            .where((r) => r.path != membershipPath)
            .every(
              (r) =>
                  r.method == 'GET' &&
                  !r.followRedirects &&
                  r.queryParameters.isEmpty &&
                  r.headers['Cache-Control'] == 'no-store',
            ),
        isTrue,
      );
    },
  );

  test(
    'rejects invalid graph, immutable summary mismatch, and extra private fields',
    () async {
      var response = _detail();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a]),
          _listA => (200, [_summary()]),
          _detailA => (200, response),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final row = (await directory.staffAdmissionPipelines(
        a,
        cancel: CancelToken(),
      )).single;
      for (final malformed in [
        {..._detail(), 'id': schoolId},
        {..._detail(), 'label': 'Unexpected label'},
        {..._detail(), 'applicantName': 'not a projection field'},
        {
          ..._detail(),
          'transitions': [_edge('received', 'other')],
        },
        {
          ..._detail(),
          'transitions': [_edge('received', 'received')],
        },
        {
          ..._detail(),
          'transitions': [
            _edge('received', 'review'),
            _edge('received', 'review'),
          ],
        },
        {
          ..._detail(),
          'transitions': [
            _edge('received', 'review'),
            _edge('review', 'received'),
          ],
        },
        {
          ..._detail(),
          'transitions': [
            _edge('received', 'admitted'),
            _edge('review', 'admitted'),
          ],
        },
        {
          ..._detail(),
          'transitions': [
            _edge('received', 'admitted'),
            _edge('admitted', 'review'),
          ],
        },
        {
          ..._detail(),
          'stages': [
            _stage('received', 'A', entry: true),
            _stage('received', 'B'),
            _stage('admitted', 'C', outcome: 'ADMITTED'),
          ],
        },
        {
          ..._detail(),
          'stages': [
            _stage('received', 'A', entry: true),
            _stage('review', 'B', entry: true),
            _stage('admitted', 'C', outcome: 'ADMITTED'),
          ],
        },
      ]) {
        response = malformed;
        await expectLater(
          directory.staffAdmissionPipeline(a, row.link, cancel: CancelToken()),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'all-escaped maximum catalogue fits; duplicate wire and cap fail closed',
    () async {
      String? raw;
      final adapter = _Raw(
        (r) => r.path == _listA || r.path == _detailA ? raw : null,
        (r) => switch (r.path) {
          membershipPath => (200, [_a]),
          _listA => (200, [_summary()]),
          _detailA => (200, _detail()),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final selected = (await directory.staffAdmissionPipelines(
        a,
        cancel: CancelToken(),
      )).single;
      raw = jsonEncode(
        _detail(),
      ).replaceFirst('"entryPoint":', r'"entry\u0050oint":false,"entryPoint":');
      await expectLater(
        directory.staffAdmissionPipeline(
          a,
          selected.link,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );

      String escape(String value) => value.codeUnits
          .map((c) => '\\u${c.toRadixString(16).padLeft(4, '0')}')
          .join();
      final maxWire =
          '[${List.generate(100, (i) {
            final id = '9855ed36-4095-4cbf-b374-${i.toString().padLeft(12, '0')}';
            return '{${_summary(id: id, label: '界' * 100).entries.map((entry) => '"${escape(entry.key)}":"${escape(entry.value! as String)}"').join(',')}}';
          }).join(',')}]';
      expect(maxWire.length, greaterThan(96 * 1024));
      raw = maxWire;
      expect(
        await directory.staffAdmissionPipelines(a, cancel: CancelToken()),
        hasLength(100),
      );

      for (final body in [
        '[${jsonEncode(_summary())},${jsonEncode(_summary())}]',
        '[${jsonEncode(_summary()).replaceFirst('"label":', r'"la\u0062el":"Earlier","label":')}]',
        '[]'.padRight(192 * 1024 + 1),
      ]) {
        raw = body;
        final caller = CancelToken();
        await expectLater(
          directory.staffAdmissionPipelines(a, cancel: caller),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(caller.isCancelled, isFalse);
      }
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
    },
  );

  testWidgets('configure-only staff read a workflow, not cases or creation', (
    tester,
  ) async {
    var revoked = false;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        membershipPath => (200, [revoked ? _unrelated : _a]),
        _listA => (200, [_summary()]),
        _detailA => (200, _detail()),
        _ => (404, null),
      },
    );
    await mount(tester, adapter);
    expect(adapter.requests.map((r) => r.path), [membershipPath]);
    await open(tester, 'Oak Grove');
    expect(find.text('Admissions cases'), findsNothing);
    expect(find.text('Create pipeline'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [
      membershipPath,
      membershipPath,
      _listA,
    ]);
    await tester.tap(find.text('Primary entry'));
    await tester.pumpAndSettle();
    expect(find.text('Starting stage · Outcome: Not decided'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('To Offer'),
      115,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('To Offer'), findsOneWidget);
    expect(find.text('To Received'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('No next stage in this workflow.'),
      115,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('No next stage in this workflow.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Refresh pipeline'),
      -120,
      scrollable: find.byType(Scrollable).first,
    );
    revoked = true;
    await tester.tap(find.text('Refresh pipeline').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Primary entry'), findsNothing);
    expect(adapter.requests.map((r) => r.path), [
      membershipPath,
      membershipPath,
      _listA,
      membershipPath,
      _detailA,
      membershipPath,
    ]);
  });

  testWidgets(
    'late former-school detail is discarded after leaving for the next school',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a, _b]),
          _listA => (200, [_summary()]),
          _detailA => pending.future,
          _listB => (
            200,
            [_summary(id: anotherSchoolId, label: 'Second school entry')],
          ),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.tap(find.text('Primary entry'));
      await tester.pump();
      for (var i = 0; i < 25 && adapter.requests.last.path != _detailA; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final held = adapter.requests.last;
      expect(held.path, _detailA);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      expect(held.cancelToken?.isCancelled, isTrue);
      await open(tester, 'Cedar Creek');
      expect(find.text('Second school entry'), findsOneWidget);
      pending.complete((200, _detail()));
      await tester.pumpAndSettle();
      expect(find.text('Received'), findsNothing);
      expect(find.text('Second school entry'), findsOneWidget);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith(_listB))
            .map((r) => r.path),
        [_listB],
      );
    },
  );
}
