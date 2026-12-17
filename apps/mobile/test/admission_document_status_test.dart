import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable;

import 'admissions_cases_test.dart'
    show
        admissionsMember,
        caseAt,
        casesPath,
        event,
        firstCasePath,
        historyPath,
        membershipPath,
        pipeline,
        pipelinePath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _docs = '$firstCasePath/documents';
const _action = 'Check document scan status';
const _unverified = 'Document scan status could not be verified for this case.';
const _label = 'A private fictional document label';

String _id(int number) =>
    '8168c098-67cc-4043-a472-${number.toString().padLeft(12, '0')}';

Map<String, Object?> _row(int number, String state) => {
  'id': _id(number),
  'label': _label,
  'state': state,
};

Map<String, Object?> _staff({bool documents = true}) => {
  ...admissionsMember,
  'permissions': [
    'admissions.read',
    if (documents) 'admissions.documents.manage',
  ],
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late bool documents, loseAfterRead, ranged, malformed;
  late Completer<(int, Object?)>? pause;
  var reads = 0;

  setUp(() {
    documents = true;
    loseAfterRead = false;
    ranged = false;
    malformed = false;
    pause = null;
    reads = 0;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (response.requestOptions.path == membershipPath ||
              response.requestOptions.path == _docs) {
            response.headers.set('Cache-Control', 'no-store');
          }
          if (ranged && response.requestOptions.path == _docs) {
            response.headers.set('Content-Range', 'items 0-0/4');
          }
          handler.next(response);
        },
      ),
    );
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  DirectoryAdapter adapter() => DirectoryAdapter((r) async {
    if (r.path == _docs) {
      reads++;
      if (loseAfterRead) documents = false;
      if (pause != null) return pause!.future;
      return (
        200,
        r.queryParameters['after'] == _id(20)
            ? [_row(21, 'QUARANTINED')]
            : malformed
            ? [_row(1, 'UNKNOWN')]
            : [
                for (var id = 1; id <= 20; id++)
                  _row(
                    id,
                    ['PENDING', 'SCANNING', 'CLEAN', 'QUARANTINED'][id % 4],
                  ),
              ],
      );
    }
    return switch (r.path) {
      membershipPath => (200, [_staff(documents: documents)]),
      casesPath => (200, [caseAt(1), caseAt(2)]),
      firstCasePath => (200, caseAt(1)),
      pipelinePath => (200, pipeline),
      historyPath => (200, [event(0)]),
      _ => (404, null),
    };
  });

  Future<void> signIn(DirectoryAdapter fixture) async {
    dio.httpClientAdapter = fixture;
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      target,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter fixture) async {
    await signIn(fixture);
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
    await tap(tester, 'Admissions cases');
    await tap(tester, 'Synthetic applicant 1');
  }

  test('native cursor is restricted to its exact selected case', () async {
    final fixture = adapter();
    await signIn(fixture);
    final school = SchoolMembership.fromJson(_staff());
    final cases = (await directory.admissionCases(school)).cases;
    final page = await directory.admissionDocumentStatus(
      school,
      cases.first.link,
      cancel: CancelToken(),
    );
    expect(page.next, isNotNull);
    expect(page.counts[AdmissionDocumentScanState.quarantined], 5);
    final before = fixture.requests.length;
    await expectLater(
      directory.admissionDocumentStatus(
        school,
        cases.last.link,
        after: page.next,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(fixture.requests, hasLength(before));
  });

  testWidgets('case scan counts only, no read until open, exact next page', (
    tester,
  ) async {
    final fixture = adapter();
    await open(tester, fixture);
    expect(reads, 0);
    final before = fixture.requests.length;
    await tap(tester, _action);
    expect(find.text('Document scan states · Page 1 only'), findsOneWidget);
    expect(find.text('Quarantined: 5'), findsOneWidget);
    expect(find.text('Clean scan recorded: 5'), findsOneWidget);
    expect(
      fixture.requests.skip(before).map((r) => r.path),
      [membershipPath, _docs, membershipPath],
    );
    await tap(tester, 'Next document status page');
    expect(find.text('Document scan states · Page 2 only'), findsOneWidget);
    expect(find.text('Quarantined: 1'), findsOneWidget);
    expect(find.text('Quarantined: 5'), findsNothing);
    expect(find.text(_id(21), skipOffstage: false), findsNothing);
    expect(find.text(_label, skipOffstage: false), findsNothing);
    expect(
      fixture.requests.where((r) => r.path == _docs).last.queryParameters,
      {'limit': 20, 'after': _id(20)},
    );
    expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admissions readers without document grant have no control', (
    tester,
  ) async {
    documents = false;
    await open(tester, adapter());
    expect(find.text(_action), findsNothing);
    expect(reads, 0);
  });

  for (final scenario in ['ranged', 'unknown state', 'late grant loss']) {
    testWidgets('custody hides all counts after $scenario', (tester) async {
      final fixture = adapter();
      await open(tester, fixture);
      await tap(tester, _action);
      expect(find.text('Quarantined: 5'), findsOneWidget);
      ranged = scenario == 'ranged';
      malformed = scenario == 'unknown state';
      loseAfterRead = scenario == 'late grant loss';
      await tap(tester, 'Recheck this document status page');
      expect(find.text(_unverified), findsOneWidget);
      expect(find.text('No document records returned on this page.'), findsNothing);
      expect(find.text('Quarantined: 5'), findsNothing);
      expect(find.text('Quarantined: 0'), findsNothing);
      expect(reads, 2);
    });
  }

  testWidgets('app lock cancels one pending document status read', (
    tester,
  ) async {
    final fixture = adapter();
    await open(tester, fixture);
    final pending = pause = Completer<(int, Object?)>();
    await tap(tester, _action, settle: false);
    for (var i = 0; i < 30 && reads == 0; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final request = fixture.requests.singleWhere((r) => r.path == _docs);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete((200, [_row(1, 'QUARANTINED')]));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Quarantined: 1'), findsNothing);
    expect(reads, 1);
    expect(tester.takeException(), isNull);
  });
}
