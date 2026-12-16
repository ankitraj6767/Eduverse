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
