import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart' show membershipPath, otherMember;
import 'workspace_directory_test.dart' show allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _base = '/api/v1/schools/$schoolId/staff-leave';
const _queue = '$_base/review';
const _id = '10000000-1000-4000-8000-000000000001';
const _otherId = '10000000-1000-4000-8000-000000000002';
const _category = '10000000-1000-4000-8000-000000000005';
const _exact = '$_queue/$_id';
const _person = 'Fictional Staff Member';
const _grant = 'leave.review';

final _schoolDetails = {
  ...allowedSchool,
  'permissions': [_grant],
};
final _otherDetails = {
  ...otherMember,
  'permissions': [_grant],
};
final _requesterDetails = {
  ...allowedSchool,
  'permissions': ['leave.request', 'leave.categories.manage'],
};

class _LeaveReviewAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  List<RequestOptions> get writes =>
      requests.where((request) => request.method == 'PUT').toList();
  bool granted = true, enabled = true, foreign = false, own = false;
  bool partial = false, ranged = false, uncached = false, duplicate = false;
  bool loseReply = false, wrongReceipt = false, revokeAtReceipt = false;
  bool revokeAtExactRead = false;
  bool duplicateMember = false, duplicateCache = false, staleAge = false;
  bool unsupportedEncoding = false, badLength = false, oversizedGzip = false;
  int revision = 0;
  String state = 'PENDING';

  Map<String, Object?> _row(String id) => {
    'id': id,
    'categoryId': _category,
    'categoryLabel': 'Personal leave',
    'staffLabel': _person,
    'startsOn': '2026-11-27',
    'endsOn': '2026-11-28',
    'state': state,
    'revision': revision,
  };

  ResponseBody _json(
    Object? data, {
    int status = 200,
    bool controlRecord = false,
  }) {
    var raw = jsonEncode(data);
    if (controlRecord && duplicate) {
      raw = raw.replaceFirst(
        '"revision":$revision',
        '"revision":99,"revision":$revision',
      );
    }
    return ResponseBody.fromString(
      raw,
      controlRecord && partial ? 206 : status,
      headers: {
        'content-type': ['application/json'],
        if (!controlRecord || !uncached) 'cache-control': [
          'no-store', if (controlRecord && duplicateCache) 'no-store',
        ],
        if (controlRecord && staleAge) 'age': ['10'],
        if (controlRecord && (unsupportedEncoding || oversizedGzip))
          'content-encoding': [oversizedGzip ? 'gzip' : 'br'],
        if (controlRecord && (badLength || oversizedGzip))
          'content-length': [oversizedGzip ? '3073' : '1'],
        if (controlRecord && ranged) 'content-range': ['bytes 0-80/120'],
      },
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final path = request.path;
    if (path == membershipPath) {
      return _json([
        {
          ..._schoolDetails,
          'permissions': [if (granted) _grant],
        },
        _otherDetails,
        if (duplicateMember) _schoolDetails,
      ]);
    }
    if (path == '$_base/capabilities') {
      return _json({
        'canRequest': false,
        'canReview': granted,
        'canConfigure': false,
        'schoolToday': '2026-11-26',
      }, status: enabled ? 200 : 403);
    }
    if (path == _queue && request.method == 'GET') {
      return _json(state == 'PENDING' ? [_row(_id)] : [], controlRecord: true);
    }
    if (path == _exact && request.method == 'GET') {
      if (own) return _json(null, status: 404);
      if (revokeAtExactRead) granted = false;
      return _json(_row(foreign ? _otherId : _id), controlRecord: true);
    }
    if (path == '$_exact/decision' && request.method == 'PUT') {
      final body = request.data as Map<String, Object?>;
      if (body['expectedRevision'] != revision || state != 'PENDING') {
        return _json(null, status: 409);
      }
      state = body['decision'] == 'APPROVE' ? 'APPROVED' : 'REJECTED';
      revision++;
      if (revokeAtReceipt) granted = false;
      if (loseReply) {
        throw DioException.connectionError(
          requestOptions: request,
          reason: 'Synthetic interrupted response',
        );
      }
      return _json(_row(wrongReceipt ? _otherId : _id));
    }
    throw StateError('Unexpected synthetic request: ${request.method} $path');
  }

  @override
  void close({bool force = false}) {}
}

Matcher _decisionIssue(StaffLeaveDecisionIssue issue) => throwsA(
  isA<StaffLeaveDecisionFailure>().having(
    (error) => error.issue,
    'issue',
    issue,
  ),
);

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late _LeaveReviewAdapter adapter;
  late DateTime clock;
  late FakeAuth auth;
  final school = SchoolMembership.fromJson(_schoolDetails);
  final other = SchoolMembership.fromJson(_otherDetails);
  final requester = SchoolMembership.fromJson(_requesterDetails);

  setUp(() async {
    adapter = _LeaveReviewAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;
    clock = now;
    auth = FakeAuth()..onRefresh = (_) => issued('access-replaced', expires: 600);
    session = WorkspaceSession(auth, MemoryVault(), now: () => clock);
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<StaffLeaveQueueEntry> entry() async =>
      (await directory.openStaffLeaveReviewQueue(
        school,
        cancel: CancelToken(),
      )).rows.single;

  Future<StaffLeaveDecisionReview> review() async => directory
      .reviewStaffLeaveDecision(school, await entry(), cancel: CancelToken());

  test('reviewer-only can approve one exact request with a single revision-bound PUT', () async {
    final selection = await review();
    expect(selection.entry.staffLabel, _person);
    expect(selection.entry.category, 'Personal leave');
    expect(selection.entry.startsOn, DateTime.utc(2026, 11, 27));
    expect(adapter.writes, isEmpty);
    expect(
      await directory.decideReviewedStaffLeave(
        school,
        selection,
        StaffLeaveChoice.approve,
        cancel: CancelToken(),
      ),
      OwnStaffLeaveState.approved,
    );
    final request = adapter.writes.single;
    expect(request.path, '$_exact/decision');
    expect(request.data, {'decision': 'APPROVE', 'expectedRevision': 0});
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.headers['Authorization'], 'Bearer access-initial');
    expect(adapter.requests.last.path, '$_base/capabilities');
    expect(
      adapter.requests
          .skipWhile((row) => row != request)
          .where((row) => row.method == 'GET' && row.path == _exact),
      hasLength(1),
    );
  });

  test('lost rejection has only an exact GET readback and is never resent as approval', () async {
    final choice = await review();
    adapter.loseReply = true;
    await expectLater(
      directory.decideReviewedStaffLeave(
        school,
        choice,
        StaffLeaveChoice.reject,
        cancel: CancelToken(),
      ),
      _decisionIssue(StaffLeaveDecisionIssue.unconfirmed),
    );
    expect(
      await directory.checkStaffLeaveDecision(
        school,
        choice,
        cancel: CancelToken(),
      ),
      OwnStaffLeaveState.rejected,
    );
    await expectLater(
      directory.decideReviewedStaffLeave(
        school,
        choice,
        StaffLeaveChoice.approve,
        cancel: CancelToken(),
      ),
      _decisionIssue(StaffLeaveDecisionIssue.alreadyAttempted),
    );
    expect(adapter.writes.single.data, {
      'decision': 'REJECT',
      'expectedRevision': 0,
    });
  });

  test('requester/config-only, cross-school selection, native own record and stale review cannot write', () async {
    await expectLater(
      directory.openStaffLeaveReviewQueue(requester, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, isEmpty);
    final row = await entry();
    final size = adapter.requests.length;
    await expectLater(
      directory.reviewStaffLeaveDecision(other, row, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, hasLength(size));
    adapter.own = true;
    await expectLater(
      directory.reviewStaffLeaveDecision(school, row, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden),
    );
    adapter.own = false;
    adapter.revision++;
    await expectLater(
      directory.reviewStaffLeaveDecision(school, row, cancel: CancelToken()),
      _decisionIssue(StaffLeaveDecisionIssue.stale),
    );
    expect(adapter.writes, isEmpty);
  });

  test('incomplete, ranged, duplicate, uncacheable-proof missing and foreign exact payloads fail closed', () async {
    adapter.partial = true;
    await expectLater(entry(), failure(DirectoryFailureKind.unavailable));
    adapter.partial = false;
    adapter.ranged = true;
    await expectLater(entry(), failure(DirectoryFailureKind.invalidResponse));
    adapter.ranged = false;
    adapter.uncached = true;
    await expectLater(entry(), failure(DirectoryFailureKind.invalidResponse));
    adapter.uncached = false;
    adapter.duplicate = true;
    await expectLater(entry(), failure(DirectoryFailureKind.invalidResponse));
    adapter.duplicate = false;
    final row = await entry();
    adapter.foreign = true;
    await expectLater(
      directory.reviewStaffLeaveDecision(school, row, cancel: CancelToken()),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(adapter.writes, isEmpty);
  });

  test('duplicate membership and malformed exact wire never offer a review', () async {
    adapter.duplicateMember = true;
    await expectLater(entry(), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests.where((r) => r.path == _queue), isEmpty);
    adapter.duplicateMember = false;
    final row = await entry();
    for (final fault in ['cache', 'age', 'encoding', 'length', 'gzip']) {
      adapter
        ..duplicateCache = fault == 'cache'
        ..staleAge = fault == 'age'
        ..unsupportedEncoding = fault == 'encoding'
        ..badLength = fault == 'length'
        ..oversizedGzip = fault == 'gzip';
      await expectLater(directory.reviewStaffLeaveDecision(school, row,
        cancel: CancelToken()), failure(DirectoryFailureKind.invalidResponse));
    }
    expect(adapter.writes, isEmpty);
  });

  test('review bound to old bearer cannot dispatch after same-session refresh', () async {
    final item = await review();
    clock = clock.add(const Duration(seconds: 280));
    expect((await session.access()).token, 'access-replaced');
    await expectLater(directory.decideReviewedStaffLeave(school, item,
      StaffLeaveChoice.reject, cancel: CancelToken()),
      failure(DirectoryFailureKind.signInRequired));
    expect(adapter.writes, isEmpty);
  });

  test('lost decision fences same request even if pending revision appears newer', () async {
    final item = await review();
    adapter.loseReply = true;
    await expectLater(directory.decideReviewedStaffLeave(school, item,
      StaffLeaveChoice.reject, cancel: CancelToken()),
      _decisionIssue(StaffLeaveDecisionIssue.unconfirmed));
    adapter.state = 'PENDING';
    adapter.revision = 2;
    final newer = await entry();
    expect(directory.canOfferStaffLeaveDecision(school, newer), isFalse);
    await expectLater(directory.reviewStaffLeaveDecision(school, newer,
      cancel: CancelToken()), _decisionIssue(StaffLeaveDecisionIssue.alreadyAttempted));
    expect(adapter.writes, hasLength(1));
  });

  test('module loss, grant revocation and foreground change invalidate the exact selection', () async {
    final item = await review();
    adapter.enabled = false;
    await expectLater(
      directory.decideReviewedStaffLeave(
        school,
        item,
        StaffLeaveChoice.reject,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    adapter.enabled = true;
    adapter.granted = false;
    await expectLater(
      directory.checkStaffLeaveDecision(school, item, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden),
    );
    adapter.granted = true;
    session.suspendProtectedReads();
    final size = adapter.requests.length;
    await expectLater(
      directory.decideReviewedStaffLeave(
        school,
        item,
        StaffLeaveChoice.reject,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, hasLength(size));
    expect(adapter.writes, isEmpty);
  });

  test(
    'wrong receipt or lost grant after acceptance cannot report a decision',
    () async {
      final item = await review();
      adapter.wrongReceipt = true;
      adapter.revokeAtReceipt = true;
      await expectLater(
        directory.decideReviewedStaffLeave(
          school,
          item,
          StaffLeaveChoice.reject,
          cancel: CancelToken(),
        ),
        _decisionIssue(StaffLeaveDecisionIssue.unconfirmed),
      );
      await expectLater(
        directory.checkStaffLeaveDecision(school, item, cancel: CancelToken()),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.writes, hasLength(1));
    },
  );

  test(
    'recorded state refuses a foreign, inconsistent or revoked exact read',
    () async {
      adapter.revision = 2;
      final selected = await entry();
      adapter.state = 'WITHDRAWN';
      await expectLater(
        directory.readRecordedStaffLeaveState(
          school,
          selected,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      adapter.revision = 1;
      await expectLater(
        directory.readRecordedStaffLeaveState(
          school,
          selected,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      adapter.revision = 3;
      adapter.foreign = true;
      await expectLater(
        directory.readRecordedStaffLeaveState(
          school,
          selected,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      adapter.foreign = false;
      expect(
        await directory.readRecordedStaffLeaveState(
          school,
          selected,
          cancel: CancelToken(),
        ),
        OwnStaffLeaveState.withdrawn,
      );
      adapter.revokeAtExactRead = true;
      await expectLater(
        directory.readRecordedStaffLeaveState(
          school,
          selected,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.writes, isEmpty);
    },
  );

  testWidgets('staff reviewer explicitly checks a request resolved elsewhere', (
    tester,
  ) async {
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
    final link = find.text('Review staff leave').hitTestable();
    await tester.scrollUntilVisible(
      link,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text(_person), findsOneWidget);
    expect(find.text('Review request'), findsOneWidget);
    expect(
      adapter.requests.where((request) => request.path == _exact),
      isEmpty,
    );

    adapter.state = 'APPROVED';
    adapter.revision++;
    final check = find.text('Check recorded state');
    expect(check, findsOneWidget);
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('Current recorded state: Approved.'), findsOneWidget);
    expect(
      find.text('This check does not record or confirm any decision.'),
      findsOneWidget,
    );
    expect(find.text('Review approval'), findsNothing);
    expect(find.text('Confirm approval'), findsNothing);
    expect(find.text('Check this exact decision'), findsNothing);
    expect(
      adapter.requests.where((request) => request.path == _exact),
      hasLength(1),
    );
    expect(adapter.writes, isEmpty);

    await tester.tap(find.text('Back to pending requests'));
    await tester.pumpAndSettle();
    expect(find.text(_person), findsNothing);
    expect(find.text('Current recorded state: Approved.'), findsNothing);
    expect(
      find.text('No pending requests were returned for this page.'),
      findsOneWidget,
    );
    expect(adapter.writes, isEmpty);
  });

  testWidgets(
    'ordinary staff reviewer confirms separately and recovers with GET only',
    (tester) async {
      adapter.loseReply = true;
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
      final link = find.text('Review staff leave').hitTestable();
      await tester.scrollUntilVisible(
        link,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text(_person), findsOneWidget);
      expect(find.text('Staff leave'), findsNothing);
      await tester.tap(find.text('Review request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review rejection'));
      await tester.pumpAndSettle();
      expect(adapter.writes, isEmpty);
      await tester.tap(find.text('Confirm rejection'));
      await tester.pumpAndSettle();
      expect(adapter.writes, hasLength(1));
      expect(find.text('Confirm rejection'), findsNothing);
      await tester.tap(find.text('Check this exact decision'));
      await tester.pumpAndSettle();
      expect(find.text('Current recorded state: Rejected.'), findsOneWidget);
      expect(
        find.text('A check cannot tell which request changed the record.'),
        findsOneWidget,
      );
      expect(adapter.writes, hasLength(1));
    },
  );
}
