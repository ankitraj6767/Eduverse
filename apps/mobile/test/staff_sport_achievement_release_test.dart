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
import 'package:material_ui/material_ui.dart' show FilledButton, Scrollable;

import 'workspace_directory_test.dart' show allowedSchool, restrictedSchool, schoolId, student;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _base = '/api/v1/schools/$schoolId';
const _award = '1a0a1000-1200-4000-8000-000000000002';
const _notSport = '1a0a1000-1200-4000-8000-000000000001';
const _otherStudent = {
  'id': '1a0a1000-1200-4000-8000-000000000005',
  'studentNumber': 'C-43',
  'displayName': 'Second fictional learner',
};
final _path = '$_base/students/${student['id']}/recognition';

class _RecognitionAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  Iterable<RequestOptions> get writes => requests.where((row) => row.method == 'PUT');
  bool granted = true;
  bool capability = true;
  bool canRelease = true;
  bool released = false;
  bool partial = false;
  bool unconfirmed = false;
  bool detailForeign = false;
  bool duplicateReceiptField = false;
  Completer<void>? writeEntered;
  Completer<void>? finishWrite;

  Map<String, Object?> row(String id, String kind) => {
    'id': id,
    'kind': kind,
    'title': kind == 'SPORT' ? 'Relay teamwork recognition' : 'Science recognition',
    'academicYearLabel': 'Fictional academic year',
    'classLabel': 'Fictional Grade One',
    'section': 'A',
    'recordedOn': '2026-11-24',
    'releasedOn': released ? '2026-11-26' : null,
    'state': released ? 'RELEASED' : 'APPROVED',
    'revision': released ? 2 : 1,
  };

  ResponseBody reply(Object? data, {int status = 200, bool ranged = false}) =>
      ResponseBody.fromString(jsonEncode(data), status, headers: {
        'content-type': ['application/json'],
        'cache-control': ['no-store'],
        if (ranged) 'content-range': ['bytes 0-1/99'],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions request, Stream<Uint8List>? data,
      Future<void>? cancelFuture) async {
    requests.add(request);
    final path = request.path;
    if (path == '/api/v1/me/schools') {
      return reply([
        {
          ...allowedSchool,
          'permissions': [
            'students.read', 'recognition.records.read',
            if (granted) 'recognition.publish',
          ],
        },
        restrictedSchool,
      ]);
    }
    if (path == '$_base/recognition/capabilities') {
      return reply({
        'canRead': true, 'canDraft': false, 'canReview': false,
        'canPublish': capability, 'schoolToday': '2026-11-26',
        'titleGuidance': 'Use a positive title without sensitive details.',
      });
    }
    if (path == '$_base/students') return reply([student, _otherStudent]);
    if (path == _path) {
      return reply([row(_notSport, 'ACADEMIC'), row(_award, 'SPORT')]);
    }
    if (path == '$_path/$_award') {
      return reply(row(detailForeign ? _notSport : _award, 'SPORT'), ranged: partial);
    }
    if (path == '$_path/$_award/actions') {
      return reply({
        'canApprove': false, 'canDecline': false, 'canRelease': canRelease,
        'canWithdraw': false,
      });
    }
    if (path == '$_path/$_award/state' && request.method == 'PUT') {
      writeEntered?.complete();
      await finishWrite?.future;
      if (unconfirmed) {
        throw DioException.connectionError(
          requestOptions: request, reason: 'Synthetic interrupted response',
        );
      }
      if (duplicateReceiptField) {
        return ResponseBody.fromString(
          '{"id":"$_award","state":"RELEASED","revision":2,"revision":2}',
          200,
          headers: {
            'content-type': ['application/json'],
            'cache-control': ['no-store'],
          },
        );
      }
      released = true;
      return reply({'id': _award, 'state': 'RELEASED', 'revision': 2});
    }
    throw StateError('Unexpected synthetic request: ${request.method} $path');
  }

  @override
  void close({bool force = false}) {}
}

Matcher _issue(SportReleaseIssue issue) =>
    throwsA(isA<SportReleaseFailure>().having((error) => error.issue, 'issue', issue));

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late _RecognitionAdapter adapter;
  late SchoolMembership school;
  late SchoolMembership foreign;

  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    await session.restore();
    await session.signIn();
    adapter = _RecognitionAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))..httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    final schools = await directory.memberships();
    school = schools.first;
    foreign = schools.last;
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<(StaffSportStudent, StaffSportChoice)> choose() async {
    final page = await directory.staffSportStudents(school, cancel: CancelToken());
    final selected = page.students.first;
    final awards = await directory.staffApprovedSportAwards(
      school, selected, cancel: CancelToken(),
    );
    expect(awards.awards.single.title, 'Relay teamwork recognition');
    return (selected, awards.awards.single);
  }

  test('only the selected approved SPORT gets one exact private release request', () async {
    final (person, choice) = await choose();
    final reviewed = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    expect(reviewed.state, ReviewedSportState.approved);
    expect(reviewed.canRelease, isTrue);
    expect(adapter.writes, isEmpty);
    await directory.releaseReviewedSportAward(school, person, reviewed, cancel: CancelToken());
    final write = adapter.writes.single;
    expect(write.path, '$_path/$_award/state');
    expect(write.data, {'state': 'RELEASED', 'expectedRevision': 1});
    expect(write.followRedirects, isFalse);
    expect(write.headers['Cache-Control'], 'no-store');
    expect(write.headers['Authorization'], 'Bearer access-initial');
    final confirmed = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    expect(confirmed.state, ReviewedSportState.released);
    expect(directory.canConfirmSportRelease(school, confirmed), isFalse);
    expect(adapter.writes, hasLength(1));
  });

  test('foreign school, different learner, denied actions and partial detail never offer release', () async {
    final (person, choice) = await choose();
    final beforeForeign = adapter.requests.length;
    await expectLater(directory.checkStaffSportAward(foreign, person, choice,
      cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests, hasLength(beforeForeign));
    final second = (await directory.staffSportStudents(school, cancel: CancelToken())).students.last;
    final beforeWrong = adapter.requests.length;
    await expectLater(directory.checkStaffSportAward(school, second, choice,
      cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests, hasLength(beforeWrong));
    adapter.canRelease = false;
    final blocked = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    expect(directory.canConfirmSportRelease(school, blocked), isFalse);
    adapter.partial = true;
    await expectLater(directory.checkStaffSportAward(school, person, choice,
      cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    adapter.partial = false;
    adapter.detailForeign = true;
    await expectLater(directory.checkStaffSportAward(school, person, choice,
      cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(adapter.writes, isEmpty);
  });

  test('revocation after review and before release causes no native write', () async {
    final (person, choice) = await choose();
    final reviewed = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    adapter.capability = false;
    await expectLater(directory.releaseReviewedSportAward(school, person, reviewed,
      cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    expect(adapter.writes, isEmpty);
  });

  test('uncertain release is a same-revision tombstone even after a fresh selection', () async {
    final (person, choice) = await choose();
    final reviewed = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    adapter.unconfirmed = true;
    await expectLater(directory.releaseReviewedSportAward(
      school, person, reviewed, cancel: CancelToken(),
    ), _issue(SportReleaseIssue.unconfirmed));
    final beforeChecks = adapter.requests.length;
    final (reopened, again) = await choose();
    final checked = await directory.checkStaffSportAward(
      school, reopened, again, cancel: CancelToken(),
    );
    expect(checked.state, ReviewedSportState.approved);
    expect(directory.canConfirmSportRelease(school, checked), isFalse);
    await expectLater(directory.releaseReviewedSportAward(
      school, reopened, checked, cancel: CancelToken(),
    ), _issue(SportReleaseIssue.alreadyAttempted));
    expect(adapter.requests.skip(beforeChecks).every((request) => request.method == 'GET'), isTrue);
    expect(adapter.writes, hasLength(1));
  });

  test('ambiguous 200 release acknowledgement is unconfirmed without retry', () async {
    final (person, choice) = await choose();
    final reviewed = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    adapter.duplicateReceiptField = true;
    await expectLater(
      directory.releaseReviewedSportAward(
        school, person, reviewed, cancel: CancelToken(),
      ),
      _issue(SportReleaseIssue.unconfirmed),
    );
    expect(directory.canConfirmSportRelease(school, reviewed), isFalse);

    final current = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    expect(current.state, ReviewedSportState.approved);
    await expectLater(
      directory.releaseReviewedSportAward(
        school, person, current, cancel: CancelToken(),
      ),
      _issue(SportReleaseIssue.alreadyAttempted),
    );
    expect(adapter.writes, hasLength(1));
  });

  test('a former session selection stays closed after signing in again', () async {
    final (person, choice) = await choose();
    await session.signOut();
    await session.signIn();
    final before = adapter.requests.length;
    await expectLater(directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    ), throwsA(isA<DirectoryFailure>()));
    expect(adapter.requests, hasLength(before));
    expect(adapter.writes, isEmpty);
  });

  test('permission revoked during a held accepted reply suppresses local confirmation', () async {
    final (person, choice) = await choose();
    final reviewed = await directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    );
    adapter.writeEntered = Completer<void>();
    adapter.finishWrite = Completer<void>();
    final pending = expectLater(directory.releaseReviewedSportAward(
      school, person, reviewed, cancel: CancelToken(),
    ), _issue(SportReleaseIssue.unconfirmed));
    await adapter.writeEntered!.future;
    adapter.granted = false;
    adapter.finishWrite!.complete();
    await pending;
    expect(adapter.writes, hasLength(1));
    expect(adapter.released, isTrue);
    await expectLater(directory.checkStaffSportAward(
      school, person, choice, cancel: CancelToken(),
    ), throwsA(isA<DirectoryFailure>()));
  });

  testWidgets('ordinary staff route checks exact sport before one confirmed release',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    expect(adapter.requests.any((request) => request.path.contains('/recognition')), isFalse);
    final tile = find.text('Release a sports achievement');
    await tester.scrollUntilVisible(
      tile, 250, scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Example Student'), findsOneWidget);
    expect(adapter.requests.any((request) => request.path == _path), isFalse);
    await tester.tap(find.text('Example Student'));
    await tester.pumpAndSettle();
    expect(find.text('Science recognition'), findsNothing);
    await tester.tap(find.text('Relay teamwork recognition'));
    await tester.pumpAndSettle();
    expect(find.text('Current status: approved, not released'), findsOneWidget);
    final release = find.widgetWithText(FilledButton, 'Release sports achievement');
    await tester.scrollUntilVisible(
      release, 140, scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<FilledButton>(release).onPressed, isNull);
    expect(adapter.writes, isEmpty);
    final confirm = find.text('I reviewed this exact learner and achievement.');
    await tester.scrollUntilVisible(
      confirm, -100, scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      release, 140, scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(release);
    await tester.pumpAndSettle();
    expect(find.text('Released privately in Eduverse. No external notification was sent.'),
        findsOneWidget);
    expect(adapter.writes, hasLength(1));
    await tester.tap(find.text('Check this achievement'));
    await tester.pumpAndSettle();
    expect(find.text('Current status: released privately'), findsOneWidget);
    expect(release, findsNothing);
    expect(adapter.writes, hasLength(1));
  });
}
