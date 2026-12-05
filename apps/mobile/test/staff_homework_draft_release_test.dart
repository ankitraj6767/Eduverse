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
    show FilledButton, Scrollable, TextField;

import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart'
    show firstAssignment, membershipPath, myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart'
    show allowedSchool, restrictedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _homework = '887d917d-3da8-42dd-879c-000000000004';
const _peer = '887d917d-3da8-42dd-879c-000000000003';
const _learner = '887d917d-3da8-42dd-879c-000000000005';
const _tasks =
    '/api/v1/schools/$schoolId/academic-years/$firstId/classes/$firstClassId/homework';
const _answers = '$_tasks/$_homework/submissions';
const _feedback = '$_answers/$_learner/feedback';

class _TeacherHomeworkAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  Iterable<RequestOptions> get writes =>
      requests.where((row) => row.method == 'PUT');
  bool granted = true;
  bool assigned = true;
  bool taskPublished = true;
  bool missing = false;
  bool ranged = false;
  bool substitute = false;
  bool loseSaveReply = false;
  bool loseReleaseReply = false;
  bool mismatchReleaseTime = false;
  bool published = false;
  int version = 2;
  int answerRevision = 4;
  int feedbackAnswerRevision = 4;
  int score = 2;
  int maxScore = 5;
  String comment = 'An existing fictional draft';
  String gradedAt = '2026-11-26T12:00:00Z';
  Completer<void>? writeStarted;
  Completer<void>? completeReply;

  Map<String, Object?> answer(String id, String text) => {
    'studentId': id,
    'studentName': id == _learner
        ? 'Exact fictional learner'
        : 'Unrelated fictional peer',
    'answer': text,
    'revision': answerRevision,
    'submittedAt': '2026-11-24T12:00:00Z',
  };

  Map<String, Object?> get feedback => {
    'submissionRevision': feedbackAnswerRevision,
    'score': score,
    'maxScore': maxScore,
    'comment': comment,
    'published': published,
    'revision': version,
    'gradedAt': gradedAt,
  };

  ResponseBody send(Object? body, {int status = 200, bool partial = false}) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-cache, no-store, max-age=0, must-revalidate'],
          if (partial) 'content-range': ['bytes 0-1/80'],
        },
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancelFuture,
  ) async {
    requests.add(request);
    final path = request.path;
    if (path == membershipPath) {
      return send([
        {
          ...allowedSchool,
          'permissions': [
            'academics.assignments.read',
            'academics.submissions.read',
            if (granted) 'academics.submissions.grade',
          ],
        },
        restrictedSchool,
      ]);
    }
    if (path == myClassesPath) return send([if (assigned) firstAssignment]);
    if (path == _tasks) {
      return send([
        {
          'id': _homework,
          'termId': '887d917d-3da8-42dd-879c-000000000010',
          'subjectId': '887d917d-3da8-42dd-879c-000000000011',
          'subjectLabel': 'Science',
          'title': 'Fictional pool observations',
          'instructions': 'Explain the observations.',
          'dueOn': '2026-11-21',
          'published': taskPublished,
          'revision': taskPublished ? 1 : 2,
        },
      ]);
    }
    if (path == _answers) {
      if (request.queryParameters['limit'] == 1) {
        expect(request.queryParameters['after'], _peer);
        return send([
          substitute
              ? answer(_peer, 'Do not render this peer answer.')
              : answer(_learner, 'This exact current answer.'),
        ]);
      }
      return send([
        answer(_peer, 'Just a peer answer.'),
        answer(_learner, 'This exact current answer.'),
      ]);
    }
    if (path == _feedback && request.method == 'GET') {
      return missing
          ? send(null, status: 404)
          : send(feedback, partial: ranged);
    }
    if ((path == _feedback || path == '$_feedback/publication') &&
        request.method == 'PUT') {
      final args = request.data as Map<String, Object?>;
      final release = path.endsWith('/publication');
      expect(args['expectedRevision'], version);
      expect(published, isFalse);
      if (release) {
        expect(args, {'published': true, 'expectedRevision': version});
        published = true;
      } else {
        expect(args['submissionRevision'], answerRevision);
        score = args['score']! as int;
        maxScore = args['maxScore']! as int;
        comment = args['comment']! as String;
        gradedAt = '2026-11-27T12:00:00Z';
      }
      version++;
      writeStarted?.complete();
      await completeReply?.future;
      if ((!release && loseSaveReply) || (release && loseReleaseReply)) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Synthetic lost response',
        );
      }
      return send(
        release && mismatchReleaseTime
            ? {...feedback, 'gradedAt': '2026-11-28T12:00:00Z'}
            : feedback,
      );
    }
    throw StateError('Unexpected synthetic request: ${request.method} $path');
  }

  @override
  void close({bool force = false}) {}
}

Matcher _mutation(StaffHomeworkMutationIssue issue) => throwsA(
  isA<StaffHomeworkMutationFailure>().having(
    (value) => value.issue,
    'issue',
    issue,
  ),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _TeacherHomeworkAdapter adapter;
  late SchoolMembership school;
  late SchoolMembership foreign;
  late AssignedClass assigned;

  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    await session.restore();
    await session.signIn();
    adapter = _TeacherHomeworkAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    final schools = await directory.memberships();
    school = schools.first;
    foreign = schools.last;
    assigned = (await directory.myClasses(school)).single;
  });

  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<StaffHomeworkAnswerChoice> select() async {
    final tasks = await directory.staffHomeworkDraftTasks(
      school,
      assigned,
      cancel: CancelToken(),
    );
    final task = tasks.items.single;
    final answers = await directory.staffHomeworkSubmittedAnswers(
      school,
      task,
      cancel: CancelToken(),
    );
    return answers.items.last;
  }

  Future<StaffHomeworkDraftReview> check(StaffHomeworkAnswerChoice item) =>
      directory.checkStaffHomeworkDraft(school, item, cancel: CancelToken());

  Future<StaffHomeworkSavedDraft> save(StaffHomeworkDraftReview exact) =>
      directory.saveExistingStaffHomeworkDraft(
        school,
        exact,
        score: 3,
        maxScore: 5,
        comment: ' Revised fictional feedback ',
        cancel: CancelToken(),
      );

  test('existing private draft save and separately requested release use exact revisions', () async {
    final choice = await select();
    final reviewed = await check(choice);
    expect(reviewed.answer, 'This exact current answer.');
    expect(reviewed.published, isFalse);
    expect(adapter.writes, isEmpty);
    final saved = await save(reviewed);
    expect(saved.review.comment, 'Revised fictional feedback');
    expect(saved.review.published, isFalse);
    final first = adapter.writes.single;
    expect(first.path, _feedback);
    expect(first.data, {
      'submissionRevision': 4,
      'expectedRevision': 2,
      'score': 3,
      'maxScore': 5,
      'comment': 'Revised fictional feedback',
    });
    expect(first.followRedirects, isFalse);
    final released = await directory.releaseSavedStaffHomeworkDraft(
      school,
      saved,
      cancel: CancelToken(),
    );
    expect(released.published, isTrue);
    expect(adapter.writes.last.path, '$_feedback/publication');
    expect(adapter.writes.last.data, {
      'published': true,
      'expectedRevision': 3,
    });
    expect(adapter.writes, hasLength(2));
    expect(directory.canOfferExistingHomeworkWrite(school, released), isFalse);
    await expectLater(
      save(released),
      _mutation(StaffHomeworkMutationIssue.alreadyAttempted),
    );
    expect(adapter.writes, hasLength(2));
  });

  test('foreign, replaced, ranged, unavailable or stale record does not offer an edit', () async {
    final chosen = await select();
    final before = adapter.requests.length;
    await expectLater(
      directory.checkStaffHomeworkDraft(foreign, chosen, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()),
    );
    expect(adapter.requests, hasLength(before));
    adapter.substitute = true;
    await expectLater(check(chosen), throwsA(isA<DirectoryFailure>()));
    expect(
      adapter.requests.any((request) => request.path == _feedback),
      isFalse,
    );
    adapter.substitute = false;
    adapter.missing = true;
    await expectLater(check(chosen), throwsA(isA<DirectoryFailure>()));
    adapter.missing = false;
    adapter.ranged = true;
    await expectLater(check(chosen), throwsA(isA<DirectoryFailure>()));
    adapter.ranged = false;
    adapter.answerRevision = 5;
    await expectLater(check(chosen), throwsA(isA<DirectoryFailure>()));
    expect(adapter.writes, isEmpty);
  });

  test('lost save when server stored it leaves read-only recovery and no second write', () async {
    final chosen = await select();
    final first = await check(chosen);
    adapter.loseSaveReply = true;
    await expectLater(
      save(first),
      _mutation(StaffHomeworkMutationIssue.unconfirmed),
    );
    final checks = adapter.requests.length;
    final current = await check(await select());
    expect(current.comment, 'Revised fictional feedback');
    expect(current.published, isFalse);
    expect(directory.canOfferExistingHomeworkWrite(school, current), isFalse);
    await expectLater(
      save(current),
      _mutation(StaffHomeworkMutationIssue.alreadyAttempted),
    );
    expect(
      adapter.requests.skip(checks).every((request) => request.method == 'GET'),
      isTrue,
    );
    expect(adapter.writes, hasLength(1));
  });

  test('grant loss during save reply suppresses acknowledgement and release eligibility', () async {
    final chosen = await select();
    final exact = await check(chosen);
    adapter.writeStarted = Completer<void>();
    adapter.completeReply = Completer<void>();
    final pending = expectLater(
      save(exact),
      _mutation(StaffHomeworkMutationIssue.unconfirmed),
    );
    await adapter.writeStarted!.future;
    adapter.granted = false;
    adapter.completeReply!.complete();
    await pending;
    expect(adapter.writes, hasLength(1));
    expect(adapter.published, isFalse);
    await expectLater(check(chosen), throwsA(isA<DirectoryFailure>()));
  });

  test('release response cannot change the exact save timestamp', () async {
    final chosen = await select();
    final saved = await save(await check(chosen));
    expect(adapter.gradedAt, '2026-11-27T12:00:00Z');
    adapter.mismatchReleaseTime = true;
    await expectLater(
      directory.releaseSavedStaffHomeworkDraft(
        school,
        saved,
        cancel: CancelToken(),
      ),
      _mutation(StaffHomeworkMutationIssue.unconfirmed),
    );
    final current = await check(chosen);
    expect(current.published, isTrue);
    await expectLater(
      directory.releaseSavedStaffHomeworkDraft(
        school,
        saved,
        cancel: CancelToken(),
      ),
      _mutation(StaffHomeworkMutationIssue.alreadyAttempted),
    );
    expect(adapter.writes, hasLength(2));
  });

  test(
    'assignment changes before release and uncertain publication never resend',
    () async {
      final chosen = await select();
      final saved = await save(await check(chosen));
      adapter.assigned = false;
      await expectLater(
        directory.releaseSavedStaffHomeworkDraft(
          school,
          saved,
          cancel: CancelToken(),
        ),
        throwsA(isA<DirectoryFailure>()),
      );
      expect(adapter.writes, hasLength(1));
      adapter.assigned = true;
      adapter.loseReleaseReply = true;
      await expectLater(
        directory.releaseSavedStaffHomeworkDraft(
          school,
          saved,
          cancel: CancelToken(),
        ),
        _mutation(StaffHomeworkMutationIssue.unconfirmed),
      );
      final current = await check(chosen);
      expect(current.published, isTrue);
      await expectLater(
        directory.releaseSavedStaffHomeworkDraft(
          school,
          saved,
          cancel: CancelToken(),
        ),
        _mutation(StaffHomeworkMutationIssue.alreadyAttempted),
      );
      expect(adapter.writes, hasLength(2));
    },
  );

  testWidgets(
    'ordinary My classes route separately confirms save and release',
    (tester) async {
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
      expect(
        adapter.requests.any((request) => request.path.startsWith(_tasks)),
        isFalse,
      );
      await tester.tap(find.text('My classes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My assigned Grade One'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.any((request) => request.path.startsWith(_tasks)),
        isFalse,
      );
      Future<void> reveal(Finder item, {double delta = 150}) =>
          tester.scrollUntilVisible(
            item,
            delta,
            scrollable: find.byType(Scrollable).first,
          );
      final tool = find.text('Review homework feedback drafts');
      await reveal(tool);
      await tester.tap(tool);
      await tester.pumpAndSettle();
      expect(
        adapter.requests.any((request) => request.path == _answers),
        isFalse,
      );
      await tester.tap(find.text('Fictional pool observations'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.any((request) => request.path == _feedback),
        isFalse,
      );
      expect(find.text('Just a peer answer.'), findsNothing);
      await tester.tap(find.text('Exact fictional learner'));
      await tester.pumpAndSettle();
      expect(find.text('Current submitted answer'), findsOneWidget);
      expect(find.text('This exact current answer.'), findsOneWidget);
      expect(find.text('Just a peer answer.'), findsNothing);
      final editScore = find.byType(TextField).first;
      await reveal(editScore);
      await tester.enterText(editScore, '3');
      await tester.pumpAndSettle();
      final saveButton = find.widgetWithText(
        FilledButton,
        'Save private feedback draft',
      );
      final approveDraft = find.text(
        'I reviewed this exact answer and proposed draft.',
      );
      await reveal(approveDraft);
      await reveal(saveButton);
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);
      expect(adapter.writes, isEmpty);
      await reveal(approveDraft, delta: -90);
      await tester.tap(approveDraft);
      await tester.pumpAndSettle();
      await reveal(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(adapter.writes, hasLength(1));
      expect(adapter.score, 3);
      expect(adapter.published, isFalse);
      final releaseButton = find.widgetWithText(
        FilledButton,
        'Release feedback to this learner',
      );
      final approveRelease = find.text(
        'I reviewed the saved draft and want to release it to this learner.',
      );
      await reveal(releaseButton);
      expect(tester.widget<FilledButton>(releaseButton).onPressed, isNull);
      await reveal(approveRelease, delta: -90);
      await tester.tap(approveRelease);
      await tester.pumpAndSettle();
      await reveal(releaseButton);
      await tester.tap(releaseButton);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Released in Eduverse for this learner and submitted answer.',
        ),
        findsOneWidget,
      );
      expect(adapter.writes.map((request) => request.path), [
        _feedback,
        '$_feedback/publication',
      ]);
      expect(adapter.published, isTrue);
    },
  );
}
