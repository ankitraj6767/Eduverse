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
    show AppLifecycleState, FilledButton, OutlinedButton, Scrollable, TextField;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _id = '10274131-70d2-43c0-9c66-384276b91c25';
const _creationId = 'a1950000-0000-4000-8000-000000000001';
const _creationTitle = 'Synthetic new school-wide draft';
const _creationBody = 'Synthetic new school-wide body';
const _otherId = '10274131-70d2-43c0-9c66-384276b91c26';
const _root = '/api/v1/schools/$schoolId/announcements';
const _caps = '$_root/capabilities';
const _detail = '$_root/$_id';
const _creationDetail = '$_root/$_creationId';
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
  bool deniedAfterWrite = false, commitLost = false, drop = false, withdrawn = false;
  bool ranged = false, wrongReceipt = false, wrongPublicationTime = false;
  int revision = 4;
  bool creationMode = false, created = false, creationPointMalformed = false;
  int creationPostStatus = 201;
  Completer<void>? creationPending;
  Map<String, Object?> get createdDraft => {
    'id': _creationId, 'yearId': null, 'classId': null,
    'title': _creationTitle, 'body': _creationBody,
    'state': 'DRAFT', 'revision': 0, 'publishedAt': null,
  };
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
    'state': withdrawn ? 'WITHDRAWN' : published ? 'PUBLISHED' : 'DRAFT',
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
        granted && !(writes.isNotEmpty && deniedAfterWrite)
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
    } else if (creationMode && path == _root && request.method == 'POST') {
      expect(request.data, {'yearId': null, 'classId': null, 'title': _creationTitle, 'body': _creationBody});
      await creationPending?.future;
      created = true;
      status = creationPostStatus;
      body = status == 201 ? createdDraft : null;
    } else if (creationMode && path == _creationDetail && request.method == 'GET') {
      status = created ? 200 : 404;
      body = created ? createdDraft : null;
    } else if (path == _detail) {
      body = draft(changed: updated);
    } else if (path == _publication && request.method == 'PUT') {
      await pending?.future;
      if (!drop) {
        published = true;
        withdrawn = (request.data as Map<String, Object?>)['state'] == 'WITHDRAWN';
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
        if ((ranged && (path == _edit || path == _publication)) ||
            (creationPointMalformed && path == _creationDetail))
          'content-range': ['bytes 0-15/256'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DateTime clock;

  setUp(() {
    clock = now;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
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
      await expectLater(prepare(), throwsA(isA<DirectoryFailure>()));
      expect(fixture.writes.single.path, _publication);
      expect(fixture.published, isFalse);
    },
  );

  test('exact published notice withdrawal is one send; lost receipt fences until matching GET only', () async {
    final fixture = _SchoolDraftWire()..published = true..commitLost = true;
    await signIn(fixture);
    final actor = SchoolMembership.fromJson(_manager);
    final token = CancelToken();
    final review = await directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token);
    final held = await directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token);
    expect(review.title, 'Synthetic original title');
    expect(await directory.confirmSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.uncertain);
    expect(await directory.confirmSchoolNoticeWithdrawal(actor, held, cancel: token), SchoolNoticeWithdrawalOutcome.notSent);
    expect(fixture.writes.single.data, {'state': 'WITHDRAWN', 'expectedRevision': 4});
    fixture.foreign = true;
    expect(await directory.checkSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.uncertain);
    fixture.foreign = false;
    expect(await directory.checkSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.observed);
    expect(fixture.writes, hasLength(1));
  });

  test('uncertain school-wide publication blocks withdrawal even when published row appears', () async {
    final fixture = _SchoolDraftWire()..commitLost = true;
    await signIn(fixture);
    final actor = SchoolMembership.fromJson(_manager);
    final token = CancelToken();
    final draft = await directory.openKnownSchoolNoticeDraft(actor, _id, cancel: token);
    final publish = await directory.reviewSchoolNoticePublication(actor, draft, cancel: token);
    expect((await directory.publishReviewedSchoolNotice(actor, publish, cancel: token)).outcome, SchoolNoticePublicationOutcome.unconfirmed);
    await expectLater(directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token), throwsA(isA<DirectoryFailure>()));
    expect((await directory.checkReviewedSchoolNoticePublication(actor, publish, cancel: token)).outcome, SchoolNoticePublicationOutcome.observed);
    final withdrawal = await directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token);
    fixture.commitLost = false;
    expect(await directory.confirmSchoolNoticeWithdrawal(actor, withdrawal, cancel: token), SchoolNoticeWithdrawalOutcome.recorded);
    expect(fixture.writes, hasLength(2));
  });

  test('withdrawal stale text, changed receipt timestamp, later revision and grant loss cannot release uncertainty', () async {
    final fixture = _SchoolDraftWire()..published = true;
    await signIn(fixture);
    final actor = SchoolMembership.fromJson(_manager);
    final token = CancelToken();
    final stale = await directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token);
    fixture.updated = true;
    expect(await directory.confirmSchoolNoticeWithdrawal(actor, stale, cancel: token), SchoolNoticeWithdrawalOutcome.notSent);
    expect(fixture.writes, isEmpty);
    fixture.updated = false;
    final review = await directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token);
    fixture.wrongPublicationTime = true;
    expect(await directory.confirmSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.uncertain);
    fixture.revision++;
    expect(await directory.checkSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.uncertain);
    fixture.revision--;
    expect(await directory.checkSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.uncertain);
    await expectLater(directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token), throwsA(isA<DirectoryFailure>()));
    expect(fixture.writes, hasLength(1));
  });

  test('withdrawal current grant lost after accepted write cannot confirm or resend', () async {
    final fixture = _SchoolDraftWire()..published = true..deniedAfterWrite = true;
    await signIn(fixture);
    final actor = SchoolMembership.fromJson(_manager);
    final token = CancelToken();
    final review = await directory.reviewKnownSchoolNoticeWithdrawal(actor, _id, cancel: token);
    expect(await directory.confirmSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.uncertain);
    expect(await directory.checkSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.uncertain);
    expect(await directory.confirmSchoolNoticeWithdrawal(actor, review, cancel: token), SchoolNoticeWithdrawalOutcome.notSent);
    expect(fixture.writes, hasLength(1));
  });

  testWidgets('known school-wide withdrawal explicit confirmation', (tester) async {
    final fixture = _SchoolDraftWire()..published = true;
    await workspace(tester, fixture);
    await tap(tester, _entry);
    await tester.enterText(find.byType(TextField).first, _id);
    await tap(tester, 'Review exact published notice withdrawal');
    expect(fixture.writes, isEmpty);
    await tap(tester, 'Confirm school-wide withdrawal');
    expect(find.textContaining('matching read-back were verified'), findsOneWidget);
    expect(fixture.writes.single.data, {'state': 'WITHDRAWN', 'expectedRevision': 4});
  });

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
  Future<void> prepareCreation(WidgetTester tester, _SchoolDraftWire fixture) async {
    fixture.creationMode = true;
    await workspace(tester, fixture);
    await tap(tester, _entry);
    await tap(tester, 'Create school-wide notice draft');
    expect(find.text('Create one private school-wide draft'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), '  $_creationTitle  ');
    await tester.enterText(find.byType(TextField).at(1), '  $_creationBody  ');
    await tap(tester, 'Review exact new school-wide draft');
    expect(find.text('Review new private school-wide draft'), findsOneWidget);
    expect(find.text(_creationTitle), findsOneWidget);
    expect(find.text(_creationBody), findsOneWidget);
    expect(fixture.writes, isEmpty);
  }

  testWidgets('one explicitly reviewed school-wide draft and fresh exact edit handoff without publication', (tester) async {
    final fixture = _SchoolDraftWire();
    await prepareCreation(tester, fixture);
    final create = find.widgetWithText(FilledButton, 'Create reviewed school-wide draft');
    expect(tester.widget<FilledButton>(create).onPressed, isNull);
    await tap(tester, 'I confirm creating this exact school-wide draft once.');
    await tap(tester, 'Create reviewed school-wide draft');
    expect(find.textContaining('Exact private school-wide draft created and verified.'), findsOneWidget);
    expect(fixture.writes.map((r) => r.method), ['POST']);
    expect(fixture.requests.where((r) => r.path == _creationDetail).length, 1);
    await tap(tester, 'Open verified private draft for editing');
    expect(find.text('Edit private draft text'), findsOneWidget);
    expect(find.text(_creationTitle), findsOneWidget);
    expect(find.text(_creationBody), findsOneWidget);
    expect(fixture.requests.where((r) => r.path == _creationDetail).length, 2);
    expect(fixture.writes.map((r) => r.method), ['POST']);
    expect(fixture.requests.where((r) => r.path.endsWith('/publication')), isEmpty);
    await session.access(rejected: await session.access());
    await tester.pumpAndSettle();
    expect(find.text(_creationTitle), findsNothing);
    expect(find.text(_creationBody), findsNothing);
    expect(find.text('Review draft edit'), findsNothing);
    expect(fixture.writes.length, 1);
  });

  testWidgets('school-wide capability blocks creation pane before raw text is collected', (tester) async {
    final fixture = _SchoolDraftWire()
      ..creationMode = true
      ..schoolWide = false;
    await workspace(tester, fixture);
    await tap(tester, _entry);
    await tap(tester, 'Create school-wide notice draft');
    expect(find.text('School-wide draft creation access could not be verified.'), findsOneWidget);
    expect(find.text('New school-wide draft title'), findsNothing);
    expect(fixture.writes, isEmpty);
  });

  testWidgets('uncertain creation with exact known private receipt checks once without resubmission and no edit handoff before verification', (tester) async {
    final fixture = _SchoolDraftWire()..creationPointMalformed = true;
    await prepareCreation(tester, fixture);
    await tap(tester, 'I confirm creating this exact school-wide draft once.');
    await tap(tester, 'Create reviewed school-wide draft');
    expect(find.textContaining('Do not resend or search by title.'), findsOneWidget);
    expect(find.text('Open verified private draft for editing'), findsNothing);
    expect(find.text('Create reviewed school-wide draft'), findsNothing);
    fixture.creationPointMalformed = false;
    await tap(tester, 'Check exact known school-wide draft only');
    expect(find.textContaining('Matching private school-wide draft observed'), findsOneWidget);
    expect(fixture.writes.length, 1);
    fixture.schoolWide = false;
    await tap(tester, 'Open verified private draft for editing');
    expect(find.textContaining('could not be reopened for editing'), findsOneWidget);
    expect(find.text('Edit private draft text'), findsNothing);
    expect(find.text('Create reviewed school-wide draft'), findsNothing);
    expect(fixture.writes.length, 1);
  });

  testWidgets('lost creation response provides no guessed locator or resend; navigation clears review', (tester) async {
    final fixture = _SchoolDraftWire()..creationPostStatus = 503;
    await prepareCreation(tester, fixture);
    await tap(tester, 'I confirm creating this exact school-wide draft once.');
    await tap(tester, 'Create reviewed school-wide draft');
    expect(find.textContaining('Do not resend or search by title.'), findsOneWidget);
    expect(find.text('Check exact known school-wide draft only'), findsNothing);
    expect(find.text('Create reviewed school-wide draft'), findsNothing);
    expect(fixture.writes.length, 1);
    expect(fixture.requests.where((r) => r.path == _creationDetail), isEmpty);
    await tap(tester, 'Return to school-wide notice options');
    expect(find.text(_creationTitle), findsNothing);
    expect(find.text(_creationBody), findsNothing);
    expect(fixture.writes.length, 1);
  });

  testWidgets('bearer rotation during creation review clears raw draft and prevents dispatch', (tester) async {
    final fixture = _SchoolDraftWire();
    await prepareCreation(tester, fixture);
    await session.access(rejected: await session.access());
    await tester.pumpAndSettle();
    expect(find.text(_creationTitle), findsNothing);
    expect(find.text(_creationBody), findsNothing);
    expect(find.text('Create reviewed school-wide draft'), findsNothing);
    expect(fixture.writes, isEmpty);
  });

  testWidgets('raw relock during one pending creation suppresses late receipt and clears copied text', (tester) async {
    final gate = Completer<void>();
    final fixture = _SchoolDraftWire()..creationPending = gate;
    await prepareCreation(tester, fixture);
    await tap(tester, 'I confirm creating this exact school-wide draft once.');
    await tap(tester, 'Create reviewed school-wide draft', settle: false);
    for (var i = 0; i < 100 && fixture.writes.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(fixture.writes.length, 1);
    final epoch = session.suspendProtectedReads();
    await tester.pump();
    expect(find.text(_creationTitle), findsNothing);
    expect(find.text(_creationBody), findsNothing);
    expect(fixture.writes.single.cancelToken?.isCancelled, isTrue);
    gate.complete();
    await tester.pumpAndSettle();
    await session.resumeProtectedReads(epoch, revalidate: false);
    await tester.pumpAndSettle();
    expect(find.text('Open verified private draft for editing'), findsNothing);
    expect(fixture.writes.length, 1);
  });

  testWidgets('actual bearer expiry timer clears reviewed creation text without sending', (tester) async {
    final fixture = _SchoolDraftWire();
    await prepareCreation(tester, fixture);
    clock = now.add(const Duration(minutes: 5, seconds: 1));
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(_creationTitle), findsNothing);
    expect(find.text(_creationBody), findsNothing);
    expect(find.text('Create reviewed school-wide draft'), findsNothing);
    expect(fixture.writes, isEmpty);
  });

  testWidgets('actual bearer expiry clears copied verified draft after explicit editor handoff', (tester) async {
    final fixture = _SchoolDraftWire();
    await prepareCreation(tester, fixture);
    await tap(tester, 'I confirm creating this exact school-wide draft once.');
    await tap(tester, 'Create reviewed school-wide draft');
    await tap(tester, 'Open verified private draft for editing');
    expect(find.text('Edit private draft text'), findsOneWidget);
    expect(find.text(_creationTitle), findsOneWidget);
    expect(find.text(_creationBody), findsOneWidget);
    clock = now.add(const Duration(minutes: 5, seconds: 1));
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(_creationTitle), findsNothing);
    expect(find.text(_creationBody), findsNothing);
    expect(find.text('Review draft edit'), findsNothing);
    expect(find.text('Review school-wide publication'), findsNothing);
    expect(fixture.writes.length, 1);
    expect(fixture.requests.where((r) => r.path == _creationDetail).length, 2);
  });

  testWidgets('closing a pending draft creation synchronously cancels owned request and cannot reopen from late response', (tester) async {
    final gate = Completer<void>();
    final fixture = _SchoolDraftWire()..creationPending = gate;
    await prepareCreation(tester, fixture);
    await tap(tester, 'I confirm creating this exact school-wide draft once.');
    await tap(tester, 'Create reviewed school-wide draft', settle: false);
    for (var i = 0; i < 100 && fixture.writes.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    try {
      expect(fixture.writes.length, 1);
      await tap(tester, 'Return to school-wide notice options', settle: false);
      // The owned request is cancelled by the close callback itself, before
      // the child can be detached or its late completion presented.
      expect(fixture.writes.single.cancelToken?.isCancelled, isTrue);
      await tester.pump();
      expect(find.text(_creationTitle), findsNothing);
      expect(find.text(_creationBody), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Open verified private draft for editing'), findsNothing);
      expect(fixture.writes.length, 1);
      expect(fixture.requests.where((r) => r.path == _creationDetail), isEmpty);
    } finally {
      if (!gate.isCompleted) gate.complete();
    }
  });

}
