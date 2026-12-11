import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _caseId = 'a30bdee4-4b8c-4eae-980b-38f110e59855';
const _pipelineId = '225b8523-8548-4c76-90d6-71bc1ac11cea';
const _studentId = '7d564d01-6627-4f04-a30c-06e72161dcf2';
const _other = 'fca98bf2-815e-4a6a-a5b7-000000000001';
const _cases = '/api/v1/schools/$schoolId/admission-cases';
const _case = '$_cases/$_caseId';
const _enrollment = '$_case/enrollment';
const _noStore = 'no-cache, no-store, max-age=0, must-revalidate';
const _caseRow = {
  'id': _caseId,
  'pipelineId': _pipelineId,
  'reference': 'CASE-42',
  'applicantName': 'Synthetic applicant',
  'stageKey': 'accepted',
  'stageLabel': 'Approved',
  'outcome': 'ADMITTED',
  'revision': 3,
};
const _receipt = {
  'caseId': _caseId,
  'studentId': _studentId,
  'studentNumber': 'SYN-42',
  'enrolledAt': '2026-11-25T10:15:00+05:30',
};
final _member = {
  ...activeMember,
  'permissions': ['admissions.read', 'students.read'],
};

class _EnrollmentAdapter extends DirectoryAdapter {
  _EnrollmentAdapter() : super((_) => (404, null));

  var status = 200;
  var type = <String>['application/json'];
  String? cacheControl = _noStore;
  String? membershipCacheControl = _noStore;
  String? contentRange;
  var receipt = jsonEncode(_receipt);
  var current = <String, Object>{..._caseRow};
  Map<String, Object>? currentAfter;
  List<String> currentPermissions = ['admissions.read', 'students.read'];
  var requestReceiptCount = 0;
  Future<(int, String)> Function()? hold;

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? data,
    Future<void>? cancellation,
  ) async {
    requests.add(r);
    if (r.path == _enrollment) {
      requestReceiptCount++;
      final (code, body) = hold == null ? (status, receipt) : await hold!();
      return ResponseBody.fromString(
        body,
        code,
        headers: {
          'content-type': type,
          if (cacheControl != null) 'cache-control': [cacheControl!],
          if (contentRange != null) 'content-range': [contentRange!],
        },
      );
    }
    final Object? body = switch (r.path) {
      _cases => [_caseRow],
      _case => requestReceiptCount == 0 ? current : currentAfter ?? current,
      membershipPath => [
        {..._member, 'permissions': currentPermissions},
      ],
      _ => null,
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      body == null ? 404 : 200,
      headers: {
        'content-type': ['application/json'],
        if (r.path != membershipPath)
          'cache-control': [_noStore]
        else if (membershipCacheControl != null)
          'cache-control': [membershipCacheControl!],
      },
    );
  }

  Iterable<String> get paths => requests.map((r) => r.path);
  void resetRequests() {
    requests.clear();
    requestReceiptCount = 0;
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _EnrollmentAdapter adapter;
  late AdmissionCaseLink selection;
  final school = SchoolMembership.fromJson(_member);
  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    adapter = _EnrollmentAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
    selection = (await directory.admissionCases(school)).cases.single.link;
    adapter.resetRequests();
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> read([CancelToken? cancel]) =>
      directory.confirmExactAdmissionEnrollment(
        school,
        selection,
        cancel: cancel ?? CancelToken(),
      );

  test(
    'proves one exact recorded enrollment, not approval, without a write',
    () async {
      adapter.type = ['Application/JSON; charset="UTF-8"'];
      await read();
      expect(adapter.paths, [_case, _enrollment, _case, membershipPath]);
      final readRequest = adapter.requests[1];
      expect(readRequest.queryParameters, isEmpty);
      expect(readRequest.headers['Cache-Control'], 'no-store');
      expect(readRequest.followRedirects, isFalse);
      expect(readRequest.responseType, ResponseType.stream);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
    },
  );

  test(
    'roles, foreign school, stale case/pipeline and unapproved case never open enrollment',
    () async {
      for (final member in [
        {
          ..._member,
          'permissions': ['admissions.read'],
        },
        {
          ..._member,
          'permissions': ['students.read'],
        },
        {..._member, 'id': _other},
      ]) {
        final model = SchoolMembership.fromJson(member);
        await expectLater(
          directory.confirmExactAdmissionEnrollment(
            model,
            selection,
            cancel: CancelToken(),
          ),
          failure(DirectoryFailureKind.forbidden),
        );
        expect(adapter.paths, isEmpty);
      }
      for (final change in [
        {'id': _other},
        {'pipelineId': _other},
        {'revision': 4},
        {'outcome': 'OPEN'},
      ]) {
        adapter.current = {..._caseRow, ...change};
        adapter.resetRequests();
        await expectLater(read(), failure(DirectoryFailureKind.forbidden));
        expect(adapter.paths, [_case]);
      }
    },
  );

  test(
    '401, 403, 404, partial or transient response never follows another route or retries',
    () async {
      for (final (status, kind) in [
        (401, DirectoryFailureKind.signInRequired),
        (403, DirectoryFailureKind.forbidden),
        (404, DirectoryFailureKind.forbidden),
        (202, DirectoryFailureKind.invalidResponse),
        (206, DirectoryFailureKind.invalidResponse),
        (503, DirectoryFailureKind.unavailable),
      ]) {
        adapter.status = status;
        adapter.resetRequests();
        await expectLater(read(), failure(kind));
        expect(adapter.paths, [_case, _enrollment]);
      }
    },
  );

  test(
    'JSON must be a complete private exact receipt, with all fields once',
    () async {
      final plain = jsonEncode(_receipt);
      for (final body in [
        '{}',
        '[${jsonEncode(_receipt)}]',
        jsonEncode({..._receipt, 'caseId': _other}),
        jsonEncode({..._receipt, 'studentId': 'student'}),
        jsonEncode({..._receipt, 'studentNumber': 'SYN 42'}),
        jsonEncode({..._receipt, 'enrolledAt': '2026-02-30T10:15:00Z'}),
        jsonEncode({..._receipt, 'applicantName': 'not expected'}),
        '${plain.substring(0, plain.length - 1)}, "studentId":"$_studentId"}',
        '${plain.substring(0, plain.length - 1)}, "\\u0073tudentId":"$_studentId"}',
        '${' ' * 2049}$plain',
      ]) {
        adapter.receipt = body;
        adapter.resetRequests();
        await expectLater(
          read(),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(adapter.paths, [_case, _enrollment]);
      }
      adapter.receipt = plain;
      for (final (media, cache, range) in [
        (['text/html'], _noStore, null),
        (['application/json; charset=utf-8, text/html'], _noStore, null),
        (['application/json; charset=iso-8859-1'], _noStore, null),
        (['application/json', 'application/json'], _noStore, null),
        (['application/json'], null, null),
        (['application/json'], 'public, no-store', null),
        (['application/json'], _noStore, 'bytes 0-9/100'),
      ]) {
        adapter.type = media;
        adapter.cacheControl = cache;
        adapter.contentRange = range;
        adapter.resetRequests();
        await expectLater(
          read(),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(adapter.paths, [_case, _enrollment]);
      }
    },
  );

  test(
    'loss of either grant or changed case proof hides an already returned receipt',
    () async {
      for (final allowed in [
        ['admissions.read'],
        ['students.read'],
      ]) {
        adapter.currentPermissions = allowed;
        adapter.resetRequests();
        await expectLater(read(), failure(DirectoryFailureKind.forbidden));
        expect(adapter.paths, [_case, _enrollment, _case, membershipPath]);
      }
      adapter.currentPermissions = ['admissions.read', 'students.read'];
      adapter.currentAfter = {..._caseRow, 'pipelineId': _other};
      adapter.resetRequests();
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
      expect(adapter.paths, [_case, _enrollment, _case]);
    },
  );

  test('fresh membership proof requires private no-store too', () async {
    for (final value in [null, 'public, no-store']) {
      adapter.membershipCacheControl = value;
      adapter.resetRequests();
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
      expect(adapter.paths, [_case, _enrollment, _case, membershipPath]);
    }
  });

  test(
    'foreground lock prevents a pending receipt from creating a student proof',
    () async {
      final begun = Completer<void>();
      final response = Completer<(int, String)>();
      adapter.hold = () {
        begun.complete();
        return response.future;
      };
      final attempted = read();
      final assertion = expectLater(
        attempted,
        failure(DirectoryFailureKind.signInRequired),
      );
      await begun.future;
      session.suspendProtectedReads();
      response.complete((200, jsonEncode(_receipt)));
      await assertion;
      expect(adapter.paths, [_case, _enrollment]);
    },
  );
}
