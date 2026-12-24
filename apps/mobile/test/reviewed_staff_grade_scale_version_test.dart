import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _membership = '/api/v1/me/schools';
const _root = '/api/v1/schools/$schoolId/exam-grading-scales';
const _oldId = 'dc72a4ad-2d28-415f-8d2a-000000000001';
const _newId = 'dc72a4ad-2d28-415f-8d2a-000000000002';
const _oldPoint = '$_root/$_oldId';
const _newPoint = '$_root/$_newId';
const _bands = <StaffGradeScaleProposedBand>[
  (minimumPercent: '99.99', gradeLabel: ' High '),
  (minimumPercent: '0.10', gradeLabel: 'Middle'),
  (minimumPercent: '0', gradeLabel: 'Base'),
];
const _oldBands = [
  {'minimumPercent': 90, 'gradeLabel': 'Previous high'},
  {'minimumPercent': 0, 'gradeLabel': 'Previous base'},
];
const _summary = {'id': _oldId, 'key': 'known-scale', 'label': 'Old scale', 'version': 2};

class _GradeFixture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool allowed = true;
  bool driftedMember = false;
  bool revoked = false;
  bool revokeAfterPost = false;
  bool revokeAfterPoint = false;
  bool driftedBasis = false;
  int postStatus = 201;
  int pointStatus = 200;
  String mode = 'good';
  Map<String, Object?>? saved;
  Completer<void>? heldPost, heldOldPoint;
  RequestOptions? pendingOldPoint;
  RequestOptions? pendingPost;

  ResponseBody reply(Object? value, {int status = 200, bool raw = false,
      bool private = true, bool range = false}) => ResponseBody.fromString(
    raw ? value as String : jsonEncode(value), status, headers: {
      'content-type': ['application/json; charset=utf-8'],
      'cache-control': [private ? 'no-store' : 'public'],
      if (range) 'content-range': ['bytes 0-20/40'],
    });

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(request);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.followRedirects, isFalse);
    if (request.path == _membership) {
      expect(request.method, 'GET');
      return reply([{
        ...allowedSchool,
        if (driftedMember) 'displayName': 'Other school',
        'permissions': [if (allowed && !revoked) 'exams.manage'],
      }]);
    }
    if (request.path == _root && request.method == 'GET') {
      return reply([_summary]);
    }
    if (request.path == _oldPoint) {
      expect(request.method, 'GET');
      pendingOldPoint = request;
      await heldOldPoint?.future;
      return reply({
        ..._summary,
        'bands': driftedBasis ? [
          {'minimumPercent': 91, 'gradeLabel': 'Previous high'},
          _oldBands.last,
        ] : _oldBands,
      });
    }
    if (request.path == _root && request.method == 'POST') {
      expect(request.queryParameters, isEmpty);
      final raw = request.data as String;
      final input = jsonDecode(raw) as Map<String, Object?>;
      expect(input.keys.toSet(), {'key', 'label', 'expectedVersion', 'bands'});
      final expected = input['expectedVersion'] as int;
      saved = {
        'id': _newId, 'key': input['key'], 'label': input['label'],
        'version': expected + 1, 'bands': input['bands'],
      };
      pendingPost = request;
      await heldPost?.future;
      if (revokeAfterPost) revoked = true;
      final receipt = {
        ...saved!,
        if (mode == 'wrong receipt key') 'key': 'other-key',
        if (mode == 'wrong receipt version') 'version': expected + 2,
        if (mode == 'wrong receipt label') 'label': 'other label',
        if (mode == 'wrong receipt id') 'id': 'dc72a4ad-2d28-115f-8d2a-000000000002',
        if (mode == 'old receipt id') 'id': _oldId,
        if (mode == 'receipt surplus') 'policy': true,
        if (mode == 'wrong receipt band') 'bands': [
          {'minimumPercent': 99.98, 'gradeLabel': 'High'},
          {'minimumPercent': 0.1, 'gradeLabel': 'Middle'},
          {'minimumPercent': 0, 'gradeLabel': 'Base'},
        ],
      };
      return reply(receipt, status: postStatus, private: mode != 'unprivate receipt',
        range: mode == 'ranged receipt');
    }
    if (request.path == _newPoint) {
      expect(request.method, 'GET');
      expect(request.queryParameters, isEmpty);
      if (revokeAfterPoint) revoked = true;
      final point = {
        ...saved!,
        if (mode == 'different point id') 'id': _oldId,
        if (mode == 'different point version') 'version': 99,
        if (mode == 'different point bands') 'bands': [
          {'minimumPercent': 99.98, 'gradeLabel': 'High'},
          {'minimumPercent': 0.1, 'gradeLabel': 'Middle'},
          {'minimumPercent': 0, 'gradeLabel': 'Base'},
        ],
      };
      if (mode == 'raw duplicate property') {
        return reply(jsonEncode(point).replaceFirst('"version":',
          '"version":1,"version":'), raw: true);
      }
      if (mode == 'raw scientific decimal') {
        return reply(jsonEncode(point).replaceFirst('99.99','9.999e1'), raw: true);
      }
      if (mode == 'raw fixed scale') {
        return reply(jsonEncode(point).replaceFirst('"minimumPercent":0.1,',
          '"minimumPercent":0.10,').replaceFirst('"minimumPercent":0,',
          '"minimumPercent":0.00,'), raw: true);
      }
      return reply(point, status: pointStatus, private: mode != 'unprivate point',
        range: mode == 'ranged point');
    }
    fail('Unexpected grade metadata request: ${request.method} ${request.path}');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _GradeFixture fixture;
  late SchoolMembership school;
  late StaffGradeScale selected;

  setUp(() async {
    session = WorkspaceSession(
      FakeAuth()..onRefresh = (_) => issued('grade-version-rotated', expires: 600),
      MemoryVault(), now: () => now,
    );
    await session.restore();
    await session.signIn();
    fixture = _GradeFixture();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
    school = (await directory.memberships()).single;
    selected = (await directory.staffGradeScales(school, cancel: CancelToken())).rows.single;
    fixture.requests.clear();
  });
  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<ReviewedStaffGradeScaleVersion> initial({String key = 'new-scale',
      String label = ' New scale ', List<StaffGradeScaleProposedBand> bands = _bands,
      SchoolMembership? member}) => directory.reviewInitialStaffGradeScaleVersion(
        member ?? school, key, label, bands, cancel: CancelToken());
  Future<ReviewedStaffGradeScaleVersion> next({SchoolMembership? member}) =>
      directory.reviewNextStaffGradeScaleVersion(member ?? school, selected,
        ' New scale ', _bands, cancel: CancelToken());
  Future<StaffGradeScaleVersionOutcome> confirm(ReviewedStaffGradeScaleVersion review,
      {bool checked = true}) => directory.confirmStaffGradeScaleVersion(school, review,
        confirmed: checked, cancel: CancelToken());
  Future<StaffGradeScaleVersionOutcome> check(ReviewedStaffGradeScaleVersion review) =>
      directory.checkStaffGradeScaleVersion(school, review, cancel: CancelToken());
  int posts() => fixture.requests.where((r) => r.method == 'POST').length;
  int scans() => fixture.requests.where((r) => r.path == _root && r.method == 'GET').length;
  int points() => fixture.requests.where((r) => r.path == _newPoint).length;

  test('manual initial version confirms one CAS zero, exact numeric tokens and known ID',
      () async {
    fixture.mode = 'raw fixed scale';
    final review = await initial();
    final another = await initial(label: 'Second proposal');
    expect(review.key, 'new-scale');
    expect(review.label, 'New scale');
    expect(review.expectedVersion, 0);
    expect(review.bands, [
      (minimumPercent: '99.99', gradeLabel: 'High'),
      (minimumPercent: '0.1', gradeLabel: 'Middle'),
      (minimumPercent: '0', gradeLabel: 'Base'),
    ]);
    expect(scans(), 0);
    expect(posts(), 0);
    final before = fixture.requests.length;
    expect(await confirm(review, checked: false), StaffGradeScaleVersionOutcome.notSent);
    expect(fixture.requests.length, before);
    expect(await confirm(review), StaffGradeScaleVersionOutcome.recorded);
    final request = fixture.requests.singleWhere((r) => r.method == 'POST');
    expect(request.data, '{"key":"new-scale","label":"New scale","expectedVersion":0,'
      '"bands":[{"minimumPercent":99.99,"gradeLabel":"High"},'
      '{"minimumPercent":0.1,"gradeLabel":"Middle"},{"minimumPercent":0,"gradeLabel":"Base"}]}');
    expect(posts(), 1);
    expect(points(), 1);
    expect(scans(), 0);
    expect(await confirm(another), StaffGradeScaleVersionOutcome.notSent);
    expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
    expect(posts(), 1);
  });

  test('initial key grammar, explicit descending order, coverage and exact decimals only',
      () async {
    for (final key in [' New-scale', '1scale', 'Upper', 'a' * 41]) {
      await expectLater(initial(key: key), throwsA(isA<DirectoryFailure>()));
    }
    for (final label in ['', 'a' * 101, 'Bad\u2028\u0000']) {
      await expectLater(initial(label: label), throwsA(isA<DirectoryFailure>()));
    }
    for (final value in ['01', '-0', '0.001', '1e2', '100.01', ' 20', 'NaN', '1.']) {
      await expectLater(initial(bands: [
        (minimumPercent: value, gradeLabel: 'High'), _bands.last,
      ]), throwsA(isA<DirectoryFailure>()));
    }
    for (final bands in [
      <StaffGradeScaleProposedBand>[],
      _bands.reversed.toList(),
      _bands.take(2).toList(),
      [(minimumPercent: '1', gradeLabel: 'base'), _bands.last],
      [(minimumPercent: '0.00', gradeLabel: 'Zero'), _bands.last],
      [(minimumPercent: '1', gradeLabel: 'Invisible\u200b'), _bands.last],
    ]) {
      await expectLater(initial(bands: bands), throwsA(isA<DirectoryFailure>()));
    }
    expect(fixture.requests, isEmpty);
  });

  test('existing exact version basis is freshly reviewed and rechecked before CAS',
      () async {
    final review = await next();
    expect(review.expectedVersion, 2);
    expect(review.key, 'known-scale');
    expect(posts(), 0);
    expect(fixture.requests.where((r) => r.path == _oldPoint), hasLength(1));
    expect(await confirm(review), StaffGradeScaleVersionOutcome.recorded);
    expect(fixture.requests.where((r) => r.path == _oldPoint), hasLength(2));
    final body = jsonDecode(fixture.requests.singleWhere((r) => r.method == 'POST').data as String);
    expect(body['expectedVersion'], 2);
    expect(body['key'], 'known-scale');
    expect(points(), 1);
    expect(scans(), 0);
  });

  test('stale selected immutable basis or another school object cannot send',
      () async {
    final other = SchoolMembership.fromJson({...allowedSchool, 'permissions': ['exams.manage']});
    await expectLater(next(member: other), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests, isEmpty);
    final review = await next();
    fixture.driftedBasis = true;
    expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
    expect(posts(), 0);
    expect(points(), 0);
    expect(scans(), 0);
  });

  test('initial review does not assert absence; native CAS conflict remains uncertain',
      () async {
    final review = await initial(key: 'known-scale');
    fixture.postStatus = 409;
    expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
    expect(review.mayCheck, isFalse);
    final before = fixture.requests.length;
    await expectLater(initial(key: 'known-scale'), throwsA(isA<DirectoryFailure>()));
    expect(await check(review), StaffGradeScaleVersionOutcome.uncertain);
    expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
    expect(fixture.requests.length, before);
    expect(posts(), 1);
    expect(points(), 0);
    expect(scans(), 0);
  });

  for (final status in [200, 401, 503]) {
    test('non-201 status $status never establishes receipt identity or retries', () async {
      final review = await initial();
      fixture.postStatus = status;
      expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
      expect(review.mayCheck, isFalse);
      expect(await check(review), StaffGradeScaleVersionOutcome.uncertain);
      expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
      expect(posts(), 1);
      expect(points(), 0);
      expect(scans(), 0);
    });
  }

  test('grant revoked after trusted receipt stops before point and allows GET recovery', () async {
    final review = await initial();
    fixture.revokeAfterPost = true;
    expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
    expect(review.mayCheck, isTrue);
    expect(points(), 0);
    fixture.revokeAfterPost = false;
    fixture.revoked = false;
    expect(await check(review), StaffGradeScaleVersionOutcome.observed);
    expect(posts(), 1);
    expect(points(), 1);
    expect(scans(), 0);
  });

  test('current effective exams.manage and exact membership needed before send', () async {
    final review = await initial();
    fixture.allowed = false;
    expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
    fixture.allowed = true;
    fixture.driftedMember = true;
    expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
    expect(posts(), 0);
    expect(points(), 0);
  });

  for (final mode in ['wrong receipt key', 'wrong receipt version', 'wrong receipt label',
      'wrong receipt id', 'receipt surplus', 'wrong receipt band', 'unprivate receipt',
      'ranged receipt']) {
    test('untrusted receipt $mode cannot authorize any point, scan or resend', () async {
      final review = await initial();
      fixture.mode = mode;
      expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
      expect(review.mayCheck, isFalse);
      expect(await check(review), StaffGradeScaleVersionOutcome.uncertain);
      expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
      expect(posts(), 1);
      expect(points(), 0);
      expect(scans(), 0);
    });
  }

  test('existing version cannot reuse prior UUID as new receipt', () async {
    final review = await next();
    fixture.mode = 'old receipt id';
    expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
    expect(review.mayCheck, isFalse);
    expect(points(), 0);
    expect(posts(), 1);
  });

  for (final mode in ['different point id', 'different point version', 'different point bands']) {
    test('valid contradictory immutable readback $mode latches permanently', () async {
      final review = await initial();
      fixture.mode = mode;
      expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
      expect(review.mayCheck, isFalse);
      fixture.mode = 'good';
      final before = fixture.requests.length;
      expect(await check(review), StaffGradeScaleVersionOutcome.uncertain);
      expect(fixture.requests.length, before);
      expect(posts(), 1);
      expect(points(), 1);
    });
  }

  for (final mode in ['unprivate point', 'ranged point', 'raw duplicate property',
      'raw scientific decimal']) {
    test('invalid exact point $mode permits known-ID GET observation only', () async {
      final review = await initial();
      fixture.mode = mode;
      expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
      expect(review.mayCheck, isTrue);
      fixture.mode = 'good';
      expect(await check(review), StaffGradeScaleVersionOutcome.observed);
      expect(review.mayCheck, isFalse);
      expect(await confirm(review), StaffGradeScaleVersionOutcome.notSent);
      expect(posts(), 1);
      expect(points(), 2);
      expect(scans(), 0);
    });
  }

  test('post-current grant loss and later recovery use only a trusted known ID', () async {
    final review = await initial();
    fixture.revokeAfterPoint = true;
    expect(await confirm(review), StaffGradeScaleVersionOutcome.uncertain);
    expect(review.mayCheck, isTrue);
    fixture.revokeAfterPoint = false;
    fixture.revoked = false;
    expect(await check(review), StaffGradeScaleVersionOutcome.observed);
    expect(posts(), 1);
    expect(points(), 2);
    expect(scans(), 0);
  });

  test('raw relock cancels outstanding post, scrubs owned proposal and prevents resend',
      () async {
    final review = await initial();
    final gate = Completer<void>();
    fixture.heldPost = gate;
    final pending = confirm(review);
    for (var attempt = 0; attempt < 100 && fixture.pendingPost == null; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(fixture.pendingPost, isNotNull);
    final epoch = session.suspendProtectedReads();
    expect(review.key, isNull);
    expect(review.bands, isEmpty);
    expect(fixture.pendingPost?.cancelToken?.isCancelled, isTrue);
    gate.complete();
    expect(await pending, StaffGradeScaleVersionOutcome.uncertain);
    expect(review.mayCheck, isFalse);
    await session.resumeProtectedReads(epoch, revalidate: false);
    await expectLater(initial(), throwsA(isA<DirectoryFailure>()));
    expect(posts(), 1);
    expect(points(), 0);
    expect(scans(), 0);
  });

  test('same-generation bearer rotation invalidates obsolete selected scale before review traffic', () async {
    final lease = await session.access();
    final generation = session.generation;
    await session.access(rejected: lease);
    expect(session.generation, generation);
    await expectLater(next(), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests, isEmpty);
    selected = (await directory.staffGradeScales(school, cancel: CancelToken())).rows.single;
    fixture.requests.clear();
    final fresh = await next();
    expect(fresh.expectedVersion, 2);
    expect(posts(), 0);
    expect(scans(), 0);
    expect(fixture.requests.where((r) => r.path == _oldPoint), hasLength(1));
  });

  test('bearer rotation while exact selected basis awaits cannot produce a creation proposal', () async {
    final lease = await session.access();
    final gate = Completer<void>();
    fixture.heldOldPoint = gate;
    final pending = next();
    final denied = expectLater(pending, throwsA(isA<DirectoryFailure>()));
    for (var attempt = 0; attempt < 100 && fixture.pendingOldPoint == null; attempt++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(fixture.pendingOldPoint, isNotNull);
    try {
      await session.access(rejected: lease);
    } finally {
      gate.complete();
    }
    await denied;
    expect(posts(), 0);
    expect(points(), 0);
    expect(scans(), 0);
    final before = fixture.requests.length;
    await expectLater(next(), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests.length, before);
  });
}
