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
    show
        AppLifecycleState,
        FilledButton,
        ListTile,
        OutlinedButton,
        Scrollable,
        Size,
        TextField;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _base = '/api/v1/schools/$schoolId/library';
const _list = '$_base/loans';
const _cap = '$_base/loan-capabilities';
const _readGrant = 'library.loans.read';
const _manageGrant = 'library.loans.manage';
const _menu = 'Staff library circulation';
const _exactName = 'Recorded library loan';
const _title = 'Synthetic circulation volume 1';
const _borrower = 'Synthetic borrower 1';

String _id(int n) =>
    '30000000-0000-4000-8000-${n.toRadixString(16).padLeft(12, "0")}';
final _exact = '$_list/${_id(1)}';
Map<String, Object?> _member([String grant = _readGrant]) => {
  ...activeMember,
  'permissions': [grant],
};
Map<String, Object?> _record(int n, {String? returned}) => {
  'id': _id(n),
  'bookId': _id(200 + n),
  'copyId': _id(300 + n),
  'studentId': _id(400 + n),
  'title': 'Synthetic circulation volume $n',
  'accessionCode': 'SYN-$n',
  'studentName': 'Synthetic borrower $n',
  'issuedOn': '2029-02-01',
  'dueOn': '2029-02-10',
  'returnedOn': returned,
};
Map<String, Object?> _capability({bool read = true, bool issue = false}) => {
  'canRead': read,
  'canIssue': issue,
  'schoolToday': '2029-02-11',
};

(int, Object?) _standard(RequestOptions request) => switch (request.path) {
  membershipPath => (200, [_member()]),
  _cap => (200, _capability()),
  _list => (200, [_record(1)]),
  _ when request.path == _exact => (200, _record(1)),
  _ => (404, null),
};

class _RawCirculationAdapter extends DirectoryAdapter {
  _RawCirculationAdapter() : super(_standard);

  final bodies = <String, String>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final body = bodies[options.path];
    if (body == null) return super.fetch(options, data, cancel);
    requests.add(options);
    final bytes = utf8.encode(body);
    final split = bytes.length ~/ 2;
    return ResponseBody(
      Stream.fromIterable([
        Uint8List.fromList(bytes.sublist(0, split)),
        Uint8List.fromList(bytes.sublist(split)),
      ]),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

final _returnPath = '$_exact/return';
const _returnedDay = '2029-02-11';

class _PhysicalReturnAdapter extends DirectoryAdapter {
  _PhysicalReturnAdapter({
    this.grant = _manageGrant,
    this.canManage = true,
    this.exactReply,
    this.putReply,
  }) : super(_standard);

  final String grant;
  bool canManage;
  final FutureOr<ResponseBody> Function()? exactReply;
  final FutureOr<ResponseBody> Function()? putReply;
  bool returned = false;
  int puts = 0;

  static ResponseBody privateJson(
    int status,
    Object? body, {
    Map<String, List<String>> headers = const {},
  }) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      'content-type': ['application/json'],
      'cache-control': ['no-store'],
      ...headers,
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    expect(options.uri.origin, 'https://api.example.test');
    expect(options.followRedirects, isFalse);
    expect(options.headers['Authorization'], 'Bearer access-initial');
    if (options.path == _returnPath) {
      expect(options.method, 'PUT');
      expect(options.queryParameters, isEmpty);
      expect(options.data, isNull);
      expect(data, isNull);
      expect(options.headers['Cache-Control'], 'no-store');
      puts++;
      if (putReply != null) return putReply!();
      returned = true;
      return privateJson(200, _record(1, returned: _returnedDay));
    }
    expect(options.method, 'GET');
    expect(data, isNull);
    if (options.path == _exact) {
      if (exactReply != null) return exactReply!();
      return privateJson(
        200,
        _record(1, returned: returned ? _returnedDay : null),
      );
    }
    return switch (options.path) {
      membershipPath => privateJson(200, [_member(grant)]),
      _cap => privateJson(200, _capability(issue: canManage)),
      _list => privateJson(200, [
        _record(1, returned: returned ? _returnedDay : null),
      ]),
      _ => throw StateError('Unexpected request: ${options.path}'),
    };
  }
}

const _startPhysicalIssue = 'Start physical library issue';
const _issueCopyTitle = 'Synthetic issue copy';
const _issueBorrowerName = 'Synthetic issue recipient';
const _attestCopyBorrower =
    'I matched the physical accession and borrower reference.';
const _commitPhysicalIssue = 'Confirm physical library issue';
final _issuePost = '$_base/books/${_id(202)}/copies/${_id(302)}/loans';
final _issueExact = '$_list/${_id(2)}';

class _IssueUiAdapter extends DirectoryAdapter {
  _IssueUiAdapter({this.manage = true}) : super(_standard);
  bool manage;
  bool lateDeny = false;
  int receiptStatus = 201;
  int posts = 0;
  int exactChecks = 0;
  Completer<ResponseBody>? pendingExact;

  Map<String, Object?> issueRecord() => {
    ..._record(2),
    'title': _issueCopyTitle,
    'studentName': _issueBorrowerName,
    'issuedOn': _returnedDay,
    'dueOn': '2029-02-13',
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    expect(options.uri.origin, 'https://api.example.test');
    expect(options.followRedirects, isFalse);
    expect(options.headers['Authorization'], 'Bearer access-initial');
    if (options.path == _issuePost) {
      expect(options.method, 'POST');
      final payload = options.data as Map<String, Object?>;
      expect(payload['studentId'], _id(402));
      expect(payload['dueOn'], '2029-02-13');
      expect(payload['operationId'], isA<String>());
      expect(options.queryParameters, isEmpty);
      posts++;
      return _PhysicalReturnAdapter.privateJson(receiptStatus, issueRecord());
    }

    expect(options.method, 'GET');
    if (options.path == _issueExact) {
      exactChecks++;
      if (lateDeny) manage = false;
      if (pendingExact case final pending?) return pending.future;
      return _PhysicalReturnAdapter.privateJson(200, issueRecord());
    }

    return switch (options.path) {
      membershipPath => _PhysicalReturnAdapter.privateJson(200, [
        _member(manage ? _manageGrant : _readGrant),
      ]),
      _cap => _PhysicalReturnAdapter.privateJson(
        200,
        _capability(issue: manage),
      ),
      _list => _PhysicalReturnAdapter.privateJson(200, [_record(1)]),
      '$_base/lendable-copies' => _PhysicalReturnAdapter.privateJson(200, [
        {
          'bookId': _id(202),
          'copyId': _id(302),
          'title': _issueCopyTitle,
          'accessionCode': 'SYN-2',
        },
      ]),
      '$_base/borrowers' => _PhysicalReturnAdapter.privateJson(200, [
        {'studentId': _id(402), 'studentName': _issueBorrowerName},
      ]),
      _ => throw StateError('Unexpected synthetic issue request'),
    };
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member());
  final other = SchoolMembership.fromJson(otherMember);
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

  Future<void> signin(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<StaffCirculationPage> list({StaffCirculationCursor? after}) =>
      directory.staffCirculationLoans(
        school,
        after: after,
        cancel: CancelToken(),
      );

  Future<void> openSchool(WidgetTester tester, DirectoryAdapter adapter) async {
    await signin(adapter);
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
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  test(
    'exact published read capability and only GET/no-store with opaque ordered cursors',
    () async {
      final adapter = DirectoryAdapter((r) {
        if (r.path == _list) {
          return r.queryParameters['after'] == null
              ? (200, [for (var n = 1; n <= 20; n++) _record(n)])
              : (200, [_record(21)]);
        }
        return _standard(r);
      });
      await signin(adapter);
      final first = await list();
      expect(first.loans, hasLength(20));
      expect(first.schoolToday, DateTime.utc(2029, 2, 11));
      final next = await list(after: first.next);
      expect(next.loans.single.borrower, 'Synthetic borrower 21');
      expect(next.next, isNull);
      final exact = await directory.exactStaffCirculationLoan(
        school,
        first.loans.first,
        cancel: CancelToken(),
      );
      expect(exact.loan.title, _title);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _cap,
        _list,
        membershipPath,
        _cap,
        membershipPath,
        _cap,
        _list,
        membershipPath,
        _cap,
        membershipPath,
        _cap,
        _exact,
        membershipPath,
        _cap,
      ]);
      expect(adapter.requests[2].queryParameters, {'limit': 20});
      expect(adapter.requests[7].queryParameters, {
        'limit': 20,
        'after': _id(20),
      });
      for (final r in adapter.requests) {
        expect(r.method, 'GET');
        expect(r.data, isNull);
        expect(r.followRedirects, isFalse);
        expect(r.headers['Cache-Control'], 'no-store');
      }
    },
  );

  test(
    'member catalog alone is not authority; manage is accepted as read-only',
    () async {
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath) return (200, [_member(_manageGrant)]);
        if (r.path == _cap) return (200, _capability(issue: true));
        return _standard(r);
      });
      await signin(adapter);
      await expectLater(
        directory.staffCirculationLoans(
          SchoolMembership.fromJson(_member('library.read')),
          cancel: CancelToken(),
        ),
        forbidden,
      );
      expect(adapter.requests, isEmpty);
      final rows = await directory.staffCirculationLoans(
        SchoolMembership.fromJson(_member(_manageGrant)),
        cancel: CancelToken(),
      );
      expect(rows.loans.single.borrower, _borrower);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'current capability denial blocks list; revocation after body drops pending rows',
    () async {
      var capabilityDenied = true;
      var listRan = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath && listRan) return (200, []);
        if (r.path == _cap && capabilityDenied) {
          return (200, _capability(read: false));
        }
        if (r.path == _list) listRan = true;
        return _standard(r);
      });
      await signin(adapter);
      await expectLater(list(), forbidden);
      expect(listRan, isFalse);
      capabilityDenied = false;
      await expectLater(list(), forbidden);
      expect(listRan, isTrue);
    },
  );

  test(
    'foreign school, directory and resumed epoch cannot submit row or cursor',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _list
            ? (200, [for (var n = 1; n <= 20; n++) _record(n)])
            : _standard(r),
      );
      await signin(adapter);
      final page = await list();
      final row = page.loans.first;
      final before = adapter.requests.length;
      await expectLater(
        directory.exactStaffCirculationLoan(other, row, cancel: CancelToken()),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).exactStaffCirculationLoan(school, row, cancel: CancelToken()),
        forbidden,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.exactStaffCirculationLoan(school, row, cancel: CancelToken()),
        forbidden,
      );
      await expectLater(list(after: page.next), forbidden);
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'malformed projection, unordered list and mismatched exact relationship fail closed',
    () async {
      var rows = <Object?>[_record(1)];
      var detail = _record(1);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _list => (200, rows),
          _ when r.path == _exact => (200, detail),
          _ => _standard(r),
        },
      );
      await signin(adapter);
      final loan = (await list()).loans.single;
      for (final items in [
        [_record(2), _record(1)],
        [_record(1), _record(1)],
        [
          {..._record(1), 'issuedOn': '2029-02-29'},
        ],
        [
          {..._record(1), 'campusId': _id(8)},
        ],
      ]) {
        rows = items;
        await expectLater(list(), invalid);
      }
      for (final invalidExact in [
        _record(2),
        {..._record(1), 'studentId': _id(8)},
        {..._record(1), 'copyId': _id(8)},
        {..._record(1), 'dueOn': '2029-02-12'},
      ]) {
        detail = invalidExact;
        await expectLater(
          directory.exactStaffCirculationLoan(
            school,
            loan,
            cancel: CancelToken(),
          ),
          invalid,
        );
      }
    },
  );

  test(
    'raw streams accept exact ordered page and reject duplicate capability, list and detail keys',
    () async {
      final adapter = _RawCirculationAdapter();
      await signin(adapter);
      final validCap = jsonEncode(_capability());
      final validRow = jsonEncode(_record(1));
      adapter.bodies[_cap] = validCap.replaceFirst(
        '"canRead"',
        r'"can\u0052ead"',
      );
      adapter.bodies[_list] = jsonEncode([_record(1), _record(2)]);
      adapter.bodies[_exact] = validRow.replaceFirst(
        '"studentName"',
        r'"student\u004eame"',
      );
      final page = await list();
      expect(page.loans.map((x) => x.borrower), [
        _borrower,
        'Synthetic borrower 2',
      ]);
      Future<({StaffCirculationLoan loan, DateTime schoolToday})> exact() =>
          directory.exactStaffCirculationLoan(
            school,
            page.loans.first,
            cancel: CancelToken(),
          );
      expect((await exact()).loan.borrower, _borrower);

      for (final key in ['"canRead"', r'"can\u0052ead"']) {
        adapter.bodies[_cap] = '{$key:false,${validCap.substring(1)}';
        final before = adapter.requests.length;
        await expectLater(list(), invalid);
        expect(adapter.requests.skip(before).map((r) => r.path), [
          membershipPath,
          _cap,
        ]);
      }
      adapter.bodies[_cap] = validCap;
      for (final key in ['"studentName"', r'"student\u004eame"']) {
        final smuggled = '{$key:"Wrong borrower",${validRow.substring(1)}';
        adapter.bodies[_list] = '[$smuggled]';
        await expectLater(list(), invalid);
        adapter.bodies[_exact] = smuggled;
        await expectLater(exact(), invalid);
      }
    },
  );

  test(
    'staff stream limits cap, count and row length and cancels overflow',
    () async {
      final adapter = _RawCirculationAdapter();
      await signin(adapter);
      final page = await list();
      adapter.bodies[_cap] = jsonEncode(_capability()).padRight(513);
      final capToken = CancelToken();
      await expectLater(
        directory.staffCirculationLoans(school, cancel: capToken),
        invalid,
      );
      expect(capToken.isCancelled, isTrue);
      adapter.bodies.remove(_cap);

      adapter.bodies[_list] = jsonEncode([
        for (var i = 1; i <= 21; i++) _record(i),
      ]);
      await expectLater(list(), invalid);
      adapter.bodies[_list] = '[]'.padRight(96 * 1024 + 1);
      final listToken = CancelToken();
      await expectLater(
        directory.staffCirculationLoans(school, cancel: listToken),
        invalid,
      );
      expect(listToken.isCancelled, isTrue);

      adapter.bodies[_exact] = jsonEncode(_record(1)).padRight(4097);
      final exactToken = CancelToken();
      await expectLater(
        directory.exactStaffCirculationLoan(
          school,
          page.loans.first,
          cancel: exactToken,
        ),
        invalid,
      );
      expect(exactToken.isCancelled, isTrue);
    },
  );

  final manager = SchoolMembership.fromJson(_member(_manageGrant));

  Future<StaffCirculationLoan> managerLoan() async =>
      (await directory.staffCirculationLoans(
        manager,
        cancel: CancelToken(),
      )).loans.single;

  test(
    'physical return is bodyless, exactly once, with fresh read reproof',
    () async {
      final adapter = _PhysicalReturnAdapter();
      await signin(adapter);
      final selected = await managerLoan();
      final exact = await directory.exactStaffCirculationLoan(
        manager,
        selected,
        cancel: CancelToken(),
      );
      expect(exact.loan.canReviewReturn, isTrue);
      final handle = await directory.reviewPhysicalLibraryReturn(
        manager,
        exact.loan,
        cancel: CancelToken(),
      );
      expect(handle.loan.returnedOn, isNull);
      expect(adapter.puts, 0);
      final from = adapter.requests.length;
      final result = await directory.recordReviewedPhysicalLibraryReturn(
        manager,
        handle,
        cancel: CancelToken(),
      );
      expect(result.outcome, StaffLibraryReturnOutcome.confirmed);
      expect(result.loan?.returnedOn, DateTime.utc(2029, 2, 11));
      expect(adapter.requests.skip(from).map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', _cap),
        ('GET', _exact),
        ('GET', membershipPath),
        ('GET', _cap),
        ('PUT', _returnPath),
        ('GET', membershipPath),
        ('GET', _cap),
        ('GET', _exact),
        ('GET', membershipPath),
        ('GET', _cap),
      ]);
      final duplicate = await directory.recordReviewedPhysicalLibraryReturn(
        manager,
        handle,
        cancel: CancelToken(),
      );
      expect(duplicate.outcome, StaffLibraryReturnOutcome.denied);
      expect(adapter.puts, 1);
    },
  );

  test(
    'return recorded while review is open is observed without PUT',
    () async {
      final adapter = _PhysicalReturnAdapter();
      await signin(adapter);
      final selected = await managerLoan();
      final handle = await directory.reviewPhysicalLibraryReturn(
        manager,
        selected,
        cancel: CancelToken(),
      );
      adapter.returned = true;
      final result = await directory.recordReviewedPhysicalLibraryReturn(
        manager,
        handle,
        cancel: CancelToken(),
      );
      expect(result.outcome, StaffLibraryReturnOutcome.observed);
      expect(result.loan?.returnedOn, DateTime.utc(2029, 2, 11));
      expect(handle.mayHaveSent, isFalse);
      expect(adapter.puts, 0);
    },
  );

  for (final (kind, status, body, headers) in [
    (
      'wrong exact receipt',
      200,
      _record(2, returned: _returnedDay),
      <String, List<String>>{},
    ),
    (
      'partial receipt status',
      206,
      _record(1, returned: _returnedDay),
      <String, List<String>>{},
    ),
    (
      'ranged receipt',
      200,
      _record(1, returned: _returnedDay),
      {
        'Content-Range': ['bytes 0-2/20'],
      },
    ),
    (
      'public receipt',
      200,
      _record(1, returned: _returnedDay),
      {
        'cache-control': ['public'],
      },
    ),
    ('conflicting reply', 409, null, <String, List<String>>{}),
  ]) {
    test(
      'ambiguous $kind only permits explicit exact read, not another PUT',
      () async {
        final adapter = _PhysicalReturnAdapter(
          putReply: () => _PhysicalReturnAdapter.privateJson(
            status,
            body,
            headers: headers,
          ),
        );
        await signin(adapter);
        final selected = await managerLoan();
        final handle = await directory.reviewPhysicalLibraryReturn(
          manager,
          selected,
          cancel: CancelToken(),
        );
        final result = await directory.recordReviewedPhysicalLibraryReturn(
          manager,
          handle,
          cancel: CancelToken(),
        );
        expect(result.outcome, StaffLibraryReturnOutcome.uncertain);
        expect(result.loan, isNull);
        expect(handle.mayHaveSent, isTrue);
        expect(adapter.requests.last.path, _returnPath);
        final openState = await directory.checkReviewedPhysicalLibraryReturn(
          manager,
          handle,
          cancel: CancelToken(),
        );
        expect(openState.outcome, StaffLibraryReturnOutcome.observed);
        expect(openState.loan?.returnedOn, isNull);
        expect(handle.fence.matches(selected), isTrue);
        final duplicate = await directory.recordReviewedPhysicalLibraryReturn(
          manager,
          handle,
          cancel: CancelToken(),
        );
        expect(duplicate.outcome, StaffLibraryReturnOutcome.denied);
        adapter.returned = true;
        final known = await directory.checkReviewedPhysicalLibraryReturn(
          manager,
          handle,
          cancel: CancelToken(),
        );
        expect(known.outcome, StaffLibraryReturnOutcome.observed);
        expect(known.loan?.returnedOn, DateTime.utc(2029, 2, 11));
        expect(adapter.puts, 1);
      },
    );
  }

  test('no mutation without current manage proof or active scope', () async {
    final adapter = _PhysicalReturnAdapter();
    await signin(adapter);
    final selected = await managerLoan();
    final handle = await directory.reviewPhysicalLibraryReturn(
      manager,
      selected,
      cancel: CancelToken(),
    );
    adapter.canManage = false;
    final result = await directory.recordReviewedPhysicalLibraryReturn(
      manager,
      handle,
      cancel: CancelToken(),
    );
    expect(result.outcome, StaffLibraryReturnOutcome.denied);
    expect(adapter.requests.last.path, _cap);
    expect(adapter.puts, 0);
    final before = adapter.requests.length;
    expect(
      (await directory.recordReviewedPhysicalLibraryReturn(
        other,
        handle,
        cancel: CancelToken(),
      )).outcome,
      StaffLibraryReturnOutcome.denied,
    );
    expect(adapter.requests.length, before);
  });

  Future<void> pickLoan(
    WidgetTester tester,
    _PhysicalReturnAdapter adapter,
  ) async {
    await openSchool(tester, adapter);
    await tap(tester, _menu);
    await tap(tester, _title);
  }

  const reviewLabel = 'Review physical return';
  const physicalLabel = 'I have received this physical copy.';
  const recordLabel = 'Record physical return';
  const backLabel = 'Back to library loan';

  Future<void> checkPhysical(WidgetTester tester) async {
    await tap(tester, reviewLabel);
    expect(find.text('Accession code: SYN-1'), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, recordLabel);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tap(tester, physicalLabel);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
  }

  testWidgets(
    'staff records one explicitly reviewed physical return at large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 850);
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = _PhysicalReturnAdapter();
      await pickLoan(tester, adapter);
      expect(adapter.puts, 0);
      await checkPhysical(tester);
      expect(adapter.puts, 0);
      expect(find.textContaining(_id(1)), findsNothing);
      final confirm = find.widgetWithText(FilledButton, recordLabel);
      final duplicate = tester.widget<FilledButton>(confirm).onPressed!;
      await tap(tester, recordLabel, settle: false);
      duplicate();
      for (var i = 0; i < 25 && adapter.puts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.puts, 1);
      await tester.pumpAndSettle();
      expect(find.text('The return is recorded.'), findsOneWidget);
      expect(find.textContaining('February 11, 2029'), findsOneWidget);
      expect(find.text(recordLabel), findsNothing);
      await tap(tester, backLabel);
      expect(find.text('Status: Returned'), findsOneWidget);
      expect(find.text(reviewLabel), findsNothing);
      expect(adapter.puts, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (grant, canManage) in [
    (_readGrant, true),
    (_manageGrant, false),
  ]) {
    testWidgets(
      'reader or ineffective fresh manage grant sees no return action $grant',
      (tester) async {
        final adapter = _PhysicalReturnAdapter(
          grant: grant,
          canManage: canManage,
        );
        await pickLoan(tester, adapter);
        expect(find.text(_exactName), findsOneWidget);
        expect(find.text(reviewLabel), findsNothing);
        expect(adapter.puts, 0);
      },
    );
  }

  testWidgets('leaving review before sending never mutates', (tester) async {
    final adapter = _PhysicalReturnAdapter();
    await pickLoan(tester, adapter);
    await checkPhysical(tester);
    await tap(tester, backLabel);
    expect(find.text(_exactName), findsOneWidget);
    expect(find.text('No return is recorded.'), findsOneWidget);
    expect(adapter.puts, 0);
  });

  testWidgets(
    'preflight finds a return already recorded and keeps neutral no-send copy',
    (tester) async {
      final adapter = _PhysicalReturnAdapter();
      await pickLoan(tester, adapter);
      await checkPhysical(tester);
      adapter.returned = true;
      await tap(tester, recordLabel);
      expect(find.textContaining('No return was sent.'), findsOneWidget);
      expect(find.text('The return is recorded.'), findsNothing);
      expect(adapter.puts, 0);
    },
  );

  testWidgets(
    'ambiguous receipt allows only exact read and blocks same visit replay',
    (tester) async {
      final adapter = _PhysicalReturnAdapter(
        putReply: () => _PhysicalReturnAdapter.privateJson(
          200,
          _record(2, returned: _returnedDay),
        ),
      );
      await pickLoan(tester, adapter);
      await checkPhysical(tester);
      await tap(tester, recordLabel);
      expect(find.textContaining('may already be recorded'), findsOneWidget);
      expect(find.text('The return is recorded.'), findsNothing);
      expect(find.text(recordLabel), findsNothing);
      expect(adapter.requests.last.path, _returnPath);
      await tap(tester, 'Check exact loan status');
      expect(find.textContaining('still shown as open'), findsOneWidget);
      expect(find.text(recordLabel), findsNothing);
      await tap(tester, backLabel);
      expect(find.textContaining('Leaving does not undo it.'), findsOneWidget);
      await tap(tester, 'Leave without confirming');
      expect(find.text('No return is recorded.'), findsOneWidget);
      expect(
        find.textContaining('This visit will not send it again.'),
        findsOneWidget,
      );
      expect(find.text(reviewLabel), findsNothing);
      expect(adapter.puts, 1);
    },
  );

  testWidgets(
    'late loss of manage after sending clears labels and blocks exact loan replay',
    (tester) async {
      late _PhysicalReturnAdapter adapter;
      adapter = _PhysicalReturnAdapter(
        putReply: () {
          adapter.canManage = false;
          return _PhysicalReturnAdapter.privateJson(
            200,
            _record(1, returned: _returnedDay),
          );
        },
      );
      await pickLoan(tester, adapter);
      await checkPhysical(tester);
      await tap(tester, recordLabel);
      expect(
        find.textContaining('Access could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text(_title), findsNothing);
      expect(find.textContaining('SYN-1'), findsNothing);
      expect(find.text('Check exact loan status'), findsNothing);
      await tap(tester, backLabel);
      await tap(tester, 'Leave without confirming');
      adapter.canManage = true;
      await tap(tester, _title);
      expect(
        find.textContaining('This visit will not send it again.'),
        findsOneWidget,
      );
      expect(find.text(reviewLabel), findsNothing);
      expect(adapter.puts, 1);
    },
  );

  testWidgets('confirmed final read wins over stale leave callback', (
    tester,
  ) async {
    final pending = Completer<ResponseBody>();
    late _PhysicalReturnAdapter adapter;
    adapter = _PhysicalReturnAdapter(
      exactReply: () => adapter.returned
          ? pending.future
          : _PhysicalReturnAdapter.privateJson(200, _record(1)),
      putReply: () {
        adapter.returned = true;
        return _PhysicalReturnAdapter.privateJson(
          200,
          _record(1, returned: _returnedDay),
        );
      },
    );
    await pickLoan(tester, adapter);
    await checkPhysical(tester);
    await tap(tester, recordLabel, settle: false);
    for (var i = 0; i < 25 && !adapter.returned; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(adapter.puts, 1);
    await tap(tester, backLabel);
    final leave = find.widgetWithText(
      OutlinedButton,
      'Leave without confirming',
    );
    final staleLeave = tester.widget<OutlinedButton>(leave).onPressed!;
    pending.complete(
      _PhysicalReturnAdapter.privateJson(
        200,
        _record(1, returned: _returnedDay),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The return is recorded.'), findsOneWidget);
    staleLeave();
    await tester.pumpAndSettle();
    expect(find.text('The return is recorded.'), findsOneWidget);
    expect(adapter.puts, 1);
  });

  testWidgets(
    'relock while the bodyless return is pending masks its late result',
    (tester) async {
      final pending = Completer<ResponseBody>();
      final adapter = _PhysicalReturnAdapter(putReply: () => pending.future);
      await pickLoan(tester, adapter);
      await checkPhysical(tester);
      await tap(tester, recordLabel, settle: false);
      for (var i = 0; i < 25 && adapter.puts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.puts, 1);
      final actual = adapter.requests.last;
      expect(actual.path, _returnPath);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(actual.cancelToken?.isCancelled, isTrue);
      pending.complete(
        _PhysicalReturnAdapter.privateJson(
          200,
          _record(1, returned: _returnedDay),
        ),
      );
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('The return is recorded.'), findsNothing);
      expect(find.textContaining('SYN-1'), findsNothing);
      expect(adapter.puts, 1);
    },
  );

  testWidgets(
    'loan detail uses school dates, shows no raw identifiers or circulation commands',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(390, 790));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await openSchool(tester, adapter);
      await tap(tester, _menu);
      expect(find.textContaining('On loan, past due'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      await tap(tester, _title);
      expect(find.text(_exactName), findsOneWidget);
      expect(find.text('Borrower: $_borrower'), findsOneWidget);
      expect(find.text('Status: On loan, past due'), findsOneWidget);
      expect(find.text(_id(1)), findsNothing);
      expect(find.text('Return copy'), findsNothing);
      expect(find.text('Issue copy'), findsNothing);
    },
  );

  testWidgets(
    'returned detail never regresses on refresh, then role denial clears old data',
    (tester) async {
      var detail = _record(1, returned: '2029-02-12');
      var denied = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _exact => (200, detail),
          _cap when denied => (403, null),
          _ => _standard(r),
        },
      );
      await openSchool(tester, adapter);
      await tap(tester, _menu);
      await tap(tester, _title);
      expect(find.text('Status: Returned'), findsOneWidget);
      detail = _record(1);
      await tap(tester, 'Refresh exact library loan');
      expect(find.text('Status: On loan, past due'), findsNothing);
      expect(find.text('Status: Returned'), findsNothing);
      denied = true;
      await tap(tester, 'Try again');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining(_borrower), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(2));
    },
  );

  testWidgets(
    'locking cancels an exact pending response and no late labels reappear',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _exact ? pending.future : _standard(r),
      );
      await openSchool(tester, adapter);
      await tap(tester, _menu);
      await tap(tester, _title, settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _exact; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final exact = adapter.requests.last;
      expect(exact.path, _exact);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(exact.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _record(1)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining(_borrower), findsNothing);
      expect(find.text(_exactName), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
    },
  );

  testWidgets(
    'uses current per-school grants across switches and restores on resume',
    (tester) async {
      // Fit both adjacent dashboard entries on-screen so the missing target
      // cannot be mistaken for an unbuilt or off-screen tile.
      await tester.binding.setSurfaceSize(const Size(800, 2100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const otherBase = '/api/v1/schools/$anotherSchoolId/library';
      const otherCapability = '$otherBase/loan-capabilities';
      const otherLoans = '$otherBase/loans';
      const aLateLabel = 'Synthetic late Oak detail';
      const bTitle = 'Synthetic Cedar circulation volume';
      const aReopenedTitle = 'Synthetic refreshed Oak circulation volume';
      var aEnabled = true;
      var reopened = false;
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (request) => switch (request.path) {
          membershipPath => (
            200,
            [
              aEnabled ? _member() : activeMember,
              {
                ...otherMember,
                'permissions': [_readGrant],
              },
            ],
          ),
          _cap when !aEnabled => (403, null),
          _list when reopened => (
            200,
            [
              {..._record(3), 'title': aReopenedTitle},
            ],
          ),
          _list when !aEnabled => (403, null),
          _ when request.path == _exact => pending.future,
          otherCapability => (200, _capability()),
          otherLoans => (
            200,
            [
              {..._record(2), 'title': bTitle},
            ],
          ),
          _ => _standard(request),
        },
      );
      await openSchool(tester, adapter);
      final account = session.generation;
      await tap(tester, _menu);
      await tap(tester, _title, settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _exact; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final exact = adapter.requests.last;
      expect(exact.path, _exact);

      Future<void> back() async {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }

      // This models the actual server's filtered effective membership payload
      // after an administrator disables the module, not a Flutter write.
      aEnabled = false;
      await back(); // Abandon the pending Oak detail.
      expect(exact.cancelToken?.isCancelled, isTrue);
      await back(); // Oak tools.
      await back(); // Fresh membership picker.
      await tester.tap(find.text('Cedar Creek'));
      await tester.pumpAndSettle();
      await tap(tester, _menu);
      expect(find.text(bTitle), findsOneWidget);

      pending.complete((200, {..._record(1), 'title': aLateLabel}));
      await tester.pumpAndSettle();
      expect(find.text(bTitle), findsOneWidget);
      expect(find.text(aLateLabel), findsNothing);
      expect(find.text(_title), findsNothing);

      await back();
      await back();
      final beforeDisabled = adapter.requests.length;
      await tester.tap(find.text('Oak Grove'));
      await tester.pumpAndSettle();
      // Oak remains active and the two entries bracketing the staff tile
      // position are both rendered inside the viewport.
      expect(find.text('School tools · Read only'), findsOneWidget);
      final above = find.text('Linked attendance').hitTestable();
      final below = find.text('Learning courses').hitTestable();
      expect(above, findsOneWidget);
      expect(below, findsOneWidget);
      expect(tester.getCenter(above).dy, lessThan(tester.getCenter(below).dy));
      expect(find.text(_menu), findsNothing);
      expect(find.text(bTitle), findsNothing);
      expect(find.text(aLateLabel), findsNothing);
      expect(adapter.requests.skip(beforeDisabled), isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      aEnabled = true;
      reopened = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oak Grove'));
      await tester.pumpAndSettle();
      expect(session.generation, account);
      expect(adapter.requests.skip(beforeDisabled).map((r) => r.path), [
        membershipPath,
      ]);
      await tap(tester, _menu);
      expect(find.text(aReopenedTitle), findsOneWidget);
      expect(find.text(aLateLabel), findsNothing);
      expect(find.text(bTitle), findsNothing);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
      expect(adapter.requests.where((r) => r.path == otherLoans), hasLength(1));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  Future<void> openIssueReview(
    WidgetTester tester,
    _IssueUiAdapter wire,
  ) async {
    await openSchool(tester, wire);
    await tap(tester, _menu);
    // Genuine stock witness: the ordinary circulation page renders, but
    // does not offer a checkout workflow. No new types needed for stock.
    expect(find.text(_title), findsOneWidget);
    expect(find.text(_startPhysicalIssue), findsOneWidget);
    await tap(tester, _startPhysicalIssue);
    await tap(tester, _issueCopyTitle);
    await tap(tester, _issueBorrowerName);
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tap(tester, 'Review physical library issue');
    expect(
      find.text('Enter a school date in the shown range.'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byType(TextField),
      -120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byType(TextField), '2029-02-13');
    await tap(tester, 'Review physical library issue');
    expect(find.text('Review the physical handover'), findsOneWidget);
    expect(find.textContaining(_issueBorrowerName), findsOneWidget);
    expect(find.textContaining(_id(402)), findsNothing);
    expect(wire.posts, 0);
  }

  testWidgets(
    'ordinary circulation reviews physical copy and recipient before one confirmed issue',
    (tester) async {
      final wire = _IssueUiAdapter();
      await openIssueReview(tester, wire);
      final confirm = find.widgetWithText(FilledButton, _commitPhysicalIssue);
      await tester.scrollUntilVisible(
        confirm,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tap(tester, _attestCopyBorrower);
      await tap(tester, _commitPhysicalIssue);
      expect(find.text('Physical library loan recorded'), findsOneWidget);
      expect(wire.posts, 1);
      expect(wire.exactChecks, 1);
      expect(find.textContaining(_id(2)), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a read-only circulation user cannot enter physical issue', (
    tester,
  ) async {
    final wire = _IssueUiAdapter(manage: false);
    await openSchool(tester, wire);
    await tap(tester, _menu);
    expect(find.text(_title), findsOneWidget);
    expect(find.text(_startPhysicalIssue), findsNothing);
    expect(wire.posts, 0);
    expect(wire.requests.any((r) => r.path == '$_base/borrowers'), isFalse);
  });

  testWidgets(
    'leaving review before confirming sends nothing at narrow large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final wire = _IssueUiAdapter();
      await openIssueReview(tester, wire);
      await tap(tester, _attestCopyBorrower);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Choose the due date'), findsOneWidget);
      expect(find.text('Leave this checkout review?'), findsNothing);
      expect(wire.posts, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ambiguous checkout fences the same copy across the register visit',
    (tester) async {
      final wire = _IssueUiAdapter()..receiptStatus = 503;
      await openIssueReview(tester, wire);
      await tap(tester, _attestCopyBorrower);
      await tap(tester, _commitPhysicalIssue);
      expect(
        find.text('Could not confirm this physical library loan'),
        findsOneWidget,
      );
      expect(find.text('Check exact recorded loan'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Leave this checkout review?'), findsOneWidget);
      await tap(tester, 'Leave checkout review');
      await tap(tester, _startPhysicalIssue);
      final fenced = find.widgetWithText(ListTile, _issueCopyTitle);
      expect(fenced, findsOneWidget);
      expect(tester.widget<ListTile>(fenced).onTap, isNull);
      expect(find.text('Choose the borrower'), findsNothing);
      expect(
        find.textContaining('Check the loan list before another issue'),
        findsOneWidget,
      );
      expect(wire.posts, 1);
      expect(wire.exactChecks, 0);
    },
  );

  testWidgets(
    'late permission loss hides recipient and never confirms checkout',
    (tester) async {
      final wire = _IssueUiAdapter()..lateDeny = true;
      await openIssueReview(tester, wire);
      await tap(tester, _attestCopyBorrower);
      await tap(tester, _commitPhysicalIssue);
      expect(
        find.text('Checkout access could not be verified'),
        findsOneWidget,
      );
      expect(
        find.text('A loan may already be recorded. No record is shown here.'),
        findsOneWidget,
      );
      expect(find.textContaining(_issueBorrowerName), findsNothing);
      expect(find.text('Physical library loan recorded'), findsNothing);
      expect(find.text('Check exact recorded loan'), findsNothing);
      expect(wire.posts, 1);
    },
  );

  testWidgets('verified checkout supersedes a stale leave warning', (
    tester,
  ) async {
    final wire = _IssueUiAdapter();
    await openIssueReview(tester, wire);
    await tap(tester, _attestCopyBorrower);
    wire.pendingExact = Completer<ResponseBody>();
    await tap(tester, _commitPhysicalIssue, settle: false);
    for (var i = 0; i < 30 && wire.exactChecks == 0; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(wire.exactChecks, 1);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Leave this checkout review?'), findsOneWidget);
    final stale = tester
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Leave checkout review'),
        )
        .onPressed;
    wire.pendingExact!.complete(
      _PhysicalReturnAdapter.privateJson(200, wire.issueRecord()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Physical library loan recorded'), findsOneWidget);
    stale?.call();
    await tester.pumpAndSettle();
    expect(find.text('Physical library loan recorded'), findsOneWidget);
    expect(wire.posts, 1);
  });
}
