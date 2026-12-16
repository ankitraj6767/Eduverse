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
    show AppLifecycleState, Scrollable, Size;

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
