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
import 'package:material_ui/material_ui.dart' show AppLifecycleState, CheckboxListTile, FilledButton, Offset, Scrollable, SizedBox, TextField, ValueKey;

import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart' show firstAssignment, membershipPath, myClassesPath;
import 'class_roster_test.dart' show firstClassId;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _schoolRoot = '/api/v1/schools/$schoolId';
const _module = '$_schoolRoot/learning-capabilities';
const _courses =
    '$_schoolRoot/academic-years/$firstId/classes/$firstClassId/learning-courses';
String _id(int n) => '887d917d-3da8-42dd-879c-${n.toString().padLeft(12, '0')}';
String get _quizzes => '$_courses/${_id(1)}/quizzes';
String get _capability => '$_quizzes/capabilities';
String get _paper => '$_quizzes/${_id(3)}';
String get _created => '$_quizzes/${_id(5)}';
final _course = {
  'id': _id(1), 'subjectId': _id(2), 'subjectLabel': 'Science',
  'title': 'Synthetic course', 'summary': 'Synthetic description',
  'state': 'DRAFT', 'revision': 9,
};
Map<String, Object?> _question([int position = 1]) => {
  'id': _id(100 + position), 'position': position,
  'prompt': 'Synthetic question', 'choices': ['Choice one', 'Choice two'],
  'correctIndex': 1,
};

class _Fixture implements HttpClientAdapter {
  final paths = <String>[];
  bool assigned = true;
  bool allowed = true;
  bool academics = false;
  bool enabled = true;
  String mode = 'good';
  bool revoked = false;
  bool paged = false;
  bool allowCreation = false;
  int writes = 0, knownReads = 0, createStatus = 201, knownStatus = 200;
  bool allowAppend = false, appendRecorded = false, dropAppendReceipt = false;
  bool failPostAppendProof = false, unchangedAppendPoint = false, differentAppendId = false;
  int appendWrites = 0;
  bool allowPublication=false,publicationRecorded=false,dropPublicationReceipt=false,unchangedPublicationPoint=false,wrongPublishedPaper=false;
  int publicationWrites=0;
  String? publicationProofFault;
  bool faultPostPublicationOnly=false,heldPublicationBody=false;
  RequestOptions? pendingPublication;
  StreamController<Uint8List>? publicationBody;
  Completer<void>? publicationDetached;
  Map<String,Object?>? appended;
  Completer<void>? heldAppend;
  RequestOptions? pendingAppend;
  String createdTitle = '';
  Completer<void>? heldCreation;
  RequestOptions? pendingCreation;
  String? silentPath;
  bool rejectedSilentEnvelope = false;
  RequestOptions? pendingSilent;
  StreamController<Uint8List>? silentBody;
  Completer<void>? silentDetached;
  String quizState = 'PUBLISHED';
  int quizRevision = 2;
  int questionCount = 1;
  Completer<void>? deferPaper;
  RequestOptions? pendingPaper;
  Map<String, Object?> _quiz([int ordinal = 3]) => {
    'id': _id(ordinal), 'title': 'Synthetic quiz',
    'state': publicationRecorded&&!unchangedPublicationPoint?'PUBLISHED':quizState,
    'revision': publicationRecorded&&!unchangedPublicationPoint?quizRevision+1:quizRevision,
  };
  ResponseBody reply(Object? value, {int status = 200, bool raw = false,
      bool private = true, bool range = false}) => ResponseBody.fromString(
    raw ? value as String : jsonEncode(value), status, headers: {
      'content-type': ['application/json; charset=utf-8'],
      'cache-control': [private ? 'no-store' : 'public'],
      if (range) 'content-range': ['bytes 0-4/20'],
    });

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancelFuture) async {
    if(allowPublication&&request.path=='$_paper/publication'&&request.method=='PUT'){
      expect(request.queryParameters,isEmpty);expect(request.followRedirects,isFalse);
      expect(request.headers['Cache-Control'],'no-store');
      expect(request.data,{'expectedRevision':quizRevision});
      publicationWrites++;paths.add(request.path);publicationRecorded=true;pendingPublication=request;
      if(heldPublicationBody){
        final detached=publicationDetached=Completer<void>();
        final body=publicationBody=StreamController<Uint8List>(onCancel:(){
          if(!detached.isCompleted)detached.complete();
        });
        body.add(Uint8List.fromList(utf8.encode('{"partial":')));
        return ResponseBody(body.stream,200,headers:{
          'content-type':['application/json; charset=utf-8'],'cache-control':['no-store'],
        });
      }
      return dropPublicationReceipt?reply(null,status:503):reply({..._quiz(),'state':'PUBLISHED','revision':quizRevision+1});
    }
    if (allowAppend && request.path == '$_paper/questions' && request.method == 'POST') {
      expect(request.queryParameters,isEmpty);
      expect(request.headers['Cache-Control'],'no-store');
      expect(request.followRedirects,isFalse);
      final body=request.data as Map<String,Object?>;
      expect(body.keys,['prompt','choices','correctIndex','expectedRevision']);
      expect(body['expectedRevision'],quizRevision);
      appendWrites++; pendingAppend=request; paths.add(request.path);
      await heldAppend?.future;
      appended={'id':_id(200), 'position':quizRevision+1, 'prompt':body['prompt'],
        'choices':body['choices'],'correctIndex':body['correctIndex']};
      appendRecorded=true;
      return dropAppendReceipt?reply(null,status:503):reply({
        'quiz':{..._quiz(),'revision':quizRevision+1},
        'questions':[for(var i=1;i<=questionCount;i++) _question(i),appended],
      },status:201);
    }
    if (allowCreation && request.path == _quizzes && request.method == 'POST') {
      expect(request.queryParameters,isEmpty);
      expect(request.headers['Cache-Control'],'no-store');
      expect(request.followRedirects,isFalse);
      final body=request.data as Map<String,Object?>;
      expect(body.keys,['title']);
      createdTitle=body['title'] as String;
      writes++; pendingCreation=request; paths.add(request.path);
      await heldCreation?.future;
      return reply({'id': _id(5), 'title': createdTitle, 'state':'DRAFT', 'revision':0},
        status:createStatus,private:mode!='public creation');
    }
    expect(request.method, 'GET');
    expect(request.data, isNull);
    expect(request.headers['Cache-Control'], 'no-store');
    paths.add(request.path);
    if (allowCreation && request.path == silentPath) {
      pendingSilent = request;
      final detached = silentDetached = Completer<void>();
      final body = silentBody = StreamController<Uint8List>(onCancel: () {
        if (!detached.isCompleted) detached.complete();
      });
      if (request.path == _created) knownReads++;
      body.add(Uint8List.fromList(utf8.encode('{"partial":')));
      return ResponseBody(body.stream, 200, headers: {
        'content-type': ['application/json; charset=utf-8'],
        'cache-control': [rejectedSilentEnvelope ? 'public' : 'no-store'],
      });
    }
    if (request.path == membershipPath) {
      if(publicationProofFault!=null&&(!faultPostPublicationOnly||publicationRecorded)){
        final member={...allowedSchool,'permissions':['learning.courses.read','learning.courses.manage','learning.quizzes.manage']};
        if(publicationProofFault=='duplicate membership key'){
          final raw=jsonEncode(member);
          return reply('[${raw.substring(0,raw.length-1)},"permissions":["learning.quizzes.manage","learning.courses.read","learning.courses.manage"]}]',raw:true);
        }
        if(publicationProofFault=='duplicate permission'){
          return reply([{...member,'permissions':['learning.courses.read','learning.courses.manage','learning.quizzes.manage','learning.quizzes.manage']}]);
        }
      }
      if (allowAppend && appendRecorded && failPostAppendProof) {
        failPostAppendProof=false; return reply(null,status:503);
      }
      return reply([{
        ...allowedSchool,
        'permissions': [
          'learning.courses.read', 'learning.courses.manage',
          if (allowed && !revoked) 'learning.quizzes.manage',
          if (academics) 'academics.manage',
        ],
      }]);
    }
    if (request.path == myClassesPath) {
      if(publicationProofFault=='duplicate class key'&&(!faultPostPublicationOnly||publicationRecorded)){
        final raw=jsonEncode(firstAssignment);
        return reply('[${raw.substring(0,raw.length-1)},"classId":"${firstAssignment['classId']}"}]',raw:true);
      }
      return reply([if (assigned) firstAssignment]);
    }
    if (request.path == _module) {
      if (!enabled) return reply(null, status: 403);
      return reply({'canRead': true, 'canManage': true});
    }
    if (request.path == _courses) return reply([_course]);
    if (request.path == '$_courses/${_id(1)}') {
      return reply({
        'course': _course, 'lessons': [],
      });
    }
    if (request.path == _capability) {
      return reply({
        'courseTitle': mode == 'wrong capability' ? 'Other course' : _course['title'],
        'courseState': _course['state'], 'classLabel': firstAssignment['label'],
        'section': firstAssignment['section'], 'yearLabel': firstAssignment['yearLabel'],
        if (mode == 'capability surplus') 'canManage': true,
      });
    }
    if (request.path == _quizzes) {
      expect(request.queryParameters['limit'], 9);
      final after = request.queryParameters['after'];
      if (mode == 'late list revoke') revoked = true;
      if (mode == 'list surplus') return reply([{..._quiz(), 'questions': []}]);
      if (mode == 'duplicate key') {
        return reply(
          '[{"id":"${_id(3)}","title":"first","title":"second","state":"DRAFT"}]',
          raw: true);
      }
      if (paged) {
        if (after == null) return reply([for (var n = 3; n < 12; n++) _quiz(n)]);
        expect(after, _id(10));
        return reply([_quiz(11)]);
      }
      expect(after, isNull);
      return reply([_quiz()]);
    }
    if (allowCreation && request.path == _created) {
      knownReads++;
      return reply({'quiz': {'id': _id(5), 'title': createdTitle, 'state':'DRAFT', 'revision':0},
        'questions': mode=='contradictory creation'?[_question()]:[]},status:knownStatus);
    }
    if (request.path == _paper) {
      if (allowAppend && appendRecorded && !unchangedAppendPoint) {
        return reply({
          'quiz':{..._quiz(),'revision':quizRevision+1},
          'questions':[for(var i=1;i<=questionCount;i++) _question(i),
            if(mode=='wrong appended') {...appended!,'prompt':'Contradictory'}
            else if(differentAppendId) {...appended!,'id':_id(201)} else appended],
        });
      }
      pendingPaper = request;
      await deferPaper?.future;
      if (mode == 'late paper revoke') revoked = true;
      final summary = {
        ..._quiz(),
        if (mode == 'wrong id') 'id': _id(4),
        if (mode == 'new revision') 'revision': 3,
      };
      final question = {
        ..._question(),
        if(publicationRecorded&&wrongPublishedPaper)'prompt':'Changed frozen paper',
        if (mode == 'wrong order') 'position': 2,
        if (mode == 'wrong index') 'correctIndex': 2,
        if (mode == 'bad choices') 'choices': ['one'],
        if (mode == 'duplicate choices') 'choices': ['One', 'one'],
        if (mode == 'extra question field') 'answerKey': 1,
        if (mode == 'bad UTF16') 'prompt': String.fromCharCode(0xd800),
      };
      return reply({
        'quiz': summary,
        'questions': [
          if (mode != 'empty published' && questionCount > 0) question,
          if (mode == 'good') for (var i = 2; i <= questionCount; i++) _question(i),
          if (mode == 'duplicate question') {...question, 'position': 2},
          if (mode == 'oversize') for (var i = 2; i <= 51; i++) _question(i),
        ],
        if (mode == 'paper surplus') 'answerKey': 1,
      }, status: mode == 'partial' ? 206 : 200,
         private: mode != 'public cache', range: mode == 'range');
    }
    fail('Unexpected read: ${request.path}');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late FakeAuth auth;
  late DateTime injectedNow;
  late SchoolDirectory directory;
  late _Fixture fixture;
  late SchoolMembership school;
  late StaffAssignedCourse course;
  final proof = [membershipPath, myClassesPath, _module, _capability];

  setUp(() async {
    auth = FakeAuth();
    injectedNow = now;
    session = WorkspaceSession(auth, MemoryVault(), now: () => injectedNow);
    await session.restore();
    await session.signIn();
    fixture = _Fixture();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
    school = (await directory.memberships()).single;
    final assigned = (await directory.myClasses(school)).single;
    course = (await directory.assignedStaffCourses(school, assigned,
        cancel: CancelToken())).items.single;
    fixture.paths.clear();
  });
  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<StaffQuizAuthorPage> list({StaffQuizAuthorPage? after, CancelToken? cancel}) =>
      directory.assignedQuizAuthorPage(school, course, after: after,
          cancel: cancel ?? CancelToken());
  Future<StaffQuizAuthorPaper> paper(StaffQuizAuthorSelection selected) =>
      directory.checkAssignedQuizAuthorPaper(school, course, selected,
          cancel: CancelToken());

  test('assigned quiz author works without academic management and no list paper',
      () async {
    expect(school.canReadAssignedQuizAuthorPaper, isTrue);
    expect(school.canReviewManagedCourseQuizStatus, isFalse);
    final page = await list();
    expect(page.rows.single.title, 'Synthetic quiz');
    expect(fixture.paths, [...proof, _quizzes, ...proof]);
    final result = await paper(page.rows.single);
    expect(fixture.paths, [...proof, _quizzes, ...proof, ...proof, _paper, ...proof]);
    final question = result.questions.single;
    expect(question.position, 1);
    expect(question.prompt, 'Synthetic question');
    expect(question.choiceCount, 2);
    expect(question.choiceAt(1), 'Choice two');
    expect(question.correctIndex, 1);
    expect(question.choiceAt(2), isNull);
    page.dispose();
    expect(result.questions, isEmpty);
    expect(question.correctIndex, isNull);
    expect(question.prompt, isNull);
    expect(question.choiceAt(1), isNull);
  });

  test('literal quiz authority, assignment, learning module, capability are current',
      () async {
    fixture.allowed = false;
    await expectLater(list(), throwsA(isA<DirectoryFailure>()));
    expect(fixture.paths, [membershipPath]);
    fixture.allowed = true;
    fixture.assigned = false;
    fixture.academics = true;
    fixture.paths.clear();
    await expectLater(list(), throwsA(isA<DirectoryFailure>()));
    expect(fixture.paths, [membershipPath, myClassesPath]);
    fixture.assigned = true;
    fixture.enabled = false;
    fixture.paths.clear();
    await expectLater(list(), throwsA(isA<DirectoryFailure>()));
    expect(fixture.paths, [membershipPath, myClassesPath, _module]);
    fixture.enabled = true;
    for (final mode in ['wrong capability', 'capability surplus']) {
      fixture.mode = mode;
      fixture.paths.clear();
      await expectLater(list(), throwsA(isA<DirectoryFailure>()));
      expect(fixture.paths, proof);
    }
  });

  test('strict bounded listing rejects surplus and duplicate keys and late revoke',
      () async {
    for (final mode in ['list surplus', 'duplicate key', 'late list revoke']) {
      fixture.mode = mode;
      await expectLater(list(), throwsA(isA<DirectoryFailure>()));
      expect(fixture.paths, isNot(contains(_paper)));
    }
  });

  test('exact page cursor, no arbitrary IDs, stale selection after disposal',
      () async {
    fixture.paged = true;
    final page = await list();
    expect(page.rows.length, 8);
    expect(page.hasNext, isTrue);
    final next = await list(after: page);
    expect(next.rows.length, 1);
    expect(next.hasNext, isFalse);
    final selection = page.rows.first;
    page.dispose();
    fixture.paths.clear();
    await expectLater(list(after: page), throwsA(isA<DirectoryFailure>()));
    await expectLater(paper(selection), throwsA(isA<DirectoryFailure>()));
    expect(fixture.paths, isEmpty);
    expect(selection.title, isNull);
  });

  test('paper closed shape, exact quiz, bounded questions and private envelope',
      () async {
    final page = await list();
    final selected = page.rows.single;
    for (final mode in [
      'wrong id', 'new revision', 'wrong order', 'wrong index', 'bad choices',
      'duplicate choices', 'extra question field', 'bad UTF16', 'empty published',
      'duplicate question', 'oversize', 'paper surplus', 'partial', 'public cache', 'range',
    ]) {
      fixture.mode = mode;
      fixture.paths.clear();
      await expectLater(paper(selected), throwsA(isA<DirectoryFailure>()));
      expect(fixture.paths, [...proof, _paper], reason: mode);
    }
  });

  test('draft cardinality proves one append per revision including empty draft',
      () async {
    fixture.quizState = 'DRAFT';
    fixture.quizRevision = 0;
    fixture.questionCount = 0;
    final blank = await list();
    expect((await paper(blank.rows.single)).questions, isEmpty);
    blank.dispose();

    fixture.quizRevision = 2;
    fixture.questionCount = 2;
    final page = await list();
    final selected = page.rows.single;
    expect((await paper(selected)).questions.length, 2);
    // A READ_COMMITTED old summary may pair with a newer question list.
    fixture.questionCount = 3;
    await expectLater(paper(selected), throwsA(isA<DirectoryFailure>()));
    fixture.questionCount = 1;
    await expectLater(paper(selected), throwsA(isA<DirectoryFailure>()));
    fixture.quizRevision = 51;
    fixture.questionCount = 50;
    final impossible = await list();
    await expectLater(paper(impossible.rows.single), throwsA(isA<DirectoryFailure>()));
  });

  test('published revision includes exactly one publication; archived paper held',
      () async {
    fixture.quizRevision = 3;
    fixture.questionCount = 2;
    final page = await list();
    final selected = page.rows.single;
    expect((await paper(selected)).questions.length, 2);
    for (final count in [0, 1, 3]) {
      fixture.questionCount = count;
      await expectLater(paper(selected), throwsA(isA<DirectoryFailure>()));
    }
    fixture.quizRevision = 1;
    fixture.questionCount = 1;
    final impossible = await list();
    await expectLater(paper(impossible.rows.single), throwsA(isA<DirectoryFailure>()));
    fixture.quizState = 'ARCHIVED';
    fixture.quizRevision = 3;
    final archived = await list();
    expect(archived.rows.single.state, StaffQuizAuthorState.archived);
    expect(archived.rows.single.canOpenPaper, isFalse);
    fixture.paths.clear();
    await expectLater(paper(archived.rows.single), throwsA(isA<DirectoryFailure>()));
    expect(fixture.paths, isEmpty);
  });

  test('grant loss after point prevents return and clears prior owned paper',
      () async {
    final page = await list();
    final selected = page.rows.single;
    final prior = await paper(selected);
    final question = prior.questions.single;
    fixture.mode = 'late paper revoke';
    await expectLater(paper(selected), throwsA(isA<DirectoryFailure>()));
    expect(prior.questions, isEmpty);
    expect(question.correctIndex, isNull);
  });

  test('bearer refresh scrubs list, paper and retained question with no new read',
      () async {
    final page = await list();
    final selected = page.rows.single;
    final result = await paper(selected);
    final question = result.questions.single;
    await session.access(rejected: await session.access());
    expect(page.rows, isEmpty);
    expect(result.title, isNull);
    expect(question.correctIndex, isNull);
    expect(question.choiceAt(0), isNull);
    fixture.paths.clear();
    await expectLater(paper(selected), throwsA(isA<DirectoryFailure>()));
    expect(fixture.paths, isEmpty);
  });

  test('explicit cancellation clears metadata and retained paper access',
      () async {
    final cancel = CancelToken();
    final page = await list(cancel: cancel);
    final result = await paper(page.rows.single);
    final question = result.questions.single;
    cancel.cancel();
    expect(question.prompt, isNull);
    expect(question.correctIndex, isNull);
    expect(page.rows, isEmpty);
  });

  Future<void> tapText(WidgetTester tester, String label) async {
    final target = find.text(label);
    for (var i = 0; i < 10 && target.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -140));
      await tester.pumpAndSettle();
    }
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> openCourse(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();
    await tapText(tester, 'Oak Grove');
    await tapText(tester, 'My classes');
    await tapText(tester, 'My assigned Grade One');
    await tapText(tester, 'Review class courses');
    await tapText(tester, 'Synthetic course');
    expect(fixture.paths.where((path) => path.startsWith(_quizzes)), isEmpty);
  }

  Future<void> openAuthorList(WidgetTester tester) async {
    await openCourse(tester);
    await tapText(tester, 'Open private quiz author review');
    expect(fixture.paths.where((path) => path.startsWith(_quizzes)), isEmpty);
    await tapText(tester, 'Load private author quizzes');
    expect(find.text('Synthetic quiz'), findsOneWidget);
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(fixture.paths, isNot(contains(_paper)));
  }

  testWidgets('assigned author intentionally opens one exact paper; old status remains separate',
      (tester) async {
    await openAuthorList(tester);
    expect(find.text('Review this course’s quiz records'), findsNothing);
    await tapText(tester, 'Synthetic quiz');
    expect(find.text('Private quiz answer key'), findsOneWidget);
    expect(find.text('Choice two · Correct answer'), findsOneWidget);
    expect(find.text('Question 1: Synthetic question'), findsOneWidget);
    expect(fixture.paths.where((path) => path == _paper), hasLength(1));
    expect(find.text(_id(3)), findsNothing);
    expect(find.text(_id(101)), findsNothing);
    expect(find.text('Publish quiz'), findsNothing);
    await tapText(tester, 'Back to private quiz list');
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(find.text('Choice two · Correct answer'), findsNothing);
    expect(find.text('Synthetic quiz'), findsNothing);
    expect(fixture.paths.where((path) => path == _paper), hasLength(1));
    await tapText(tester, 'Return to class courses');
    expect(find.text('Load fresh course page'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('private staff question preview hides key and never sends a request',
      (tester) async {
    await openAuthorList(tester);
    await tapText(tester, 'Synthetic quiz');
    final before = List<String>.of(fixture.paths);
    await tapText(tester, 'Preview questions without the answer key');
    expect(find.text('Private quiz question preview'), findsOneWidget);
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(find.text('Question 1: Synthetic question'), findsOneWidget);
    final first = find.byKey(const ValueKey('quiz-preview-choice-1-0'));
    final second = find.byKey(const ValueKey('quiz-preview-choice-1-1'));
    expect(tester.widget<CheckboxListTile>(first).value, isFalse);
    await tapText(tester, 'Choice one');
    expect(tester.widget<CheckboxListTile>(first).value, isTrue);
    await tapText(tester, 'Choice two');
    expect(tester.widget<CheckboxListTile>(first).value, isFalse);
    expect(tester.widget<CheckboxListTile>(second).value, isTrue);
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(fixture.paths, before);
    await tapText(tester, 'Return to private answer key');
    expect(find.text('Choice two · Correct answer'), findsOneWidget);
    await tapText(tester, 'Preview questions without the answer key');
    expect(tester.widget<CheckboxListTile>(second).value, isFalse);
    await session.access(rejected: await session.access());
    await tester.pumpAndSettle();
    expect(find.text('Private quiz question preview'), findsNothing);
    expect(find.text('Synthetic quiz'), findsNothing);
    expect(find.text('Choice one'), findsNothing);
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(fixture.paths, before);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('no quiz author grant offers no private author entry', (tester) async {
    fixture.allowed = false;
    await openCourse(tester);
    expect(find.text('Open private quiz author review'), findsNothing);
    expect(fixture.paths.where((path) => path.startsWith(_quizzes)), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('archived metadata shows no paper action or answer key', (tester) async {
    fixture.quizState = 'ARCHIVED';
    await openAuthorList(tester);
    expect(find.text('Archived · Paper review unavailable'), findsOneWidget);
    await tapText(tester, 'Synthetic quiz');
    expect(fixture.paths, isNot(contains(_paper)));
    expect(find.textContaining('Correct answer'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('late point grant loss conceals answer key and stale selection', (tester) async {
    await openAuthorList(tester);
    fixture.mode = 'late paper revoke';
    await tapText(tester, 'Synthetic quiz');
    expect(find.text('The private quiz author record could not be verified.'), findsOneWidget);
    expect(find.text('Synthetic quiz'), findsNothing);
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(fixture.paths.where((path) => path == _paper), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('real lifecycle relock cancels exact paper and never restores late answers',
      (tester) async {
    final gate = Completer<void>();
    fixture.deferPaper = gate;
    addTearDown(() { if (!gate.isCompleted) gate.complete(); });
    await openAuthorList(tester);
    await tester.tap(find.text('Synthetic quiz'));
    for (var i = 0; i < 40 && fixture.pendingPaper == null; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final pending = fixture.pendingPaper;
    expect(pending, isNotNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(pending?.cancelToken?.isCancelled, isTrue);
    gate.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(find.text('Synthetic quiz'), findsNothing);
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(fixture.paths.where((path) => path == _paper), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('bearer rotation removes already displayed key and requires fresh course',
      (tester) async {
    await openAuthorList(tester);
    await tapText(tester, 'Synthetic quiz');
    expect(find.text('Choice two · Correct answer'), findsOneWidget);
    await session.access(rejected: await session.access());
    await tester.pumpAndSettle();
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(find.text('Synthetic quiz'), findsNothing);
    expect(fixture.paths.where((path) => path == _paper), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('clock expiry removes a displayed key without traffic and requires a fresh course',
      (tester) async {
    await openAuthorList(tester);
    await tapText(tester, 'Synthetic quiz');
    expect(find.text('Choice two · Correct answer'), findsOneWidget);
    final before = List<String>.of(fixture.paths);
    final refreshes = auth.refreshes.length;

    // WorkspaceSession already permits an injected clock. Let the initial
    // five-minute lease expire without invoking access, refresh, or lifecycle
    // events, and advance the actual widget's periodic privacy check.
    injectedNow = now.add(const Duration(minutes: 5, seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(find.text('Synthetic quiz'), findsNothing);
    expect(find.text('The private quiz author scope is no longer current.'), findsOneWidget);
    expect(find.text('Load private author quizzes'), findsNothing);
    expect(fixture.paths, before);
    expect(auth.refreshes, hasLength(refreshes));

    await tapText(tester, 'Return to class courses');
    expect(find.text('Load fresh course page'), findsOneWidget);
    expect(fixture.paths, before);
    expect(auth.refreshes, hasLength(refreshes));

    // Recovery is explicitly initiated and uses a newly issued bearer.
    auth.onRefresh = (_) => TokenSet('access-after-expiry',
      injectedNow.add(const Duration(minutes: 5)));
    await tapText(tester, 'Load fresh course page');
    expect(find.text('Synthetic course'), findsOneWidget);
    expect(find.text('Load private author quizzes'), findsNothing);
    await tapText(tester, 'Synthetic course');
    expect(find.text('Open private quiz author review'), findsOneWidget);
    expect(find.text('Private quiz answer key'), findsNothing);
    expect(fixture.paths.where((path) => path == _paper), hasLength(1));
    expect(auth.refreshes, hasLength(refreshes + 1));
    await tapText(tester, 'Open private quiz author review');
    await tapText(tester, 'Load private author quizzes');
    expect(find.text('Synthetic quiz'), findsOneWidget);
    expect(find.textContaining('Correct answer'), findsNothing);
    expect(fixture.paths.where((path) => path == _paper), hasLength(1));
    await tapText(tester, 'Synthetic quiz');
    expect(find.text('Choice two · Correct answer'), findsOneWidget);
    expect(fixture.paths.where((path) => path == _paper), hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });


  Future<ReviewedAssignedQuizCreation> reviewCreation({String title=' New synthetic quiz '}) async {
    fixture.allowCreation=true;
    final lease=await session.access();
    return directory.reviewAssignedQuizCreation(school,course,lease,title,cancel:CancelToken());
  }
  Future<StaffQuizCreationOutcome> confirmCreation(ReviewedAssignedQuizCreation review,{bool confirmed=true}) =>
    directory.confirmAssignedQuizCreation(school,review,confirmed:confirmed,cancel:CancelToken());
  Future<StaffQuizCreationOutcome> checkCreation(ReviewedAssignedQuizCreation review) =>
    directory.checkAssignedQuizCreation(school,review,cancel:CancelToken());

  test('exact assigned blank quiz creation has one private201 and known empty point only',() async {
    final review=await reviewCreation(), competing=await reviewCreation();
    expect(review.title,'New synthetic quiz');
    final count=fixture.paths.length;
    expect(await confirmCreation(review,confirmed:false),StaffQuizCreationOutcome.notSent);
    expect(fixture.paths.length,count);
    expect(await confirmCreation(review),StaffQuizCreationOutcome.recorded);
    expect(fixture.writes,1); expect(fixture.knownReads,1);
    expect(await confirmCreation(review),StaffQuizCreationOutcome.notSent);
    expect(await confirmCreation(competing),StaffQuizCreationOutcome.notSent);
    expect(fixture.paths.where((path)=>path==_quizzes),hasLength(1));
    expect(fixture.paths,isNot(contains(_paper)));
  });

  test('current exact assignment, grant and title grammar are not broadened',() async {
    for(final invalid in ['', 'Bad\u0000title','Bad\ttitle',List.filled(141,'x').join()]) {
      await expectLater(reviewCreation(title:invalid),throwsA(isA<DirectoryFailure>()));
    }
    expect(fixture.paths,isEmpty);
    final review=await reviewCreation();
    fixture.assigned=false; fixture.academics=true;
    expect(await confirmCreation(review),StaffQuizCreationOutcome.notSent);
    expect(fixture.writes,0);
  });

  for(final known in [true,false]) {
    test('uncertain blank quiz creation known=$known has no scan or resend',() async {
      final review=await reviewCreation();
      if (known) { fixture.knownStatus=503; } else { fixture.createStatus=503; }
      expect(await confirmCreation(review),StaffQuizCreationOutcome.uncertain);
      expect(review.mayCheck,known);
      fixture.knownStatus=200;
      expect(await checkCreation(review),known?StaffQuizCreationOutcome.observed:StaffQuizCreationOutcome.uncertain);
      expect(await confirmCreation(review),StaffQuizCreationOutcome.notSent);
      expect(fixture.writes,1); expect(fixture.knownReads,known?2:0);
      expect(fixture.paths.where((path)=>path==_quizzes),hasLength(1));
    });
  }

  test('wrong private receipt or contradictory nonempty known draft never proves creation',() async {
    final review=await reviewCreation();
    fixture.mode='public creation';
    expect(await confirmCreation(review),StaffQuizCreationOutcome.uncertain);
    expect(review.mayCheck,isFalse); expect(fixture.knownReads,0);
    final next=await reviewCreation(title:'Second synthetic quiz');
    fixture.mode='contradictory creation';
    expect(await confirmCreation(next),StaffQuizCreationOutcome.uncertain);
    expect(next.mayCheck,isFalse); expect(fixture.knownReads,1); expect(fixture.writes,2);
  });

  Future<void> waitSilent() async {
    for (var i = 0; i < 100 && fixture.pendingSilent == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(fixture.pendingSilent, isNotNull);
  }

  for (final target in [membershipPath, myClassesPath, _module, _capability, _created]) {
    for (final loss in ['raw suspension', 'rotation']) {
      test('creation owned partial GET detaches on $loss at $target without retry', () async {
        final review = await reviewCreation();
        final caller = CancelToken();
        fixture.silentPath = target;
        final result = directory.confirmAssignedQuizCreation(school, review,
          confirmed: true, cancel: caller);
        await waitSilent();
        await Future<void>.delayed(Duration.zero);
        if (loss == 'raw suspension') {
          session.suspendProtectedReads();
        } else {
          await session.access(rejected: await session.access());
        }
        final body = fixture.silentBody!;
        expect(await result.timeout(const Duration(seconds: 2)),
          target == _created ? StaffQuizCreationOutcome.uncertain : StaffQuizCreationOutcome.notSent);
        await fixture.silentDetached!.future.timeout(const Duration(seconds: 2));
        expect(fixture.pendingSilent?.cancelToken?.isCancelled, isTrue);
        expect(caller.isCancelled, isFalse);
        expect(review.title, isNull);
        expect(review.mayCheck, isFalse);
        final before = List<String>.of(fixture.paths);
        body.add(Uint8List.fromList(utf8.encode('null}')));
        await body.close();
        expect(await confirmCreation(review), StaffQuizCreationOutcome.notSent);
        expect(fixture.paths, before);
        expect(fixture.writes, target == _created ? 1 : 0);
      });
    }
  }

  test('creation initial held proof and rejected private GET detach without caller cancellation', () async {
    fixture.allowCreation = true;
    fixture.silentPath = membershipPath;
    final caller = CancelToken();
    final result = directory.reviewAssignedQuizCreation(school, course,
      await session.access(), 'Synthetic draft', cancel: caller);
    final failed = expectLater(result, throwsA(isA<DirectoryFailure>()));
    await waitSilent();
    session.suspendProtectedReads();
    await failed.timeout(const Duration(seconds: 2));
    await fixture.silentDetached!.future.timeout(const Duration(seconds: 2));
    expect(caller.isCancelled, isFalse);
    expect(fixture.writes, 0);
    await fixture.silentBody!.close();
  });

  test('creation rejected post-header private envelope detaches without caller cancellation', () async {
    final review = await reviewCreation();
    fixture.silentPath = _created;
    fixture.rejectedSilentEnvelope = true;
    final caller = CancelToken();
    final outcome = await directory.confirmAssignedQuizCreation(school, review,
      confirmed: true, cancel: caller).timeout(const Duration(seconds: 2));
    expect(outcome, StaffQuizCreationOutcome.uncertain);
    await fixture.silentDetached!.future.timeout(const Duration(seconds: 2));
    expect(caller.isCancelled, isFalse);
    expect(await confirmCreation(review), StaffQuizCreationOutcome.notSent);
    expect(fixture.writes, 1);
    expect(fixture.knownReads, 1);
    await fixture.silentBody!.close();
  });

  Future<void> openCreation(WidgetTester tester) async {
    fixture.allowCreation=true;
    await openCourse(tester);
    await tapText(tester,'Open private quiz author review');
    await tapText(tester,'Review new blank quiz draft');
  }
  Future<void> prepareCreation(WidgetTester tester) async {
    await openCreation(tester);
    await tester.enterText(find.widgetWithText(TextField,'New quiz title'),' New synthetic quiz ');
    await tester.pumpAndSettle();
    await tapText(tester,'Review exact new quiz');
    expect(find.text('New synthetic quiz'),findsOneWidget);
  }

  testWidgets('author explicitly confirms one blank quiz without listing or paper key', (tester) async {
    await prepareCreation(tester);
    expect(fixture.writes,0);
    final button=find.widgetWithText(FilledButton,'Create reviewed private quiz');
    expect(tester.widget<FilledButton>(button).onPressed,isNull);
    await tapText(tester,'I confirm creating this exact blank quiz draft once.');
    await tapText(tester,'Create reviewed private quiz');
    expect(find.text('Exact blank private quiz draft confirmed by receipt and read-back.'),findsOneWidget);
    expect(fixture.writes,1); expect(fixture.knownReads,1);
    expect(fixture.paths.where((path)=>path==_quizzes),hasLength(1));
    expect(find.textContaining('Correct answer'),findsNothing);
  });

  for(final loss in ['raw suspension','rotation','expiry']) {
    testWidgets('blank quiz review clears on $loss without a write', (tester) async {
      await prepareCreation(tester);
      final before=List<String>.of(fixture.paths);
      if(loss=='raw suspension') {
        session.suspendProtectedReads();
      } else if(loss=='rotation') {
        await session.access(rejected:await session.access());
      } else {
        injectedNow=now.add(const Duration(minutes:5,seconds:1));
        await tester.pump(const Duration(seconds:2));
      }
      await tester.pumpAndSettle();
      expect(find.text('New synthetic quiz'),findsNothing);
      expect(find.text('Create reviewed private quiz'),findsNothing);
      expect(find.byType(TextField),findsNothing);
      expect(fixture.writes,0); expect(fixture.paths,before);
    });
  }

  testWidgets('held quiz create raw relock cancels exact owned request and hides late receipt', (tester) async {
    await prepareCreation(tester);
    await tapText(tester,'I confirm creating this exact blank quiz draft once.');
    final held=Completer<void>(); fixture.heldCreation=held;
    addTearDown(() { if(!held.isCompleted)held.complete(); });
    await tester.tap(find.text('Create reviewed private quiz').hitTestable());
    for(var i=0;i<40&&fixture.pendingCreation==null;i++) {
      await tester.pump(const Duration(milliseconds:25));
    }
    expect(fixture.pendingCreation,isNotNull);
    session.suspendProtectedReads(); await tester.pump();
    expect(fixture.pendingCreation?.cancelToken?.isCancelled,isTrue);
    held.complete(); await tester.pumpAndSettle();
    expect(find.textContaining('confirmed by receipt'),findsNothing);
    expect(find.text('Check exact known quiz draft only'),findsNothing);
    expect(fixture.writes,1); expect(fixture.knownReads,0);
  });
  Future<StaffQuizAuthorPaper> existingDraft() async {
    fixture.allowAppend = true;
    fixture.quizState = 'DRAFT'; fixture.quizRevision = 1; fixture.questionCount = 1;
    return paper((await list()).rows.single);
  }
  Future<ReviewedAssignedQuizAppend> reviewQuestion(StaffQuizAuthorPaper selected, {CancelToken? cancel}) async =>
    directory.reviewAssignedQuizAppend(school, course, selected, await session.access(),
      ' New prompt ', [' First choice ', 'Second choice'], 1, cancel: cancel ?? CancelToken());
  Future<StaffQuizAppendOutcome> confirmQuestion(ReviewedAssignedQuizAppend review, {bool confirmed = true}) =>
    directory.confirmAssignedQuizAppend(school, review, confirmed: confirmed, cancel: CancelToken());
  Future<StaffQuizAppendOutcome> checkQuestion(ReviewedAssignedQuizAppend review) =>
    directory.checkAssignedQuizAppend(school, review, cancel: CancelToken());

  test('reviewed exact DRAFT author append sends one CAS, verifies immutable prefix and own successor', () async {
    final selected = await existingDraft();
    final review = await reviewQuestion(selected), competing = await reviewQuestion(selected);
    expect(review.prompt,'New prompt'); expect(review.choiceAt(0),'First choice');
    expect(review.expectedRevision,1); expect(review.correctIndex,1);
    final before = List<String>.of(fixture.paths);
    expect(await confirmQuestion(review,confirmed:false),StaffQuizAppendOutcome.notSent);
    expect(fixture.paths,before);
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.recorded);
    expect(fixture.appendWrites,1);
    expect(fixture.paths.where((x)=>x=='$_paper/questions'),hasLength(1));
    expect(await confirmQuestion(competing),StaffQuizAppendOutcome.notSent);
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.notSent);
    expect(fixture.appendWrites,1);
  });

  test('append denies published or changed exact paper and no broader assignment access',() async {
    final selected = await existingDraft();
    final lease = await session.access();
    expect(directory.canReviewAssignedQuizAppend(school,course,selected,lease),isTrue);
    final review = await reviewQuestion(selected);
    fixture.assigned = false; fixture.academics = true;
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.notSent);
    expect(fixture.appendWrites,0);
    fixture.assigned=true;
    fixture.quizState='PUBLISHED'; fixture.quizRevision=2;
    final published=await paper((await list()).rows.single);
    expect(directory.canReviewAssignedQuizAppend(school,course,published,lease),isFalse);
    expect(fixture.appendWrites,0);
  });

  test('append grammar rejects blank duplicate, out-of-range index and controls before network',() async {
    final selected=await existingDraft();
    final lease=await session.access();
    final count=fixture.paths.length;
    for(final input in [
      (prompt:'', choices:['A','B'], correct:0),
      (prompt:'Valid', choices:['A','a'], correct:0),
      (prompt:'Valid', choices:['A','B'], correct:2),
      (prompt:'Bad\u0000prompt', choices:['A','B'], correct:0),
    ]) {
      await expectLater(directory.reviewAssignedQuizAppend(school,course,selected,lease,
        input.prompt,input.choices,input.correct,cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    }
    expect(fixture.paths.length,count); expect(fixture.appendWrites,0);
  });

  test('lost receipt permits exact selected point only, never causal success or duplicate append',() async {
    final selected=await existingDraft(), review=await reviewQuestion(selected);
    fixture.dropAppendReceipt=true;
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.uncertain);
    expect(review.mayCheck,isTrue);
    final before=fixture.paths.length;
    expect(await checkQuestion(review),StaffQuizAppendOutcome.observed);
    expect(fixture.paths.skip(before).where((x)=>x==_paper),hasLength(1));
    expect(fixture.paths.skip(before),isNot(contains(_quizzes)));
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.notSent);
    expect(fixture.appendWrites,1);
  });

  test('authenticated append receipt pins ID before a transient post-receipt proof failure',() async {
    final review=await reviewQuestion(await existingDraft());
    fixture.failPostAppendProof=true;
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.uncertain);
    expect(review.mayCheck,isTrue);
    fixture.differentAppendId=true;
    expect(await checkQuestion(review),StaffQuizAppendOutcome.uncertain);
    expect(review.mayCheck,isFalse);
    final before=List<String>.of(fixture.paths);
    fixture.differentAppendId=false;
    expect(await checkQuestion(review),StaffQuizAppendOutcome.uncertain);
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.notSent);
    expect(fixture.paths,before); expect(fixture.appendWrites,1);
  });

  for(final receiptKnown in [true,false]) {
    test('unchanged predecessor only permits GET recovery without authenticated receipt=$receiptKnown',() async {
      final review=await reviewQuestion(await existingDraft());
      fixture.dropAppendReceipt=!receiptKnown;
      fixture.unchangedAppendPoint=true;
      expect(await confirmQuestion(review),StaffQuizAppendOutcome.uncertain);
      // The missing receipt means the first attempt has not observed a point.
      if(!receiptKnown) {
        expect(await checkQuestion(review),StaffQuizAppendOutcome.uncertain);
      }
      expect(review.mayCheck,!receiptKnown);
      fixture.unchangedAppendPoint=false;
      expect(await checkQuestion(review),receiptKnown?StaffQuizAppendOutcome.uncertain:StaffQuizAppendOutcome.observed);
      expect(await confirmQuestion(review),StaffQuizAppendOutcome.notSent);
      expect(fixture.appendWrites,1);
    });
  }

  test('contradictory subsequent known paper latches no further resolution or resend',() async {
    final selected=await existingDraft(), review=await reviewQuestion(selected);
    fixture.mode='wrong appended';
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.uncertain);
    expect(review.mayCheck,isFalse);
    final before=List<String>.of(fixture.paths);
    fixture.mode='good';
    expect(await checkQuestion(review),StaffQuizAppendOutcome.uncertain);
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.notSent);
    expect(fixture.paths,before); expect(fixture.appendWrites,1);
  });

  test('append original review lifetime cancellation aborts held owned POST and erases answer proposal',() async {
    final selected=await existingDraft(), lifetime=CancelToken(), caller=CancelToken();
    final review=await reviewQuestion(selected,cancel:lifetime);
    fixture.heldAppend=Completer<void>();
    final pending=directory.confirmAssignedQuizAppend(school,review,confirmed:true,cancel:caller);
    for(var i=0;i<100&&fixture.pendingAppend==null;i++) {
      await Future<void>.delayed(const Duration(milliseconds:2));
    }
    expect(fixture.pendingAppend,isNotNull);
    lifetime.cancel();
    expect(await pending.timeout(const Duration(seconds:2)),StaffQuizAppendOutcome.uncertain);
    expect(fixture.pendingAppend?.cancelToken?.isCancelled,isTrue);
    expect(caller.isCancelled,isFalse);
    expect(review.prompt,isNull); expect(review.choiceCount,0); expect(review.correctIndex,isNull);
    fixture.heldAppend!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(await confirmQuestion(review),StaffQuizAppendOutcome.notSent);
    expect(fixture.appendWrites,1);
  });

  for (final loss in ['raw suspension','rotation']) {
    test('append owned exact predispatch paper detaches on $loss with no POST',() async {
      final selected=await existingDraft(), review=await reviewQuestion(selected);
      fixture.allowCreation=true; fixture.silentPath=_paper;
      final caller=CancelToken();
      final outcome=directory.confirmAssignedQuizAppend(school,review,confirmed:true,cancel:caller);
      await waitSilent();
      await Future<void>.delayed(Duration.zero);
      if(loss=='raw suspension') {
        session.suspendProtectedReads();
      } else {
        await session.access(rejected:await session.access());
      }
      expect(await outcome.timeout(const Duration(seconds:2)),StaffQuizAppendOutcome.notSent);
      await fixture.silentDetached!.future.timeout(const Duration(seconds:2));
      expect(caller.isCancelled,isFalse); expect(review.prompt,isNull); expect(review.correctIndex,isNull);
      expect(fixture.appendWrites,0);
      await fixture.silentBody!.close();
    });
  }

  Future<void> openAppend(WidgetTester tester) async {
    fixture.allowAppend=true; fixture.quizState='DRAFT'; fixture.quizRevision=1; fixture.questionCount=1;
    await openAuthorList(tester);
    await tapText(tester,'Synthetic quiz');
    await tapText(tester,'Review append one private question');
    Future<void> enter(String label,String value) async {
      final target=find.widgetWithText(TextField,label);
      for(var i=0;i<12&&target.hitTestable().evaluate().isEmpty;i++) {
        await tester.drag(find.byType(Scrollable).first,const Offset(0,-120));
        await tester.pumpAndSettle();
      }
      expect(target.hitTestable(),findsOneWidget);
      await tester.enterText(target.hitTestable(),value);
      await tester.pumpAndSettle();
    }
    await enter('Question prompt','New prompt');
    await enter('Choice 1','First choice');
    await enter('Choice 2','Second choice');
    await tapText(tester,'Choice 2 is correct');
    await tapText(tester,'Review exact new question');
    expect(find.text('New prompt'),findsOneWidget);
    expect(find.text('Second choice · Correct answer'),findsOneWidget);
  }

  testWidgets('reviewed private append UI requires deliberate single confirmation', (tester) async {
    await openAppend(tester);
    expect(fixture.appendWrites,0);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Append reviewed private question')).onPressed,isNull);
    await tapText(tester,'I confirm appending this exact question once.');
    await tapText(tester,'Append reviewed private question');
    expect(find.text('Exact private question append confirmed by receipt and read-back.'),findsOneWidget);
    expect(find.text('Second choice · Correct answer'),findsNothing);
    expect(fixture.appendWrites,1);
    expect(find.text('Publish quiz'),findsNothing);
  });

  testWidgets('raw suspension erases reviewed answer and no append is sent',(tester) async {
    await openAppend(tester);
    final before=List<String>.of(fixture.paths);
    session.suspendProtectedReads();
    await tester.pumpAndSettle();
    expect(find.text('Second choice · Correct answer'),findsNothing);
    expect(find.text('New prompt'),findsNothing);
    expect(find.text('Append reviewed private question'),findsNothing);
    expect(fixture.paths,before); expect(fixture.appendWrites,0);
  });

  Future<StaffQuizAuthorPaper> publicationDraft()async{
    fixture.allowPublication=true;fixture.quizState='DRAFT';fixture.quizRevision=1;fixture.questionCount=1;
    return paper((await list()).rows.single);
  }
  Future<ReviewedAssignedQuizPublication> reviewPublication(StaffQuizAuthorPaper selected,{CancelToken? cancel})async=>
    directory.reviewAssignedQuizPublication(school,course,selected,await session.access(),cancel:cancel??CancelToken());
  Future<StaffQuizPublicationOutcome> publish(ReviewedAssignedQuizPublication review,{bool confirmed=true})=>
    directory.confirmAssignedQuizPublication(school,review,confirmed:confirmed,cancel:CancelToken());
  Future<StaffQuizPublicationOutcome> checkPublication(ReviewedAssignedQuizPublication review)=>
    directory.checkAssignedQuizPublication(school,review,cancel:CancelToken());

  test('exact nonempty DRAFT publication sends one CAS and preserves immutable paper',()async{
    final selected=await publicationDraft(),review=await reviewPublication(selected);
    final peer=await reviewPublication(selected),append=await reviewQuestion(selected);
    expect(review.expectedRevision,1);expect(review.questionCount,1);
    expect(await publish(review,confirmed:false),StaffQuizPublicationOutcome.notSent);
    expect(await publish(review),StaffQuizPublicationOutcome.recorded);
    expect(await publish(peer),StaffQuizPublicationOutcome.notSent);
    expect(await confirmQuestion(append),StaffQuizAppendOutcome.notSent);
    expect(await publish(review),StaffQuizPublicationOutcome.notSent);
    expect(fixture.publicationWrites,1);expect(fixture.appendWrites,0);
  });

  test('empty and published papers cannot enter publication review; exact changed draft never sent',()async{
    fixture.quizState='DRAFT';fixture.quizRevision=0;fixture.questionCount=0;
    final empty=await paper((await list()).rows.single);
    expect(directory.canReviewAssignedQuizPublication(school,course,empty,await session.access()),isFalse);
    final selected=await publicationDraft(),review=await reviewPublication(selected);
    fixture.quizRevision=2;fixture.questionCount=2;
    expect(await publish(review),StaffQuizPublicationOutcome.notSent);
    fixture.quizState='PUBLISHED';fixture.quizRevision=3;
    final frozen=await paper((await list()).rows.single);
    expect(directory.canReviewAssignedQuizPublication(school,course,frozen,await session.access()),isFalse);
    expect(fixture.publicationWrites,0);
  });

  test('lost receipt uses exact selected GET-only resolution with no resend',()async{
    final review=await reviewPublication(await publicationDraft());
    fixture.dropPublicationReceipt=true;
    expect(await publish(review),StaffQuizPublicationOutcome.uncertain);
    expect(await checkPublication(review),StaffQuizPublicationOutcome.observed);
    expect(await publish(review),StaffQuizPublicationOutcome.notSent);
    expect(fixture.publicationWrites,1);
  });
  test('contradictory frozen paper prevents later observation or resend',()async{
    final review=await reviewPublication(await publicationDraft());
    fixture.wrongPublishedPaper=true;
    expect(await publish(review),StaffQuizPublicationOutcome.uncertain);
    fixture.wrongPublishedPaper=false;
    final before=fixture.paths.length;
    expect(await checkPublication(review),StaffQuizPublicationOutcome.uncertain);
    expect(await publish(review),StaffQuizPublicationOutcome.notSent);
    expect(fixture.paths.length,before);expect(fixture.publicationWrites,1);
  });
  test('raw suspension scrubs publication review before dispatch',()async{
    final review=await reviewPublication(await publicationDraft());
    session.suspendProtectedReads();
    expect(review.quizTitle,isNull);expect(review.expectedRevision,isNull);expect(review.questionCount,isNull);
    expect(await publish(review),StaffQuizPublicationOutcome.notSent);
    expect(fixture.publicationWrites,0);
  });

  for(final fault in ['duplicate membership key','duplicate permission','duplicate class key']){
    test('strict original-key scope proof rejects $fault before publication',()async{
      final review=await reviewPublication(await publicationDraft());
      fixture.publicationProofFault=fault;
      expect(await publish(review),StaffQuizPublicationOutcome.notSent);
      expect(fixture.publicationWrites,0);
    });
    test('post receipt $fault cannot report a recorded publication',()async{
      final review=await reviewPublication(await publicationDraft());
      fixture.publicationProofFault=fault;fixture.faultPostPublicationOnly=true;
      expect(await publish(review),StaffQuizPublicationOutcome.uncertain);
      expect(fixture.publicationWrites,1);
      fixture.publicationProofFault=null;
      expect(await checkPublication(review),StaffQuizPublicationOutcome.observed);
      expect(await publish(review),StaffQuizPublicationOutcome.notSent);
      expect(fixture.publicationWrites,1);
    });
  }
  for(final known in [true,false]){
    test('unchanged predecessor after publication receipt known $known',()async{
      final review=await reviewPublication(await publicationDraft());
      fixture.dropPublicationReceipt=!known;fixture.unchangedPublicationPoint=true;
      expect(await publish(review),StaffQuizPublicationOutcome.uncertain);
      expect(await checkPublication(review),StaffQuizPublicationOutcome.uncertain);
      fixture.unchangedPublicationPoint=false;
      final before=fixture.paths.length;
      expect(await checkPublication(review),known?StaffQuizPublicationOutcome.uncertain:StaffQuizPublicationOutcome.observed);
      if(known){expect(fixture.paths.length,before);}
      expect(await publish(review),StaffQuizPublicationOutcome.notSent);
      expect(fixture.publicationWrites,1);
    });
  }
  for(final rotate in [true,false]){
    test('held private publication body detaches and clears owner after scope loss $rotate',()async{
      final review=await reviewPublication(await publicationDraft());
      fixture.heldPublicationBody=true;
      final result=publish(review);
      for(var i=0;i<100&&fixture.publicationBody==null;i++){
        await Future<void>.delayed(const Duration(milliseconds:10));
      }
      expect(fixture.publicationBody,isNotNull);
      if(rotate){await session.access(rejected:await session.access());}
      else{session.suspendProtectedReads();}
      expect(await result.timeout(const Duration(seconds:2)),StaffQuizPublicationOutcome.uncertain);
      await fixture.publicationDetached!.future.timeout(const Duration(seconds:2));
      expect(fixture.pendingPublication?.cancelToken?.isCancelled,isTrue);
      expect(review.questionCount,isNull);expect(review.quizTitle,isNull);
      expect(await publish(review),StaffQuizPublicationOutcome.notSent);
      expect(await checkPublication(review),StaffQuizPublicationOutcome.uncertain);
      expect(fixture.publicationWrites,1);
      await fixture.publicationBody!.close();
    });
  }
  testWidgets('quiz publication requires explicit confirmation and does not expose answer key in review',(tester)async{
    fixture.allowPublication=true;fixture.quizState='DRAFT';fixture.quizRevision=1;fixture.questionCount=1;
    await openAuthorList(tester);await tapText(tester,'Synthetic quiz');
    await tapText(tester,'Review publication of selected quiz');
    expect(find.text('Reviewed draft revision: 1'),findsOneWidget);
    expect(find.text('Reviewed question count: 1'),findsOneWidget);
    expect(find.textContaining('Correct answer'),findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Publish reviewed quiz once')).onPressed,isNull);
    await tapText(tester,'Confirm publication of this exact quiz paper once');
    await tapText(tester,'Publish reviewed quiz once');
    expect(find.text('Exact frozen quiz publication confirmed by receipt and current paper readback.'),findsOneWidget);
    expect(fixture.publicationWrites,1);
  });

}
