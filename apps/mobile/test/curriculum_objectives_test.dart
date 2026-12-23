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
    show AppLifecycleState, FilledButton, Scrollable, Size, TextField;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId';
const _cap = '$_root/curriculum-objectives/capabilities';
const _years = '$_root/academic-years';
const _grant = 'curriculum_objectives.read';
const _grants = [_grant, 'academics.read'];
final _member = {...activeMember, 'permissions': _grants};
String _id(int n) => '0f1b742a-0fac-4a65-93c4-${n.toString().padLeft(12, '0')}';
String _classes(int year) => '$_years/${_id(year)}/classes';
String _terms(int year) => '$_years/${_id(year)}/terms';
String _subjects(int year) => '$_years/${_id(year)}/subjects';
final _exact =
    '$_years/${_id(1)}/terms/${_id(21)}'
    '/classes/${_id(11)}/subjects/${_id(31)}/curriculum-objectives';
final _context = '$_exact/context';
final _published = '$_exact/published';
final _draft = '$_exact/draft';
const _draftGrant = 'curriculum_objectives.draft';
const _draftText = 'Compare two synthetic diagrams.';
final _draftMember = {..._member, 'permissions': [..._grants, _draftGrant]};

Map<String, Object?> _capability({bool read = true}) => {
  'canRead': read,
  'canDraft': true,
  'canPublish': true,
};
Map<String, Object?> _year(int n) => {
  'id': _id(n),
  'label': 'Learning year $n',
  'startsOn': '2028-01-01',
  'endsOn': '2028-12-31',
};
Map<String, Object?> _classRow(int n) => {
  'id': _id(10 + n),
  'yearId': _id(n),
  'label': 'Learning class $n',
  'section': 'East',
};
Map<String, Object?> _term(int n) => {
  'id': _id(20 + n),
  'label': 'Spring term $n',
  'startsOn': '2028-02-29',
  'endsOn': '2028-05-31',
};
Map<String, Object?> _subject(int n) => {
  'id': _id(30 + n),
  'label': 'Geometry $n',
  'code': 'MATH-$n',
};
const _objectiveRows = [
  'Apply a geometric model to compare shapes.',
  'Explain the symmetry of a simple pattern.',
];
Map<String, Object?> _snapshot([List<Object?> items = _objectiveRows]) => {
  'snapshotId': _id(40),
  'objectives': items,
};
const _metadata = {
  'academicYearLabel': 'Learning year 1',
  'termLabel': 'Spring term 1',
  'classLabel': 'Learning class 1',
  'section': 'East',
  'subjectCode': 'MATH-1',
  'subjectLabel': 'Geometry 1',
};
(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _cap => (200, _capability()),
  _years => (200, [_year(1), _year(2)]),
  _ when r.path == _classes(1) => (200, [_classRow(1)]),
  _ when r.path == _classes(2) => (200, [_classRow(2)]),
  _ when r.path == _terms(1) => (200, [_term(1)]),
  _ when r.path == _terms(2) => (200, [_term(2)]),
  _ when r.path == _subjects(1) => (200, [_subject(1)]),
  _ when r.path == _subjects(2) => (200, [_subject(2)]),
  _ when r.path == _context => (200, _metadata),
  _ when r.path == _published => (200, _snapshot()),
  _ => (404, null),
};

class _DraftAdapter extends DirectoryAdapter {
  _DraftAdapter() : super(_standard);
  bool revokeAfterDraft = false;
  bool receivedDraft = false;
  Completer<void>? pendingDraft;
  bool largeBody = false, draftAlreadyPublished = false;
  String draftMediaType = 'application/json';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    final (code, body) = switch (path) {
      membershipPath => (
        200,
        [if (receivedDraft && revokeAfterDraft) _member else _draftMember],
      ),
      _ when path == _draft => (
        200,
        {
          'snapshotId': _id(41),
          'revision': 2,
          'objectives': [_draftText],
          'publishedId': _id(draftAlreadyPublished ? 41 : 40),
          'canPublish': false,
          'canWithdraw': false,
        },
      ),
      _ => _standard(options),
    };
    if (path == _draft) {
      receivedDraft = true;
      await pendingDraft?.future;
    }
    final padding = path == _draft && largeBody
        ? String.fromCharCodes(List.filled(24577, 0x20))
        : '';
    return ResponseBody.fromString(
      '$padding${jsonEncode(body)}',
      code,
      headers: {
        Headers.contentTypeHeader: [
          if (path == _draft) draftMediaType else 'application/json',
        ],
        'cache-control': ['no-store'],
      },
    );
  }
}


final _publisherMember = {..._member, 'permissions': [..._grants, 'curriculum_objectives.publish']};
final _publish = '$_exact/publish';

class _PublishAdapter extends DirectoryAdapter {
  _PublishAdapter() : super(_standard);
  bool selfReview = false, published = false, revoked = false;
  bool rejectAfterCommit = false, foreignReceipt = false, wrongReadback = false;
  int revision = 2;
  String snapshot = _id(41);
  List<String> objectives = [_draftText];
  int sent = 0;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(options);
    final path = options.path;
    (int, Object?) response;
    if (path == membershipPath) {
      response = (200, [revoked ? _draftMember : _publisherMember]);
    } else if (path == _draft) {
      response = (200, {
        'snapshotId': snapshot,
        'revision': revision,
        'objectives': objectives,
        'publishedId': published && !wrongReadback ? snapshot : _id(40),
        'canPublish': !selfReview && !published && !revoked,
        'canWithdraw': !revoked,
      });
    } else if (path == _publish) {
      sent++;
      published = true;
      revision++;
      if (rejectAfterCommit) {
        throw DioException.connectionError(requestOptions: options, reason: 'Synthetic lost response');
      }
      response = (200, {'snapshotId': foreignReceipt ? _id(42) : snapshot, 'revision': revision});
    } else {
      response = _standard(options);
    }
    return ResponseBody.fromString(jsonEncode(response.$2), response.$1, headers: {
      Headers.contentTypeHeader: ['application/json'],
      'cache-control': ['no-store'],
    });
  }
}


class _AuthorAdapter extends DirectoryAdapter {
  _AuthorAdapter({this.present = true}) : super(_standard) {
    if (!present) revision = 0;
  }
  bool present, revoked = false, lost = false, normalized = false;
  bool both = false, publishEligible = false;
  int revision = 2, puts = 0, posts = 0;
  String snapshot = _id(41);
  String? published = _id(40);
  List<String> objectives = [_draftText];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(options);
    final path = options.path;
    (int, Object?) response;
    if (path == membershipPath) {
      response = (200, [revoked ? _member : both
          ? {..._draftMember, 'permissions': [..._grants, _draftGrant, 'curriculum_objectives.publish']}
          : _draftMember]);
    } else if (path == _draft && options.method == 'PUT') {
      puts++;
      final input = options.data is String ? jsonDecode(options.data as String) : options.data;
      final row = input as Map;
      revision++;
      snapshot = _id(50 + puts);
      if (!present) published = null;
      present = true;
      objectives = List<String>.from(row['objectives'] as List);
      if (normalized) objectives = ['Canonical changed text.'];
      if (lost) {
        throw DioException.connectionError(requestOptions: options, reason: 'Synthetic lost response');
      }
      response = (200, {'snapshotId': snapshot, 'revision': revision});
    } else if (path == _draft) {
      response = !present ? (404, null) : (200, {
        'snapshotId': snapshot, 'revision': revision, 'objectives': objectives,
        'publishedId': published, 'canPublish': publishEligible, 'canWithdraw': false,
      });
    } else if (path == _publish) {
      posts++;
      response = (403, null);
    } else {
      response = _standard(options);
    }
    return ResponseBody.fromString(jsonEncode(response.$2), response.$1, headers: {
      Headers.contentTypeHeader: ['application/json'], 'cache-control': ['no-store'],
    });
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final forbidden = failure(DirectoryFailureKind.forbidden);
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

  Future<CurriculumSelection> selection() async {
    final year = (await directory.curriculumYears(school)).first;
    final course = (await directory.curriculumClasses(school, year)).single;
    final term = (await directory.curriculumTerms(school, course)).single;
    final subject = (await directory.curriculumSubjects(
      school,
      course,
      term,
    )).single;
    return CurriculumSelection.review(course, term, subject)!;
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      145,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tap(tester, 'Published curriculum objectives');
  }

  Future<void> choose(WidgetTester tester) async {
    await tap(tester, 'Learning year 1');
    await tap(tester, 'Learning class 1 · Section East');
    await tap(tester, 'Spring term 1');
    await tap(tester, 'Geometry 1');
  }


  final publisher = SchoolMembership.fromJson(_publisherMember);
  Future<CurriculumDraftReview> exactReview(CurriculumSelection selected) =>
      directory.reviewCurriculumDraft(publisher, selected, cancel: CancelToken());
  Future<ReviewedCurriculumPublishOutcome> confirm(CurriculumSelection selected,
      CurriculumDraftReview review) => directory.publishReviewedCurriculumDraft(
          publisher, selected, review, cancel: CancelToken());

  testWidgets('explicit known subjects select only reviewed count request and preserve null', (tester) async {
    final path='$_years/${_id(1)}/terms/${_id(21)}/classes/${_id(11)}/curriculum-objectives/selected-publication-summary';
    final adapter=DirectoryAdapter((request){
      if(request.path==_subjects(1))return (200,[_subject(1),_subject(2),_subject(3)]);
      if(request.path==path){
        return (200,{'schoolId':schoolId,'yearId':_id(1),'termId':_id(21),'classId':_id(11),
          'subjects':[{'subjectId':_id(31),'publishedObjectiveCount':2},
            {'subjectId':_id(32),'publishedObjectiveCount':null}]});
      }
      return _standard(request);
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse:(r,h){
      r.headers.set('Cache-Control','no-store');h.next(r);
    }));
    await open(tester,adapter);
    await tap(tester,'Learning year 1');
    await tap(tester,'Learning class 1 · Section East');
    await tap(tester,'Spring term 1');
    final catalogueReads=adapter.requests.where((r)=>r.path==_subjects(1)).length;
    expect(catalogueReads,1);
    await tap(tester,'Review selected published objective counts');
    expect(adapter.requests.where((r)=>r.path==path),isEmpty);
    expect(adapter.requests.where((r)=>r.path==_subjects(1)),hasLength(catalogueReads));
    final check=find.widgetWithText(FilledButton,'Check exact selected publication counts');
    expect(tester.widget<FilledButton>(check).onPressed,isNull);
    await tap(tester,'Geometry 1');
    await tap(tester,'Geometry 2');
    expect(adapter.requests.where((r)=>r.path==path),isEmpty);
    expect(tester.widget<FilledButton>(check).onPressed,isNotNull);
    await tap(tester,'Check exact selected publication counts');
    final request=adapter.requests.where((r)=>r.path==path).single;
    expect(request.method,'POST');
    expect(request.queryParameters,isEmpty);
    expect(request.data,{'subjectIds':[_id(31),_id(32)]});
    final count=find.text('Published objectives: 2');
    await tester.scrollUntilVisible(count,120,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(count,findsOneWidget);
    final absent=find.text('No current published snapshot');
    await tester.scrollUntilVisible(absent,120,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(absent,findsOneWidget);
    expect(find.text('Geometry 3 · MATH-3'),findsNothing);
    expect(adapter.requests.where((r)=>r.path.endsWith('/published')||r.path.endsWith('/draft')),isEmpty);
    await tester.scrollUntilVisible(find.text('Return to subject selection'),-140,
      scrollable:find.byType(Scrollable).first);
    await tester.pump();
    await tester.tap(find.text('Return to subject selection').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Choose configured subject'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==path),hasLength(1));
    expect(adapter.requests.where((r)=>r.method=='POST'),hasLength(1));
  });

  testWidgets('publisher explicitly confirms exact immutable draft, observes receipt and pointer', (tester) async {
    final adapter = _PublishAdapter();
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Review exact staff draft');
    await tap(tester, 'Review exact curriculum publication');
    expect(adapter.sent, 0);
    await tap(tester, 'Confirm publish this exact draft');
    expect(adapter.sent, 1);
    expect(find.textContaining('matching published pointer observed'), findsOneWidget);
    final request = adapter.requests.singleWhere((request) => request.path == _publish);
    expect(request.method, 'POST');
    final body = request.data is String ? jsonDecode(request.data as String) : request.data;
    expect(body, {'expectedRevision': 2, 'snapshotId': _id(41)});
    expect(adapter.requests.where((r) => r.path == _draft), hasLength(3));
  });

  test('server self-author flag forbids sends, despite publisher grant', () async {
    final adapter = _PublishAdapter()..selfReview = true;
    await signIn(adapter);
    final selected = await selection();
    final review = await exactReview(selected);
    expect(review.canPublish, isFalse);
    expect(await confirm(selected, review), ReviewedCurriculumPublishOutcome.notSent);
    expect(adapter.sent, 0);
  });

  test('stale reviewed revision and revoked grant each withhold dispatch', () async {
    final adapter = _PublishAdapter();
    await signIn(adapter);
    final selected = await selection();
    final review = await exactReview(selected);
    expect(review.canPublish, isTrue);
    adapter.revision = 3;
    expect(await confirm(selected, review), ReviewedCurriculumPublishOutcome.notSent);
    final current = await exactReview(selected);
    adapter.revoked = true;
    expect(await confirm(selected, current), ReviewedCurriculumPublishOutcome.notSent);
    expect(adapter.sent, 0);
  });

  for (final issue in ['lost', 'foreign receipt', 'wrong pointer']) {
    test('$issue does not infer success or dispatch again after fresh review', () async {
      final adapter = _PublishAdapter();
      await signIn(adapter);
      final selected = await selection();
      final review = await exactReview(selected);
      adapter.rejectAfterCommit = issue == 'lost';
      adapter.foreignReceipt = issue == 'foreign receipt';
      adapter.wrongReadback = issue == 'wrong pointer';
      expect(await confirm(selected, review), ReviewedCurriculumPublishOutcome.uncertain);
      expect(adapter.sent, 1);
      // Even if the native pointer still looks pending, the opaque account
      // session fence prevents another mutation in this exact selection.
      adapter.published = false;
      final again = await exactReview(selected);
      expect(again.publishAttempted, isTrue);
      expect(again.canPublish, isFalse);
      expect(await confirm(selected, again), ReviewedCurriculumPublishOutcome.notSent);
      expect(adapter.sent, 1);
    });
  }


  final author = SchoolMembership.fromJson(_draftMember);
  Future<ReviewedCurriculumAuthorDraft> authorReview(CurriculumSelection selected) =>
      directory.reviewCurriculumAuthorDraft(author, selected, cancel: CancelToken());
  Future<ReviewedCurriculumAuthorOutcome> authorSave(CurriculumSelection selected,
      ReviewedCurriculumAuthorDraft review, List<String> objectives) =>
      directory.saveReviewedCurriculumAuthorDraft(author, selected, review, objectives,
          cancel: CancelToken());

  testWidgets('first exact author draft needs explicit ordered confirmation, no publication', (tester) async {
    final adapter = _AuthorAdapter(present: false);
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Author exact curriculum draft');
    await tap(tester, 'Check current exact draft');
    await tester.scrollUntilVisible(find.byType(TextField), 120,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byType(TextField), 'Compare shapes.\nExplain symmetry.');
    await tap(tester, 'Review exact author text');
    expect(adapter.puts, 0);
    await tap(tester, 'Confirm save exact private draft');
    expect(adapter.puts, 1);
    expect(adapter.posts, 0);
    expect(find.textContaining('matching current private draft observed'), findsOneWidget);
    final sent = adapter.requests.singleWhere((r) => r.method == 'PUT');
    final input = sent.data is String ? jsonDecode(sent.data as String) : sent.data;
    expect(input, {'expectedRevision': 0, 'objectives': ['Compare shapes.', 'Explain symmetry.']});
  });

  test('confirmed author may explicitly review next revision, published pointer remains unchanged', () async {
    final adapter = _AuthorAdapter();
    await signIn(adapter);
    final selected = await selection();
    final first = await authorReview(selected);
    expect(first.firstDraft, isFalse);
    expect(await authorSave(selected, first, ['Compare shapes.']), ReviewedCurriculumAuthorOutcome.recorded);
    expect(await authorSave(selected, first, ['Stale review.']), ReviewedCurriculumAuthorOutcome.notSent);
    final next = await authorReview(selected);
    expect(next.canRevise, isTrue);
    expect(await authorSave(selected, next, ['Explain symmetry.']), ReviewedCurriculumAuthorOutcome.recorded);
    expect(adapter.puts, 2);
    expect(adapter.posts, 0);
    expect(adapter.published, _id(40));
  });

  test('invalid text and current revocation never dispatch an author draft', () async {
    final adapter = _AuthorAdapter();
    await signIn(adapter);
    final selected = await selection();
    final first = await authorReview(selected);
    for (final input in [
      <String>[], ['Compare shapes.', 'compare shapes.'], [' trailing '],
      ['<b>test</b>'], [String.fromCharCode(0xd800)], ['a\u0000b'],
    ]) {
      expect(await authorSave(selected, first, input), ReviewedCurriculumAuthorOutcome.notSent);
    }
    adapter.revoked = true;
    expect(await authorSave(selected, first, ['Compare shapes.']), ReviewedCurriculumAuthorOutcome.notSent);
    expect(adapter.puts, 0);
  });

  for (final lost in [true, false]) {
    test('author uncertain ${lost ? "lost receipt" : "changed canonical text"} fences same selection', () async {
      final adapter = _AuthorAdapter()..lost = lost;
      adapter.normalized = !lost;
      await signIn(adapter);
      final selected = await selection();
      final initial = await authorReview(selected);
      expect(await authorSave(selected, initial, ['Compare geometric forms.']),
          ReviewedCurriculumAuthorOutcome.uncertain);
      final fresh = await authorReview(selected);
      expect(fresh.attempted, isTrue);
      expect(fresh.canRevise, isFalse);
      expect(await authorSave(selected, fresh, ['Another revision.']), ReviewedCurriculumAuthorOutcome.notSent);
      expect(adapter.puts, 1);
      expect(adapter.posts, 0);
    });
  }


  test('uncertain author request also fences publication for the same account and exact scope', () async {
    final adapter = _AuthorAdapter()..both = true;
    await signIn(adapter);
    final selected = await selection();
    final actor = SchoolMembership.fromJson({
      ..._draftMember, 'permissions': [..._grants, _draftGrant, 'curriculum_objectives.publish'],
    });
    final draft = await directory.reviewCurriculumAuthorDraft(actor, selected,
        cancel: CancelToken());
    adapter.lost = true;
    expect(await directory.saveReviewedCurriculumAuthorDraft(actor, selected, draft,
        ['Compare new shapes.'], cancel: CancelToken()), ReviewedCurriculumAuthorOutcome.uncertain);
    // A stale-response simulation offers publication eligibility afterwards;
    // the same local opaque tuple fence still blocks an opposing mutation.
    adapter.publishEligible = true;
    final publish = await directory.reviewCurriculumDraft(actor, selected, cancel: CancelToken());
    expect(publish.publishAttempted, isTrue);
    expect(publish.canPublish, isFalse);
    expect(await directory.publishReviewedCurriculumDraft(actor, selected, publish,
        cancel: CancelToken()), ReviewedCurriculumPublishOutcome.notSent);
    expect(adapter.puts, 1);
    expect(adapter.posts, 0);
  });


  test('confirmed publication invalidates every pre-confirmation review even if stale pointer reappears', () async {
    final adapter = _PublishAdapter();
    await signIn(adapter);
    final selected = await selection();
    final first = await exactReview(selected), held = await exactReview(selected);
    expect(await confirm(selected, first), ReviewedCurriculumPublishOutcome.recorded);
    // Deliberately stale synthetic wire; even a different held review object
    // cannot dispatch after another operation advanced the local epoch.
    adapter.published = false;
    adapter.revision = 2;
    expect(await confirm(selected, first), ReviewedCurriculumPublishOutcome.notSent);
    expect(await confirm(selected, held), ReviewedCurriculumPublishOutcome.notSent);
    expect(adapter.sent, 1);
  });

  test('confirmed author invalidates another held exact review before fresh revision review', () async {
    final adapter = _AuthorAdapter();
    await signIn(adapter);
    final selected = await selection();
    final first = await authorReview(selected), held = await authorReview(selected);
    expect(await authorSave(selected, first, ['Compare shapes.']), ReviewedCurriculumAuthorOutcome.recorded);
    final changedSnapshot = adapter.snapshot;
    // Old pointer reappears only in the synthetic transport, never as an
    // invitation to dispatch a held review.
    adapter.snapshot = _id(41);
    adapter.revision = 2;
    adapter.objectives = [_draftText];
    expect(await authorSave(selected, held, ['Old held review.']), ReviewedCurriculumAuthorOutcome.notSent);
    expect(adapter.puts, 1);
    adapter.snapshot = changedSnapshot;
    adapter.revision = 3;
    adapter.objectives = ['Compare shapes.'];
    final next = await authorReview(selected);
    expect(next.canRevise, isTrue);
    expect(await authorSave(selected, next, ['Explain symmetry.']), ReviewedCurriculumAuthorOutcome.recorded);
    expect(adapter.puts, 2);
  });


  test('nil draft identity or case-insensitive duplicate read-only text never permits publication', () async {
    final adapter = _PublishAdapter();
    await signIn(adapter);
    final selected = await selection();
    adapter.snapshot = '00000000-0000-0000-0000-000000000000';
    final nil = await exactReview(selected);
    expect(nil.objectives, [_draftText]);
    expect(nil.canPublish, isFalse);
    expect(await confirm(selected, nil), ReviewedCurriculumPublishOutcome.notSent);
    adapter.snapshot = _id(41);
    adapter.objectives = ['Compare shapes.', 'compare shapes.'];
    final duplicates = await exactReview(selected);
    expect(duplicates.objectives, adapter.objectives);
    expect(duplicates.canPublish, isFalse);
    expect(await confirm(selected, duplicates), ReviewedCurriculumPublishOutcome.notSent);
    expect(adapter.sent, 0);
  });

  testWidgets('staff draft is explicit, exact and read only', (tester) async {
    final adapter = _DraftAdapter();
    await open(tester, adapter);
    await choose(tester);
    expect(adapter.receivedDraft, isFalse);
    await tap(tester, 'Review exact staff draft');
    expect(find.text('Staff curriculum draft'), findsOneWidget);
    expect(find.textContaining(_draftText), findsOneWidget);
    expect(
      find.textContaining('not the currently published snapshot'),
      findsOneWidget,
    );
    expect(adapter.requests.where((r) => r.path == _draft), hasLength(1));
    expect(adapter.requests.where((r) => r.path == _published), isEmpty);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('readers never request or see the staff draft', (tester) async {
    final adapter = DirectoryAdapter(_standard);
    await open(tester, adapter);
    await choose(tester);
    expect(find.text('Review exact staff draft'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _draft), isEmpty);
  });

  testWidgets('late staff draft permission loss withholds all objectives', (
    tester,
  ) async {
    final adapter = _DraftAdapter()..revokeAfterDraft = true;
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Review exact staff draft');
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.textContaining(_draftText), findsNothing);
    expect(adapter.requests.where((r) => r.path == _draft), hasLength(1));
    expect(adapter.requests.last.path, membershipPath);
  });

  testWidgets('an existing published pointer is not a publish action', (
    tester,
  ) async {
    final adapter = _DraftAdapter()..draftAlreadyPublished = true;
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Review exact staff draft');
    expect(
      find.text('This draft matches the currently published snapshot.'),
      findsOneWidget,
    );
    expect(adapter.requests.where((r) => r.path == _published), isEmpty);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('locking cancels pending private draft and never resumes it', (
    tester,
  ) async {
    final pending = Completer<void>();
    final adapter = _DraftAdapter()..pendingDraft = pending;
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Review exact staff draft', settle: false);
    for (var i = 0; i < 25 && !adapter.receivedDraft; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final request = adapter.requests.singleWhere((r) => r.path == _draft);
    expect(find.textContaining(_draftText), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining(_draftText), findsNothing);
    expect(find.text('Review curriculum selection'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _draft), hasLength(1));
  });

  testWidgets('valid JSON beyond the private draft byte cap is not shown', (
    tester,
  ) async {
    final adapter = _DraftAdapter()..largeBody = true;
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Review exact staff draft');
    expect(find.text('A staff draft could not be verified'), findsOneWidget);
    expect(find.textContaining(_draftText), findsNothing);
    expect(adapter.requests.last.path, _draft);
  });

  testWidgets('a draft response declaring a non-UTF-8 charset is not shown', (
    tester,
  ) async {
    final adapter = _DraftAdapter()
      ..draftMediaType = 'application/json; charset=iso-8859-1';
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Review exact staff draft');
    expect(find.text('A staff draft could not be verified'), findsOneWidget);
    expect(find.textContaining(_draftText), findsNothing);
    expect(adapter.requests.last.path, _draft);
  });

  test(
    'independent academic and read grants, with affirmative capability before any picker',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (200, _capability(read: false)) : _standard(r),
      );
      await signIn(adapter);
      for (final permissions in [
        <String>[],
        [_grant],
        ['academics.read'],
      ]) {
        final insufficient = SchoolMembership.fromJson({
          ..._member,
          'permissions': permissions,
        });
        await expectLater(directory.curriculumYears(insufficient), forbidden);
      }
      expect(adapter.requests, isEmpty);
      await expectLater(directory.curriculumYears(school), forbidden);
      expect(adapter.requests.map((r) => r.path), [_cap]);
    },
  );

  test(
    'one exact school/year/class/term/subject selection and ordered snapshot only',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final selected = await selection();
      final published = await directory.publishedCurriculumObjectives(
        school,
        selected,
      );
      expect(published!.text, _objectiveRows);
      expect(adapter.requests.map((r) => r.path), [
        _cap,
        _years,
        _cap,
        _cap,
        _classes(1),
        _cap,
        _cap,
        _terms(1),
        _cap,
        _cap,
        _subjects(1),
        _cap,
        _cap,
        _context,
        _published,
        _cap,
      ]);
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store' &&
              r.queryParameters.isEmpty &&
              r.data == null,
        ),
        isTrue,
      );
    },
  );

  test(
    'cannot mix years, schools, directory authorities or app lock epochs',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final first = await selection();
      final year2 = (await directory.curriculumYears(school)).last;
      final class2 = (await directory.curriculumClasses(school, year2)).single;
      final term2 = (await directory.curriculumTerms(school, class2)).single;
      final subject2 = (await directory.curriculumSubjects(
        school,
        class2,
        term2,
      )).single;
      final before = adapter.requests.length;
      expect(
        CurriculumSelection.review(first.course, term2, first.subject),
        isNull,
      );
      expect(
        CurriculumSelection.review(first.course, first.term, subject2),
        isNull,
      );
      await expectLater(
        directory.curriculumSubjects(school, first.course, term2),
        forbidden,
      );
      await expectLater(
        directory.publishedCurriculumObjectives(
          SchoolMembership.fromJson({...otherMember, 'permissions': _grants}),
          first,
        ),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).publishedCurriculumObjectives(school, first),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.publishedCurriculumObjectives(school, first),
        forbidden,
      );
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'metadata mismatch stops before content; post-read revocation suppresses results',
    () async {
      var mismatch = false;
      var revokeOnPublish = false;
      var published = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _context && mismatch) {
          return (200, {..._metadata, 'termLabel': 'Unselected term'});
        }
        if (r.path == _published) published = true;
        if (r.path == _cap && revokeOnPublish && published) return (403, null);
        return _standard(r);
      });
      await signIn(adapter);
      final chosen = await selection();
      mismatch = true;
      await expectLater(
        directory.publishedCurriculumObjectives(school, chosen),
        forbidden,
      );
      expect(adapter.requests.last.path, _context);
      expect(published, isFalse);
      mismatch = false;
      revokeOnPublish = true;
      await expectLater(
        directory.publishedCurriculumObjectives(school, chosen),
        forbidden,
      );
      expect(adapter.requests.last.path, _cap);
    },
  );

  test(
    'published projection rejects extra fields, duplicates, URLs, markup, bidi and long content',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final chosen = await selection();
      for (final record in [
        {..._snapshot(), 'draft': true},
        {..._snapshot(), 'snapshotId': 'not-a-uuid'},
        _snapshot([]),
        _snapshot(List.generate(13, (i) => 'Objective $i')),
        _snapshot(['A statement', 'A statement']),
        _snapshot(['<b>Use shapes</b>']),
        _snapshot(['Open https://example.test']),
        _snapshot(['Open example.test']),
        _snapshot(['Contact person@example.test']),
        _snapshot(['Do not use \u202e formatting']),
        _snapshot([' Keep this untrimmed']),
        _snapshot(['a' * 241]),
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _published ? (200, record) : _standard(r),
        );
        await expectLater(
          directory.publishedCurriculumObjectives(school, chosen),
          invalid,
        );
      }
    },
  );

  testWidgets(
    'large type requires reviewed exact tuple and shows ordered planning text without implying delivery',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      await choose(tester);
      expect(find.text('Review curriculum selection'), findsOneWidget);
      expect(
        adapter.requests.where(
          (r) => r.path == _context || r.path == _published,
        ),
        isEmpty,
      );
      await tap(tester, 'View published objectives');
      expect(
        find.textContaining('does not confirm subject allocation'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('2. ${_objectiveRows.last}').hitTestable(),
        110,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('1. ${_objectiveRows.first}'), findsOneWidget);
      expect(find.text('2. ${_objectiveRows.last}'), findsOneWidget);
      expect(find.text(_id(40)), findsNothing);
      expect(find.text('Draft'), findsNothing);
      expect(find.text('Learner roster'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'withdrawn snapshot disappears on explicit refresh; no draft fallback',
    (tester) async {
      var withdrawn = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _published && withdrawn ? (404, null) : _standard(r),
      );
      await open(tester, adapter);
      await choose(tester);
      await tap(tester, 'View published objectives');
      expect(find.text('1. ${_objectiveRows.first}'), findsOneWidget);
      withdrawn = true;
      await tap(tester, 'Refresh published objectives');
      expect(find.text('1. ${_objectiveRows.first}'), findsNothing);
      expect(
        find.text(
          'No published objectives are available for this exact selection.',
        ),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path.endsWith('/draft')), isEmpty);
    },
  );

  testWidgets(
    'lock discards a pending published result and clears selectors on resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _published ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await choose(tester);
      await tap(tester, 'View published objectives', settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _published; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _published);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _snapshot()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('1. ${_objectiveRows.first}'), findsNothing);
      expect(find.text('Review curriculum selection'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _published), hasLength(1));
    },
  );
}
