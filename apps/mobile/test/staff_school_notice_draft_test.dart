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
    show AppLifecycleState, OutlinedButton, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _id = '10274131-70d2-43c0-9c66-384276b91c25';
const _otherId = '10274131-70d2-43c0-9c66-384276b91c26';
const _root = '/api/v1/schools/$schoolId/announcements';
const _caps = '$_root/capabilities';
const _detail = '$_root/$_id';
const _edit = '$_detail/draft';
const _publication = '$_detail/publication';
const _entry = 'Edit a known school-wide draft';
const _newTitle = 'Synthetic replacement title';
const _newBody = 'Synthetic replacement text only.';

final _manager = {
  ...activeMember,
  'permissions': ['announcements.manage', 'schools.modules.manage'],
};
final _classOnlyManager = {
  ...activeMember,
  'permissions': ['announcements.manage', 'academics.manage'],
};

const _recordedPublicationTime =
    'Recorded publication time: 2028-02-29 06:00:00.000 UTC.';
final _publicationTime = find.textContaining('Recorded publication time:');

class _SchoolDraftWire extends DirectoryAdapter {
  _SchoolDraftWire() : super((_) => (404, null));
  bool granted = true, schoolWide = true, open = true;
  bool foreign = false, classScoped = false, published = false, updated = false;
  bool deniedAfterWrite = false, commitLost = false, drop = false;
  bool ranged = false, wrongReceipt = false, wrongPublicationTime = false;
  int revision = 4;
  Completer<void>? pending;

  List<RequestOptions> get writes =>
      requests.where((r) => r.method != 'GET').toList();

  Map<String, Object?> draft({
    required bool changed,
    bool mismatched = false,
  }) => {
    'id': foreign || mismatched ? _otherId : _id,
    'yearId': classScoped ? _otherId : null,
    'classId': classScoped ? _otherId : null,
    'title': changed ? _newTitle : 'Synthetic original title',
    'body': changed ? _newBody : 'Synthetic original body',
    'state': published ? 'PUBLISHED' : 'DRAFT',
    'revision': revision,
    'publishedAt': published ? '2028-02-29T11:30:00+05:30' : null,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    int status = 200;
    Object? body;
    if (path == membershipPath) {
      body = [
        granted && !((updated || published) && deniedAfterWrite)
            ? _manager
            : _classOnlyManager,
      ];
    } else if (path == _caps) {
      status = open ? 200 : 403;
      if (open) {
        body = {
          'canRead': true,
          'canManage': true,
          'schoolWideManage': schoolWide,
        };
      }
    } else if (path == _detail) {
      body = draft(changed: updated);
    } else if (path == _publication && request.method == 'PUT') {
      await pending?.future;
      if (!drop) {
        published = true;
        revision++;
      }
      status = commitLost || drop ? 503 : 200;
      if (status == 200) {
        body = draft(changed: updated, mismatched: wrongReceipt);
      }
      if (status == 200 && wrongPublicationTime) {
        body = {
          ...draft(changed: updated),
          'publishedAt': '2028-02-29T11:35:00+05:30',
        };
      }
    } else if (path == _edit && request.method == 'PUT') {
      await pending?.future;
      if (!drop) {
        updated = true;
        revision++;
      }
      status = commitLost || drop ? 503 : 200;
      if (status == 200) {
        body = draft(changed: updated, mismatched: wrongReceipt);
      }
    } else {
      status = 404;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
        'cache-control': ['no-store'],
        if (ranged && (path == _edit || path == _publication))
          'content-range': ['bytes 0-15/256'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(_SchoolDraftWire fixture) async {
    dio.httpClientAdapter = fixture;
    await session.restore();
    await session.signIn();
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      140,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> workspace(WidgetTester tester, _SchoolDraftWire fixture) async {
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
    await tap(tester, 'Oak Grove');
  }

  Future<void> openDraft(WidgetTester tester) async {
    await tap(tester, _entry);
    await tester.enterText(find.byType(TextField).first, _id);
    await tap(tester, 'Open exact private draft');
  }

  Future<void> review(WidgetTester tester, _SchoolDraftWire fixture) async {
    await workspace(tester, fixture);
    await openDraft(tester);
    await tester.enterText(find.byType(TextField).at(0), _newTitle);
    await tester.enterText(find.byType(TextField).at(1), _newBody);
    await tap(tester, 'Review draft edit');
    expect(find.text('Review private school-wide draft'), findsOneWidget);
    expect(fixture.writes, isEmpty);
  }

  testWidgets(
    'authorized staff explicitly publish one saved school-wide notice without delivery',
    (tester) async {
      final fixture = _SchoolDraftWire();
      await workspace(tester, fixture);
      await openDraft(tester);
      final reviewPublication = find.widgetWithText(
        OutlinedButton,
        'Review school-wide publication',
      );
      expect(reviewPublication, findsOneWidget);
      await tap(tester, 'Review school-wide publication');
      expect(find.text('Synthetic original title'), findsOneWidget);
      expect(find.text('Synthetic original body'), findsOneWidget);
      expect(find.textContaining('Audience: school-wide'), findsOneWidget);
      expect(fixture.writes, isEmpty);
      await tap(tester, 'Cancel publication review');
      expect(fixture.writes, isEmpty);
      expect(find.text('Publish in Eduverse'), findsNothing);
      await tap(tester, 'Review school-wide publication');
      await tap(tester, 'Publish in Eduverse');
      expect(find.text('Published in Eduverse'), findsOneWidget);
      expect(find.textContaining(_recordedPublicationTime), findsOneWidget);
      expect(find.textContaining('No notification was sent.'), findsOneWidget);
      expect(find.textContaining(_id), findsNothing);
      expect(find.textContaining('11:30'), findsNothing);
      final put = fixture.writes.single;
      expect(put.method, 'PUT');
      expect(put.path, _publication);
      expect(put.queryParameters, isEmpty);
      expect(put.data, {'state': 'PUBLISHED', 'expectedRevision': 4});
      expect(fixture.requests.where((r) => r.path == _root), isEmpty);
    },
  );

  testWidgets('unsaved text cannot enter school-wide publication review', (
    tester,
  ) async {
    final fixture = _SchoolDraftWire();
    await workspace(tester, fixture);
    await openDraft(tester);
    final reviewPublication = find.widgetWithText(
      OutlinedButton,
      'Review school-wide publication',
    );
    final title = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == 'Draft title',
    );
    expect(
      tester.widget<OutlinedButton>(reviewPublication).onPressed,
      isNotNull,
    );
    await tester.enterText(title, 'Unsaved test text');
    await tester.pump();
    expect(tester.widget<OutlinedButton>(reviewPublication).onPressed, isNull);
    expect(find.text('Publish in Eduverse'), findsNothing);
    expect(fixture.writes, isEmpty);
    await tester.enterText(title, 'Synthetic original title');
    await tester.pump();
    expect(
      tester.widget<OutlinedButton>(reviewPublication).onPressed,
      isNotNull,
    );
    expect(fixture.writes, isEmpty);
  });

  for (final mode in ['lost', 'ranged', 'wrong', 'wrong publication time']) {
    testWidgets(
      'school-wide publication $mode receipt only uses exact read-back',
      (tester) async {
        final fixture = _SchoolDraftWire()
          ..commitLost = mode == 'lost'
          ..ranged = mode == 'ranged'
          ..wrongReceipt = mode == 'wrong'
          ..wrongPublicationTime = mode == 'wrong publication time';
        await workspace(tester, fixture);
        await openDraft(tester);
        await tap(tester, 'Review school-wide publication');
        await tap(tester, 'Publish in Eduverse');
        expect(find.text('Publication could not be confirmed'), findsOneWidget);
        expect(_publicationTime, findsNothing);
        expect(find.text('Published in Eduverse'), findsNothing);
        expect(find.text('Publish in Eduverse'), findsNothing);
        await tap(tester, 'Check this exact notice');
        expect(
          find.text('This exact school-wide notice is published'),
          findsOneWidget,
        );
        expect(
          find.textContaining('does not identify which request'),
          findsOneWidget,
        );
        expect(find.textContaining(_recordedPublicationTime), findsOneWidget);
        expect(find.textContaining('No notification was sent.'), findsNothing);
        expect(find.textContaining('06:05:00'), findsNothing);
        expect(fixture.writes.single.path, _publication);
      },
    );
  }

  testWidgets(
    'school-wide publication conceals result after a late lost grant',
    (tester) async {
      final fixture = _SchoolDraftWire()..deniedAfterWrite = true;
      await workspace(tester, fixture);
      await openDraft(tester);
      await tap(tester, 'Review school-wide publication');
      await tap(tester, 'Publish in Eduverse');
      expect(
        find.text('This exact school-wide notice is unavailable'),
        findsOneWidget,
      );
      expect(find.text('Synthetic original title'), findsNothing);
      expect(find.text('Synthetic original body'), findsNothing);
      expect(find.text('Check this exact notice'), findsNothing);
      expect(_publicationTime, findsNothing);
      expect(fixture.writes.single.path, _publication);
    },
  );

  testWidgets('school-wide publication will not send a stale saved revision', (
    tester,
  ) async {
    final fixture = _SchoolDraftWire();
    await workspace(tester, fixture);
    await openDraft(tester);
    await tap(tester, 'Review school-wide publication');
    fixture.revision++;
    await tap(tester, 'Publish in Eduverse');
    expect(find.text('No new publication request was sent'), findsOneWidget);
    expect(_publicationTime, findsNothing);
    expect(fixture.writes, isEmpty);
  });

  test(
    'unknown attempted publication cannot send again after reopening',
    () async {
      final fixture = _SchoolDraftWire()..drop = true;
      await signIn(fixture);
      final actor = SchoolMembership.fromJson(_manager);
      final life = CancelToken();

      Future<ReviewedSchoolNoticePublication> prepare() async {
        final draft = await directory.openKnownSchoolNoticeDraft(
          actor,
          _id,
          cancel: life,
        );
        return directory.reviewSchoolNoticePublication(
          actor,
          draft,
          cancel: life,
        );
      }

      final a = await prepare();
      final b = await prepare();
      final outcomes = await Future.wait([
        directory.publishReviewedSchoolNotice(actor, a, cancel: life),
        directory.publishReviewedSchoolNotice(actor, b, cancel: life),
      ]);
      expect(
        outcomes.map((result) => result.outcome),
        unorderedEquals([
          SchoolNoticePublicationOutcome.unconfirmed,
          SchoolNoticePublicationOutcome.notSent,
        ]),
      );
      expect(outcomes.every((result) => result.publishedAt == null), isTrue);
      final reopen = await prepare();
      final result = await directory.publishReviewedSchoolNotice(
        actor,
        reopen,
        cancel: life,
      );
      expect(result.outcome, SchoolNoticePublicationOutcome.notSent);
      expect(result.publishedAt, isNull);
      expect(fixture.writes.single.path, _publication);
      expect(fixture.published, isFalse);
    },
  );

  testWidgets(
    'authorized staff edit one exact known private school-wide draft',
    (tester) async {
      final fixture = _SchoolDraftWire();
      await workspace(tester, fixture);
      expect(find.text('School notices'), findsOneWidget);
      await tap(tester, _entry);
      expect(fixture.requests.where((r) => r.path.startsWith(_root)), isEmpty);
      await tester.enterText(find.byType(TextField).first, _id);
      await tap(tester, 'Open exact private draft');
      expect(find.text('Edit private draft text'), findsOneWidget);
      expect(find.text(_id), findsNothing);
      await tester.enterText(find.byType(TextField).at(0), _newTitle);
      await tester.enterText(find.byType(TextField).at(1), _newBody);
      await tap(tester, 'Review draft edit');
      expect(fixture.writes, isEmpty);
      await tap(tester, 'Confirm private draft edit');
      expect(find.text('Private draft edit saved'), findsOneWidget);
      expect(fixture.writes.single.path, _edit);
      expect(fixture.writes.single.method, 'PUT');
      expect(fixture.writes.single.data, {
        'title': _newTitle,
        'body': _newBody,
        'expectedRevision': 4,
      });
      expect(fixture.requests.where((r) => r.path == _root), isEmpty);
      expect(
        fixture.requests
            .where((r) => r.path.startsWith(_root))
            .every((r) => r.queryParameters.isEmpty),
        isTrue,
      );
    },
  );

  testWidgets('class-only author does not see the school-wide editor', (
    tester,
  ) async {
    final fixture = _SchoolDraftWire()..granted = false;
    await workspace(tester, fixture);
    expect(find.text('School notices'), findsOneWidget);
    expect(find.text(_entry), findsNothing);
    expect(fixture.requests.where((r) => r.path.startsWith(_root)), isEmpty);
  });

  for (final denied in [
    'class scoped',
    'published',
    'foreign',
    'scope denied',
  ]) {
    testWidgets('$denied exact lookup cannot show or edit a draft', (
      tester,
    ) async {
      final fixture = _SchoolDraftWire()
        ..classScoped = denied == 'class scoped'
        ..published = denied == 'published'
        ..foreign = denied == 'foreign'
        ..schoolWide = denied != 'scope denied';
      await workspace(tester, fixture);
      await openDraft(tester);
      expect(
        find.text('This exact school-wide draft could not be verified.'),
        findsOneWidget,
      );
      expect(find.text('Synthetic original title'), findsNothing);
      expect(find.text('Review draft edit'), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final drift in ['revision', 'late school-wide loss', 'published']) {
    testWidgets('changed $drift prevents the reviewed edit', (tester) async {
      final fixture = _SchoolDraftWire();
      await review(tester, fixture);
      if (drift == 'revision') fixture.revision++;
      if (drift == 'late school-wide loss') fixture.schoolWide = false;
      if (drift == 'published') fixture.published = true;
      await tap(tester, 'Confirm private draft edit');
      expect(find.text('Private draft edit saved'), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final receipt in ['lost', 'ranged', 'wrong target']) {
    testWidgets(
      '$receipt receipt allows only exact private read-only recovery',
      (tester) async {
        final fixture = _SchoolDraftWire()
          ..commitLost = receipt == 'lost'
          ..ranged = receipt == 'ranged'
          ..wrongReceipt = receipt == 'wrong target';
        await review(tester, fixture);
        await tap(tester, 'Confirm private draft edit');
        expect(find.text('Draft edit could not be confirmed'), findsOneWidget);
        expect(find.text('Confirm private draft edit'), findsNothing);
        if (receipt == 'ranged') {
          expect(fixture.writes.single.cancelToken?.isCancelled, isTrue);
        }
        fixture.foreign = true;
        await tap(tester, 'Check this exact draft');
        expect(find.text('Draft edit could not be confirmed'), findsOneWidget);
        fixture.foreign = false;
        await tap(tester, 'Check this exact draft');
        expect(
          find.text('These exact changes are recorded on the private draft'),
          findsOneWidget,
        );
        expect(fixture.writes, hasLength(1));
      },
    );
  }

  test(
    'two reviewed handles cannot replay the potentially sent same draft revision',
    () async {
      final fixture = _SchoolDraftWire()..drop = true;
      await signIn(fixture);
      final actor = SchoolMembership.fromJson(_manager);
      final lifetime = CancelToken();
      final draft = await directory.openKnownSchoolNoticeDraft(
        actor,
        _id,
        cancel: lifetime,
      );
      Future<ReviewedSchoolNoticeDraft> prepare() =>
          directory.reviewSchoolNoticeDraftEdit(
            actor,
            draft,
            _newTitle,
            _newBody,
            cancel: lifetime,
          );
      final a = await prepare(), b = await prepare();
      final outcomes = await Future.wait([
        directory.saveReviewedSchoolNoticeDraft(actor, a, cancel: lifetime),
        directory.saveReviewedSchoolNoticeDraft(actor, b, cancel: lifetime),
      ]);
      expect(
        outcomes,
        unorderedEquals([
          SchoolNoticeDraftOutcome.unconfirmed,
          SchoolNoticeDraftOutcome.notSent,
        ]),
      );
      expect(fixture.writes, hasLength(1));
    },
  );

  testWidgets('revocation after edit hides the draft and acknowledgment', (
    tester,
  ) async {
    final fixture = _SchoolDraftWire()..deniedAfterWrite = true;
    await review(tester, fixture);
    await tap(tester, 'Confirm private draft edit');
    expect(
      find.text('This exact school-wide draft is unavailable'),
      findsOneWidget,
    );
    expect(find.text('Private draft edit saved'), findsNothing);
    expect(find.text(_newBody), findsNothing);
    expect(fixture.writes, hasLength(1));
  });

  testWidgets('relock drops exact pending school-wide edit and late body', (
    tester,
  ) async {
    final pending = Completer<void>();
    final fixture = _SchoolDraftWire()..pending = pending;
    await review(tester, fixture);
    await tap(tester, 'Confirm private draft edit', settle: false);
    for (var i = 0; i < 45 && fixture.writes.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final sent = fixture.writes.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(sent.cancelToken?.isCancelled, isTrue);
    pending.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Private draft edit saved'), findsNothing);
    expect(find.text(_newBody), findsNothing);
    expect(fixture.writes, hasLength(1));
  });

  testWidgets(
    'relock drops exact pending school-wide publication and late body',
    (tester) async {
      final pending = Completer<void>();
      final fixture = _SchoolDraftWire()..pending = pending;
      await workspace(tester, fixture);
      await openDraft(tester);
      await tap(tester, 'Review school-wide publication');
      await tap(tester, 'Publish in Eduverse', settle: false);
      for (var i = 0; i < 45 && fixture.writes.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final sent = fixture.writes.single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(sent.cancelToken?.isCancelled, isTrue);
      pending.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Published in Eduverse'), findsNothing);
      expect(find.text('Synthetic original body'), findsNothing);
      expect(fixture.writes, hasLength(1));
    },
  );
}
