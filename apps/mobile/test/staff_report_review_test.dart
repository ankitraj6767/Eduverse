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
import 'package:material_ui/material_ui.dart' show AppLifecycleState, ListTile, Offset, Scrollable;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _tile = 'Assigned report review';
const _root = '/api/v1/schools/$schoolId';
const _cohorts = '$_root/assigned-report-review-cohorts';
const _year = '82de3719-2e7f-4cb4-9cd5-223d06f0b825';
const _term = '7891ab15-14b0-438d-b087-f68df2431e04';
const _classId = 'ac4d1519-7e67-452b-8d2b-7344320519d3';
const _learners =
    '$_cohorts/$_year/terms/$_term/classes/$_classId/existing-report-learners';
const _approve = 'reports.cards.approve';
const _publish = 'reports.cards.publish';

String _learner(int n) =>
    'dc72a4ad-2d28-415f-8d2a-${n.toString().padLeft(12, '0')}';
String _status(int n) =>
    '$_root/academic-years/$_year/terms/$_term/classes/$_classId/students/'
    '${_learner(n)}/report-review-status';

Map<String, Object?> _member(String grant) => {
  ...activeMember,
  'permissions': [grant],
};
const _scope = {
  'schoolId': schoolId,
  'yearId': _year,
  'termId': _term,
  'classId': _classId,
};
Map<String, Object?> _cohort() => {
  ..._scope,
  'cursor': '$_term~$_classId',
  'yearLabel': 'Synthetic year',
  'termLabel': 'Synthetic term',
  'classLabel': 'Example class',
  'section': 'B',
};
Map<String, Object?> _page(Iterable<int> ids) => {
  ..._scope,
  'learners': [
    for (final n in ids)
      {'studentId': _learner(n), 'displayName': 'Example learner $n'},
  ],
};
Map<String, Object?> _recorded(int n) => {
  ..._scope,
  'studentId': _learner(n),
  'cardId': 'bcb1254f-f9fb-430c-b34f-9d7a0424ae14',
  'currentDraftVersion': 4,
  'reviewRevision': 5,
  'approvedVersion': 3,
  'releasedVersion': null,
};

String _preflight(int n) => '${_status(n)}/preflight';

Map<String, Object?> _intentEvidence(
  int n,
  String intent, {
  bool matches = true,
}) => {
  ..._scope,
  'studentId': _learner(n),
  'cardId': _recorded(n)['cardId'],
  'currentDraftVersion': 4,
  'reviewRevision': 5,
  'intent': intent,
  'observedState': matches
      ? 'MATCHES_RECORDED_STATE'
      : 'DOES_NOT_MATCH_RECORDED_STATE',
};

String _draftPreview(int n) => '${_status(n)}/draft-preview';

Map<String, Object?> _draftEvidence(int n) => {
  ..._scope,
  'studentId': _learner(n),
  'cardId': _recorded(n)['cardId'],
  'currentDraftVersion': 4,
  'reviewRevision': 5,
  'content': {
    'templateLabel': 'Synthetic quarterly draft',
    'sections': [
      {'kind': 'EXAM_RESULTS', 'heading': 'Captured exam results'},
      {'kind': 'ATTENDANCE_SUMMARY', 'heading': 'Captured attendance'},
      {'kind': 'TEACHER_REMARKS', 'heading': 'Review remarks'},
    ],
    'exams': [
      {
        'examTitle': 'Synthetic exam',
        'subjectLabel': 'Synthetic subject',
        'status': 'SCORED',
        'points': 77.25,
        'maximumPoints': 100,
        'gradeLabel': 'Recorded grade',
      },
    ],
    'attendance': [
      {'status': 'PRESENT', 'recordedDays': 1},
    ],
    'teacherRemarks': 'Synthetic saved teacher remark',
    'principalRemarks': null,
  },
};

class _PrivateAdapter extends DirectoryAdapter {
  _PrivateAdapter(super.reply);
  bool validPrivate = true;
  bool privateMembership = false;
  String? raw;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path == membershipPath) {
      final response = await super.fetch(options, data, cancel);
      if (privateMembership) response.headers['cache-control'] = ['no-store'];
      return response;
    }
    requests.add(options);
    final (code, body) = await reply(options);
    return ResponseBody.fromString(
      raw ?? jsonEncode(body),
      code,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (validPrivate) 'cache-control': ['no-store'],
      },
    );
  }

  List<RequestOptions> get reviewRequests =>
      requests.where((r) => r.path != membershipPath).toList();
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(_PrivateAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> mount(WidgetTester tester, _PrivateAdapter adapter) async {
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
    await tester.tap(find.text(activeMember['displayName'] as String));
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, String label) async {
    final target = find.text(label).hitTestable();
    for (var step = 0; step < 35 && target.evaluate().isEmpty; step++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    expect(target, findsOneWidget, reason: 'Missing workspace action: $label');
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  const sourceAction = 'Check released attendance evidence';
  final attendanceSource =
      '$_root/academic-years/$_year/terms/$_term/students/'
      '${_learner(1)}/report-card/source-review';
  final attendanceReviewer = {
    ...activeMember,
    'permissions': [_publish, 'academics.manage', 'attendance.read'],
  };
  final releasedStatus = {..._recorded(1), 'releasedVersion': 2};
  const sourceWire = {
    'version': 2,
    'examSources': 'WITHDRAWN_REFERENCE',
    'attendanceSources': 'CAPTURED_ROWS_MATCH',
  };

  for (final scenario in ['verified', 'late role loss', 'different version']) {
    testWidgets('released attendance evidence is deliberate: $scenario', (
      tester,
    ) async {
      final pending = Completer<(int, Object?)>();
      var lost = false;
      final adapter = _PrivateAdapter((r) {
        if (r.path == attendanceSource) return pending.future;
        return switch (r.path) {
          membershipPath => (
            200,
            [
              lost
                  ? {
                      ...activeMember,
                      'permissions': [_publish, 'academics.manage'],
                    }
                  : attendanceReviewer,
            ],
          ),
          _cohorts => (200, [_cohort()]),
          _learners => (200, _page([1])),
          _ when r.path == _status(1) => (200, releasedStatus),
          _ => (404, null),
        };
      })..privateMembership = true;
      await mount(tester, adapter);
      await tapVisible(tester, _tile);
      await tapVisible(tester, 'Example class · B');
      await tapVisible(tester, 'Example learner 1');

      final action = find.text(sourceAction).hitTestable();
      for (var i = 0; i < 10 && action.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -130));
        await tester.pumpAndSettle();
      }
      expect(action, findsOneWidget);
      expect(adapter.requests.where((r) => r.path == attendanceSource), isEmpty);
      final before = adapter.requests.length;
      await tester.tap(action);
      for (var i = 0; i < 25 && adapter.requests.length < before + 2; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        attendanceSource,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'version': 2,
        'compareAttendance': 'true',
      });

      lost = scenario == 'late role loss';
      final mismatch = scenario == 'different version';
      pending.complete((200, {...sourceWire, 'version': mismatch ? 3 : 2}));
      await tester.pumpAndSettle();
      const match = 'The current recorded rows match the captured rows.';
      if (lost) {
        expect(find.text('Access no longer available'), findsOneWidget);
      } else if (mismatch) {
        expect(
          find.text('Released attendance evidence could not be checked'),
          findsOneWidget,
        );
      } else {
        expect(find.text(match), findsOneWidget);
        expect(
          find.text('Recorded release version 2 · Read only'),
          findsOneWidget,
        );
      }
      if (lost || mismatch) expect(find.text(match), findsNothing);
      expect(find.textContaining('Example learner 1'), findsNothing);
      expect(find.textContaining('WITHDRAWN_REFERENCE'), findsNothing);
      expect(find.textContaining('Recorded days'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        attendanceSource,
        if (!mismatch) membershipPath,
      ]);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  }

  const examAction = 'Check released exam evidence';
  const examRefresh = 'Check released exam evidence again';
  final examReviewer = {
    ...activeMember,
    'permissions': [
      _publish,
      'academics.manage',
      'exams.manage',
      'exams.marks.publish',
    ],
  };
  const examLabels = {
    'NOT_INCLUDED': 'Exam results are not included in this release.',
    'NO_CAPTURED_REFERENCES':
        'The included exam section has no captured references. This does not mean the term had no exams.',
    'UNAVAILABLE': 'The captured exam references could not be checked.',
    'WITHDRAWN_REFERENCE': 'At least one captured exam reference was withdrawn.',
    'NEWER_RELEASED_REFERENCE':
        'At least one captured exam reference has a newer released mark.',
    'CAPTURED_REFERENCES_DELIVERABLE':
        'The captured exam references passed this source-reference check.',
  };

  Future<void> openExamStatus(
    WidgetTester tester,
    _PrivateAdapter adapter,
  ) async {
    await mount(tester, adapter);
    await tapVisible(tester, _tile);
    await tapVisible(tester, 'Example class · B');
    await tapVisible(tester, 'Example learner 1');
  }

  testWidgets('exam-only reviewer explicitly checks exact released source markers', (
    tester,
  ) async {
    var marker = 'WITHDRAWN_REFERENCE';
    final adapter = _PrivateAdapter((r) {
      if (r.path == attendanceSource) {
        return (
          200,
          {
            'version': 2,
            'examSources': marker,
            'attendanceSources': marker == 'NOT_INCLUDED'
                ? 'NOT_INCLUDED'
                : 'NOT_VERSIONED',
          },
        );
      }
      return switch (r.path) {
        membershipPath => (200, [examReviewer]),
        _cohorts => (200, [_cohort()]),
        _learners => (200, _page([1])),
        _ when r.path == _status(1) => (200, releasedStatus),
        _ => (404, null),
      };
    })..privateMembership = true;
    await openExamStatus(tester, adapter);
    expect(find.text(sourceAction), findsNothing);
    expect(adapter.requests.where((r) => r.path == attendanceSource), isEmpty);
    final before = adapter.requests.length;
    await tapVisible(tester, examAction);
    expect(find.text(examLabels[marker]!), findsOneWidget);
    expect(
      find.text('Recorded release version 2 · Read only'),
      findsOneWidget,
    );
    expect(adapter.requests.skip(before).map((r) => r.path), [
      membershipPath,
      attendanceSource,
      membershipPath,
    ]);
    expect(adapter.requests[before + 1].queryParameters, {
      'version': 2,
      'compareAttendance': 'false',
    });
    for (final next in examLabels.keys.where((key) => key != 'WITHDRAWN_REFERENCE')) {
      marker = next;
      await tapVisible(tester, examRefresh);
      expect(find.text(examLabels[marker]!), findsOneWidget);
    }
    expect(find.textContaining('Example learner 1'), findsNothing);
    expect(find.textContaining('CAPTURED_REFERENCES_DELIVERABLE'), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == attendanceSource),
      hasLength(examLabels.length),
    );
    expect(
      adapter.requests.where((r) => r.path == attendanceSource).every(
        (r) => r.method == 'GET' &&
            r.queryParameters['compareAttendance'] == 'false' &&
            r.data == null &&
            !r.followRedirects,
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing exam publication grant provides no exam read action', (
    tester,
  ) async {
    final adapter = _PrivateAdapter((r) => switch (r.path) {
      membershipPath => (
        200,
        [
          {...activeMember, 'permissions': [_publish, 'academics.manage', 'exams.manage']},
        ],
      ),
      _cohorts => (200, [_cohort()]),
      _learners => (200, _page([1])),
      _ when r.path == _status(1) => (200, releasedStatus),
      _ => (404, null),
    })..privateMembership = true;
    await openExamStatus(tester, adapter);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text(examAction), findsNothing);
    expect(adapter.requests.where((r) => r.path == attendanceSource), isEmpty);
  });

  for (final scenario in [
    'different version',
    'unknown marker',
    'attendance comparison',
    'extra field',
    'duplicate key',
    'cacheable body',
    'late role loss',
  ]) {
    testWidgets('released exam source fails closed after $scenario', (tester) async {
      var lost = false;
      final pending = Completer<(int, Object?)>();
      final adapter = _PrivateAdapter((r) {
        if (r.path == attendanceSource) return pending.future;
        return switch (r.path) {
          membershipPath => (
            200,
            [
              lost
                  ? {...activeMember, 'permissions': [_publish, 'academics.manage', 'exams.manage']}
                  : examReviewer,
            ],
          ),
          _cohorts => (200, [_cohort()]),
          _learners => (200, _page([1])),
          _ when r.path == _status(1) => (200, releasedStatus),
          _ => (404, null),
        };
      })..privateMembership = true;
      await openExamStatus(tester, adapter);
      final action = find.text(examAction).hitTestable();
      for (var i = 0; i < 10 && action.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -130));
        await tester.pumpAndSettle();
      }
      expect(action, findsOneWidget);
      await tester.tap(action);
      for (var i = 0; i < 25 && !adapter.requests.any((r) => r.path == attendanceSource); i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final body = <String, Object>{
        'version': scenario == 'different version' ? 3 : 2,
        'examSources': scenario == 'unknown marker' ? 'OTHER' : 'WITHDRAWN_REFERENCE',
        'attendanceSources': scenario == 'attendance comparison'
            ? 'CAPTURED_ROWS_MATCH' : 'NOT_VERSIONED',
        if (scenario == 'extra field') 'learner': 'hidden learner',
      };
      if (scenario == 'duplicate key') {
        adapter.raw = '{"version":2,"examSources":"UNAVAILABLE",'
            '"examSources":"WITHDRAWN_REFERENCE","attendanceSources":"NOT_VERSIONED"}';
      }
      adapter.validPrivate = scenario != 'cacheable body';
      lost = scenario == 'late role loss';
      pending.complete((200, body));
      await tester.pumpAndSettle();
      expect(find.text(examLabels['WITHDRAWN_REFERENCE']!), findsNothing);
      expect(find.textContaining('hidden learner'), findsNothing);
      expect(
        find.text(lost
            ? 'Access no longer available'
            : 'Released exam evidence could not be checked'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == attendanceSource), hasLength(1));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    });
  }

  testWidgets('lock cancels exact released exam evidence without exposing late result', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    final adapter = _PrivateAdapter((r) {
      if (r.path == attendanceSource) return pending.future;
      return switch (r.path) {
        membershipPath => (200, [examReviewer]),
        _cohorts => (200, [_cohort()]),
        _learners => (200, _page([1])),
        _ when r.path == _status(1) => (200, releasedStatus),
        _ => (404, null),
      };
    })..privateMembership = true;
    await openExamStatus(tester, adapter);
    final action = find.text(examAction).hitTestable();
    for (var i = 0; i < 10 && action.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -130));
      await tester.pumpAndSettle();
    }
    await tester.tap(action);
    for (var i = 0; i < 25 && !adapter.requests.any((r) => r.path == attendanceSource); i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final read = adapter.requests.singleWhere((r) => r.path == attendanceSource);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(read.cancelToken?.isCancelled, isTrue);
    pending.complete((200, {
      'version': 2,
      'examSources': 'WITHDRAWN_REFERENCE',
      'attendanceSources': 'NOT_VERSIONED',
    }));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(examLabels['WITHDRAWN_REFERENCE']!), findsNothing);
    expect(adapter.requests.where((r) => r.path == attendanceSource), hasLength(1));
  });

  testWidgets('same report refresh cannot resurrect older published pointers', (
    tester,
  ) async {
    var firstStatus = {
      ..._recorded(1),
      'approvedVersion': 4,
      'releasedVersion': 4,
    };
    var responseStatus = 200;
    final adapter = _PrivateAdapter((r) {
      if (r.path == _status(1)) return (responseStatus, firstStatus);
      if (r.path == _status(2)) {
        return (
          200,
          {..._recorded(2), 'cardId': '423c6ab4-de21-4e03-97ba-738c56d16d1a'},
        );
      }
      if (r.path == _draftPreview(1)) {
        return (
          200,
          {..._draftEvidence(1), 'currentDraftVersion': 5, 'reviewRevision': 6},
        );
      }
      return switch (r.path) {
        membershipPath => (200, [_member(_approve)]),
        _cohorts => (200, [_cohort()]),
        _learners => (200, _page([1, 2])),
        _ => (404, null),
      };
    });
    Finder value(String title, String expected) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
      matching: find.text(expected),
    );
    void expectUnavailable() {
      expect(
        find.text('Report review status could not be loaded'),
        findsOneWidget,
      );
      expect(find.text('Current draft version'), findsNothing);
      expect(find.text('Released version'), findsNothing);
      expect(find.text('Preview saved draft'), findsNothing);
      expect(find.text('Check recorded approval state'), findsNothing);
    }

    await mount(tester, adapter);
    await tapVisible(tester, _tile);
    await tapVisible(tester, 'Example class · B');
    await tapVisible(tester, 'Example learner 1');
    expect(value('Released version', '4'), findsOneWidget);
    expect(find.text(sourceAction), findsNothing);

    // A new draft does not rewrite already recorded approval/publication.
    firstStatus = {...firstStatus, 'currentDraftVersion': 5};
    await tapVisible(tester, 'Refresh report review status');
    expect(value('Current draft version', '5'), findsOneWidget);
    expect(value('Released version', '4'), findsOneWidget);

    firstStatus = {...firstStatus, 'reviewRevision': 6, 'approvedVersion': 5};
    await tapVisible(tester, 'Refresh report review status');
    expect(value('Approved version', '5'), findsOneWidget);
    expect(value('Released version', '4'), findsOneWidget);
    final beforeWithdrawal = firstStatus;
    await tapVisible(tester, 'Preview saved draft');
    expect(find.text('Synthetic quarterly draft'), findsOneWidget);
    firstStatus = {
      ...firstStatus,
      'reviewRevision': 7,
      'releasedVersion': null,
    };
    final afterWithdrawal = firstStatus;
    await tapVisible(tester, 'Back to recorded report status');
    expect(value('Released version', 'Not recorded'), findsOneWidget);

    firstStatus = beforeWithdrawal;
    await tapVisible(tester, 'Refresh report review status');
    expectUnavailable();

    for (final response in [
      {...afterWithdrawal, 'releasedVersion': 4},
      {
        ...afterWithdrawal,
        'reviewRevision': 8,
        'currentDraftVersion': 4,
        'approvedVersion': 4,
      },
      {...afterWithdrawal, 'cardId': '01ed0b4f-f57d-4f1d-a400-99ea85d85b98'},
    ]) {
      firstStatus = response;
      await tapVisible(tester, 'Try again');
      expectUnavailable();
    }

    firstStatus = {
      ...afterWithdrawal,
      'reviewRevision': 8,
      'releasedVersion': 5,
    };
    await tapVisible(tester, 'Try again');
    expect(value('Released version', '5'), findsOneWidget);
    responseStatus = 403;
    await tapVisible(tester, 'Refresh report review status');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text('Released version'), findsNothing);
    await tapVisible(tester, 'Back to report learners');
    await tapVisible(tester, 'Example learner 2');
    expect(value('Current draft version', '4'), findsOneWidget);
    expect(value('Released version', 'Not recorded'), findsOneWidget);
    expect(
      adapter.reviewRequests.where((r) => r.path == _status(2)),
      hasLength(1),
    );
    expect(
      adapter.reviewRequests.where((r) => r.path == _draftPreview(1)),
      hasLength(1),
    );
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets(
    'assigned report review opens exact routes, pages and Back reread',
    (tester) async {
      final adapter = _PrivateAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_member(_approve)]),
          _cohorts => (200, [_cohort()]),
          _learners when r.queryParameters['after'] == _learner(15) => (
            200,
            _page([16]),
          ),
          _learners when r.queryParameters['after'] == null => (
            200,
            _page(List.generate(15, (i) => i + 1)),
          ),
          _ when r.path == _status(16) => (200, _recorded(16)),
          _ when r.path == _draftPreview(16) => (200, _draftEvidence(16)),
          _ when r.path == _preflight(16) => (
            200,
            _intentEvidence(16, 'APPROVE'),
          ),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      expect(adapter.reviewRequests, isEmpty);
      await tapVisible(tester, _tile);
      expect(adapter.reviewRequests.map((r) => r.path), [_cohorts]);
      await tapVisible(tester, 'Example class · B');
      expect(adapter.reviewRequests.map((r) => r.path), [_cohorts, _learners]);
      await tapVisible(tester, 'Next page');
      expect(adapter.reviewRequests.last.queryParameters, {
        'limit': 15,
        'after': _learner(15),
      });
      await tapVisible(tester, 'Example learner 16');
      expect(adapter.reviewRequests.last.path, _status(16));
      expect(find.text('Recorded report review status'), findsOneWidget);
      expect(find.text('Approved version'), findsOneWidget);
      expect(find.text(_learner(16)), findsNothing);
      expect(find.text('Publish'), findsNothing);
      expect(
        adapter.reviewRequests.where((r) => r.path.endsWith('/draft-preview')),
        isEmpty,
      );
      await tapVisible(tester, 'Preview saved draft');
      final previewRequest = adapter.reviewRequests.last;
      expect(previewRequest.path, _draftPreview(16));
      expect(
        previewRequest.headers,
        containsPair('X-Eduverse-Report-Card', _recorded(16)['cardId']),
      );
      expect(
        previewRequest.headers,
        containsPair('X-Eduverse-Report-Version', '4'),
      );
      expect(
        previewRequest.headers,
        containsPair('X-Eduverse-Review-Revision', '5'),
      );
      expect(
        previewRequest.headers.containsKey('X-Eduverse-Report-Review-Intent'),
        isFalse,
      );
      expect(find.text('Saved draft preview'), findsOneWidget);
      expect(find.text('Synthetic quarterly draft'), findsOneWidget);
      expect(find.textContaining('77.25 / 100'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Release'), findsNothing);
      await tapVisible(tester, 'Back to recorded report status');
      expect(adapter.reviewRequests.last.path, _status(16));

      expect(
        adapter.reviewRequests.where((r) => r.path.endsWith('/preflight')),
        isEmpty,
      );
      await tapVisible(tester, 'Check recorded approval state');
      expect(adapter.reviewRequests.last.path, _preflight(16));
      expect(
        adapter.reviewRequests.last.headers,
        containsPair('X-Eduverse-Report-Review-Intent', 'APPROVE'),
      );
      expect(
        adapter.reviewRequests.last.headers,
        containsPair('X-Eduverse-Report-Card', _recorded(16)['cardId']),
      );
      expect(
        adapter.reviewRequests.last.headers,
        containsPair('X-Eduverse-Report-Version', '4'),
      );
      expect(
        adapter.reviewRequests.last.headers,
        containsPair('X-Eduverse-Review-Revision', '5'),
      );
      expect(find.text('Recorded approval state'), findsOneWidget);
      expect(
        find.textContaining('This does not approve or release'),
        findsOneWidget,
      );
      expect(find.text('Check recorded release state'), findsNothing);
      await tapVisible(tester, 'Back to recorded report status');
      expect(adapter.reviewRequests.last.path, _status(16));
      await tapVisible(tester, 'Back to report learners');
      expect(adapter.reviewRequests.last.path, _learners);
      expect(
        adapter.reviewRequests.last.queryParameters['after'],
        _learner(15),
      );
      expect(find.text('Example learner 16'), findsOneWidget);
      await tapVisible(tester, 'Back to report cohorts');
      expect(adapter.reviewRequests.last.path, _cohorts);
      expect(
        adapter.reviewRequests.every(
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
    'explicit native reads bind canonical complete scope and fresh exact role',
    () async {
      var grant = _publish;
      var learnerPage = _page([1]);
      var recheck = _recorded(1);
      var code = 200;
      var intentPayload = _intentEvidence(1, 'RELEASE', matches: false);
      var intentCode = 200;
      final adapter = _PrivateAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_member(grant)]),
          _cohorts => (200, [_cohort()]),
          _learners => (200, learnerPage),
          _ when r.path == _status(1) => (code, recheck),
          _ when r.path == _preflight(1) => (intentCode, intentPayload),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final school = SchoolMembership.fromJson(_member(_publish));
      final added = SchoolMembership.fromJson(_member('reports.cards.draft'));
      expect(added.canReadStaffReportReview, isFalse);
      await expectLater(
        directory.staffReportReviewCohorts(added, cancel: CancelToken()),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, isEmpty);
      final cohorts = await directory.staffReportReviewCohorts(
        school,
        cancel: CancelToken(),
      );
      final cohort = cohorts.rows.single;
      final page = await directory.staffReportReviewLearners(
        school,
        cohort,
        cancel: CancelToken(),
      );
      learnerPage = {
        ..._page([1]),
        'classId': _learner(9),
      };
      await expectLater(
        directory.staffReportReviewLearners(
          school,
          cohort,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      learnerPage = _page([1, 1]);
      await expectLater(
        directory.staffReportReviewLearners(
          school,
          cohort,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      learnerPage = _page([1]);
      Future<StaffReportReviewObservation> read() =>
          directory.staffReportReviewStatus(
            school,
            cohort,
            page.rows.single,
            cancel: CancelToken(),
          );
      final observed = await read();
      expect(observed.pointers, (
        draft: 4,
        revision: 5,
        approved: 3,
        released: null,
      ));
      expect(observed.checkableIntents, [StaffReportReviewIntent.release]);
      Future<bool> check(StaffReportReviewIntent intent) =>
          directory.checkStaffReportReviewIntent(
            school,
            cohort,
            page.rows.single,
            observed,
            intent,
            cancel: CancelToken(),
          );
      await expectLater(
        check(StaffReportReviewIntent.approval),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(
        adapter.reviewRequests.where((r) => r.path == _preflight(1)),
        isEmpty,
      );
      expect(await check(StaffReportReviewIntent.release), isFalse);
      intentPayload = {...intentPayload, 'intent': 'APPROVE'};
      await expectLater(
        check(StaffReportReviewIntent.release),
        failure(DirectoryFailureKind.invalidResponse),
      );
      intentPayload = {
        ..._intentEvidence(1, 'RELEASE', matches: false),
        'reviewRevision': 6,
      };
      await expectLater(
        check(StaffReportReviewIntent.release),
        failure(DirectoryFailureKind.invalidResponse),
      );
      intentCode = 409;
      await expectLater(
        check(StaffReportReviewIntent.release),
        failure(DirectoryFailureKind.unavailable),
      );
      recheck = {...recheck, 'studentId': _learner(2)};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      recheck = _recorded(1);
      adapter.raw = jsonEncode(recheck).replaceFirst(
        '"approvedVersion":3',
        '"approvedVersion":1,"approvedVersion":3',
      );
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      adapter.raw = null;
      adapter.validPrivate = false;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      adapter.validPrivate = true;
      code = 206;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      code = 403;
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      final dispatched = adapter.reviewRequests.length;
      grant =
          _approve; // An unrelated newly held role cannot replace the visit's grant.
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      await expectLater(
        check(StaffReportReviewIntent.release),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.reviewRequests, hasLength(dispatched));
    },
  );

  testWidgets(
    'no stale report projection after denial or late protected read',
    (tester) async {
      Completer<(int, Object?)>? pending;
      var status = 200;
      final adapter = _PrivateAdapter((r) {
        if (r.path == _status(1)) {
          final wait = pending;
          if (wait != null) return wait.future;
          return (status, _recorded(1));
        }
        return switch (r.path) {
          membershipPath => (200, [_member(_publish)]),
          _cohorts => (200, [_cohort()]),
          _learners => (200, _page([1])),
          _ => (404, null),
        };
      });
      await mount(tester, adapter);
      await tapVisible(tester, _tile);
      await tapVisible(tester, 'Example class · B');
      await tapVisible(tester, 'Example learner 1');
      expect(find.text('Recorded report review status'), findsOneWidget);
      status = 403;
      await tapVisible(tester, 'Refresh report review status');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Approved version'), findsNothing);
      expect(find.text('Example learner 1'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      await tapVisible(tester, 'Back to report learners');
      pending = Completer<(int, Object?)>();
      await tester.tap(find.text('Example learner 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(adapter.reviewRequests.last.path, _status(1));
      session.suspendProtectedReads();
      await tester.pump();
      pending.complete((200, _recorded(1)));
      await tester.pumpAndSettle();
      expect(find.text('Approved version'), findsNothing);
      expect(find.text('Example learner 1'), findsNothing);
    },
  );

  testWidgets('literal intent denial and late result never retain evidence', (
    tester,
  ) async {
    var replyStatus = 200;
    Completer<(int, Object?)>? pending;
    final adapter = _PrivateAdapter((r) {
      if (r.path == _preflight(1)) {
        final wait = pending;
        if (wait != null) return wait.future;
        return (replyStatus, _intentEvidence(1, 'RELEASE', matches: false));
      }
      if (r.path == _status(1)) return (200, _recorded(1));
      return switch (r.path) {
        membershipPath => (200, [_member(_publish)]),
        _cohorts => (200, [_cohort()]),
        _learners => (200, _page([1])),
        _ => (404, null),
      };
    });
    await mount(tester, adapter);
    await tapVisible(tester, _tile);
    await tapVisible(tester, 'Example class · B');
    await tapVisible(tester, 'Example learner 1');
    expect(find.text('Check recorded approval state'), findsNothing);
    await tapVisible(tester, 'Check recorded release state');
    expect(find.text('Recorded release state'), findsOneWidget);
    expect(find.textContaining('does not match this check'), findsOneWidget);
    await tapVisible(tester, 'Back to recorded report status');
    replyStatus = 403;
    await tapVisible(tester, 'Check recorded release state');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.textContaining('does not match this check'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    await tapVisible(tester, 'Back to recorded report status');
    pending = Completer<(int, Object?)>();
    final check = find.text('Check recorded release state').hitTestable();
    for (var step = 0; step < 35 && check.evaluate().isEmpty; step++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    expect(check, findsOneWidget);
    await tester.tap(check);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(adapter.reviewRequests.last.path, _preflight(1));
    session.suspendProtectedReads();
    await tester.pump();
    pending.complete((200, _intentEvidence(1, 'RELEASE', matches: false)));
    await tester.pumpAndSettle();
    expect(find.text('Recorded release state'), findsNothing);
    expect(find.text('Example learner 1'), findsNothing);
    expect(
      adapter.reviewRequests.where((r) => r.path == _preflight(1)),
      hasLength(3),
    );
  });

  test(
    'immutable preview validates exact private scoped evidence and approve grant',
    () async {
      var grant = _approve;
      var supplied = _draftEvidence(1);
      var status = 200;
      final adapter = _PrivateAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_member(grant)]),
          _cohorts => (200, [_cohort()]),
          _learners => (200, _page([1])),
          _ when r.path == _status(1) => (200, _recorded(1)),
          _ when r.path == _draftPreview(1) => (status, supplied),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final school = SchoolMembership.fromJson(_member(_approve));
      final cohorts = await directory.staffReportReviewCohorts(
        school,
        cancel: CancelToken(),
      );
      final cohort = cohorts.rows.single;
      final learners = await directory.staffReportReviewLearners(
        school,
        cohort,
        cancel: CancelToken(),
      );
      final learner = learners.rows.single;
      final selected = await directory.staffReportReviewStatus(
        school,
        cohort,
        learner,
        cancel: CancelToken(),
      );
      Future<StaffDraftPreview> read() => directory.staffReportDraftPreview(
        school,
        cohort,
        learner,
        selected,
        cancel: CancelToken(),
      );
      final data = await read();
      expect(data.exams.single.points, '77.25');
      expect(data.attendance.single.recordedDays, 1);
      expect(data.teacherRemarks, 'Synthetic saved teacher remark');
      supplied = {..._draftEvidence(1), 'reviewRevision': 6};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      supplied = {..._draftEvidence(1), 'studentId': _learner(2)};
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      supplied = _draftEvidence(1);
      (supplied['content'] as Map<String, Object?>)['exams'] = List.generate(
        101,
        (_) =>
            ((_draftEvidence(1)['content'] as Map<String, Object?>)['exams']
                    as List)
                .single,
      );
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      supplied = _draftEvidence(1);
      (supplied['content'] as Map<String, Object?>)['authorEmail'] =
          'synthetic@example.test';
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      supplied = _draftEvidence(1);
      adapter.validPrivate = false;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      adapter.validPrivate = true;
      status = 409;
      await expectLater(read(), failure(DirectoryFailureKind.unavailable));
      final before = adapter.reviewRequests.length;
      grant = _publish;
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      expect(adapter.reviewRequests, hasLength(before));
    },
  );

  testWidgets(
    'denied and late private preview never retains captured content',
    (tester) async {
      Completer<(int, Object?)>? pending;
      var previewStatus = 200;
      final adapter = _PrivateAdapter((r) {
        if (r.path == _draftPreview(1)) {
          final wait = pending;
          if (wait != null) return wait.future;
          return (previewStatus, _draftEvidence(1));
        }
        if (r.path == _status(1)) return (200, _recorded(1));
        return switch (r.path) {
          membershipPath => (200, [_member(_approve)]),
          _cohorts => (200, [_cohort()]),
          _learners => (200, _page([1])),
          _ => (404, null),
        };
      });
      await mount(tester, adapter);
      await tapVisible(tester, _tile);
      await tapVisible(tester, 'Example class · B');
      await tapVisible(tester, 'Example learner 1');
      await tapVisible(tester, 'Preview saved draft');
      expect(find.text('Synthetic quarterly draft'), findsOneWidget);
      await tapVisible(tester, 'Back to recorded report status');
      previewStatus = 403;
      await tapVisible(tester, 'Preview saved draft');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Synthetic quarterly draft'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      await tapVisible(tester, 'Back to recorded report status');
      final wait = pending = Completer<(int, Object?)>();
      final preview = find.text('Preview saved draft').hitTestable();
      for (var step = 0; step < 35 && preview.evaluate().isEmpty; step++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
        await tester.pumpAndSettle();
      }
      expect(preview, findsOneWidget);
      await tester.tap(preview);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(adapter.reviewRequests.last.path, _draftPreview(1));
      session.suspendProtectedReads();
      await tester.pump();
      wait.complete((200, _draftEvidence(1)));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic quarterly draft'), findsNothing);
      expect(find.text('Example learner 1'), findsNothing);
      expect(
        adapter.reviewRequests.where((r) => r.path == _draftPreview(1)),
        hasLength(3),
      );
    },
  );
  final schedulePath =
      '$_root/academic-years/$_year/terms/$_term/students/'
      '${_learner(1)}/report-card/schedule';
  const scheduleWire = {
    'scheduleRevision': 1,
    'cardVersion': 3,
    'publishAt': '2027-01-03T12:00:00Z',
    'state': 'PENDING',
    'processedAt': null,
  };

  for (final scenario in [
    'pending', 'terminal', 'disabled', 'malformed', 'late loss', 'cache',
  ]) {
    test('exact read-only publication schedule: $scenario', () async {
      var grant = _publish;
      late _PrivateAdapter adapter;
      adapter = _PrivateAdapter((r) {
        if (r.path == '$schedulePath/availability') {
          return scenario == 'disabled' ? (404, null) : (200, {'enabled': true});
        }
        if (r.path == schedulePath) {
          if (scenario == 'late loss') grant = _approve;
          if (scenario == 'cache') adapter.validPrivate = false;
          if (scenario == 'malformed') {
            return (200, {...scheduleWire, 'publishAt': '2027-02-31T12:00:00Z'});
          }
          if (scenario == 'terminal') {
            return (200, {
              ...scheduleWire, 'scheduleRevision': 2, 'state': 'BLOCKED',
              'processedAt': '2027-01-03T12:00:01Z',
            });
          }
          return (200, scheduleWire);
        }
        return switch (r.path) {
          membershipPath => (200, [_member(grant)]),
          _cohorts => (200, [_cohort()]),
          _learners => (200, _page([1])),
          _ when r.path == _status(1) => (200, _recorded(1)),
          _ => (404, null),
        };
      })..privateMembership = true;
      await signIn(adapter);
      final school = SchoolMembership.fromJson(_member(_publish));
      final cohort = (await directory.staffReportReviewCohorts(
        school, cancel: CancelToken(),
      )).rows.single;
      final learner = (await directory.staffReportReviewLearners(
        school, cohort, cancel: CancelToken(),
      )).rows.single;
      final selected = await directory.staffReportReviewStatus(
        school, cohort, learner, cancel: CancelToken(),
      );
      expect(selected.canCheckSchedule, isTrue);
      expect(adapter.reviewRequests.where((r) => r.path.startsWith(schedulePath)), isEmpty);
      final request = directory.checkStaffReportSchedule(
        school, cohort, learner, selected, cancel: CancelToken(),
      );
      if (scenario == 'pending' || scenario == 'terminal') {
        final result = await request;
        expect(result.cardVersion, 3);
        expect(result.publishAt, DateTime.utc(2027, 1, 3, 12));
        expect(result.state, scenario == 'pending'
            ? StaffReportScheduleState.pending : StaffReportScheduleState.blocked);
        expect(result.processedAt, scenario == 'pending'
            ? null : DateTime.utc(2027, 1, 3, 12, 0, 1));
      } else {
        await expectLater(request, failure(DirectoryFailureKind.unavailable));
      }
      final exact = adapter.reviewRequests.where((r) => r.path.startsWith(schedulePath)).toList();
      expect(exact.map((r) => r.path), [
        '$schedulePath/availability', if (scenario != 'disabled') schedulePath,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(exact.every((r) => r.queryParameters.isEmpty && !r.followRedirects), isTrue);
    });
  }

  testWidgets('publication schedule is deliberate and late lock hides it', (tester) async {
    final pending = Completer<(int, Object?)>();
    final adapter = _PrivateAdapter((r) {
      if (r.path == '$schedulePath/availability') return (200, {'enabled': true});
      if (r.path == schedulePath) return pending.future;
      return switch (r.path) {
        membershipPath => (200, [_member(_publish)]),
        _cohorts => (200, [_cohort()]),
        _learners => (200, _page([1])),
        _ when r.path == _status(1) => (200, _recorded(1)),
        _ => (404, null),
      };
    })..privateMembership = true;
    await mount(tester, adapter);
    await tapVisible(tester, _tile);
    await tapVisible(tester, 'Example class · B');
    await tapVisible(tester, 'Example learner 1');
    expect(adapter.reviewRequests.where((r) => r.path.startsWith(schedulePath)), isEmpty);
    final action = find.text('Check recorded publication schedule').hitTestable();
    for (var i = 0; i < 35 && action.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    expect(action, findsOneWidget);
    await tester.tap(action);
    for (var i = 0; i < 40 && adapter.reviewRequests.where((r) => r.path == schedulePath).isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(adapter.reviewRequests.last.path, schedulePath);
    session.suspendProtectedReads();
    await tester.pump();
    pending.complete((200, scheduleWire));
    await tester.pumpAndSettle();
    expect(find.text('Scheduled card version'), findsNothing);
    expect(find.text('Example learner 1'), findsNothing);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

}
