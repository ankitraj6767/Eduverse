import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'workspace_directory_test.dart' show allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _membership = '/api/v1/me/schools';
const _root = '/api/v1/schools/$schoolId/helpdesk';
const _base = '$_root/categories';
const _caps = '$_root/capabilities';
const _id = 'dc72a4ad-2d28-415f-8d2a-000000000001';
const _point = '$_base/$_id';
const _code = 'PRINT_1', _label = 'सहायता';
const _manager = 'helpdesk.categories.manage';

class _HelpdeskCreationFixture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool granted = true, enabled = true, duplicate = false, drifted = false;
  bool revokeAfterPost = false;
  int postStatus = 201, pointStatus = 200;
  String? postFault, pointFault;
  Map<String, Object?>? saved;
  String? rawPost, rawPoint;
  String expectedCode = _code, expectedLabel = _label;
  Completer<void>? heldPost, heldPoint;
  RequestOptions? pendingPost, pendingPoint;

  ResponseBody reply(Object? value, {int status = 200, String? fault, String? raw}) =>
      ResponseBody.fromString(raw ?? jsonEncode(value), status, headers: {
        'content-type': [fault == 'media' ? 'text/html' : 'application/json; charset=utf-8'],
        'cache-control': fault == 'cache' ? ['no-store', 'no-store'] : [fault == 'public' ? 'public' : 'no-store'],
        if (fault == 'age') 'age': ['1'],
        if (fault == 'length') 'content-length': ['1'],
        if (fault == 'encoding') 'content-encoding': ['br'],
        if (fault == 'range') 'content-range': ['bytes 0-8/9'],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(request);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.followRedirects, isFalse);
    expect(request.queryParameters, isEmpty);
    if (request.path == _membership) {
      expect(request.method, 'GET');
      expect(request.data, isNull);
      final member = {
        ...allowedSchool,
        if (drifted) 'displayName': 'Changed school',
        'permissions': [if (granted) _manager else 'helpdesk.queue.manage'],
      };
      return reply([member, if (duplicate) member]);
    }
    if (request.path == _caps) {
      expect(request.method, 'GET');
      return reply({'canRead': false, 'canManage': false, 'canConfigure': enabled});
    }
    if (request.path == _base && request.method == 'POST') {
      expect(request.data, {'code': expectedCode, 'label': expectedLabel});
      pendingPost = request;
      saved = {'id': _id, 'code': expectedCode, 'label': expectedLabel, 'enabled': true, 'revision': 0};
      await heldPost?.future;
      if (revokeAfterPost) granted = false;
      final receipt = {
        ...saved!,
        if (postFault == 'id') 'id': 'dc72a4ad-2d28-115f-8d2a-000000000001',
        if (postFault == 'code') 'code': 'OTHER',
        if (postFault == 'label') 'label': 'Wrong label',
        if (postFault == 'state') 'enabled': false,
        if (postFault == 'revision') 'revision': 1,
        if (postFault == 'extra') 'ticket': 'Not allowed',
      };
      return reply(receipt, status: postStatus, fault: postFault, raw: rawPost);
    }
    if (request.path == _point) {
      expect(request.method, 'GET');
      expect(request.data, isNull);
      pendingPoint = request;
      await heldPoint?.future;
      final point = {
        ...saved!,
        if (pointFault == 'label') 'label': 'Wrong label',
        if (pointFault == 'state') 'enabled': false,
        if (pointFault == 'revision') 'revision': 1,
        if (pointFault == 'id') 'id': 'dc72a4ad-2d28-415f-8d2a-000000000002',
      };
      return reply(point, status: pointStatus, fault: pointFault, raw: rawPoint);
    }
    fail('Unexpected helpdesk request: ${request.method} ${request.path}');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _HelpdeskCreationFixture fixture;
  late SchoolMembership school;

  setUp(() async {
    session = WorkspaceSession(
      FakeAuth()..onRefresh = (_) => issued('helpdesk-rotated', expires: 600),
      MemoryVault(), now: () => now,
    );
    await session.restore();
    await session.signIn();
    fixture = _HelpdeskCreationFixture();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
    school = SchoolMembership.fromJson({...allowedSchool, 'permissions': [_manager]});
  });

  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<ReviewedHelpdeskCategoryCreation> review({
    String code = ' print_1 ', String label = ' $_label ',
    SchoolMembership? member,
  }) => directory.reviewHelpdeskCategoryCreation(
    member ?? school, code, label, cancel: CancelToken(),
  );
  Future<HelpdeskCategoryCreationOutcome> confirm(ReviewedHelpdeskCategoryCreation value,
      {bool checked = true}) => directory.confirmHelpdeskCategoryCreation(
    school, value, confirmed: checked, cancel: CancelToken(),
  );
  Future<HelpdeskCategoryCreationOutcome> check(ReviewedHelpdeskCategoryCreation value) =>
      directory.checkHelpdeskCategoryCreation(school, value, cancel: CancelToken());
  int posts() => fixture.requests.where((r) => r.method == 'POST').length;
  int points() => fixture.requests.where((r) => r.path == _point).length;

  test('native raw bounds, Java strip, labels preserve well-formed Unicode without NFC', () {
    expect(reviewHelpdeskCategoryCreationText('\u3000print_1\t', ' $_label '),
      (code: _code, label: _label));
    expect(reviewHelpdeskCategoryCreationText('a-9', ' Cafe\u0301 '),
      (code: 'A-9', label: 'Cafe\u0301'));
    expect(reviewHelpdeskCategoryCreationText('A', 'B\u00a0'),
      (code: 'A', label: 'B\u00a0'));
    for (final code in ['', 'A/B', '-A', 'ß', 'A\nB', 'a' * 33, 'a' * 32 + ' ']) {
      expect(reviewHelpdeskCategoryCreationText(code, _label), isNull);
    }
    for (final label in ['', '   ', 'a\n', '\tA', 'A\u0080B',
        String.fromCharCode(0xd800), 'a' * 121, 'a' * 120 + ' ']) {
      expect(reviewHelpdeskCategoryCreationText(_code, label), isNull);
    }
  });

  test('manager alone requires confirmation, exact private 201 and known-ID point, no list or retry', () async {
    final r = await review(), competing = await review(code: 'PRINT_1');
    expect(r.text, (code: _code, label: _label));
    expect(posts(), 0);
    final before = fixture.requests.length;
    expect(await confirm(r, checked: false), HelpdeskCategoryCreationOutcome.notSent);
    expect(fixture.requests.length, before);
    expect(await confirm(r), HelpdeskCategoryCreationOutcome.recorded);
    expect(r.text, isNull);
    expect(posts(), 1);
    expect(points(), 1);
    expect(fixture.requests.skip(before).map((r) => r.path),
      [_membership, _caps, _membership, _base, _membership, _caps, _membership,
       _point, _membership, _caps, _membership]);
    final after = fixture.requests.length;
    expect(await confirm(competing), HelpdeskCategoryCreationOutcome.notSent);
    expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
    expect(await check(r), HelpdeskCategoryCreationOutcome.uncertain);
    await expectLater(review(code: 'print_1'), failure(DirectoryFailureKind.forbidden));
    expect(fixture.requests.length, after);
    fixture.expectedCode = 'OTHER';
    final next = await review(code: 'other');
    expect(await confirm(next), HelpdeskCategoryCreationOutcome.recorded);
    expect(posts(), 2);
  });

  test('queue management, duplicate/drifted membership or disabled capability cannot create', () async {
    final wrong = SchoolMembership.fromJson({...allowedSchool, 'permissions': ['helpdesk.queue.manage']});
    await expectLater(review(member: wrong), failure(DirectoryFailureKind.forbidden));
    expect(fixture.requests, isEmpty);
    final r = await review();
    fixture.duplicate = true;
    expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
    fixture.duplicate = false;
    fixture.drifted = true;
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
    fixture.drifted = false;
    fixture.granted = false;
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
    fixture.granted = true;
    fixture.enabled = false;
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
    expect(posts(), 0);
    expect(points(), 0);
  });

  for (final status in [200, 409, 401, 503]) {
    test('non-201 $status cannot establish known locator or resend', () async {
      final r = await review();
      fixture.postStatus = status;
      expect(await confirm(r), HelpdeskCategoryCreationOutcome.uncertain);
      expect(r.mayCheck, isFalse);
      expect(r.text, isNull);
      final before = fixture.requests.length;
      expect(await check(r), HelpdeskCategoryCreationOutcome.uncertain);
      expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
      await expectLater(review(), failure(DirectoryFailureKind.forbidden));
      expect(fixture.requests.length, before);
      expect(posts(), 1);
      expect(points(), 0);
    });
  }

  for (final fault in ['id', 'code', 'label', 'state', 'revision', 'extra',
      'media', 'public', 'cache', 'age', 'length', 'encoding', 'range', 'duplicate', 'trailing', 'exponent']) {
    test('invalid private 201 $fault never produces a known locator or retry', () async {
      final r = await review();
      fixture.postFault = fault;
      final row = {'id': _id, 'code': _code, 'label': _label, 'enabled': true, 'revision': 0};
      final raw = jsonEncode(row);
      fixture.rawPost = switch (fault) {
        'duplicate' => raw.replaceFirst('"revision":0', '"revision":0,"revision":0'),
        'trailing' => '$raw {}',
        'exponent' => raw.replaceFirst('"revision":0', '"revision":0e0'),
        _ => null,
      };
      expect(await confirm(r), HelpdeskCategoryCreationOutcome.uncertain);
      expect(r.mayCheck, isFalse);
      final before = fixture.requests.length;
      expect(await check(r), HelpdeskCategoryCreationOutcome.uncertain);
      expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
      await expectLater(review(), failure(DirectoryFailureKind.forbidden));
      expect(fixture.requests.length, before);
      expect(posts(), 1);
      expect(points(), 0);
    });
  }

  test('unavailable point permits exact known-ID observation only, never another POST', () async {
    final r = await review();
    fixture.pointStatus = 503;
    expect(await confirm(r), HelpdeskCategoryCreationOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    fixture.pointStatus = 200;
    final before = fixture.requests.length;
    expect(await check(r), HelpdeskCategoryCreationOutcome.observed);
    expect(fixture.requests.skip(before).every((r) => r.method == 'GET'), isTrue);
    expect(posts(), 1);
    expect(points(), 2);
    expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
    expect(await check(r), HelpdeskCategoryCreationOutcome.uncertain);
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
  });

  for (final fault in ['label', 'state', 'revision', 'id']) {
    test('authenticated contradictory exact point $fault permanently latches uncertainty', () async {
      final r = await review();
      fixture.pointFault = fault;
      expect(await confirm(r), HelpdeskCategoryCreationOutcome.uncertain);
      expect(r.mayCheck, isFalse);
      final before = fixture.requests.length;
      fixture.pointFault = null;
      expect(await check(r), HelpdeskCategoryCreationOutcome.uncertain);
      expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
      expect(fixture.requests.length, before);
      expect(posts(), 1);
      expect(points(), 1);
    });
  }

  test('late grant loss before known point prevents disclosure, later exact recovery needs fresh authority', () async {
    final r = await review();
    fixture.revokeAfterPost = true;
    expect(await confirm(r), HelpdeskCategoryCreationOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    expect(points(), 0);
    expect(await check(r), HelpdeskCategoryCreationOutcome.uncertain);
    expect(points(), 0);
    fixture.granted = true;
    expect(await check(r), HelpdeskCategoryCreationOutcome.observed);
    expect(posts(), 1);
    expect(points(), 1);
  });

  test('held POST and same-generation bearer rotation cancel transport and erase proposal', () async {
    final r = await review(), competing = await review(), lease = await session.access();
    final gate = Completer<void>();
    fixture.heldPost = gate;
    final pending = confirm(r);
    for (var i = 0; i < 100 && fixture.pendingPost == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(fixture.pendingPost, isNotNull);
    try {
      final before = fixture.requests.length;
      expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
      expect(await confirm(competing), HelpdeskCategoryCreationOutcome.notSent);
      expect(fixture.requests.length, before);
      final generation = session.generation;
      await session.access(rejected: lease);
      expect(session.generation, generation);
      expect(r.text, isNull);
      expect(competing.text, isNull);
      expect(fixture.pendingPost?.cancelToken?.isCancelled, isTrue);
    } finally {
      gate.complete();
    }
    expect(await pending, HelpdeskCategoryCreationOutcome.uncertain);
    expect(posts(), 1);
    expect(points(), 0);
    expect(await check(r), HelpdeskCategoryCreationOutcome.uncertain);
  });

  test('protected-read relock erases a reviewed proposal before any dispatch', () async {
    final r = await review(), before = fixture.requests.length;
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(r.text, isNull);
    expect(await confirm(r), HelpdeskCategoryCreationOutcome.notSent);
    expect(fixture.requests.length, before);
    expect(posts(), 0);
  });
}
