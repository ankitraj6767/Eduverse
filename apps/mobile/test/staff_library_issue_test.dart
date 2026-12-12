import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/library';
const _cap = '$_root/loan-capabilities';
const _copies = '$_root/lendable-copies';
const _borrowers = '$_root/borrowers';
const _manager = 'library.loans.manage';
const _reader = 'library.loans.read';
const _date = '2029-02-11';
const _due = '2029-02-13';
const _name = 'Synthetic borrower only';
const _title = 'Synthetic volume only';
const _accession = 'SYNTH-007';

String _testId(int number) =>
    '30000000-0000-4000-8000-${number.toRadixString(16).padLeft(12, '0')}';

final _book = _testId(21);
final _copy = _testId(22);
final _student = _testId(23);
final _loan = _testId(24);
final _post = '$_root/books/$_book/copies/$_copy/loans';
final _record = '$_root/loans/$_loan';

Map<String, Object?> _membership(String grant) => {
  ...activeMember,
  'permissions': [grant],
};

Map<String, Object?> _loanBody() => {
  'id': _loan,
  'bookId': _book,
  'copyId': _copy,
  'studentId': _student,
  'title': _title,
  'accessionCode': _accession,
  'studentName': _name,
  'issuedOn': _date,
  'dueOn': _due,
  'returnedOn': null,
};

ResponseBody _response(
  int status,
  Object? body, {
  String? raw,
  Map<String, List<String>> headers = const {},
}) => ResponseBody.fromString(
  raw ?? jsonEncode(body),
  status,
  headers: {
    'content-type': ['application/json'],
    'cache-control': ['no-store'],
    ...headers,
  },
);

class _PhysicalIssueAdapter extends DirectoryAdapter {
  _PhysicalIssueAdapter()
    : super((_) => throw StateError('No legacy fallbacks'));

  String grant = _manager;
  String day = _date;
  bool canIssue = true;
  bool lendable = true;
  bool learnerEligible = true;
  bool revokeAfterExact = false;
  Completer<ResponseBody>? pendingRecord;
  Completer<void>? recordStarted;
  ResponseBody Function()? postReply;
  ResponseBody Function()? exactReply;

  int get posts => requests.where((r) => r.method == 'POST').length;
  int get exactReads => requests.where((r) => r.path == _record).length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    expect(options.followRedirects, isFalse);
    expect(options.headers['Authorization'], 'Bearer access-initial');
    expect(options.uri.origin, 'https://api.example.test');
    if (options.path == _post) {
      expect(options.method, 'POST');
      expect(options.queryParameters, isEmpty);
      final payload = options.data as Map<String, Object?>;
      expect(
        payload.keys,
        unorderedEquals(['operationId', 'studentId', 'dueOn']),
      );
      expect(payload['studentId'], _student);
      expect(payload['dueOn'], _due);
      expect(payload['operationId'], matches(RegExp(r'^[0-9a-f-]{36}$')));
      return postReply?.call() ?? _response(201, _loanBody());
    }
    expect(options.method, 'GET');
    expect(data, isNull);
    if (options.path == _record) {
      if (revokeAfterExact) canIssue = false;
      if (pendingRecord case final pending?) {
        recordStarted?.complete();
        return pending.future;
      }
      return exactReply?.call() ?? _response(200, _loanBody());
    }
    if (options.path == _copies || options.path == _borrowers) {
      expect(options.queryParameters, {'limit': 20});
    }
    return switch (options.path) {
      membershipPath => _response(200, [_membership(grant)]),
      _cap => _response(200, {
        'canRead': true,
        'canIssue': canIssue,
        'schoolToday': day,
      }),
      _copies => _response(200, [
        if (lendable)
          {
            'bookId': _book,
            'copyId': _copy,
            'title': _title,
            'accessionCode': _accession,
          },
      ]),
      _borrowers => _response(200, [
        if (learnerEligible) {'studentId': _student, 'studentName': _name},
      ]),
      _ => throw StateError('Unexpected synthetic request'),
    };
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _PhysicalIssueAdapter wire;
  final school = SchoolMembership.fromJson(_membership(_manager));
  final due = DateTime.utc(2029, 2, 13);

  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    wire = _PhysicalIssueAdapter();
    dio.httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<(StaffLibraryIssueCopy, StaffLibraryIssueBorrower)>
  selections() async {
    final copies = await directory.staffLibraryIssueCopies(
      school,
      cancel: CancelToken(),
    );
    final borrowers = await directory.staffLibraryIssueBorrowers(
      school,
      cancel: CancelToken(),
    );
    expect(wire.posts, 0);
    return (copies.rows.single, borrowers.rows.single);
  }

  Future<StaffLibraryIssueReview> review() async {
    final (copy, borrower) = await selections();
    final review = await directory.reviewPhysicalLibraryIssue(
      school,
      copy,
      borrower,
      dueOn: due,
      cancel: CancelToken(),
    );
    expect(review.copy.accession, _accession);
    expect(review.borrower.name, _name);
    expect(review.borrower.reference, _student.substring(_student.length - 8));
    expect(review.dueOn, due);
    expect(wire.posts, 0);
    return review;
  }

  Future<StaffLibraryIssueOutcome> submit(StaffLibraryIssueReview selection) =>
      directory.recordReviewedPhysicalLibraryIssue(
        school,
        selection,
        cancel: CancelToken(),
      );
  Future<StaffLibraryIssueOutcome> check(StaffLibraryIssueReview selection) =>
      directory.checkRecordedLibraryIssue(
        school,
        selection,
        cancel: CancelToken(),
      );

  test(
    'one explicit physical issue then exact own staff loan and final grant',
    () async {
      final selection = await review();
      final length = wire.requests.length;
      expect(await submit(selection), StaffLibraryIssueOutcome.recorded);
      expect(wire.requests.skip(length).map((r) => r.path), [
        membershipPath,
        _cap,
        _copies,
        _borrowers,
        membershipPath,
        _cap,
        _post,
        membershipPath,
        _cap,
        _record,
        membershipPath,
        _cap,
      ]);
      expect(selection.mayHaveSent, isTrue);
      expect(selection.canCheckRecordedLoan, isFalse);
      expect(await submit(selection), StaffLibraryIssueOutcome.uncertain);
      expect(wire.posts, 1);
      expect(wire.exactReads, 1);
    },
  );

  test(
    'read-only or different school cannot use eligible issue selections',
    () async {
      final (copy, borrower) = await selections();
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': [_manager],
      });
      final length = wire.requests.length;
      await expectLater(
        directory.reviewPhysicalLibraryIssue(
          other,
          copy,
          borrower,
          dueOn: due,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.staffLibraryIssueCopies(
          SchoolMembership.fromJson(_membership(_reader)),
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(wire.requests, hasLength(length));
    },
  );

  test(
    'review refuses unspecified-window or stale eligibility, no issue',
    () async {
      final (copy, borrower) = await selections();
      await expectLater(
        directory.reviewPhysicalLibraryIssue(
          school,
          copy,
          borrower,
          dueOn: DateTime.utc(2029, 2, 10),
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      wire.learnerEligible = false;
      await expectLater(
        directory.reviewPhysicalLibraryIssue(
          school,
          copy,
          borrower,
          dueOn: due,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(wire.posts, 0);
    },
  );

  for (final change in <String, void Function(_PhysicalIssueAdapter)>{
    'copy no longer lendable': (wire) => wire.lendable = false,
    'borrower no longer eligible': (wire) => wire.learnerEligible = false,
    'school midnight invalidates the old review': (wire) =>
        wire.day = '2029-02-12',
  }.entries) {
    test('${change.key}; no request sent', () async {
      final selection = await review();
      change.value(wire);
      expect(await submit(selection), StaffLibraryIssueOutcome.notSent);
      expect(selection.mayHaveSent, isFalse);
      expect(wire.posts, 0);
    });
  }

  for (final fault in <String, ResponseBody Function()>{
    'ambiguous conflict': () => _response(409, null),
    'ambiguous unavailable': () => _response(503, null),
    'nonfresh otherwise valid receipt': () => _response(200, _loanBody()),
    'ranged otherwise valid receipt': () => _response(
      201,
      _loanBody(),
      headers: {
        'content-range': ['bytes 0-15/80'],
      },
    ),
    'wrong borrower in receipt': () =>
        _response(201, {..._loanBody(), 'studentId': _testId(89)}),
  }.entries) {
    test('${fault.key}; no result read and no second POST', () async {
      final selection = await review();
      wire.postReply = fault.value;
      expect(await submit(selection), StaffLibraryIssueOutcome.uncertain);
      expect(selection.canCheckRecordedLoan, isFalse);
      expect(await check(selection), StaffLibraryIssueOutcome.uncertain);
      expect(await submit(selection), StaffLibraryIssueOutcome.uncertain);
      expect(wire.posts, 1);
      expect(wire.exactReads, 0);
    });
  }

  test('known receipt exact manual verification stays GET-only', () async {
    final selection = await review();
    wire.exactReply = () => _response(206, _loanBody());
    expect(await submit(selection), StaffLibraryIssueOutcome.uncertain);
    expect(selection.canCheckRecordedLoan, isTrue);
    wire.exactReply = () => _response(200, {..._loanBody(), 'id': _testId(99)});
    expect(await check(selection), StaffLibraryIssueOutcome.uncertain);
    wire.exactReply = null;
    expect(await check(selection), StaffLibraryIssueOutcome.recorded);
    expect(wire.posts, 1);
    expect(wire.exactReads, 3);
  });

  test(
    'authorization lost after exact independent loan read clears candidate',
    () async {
      final selection = await review();
      wire.revokeAfterExact = true;
      expect(await submit(selection), StaffLibraryIssueOutcome.denied);
      expect(selection.mayHaveSent, isTrue);
      expect(selection.canCheckRecordedLoan, isFalse);
      expect(await check(selection), StaffLibraryIssueOutcome.uncertain);
      expect(wire.posts, 1);
      expect(wire.exactReads, 1);
    },
  );

  test(
    'relock while verifying an already sent checkout drops its result',
    () async {
      final selection = await review();
      wire.pendingRecord = Completer<ResponseBody>();
      wire.recordStarted = Completer<void>();
      final recording = submit(selection);
      await wire.recordStarted!.future;
      session.suspendProtectedReads();
      wire.pendingRecord!.complete(_response(200, _loanBody()));
      expect(await recording, StaffLibraryIssueOutcome.denied);
      expect(selection.mayHaveSent, isTrue);
      expect(selection.canCheckRecordedLoan, isFalse);
      expect(await submit(selection), StaffLibraryIssueOutcome.uncertain);
      expect(wire.posts, 1);
      expect(wire.exactReads, 1);
    },
  );
}
