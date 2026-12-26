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

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/my-staff-leave';
const _cap = '/api/v1/schools/$schoolId/staff-leave/capabilities';
const _categories = '$_root/categories';
const _requests = '$_root/requests';
const _firstDay = '2028-02-29';
const _lastDay = '2028-03-29';
const _label = 'Synthetic leave category 1';
final _member = {
  ...activeMember,
  'permissions': ['leave.request'],
};
String _categoryId(int n) =>
    '83eaf087-3912-4442-aa55-${n.toString().padLeft(12, '0')}';
String _requestId(int n) =>
    'ed8b0b3d-7071-4879-be08-${n.toString().padLeft(12, '0')}';
final _detail = '$_requests/${_requestId(1)}';
final _withdraw = '$_detail/withdrawal';

Map<String, Object?> _capability({
  bool allowed = true,
  String today = _firstDay,
}) => {
  'canRequest': allowed,
  'canReview': true,
  'canConfigure': false,
  'schoolToday': today,
};

Map<String, Object?> _category(int n) => {
  'id': _categoryId(n),
  'label': 'Synthetic leave category $n',
  'code': 'CATEGORY_$n',
};

Map<String, Object?> _request(
  int n, {
  String state = 'PENDING',
  int revision = 0,
}) => {
  'id': _requestId(n),
  'categoryId': _categoryId(1),
  'categoryLabel': _label,
  'startsOn': _firstDay,
  'endsOn': _lastDay,
  'state': state,
  'revision': revision,
};

(int, Object?) _standard(RequestOptions request) => switch (request.path) {
  membershipPath => (200, [_member]),
  _cap => (200, _capability()),
  _categories => (200, [_category(1)]),
  _requests when request.method == 'POST' => (201, _request(1)),
  _requests => (200, [_request(1)]),
  _ when request.path == _detail => (200, _request(1)),
  _ when request.path == _withdraw => (
    200,
    _request(1, state: 'WITHDRAWN', revision: 1),
  ),
  _ => (404, null),
};

Matcher _issue(StaffLeaveWriteIssue value) => throwsA(
  isA<StaffLeaveWriteFailure>().having((error) => error.issue, 'issue', value),
);

class _ReferenceAdapter extends DirectoryAdapter {
  _ReferenceAdapter(super.reply);

  bool private = true;
  bool ranged = false;
  String detailMedia = 'application/json';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (status, body) = await reply(options);
    return ResponseBody.fromString(
      options.path=='$_requests/recorded-observation'&&status==404&&body==null?'':jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [
          options.path == _detail ? detailMedia : 'application/json',
        ],
        if (options.path != _detail || private) 'cache-control': ['no-store'],
        if (options.path == _detail && ranged)
          'content-range': ['bytes 0-40/100'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late DateTime clock;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);

  setUp(() {
    clock=now;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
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

  Future<StaffLeaveAccess> authorized(DirectoryAdapter adapter) async {
    await signIn(adapter);
    return directory.staffLeaveAccess(school);
  }

  Future<void> tapList(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      125,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool enter = true,
  }) async {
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
    if (enter) await tapList(tester, 'Staff leave');
  }

  Future<void> compose(WidgetTester tester) async {
    await tapList(tester, 'Request staff leave');
    await tapList(tester, _label);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(0), _firstDay);
    await tester.enterText(fields.at(1), _lastDay);
    await tester.pump();
    await tapList(tester, 'Review staff leave');
  }

  test(
    'requires effective self-request permission and exact active capability',
    () async {
      var active = false;
      final adapter = _ReferenceAdapter(
        (r) =>
            r.path == _cap ? (200, _capability(allowed: active)) : _standard(r),
      );
      await signIn(adapter);
      final reviewer = SchoolMembership.fromJson({
        ..._member,
        'permissions': ['leave.review'],
      });
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(directory.staffLeaveAccess(reviewer), denied);
      expect(adapter.requests, isEmpty);
      await expectLater(directory.staffLeaveAccess(school), denied);
      active = true;
      final access = await directory.staffLeaveAccess(school);
      expect(access.schoolToday, DateTime.utc(2028, 2, 29));
      active = false;
      await expectLater(
        directory.ownStaffLeaveRequests(school, access),
        denied,
      );
      expect(adapter.requests.map((r) => r.path), [_cap, _cap, _cap]);
    },
  );

  test(
    'pages UUID-sorted own records and binds a cursor to list and membership',
    () async {
      final adapter = _ReferenceAdapter(
        (r) => switch (r.path) {
          _categories => (200, List.generate(50, (i) => _category(i + 1))),
          _requests => (
            200,
            r.queryParameters.containsKey('after')
                ? [_request(51)]
                : List.generate(50, (i) => _request(i + 1)),
          ),
          _ => _standard(r),
        },
      );
      final access = await authorized(adapter);
      final categories = await directory.staffLeaveCategories(school, access);
      final page = await directory.ownStaffLeaveRequests(school, access);
      final count = adapter.requests.length;
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.ownStaffLeaveRequests(school, access, after: categories.next),
        denied,
      );
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': ['leave.request'],
      });
      await expectLater(
        directory.ownStaffLeave(other, access, page.rows.first),
        denied,
      );
      expect(adapter.requests.length, count);
      final second = await directory.ownStaffLeaveRequests(
        school,
        access,
        after: page.next,
      );
      expect(second.rows.single.categoryLabel, _label);
      expect(second.next, isNull);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': _requestId(50),
      });
      expect(
        (await directory.ownStaffLeave(
          school,
          access,
          page.rows.first,
        )).canWithdraw,
        isTrue,
      );
      expect(adapter.requests.last.path, _cap);
      expect(adapter.requests[adapter.requests.length - 2].path, _detail);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && !r.followRedirects),
        isTrue,
      );
      expect(adapter.requests.last.headers['Cache-Control'], 'no-store');
    },
  );

  test(
    'only canonical prospective school days within inclusive 1–30 bound',
    () async {
      final access = await authorized(_ReferenceAdapter(_standard));
      final category = (await directory.staffLeaveCategories(
        school,
        access,
      )).rows.single;
      ReviewedStaffLeave? review(String first, String last) =>
          ReviewedStaffLeave.review(access, category, first, last);
      expect(review(_firstDay, _firstDay), isNotNull);
      expect(review(_firstDay, _lastDay)?.endsOn, DateTime.utc(2028, 3, 29));
      expect(review(_firstDay, '2028-03-30'), isNull);
      expect(review('2028-02-28', _lastDay), isNull);
      expect(review('2028-02-30', _lastDay), isNull);
      expect(review(_lastDay, _firstDay), isNull);
      expect(review(' $_firstDay', _lastDay), isNull);
      expect(review(_firstDay, '2028-03-29T00:00Z'), isNull);
    },
  );

  test(
    'a school date rollover or changed category rejects a stale review without POST',
    () async {
      var shiftDay = false;
      var renamed = false;
      final adapter = _ReferenceAdapter(
        (r) => switch (r.path) {
          _cap => (
            200,
            _capability(today: shiftDay ? '2028-03-01' : _firstDay),
          ),
          _categories when renamed => (
            200,
            [
              {..._category(1), 'label': 'Changed label'},
            ],
          ),
          _ => _standard(r),
        },
      );
      final access = await authorized(adapter);
      final category = (await directory.staffLeaveCategories(
        school,
        access,
      )).rows.single;
      final review = ReviewedStaffLeave.review(
        access,
        category,
        _firstDay,
        _lastDay,
      )!;
      Future<OwnStaffLeave> send() => directory.submitReviewedStaffLeave(
        school,
        access,
        review,
        cancel: CancelToken(),
      );
      shiftDay = true;
      await expectLater(send(), _issue(StaffLeaveWriteIssue.stale));
      final beforeReplay=adapter.requests.length;
      await expectLater(send(),_issue(StaffLeaveWriteIssue.notSent));
      expect(adapter.requests.length,beforeReplay);
      shiftDay = false;
      renamed = true;
      final fresh=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
      await expectLater(directory.submitReviewedStaffLeave(school,access,fresh,cancel:CancelToken()),_issue(StaffLeaveWriteIssue.stale));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final (method, status) in const [
    ('POST', 200),
    ('POST', 201),
    ('PUT', 200),
  ]) {
    for (final range in const ['bytes 0-999/1000', '']) {
      test(
        'a ranged $method $status staff leave receipt is unconfirmed ($range)',
        () async {
          final target = method == 'POST' ? _requests : _withdraw;
          final adapter = _ReferenceAdapter((request) {
            final (code, body) = _standard(request);
            return request.method == method && request.path == target
                ? (status, body)
                : (code, body);
          });
          dio.interceptors.add(
            InterceptorsWrapper(
              onResponse: (response, handler) {
                if (response.requestOptions.method == method &&
                    response.requestOptions.path == target) {
                  response.headers.set('Content-Range', range);
                }
                handler.next(response);
              },
            ),
          );
          final access = await authorized(adapter);
          final Future<OwnStaffLeave> write;
          if (method == 'POST') {
            final category = (await directory.staffLeaveCategories(
              school,
              access,
            )).rows.single;
            final review = ReviewedStaffLeave.review(
              access,
              category,
              _firstDay,
              _lastDay,
            )!;
            write = directory.submitReviewedStaffLeave(
              school,
              access,
              review,
              cancel: CancelToken(),
            );
          } else {
            final row = (await directory.ownStaffLeaveRequests(
              school,
              access,
            )).rows.single;
            write = directory.withdrawReviewedStaffLeave(
              school,
              access,
              row,
              cancel: CancelToken(),
            );
          }
          await expectLater(write, _issue(StaffLeaveWriteIssue.unconfirmed));
          final writes = adapter.requests
              .where((request) => request.method != 'GET')
              .toList();
          expect(writes, hasLength(1));
          expect(writes.single.method, method);
          expect(writes.single.path, target);
        },
      );
    }
  }

  test(
    'exact pending withdrawal rejects fresh revision mismatch and validates success',
    () async {
      var approved = false;
      final adapter = _ReferenceAdapter(
        (r) => r.path == _detail && approved
            ? (200, _request(1, state: 'APPROVED', revision: 1))
            : _standard(r),
      );
      final access = await authorized(adapter);
      final row = (await directory.ownStaffLeaveRequests(
        school,
        access,
      )).rows.single;
      Future<OwnStaffLeave> withdraw() => directory.withdrawReviewedStaffLeave(
        school,
        access,
        row,
        cancel: CancelToken(),
      );
      approved = true;
      await expectLater(withdraw(), _issue(StaffLeaveWriteIssue.stale));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      approved = false;
      final saved = await withdraw();
      expect(saved.state, OwnStaffLeaveState.withdrawn);
      expect(saved.canWithdraw, isFalse);
      expect(adapter.requests.last.path, _withdraw);
      expect(adapter.requests.last.method, 'PUT');
      expect(adapter.requests.last.data, {'expectedRevision': 0});
    },
  );

  test(
    'foreign detail or malformed range fails without exposing a substitute record',
    () async {
      var mismatched = false;
      final adapter = _ReferenceAdapter(
        (r) => switch (r.path) {
          _requests when mismatched => (
            200,
            [
              {..._request(1), 'endsOn': '2028-03-30'},
            ],
          ),
          _ when r.path == _detail => (200, _request(2)),
          _ => _standard(r),
        },
      );
      final access = await authorized(adapter);
      final row = (await directory.ownStaffLeaveRequests(
        school,
        access,
      )).rows.single;
      await expectLater(
        directory.ownStaffLeave(school, access, row),
        failure(DirectoryFailureKind.forbidden),
      );
      mismatched = true;
      await expectLater(
        directory.ownStaffLeaveRequests(school, access),
        failure(DirectoryFailureKind.invalidResponse),
      );
    },
  );

  test('parses exactly one full canonical leave reference', () {
    final reference = _requestId(1);
    expect(
      StaffLeaveReference.tryParse(' ${reference.toUpperCase()} '),
      isNotNull,
    );
    for (final malformed in [
      '',
      reference.substring(0, 35),
      '$reference/$reference',
      '$reference?x=1',
      '$reference\n$reference',
    ]) {
      expect(StaffLeaveReference.tryParse(malformed), isNull);
    }
  });

  test('known leave rechecks scope around exactly one private GET', () async {
    var detailReads = 0;
    var allowed = true;
    var answer = _request(1, state: 'APPROVED', revision: 1);
    var status = 200;
    final adapter = _ReferenceAdapter((r) {
      if (r.path == _cap) return (200, _capability(allowed: allowed));
      if (r.path == _detail) {
        detailReads++;
        return (status, answer);
      }
      return _standard(r);
    });
    final access = await authorized(adapter);
    final reference = StaffLeaveReference.tryParse(_requestId(1))!;
    final denied = failure(DirectoryFailureKind.forbidden);
    final invalid = failure(DirectoryFailureKind.invalidResponse);
    Future<OwnStaffLeave> lookup() =>
        directory.knownOwnStaffLeave(school, access, reference);
    for (final wrong in [
      SchoolMembership.fromJson(otherMember),
      SchoolMembership.fromJson({..._member, 'permissions': <String>[]}),
    ]) {
      adapter.requests.clear();
      await expectLater(
        directory.knownOwnStaffLeave(wrong, access, reference),
        denied,
      );
      expect(adapter.requests, isEmpty);
    }

    adapter.requests.clear();
    expect((await lookup()).state, OwnStaffLeaveState.approved);
    expect(adapter.requests.map((r) => r.path), [_cap, _detail, _cap]);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    final point = adapter.requests[1];
    expect(point.headers['Cache-Control'], 'no-store');
    expect(point.followRedirects, isFalse);

    for (final deniedStatus in [403, 404]) {
      status = deniedStatus;
      adapter.requests.clear();
      await expectLater(lookup(), denied);
      expect(adapter.requests.map((r) => r.path), [_cap, _detail]);
    }
    status = 401;
    adapter.requests.clear();
    await expectLater(lookup(), failure(DirectoryFailureKind.signInRequired));
    expect(adapter.requests.map((r) => r.path), [_cap, _detail]);

    status = 200;
    answer = _request(2);
    await expectLater(lookup(), denied);
    answer = _request(1);
    adapter.private = false;
    await expectLater(lookup(), invalid);
    adapter.private = true;
    adapter.ranged = true;
    await expectLater(lookup(), invalid);
    adapter.ranged = false;
    adapter.detailMedia = 'text/plain';
    await expectLater(lookup(), invalid);
    adapter.detailMedia = 'application/json';
    status = 206;
    await expectLater(lookup(), invalid);
    status = 200;

    final lastReads = detailReads;
    allowed = false;
    adapter.requests.clear();
    await expectLater(lookup(), denied);
    expect(adapter.requests.map((r) => r.path), [_cap]);
    expect(detailReads, lastReads);
  });

  testWidgets(
    'known reference shows only its private status, then removes it on a denied manual recheck',
    (tester) async {
      var mode = 'current';
      final adapter = _ReferenceAdapter((r) {
        if (r.path == _detail) {
          return switch (mode) {
            'current' => (200, _request(1, state: 'APPROVED', revision: 1)),
            'denied' => (403, null),
            _ => (404, null),
          };
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'Check a leave request reference');
      adapter.requests.clear();

      await tester.enterText(find.byType(TextField), 'not-a-reference');
      await tapList(tester, 'Check this reference');
      expect(
        find.text('Enter one full leave request reference.'),
        findsOneWidget,
      );
      expect(adapter.requests, isEmpty);
      await tester.enterText(find.byType(TextField), _requestId(1));
      await tapList(tester, 'Check this reference');
      expect(find.text('$_label · Approved'), findsOneWidget);
      expect(find.text('Review leave withdrawal'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [_cap, _detail, _cap]);
      final notVerified = find.text(
        'This reference could not be verified for your school account. '
        'No leave request was changed.',
      );
      for (final failure in ['denied', 'absent']) {
        mode = failure;
        adapter.requests.clear();
        await tapList(tester, 'Check this reference');
        expect(notVerified, findsOneWidget);
        expect(find.text('$_label · Approved'), findsNothing);
        expect(adapter.requests.map((r) => r.path), [_cap, _detail]);
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
        await tester.pumpAndSettle();
        expect(adapter.requests.length, 2);
      }
    },
  );

  testWidgets(
    'known leave is not displayed when its grant disappears in flight',
    (tester) async {
      final held = Completer<(int, Object?)>();
      var allowed = true;
      final adapter = _ReferenceAdapter((request) {
        if (request.path == _cap) return (200, _capability(allowed: allowed));
        if (request.path == _detail) return held.future;
        return _standard(request);
      });
      await open(tester, adapter);
      await tapList(tester, 'Check a leave request reference');
      adapter.requests.clear();
      await tester.enterText(find.byType(TextField), _requestId(1));
      await tapList(tester, 'Check this reference', settle: false);
      await tester.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), [_cap, _detail]);
      expect(find.text('Checking…'), findsOneWidget);
      allowed = false;
      held.complete((200, _request(1)));
      await tester.pumpAndSettle();
      expect(adapter.requests.map((r) => r.path), [_cap, _detail, _cap]);
      expect(
        find.textContaining('No leave request was changed.'),
        findsOneWidget,
      );
      expect(find.textContaining(_label), findsNothing);
    },
  );

  testWidgets(
    'backgrounding cancels a known lookup and clears its local reference',
    (tester) async {
      final held = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = _ReferenceAdapter((request) {
        if (request.path == _detail) {
          if (!started.isCompleted) started.complete();
          return held.future;
        }
        return _standard(request);
      });
      await open(tester, adapter);
      await tapList(tester, 'Check a leave request reference');
      final input = find.byType(TextField);
      final field = tester.widget<TextField>(input);
      expect(field.autofillHints, isNull);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      await tester.enterText(input, _requestId(1));
      await tapList(tester, 'Check this reference', settle: false);
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(started.isCompleted, isTrue);
      expect(tester.widget<TextField>(input).enabled, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(input, findsNothing);
      held.complete((200, _request(1, state: 'APPROVED', revision: 1)));
      await tester.pump();
      expect(find.textContaining(_label), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(_requestId(1)), findsNothing);
      expect(find.textContaining(_label), findsNothing);
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(1));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final removeSelected in [false, true]) {
    testWidgets(
      removeSelected
          ? 'same-label sibling cannot replace a selected leave category'
          : 'same-label leave categories show distinct codes through exact review',
      (tester) async {
        const shared = 'Synthetic shared leave label';
        var selectedRemoved = false;
        var submitted = false;
        final selectedRequest = {
          ..._request(1),
          'categoryId': _categoryId(2),
          'categoryLabel': shared,
        };
        final adapter = _ReferenceAdapter((request) {
          if (request.path == _categories) {
            return (
              200,
              [
                {..._category(1), 'label': shared},
                if (!selectedRemoved) {..._category(2), 'label': shared},
              ],
            );
          }
          if (request.path == _requests && request.method == 'POST') {
            submitted = true;
            return (201, selectedRequest);
          }
          if (request.path == _detail && submitted) {
            return (200, selectedRequest);
          }
          return _standard(request);
        });
        await open(tester, adapter);
        await tapList(tester, 'Request staff leave');
        expect(find.text(shared), findsNWidgets(2));
        expect(find.text('Category code: CATEGORY_1'), findsOneWidget);
        await tapList(tester, 'Category code: CATEGORY_2');
        expect(find.text('$shared (CATEGORY_2) · Oak Grove'), findsOneWidget);
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), _firstDay);
        await tester.enterText(fields.at(1), _lastDay);
        await tester.pump();
        await tapList(tester, 'Review staff leave');
        expect(find.text('Oak Grove · $shared (CATEGORY_2)'), findsOneWidget);
        expect(find.textContaining('CATEGORY_1'), findsNothing);
        expect(find.text(_categoryId(2)), findsNothing);
        expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);

        selectedRemoved = removeSelected;
        await tapList(tester, 'Confirm leave request');
        final posts = adapter.requests.where((r) => r.method == 'POST');
        if (removeSelected) {
          expect(posts, isEmpty);
          expect(
            find.text('The leave change was not accepted'),
            findsOneWidget,
          );
          expect(
            find.text('The school confirmed your leave request.'),
            findsNothing,
          );
        } else {
          expect(posts, hasLength(1));
          expect((posts.single.data as Map)['categoryId'], _categoryId(2));
          expect(
            find.text('The school confirmed your leave request.'),
            findsOneWidget,
          );
        }
      },
    );
  }

  testWidgets(
    'review is mandatory; uncertain submit observes the exact retained wire without resend',
    (tester) async {
      final adapter = _ReferenceAdapter((r) {
        if(r.path==_requests&&r.method=='POST')return (503,null);
        if(r.path=='$_requests/recorded-observation'){
          return (200,{..._request(1,state:'APPROVED',revision:1),'categoryLabel':'Historical saved category label'});
        }
        return _standard(r);
      });
      await open(tester,adapter);await compose(tester);
      expect(adapter.requests.where((r)=>r.method=='POST'),isEmpty);
      expect(find.textContaining('30 days (school calendar)'),findsOneWidget);
      await tapList(tester,'Confirm leave request');
      expect(find.text('The leave change could not be confirmed'),findsOneWidget);
      final before=adapter.requests.length;
      await tester.tap(find.text('Check exact recorded leave without sending'));
      await tester.pumpAndSettle();
      expect(adapter.requests.length,before);
      expect(find.text('Retry same leave request'),findsNothing);
      await tapList(tester,'Observe exact recorded leave');
      final posts=adapter.requests.where((r)=>r.method=='POST').toList();
      expect(posts.map((r)=>r.path),[_requests,'$_requests/recorded-observation']);
      expect(posts.last.data,posts.first.data);
      expect(posts.last.queryParameters,isEmpty);
      final data=posts.last.data as Map;
      expect(data.keys.toSet(),{'categoryId','startsOn','endsOn','operationId'});
      expect(data['categoryId'],_categoryId(1));expect(data['startsOn'],_firstDay);expect(data['endsOn'],_lastDay);
      expect(data['operationId'],matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'));
      expect(find.text('Approved'),findsOneWidget);
      expect(find.text('Historical saved category label'),findsOneWidget);
      expect(find.textContaining('This does not establish which attempt saved it'),findsOneWidget);
      expect(find.text('The school confirmed your leave request.'),findsNothing);
      expect(adapter.requests.skip(before).where((r)=>r.path==_requests),isEmpty);
      expect(find.textContaining(_requestId(1)),findsNothing);
    },
  );
  test('sealed owner cannot observe during initial dispatch; same claimed plan has zero requests',()async{
    final gate=Completer<(int,Object?)>(),started=Completer<void>();
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST'){started.complete();return gate.future;}
      if(r.path=='$_requests/recorded-observation')return (200,_request(1));
      return _standard(r);
    });
    final access=await authorized(adapter);
    final category=(await directory.staffLeaveCategories(school,access)).rows.single;
    final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
    StaffLeaveRecordedObservation? owner;
    final result=directory.submitReviewedStaffLeave(school,access,review,cancel:CancelToken(),
      onDispatched:(value)=>owner=value);
    final failed=expectLater(result,_issue(StaffLeaveWriteIssue.unconfirmed));
    await started.future.timeout(const Duration(seconds:2));
    final before=adapter.requests.length;
    expect(owner!.mayCheck,isFalse);
    expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
    await expectLater(directory.submitReviewedStaffLeave(school,access,review,cancel:CancelToken()),_issue(StaffLeaveWriteIssue.notSent));
    expect(adapter.requests.length,before);
    gate.complete((503,null));await failed;
    expect(owner!.mayCheck,isTrue);
    final fresh=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
    final beforeFresh=adapter.requests.length;
    await expectLater(directory.submitReviewedStaffLeave(school,access,fresh,cancel:CancelToken()),_issue(StaffLeaveWriteIssue.notSent));
    expect(adapter.requests.length,beforeFresh);
    expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNotNull);
    expect(adapter.requests.where((r)=>r.path==_requests&&r.method=='POST'),hasLength(1));
  });
  for(final status in [201,403,409]){
    test('known creation receipt or definitive denial retires sealed observation $status',()async{
      final adapter=_ReferenceAdapter((r)=>r.path==_requests&&r.method=='POST'?
        (status,status==201?_request(1):null):_standard(r));
      final access=await authorized(adapter);
      final category=(await directory.staffLeaveCategories(school,access)).rows.single;
      final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
      StaffLeaveRecordedObservation? owner;
      final result=directory.submitReviewedStaffLeave(school,access,review,cancel:CancelToken(),onDispatched:(value)=>owner=value);
      if(status==201){expect(await result,isNotNull);}else{
        await expectLater(result,_issue(status==403?StaffLeaveWriteIssue.denied:StaffLeaveWriteIssue.stale));
      }
      expect(owner!.current,isFalse);expect(owner!.mayCheck,isFalse);
      final before=adapter.requests.length;
      expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
      expect(adapter.requests.length,before);
    });
  }
  test('cancel after actual dispatch opens unknown observation without waiting for the old receipt',()async{
    final gate=Completer<(int,Object?)>(),started=Completer<void>();
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST'){started.complete();return gate.future;}
      if(r.path=='$_requests/recorded-observation')return (200,_request(1));
      return _standard(r);
    });
    final access=await authorized(adapter);
    final category=(await directory.staffLeaveCategories(school,access)).rows.single;
    final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
    final cancel=CancelToken();
    StaffLeaveRecordedObservation? owner;
    final result=directory.submitReviewedStaffLeave(school,access,review,cancel:cancel,onDispatched:(value)=>owner=value);
    final checked=expectLater(result.timeout(const Duration(seconds:2)),_issue(StaffLeaveWriteIssue.unconfirmed));
    await started.future.timeout(const Duration(seconds:2));
    cancel.cancel();await checked;
    expect(owner!.mayCheck,isTrue);
    expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNotNull);
    gate.complete((201,_request(1)));
    expect(adapter.requests.where((r)=>r.path==_requests&&r.method=='POST'),hasLength(1));
  });
  for(final cancelInCallback in [false,true]){
    test('reentrant owner retirement or caller cancellation before transport sends nothing $cancelInCallback',()async{
      final adapter=_ReferenceAdapter(_standard);
      final access=await authorized(adapter);
      final category=(await directory.staffLeaveCategories(school,access)).rows.single;
      final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
      final cancel=CancelToken();
      StaffLeaveRecordedObservation? owner;
      await expectLater(directory.submitReviewedStaffLeave(school,access,review,cancel:cancel,onDispatched:(value){
        owner=value;
        if(cancelInCallback){cancel.cancel();}else{value.forget();}
      }),_issue(StaffLeaveWriteIssue.notSent));
      expect(owner!.current,isFalse);expect(owner!.mayCheck,isFalse);
      expect(adapter.requests.where((r)=>r.method=='POST'),isEmpty);
    });
  }
  for(final loss in ['member','capability','point401','point403','late member']){
    test('definite observation authority loss retires old proof even after restoration $loss',()async{
      var lost=false,pointSeen=false;
      final adapter=_ReferenceAdapter((r){
        if(r.path==_requests&&r.method=='POST')return (503,null);
        if(r.path=='$_requests/recorded-observation'){
          pointSeen=true;
          if(lost&&loss=='point401')return (401,null);
          if(lost&&loss=='point403')return (403,null);
          return (200,_request(1));
        }
        if(lost&&r.path==membershipPath&&(loss=='member'||loss=='late member'&&pointSeen)){
          return (200,[{..._member,'permissions':<String>[]}]);
        }
        if(lost&&r.path==_cap&&loss=='capability')return (200,_capability(allowed:false));
        return _standard(r);
      });
      final access=await authorized(adapter);
      final category=(await directory.staffLeaveCategories(school,access)).rows.single;
      final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
      StaffLeaveRecordedObservation? owner;
      await expectLater(directory.submitReviewedStaffLeave(school,access,review,cancel:CancelToken(),
        onDispatched:(value)=>owner=value),_issue(StaffLeaveWriteIssue.unconfirmed));
      lost=true;
      expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
      expect(owner!.current,isFalse);expect(owner!.mayCheck,isFalse);expect(owner!.observed,isNull);
      lost=false;final after=adapter.requests.length;
      expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
      expect(adapter.requests.length,after);
    });
  }
  test('exact recorded category or date contradiction latches, while a saved label may differ',()async{
    var wrong=true;
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST')return (503,null);
      if(r.path=='$_requests/recorded-observation'){
        return (200,{..._request(1),'categoryId':wrong?_categoryId(2):_categoryId(1),'categoryLabel':'Historical label'});
      }
      return _standard(r);
    });
    final access=await authorized(adapter);
    final category=(await directory.staffLeaveCategories(school,access)).rows.single;
    final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
    StaffLeaveRecordedObservation? owner;
    await expectLater(directory.submitReviewedStaffLeave(school,access,review,cancel:CancelToken(),
      onDispatched:(value)=>owner=value),_issue(StaffLeaveWriteIssue.unconfirmed));
    expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
    expect(owner!.mayCheck,isFalse);wrong=false;final after=adapter.requests.length;
    expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
    expect(adapter.requests.length,after);
  });
  test('observed expiry permanently retires exact owner even if device clock rolls back',()async{
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST')return (503,null);
      if(r.path=='$_requests/recorded-observation')return (200,_request(1));
      return _standard(r);
    });
    final access=await authorized(adapter);
    final category=(await directory.staffLeaveCategories(school,access)).rows.single;
    final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
    StaffLeaveRecordedObservation? owner;
    var retired=0;
    await expectLater(directory.submitReviewedStaffLeave(school,access,review,cancel:CancelToken(),
      onDispatched:(value)=>owner=value,onObservationRetired:()=>retired++),_issue(StaffLeaveWriteIssue.unconfirmed));
    expect(owner!.mayCheck,isTrue);
    final before=adapter.requests.length;
    clock=now.add(const Duration(minutes:6));
    expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
    expect(retired,1);expect(owner!.current,isFalse);expect(owner!.observed,isNull);
    clock=now;
    expect(owner!.mayCheck,isFalse);
    expect(await directory.observeRecordedStaffLeave(school,owner!,cancel:CancelToken()),isNull);
    expect(adapter.requests.length,before);expect(retired,1);
  });
  test('held exact observation is scrubbed on raw suspension without a second creation',()async{
    final gate=Completer<(int,Object?)>(),started=Completer<void>();
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST')return (503,null);
      if(r.path=='$_requests/recorded-observation'){started.complete();return gate.future;}
      return _standard(r);
    });
    final access=await authorized(adapter);
    final category=(await directory.staffLeaveCategories(school,access,cancel:CancelToken())).rows.single;
    final review=ReviewedStaffLeave.review(access,category,_firstDay,_lastDay)!;
    StaffLeaveRecordedObservation? owner;
    await expectLater(directory.submitReviewedStaffLeave(school,access,review,cancel:CancelToken(),
      onDispatched:(value)=>owner=value),_issue(StaffLeaveWriteIssue.unconfirmed));
    final observation=owner!;
    final result=directory.observeRecordedStaffLeave(school,observation,cancel:CancelToken());
    await started.future.timeout(const Duration(seconds:2));
    session.suspendProtectedReads();
    expect(await result.timeout(const Duration(seconds:2)),isNull);
    expect(observation.observed,isNull);expect(observation.mayCheck,isFalse);
    gate.complete((200,_request(1)));
    expect(await directory.observeRecordedStaffLeave(school,observation,cancel:CancelToken()),isNull);
    expect(adapter.requests.where((r)=>r.path==_requests&&r.method=='POST'),hasLength(1));
    expect(adapter.requests.where((r)=>r.path=='$_requests/recorded-observation'),hasLength(1));
  });
  testWidgets('neutral missing observation never infers absence or sends another creation',(tester)async{
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST')return (503,null);
      if(r.path=='$_requests/recorded-observation')return (404,null);
      return _standard(r);
    });
    await open(tester,adapter);await compose(tester);await tapList(tester,'Confirm leave request');
    await tester.tap(find.text('Check exact recorded leave without sending'));await tester.pumpAndSettle();
    await tapList(tester,'Observe exact recorded leave');
    expect(find.textContaining('does not establish that nothing was saved'),findsOneWidget);
    expect(find.text('Retry same leave request'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==_requests&&r.method=='POST'),hasLength(1));
    await tapList(tester,'Observe exact recorded leave');
    expect(adapter.requests.where((r)=>r.path==_requests&&r.method=='POST'),hasLength(1));
    expect(adapter.requests.where((r)=>r.path=='$_requests/recorded-observation'),hasLength(2));
  });
  testWidgets('malformed nonempty 404 is generic uncertainty, never absence or resend',(tester)async{
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST')return (503,null);
      if(r.path=='$_requests/recorded-observation')return (404,{'unexpected':'private data'});
      return _standard(r);
    });
    await open(tester,adapter);await compose(tester);await tapList(tester,'Confirm leave request');
    await tester.tap(find.text('Check exact recorded leave without sending'));await tester.pumpAndSettle();
    await tapList(tester,'Observe exact recorded leave');
    expect(find.textContaining('does not establish that nothing was saved'),findsOneWidget);
    expect(find.textContaining('private data'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==_requests&&r.method=='POST'),hasLength(1));
  });
  testWidgets('recorded observation late grant loss hides exact saved state',(tester)async{
    var lost=false;
    final adapter=_ReferenceAdapter((r){
      if(r.path==_requests&&r.method=='POST')return (503,null);
      if(r.path=='$_requests/recorded-observation'){lost=true;return (200,_request(1));}
      if(r.path==membershipPath&&lost)return (200,[{..._member,'permissions':<String>[]}]);
      return _standard(r);
    });
    await open(tester,adapter);await compose(tester);await tapList(tester,'Confirm leave request');
    await tester.tap(find.text('Check exact recorded leave without sending'));await tester.pumpAndSettle();
    await tapList(tester,'Observe exact recorded leave');
    expect(find.textContaining('A matching recorded leave was observed'),findsNothing);
    expect(find.text('Pending'),findsNothing);
    expect(adapter.requests.where((r)=>r.path==_requests&&r.method=='POST'),hasLength(1));
  });

  for (final atCapability in [true, false]) {
    for (final ranged in [false, true]) {
      testWidgets(
        'selected leave hides the prior and new outcome after a partial '
        '${atCapability ? 'capability' : 'detail'} '
        '${ranged ? 'ranged 200' : '206'}, then retries only that request',
        (tester) async {
          final target = atCapability ? _cap : _detail;
          var partial = false;
          var approved = false;
          final adapter = _ReferenceAdapter((request) {
            final path = request.path;
            final status = partial && !ranged && path == target ? 206 : 200;
            if (path == _cap) return (status, _capability());
            if (path == _detail) {
              return (
                status,
                approved
                    ? _request(1, state: 'APPROVED', revision: 1)
                    : _request(1),
              );
            }
            return _standard(request);
          });
          dio.interceptors.add(
            InterceptorsWrapper(
              onResponse: (response, handler) {
                if (partial && ranged && response.requestOptions.path == target) {
                  response.headers.set('Content-Range', 'bytes 0-4/200');
                }
                handler.next(response);
              },
            ),
          );
          await open(tester, adapter);
          await tapList(tester, 'My leave requests');
          await tapList(tester, _label);
          expect(find.text('$_label · Pending'), findsOneWidget);

          approved = true;
          partial = true;
          final first = adapter.requests.length;
          await tapList(tester, 'Refresh leave request');
          expect(find.text('Leave request could not be loaded'), findsOneWidget);
          expect(find.text('$_label · Pending'), findsNothing);
          expect(find.text('$_label · Approved'), findsNothing);
          expect(find.text('Review leave withdrawal'), findsNothing);
          expect(
            adapter.requests
                .skip(first)
                .map((request) => request.path)
                .toList(),
            atCapability ? [_cap] : [_cap, _detail],
          );
          await tester.pump();
          expect(adapter.requests.length, first + (atCapability ? 1 : 2));

          partial = false;
          final retry = adapter.requests.length;
          await tester.tap(find.text('Try again'));
          await tester.pumpAndSettle();
          expect(find.text('$_label · Approved'), findsOneWidget);
          expect(find.text('Review leave withdrawal'), findsNothing);
          expect(
            adapter.requests
                .skip(retry)
                .map((request) => request.path)
                .toList(),
            [_cap, _detail, _cap],
          );
          expect(
            adapter.requests.every((request) => request.method == 'GET'),
            isTrue,
          );
        },
      );
    }
  }

  testWidgets(
    'exact own leave denial after fresh capability hides the previous outcome',
    (tester) async {
      var revoked = false;
      final adapter = _ReferenceAdapter((request) {
        if (request.path == _detail) {
          return revoked
              ? (403, null)
              : (200, _request(1, state: 'WITHDRAWN', revision: 1));
        }
        return _standard(request);
      });
      await open(tester, adapter);
      await tapList(tester, 'My leave requests');
      await tapList(tester, _label);
      expect(find.text('$_label · Withdrawn'), findsOneWidget);
      revoked = true;
      final cut = adapter.requests.length;

      await tapList(tester, 'Refresh leave request');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('$_label · Withdrawn'), findsNothing);
      expect(find.text('Review leave withdrawal'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      expect(
        adapter.requests.skip(cut).map((request) => request.path).toList(),
        [_cap, _detail],
      );
      expect(
        adapter.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
    },
  );

  testWidgets(
    'an uncertain withdrawal can check a settled outcome without sending again',
    (tester) async {
      var writes = 0;
      final adapter = _ReferenceAdapter((request) {
        if (request.path == _withdraw && request.method == 'PUT') {
          writes++;
          return (503, null);
        }
        if (request.path == _detail && writes != 0) {
          return (200, _request(1, state: 'WITHDRAWN', revision: 1));
        }
        return _standard(request);
      });
      await open(tester, adapter);
      await tapList(tester, 'My leave requests');
      await tapList(tester, _label);
      await tapList(tester, 'Review leave withdrawal');
      await tapList(tester, 'Confirm leave withdrawal');
      expect(
        find.text('The leave change could not be confirmed'),
        findsOneWidget,
      );
      expect(writes, 1);

      final cut = adapter.requests.length;
      await tester.tap(find.text('Check current leave request'));
      await tester.pumpAndSettle();
      expect(find.text('$_label · Withdrawn'), findsOneWidget);
      expect(find.text('The school confirmed the withdrawal.'), findsNothing);
      expect(find.text('Review leave withdrawal'), findsNothing);
      final followup = adapter.requests.skip(cut).toList();
      expect(followup.map((request) => request.path), [_cap, _detail, _cap]);
      expect(followup.every((request) => request.method == 'GET'), isTrue);
      expect(writes, 1);
    },
  );

  testWidgets(
    'private exact refresh hides an outcome if access is lost after its GET',
    (tester) async {
      var revokeAfterRead = false;
      var allow = true;
      final adapter = _ReferenceAdapter((request) {
        if (request.path == _cap && !allow) {
          return (200, {..._capability(), 'canRequest': false});
        }
        if (request.path == _detail && revokeAfterRead) {
          allow = false;
          return (200, _request(1, state: 'WITHDRAWN', revision: 1));
        }
        return _standard(request);
      });
      await open(tester, adapter);
      await tapList(tester, 'My leave requests');
      await tapList(tester, _label);
      expect(find.text('$_label · Pending'), findsOneWidget);
      revokeAfterRead = true;
      final cut = adapter.requests.length;

      await tapList(tester, 'Refresh leave request');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('$_label · Pending'), findsNothing);
      expect(find.text('$_label · Withdrawn'), findsNothing);
      expect(find.text('Review leave withdrawal'), findsNothing);
      expect(adapter.requests.skip(cut).map((r) => r.path), [
        _cap,
        _detail,
        _cap,
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'exact own refresh rejects missing no-store and revision contradictions',
    () async {
      var detail = _request(1, state: 'APPROVED', revision: 1);
      final adapter = _ReferenceAdapter((request) => switch (request.path) {
        _requests => (200, [_request(1, state: 'APPROVED', revision: 1)]),
        _ when request.path == _detail => (200, detail),
        _ => _standard(request),
      });
      final access = await authorized(adapter);
      final known = (await directory.ownStaffLeaveRequests(
        school,
        access,
      )).rows.single;
      Future<OwnStaffLeave> recheck() =>
          directory.ownStaffLeave(school, access, known);
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      adapter.private = false;
      await expectLater(recheck(), invalid);
      adapter.private = true;
      detail = _request(1);
      await expectLater(recheck(), invalid);
      detail = _request(1, state: 'WITHDRAWN', revision: 1);
      await expectLater(recheck(), invalid);
      detail = _request(1, state: 'APPROVED', revision: 1);
      expect((await recheck()).state, OwnStaffLeaveState.approved);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'withdrawal preflight does not send if exact lookup outlives its grant',
    () async {
      var canRequest = true;
      final adapter = _ReferenceAdapter((request) {
        if (request.path == _cap && !canRequest) {
          return (200, {..._capability(), 'canRequest': false});
        }
        if (request.path == _detail) {
          canRequest = false;
          return (200, _request(1));
        }
        return _standard(request);
      });
      final access = await authorized(adapter);
      final reviewed = (await directory.ownStaffLeaveRequests(
        school,
        access,
      )).rows.single;
      final cut = adapter.requests.length;
      await expectLater(
        directory.withdrawReviewedStaffLeave(
          school,
          access,
          reviewed,
          cancel: CancelToken(),
        ),
        _issue(StaffLeaveWriteIssue.denied),
      );
      final checked = adapter.requests.skip(cut);
      expect(checked.map((request) => request.path), [_cap, _detail, _cap]);
      expect(checked.every((request) => request.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'withdrawal requires reviewing one exact pending request, then shows the saved state',
    (tester) async {
      var withdrawn = false;
      final adapter = _ReferenceAdapter((r) {
        if (r.path == _withdraw && r.method == 'PUT') {
          withdrawn = true;
          return (200, _request(1, state: 'WITHDRAWN', revision: 1));
        }
        if (r.path == _detail && withdrawn) {
          return (200, _request(1, state: 'WITHDRAWN', revision: 1));
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tapList(tester, 'My leave requests');
      await tapList(tester, _label);
      await tapList(tester, 'Review leave withdrawal');
      expect(withdrawn, isFalse);
      expect(find.textContaining('30 days (school calendar)'), findsOneWidget);
      await tapList(tester, 'Confirm leave withdrawal');
      expect(withdrawn, isTrue);
      expect(find.textContaining('Withdrawn'), findsOneWidget);
      expect(find.text('The school confirmed the withdrawal.'), findsOneWidget);
      expect(find.text('Review leave withdrawal'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET').single.data, {
        'expectedRevision': 0,
      });
    },
  );

  testWidgets(
    'staff without self-request grant do not see an entry and do not query capability',
    (tester) async {
      final adapter = _ReferenceAdapter(
        (r) => r.path == membershipPath
            ? (
                200,
                [
                  {
                    ..._member,
                    'permissions': ['leave.review', 'leave.categories.manage'],
                  },
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter, enter: false);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2500));
      await tester.pumpAndSettle();
      expect(find.text('Staff leave'), findsNothing);
      expect(
        adapter.requests.every((r) => !r.path.contains('staff-leave')),
        isTrue,
      );
    },
  );

  testWidgets(
    'inactivation discards delayed private result and sealed review',
    (tester) async {
      final gate = Completer<(int, Object?)>();
      final started = Completer<void>();
      final adapter = _ReferenceAdapter((r) {
        if (r.method == 'POST') {
          started.complete();
          return gate.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await compose(tester);
      await tapList(tester, 'Confirm leave request', settle: false);
      await tester.pump();
      for (var i = 0; i < 30 && !started.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(started.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      gate.complete((201, _request(1)));
      await tester.pump();
      expect(
        find.textContaining('The school confirmed your leave request.'),
        findsNothing,
      );
      expect(find.text(_label), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text('Retry same leave request'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );
}
