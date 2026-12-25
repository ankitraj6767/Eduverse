import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/announcements';
const _cap = '$_root/capabilities';
const _membership = '/api/v1/me/schools';
const _id = 'a1950000-0000-4000-8000-000000000001';
const _point = '$_root/$_id';
const _title = 'Synthetic school notice';
const _body = 'Synthetic first line\nSynthetic second line';

class _NoticeFixture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool manage = true, moduleManager = true, enabled = true;
  bool schoolWide = true, lateLoss = false, latePointLoss = false;
  bool changedName = false, duplicatedMembership = false;
  int postStatus = 201;
  String mode = 'good';
  String token = 'Bearer access-initial';
  Completer<void>? hold;
  RequestOptions? pendingPost;

  ResponseBody reply(Object? value, {int status = 200, bool raw = false,
      bool private = true, bool range = false}) => ResponseBody.fromString(
    raw ? value as String : jsonEncode(value), status, headers: {
      'content-type': ['application/json; charset=utf-8'],
      'cache-control': [private ? 'no-store' : 'public'],
      if (range) 'content-range': ['bytes 0-10/20'],
    });

  Map<String, Object?> get row => {
    'id': _id, 'yearId': null, 'classId': null, 'title': _title,
    'body': _body, 'state': 'DRAFT', 'revision': 0, 'publishedAt': null,
  };

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    requests.add(request);
    expect(request.headers['Authorization'], token);
    expect(request.headers['Cache-Control'], 'no-store');
    expect(request.followRedirects, isFalse);
    expect(request.queryParameters, isEmpty);
    if (request.path == _membership) {
      expect(request.method, 'GET');
      final member = {
        ...allowedSchool,
        if (changedName) 'displayName': 'Changed school',
        'permissions': [
          if (manage) 'announcements.manage',
          if (moduleManager) 'schools.modules.manage',
          'announcements.read',
        ],
      };
      return reply([member, if (duplicatedMembership) member]);
    }
    if (request.path == _cap) {
      expect(request.method, 'GET');
      if (!enabled) {
        return reply(null, status: 403);
      }
      return reply({'canRead': true, 'canManage': manage, 'schoolWideManage': schoolWide});
    }
    if (request.path == _root && request.method == 'POST') {
      expect(request.data, {'yearId': null, 'classId': null, 'title': _title, 'body': _body});
      pendingPost = request;
      await hold?.future;
      if (lateLoss) {
        manage = false;
      }
      final receipt = {
        ...row,
        if (mode == 'wrong id') 'id': 'a1950000-0000-1000-8000-000000000001',
        if (mode == 'wrong title') 'title': 'Other notice',
        if (mode == 'wrong body') 'body': 'Other body',
        if (mode == 'class scope') 'classId': _id,
        if (mode == 'year scope') 'yearId': _id,
        if (mode == 'wrong revision') 'revision': 1,
        if (mode == 'published receipt') 'publishedAt': '2032-01-01T00:00:00Z',
        if (mode == 'published receipt') 'state': 'PUBLISHED',
        if (mode == 'extra receipt') 'delivery': 'sent',
      };
      return reply(receipt, status: postStatus, private: mode != 'unprivate receipt',
        range: mode == 'ranged receipt');
    }
    if (request.path == _point) {
      expect(request.method, 'GET');
      if (latePointLoss) {
        manage = false;
      }
      final point = {
        ...row,
        if (mode == 'point different text') 'title': 'Changed title',
        if (mode == 'point different revision') 'revision': 1,
        if (mode == 'point published') 'publishedAt': '2032-01-01T00:00:00Z',
        if (mode == 'point published') 'state': 'PUBLISHED',
        if (mode == 'point published') 'revision': 1,
      };
      if (mode == 'duplicate point') {
        return reply(jsonEncode(point).replaceFirst('"revision":0', '"revision":0,"revision":0'),
          raw: true);
      }
      return reply(point, private: mode != 'unprivate point', range: mode == 'ranged point');
    }
    fail('Unexpected school-wide draft creation request: ${request.method} ${request.path}');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _NoticeFixture fixture;
  late SchoolMembership school;

  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    await session.restore();
    await session.signIn();
    fixture = _NoticeFixture();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))..httpClientAdapter = fixture;
    directory = SchoolDirectory(dio, session);
    school = (await directory.memberships()).single;
    fixture.requests.clear();
  });
  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<ReviewedSchoolNoticeCreation> review({String title = ' $_title ',
      String body = ' $_body ', SchoolMembership? member, CancelToken? cancel}) =>
      directory.reviewSchoolNoticeCreation(member ?? school, title, body,
        cancel: cancel ?? CancelToken());
  Future<SchoolNoticeCreationOutcome> confirm(ReviewedSchoolNoticeCreation selected,
      {bool checked = true}) =>
      directory.confirmSchoolNoticeCreation(school, selected, confirmed: checked, cancel: CancelToken());
  Future<SchoolNoticeCreationOutcome> check(ReviewedSchoolNoticeCreation selected) =>
      directory.checkSchoolNoticeCreation(school, selected, cancel: CancelToken());
  int posts() => fixture.requests.where((r) => r.method == 'POST').length;
  int points() => fixture.requests.where((r) => r.path == _point).length;

  test('one explicit school-wide draft with exact private receipt and known point', () async {
    final selected = await review(title: '\u3000$_title\t');
    final competitor = await review();
    expect(selected.text, (title: _title, body: _body));
    expect(posts(), 0);
    expect(points(), 0);
    final before = fixture.requests.length;
    expect(await confirm(selected, checked: false), SchoolNoticeCreationOutcome.notSent);
    expect(fixture.requests.length, before);
    expect(await confirm(selected), SchoolNoticeCreationOutcome.recorded);
    expect(posts(), 1);
    expect(points(), 1);
    expect(selected.verifiedDraft?.title, _title);
    expect(selected.verifiedDraft?.body, _body);
    expect(selected.mayCheck, isFalse);
    expect(await confirm(competitor), SchoolNoticeCreationOutcome.notSent);
    expect(await confirm(selected), SchoolNoticeCreationOutcome.notSent);
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    expect(posts(), 1);
    expect(points(), 1);
    expect(fixture.requests.where((r) => r.path != _membership &&
      r.path != _cap && r.path != _root && r.path != _point), isEmpty);
  });

  test('explicit native-compatible plain text bounds and normalization', () async {
    expect(reviewSchoolNoticeCreationText(' $_title ', '\u3000$_body '),
      (title: _title, body: _body));
    for (final title in ['', 'a' * 161, 'line\nline', 'bad\u0000', String.fromCharCode(0xd800)]) {
      await expectLater(review(title: title), throwsA(isA<DirectoryFailure>()));
    }
    for (final body in ['', 'a' * 8001, 'bad\u0000', String.fromCharCode(0xd800), '\u00a0']) {
      await expectLater(review(body: body), throwsA(isA<DirectoryFailure>()));
    }
    expect(fixture.requests, isEmpty);
  });

  test('literal two school-wide grants only, current module and membership proofs', () async {
    final reader = SchoolMembership.fromJson({...allowedSchool,
      'permissions': ['announcements.read', 'academics.manage']});
    await expectLater(review(member: reader), throwsA(isA<DirectoryFailure>()));
    expect(fixture.requests, isEmpty);
    fixture.manage = false;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    fixture.manage = true;
    fixture.moduleManager = false;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    fixture.moduleManager = true;
    fixture.schoolWide = false;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    fixture.schoolWide = true;
    fixture.enabled = false;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    fixture.enabled = true;
    fixture.duplicatedMembership = true;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    fixture.duplicatedMembership = false;
    fixture.changedName = true;
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    expect(posts(), 0);
    expect(points(), 0);
  });

  test('loss of current grant after review prevents dispatch', () async {
    final selected = await review();
    fixture.schoolWide = false;
    expect(await confirm(selected), SchoolNoticeCreationOutcome.notSent);
    expect(posts(), 0);
    expect(points(), 0);
  });

  for (final status in [200, 401, 409, 503]) {
    test('non-201 $status remains unknown, no locator scan or resend', () async {
      final selected = await review();
      fixture.postStatus = status;
      expect(await confirm(selected), SchoolNoticeCreationOutcome.uncertain);
      expect(selected.mayCheck, isFalse);
      expect(selected.verifiedDraft, isNull);
      final before = fixture.requests.length;
      await expectLater(review(), throwsA(isA<DirectoryFailure>()));
      expect(await check(selected), SchoolNoticeCreationOutcome.uncertain);
      expect(await confirm(selected), SchoolNoticeCreationOutcome.notSent);
      expect(fixture.requests.length, before);
      expect(posts(), 1);
      expect(points(), 0);
    });
  }

  for (final mode in ['wrong id', 'wrong title', 'wrong body', 'class scope', 'year scope',
      'wrong revision', 'published receipt', 'extra receipt', 'unprivate receipt', 'ranged receipt']) {
    test('untrusted receipt $mode cannot authorize known point or resend', () async {
      final selected = await review();
      fixture.mode = mode;
      expect(await confirm(selected), SchoolNoticeCreationOutcome.uncertain);
      expect(selected.mayCheck, isFalse);
      expect(selected.verifiedDraft, isNull);
      expect(await check(selected), SchoolNoticeCreationOutcome.uncertain);
      expect(await confirm(selected), SchoolNoticeCreationOutcome.notSent);
      expect(posts(), 1);
      expect(points(), 0);
    });
  }

  test('valid private receipt with late manager loss allows current known GET only', () async {
    final selected = await review();
    fixture.lateLoss = true;
    expect(await confirm(selected), SchoolNoticeCreationOutcome.uncertain);
    expect(selected.mayCheck, isTrue);
    expect(selected.verifiedDraft, isNull);
    expect(points(), 0);
    fixture.lateLoss = false;
    fixture.manage = true;
    expect(await check(selected), SchoolNoticeCreationOutcome.observed);
    expect(selected.verifiedDraft?.title, _title);
    expect(posts(), 1);
    expect(points(), 1);
  });

  for (final mode in ['point different text', 'point different revision', 'point published']) {
    test('contradictory private point $mode permanently latches', () async {
      final selected = await review();
      fixture.mode = mode;
      expect(await confirm(selected), SchoolNoticeCreationOutcome.uncertain);
      expect(selected.mayCheck, isFalse);
      expect(selected.verifiedDraft, isNull);
      fixture.mode = 'good';
      final before = fixture.requests.length;
      expect(await check(selected), SchoolNoticeCreationOutcome.uncertain);
      expect(fixture.requests.length, before);
      expect(posts(), 1);
      expect(points(), 1);
    });
  }

  for (final mode in ['duplicate point', 'unprivate point', 'ranged point']) {
    test('malformed point $mode can only recheck trusted known ID', () async {
      final selected = await review();
      fixture.mode = mode;
      expect(await confirm(selected), SchoolNoticeCreationOutcome.uncertain);
      expect(selected.mayCheck, isTrue);
      fixture.mode = 'good';
      expect(await check(selected), SchoolNoticeCreationOutcome.observed);
      expect(posts(), 1);
      expect(points(), 2);
      expect(await confirm(selected), SchoolNoticeCreationOutcome.notSent);
    });
  }

  test('late loss after point withholds receipt until current GET recovery', () async {
    final selected = await review();
    fixture.latePointLoss = true;
    expect(await confirm(selected), SchoolNoticeCreationOutcome.uncertain);
    expect(selected.verifiedDraft, isNull);
    expect(selected.mayCheck, isTrue);
    fixture.latePointLoss = false;
    fixture.manage = true;
    expect(await check(selected), SchoolNoticeCreationOutcome.observed);
    expect(posts(), 1);
    expect(points(), 2);
  });

  test('raw relock during attempted dispatch clears proposal, cancels and forbids same proposal retry', () async {
    final selected = await review(), competitor = await review();
    final gate = Completer<void>();
    fixture.hold = gate;
    final pending = confirm(selected);
    for (var i = 0; i < 100 && fixture.pendingPost == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(fixture.pendingPost, isNotNull);
    try {
      expect(await confirm(competitor), SchoolNoticeCreationOutcome.notSent);
      final epoch = session.suspendProtectedReads();
      expect(selected.text, isNull);
      expect(selected.verifiedDraft, isNull);
      expect(fixture.pendingPost?.cancelToken?.isCancelled, isTrue);
      gate.complete();
      expect(await pending, SchoolNoticeCreationOutcome.uncertain);
      await session.resumeProtectedReads(epoch, revalidate: false);
      await expectLater(review(), throwsA(isA<DirectoryFailure>()));
      expect(posts(), 1);
      expect(points(), 0);
    } finally {
      if (!gate.isCompleted) {
        gate.complete();
      }
    }
  });

  test('same-generation bearer rotation clears exact verified selection', () async {
    final selected = await review();
    expect(await confirm(selected), SchoolNoticeCreationOutcome.recorded);
    expect(selected.verifiedDraft?.title, _title);
    final generation = session.generation;
    await session.access(rejected: await session.access());
    fixture.token = 'Bearer access-refresh';
    expect(session.generation, generation);
    expect(selected.text, isNull);
    expect(selected.verifiedDraft, isNull);
    expect(selected.mayCheck, isFalse);
    expect(await confirm(selected), SchoolNoticeCreationOutcome.notSent);
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    expect(posts(), 1);
    expect(points(), 1);
  });
  test('explicit confirmed creation handoff independently rechecks the exact current private draft', () async {
    final lease = await session.access();
    await directory.verifySchoolNoticeCreationAccess(school, lease, cancel: CancelToken());
    expect(posts(), 0);
    expect(points(), 0);
    final selected = await review();
    expect(await confirm(selected), SchoolNoticeCreationOutcome.recorded);
    final handoff = await directory.openCreatedSchoolNoticeDraftForEdit(school, selected, cancel: CancelToken());
    expect(handoff.title, _title);
    expect(handoff.body, _body);
    expect(posts(), 1);
    expect(points(), 2);
    fixture.schoolWide = false;
    await expectLater(directory.openCreatedSchoolNoticeDraftForEdit(
      school, selected, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(posts(), 1);
    expect(points(), 2);
  });

  test('created draft handoff cannot revive changed or different current record', () async {
    final selected = await review();
    expect(await confirm(selected), SchoolNoticeCreationOutcome.recorded);
    fixture.mode = 'point different revision';
    await expectLater(directory.openCreatedSchoolNoticeDraftForEdit(
      school, selected, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(selected.verifiedDraft, isNull);
    fixture.mode = 'good';
    await expectLater(directory.openCreatedSchoolNoticeDraftForEdit(
      school, selected, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(posts(), 1);
    expect(points(), 2);
  });

}
