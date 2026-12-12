import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextFormField;

import 'class_roster_test.dart' show member;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _manage = 'surveys.manage';
const _root = '/api/v1/schools/$schoolId/staff-surveys';
const _caps = '$_root/capabilities';
const _draftId = 'ca02400c-7a20-41a0-8dc1-88ac07076902';
const _openId = 'ca02400c-7a20-41a0-8dc1-88ac07076903';
const _exact = '$_root/$_draftId';
const _title = 'Synthetic staff survey';
const _newTitle = 'Synthetic revised survey';
const _guide =
    'Ask about school work only. Do not include personal information.';
const _privacy =
    'Confidential, not anonymous. Combined results are separately protected.';
const _oldQuestions = [
  {
    'prompt': 'Where should the schedule be posted?',
    'choices': ['Portal', 'Notice board'],
  },
  {
    'prompt': 'When should it refresh?',
    'choices': ['Morning', 'Afternoon'],
  },
];
const _newQuestions = [
  (prompt: 'When should it refresh?', choices: ['Afternoon', 'Morning']),
  (
    prompt: 'Where should the schedule be posted?',
    choices: ['Notice board', 'Portal'],
  ),
];
final _editedQuestionBody = [
  for (final q in _newQuestions) {'prompt': q.prompt, 'choices': q.choices},
];
final _manageMember = {
  ...member,
  'permissions': [_manage],
};
final _school = SchoolMembership.fromJson(_manageMember);

class _SurveyAuthorWire extends DirectoryAdapter {
  _SurveyAuthorWire() : super((_) => (404, null));
  bool manager = true, capable = true, wrote = false, loseResponse = false;
  bool rangeReceipt = false, rangeRead = false, reorderAfter = false;
  bool revokeAfter = false, interruptWithoutChange = false, cached = false;
  bool changedScope = false;
  String state = 'DRAFT';
  int revision = 3;
  String title = _title;
  List<Object?> questions = _oldQuestions;

  Iterable<RequestOptions> get writes =>
      requests.where((r) => r.method != 'GET');

  ResponseBody answer(
    Object? value, {
    int status = 200,
    bool ranged = false,
    bool noCacheProof = false,
  }) => ResponseBody.fromString(
    jsonEncode(value),
    status,
    headers: {
      'content-type': ['application/json'],
      if (!noCacheProof) 'cache-control': ['no-store'],
      if (ranged) 'content-range': ['bytes 0-20/200'],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    if (request.path == membershipPath) {
      return answer([
        {
          ..._manageMember,
          'permissions': [if (manager) _manage],
        },
      ]);
    }
    if (request.path == _caps && request.method == 'GET') {
      return answer({
        'canManage': capable,
        'canRespond': false,
        'canReadResults': false,
        'privacyNotice': _privacy,
        'authorGuidance': _guide,
      });
    }
    if (request.path == _root && request.method == 'GET') {
      return answer([
        {'id': _draftId, 'title': title, 'state': state, 'revision': revision},
        {
          'id': _openId,
          'title': 'Already open',
          'state': 'OPEN',
          'revision': 9,
        },
      ]);
    }
    if (request.path == _exact && request.method == 'GET') {
      if (wrote && revokeAfter) manager = false;
      return answer(
        {
          'id': changedScope ? _openId : _draftId,
          'title': title,
          'state': state,
          'revision': revision,
          'questions': wrote && reorderAfter
              ? questions.reversed.toList()
              : questions,
        },
        ranged: rangeRead,
        noCacheProof: cached,
      );
    }
    if (request.path == _exact && request.method == 'PUT') {
      final body = request.data as Map<String, Object?>;
      if (body['expectedRevision'] != revision || state != 'DRAFT') {
        return answer({}, status: 409);
      }
      if (interruptWithoutChange) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Synthetic unsure dispatch',
        );
      }
      wrote = true;
      title = body['title']! as String;
      questions = body['questions']! as List<Object?>;
      revision++;
      if (loseResponse) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Synthetic lost reply',
        );
      }
      return answer({
        'id': _draftId,
        'state': state,
        'revision': revision,
      }, ranged: rangeReceipt);
    }
    return answer({}, status: 404);
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _SurveyAuthorWire wire;
  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
    wire = _SurveyAuthorWire();
    dio.httpClientAdapter = wire;
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<StaffSurveyDraftDefinition> openDraft() async {
    final list = await directory.staffSurveyDraftsForEdit(
      _school,
      cancel: CancelToken(),
    );
    expect(list.drafts.single.title, _title);
    return directory.openStaffSurveyDraftEditor(
      _school,
      list.drafts.single,
      cancel: CancelToken(),
    );
  }

  Future<StaffSurveyDraftEditReview> reviewed() async =>
      directory.reviewStaffSurveyDraftEdit(
        _school,
        await openDraft(),
        _newTitle,
        _newQuestions,
      );

  test(
    'manager reviews explicit ordered changes then one exact conditional PUT',
    () async {
      await signIn();
      final review = await reviewed();
      expect(review.questions.first.prompt, _newQuestions.first.prompt);
      expect(review.guidance, _guide);
      expect(wire.writes, isEmpty);
      expect(
        await directory.saveReviewedStaffSurveyDraftEdit(
          _school,
          review,
          cancel: CancelToken(),
        ),
        StaffSurveyDraftEditResult.recorded,
      );
      final sent = wire.writes.single;
      expect(sent.method, 'PUT');
      expect(sent.path, _exact);
      expect(sent.data, {
        'title': _newTitle,
        'questions': _editedQuestionBody,
        'expectedRevision': 3,
      });
      expect(sent.followRedirects, isFalse);
      expect(
        wire.requests.where((r) => r.path == _exact && r.method == 'GET'),
        hasLength(3),
      );
      expect(
        wire.requests.where(
          (r) =>
              r.path.contains('my-staff-surveys') ||
              r.path.endsWith('/results') ||
              r.path.endsWith('/state'),
        ),
        isEmpty,
      );
      expect(
        await directory.saveReviewedStaffSurveyDraftEdit(
          _school,
          review,
          cancel: CancelToken(),
        ),
        StaffSurveyDraftEditResult.uncertain,
      );
      expect(wire.writes, hasLength(1));
    },
  );

  test(
    'invalid control, duplicate options, unchanged draft and excessive field counts are local failures',
    () async {
      await signIn();
      final saved = await openDraft();
      final before = wire.requests.length;
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      expect(
        () => directory.reviewStaffSurveyDraftEdit(
          _school,
          saved,
          '\u0000',
          _newQuestions,
        ),
        invalid,
      );
      expect(
        () => directory.reviewStaffSurveyDraftEdit(_school, saved, _newTitle, [
          (prompt: 'Question', choices: ['a', 'A']),
        ]),
        invalid,
      );
      expect(
        () => directory.reviewStaffSurveyDraftEdit(_school, saved, _title, [
          for (final q in saved.questions)
            (prompt: q.prompt, choices: q.choices),
        ]),
        invalid,
      );
      expect(
        () => directory.reviewStaffSurveyDraftEdit(_school, saved, _newTitle, [
          (prompt: 'Question', choices: List.generate(6, (i) => 'Choice $i')),
        ]),
        invalid,
      );
      expect(wire.requests, hasLength(before));
      expect(wire.writes, isEmpty);
    },
  );

  for (final change in [
    'published',
    'revision',
    'definition',
    'foreign',
    'range',
    'cache',
    'grant',
    'relock',
  ]) {
    test('$change after review does not send a PUT', () async {
      await signIn();
      final review = await reviewed();
      if (change == 'published') wire.state = 'OPEN';
      if (change == 'revision') wire.revision++;
      if (change == 'definition') {
        wire.questions = wire.questions.reversed.toList();
      }
      wire.changedScope = change == 'foreign';
      wire.rangeRead = change == 'range';
      wire.cached = change == 'cache';
      wire.manager = change != 'grant';
      if (change == 'relock') session.suspendProtectedReads();
      expect(
        await directory.saveReviewedStaffSurveyDraftEdit(
          _school,
          review,
          cancel: CancelToken(),
        ),
        StaffSurveyDraftEditResult.notSent,
      );
      expect(wire.writes, isEmpty);
    });
  }

  for (final fault in ['lost', 'ranged', 'reordered', 'late denial']) {
    test(
      '$fault keeps only exact observational readback, without replay',
      () async {
        await signIn();
        final review = await reviewed();
        wire.loseResponse = fault == 'lost';
        wire.rangeReceipt = fault == 'ranged';
        wire.reorderAfter = fault == 'reordered';
        wire.revokeAfter = fault == 'late denial';
        expect(
          await directory.saveReviewedStaffSurveyDraftEdit(
            _school,
            review,
            cancel: CancelToken(),
          ),
          StaffSurveyDraftEditResult.uncertain,
        );
        final before = wire.requests.length;
        expect(
          await directory.checkReviewedStaffSurveyDraftEdit(
            _school,
            review,
            cancel: CancelToken(),
          ),
          fault == 'lost' || fault == 'ranged'
              ? StaffSurveyDraftEditResult.observed
              : StaffSurveyDraftEditResult.uncertain,
        );
        expect(
          wire.requests.skip(before).every((r) => r.method == 'GET'),
          isTrue,
        );
        expect(wire.writes, hasLength(1));
      },
    );
  }

  test(
    'an independent review cannot resend one possibly dispatched revision',
    () async {
      await signIn();
      wire.interruptWithoutChange = true;
      final first = await reviewed();
      expect(
        await directory.saveReviewedStaffSurveyDraftEdit(
          _school,
          first,
          cancel: CancelToken(),
        ),
        StaffSurveyDraftEditResult.uncertain,
      );
      final second = await reviewed();
      expect(
        await directory.saveReviewedStaffSurveyDraftEdit(
          _school,
          second,
          cancel: CancelToken(),
        ),
        StaffSurveyDraftEditResult.notSent,
      );
      expect(wire.writes, hasLength(1));
    },
  );

  testWidgets(
    'manager-only route edits an unpublished draft and uncertain response is read-only',
    (tester) async {
      await signIn();
      wire.loseResponse = true;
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
      Future<void> tap(String label) async {
        final target = find.text(label).hitTestable();
        await tester.scrollUntilVisible(
          target,
          145,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      expect(find.text('Staff surveys'), findsNothing);
      await tap('Edit staff survey drafts');
      expect(wire.requests.where((r) => r.path.startsWith(_root)), isEmpty);
      await tap('Load private drafts');
      expect(find.textContaining('Already open'), findsNothing);
      await tap('Edit draft: Synthetic staff survey · Revision 3');
      await tester.enterText(find.byType(TextFormField).first, _newTitle);
      await tap('Move choice 1 down');
      await tap('Review draft edits');
      expect(find.text('Review changes from revision 3'), findsOneWidget);
      expect(find.text('1. Notice board'), findsOneWidget);
      expect(wire.writes, isEmpty);
      await tap('Confirm exact draft edit');
      expect(wire.writes, hasLength(1));
      expect(find.text('Confirm exact draft edit'), findsNothing);
      await tap('Check this exact draft');
      expect(
        find.textContaining('cannot tell which request changed it'),
        findsOneWidget,
      );
      expect(find.textContaining(_draftId), findsNothing);
      expect(wire.writes, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
