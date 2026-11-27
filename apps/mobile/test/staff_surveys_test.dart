import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _respond = 'surveys.respond';
final _member = {
  ...activeMember,
  'permissions': [_respond],
};
const _cap = '/api/v1/schools/$schoolId/staff-surveys/capabilities';
const _root = '/api/v1/schools/$schoolId/my-staff-surveys';
const _title = 'Synthetic staff work survey';
const _privacy =
    'Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const _prompt = 'Which time suits the training session?';
const _secondPrompt = 'Which venue works best?';
const _privatePick = 'Midweek';
String _id(int n) => 'f32d7d10-cc8e-4bc0-9e70-${n.toString().padLeft(12, '0')}';
String _detail(int n) => '$_root/${_id(n)}';
final _submit = '${_detail(1)}/responses';

Map<String, Object?> _flags({bool respond = true}) => {
  'canManage': true,
  'canRespond': respond,
  'canReadResults': true,
  'privacyNotice': _privacy,
  'authorGuidance': 'Ask about school work only.',
};

Map<String, Object?> _invite(int n) => {
  'id': _id(n),
  'title': n == 1 ? _title : 'Synthetic survey $n',
};

List<Map<String, Object?>> _questions({bool reorder = false}) => [
  {
    'prompt': _prompt,
    'choices': reorder ? ['Weekend', _privatePick] : [_privatePick, 'Weekend'],
  },
  {
    'prompt': _secondPrompt,
    'choices': ['Main hall', 'Library', 'Lab'],
  },
];

Map<String, Object?> _ballot(
  int n, {
  bool open = true,
  bool submitted = false,
  bool reorder = false,
}) => {
  ..._invite(n),
  'state': open ? 'OPEN' : 'CLOSED',
  'submitted': submitted,
  'questions': open ? _questions(reorder: reorder) : [],
  'privacyNotice': _privacy,
};

(int, Object?) _standard(RequestOptions request) => switch (request.path) {
  membershipPath => (200, [_member]),
  _cap => (200, _flags()),
  _root => (200, [_invite(1)]),
  _ when request.path == _detail(1) => (200, _ballot(1)),
  _ when request.path == _submit && request.method == 'POST' => (
    201,
    {'submitted': true},
  ),
  _ => (404, null),
};

Matcher _issue(StaffSurveyWriteIssue expected) => throwsA(
  isA<StaffSurveyWriteFailure>().having(
    (error) => error.issue,
    'issue',
    expected,
  ),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final denied = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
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

  Future<StaffSurveyBallot> ballot(DirectoryAdapter adapter) async {
    await signIn(adapter);
    final offer = (await directory.staffSurveyInvitations(
      school,
    )).invitations.single;
    return directory.staffSurveyBallot(school, offer);
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      155,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool enter = true,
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
    if (enter) {
      await tap(tester, 'Staff surveys');
      await tap(tester, _title);
    }
  }

  Future<void> choose(WidgetTester tester) async {
    await tap(tester, _privatePick);
    await tap(tester, 'Lab');
    await tap(tester, 'Review ballot');
  }

  test(
    'local respondent and fresh capability are independent of admin/results',
    () async {
      var allowed = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (200, _flags(respond: allowed)) : _standard(r),
      );
      await signIn(adapter);
      for (final permissions in [
        <String>[],
        ['surveys.manage'],
        ['surveys.results.read'],
        ['students.read'],
      ]) {
        await expectLater(
          directory.staffSurveyInvitations(
            SchoolMembership.fromJson({..._member, 'permissions': permissions}),
          ),
          denied,
        );
      }
      expect(adapter.requests, isEmpty);
      await expectLater(directory.staffSurveyInvitations(school), denied);
      expect(adapter.requests.map((r) => r.path), [_cap]);
      allowed = true;
      final invited = (await directory.staffSurveyInvitations(
        school,
      )).invitations.single;
      allowed = false;
      await expectLater(directory.staffSurveyBallot(school, invited), denied);
      expect(adapter.requests.where((r) => r.path == _detail(1)), isEmpty);
    },
  );

  test(
    'bounded exact tenant page and ballot identity; no author or results routes',
    () async {
      var wrong = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _root => (
            200,
            r.queryParameters.containsKey('after')
                ? [_invite(51)]
                : List.generate(50, (i) => _invite(i + 1)),
          ),
          _ when r.path == _detail(51) => (
            200,
            wrong ? _ballot(52) : _ballot(51),
          ),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final first = await directory.staffSurveyInvitations(school);
      final second = await directory.staffSurveyInvitations(
        school,
        after: first.next,
      );
      expect(second.next, isNull);
      expect(second.invitations.single.title, 'Synthetic survey 51');
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _id(50),
      });
      final invited = second.invitations.single;
      expect(
        (await directory.staffSurveyBallot(school, invited)).questions.length,
        2,
      );
      wrong = true;
      await expectLater(directory.staffSurveyBallot(school, invited), invalid);
      final before = adapter.requests.length;
      await expectLater(
        directory.staffSurveyBallot(
          SchoolMembership.fromJson({
            ...otherMember,
            'permissions': [_respond],
          }),
          invited,
        ),
        denied,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(directory.staffSurveyBallot(school, invited), denied);
      expect(adapter.requests.length, before);
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      expect(adapter.requests.map((r) => r.path).toSet(), {
        _cap,
        _root,
        _detail(51),
      });
    },
  );

  test(
    'malformed questions, anonymity claims and answer/actor payloads fail closed',
    () async {
      Map<String, Object?> payload = _ballot(1);
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1) ? (200, payload) : _standard(r),
      );
      await signIn(adapter);
      final offer = (await directory.staffSurveyInvitations(
        school,
      )).invitations.single;
      for (final changes in <Map<String, Object?>>[
        {'privacyNotice': 'This survey is anonymous.'},
        {'privacyNotice': 'Not confidential, not anonymous.'},
        {'questions': []},
        {
          'questions': [
            {
              'prompt': 'Prompt',
              'choices': ['Same', 'same'],
            },
          ],
        },
        {
          'questions': [
            {
              'prompt': 'Prompt',
              'choices': ['One', 'Two'],
              'answer': 0,
            },
          ],
        },
        {
          'questions': [
            {
              'prompt': 'Prompt\u202E',
              'choices': ['One', 'Two'],
            },
          ],
        },
        {
          'questions': [
            {
              'prompt': 'Prompt',
              'choices': ['One'],
            },
          ],
        },
        {'state': 'DRAFT'},
        {'state': 'CLOSED'},
        {'submitted': 'true'},
        {
          'selectedAnswers': [0, 2],
        },
        {'staffName': 'Synthetic hidden name'},
      ]) {
        payload = {..._ballot(1), ...changes};
        await expectLater(directory.staffSurveyBallot(school, offer), invalid);
      }
      payload = _ballot(1, submitted: true);
      final submitted = await directory.staffSurveyBallot(school, offer);
      expect(submitted.submitted, isTrue);
      expect(submitted.questions, isEmpty);
      expect(ReviewedStaffSurveyBallot.review(submitted, [0, 2]), isNull);
      payload = _ballot(1, open: false);
      final closed = await directory.staffSurveyBallot(school, offer);
      expect(closed.open, isFalse);
      expect(closed.questions, isEmpty);
    },
  );

  test(
    'complete reviewed choices must match exact frozen question and option order',
    () async {
      var reorder = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _detail(1)
            ? (200, _ballot(1, reorder: reorder))
            : _standard(r),
      );
      final form = await ballot(adapter);
      for (final picks in [
        <int>[],
        [0],
        [0, 3],
        [-1, 0],
        [1, 0, 2],
      ]) {
        expect(ReviewedStaffSurveyBallot.review(form, picks), isNull);
      }
      final given = [0, 2];
      final reviewed = ReviewedStaffSurveyBallot.review(form, given)!;
      given[0] = 1;
      expect(reviewed.picks, [0, 2]);
      expect(() => reviewed.picks[0] = 1, throwsUnsupportedError);
      reorder = true;
      await expectLater(
        directory.submitReviewedStaffSurvey(
          school,
          reviewed,
          cancel: CancelToken(),
        ),
        _issue(StaffSurveyWriteIssue.stale),
      );
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  test('only one identical retry after exact current ballot check', () async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _submit ? (503, null) : _standard(r),
    );
    final form = await ballot(adapter);
    final reviewed = ReviewedStaffSurveyBallot.review(form, [1, 2])!;
    expect(
      (await directory.checkStaffSurveySubmission(school, reviewed)).retry,
      isNull,
    );
    await expectLater(
      directory.submitReviewedStaffSurvey(
        school,
        reviewed,
        cancel: CancelToken(),
      ),
      _issue(StaffSurveyWriteIssue.unconfirmed),
    );
    final retry = (await directory.checkStaffSurveySubmission(
      school,
      reviewed,
    )).retry!;
    await expectLater(
      directory.retryReviewedStaffSurvey(school, retry, cancel: CancelToken()),
      _issue(StaffSurveyWriteIssue.unconfirmed),
    );
    expect(
      (await directory.checkStaffSurveySubmission(school, reviewed)).retry,
      isNull,
    );
    await expectLater(
      directory.retryReviewedStaffSurvey(school, retry, cancel: CancelToken()),
      _issue(StaffSurveyWriteIssue.denied),
    );
    final sent = adapter.requests.where((r) => r.method == 'POST').toList();
    expect(sent, hasLength(2));
    expect(jsonEncode(sent.first.data), jsonEncode(sent.last.data));
    final wire = sent.last.data as Map;
    expect(wire.keys.toSet(), {'operationId', 'picks'});
    expect(wire['picks'], [1, 2]);
    expect(
      wire['operationId'],
      matches(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      ),
    );
  });

  test(
    'observed closure invalidates previous retry proofs permanently',
    () async {
      var open = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _detail(1) => (200, _ballot(1, open: open)),
          _ when r.path == _submit => (503, null),
          _ => _standard(r),
        },
      );
      final form = await ballot(adapter);
      final review = ReviewedStaffSurveyBallot.review(form, [1, 2])!;
      await expectLater(
        directory.submitReviewedStaffSurvey(
          school,
          review,
          cancel: CancelToken(),
        ),
        _issue(StaffSurveyWriteIssue.unconfirmed),
      );
      final retry = (await directory.checkStaffSurveySubmission(
        school,
        review,
      )).retry!;
      open = false;
      final closed = await directory.checkStaffSurveySubmission(school, review);
      expect(closed.open, isFalse);
      expect(closed.retry, isNull);
      open =
          true; // Even a contradictory later response cannot revive the review.
      expect(
        (await directory.checkStaffSurveySubmission(school, review)).retry,
        isNull,
      );
      await expectLater(
        directory.retryReviewedStaffSurvey(
          school,
          retry,
          cancel: CancelToken(),
        ),
        _issue(StaffSurveyWriteIssue.denied),
      );
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );

  testWidgets(
    'disclosure before review, explicit confirmation, and no choices after submission',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      expect(find.text(_privacy), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await choose(tester);
      expect(find.text('Review your choices'), findsOneWidget);
      expect(find.text(_privacy), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tap(tester, 'Submit confidential ballot');
      expect(find.text('Response submitted'), findsOneWidget);
      expect(find.textContaining(_privatePick), findsNothing);
      expect(find.text(_prompt), findsNothing);
      expect(find.text(_secondPrompt), findsNothing);
      final write = adapter.requests.where((r) => r.method == 'POST').single;
      expect(write.path, _submit);
      expect((write.data as Map)['picks'], [0, 2]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'submitted bit on fresh exact check suppresses retry and hides choices',
    (tester) async {
      var attempted = false;
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'POST') {
          attempted = true;
          return (503, null);
        }
        if (attempted && r.path == _detail(1)) {
          return (200, _ballot(1, open: false, submitted: true));
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await choose(tester);
      await tap(tester, 'Submit confidential ballot');
      expect(find.text('Retry original ballot'), findsNothing);
      await tester.tap(find.text('Check my ballot status'));
      await tester.pumpAndSettle();
      expect(find.text('Response submitted'), findsOneWidget);
      expect(find.textContaining(_privatePick), findsNothing);
      expect(find.text('Review unchanged choices'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );

  testWidgets(
    'open unsubmitted check permits only separate explicit original retry',
    (tester) async {
      var posts = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++posts == 1 ? (503, null) : (200, {'submitted': true}))
            : _standard(r),
      );
      await open(tester, adapter);
      await choose(tester);
      await tap(tester, 'Submit confidential ballot');
      await tester.tap(find.text('Check my ballot status'));
      await tester.pumpAndSettle();
      expect(adapter.requests.last.path, _detail(1));
      expect(adapter.requests.last.method, 'GET');
      expect(find.textContaining(_privatePick), findsNothing);
      await tester.tap(find.text('Review unchanged choices'));
      await tester.pumpAndSettle();
      expect(posts, 1);
      await tap(tester, 'Retry original ballot');
      final sent = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(sent, hasLength(2));
      expect(sent.first.data, sent.last.data);
      expect(find.text('Response submitted'), findsOneWidget);
      expect(find.textContaining(_privatePick), findsNothing);
    },
  );

  testWidgets(
    'lifecycle clears private response during pending write and after resume',
    (tester) async {
      final gate = Completer<(int, Object?)>();
      final sent = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'POST') {
          sent.complete();
          return gate.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await choose(tester);
      await tap(tester, 'Submit confidential ballot', settle: false);
      await tester.pump();
      for (var i = 0; i < 35 && !sent.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(sent.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      gate.complete((201, {'submitted': true}));
      await tester.pump();
      expect(find.text('Response submitted'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.textContaining(_privatePick), findsNothing);
      expect(find.text('Retry original ballot'), findsNothing);
    },
  );
}
