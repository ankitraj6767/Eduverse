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
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _id = '16374131-70d2-43c0-9c66-384276b91c25';
const _other = '16474131-70d2-43c0-9c66-384276b91c25';
const _root = '/api/v1/schools/$schoolId/staff-surveys';
const _caps = '$_root/capabilities';
const _exact = '$_root/$_id/results';
const _notice = 'Confidential, not anonymous. Combined results only.';
const _entry = 'Closed staff survey results';
const _submit = 'Check closed survey results';
const _title = 'Synthetic staff survey summary';
const _read = 'surveys.results.read';

class _ResultsFixture extends DirectoryAdapter {
  _ResultsFixture() : super((_) => (404, null));
  bool read = true, cap = true, lateDenied = false, latePolicy = false;
  bool manage = false, maximal = false;
  bool partial = false, public = false, mismatch = false;
  bool sparse = false, oneGroup = false, unexpectedTotal = false;
  bool extraHidden = false, badQuestionIndex = false, badChoiceIndex = false;
  int resultStatus = 200;
  Completer<void>? pending;
  bool returned = false;

  Iterable<RequestOptions> get surveyReads =>
      requests.where((request) => request.path.startsWith(_root));

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    var status = 200;
    Object? body;
    if (request.path == membershipPath) {
      body = [
        {
          ...activeMember,
          'permissions': [
            if (manage) 'surveys.manage',
            if (read && !(lateDenied && returned)) _read,
          ],
        },
      ];
    } else if (request.path == _caps) {
      body = {
        'canManage': manage,
        'canRespond': false,
        'canReadResults': cap,
        'privacyNotice': returned && latePolicy
            ? 'Confidential, not anonymous. Different current policy.'
            : _notice,
        'authorGuidance': 'Synthetic author guidance, never displayed here.',
      };
    } else if (request.path == _exact) {
      await pending?.future;
      returned = true;
      status = resultStatus;
      body = maximal
          ? {
              'id': _id,
              'title': _title,
              'privacyNotice': _notice,
              'questions': [
                for (var q = 0; q < 8; q++)
                  {
                    'questionIndex': q,
                    'prompt': List.filled(200, '漢').join(),
                    'status': 'AVAILABLE',
                    'counts': [
                      for (var c = 0; c < 5; c++)
                        {
                          'choiceIndex': c,
                          'label': "${List.filled(79, '漢').join()}$c",
                          'count': 5 + c,
                        },
                    ],
                  },
              ],
            }
          : {
              'id': mismatch ? _other : _id,
              'title': _title,
              'privacyNotice': _notice,
              if (unexpectedTotal) 'total': 123,
              'questions': [
                {
                  'questionIndex': badQuestionIndex ? 2 : 0,
                  'prompt': 'Which synthetic workflow helped?',
                  'status': 'AVAILABLE',
                  'counts': [
                    {
                      'choiceIndex': badChoiceIndex ? 1 : 0,
                      'label': 'Paper checklist',
                      'count': sparse ? 4 : 5,
                    },
                    {
                      'choiceIndex': 1,
                      'label': 'Daily conversation',
                      'count': oneGroup ? 0 : 6,
                    },
                  ],
                },
                {
                  'questionIndex': 1,
                  'prompt': 'Which synthetic topic should be discussed?',
                  'status': 'SUPPRESSED',
                  'counts': extraHidden
                      ? [
                          {
                            'choiceIndex': 0,
                            'label': 'Hidden synthetic choice one',
                            'count': 5,
                          },
                          {
                            'choiceIndex': 1,
                            'label': 'Hidden synthetic choice two',
                            'count': 6,
                          },
                        ]
                      : null,
                },
              ],
            };
    } else {
      status = 404;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json; charset=utf-8'],
        'cache-control': [
          public && request.path == _exact ? 'public' : 'no-store',
        ],
        if (partial && request.path == _exact)
          'content-range': ['bytes 0-3/99'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _ResultsFixture fixture;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    fixture = _ResultsFixture();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final control = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      control,
      145,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(control);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> workspace(WidgetTester tester) async {
    await signIn();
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
    await tap(tester, 'Oak Grove');
  }

  Future<void> read(WidgetTester tester, {bool settle = true}) async {
    await workspace(tester);
    expect(find.text('School notices'), findsOneWidget);
    expect(find.text('Edit staff survey drafts'), findsNothing);
    await tap(tester, _entry);
    expect(fixture.surveyReads, isEmpty);
    await tester.enterText(find.byType(TextField), _id);
    await tap(tester, _submit, settle: settle);
  }

  testWidgets(
    'results reader opens one verified closed aggregate without listing or totals',
    (tester) async {
      await read(tester);
      expect(find.text(_title), findsOneWidget);
      expect(find.text('Paper checklist: 5'), findsOneWidget);
      expect(find.text('Daily conversation: 6'), findsOneWidget);
      expect(
        find.text('Counts hidden under the survey privacy rules.'),
        findsOneWidget,
      );
      expect(find.text('Hidden synthetic choice one'), findsNothing);
      expect(find.text(_id), findsNothing);
      expect(find.textContaining('Synthetic author guidance'), findsNothing);
      expect(fixture.surveyReads.map((request) => request.path), [
        _caps,
        _exact,
        _caps,
      ]);
      expect(
        fixture.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
      expect(
        fixture.surveyReads.every((request) => request.queryParameters.isEmpty),
        isTrue,
      );
    },
  );

  testWidgets(
    'survey manager without results role sees no aggregation action',
    (tester) async {
      fixture
        ..read = false
        ..manage = true;
      await workspace(tester);
      final managerTile = find.text('Edit staff survey drafts').hitTestable();
      await tester.scrollUntilVisible(
        managerTile,
        145,
        maxScrolls: 100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(managerTile, findsOneWidget);
      expect(find.text(_entry), findsNothing);
      expect(fixture.surveyReads, isEmpty);
    },
  );

  for (final problem in [
    'partial',
    'public',
    'other ID',
    'sparse',
    'one group',
    'total',
    'hidden counts',
    'question drift',
    'choice drift',
    'notice drift',
  ]) {
    test('$problem rejects the entire projection', () async {
      await signIn();
      final school = (await directory.memberships()).single;
      fixture
        ..partial = problem == 'partial'
        ..public = problem == 'public'
        ..mismatch = problem == 'other ID'
        ..sparse = problem == 'sparse'
        ..oneGroup = problem == 'one group'
        ..unexpectedTotal = problem == 'total'
        ..extraHidden = problem == 'hidden counts'
        ..badQuestionIndex = problem == 'question drift'
        ..badChoiceIndex = problem == 'choice drift'
        ..latePolicy = problem == 'notice drift';
      await expectLater(
        directory.readKnownClosedStaffSurveyResults(
          school,
          _id,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(
        fixture.surveyReads.where((request) => request.path == _exact),
        hasLength(1),
      );
    });
  }

  test(
    'maximal valid multilingual aggregate remains within the bounded contract',
    () async {
      fixture.maximal = true;
      await signIn();
      final school = (await directory.memberships()).single;
      final found = await directory.readKnownClosedStaffSurveyResults(
        school,
        _id,
        cancel: CancelToken(),
      );
      expect(found.questions, hasLength(8));
      for (final question in found.questions) {
        expect(question.prompt, hasLength(200));
        expect(question.counts, hasLength(5));
        expect(question.counts!.last.label, hasLength(80));
      }
    },
  );

  test(
    'negative results capability prevents the exact aggregate read',
    () async {
      await signIn();
      final school = (await directory.memberships()).single;
      fixture.cap = false;
      await expectLater(
        directory.readKnownClosedStaffSurveyResults(
          school,
          _id,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(fixture.surveyReads.map((request) => request.path), [_caps]);
    },
  );

  for (final status in [403, 404, 200]) {
    testWidgets(
      'status $status or late grant loss hides all aggregate content',
      (tester) async {
        fixture
          ..resultStatus = status
          ..lateDenied = status == 200;
        await read(tester);
        expect(
          find.text('These closed survey results could not be verified.'),
          findsOneWidget,
        );
        expect(find.text(_title), findsNothing);
        expect(find.text('Paper checklist: 5'), findsNothing);
        expect(
          fixture.surveyReads.where((request) => request.path == _exact),
          hasLength(1),
        );
      },
    );
  }

  testWidgets('relock cancels exact results and hides a late aggregate', (
    tester,
  ) async {
    final delayed = Completer<void>();
    fixture.pending = delayed;
    await read(tester, settle: false);
    for (
      var i = 0;
      i < 45 && !fixture.surveyReads.any((r) => r.path == _exact);
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final sent = fixture.surveyReads.singleWhere((r) => r.path == _exact);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(sent.cancelToken?.isCancelled, isTrue);
    delayed.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(find.text('Paper checklist: 5'), findsNothing);
    expect(
      fixture.surveyReads.where((request) => request.path == _exact),
      hasLength(1),
    );
  });
  testWidgets(
    'relock discards an already rendered aggregate without reopening',
    (tester) async {
      await read(tester);
      expect(find.text(_title), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);
      expect(find.text('Paper checklist: 5'), findsNothing);
      expect(
        fixture.surveyReads.where((request) => request.path == _exact),
        hasLength(1),
      );
    },
  );
}
