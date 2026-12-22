import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:eduverse_mobile/features/workspace/presentation/reviewed_class_staff_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialApp, Scaffold, TextField, Scrollable, AppLifecycleState, Size;

import 'academic_browse_test.dart'
    show firstClassesPath, firstClass, firstYear, yearsPath;
import 'workspace_directory_test.dart' show allowedSchool, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _membership = '/api/v1/me/schools';
final _base = '$firstClassesPath/${firstClass['id']}/staff/reviewed';
final _inspect = '$_base/inspection';
const _subject = 'synthetic-known-member?🙂';
const _inspectGrants = [
  'academics.class-staff.manage', 'academics.manage', 'academics.read', 'schools.roles.manage',
];
const _allGrants = [..._inspectGrants, 'students.read', 'attendance.read', 'attendance.manage'];
final _manager = {...allowedSchool, 'permissions': _allGrants};
final _operationPattern = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

ResponseBody _wire(Object? body, {
  int status = 200, String? raw, bool private = true,
  bool range = false, String media = 'application/json; charset=utf-8',
}) => ResponseBody.fromString(raw ?? jsonEncode(body), status, headers: {
  'content-type': [media],
  if (private) 'cache-control': ['no-store'],
  if (range) 'content-range': ['bytes 0-9/10'],
});

class _Api implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  List<String> grants = _allGrants;
  String state = 'VIEW';
  int revision = 0;
  int posts = 0;
  int receiptReads = 0;
  int inspectStatus = 200;
  int postStatus = 201;
  String? inspectRaw;
  bool inspectPrivate = true;
  bool inspectRange = false;
  bool loseAuthorityAfterReceipt = false;
  bool loseActionAfterPost = false;
  bool responseLost = false;
  bool postWrongSubject = false;
  bool postCacheable = false;
  bool receiptWrongRevision = false;
  bool nextStateMoved = false;
  bool leaveStateUnchanged = false;
  Map<String, Object?>? operation;
  Map<String, Object?>? receipt;
  Completer<RequestOptions>? pendingStart;
  Completer<ResponseBody>? pendingReply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request, Stream<Uint8List>? body, Future<void>? cancel,
  ) async {
    calls.add(request);
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cache-Control'], 'no-store');
    if (request.method == 'GET') {
      if (request.path == _membership) return _wire([{...allowedSchool, 'permissions': grants}]);
      if (request.path == yearsPath) return _wire([firstYear]);
      if (request.path == firstClassesPath) return _wire([firstClass]);
      if (request.path == _inspect) {
        expect(request.queryParameters, {'subject': _subject});
        return _wire({'revision': revision, 'state': state}, status: inspectStatus,
          raw: inspectRaw, private: inspectPrivate, range: inspectRange);
      }
      if (operation != null && request.path == '$_base/${operation!['operationId']}') {
        receiptReads++;
        expect(request.queryParameters, isEmpty);
        if (loseAuthorityAfterReceipt) grants = ['academics.read'];
        return _wire(receiptWrongRevision ? {...receipt!, 'resultRevision': 999} : receipt);
      }
    }
    if (request.method == 'POST' && request.path == _base) {
      posts++;
      expect(posts, 1, reason: 'No automatic or repeated reviewed POST');
      expect(request.queryParameters, isEmpty);
      expect(request.responseType, ResponseType.stream);
      expect(request.receiveDataWhenStatusError, isFalse);
      expect(request.contentType, Headers.jsonContentType);
      final wire = BytesBuilder();
      await for (final part in body!) { wire.add(part); }
      final decoded = jsonDecode(utf8.decode(wire.takeBytes())) as Map<String, Object?>;
      expect(decoded.keys.toSet(), {'operationId', 'subject', 'expectedRevision', 'expectedState', 'desiredState'});
      expect(decoded['subject'], _subject);
      expect(decoded['expectedRevision'], revision);
      expect(decoded['expectedState'], state);
      expect(_operationPattern.hasMatch(decoded['operationId'] as String), isTrue);
      operation = decoded;
      receipt = {...decoded, 'resultRevision': revision + 1};
      if (!leaveStateUnchanged) {
        revision++;
        state = decoded['desiredState'] as String;
      }
      if (nextStateMoved) { revision++; state = 'ABSENT'; }
      if (loseActionAfterPost) grants = _inspectGrants;
      if (pendingStart != null) {
        pendingStart!.complete(request);
        return await pendingReply!.future;
      }
      if (responseLost) {
        throw DioException(requestOptions: request, type: DioExceptionType.connectionError);
      }
      return _wire(postWrongSubject ? {...receipt!, 'subject': 'foreign-subject'} : receipt,
        status: postStatus, private: !postCacheable);
    }
    // Any legacy writer, list or discovery is unexpected and cannot succeed.
    return _wire(null, status: 404);
  }
  @override
  void close({bool force = false}) {}
}

Matcher _issue(ReviewedClassStaffIssue issue) => throwsA(same(issue));

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_manager);
  setUp(() async {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<(AcademicYear, AcademicClass)> selected(_Api api) async {
    dio.httpClientAdapter = api;
    final year = (await directory.academicYears(school)).single;
    return (year, (await directory.academicClasses(school, year)).single);
  }

  Future<ClassStaffReviewedInspection> inspect(_Api api, CancelToken lifetime) async {
    final scope = await selected(api);
    return directory.inspectReviewedClassStaff(school, scope.$1, scope.$2, _subject, lifetime: lifetime);
  }

  test('exact manager scope, one POST and fresh same-issuer receipt; historical not current', () async {
    final api = _Api()..nextStateMoved = true..loseActionAfterPost = true;
    final row = await inspect(api, CancelToken());
    expect(row.state, ClassStaffStoredState.view);
    expect(row.revision, 0);
    expect(directory.reviewClassStaffChange(school, row, ClassStaffStoredState.view), isNull);
    final review = directory.reviewClassStaffChange(school, row, ClassStaffStoredState.mark)!;
    final result = await directory.confirmReviewedClassStaff(school, review);
    expect(result.disposition, ReviewedClassStaffReceiptDisposition.recorded);
    expect(result.expectedRevision, 0);
    expect(result.resultRevision, 1);
    expect(result.desiredState, ClassStaffStoredState.mark);
    expect(api.state, 'ABSENT'); // later assignment state isn't the receipt.
    expect(api.posts, 1);
    expect(api.receiptReads, 1);
    expect(api.calls.where((r) => r.path == _inspect).length, 2);
    expect(directory.reviewClassStaffChange(school, row, ClassStaffStoredState.mark), isNull);
    await expectLater(directory.confirmReviewedClassStaff(school, review), _issue(ReviewedClassStaffIssue.attempted));
    expect(api.posts, 1);
    expect(api.calls.every((r) => r.method == 'GET' || r.path == _base), isTrue);
  });

  test('exact historical POST 200 still requires fresh private receipt GET', () async {
    final api = _Api()..postStatus = 200;
    final row = await inspect(api, CancelToken());
    final review = directory.reviewClassStaffChange(school, row, ClassStaffStoredState.absent)!;
    final result = await directory.confirmReviewedClassStaff(school, review);
    expect(result.disposition, ReviewedClassStaffReceiptDisposition.previouslyRecorded);
    expect(result.desiredState, ClassStaffStoredState.absent);
    expect(api.receiptReads, 1);
    expect(api.posts, 1);
  });

  test('default-disabled or wrong scope never falls back to legacy mutation/discovery', () async {
    final api = _Api()..inspectStatus = 404;
    final scope = await selected(api);
    await expectLater(directory.inspectReviewedClassStaff(
      school, scope.$1, scope.$2, _subject, lifetime: CancelToken(),
    ), failure(DirectoryFailureKind.forbidden));
    expect(api.posts, 0);
    expect(api.calls.map((r) => r.path), [yearsPath, firstClassesPath, _membership, _inspect]);
    final noGrant = SchoolMembership.fromJson({...allowedSchool, 'permissions': ['academics.read']});
    final other = SchoolMembership.fromJson({..._manager, 'id': 'bee3e01f-171e-4555-8ea3-97cfb8f37015', 'slug': 'peer'});
    await expectLater(directory.inspectReviewedClassStaff(
      noGrant, scope.$1, scope.$2, _subject, lifetime: CancelToken(),
    ), failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.inspectReviewedClassStaff(
      other, scope.$1, scope.$2, _subject, lifetime: CancelToken(),
    ), failure(DirectoryFailureKind.forbidden));
    for (final bad in [' ', ' $_subject', '$_subject\u0000', String.fromCharCode(0xd800)]) {
      await expectLater(directory.inspectReviewedClassStaff(
        school, scope.$1, scope.$2, bad, lifetime: CancelToken(),
      ), failure(DirectoryFailureKind.invalidResponse));
    }
    expect(api.calls.length, 4);
  });

  test('strict closed private inspection: duplicates, float, partial/cacheable and extra fields', () async {
    final api = _Api();
    final scope = await selected(api);
    Future<ClassStaffReviewedInspection> read() => directory.inspectReviewedClassStaff(
      school, scope.$1, scope.$2, _subject, lifetime: CancelToken(),
    );
    for (final raw in [
      '{"revision":0,"state":"VIEW","extra":false}',
      '{"revision":0.0,"state":"VIEW"}',
      r'{"revision":0,"re\u0076ision":1,"state":"VIEW"}',
      '{"revision":9007199254740992,"state":"VIEW"}',
      '{"revision":0,"state":"OWNER"}',
    ]) {
      api.inspectRaw = raw;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    }
    api.inspectRaw = null;
    api.inspectPrivate = false;
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    api.inspectPrivate = true;
    api.inspectRange = true;
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    expect(api.posts, 0);
  });

  test('ABA state same but revision changed; stale proof never POSTs and fresh review is distinct', () async {
    final api = _Api();
    final lifetime = CancelToken(), scope = await selected(api);
    final row = await directory.inspectReviewedClassStaff(school, scope.$1, scope.$2, _subject, lifetime: lifetime);
    final review = directory.reviewClassStaffChange(school, row, ClassStaffStoredState.mark)!;
    api.revision = 2; // VIEW -> ABSENT -> VIEW; same state, new revision.
    await expectLater(directory.confirmReviewedClassStaff(school, review), _issue(ReviewedClassStaffIssue.stale));
    expect(api.posts, 0);
    final fresh = await directory.inspectReviewedClassStaff(school, scope.$1, scope.$2, _subject, lifetime: lifetime);
    expect(fresh.state, row.state);
    expect(fresh.revision, 2);
    expect(directory.reviewClassStaffChange(school, fresh, ClassStaffStoredState.mark), isNotNull);
    expect(directory.reviewClassStaffChange(school, row, ClassStaffStoredState.mark), isNull);
  });

  test('fresh action grant loss before send and target inspection failure never POST', () async {
    final api = _Api();
    final row = await inspect(api, CancelToken());
    final review = directory.reviewClassStaffChange(school, row, ClassStaffStoredState.mark)!;
    api.grants = _inspectGrants;
    await expectLater(directory.confirmReviewedClassStaff(school, review), _issue(ReviewedClassStaffIssue.denied));
    expect(api.posts, 0);
    final inspectOnly = SchoolMembership.fromJson({...allowedSchool, 'permissions': _inspectGrants});
    final scope = await selected(api);
    final current = await directory.inspectReviewedClassStaff(inspectOnly, scope.$1, scope.$2, _subject, lifetime: CancelToken());
    expect(directory.reviewClassStaffChange(inspectOnly, current, ClassStaffStoredState.mark), isNull);
    api.revision = 1;
    final later = await directory.inspectReviewedClassStaff(inspectOnly, scope.$1, scope.$2, _subject, lifetime: CancelToken());
    final revoke = directory.reviewClassStaffChange(inspectOnly, later, ClassStaffStoredState.absent)!;
    api.inspectStatus = 404;
    await expectLater(directory.confirmReviewedClassStaff(inspectOnly, revoke), _issue(ReviewedClassStaffIssue.denied));
    expect(api.posts, 0);
  });

  test('lost response permits only explicit same operation GET, never resend', () async {
    final api = _Api()..responseLost = true;
    final row = await inspect(api, CancelToken());
    final review = directory.reviewClassStaffChange(school, row, ClassStaffStoredState.mark)!;
    await expectLater(directory.confirmReviewedClassStaff(school, review), _issue(ReviewedClassStaffIssue.unconfirmed));
    expect(review.mayCheckReceipt, isTrue);
    expect(api.receiptReads, 0);
    await expectLater(directory.confirmReviewedClassStaff(school, review), _issue(ReviewedClassStaffIssue.attempted));
    final result = await directory.checkReviewedClassStaffReceipt(school, review);
    expect(result.disposition, ReviewedClassStaffReceiptDisposition.exactHistoricalCheck);
    expect(api.posts, 1);
    expect(api.receiptReads, 1);
  });

  for (final variant in ['subject', 'cache', 'status', 'conflict', 'receipt', 'authority']) {
    test('bad $variant after send is never success or automatic resend', () async {
      final api = _Api();
      if (variant == 'subject') api.postWrongSubject = true;
      if (variant == 'cache') api.postCacheable = true;
      if (variant == 'status') api.postStatus = 202;
      if (variant == 'conflict') api.postStatus = 409;
      if (variant == 'receipt') api.receiptWrongRevision = true;
      if (variant == 'authority') api.loseAuthorityAfterReceipt = true;
      final row = await inspect(api, CancelToken());
      final review = directory.reviewClassStaffChange(school, row, ClassStaffStoredState.mark)!;
      await expectLater(directory.confirmReviewedClassStaff(school, review), _issue(ReviewedClassStaffIssue.unconfirmed));
      await expectLater(directory.confirmReviewedClassStaff(school, review), _issue(ReviewedClassStaffIssue.attempted));
      expect(api.posts, 1);
    });
  }

  test('two panes and foreground relock cannot resend the same exact revision', () async {
    final api = _Api()..pendingStart = Completer<RequestOptions>()
      ..pendingReply = Completer<ResponseBody>()..leaveStateUnchanged = true;
    final scope = await selected(api);
    final a = await directory.inspectReviewedClassStaff(school, scope.$1, scope.$2, _subject, lifetime: CancelToken());
    final b = await directory.inspectReviewedClassStaff(school, scope.$1, scope.$2, _subject, lifetime: CancelToken());
    final first = directory.reviewClassStaffChange(school, a, ClassStaffStoredState.mark)!;
    final duplicate = directory.reviewClassStaffChange(school, b, ClassStaffStoredState.absent)!;
    final pending = directory.confirmReviewedClassStaff(school, first);
    await api.pendingStart!.future;
    await expectLater(directory.confirmReviewedClassStaff(school, duplicate), _issue(ReviewedClassStaffIssue.attempted));
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    api.pendingReply!.complete(_wire(api.receipt, status: 201));
    await expectLater(pending, _issue(ReviewedClassStaffIssue.unconfirmed));
    final reopened = await inspect(api, CancelToken());
    expect(reopened.revision, 0);
    expect(directory.hasAttemptedReviewedClassStaff(school, reopened), isTrue);
    expect(directory.reviewClassStaffChange(school, reopened, ClassStaffStoredState.mark), isNull);
    expect(api.posts, 1);
    expect(api.receiptReads, 0);
  });

  testWidgets('known identifier review is explicit and historical receipt not effective assignment', (tester) async {
    final api = _Api();
    // The real Dio catalogue fixture must finish before the widget fake clock
    // starts driving frames; no pre-pump network future may block fakeAsync.
    final scope = (await tester.runAsync(() => selected(api)))!;
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReviewedClassStaffView(
      school: school, year: scope.$1, course: scope.$2, runtime: WorkspaceRuntime(session, directory),
    ))));
    await tester.scrollUntilVisible(find.byType(TextField), 100, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byType(TextField), _subject);
    Future<void> tap(String label) async {
      final target = find.text(label).hitTestable();
      await tester.scrollUntilVisible(target, 120, scrollable: find.byType(Scrollable).first);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap('Inspect exact assignment');
    expect(api.posts, 0);
    await tap('Review Stored marking assignment');
    expect(api.posts, 0);
    await tap('Confirm reviewed transition');
    expect(api.posts, 1);
    expect(api.receiptReads, 1);
    expect(find.text('Recorded transition verified.'), findsOneWidget);
    expect(find.text('This is a historical receipt, not a current assignment or effective entitlement.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Existing pane relock clears both typed member and historical content.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Reviewed assignment access is unavailable. Reopen an authorized class.'), findsOneWidget);
    expect(find.text('Recorded transition verified.'), findsNothing);
  });
}
