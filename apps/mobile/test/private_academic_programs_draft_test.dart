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

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _path = '/api/v1/schools/$schoolId/website/pages/academic-programs/draft';
const _publication = '/api/v1/schools/$schoolId/website/pages/academic-programs/publication';
const _publisherEntry = 'Review Academic Programs publication';
const _entry = 'Read private Academic Programs draft';
const _heading = 'Private Academic Programs draft';
const _load = 'Load saved draft';
const _refresh = 'Recheck saved draft';
const _retry = 'Check this same draft again';
const _bad =
    'The saved Academic Programs draft could not be verified. No draft content is shown.';
const _empty = 'There is no saved Academic Programs draft.';
const _title = 'Fictional private program review';
const _blocks = [
  {
    'kind': 'OVERVIEW',
    'heading': 'Overview',
    'body': 'Course work in the fictional school.',
  },
  {
    'kind': 'PROGRAMS',
    'heading': 'Programs',
    'items': [
      {'title': 'B.Tech', 'summary': 'A fictional technology program.'},
      {'title': 'B.Sc', 'summary': 'A fictional science program.'},
    ],
  },
  {
    'kind': 'LEARNING_APPROACH',
    'heading': 'Learning approach',
    'body': 'In class and in small groups.',
  },
];
Map<String, Object?> _saved([int revision = 7]) => {
  'revision': revision,
  'draft': {'title': _title, 'blocks': _blocks},
};
final _grant = {
  ...activeMember,
  'permissions': ['website.pages.draft'],
};

final _publisherGrant = {...activeMember, 'permissions': ['website.pages.publish']};

class _ProgramsWire extends DirectoryAdapter {
  _ProgramsWire() : super((_) => (404, null));
  bool publisher = false, canPublish = true, losePointer = false, revokeAfterPointer = false;
  int pointerRevision = 0, draftRevision = 7;
  int? publishedRevision;
  Object draftBody = {'title': _title, 'blocks': _blocks};
  final pointerWrites = <RequestOptions>[];
  bool granted = true, revokeAfterRead = false, noStore = true, ranged = false;
  int status = 200;
  Object? payload = _saved();
  String? raw;
  Completer<void>? wait;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    if (request.path == _publication || request.path.startsWith('$_publication/')) {
      expect(request.queryParameters, isEmpty);
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      if (request.method == 'PUT') {
        final publish = request.path == '$_publication/publish';
        expect([ '$_publication/publish', '$_publication/withdraw'], contains(request.path));
        expect(request.data, {'expectedPublicationRevision': pointerRevision,
          'expectedDraftRevision': publish ? draftRevision : publishedRevision});
        pointerWrites.add(request);
        pointerRevision++;
        publishedRevision = publish ? draftRevision : null;
        if (revokeAfterPointer) granted = false;
        return ResponseBody.fromString(jsonEncode(losePointer ? null : {
          'publicationRevision': pointerRevision, 'publishedDraftRevision': publishedRevision,
        }), losePointer ? 503 : 200, headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
      }
      expect(request.path, _publication);
      expect(request.method, 'GET');
      return ResponseBody.fromString(raw ?? jsonEncode({
        'publicationRevision': pointerRevision,
        'publishedDraftRevision': publishedRevision,
        'draftRevision': draftRevision,
        'draft': draftBody,
        'canPublish': canPublish && publishedRevision != draftRevision,
        'canWithdraw': publishedRevision != null,
      }), status, headers: {'content-type': ['application/json'], if (noStore) 'cache-control': ['no-store']});
    }
    expect(request.method, 'GET');
    expect(data, isNull);
    if (request.path == membershipPath) {
      return ResponseBody.fromString(
        jsonEncode([granted ? (publisher ? _publisherGrant : _grant) : activeMember]),
        200,
        headers: {
          'content-type': ['application/json'],
          'cache-control': ['no-store'],
        },
      );
    }
    expect(request.path, _path);
    expect(request.queryParameters, isEmpty);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.followRedirects, isFalse);
    await wait?.future;
    if (revokeAfterRead) granted = false;
    return ResponseBody.fromString(
      raw ?? (payload == null ? '' : jsonEncode(payload)),
      status,
      headers: {
        'content-type': ['application/json'],
        if (noStore) 'cache-control': ['no-store'],
        if (ranged) 'content-range': ['items 0-1/2'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _ProgramsWire wire;
  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    wire = _ProgramsWire();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> openSchool(WidgetTester tester) async {
    await session.restore();
    await session.signIn();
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
    await tester.scrollUntilVisible(
      find.text('School notices').hitTestable(),
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Iterable<String> pathSince(int start) =>
      wire.requests.skip(start).map((r) => r.path);
  void expectNoDraft() {
    expect(find.text(_title), findsNothing);
    expect(find.text('B.Tech'), findsNothing);
    expect(find.text(_empty), findsNothing);
  }

  final publishingSchool = SchoolMembership.fromJson(_publisherGrant);
  Future<void> publisherLogin() async {
    wire.publisher = true;
    await session.restore();
    await session.signIn();
  }
  Future<PrivateProgramsPublication> publication() =>
      directory.readPrivateProgramsPublication(publishingSchool, cancel: CancelToken());

  test('publisher separate grant and exact nonauthor capability; pointer change records once, held stale review rejected', () async {
    await publisherLogin();
    final basis = await publication();
    expect(basis.canPublish, isTrue);
    expect(basis.canWithdraw, isFalse);
    final first = await directory.prepareProgramsPublication(publishingSchool, basis, publish: true, cancel: CancelToken());
    final held = await directory.prepareProgramsPublication(publishingSchool, basis, publish: true, cancel: CancelToken());
    expect(wire.pointerWrites, isEmpty);
    expect(await directory.confirmProgramsPublication(publishingSchool, first, cancel: CancelToken()), ProgramsPublicationOutcome.recorded);
    expect(await directory.confirmProgramsPublication(publishingSchool, held, cancel: CancelToken()), ProgramsPublicationOutcome.notSent);
    expect(await directory.confirmProgramsPublication(publishingSchool, first, cancel: CancelToken()), ProgramsPublicationOutcome.notSent);
    expect(wire.pointerWrites.single.path, '$_publication/publish');
    final published = await publication();
    expect(published.canPublish, isFalse);
    expect(published.canWithdraw, isTrue);
    final withdrawal = await directory.prepareProgramsPublication(publishingSchool, published, publish: false, cancel: CancelToken());
    expect(await directory.confirmProgramsPublication(publishingSchool, withdrawal, cancel: CancelToken()), ProgramsPublicationOutcome.recorded);
    expect(wire.pointerWrites.last.path, '$_publication/withdraw');
    expect(wire.requests.where((r) => r.path == _path), isEmpty);
  });

  test('changed content kind, current native author denial and revoked membership never dispatch', () async {
    await publisherLogin();
    final basis = await publication();
    final review = await directory.prepareProgramsPublication(publishingSchool, basis, publish: true, cancel: CancelToken());
    wire.draftBody = {'title': _title, 'blocks': [
      {..._blocks[0], 'kind': 'LEARNING_APPROACH'}, _blocks[1],
      {..._blocks[2], 'kind': 'OVERVIEW'},
    ]};
    expect(await directory.confirmProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.notSent);
    wire.draftBody = {'title': _title, 'blocks': _blocks};
    wire.canPublish = false;
    expect(await directory.confirmProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.notSent);
    final denied = await publication();
    expect(denied.canPublish, isFalse);
    await expectLater(directory.prepareProgramsPublication(publishingSchool, denied, publish: true, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    wire.granted = false;
    expect(await directory.confirmProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.notSent);
    expect(wire.pointerWrites, isEmpty);
  });

  test('lost publication response blocks withdrawal until matching exact read-only pointer is observed', () async {
    await publisherLogin();
    final basis = await publication();
    final review = await directory.prepareProgramsPublication(publishingSchool, basis, publish: true, cancel: CancelToken());
    wire.losePointer = true;
    expect(await directory.confirmProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.uncertain);
    final current = await publication();
    expect(directory.canPrepareProgramsPublication(publishingSchool, current, publish: false), isFalse);
    wire.pointerRevision = 2;
    expect(await directory.checkProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.uncertain);
    wire.pointerRevision = 1;
    wire.draftBody = {'title': 'Contradictory same revision', 'blocks': _blocks};
    expect(await directory.checkProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.uncertain);
    expect(directory.canPrepareProgramsPublication(publishingSchool, current, publish: false), isFalse);
    wire.draftBody = {'title': _title, 'blocks': _blocks};
    expect(await directory.checkProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.observed);
    expect(directory.canPrepareProgramsPublication(publishingSchool, current, publish: false), isTrue);
    expect(wire.pointerWrites, hasLength(1));
  });

  test('newer immutable draft may coexist with exact recorded pointer; not current public delivery', () async {
    await publisherLogin();
    final basis = await publication();
    final review = await directory.prepareProgramsPublication(publishingSchool, basis, publish: true, cancel: CancelToken());
    wire.losePointer = true;
    expect(await directory.confirmProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.uncertain);
    wire.draftRevision = 8;
    wire.draftBody = {'title': 'Newer private fictional draft', 'blocks': _blocks};
    expect(await directory.checkProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.observed);
    expect((await publication()).publishedDraftRevision, 7);
    expect(wire.pointerWrites, hasLength(1));
  });

  test('late grant loss and foreground relock prevent recovery and keep opaque pending pointer fence', () async {
    await publisherLogin();
    final basis = await publication();
    final review = await directory.prepareProgramsPublication(publishingSchool, basis, publish: true, cancel: CancelToken());
    wire.revokeAfterPointer = true;
    expect(await directory.confirmProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.uncertain);
    expect(await directory.checkProgramsPublication(publishingSchool, review, cancel: CancelToken()), ProgramsPublicationOutcome.uncertain);
    final epoch = session.suspendProtectedReads();
    review.forget();
    wire.granted = true;
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(directory.canPrepareProgramsPublication(publishingSchool, await publication(), publish: false), isFalse);
    expect(wire.pointerWrites, hasLength(1));
  });

  testWidgets('separate publisher explicitly reviews exact draft and confirmation; uncertainty remains GET-only', (tester) async {
    wire.publisher = true;
    await openSchool(tester);
    expect(find.text(_entry), findsNothing);
    await press(tester, _publisherEntry);
    expect(wire.requests.where((r) => r.path == _publication), isEmpty);
    await press(tester, 'Load publication review');
    expect(find.text(_title), findsOneWidget);
    await press(tester, 'Review exact Programs publication');
    expect(find.text('Publish exact draft revision 7'), findsOneWidget);
    expect(wire.pointerWrites, isEmpty);
    wire.losePointer = true;
    await press(tester, 'Confirm exact Programs pointer change');
    expect(find.text('Confirm exact Programs pointer change'), findsNothing);
    expect(find.text(_title), findsNothing);
    await press(tester, 'Check recorded Programs pointer only');
    expect(find.textContaining('does not prove which attempt'), findsOneWidget);
    expect(wire.pointerWrites, hasLength(1));
    expect(wire.requests.where((r) => r.path == _path), isEmpty);
  });

  testWidgets(
    'existing school author explicitly reads the exact saved Academic Programs draft',
    (tester) async {
      await openSchool(tester);
      // Named stock: the normal signed school has no such private read entry.
      expect(find.text(_entry), findsOneWidget);
      await press(tester, _entry);
      expect(find.text(_heading), findsOneWidget);
      expect(wire.requests.where((r) => r.path == _path), isEmpty);
      final start = wire.requests.length;
      await press(tester, _load);
      expect(find.text('Saved draft revision 7'), findsOneWidget);
      expect(find.text(_title), findsOneWidget);
      expect(find.text('B.Tech'), findsOneWidget);
      expect(find.text('B.Sc'), findsOneWidget);
      expect(find.text('A fictional science program.'), findsOneWidget);
      expect(find.text('Publish'), findsNothing);
      expect(find.text('Edit private draft'), findsNothing);
      expect(pathSince(start), [membershipPath, _path, membershipPath]);
      wire.payload = _saved(8);
      await press(tester, _refresh);
      expect(find.text('Saved draft revision 8'), findsOneWidget);
      expect(find.text('Saved draft revision 7'), findsNothing);
    },
  );

  testWidgets(
    'partial and mismatched revision clear private content before manual exact recovery',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      await press(tester, _load);
      expect(find.text(_title), findsOneWidget);
      for (final mode in [0, 1, 2, 3]) {
        wire.ranged = mode == 1;
        wire.noStore = mode != 2;
        wire.status = mode == 0 ? 206 : 200;
        wire.payload = mode == 3 ? {'revision': 7, 'draft': null} : _saved(8);
        final start = wire.requests.length;
        await press(tester, mode == 0 ? _refresh : _retry);
        expect(find.text(_bad), findsOneWidget);
        expectNoDraft();
        expect(pathSince(start), [membershipPath, _path]);
      }
      wire.payload = {'revision': 0, 'draft': null};
      final start = wire.requests.length;
      await press(tester, _retry);
      expect(find.text(_empty), findsOneWidget);
      expect(find.text(_bad), findsNothing);
      expect(pathSince(start), [membershipPath, _path, membershipPath]);
    },
  );

  testWidgets(
    'late grants and initial denial never render or substitute draft text',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      wire.revokeAfterRead = true;
      final first = wire.requests.length;
      await press(tester, _load);
      expect(find.text(_bad), findsOneWidget);
      expectNoDraft();
      expect(pathSince(first), [membershipPath, _path, membershipPath]);
      final second = wire.requests.length;
      await press(tester, _retry);
      expect(find.text(_bad), findsOneWidget);
      expectNoDraft();
      expect(pathSince(second), [membershipPath]);
    },
  );

  testWidgets(
    'relock cancels an in-flight draft and does not restore old content',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      final pending = wire.wait = Completer<void>();
      await press(tester, _load, settle: false);
      for (
        var i = 0;
        i < 8 && !wire.requests.any((r) => r.path == _path);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(wire.requests.where((r) => r.path == _path), hasLength(1));
      expect(find.text(_title), findsNothing);
      final sent = wire.requests.singleWhere((r) => r.path == _path);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(sent.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectNoDraft();
      expect(find.text('Saved draft revision 7'), findsNothing);
    },
  );

  testWidgets(
    'untrusted content cannot populate the signed private working copy',
    (tester) async {
      await openSchool(tester);
      await press(tester, _entry);
      var first = true;
      for (final alternate in [
        '{"revision":7,"revision":8,"draft":null}',
        jsonEncode({
          'revision': 1,
          'draft': {
            'title': _title,
            'blocks': [_blocks[0]],
          },
        }),
        jsonEncode({
          'revision': 1,
          'draft': {'title': 'https://fixture.invalid', 'blocks': _blocks},
        }),
        jsonEncode({
          'revision': 0,
          'draft': {'title': _title, 'blocks': _blocks},
        }),
      ]) {
        wire.raw = alternate;
        await press(tester, first ? _load : _retry);
        first = false;
        expect(find.text(_bad), findsOneWidget);
        expectNoDraft();
      }
    },
  );
}
