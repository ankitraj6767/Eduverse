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
    show AppLifecycleState, Scrollable, SizedBox, TextField, ValueKey;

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
  final authorWrites = <RequestOptions>[];
  String? authorReceipt;
  bool alterAuthorReadback = false, revokeAfterAuthor = false, commitAuthor = true;
  Stream<Uint8List>? heldAuthorBody, heldPreviewBody;
  final previews = <RequestOptions>[];
  String? previewRaw, canonicalTitle;
  int previewStatus = 200;
  bool revokeAfterPreview = false, reviseAfterPreview = false;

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
    if (request.path == '$_path/preview') {
      expect(request.method, 'POST');
      expect(request.followRedirects, isFalse);
      expect(request.queryParameters, isEmpty);
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.headers['Authorization'], 'Bearer access-initial');
      final posted = request.data as Map<String, Object>;
      previews.add(request);
      final result = previewRaw ?? jsonEncode({'expectedRevision': posted['expectedRevision'],
        'proposal': {'title': canonicalTitle ?? posted['title'], 'blocks': posted['blocks']}});
      if (revokeAfterPreview) granted = false;
      if (reviseAfterPreview) payload = _saved(8);
      if (heldPreviewBody case final held?) {
        return ResponseBody(held, 200, headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
      }
      return ResponseBody.fromString(result, previewStatus,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    }
    if (request.path == _path && request.method == 'PUT') {
      expect(request.queryParameters, isEmpty);
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.followRedirects, isFalse);
      final posted = request.data as Map<String, Object>;
      final previous = payload as Map<String, Object?>;
      expect(posted['expectedRevision'], previous['revision']);
      authorWrites.add(request);
      final revision = (posted['expectedRevision']! as int) + 1;
      if (commitAuthor) {
        payload = {'revision': revision, 'draft': {
          'title': alterAuthorReadback ? 'Contradictory fictional title' : posted['title'],
          'blocks': posted['blocks'],
        }};
      }
      if (revokeAfterAuthor) {
        granted = false;
      }
      if (heldAuthorBody case final held?) {
        return ResponseBody(held, 200, headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
      }
      return ResponseBody.fromString(authorReceipt ?? jsonEncode({'revision': revision}), 200,
        headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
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
  late DateTime clock;
  setUp(() {
    clock = now;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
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

  final authorSchool = SchoolMembership.fromJson(_grant);
  Future<void> authorLogin() async {
    await session.restore();
    await session.signIn();
  }
  Future<ReviewedProgramsAuthor> openAuthor() async =>
    directory.openProgramsAuthor(authorSchool, await session.access(), lifetime: CancelToken());
  Future<bool> reviewAuthor(ReviewedProgramsAuthor owner, List<String> fields) =>
      owner.review(fields, cancel: CancelToken());
  Future<ProgramsAuthorOutcome> saveAuthor(ReviewedProgramsAuthor owner, {bool confirmed = true}) =>
    directory.confirmProgramsAuthor(authorSchool, owner, confirmed: confirmed, cancel: CancelToken());

  test('private revision zero explicit review and exact one PUT receipt and current observation', () async {
    await authorLogin();
    wire.payload = {'revision': 0, 'draft': null};
    final owner = await openAuthor();
    expect(owner.before?.revision, 0);
    expect(owner.fields, ['', '', '', '']);
    expect(await reviewAuthor(owner, ['Fictional Programs', 'Programs', 'B.Tech', 'Neutral synthetic course work']), isTrue);
    expect(await saveAuthor(owner, confirmed: false), ProgramsAuthorOutcome.notSent);
    expect(wire.authorWrites, isEmpty);
    expect(await saveAuthor(owner), ProgramsAuthorOutcome.recorded);
    expect(wire.authorWrites.single.data, {'expectedRevision': 0,
      'title': 'Fictional Programs', 'blocks': [
        {'kind': 'PROGRAMS', 'heading': 'Programs', 'items': [
          {'title': 'B.Tech', 'summary': 'Neutral synthetic course work'},
        ]},
      ]});
    expect(owner.before, isNull);
    expect(owner.proposed, isNull);
    expect(await saveAuthor(owner), ProgramsAuthorOutcome.notSent);
    expect(wire.authorWrites, hasLength(1));
    expect(wire.pointerWrites, isEmpty);
  });

  test('existing draft preserves block kinds order and entries, refuses unchanged and links', () async {
    await authorLogin();
    final owner = await openAuthor();
    final values = owner.fields.toList();
    expect(await reviewAuthor(owner, values), isFalse);
    expect(await reviewAuthor(owner, [...values]..[0] = 'fixture.invalid'), isFalse);
    expect(await reviewAuthor(owner, [...values]..[0] = 'Revised fictional title'), isTrue);
    expect(owner.proposed?.kinds, ['OVERVIEW','PROGRAMS','LEARNING_APPROACH']);
    expect(await saveAuthor(owner), ProgramsAuthorOutcome.recorded);
    expect(wire.authorWrites.single.data, {'expectedRevision': 7, 'title': 'Revised fictional title', 'blocks': _blocks});
    expect(wire.requests.where((r) => r.path == _publication), isEmpty);
  });

  for (final issue in ['revision', 'changed same revision', 'grant', 'module', 'duplicate receipt', 'wrong receipt', 'late grant', 'different readback']) {
    test('author $issue does not expose or resend uncertain content', () async {
      await authorLogin();
      final owner = await openAuthor();
      expect(await reviewAuthor(owner, owner.fields.toList()..[0] = 'Revised neutral title'), isTrue);
      switch (issue) {
        case 'revision':
          wire.payload = _saved(8);
        case 'changed same revision':
          wire.payload = {'revision': 7, 'draft': {'title': 'Different fictional draft', 'blocks': _blocks}};
        case 'grant':
          wire.granted = false;
        case 'module':
          wire.status = 403;
        case 'duplicate receipt':
          wire.authorReceipt = '{"revision":8,"revision":8}';
        case 'wrong receipt':
          wire.authorReceipt = '{"revision":9}';
        case 'late grant':
          wire.revokeAfterAuthor = true;
        case 'different readback':
          wire.alterAuthorReadback = true;
      }
      final beforeWrite = ['revision','changed same revision','grant','module'].contains(issue);
      expect(await saveAuthor(owner), beforeWrite ? ProgramsAuthorOutcome.notSent : ProgramsAuthorOutcome.uncertain);
      expect(owner.before, isNull);
      expect(owner.proposed, isNull);
      expect(await saveAuthor(owner), ProgramsAuthorOutcome.notSent);
      expect(wire.authorWrites, hasLength(beforeWrite ? 0 : 1));
    });
  }

  test('native canonical preview freezes normalized proposal and exact PUT, never raw text', () async {
    await authorLogin();
    final owner = await openAuthor();
    wire.canonicalTitle = 'Café fictional programs';
    expect(await reviewAuthor(owner, owner.fields.toList()..[0] = 'Cafe\u0301 fictional programs'), isTrue);
    expect(wire.previews.single.data['title'], 'Cafe\u0301 fictional programs');
    expect(owner.proposed?.title, 'Café fictional programs');
    expect(wire.authorWrites, isEmpty);
    owner.discard();
    expect(await saveAuthor(owner), ProgramsAuthorOutcome.notSent);
    expect(await reviewAuthor(owner, owner.fields.toList()..[0] = 'Cafe\u0301 fictional programs'), isTrue);
    expect(await saveAuthor(owner), ProgramsAuthorOutcome.recorded);
    expect(wire.authorWrites.single.data['title'], 'Café fictional programs');
  });

  test('earlier uncertain attempt fence rejects second owner without implying nothing was sent', () async {
    await authorLogin();
    final first = await openAuthor(), second = await openAuthor();
    expect(await reviewAuthor(first, first.fields.toList()..[0] = 'Revised neutral title'), isTrue);
    expect(await reviewAuthor(second, second.fields.toList()..[0] = 'Revised other title'), isTrue);
    wire.commitAuthor = false;
    wire.authorReceipt = '{"revision":9}';
    expect(await saveAuthor(first), ProgramsAuthorOutcome.uncertain);
    expect(await saveAuthor(second), ProgramsAuthorOutcome.uncertain);
    expect(wire.authorWrites, hasLength(1));
    expect(second.proposed, isNull);
  });

  for (final issue in ['revision', 'extra', 'duplicate', 'shape', 'unchanged', 'deny', 'late grant', 'late revision']) {
    test('canonical preview $issue never opens confirmation or dispatches PUT', () async {
      await authorLogin();
      final owner = await openAuthor();
      final proposal = {'title': 'Revised neutral title', 'blocks': _blocks};
      switch (issue) {
        case 'revision': wire.previewRaw = jsonEncode({'expectedRevision': 8, 'proposal': proposal});
        case 'extra': wire.previewRaw = jsonEncode({'expectedRevision': 7, 'proposal': proposal, 'extra': 0});
        case 'duplicate': wire.previewRaw = '{"expectedRevision":7,"expectedRevision":7,"proposal":${jsonEncode(proposal)}}';
        case 'shape': wire.previewRaw = jsonEncode({'expectedRevision': 7, 'proposal': {'title': 'Revised neutral title', 'blocks': [_blocks[1]]}});
        case 'unchanged': wire.canonicalTitle = _title;
        case 'deny': wire.previewStatus = 403;
        case 'late grant': wire.revokeAfterPreview = true;
        case 'late revision': wire.reviseAfterPreview = true;
      }
      expect(await reviewAuthor(owner, owner.fields.toList()..[0] = 'Revised neutral title'), isFalse);
      expect(owner.proposed, isNull);
      expect(await saveAuthor(owner), ProgramsAuthorOutcome.notSent);
      expect(wire.authorWrites, isEmpty);
    });
  }

  for (final preview in [true, false]) {
    for (final rotate in [true, false]) {
    test('held ${preview ? 'preview' : 'receipt'} detaches after ${rotate ? 'bearer rotation' : 'observed expiry'} and no rollback revival', () async {
      await authorLogin();
      final owner = await openAuthor();
      if (!preview) {
        expect(await reviewAuthor(owner, owner.fields.toList()..[0] = 'Revised neutral title'), isTrue);
      }
      final lease = await session.access();
      final listening = Completer<void>(), detached = Completer<void>(), prefix = Completer<void>();
      final body = StreamController<Uint8List>.broadcast(
        onListen: () { listening.complete(); },
        onCancel: () { if (!detached.isCompleted) detached.complete(); },
      );
      var delivered = 0;
      final stream = body.stream.map((part) { delivered++; if (!prefix.isCompleted) prefix.complete(); return part; });
      if (preview) {
        wire.heldPreviewBody = stream;
      } else {
        wire.heldAuthorBody = stream;
      }
      final caller = CancelToken();
      final Future<Object> pending = preview
          ? owner.review(owner.fields.toList()..[0] = 'Revised neutral title', cancel: caller)
          : directory.confirmProgramsAuthor(authorSchool, owner, confirmed: true, cancel: caller);
      await listening.future.timeout(const Duration(seconds: 2));
      expect(body.hasListener, isTrue);
      body.add(Uint8List.fromList(utf8.encode('{')));
      await prefix.future.timeout(const Duration(seconds: 2));
      expect(delivered, 1);
      if (rotate) {
        await session.access(rejected: lease);
      } else {
        clock = now.add(const Duration(minutes: 6));
      }
      expect(owner.current, isFalse);
      expect(await pending.timeout(const Duration(seconds: 2)), preview ? false : ProgramsAuthorOutcome.uncertain);
      await detached.future.timeout(const Duration(seconds: 2));
      expect(body.hasListener, isFalse);
      expect(caller.isCancelled, isFalse);
      clock = now;
      body.add(Uint8List.fromList(utf8.encode('}')));
      await body.close().timeout(const Duration(seconds: 2));
      expect(delivered, 1);
      expect(body.isClosed, isTrue);
      expect(owner.before, isNull);
      expect(owner.proposed, isNull);
      expect(await saveAuthor(owner), ProgramsAuthorOutcome.notSent);
      expect(wire.authorWrites, hasLength(preview ? 0 : 1));
    });
    }
  }

  testWidgets('private mounted editor explicitly reviews and clears fields on observed bearer expiry', (tester) async {
    await openSchool(tester);
    await press(tester, _entry);
    await press(tester, 'Review private Academic Programs authoring');
    await press(tester, 'Load exact draft for authoring');
    final field = find.byKey(const ValueKey('program-author-field-0'));
    await tester.ensureVisible(field);
    expect(tester.widget<TextField>(field).controller?.text, _title);
    wire.canonicalTitle = 'Café fictional title';
    await tester.enterText(field, 'Cafe\u0301 fictional title');
    await press(tester, 'Review exact private Programs draft');
    expect(find.text('Review private revision 8'), findsOneWidget);
    expect(find.text('Café fictional title'), findsOneWidget);
    expect(find.text('Cafe\u0301 fictional title'), findsNothing);
    expect(wire.authorWrites, isEmpty);
    final count = wire.requests.length;
    clock = now.add(const Duration(minutes: 6));
    final pane = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_PrivateProgramsAuthorView');
    tester.element(pane).markNeedsBuild();
    await tester.pump();
    expect(find.text('Café fictional title'), findsNothing);
    expect(find.text(_title), findsNothing);
    expect(find.text('Confirm save exact private Programs draft'), findsNothing);
    clock = now;
    await tester.pump();
    expect(find.text('Café fictional title'), findsNothing);
    expect(wire.requests.length, count);
    expect(tester.takeException(), isNull);
  });

  testWidgets('held mounted save scrubs reviewed text and detaches before late receipt', (tester) async {
    await openSchool(tester);
    await press(tester, _entry);
    await press(tester, 'Review private Academic Programs authoring');
    await press(tester, 'Load exact draft for authoring');
    final field = find.byKey(const ValueKey('program-author-field-0'));
    await tester.ensureVisible(field);
    await tester.enterText(field, 'Revised neutral title');
    await press(tester, 'Review exact private Programs draft');
    final listening = Completer<void>(), detached = Completer<void>();
    final body = StreamController<Uint8List>.broadcast(onListen: () { listening.complete(); },
      onCancel: () { if (!detached.isCompleted) { detached.complete(); } });
    var delivered = 0;
    wire.heldAuthorBody = body.stream.map((part) { delivered++; return part; });
    await press(tester, 'Confirm save exact private Programs draft', settle: false);
    for (var i = 0; i < 30 && !listening.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(listening.isCompleted, isTrue);
    expect(wire.authorWrites, hasLength(1));
    body.add(Uint8List.fromList(utf8.encode('{"revision":')));
    await tester.pump();
    expect(delivered, 1);
    expect(body.hasListener, isTrue);
    clock = now.add(const Duration(minutes: 6));
    final pane = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_PrivateProgramsAuthorView');
    tester.element(pane).markNeedsBuild();
    await tester.pump();
    expect(find.text('Revised neutral title'), findsNothing);
    expect(find.text('Confirm save exact private Programs draft'), findsNothing);
    for (var i = 0; i < 30 && !detached.isCompleted; i++) {
      await tester.pump();
    }
    expect(detached.isCompleted, isTrue);
    expect(body.hasListener, isFalse);
    clock = now;
    body.add(Uint8List.fromList(utf8.encode('8}')));
    final closed = Completer<void>();
    unawaited(body.close().then<void>((_) => closed.complete()));
    for (var i = 0; i < 30 && !closed.isCompleted; i++) {
      await tester.pump();
    }
    expect(closed.isCompleted, isTrue);
    expect(delivered, 1);
    expect(body.isClosed, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Revised neutral title'), findsNothing);
    expect(find.text('Confirm save exact private Programs draft'), findsNothing);
    expect(wire.authorWrites, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
