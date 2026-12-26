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
import 'package:material_ui/material_ui.dart' show SizedBox, TextField;

import 'assigned_classes_test.dart'
    show firstAssignment, membershipPath, myClassesPath;
import 'class_attendance_test.dart' show day28, day29;
import 'class_roster_test.dart' show firstRosterPath, studentAt;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _grant = 'class_activities.read';
const _record = 'class_activities.record';
final _recordingSchool = SchoolMembership.fromJson({
  ..._schoolJson,
  'permissions': [_grant, _record],
});
final _schoolJson = {
  ...allowedSchool,
  'permissions': [_grant],
};
final _logPath =
    '/api/v1/schools/$schoolId/academic-years/'
    '${firstAssignment['yearId']}/classes/${firstAssignment['classId']}'
    '/activity-log/$day28';

const _participationRead = 'class_activity_participation.read';
const _participationRecord = 'class_activity_participation.record';
final _participationSchool = SchoolMembership.fromJson({
  ..._schoolJson,
  'permissions': [_grant, 'students.read', _participationRead, _participationRecord],
});
final _markerPath = '$_logPath/ART/students/${studentAt(5)['id']}/participation';

class _ActivityAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool loseGrantAfterRead = false;
  bool participant = false, participantWrite = true, markerRecorded = false;
  bool markerLost = false, markerCommit = true, markerAllowed = true;
  bool rosterPresent = true;
  String? markerOverride;
  int markerPuts = 0;
  bool allowed = true;
  String body =
      '{"day":"$day28","timezone":"Asia/Kolkata","categories":["ART","STORY_TIME"]}';
  bool noStore = true;
  bool recorder = false;
  bool save = true;
  bool dropResponse = false;
  int writeStatus = 204;
  bool writeNoStore = true;
  String writeBody = '';
  String? submittedBody;
  void Function()? onActivityRead;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    if (participant && path == _markerPath) {
      if (!markerAllowed) return ResponseBody.fromString('{}', 403);
      if (options.method == 'PUT') {
        markerPuts++;
        submittedBody = data == null ? null : await utf8.decoder.bind(data).join();
        if (markerCommit) markerRecorded = true;
        if (markerLost) throw DioException(requestOptions: options, type: DioExceptionType.connectionError);
        return ResponseBody.fromString('', 204, headers: {'cache-control': ['no-store']});
      }
      return ResponseBody.fromString(markerOverride ?? jsonEncode({'recorded': markerRecorded}),
        200, headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
    }
    if (options.method == 'PUT' && path == '$_logPath/MUSIC') {
      submittedBody = data == null
          ? null
          : await utf8.decoder.bind(data).join();
      if (writeStatus == 204 && save) {
        body =
            '{"day":"$day28","timezone":"Asia/Kolkata","categories":["ART","MUSIC","STORY_TIME"]}';
      }
      if (dropResponse) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      return ResponseBody.fromString(
        writeBody,
        writeStatus,
        headers: {
          if (writeNoStore) 'cache-control': ['no-store'],
        },
      );
    }
    final (status, payload) = switch (path) {
      membershipPath => (
        200,
        jsonEncode([
          allowed
              ? {
                  ..._schoolJson,
                  if (recorder) 'permissions': [_grant, _record],
                  if (participant) 'permissions': [_grant, 'students.read', _participationRead,
                    if (participantWrite) _participationRecord],
                }
              : {
                  ...allowedSchool,
                  'permissions': ['class_activities.record'],
                },
        ]),
      ),
      myClassesPath => (200, jsonEncode([firstAssignment])),
      firstRosterPath when participant => (200, jsonEncode(rosterPresent ? [studentAt(5)] : [])),
      final path when path == _logPath => (200, body),
      _ => (404, '{}'),
    };
    if (path == _logPath) {
      if (loseGrantAfterRead) allowed = false;
      onActivityRead?.call();
    }
    return ResponseBody.fromString(
      payload,
      status,
      headers: {
        'content-type': ['application/json; charset=UTF-8'],
        if (noStore) 'cache-control': ['no-store'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _ActivityAdapter wire;
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_schoolJson);
  late DateTime clock;

  setUp(() async {
    wire = _ActivityAdapter();
    clock = now;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = wire;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  test(
    'reads only the requested civil day and confirms exact authority twice',
    () async {
      final assigned = (await directory.myClasses(school)).single;
      wire.requests.clear();
      final result = await directory.readAssignedClassActivity(
        school,
        assigned,
        day28,
        cancel: CancelToken(),
      );
      expect(result.day, day28);
      expect(result.timezone, 'Asia/Kolkata');
      expect(result.labels, ['Art', 'Story time']);
      expect(wire.requests.map((r) => r.path), [
        membershipPath,
        myClassesPath,
        _logPath,
        membershipPath,
        myClassesPath,
      ]);
      expect(wire.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test(
    'refuses wrong dates, missing no-store, duplicate keys and revoked read authority',
    () async {
      final assigned = (await directory.myClasses(school)).single;
      Future<StaffClassActivityDay> read(String day) =>
          directory.readAssignedClassActivity(
            school,
            assigned,
            day,
            cancel: CancelToken(),
          );
      wire.requests.clear();
      await expectLater(read('2031-02-30'), throwsA(isA<DirectoryFailure>()));
      expect(wire.requests, isEmpty);
      for (final body in [
        '{"day":"$day29","timezone":"Asia/Kolkata","categories":[]}',
        '{"day":"$day28","timezone":"Asia/Kolkata","categories":["STORY_TIME","ART"]}',
        '{"day":"$day28","timezone":"Asia/Kolkata","categories":["ART","ART"]}',
        '{"day":"$day28","timezone":"Asia/Kolkata","categories":[],"categories":[]}',
      ]) {
        wire.body = body;
        await expectLater(read(day28), throwsA(isA<DirectoryFailure>()));
      }
      wire.body =
          '{"day":"$day28","timezone":"Asia/Kolkata","categories":["ART"]}';
      wire.noStore = false;
      await expectLater(read(day28), throwsA(isA<DirectoryFailure>()));
      wire.noStore = true;
      wire.loseGrantAfterRead = true;
      await expectLater(read(day28), throwsA(isA<DirectoryFailure>()));
      wire.requests.clear();
      await expectLater(read(day28), throwsA(isA<DirectoryFailure>()));
      expect(wire.requests.map((r) => r.path), [membershipPath]);
    },
  );

  testWidgets(
    'assigned class opens a read-only result after an explicit date',
    (tester) async {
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
      await tester.tap(find.text('My classes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(firstAssignment['label'] as String));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Group activities'));
      await tester.pumpAndSettle();
      expect(wire.requests.where((r) => r.path == _logPath), isEmpty);
      await tester.enterText(find.byType(TextField), day28);
      await tester.tap(find.text('View group activities'));
      await tester.pumpAndSettle();
      expect(find.text('Art'), findsOneWidget);
      expect(find.text('Story time'), findsOneWidget);
      expect(find.text('Review Music'), findsNothing);
      expect(find.text('School date: $day28 · Asia/Kolkata'), findsOneWidget);
      await tester.tap(find.text('Choose another date'));
      await tester.pumpAndSettle();
      expect(find.text('Story time'), findsNothing);
      expect(wire.requests.every((r) => r.method == 'GET'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'exact JSON write is confirmed only by an authorized read-back',
    () async {
      wire.recorder = true;
      final assigned = (await directory.myClasses(_recordingSchool)).single;
      final review = await directory.readAssignedClassActivity(
        _recordingSchool,
        assigned,
        day28,
        cancel: CancelToken(),
      );
      expect(review.availableLabels, contains('Music'));
      wire.requests.clear();
      final result = await directory.recordAssignedClassActivity(
        _recordingSchool,
        assigned,
        review,
        'Music',
        cancel: CancelToken(),
      );
      expect(result.labels, ['Art', 'Music', 'Story time']);
      final write = wire.requests.singleWhere((r) => r.method == 'PUT');
      expect(write.path, '$_logPath/MUSIC');
      expect(write.followRedirects, isFalse);
      expect(wire.submittedBody, '{}');
      expect(wire.requests.where((r) => r.path == _logPath).length, 2);
    },
  );

  test(
    'revoked write grant never sends, and rejected or uncertain writes are not retried',
    () async {
      wire.recorder = true;
      final assigned = (await directory.myClasses(_recordingSchool)).single;
      final review = await directory.readAssignedClassActivity(
        _recordingSchool,
        assigned,
        day28,
        cancel: CancelToken(),
      );
      Future<StaffClassActivityDay> record() =>
          directory.recordAssignedClassActivity(
            _recordingSchool,
            assigned,
            review,
            'Music',
            cancel: CancelToken(),
          );
      wire.requests.clear();
      wire.recorder = false;
      await expectLater(
        record(),
        throwsA(StaffClassActivityRecordIssue.notSent),
      );
      expect(wire.requests.where((r) => r.method == 'PUT'), isEmpty);
      wire.recorder = true;
      wire.writeStatus = 400;
      await expectLater(
        record(),
        throwsA(StaffClassActivityRecordIssue.rejected),
      );
      wire.writeStatus = 204;
      wire.save = false;
      await expectLater(
        record(),
        throwsA(StaffClassActivityRecordIssue.uncertain),
      );
      wire.dropResponse = true;
      wire.save = true;
      await expectLater(
        record(),
        throwsA(StaffClassActivityRecordIssue.uncertain),
      );
      expect(wire.requests.where((r) => r.method == 'PUT').length, 3);
      final recovered = await directory.readAssignedClassActivity(
        _recordingSchool,
        assigned,
        day28,
        cancel: CancelToken(),
      );
      expect(recovered.labels, contains('Music'));
      expect(wire.requests.where((r) => r.method == 'PUT').length, 3);
    },
  );

  test('malformed 204 receipts never confirm or automatically retry', () async {
    wire.recorder = true;
    wire.save = false;
    final assigned = (await directory.myClasses(_recordingSchool)).single;
    final review = await directory.readAssignedClassActivity(
      _recordingSchool,
      assigned,
      day28,
      cancel: CancelToken(),
    );
    for (final (noStore, body) in [(false, ''), (true, 'x')]) {
      wire.writeNoStore = noStore;
      wire.writeBody = body;
      await expectLater(
        directory.recordAssignedClassActivity(
          _recordingSchool,
          assigned,
          review,
          'Music',
          cancel: CancelToken(),
        ),
        throwsA(StaffClassActivityRecordIssue.uncertain),
      );
    }
    expect(wire.requests.where((r) => r.method == 'PUT').length, 2);
  });

  test('session epoch change during re-review prevents dispatch', () async {
    wire.recorder = true;
    final assigned = (await directory.myClasses(_recordingSchool)).single;
    final review = await directory.readAssignedClassActivity(
      _recordingSchool,
      assigned,
      day28,
      cancel: CancelToken(),
    );
    wire.requests.clear();
    wire.onActivityRead = session.suspendProtectedReads;
    await expectLater(
      directory.recordAssignedClassActivity(
        _recordingSchool,
        assigned,
        review,
        'Music',
        cancel: CancelToken(),
      ),
      throwsA(StaffClassActivityRecordIssue.notSent),
    );
    expect(wire.requests.where((r) => r.method == 'PUT'), isEmpty);
  });

  testWidgets('record requires explicit review and fresh confirmation', (
    tester,
  ) async {
    wire.recorder = true;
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
    for (final title in [
      'Oak Grove',
      'My classes',
      firstAssignment['label'],
      'Group activities',
    ]) {
      await tester.tap(find.text(title as String));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byType(TextField), day28);
    await tester.tap(find.text('View group activities'));
    await tester.pumpAndSettle();
    final choice = find.text('Review Music');
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pumpAndSettle();
    expect(find.textContaining('on $day28 (Asia/Kolkata)?'), findsOneWidget);
    expect(wire.requests.where((r) => r.method == 'PUT'), isEmpty);
    final confirm = find.text('Confirm group activity');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Music is recorded for this date.'), findsOneWidget);
    expect(wire.requests.where((r) => r.method == 'PUT').length, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });


  group('Exact activity participation', () {
    Future<ActivityParticipationRoster> roster() async {
      wire.participant = true;
      final assigned = (await directory.myClasses(_participationSchool)).single;
      final day = await directory.readAssignedClassActivity(_participationSchool, assigned,
          day28, cancel: CancelToken());
      return directory.readParticipationRoster(_participationSchool, assigned, day, 'Art',
          cancel: CancelToken());
    }

    Future<ReviewedActivityParticipation> open() async {
      final page = await roster();
      return directory.openActivityParticipation(page, page.students.single, cancel: CancelToken());
    }

    Future<ActivityParticipationOutcome> confirm(ReviewedActivityParticipation review,
        {bool confirmed = true, CancelToken? cancel}) =>
        directory.confirmActivityParticipation(review, confirmed: confirmed, cancel: cancel ?? CancelToken());

    test('selected roster learner requires explicit GET and reviewed one exact positive PUT', () async {
      final page = await roster();
      expect(wire.requests.where((r) => r.path == _markerPath), isEmpty);
      final review = await directory.openActivityParticipation(page, page.students.single,
          cancel: CancelToken());
      expect(review.studentName, 'Synthetic student 005');
      expect(review.recorded, isFalse);
      expect(review.mayConfirm, isTrue);
      expect(await confirm(review, confirmed: false), ActivityParticipationOutcome.notSent);
      expect(wire.markerPuts, 0);
      expect(await confirm(review), ActivityParticipationOutcome.recorded);
      expect(review.recorded, isTrue);
      expect(wire.markerPuts, 1);
      expect(wire.submittedBody, '{}');
      expect(await confirm(review), ActivityParticipationOutcome.notSent);
      expect(wire.requests.where((r) => r.method == 'PUT').single.path, _markerPath);
      expect(wire.requests.every((r) => r.followRedirects == false), isTrue);
    });

    test('no arbitrary learner and no marker read after exact roster selection disappears', () async {
      final page = await roster();
      final forged = StudentSummary.fromJson(studentAt(6));
      await expectLater(directory.openActivityParticipation(page, forged, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
      wire.rosterPresent = false;
      await expectLater(directory.openActivityParticipation(page, page.students.single, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
      expect(wire.requests.where((r) => r.path == _markerPath), isEmpty);
    });

    test('strict private marker response and module denial never create a review', () async {
      final page = await roster();
      for (final raw in ['{"recorded":"false"}','{"recorded":false,"recorded":true}','{"recorded":false,"extra":0}']) {
        wire.markerOverride = raw;
        await expectLater(directory.openActivityParticipation(page, page.students.single, cancel: CancelToken()),
          throwsA(isA<DirectoryFailure>()));
      }
      wire.markerOverride = null;
      wire.markerAllowed = false;
      await expectLater(directory.openActivityParticipation(page, page.students.single, cancel: CancelToken()),
          throwsA(isA<DirectoryFailure>()));
      expect(wire.markerPuts, 0);
    });

    test('current record grant loss cannot dispatch, and read-only review is not write authority', () async {
      final review = await open();
      wire.participantWrite = false;
      expect(await confirm(review), ActivityParticipationOutcome.notSent);
      expect(wire.markerPuts, 0);
      expect(review.studentName, isNull);
      final read = await open();
      expect(read.recorded, isFalse);
      expect(read.mayConfirm, isFalse);
      expect(await confirm(read), ActivityParticipationOutcome.notSent);
    });

    test('peer recorded marker before confirmation is observed without a write', () async {
      final review = await open();
      wire.markerRecorded = true;
      expect(await confirm(review), ActivityParticipationOutcome.notSent);
      expect(wire.markerPuts, 0);
      expect((await open()).recorded, isTrue);
    });

    test('lost response can be checked read-only and no resend even from reopened review', () async {
      final review = await open();
      wire.markerLost = true;
      wire.markerCommit = false;
      expect(await confirm(review), ActivityParticipationOutcome.uncertain);
      expect(review.recorded, isNull);
      expect(await directory.observeActivityParticipation(review, cancel: CancelToken()), isFalse);
      expect(await confirm(review), ActivityParticipationOutcome.notSent);
      final reopened = await open();
      expect(reopened.mayConfirm, isFalse);
      expect(await confirm(reopened), ActivityParticipationOutcome.notSent);
      expect(wire.markerPuts, 1);
      wire.markerRecorded = true;
      expect(await directory.observeActivityParticipation(review, cancel: CancelToken()), isTrue);
      expect(wire.markerPuts, 1);
    });

    for (final loss in ['observed expiry', 'bearer rotation']) {
      test('held exact observation detaches on $loss with no late revival or resend', () async {
        final review = await open();
        final oldLease = await session.access();
        wire.markerLost = true;
        expect(await confirm(review), ActivityParticipationOutcome.uncertain);
        final caller = CancelToken();
        final listening = Completer<void>(), detached = Completer<void>(), prefix = Completer<void>();
        var delivered = 0;
        final body = StreamController<Uint8List>.broadcast(
          onListen: () { if (!listening.isCompleted) listening.complete(); },
          onCancel: () { if (!detached.isCompleted) detached.complete(); },
        );
        dio.interceptors.add(InterceptorsWrapper(onResponse: (reply, handler) {
          if (reply.requestOptions.path == _markerPath) {
            reply.data = ResponseBody(body.stream.map((chunk) {
              delivered++;
              if (!prefix.isCompleted) prefix.complete();
              return chunk;
            }), 200, headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
          }
          handler.next(reply);
        }));
        final pending = directory.observeActivityParticipation(review, cancel: caller);
        try {
          await listening.future.timeout(const Duration(seconds: 2));
          expect(body.hasListener, isTrue);
          body.add(Uint8List.fromList('{"recorded":'.codeUnits));
          await prefix.future.timeout(const Duration(seconds: 2));
          expect(delivered, 1);
          if (loss == 'observed expiry') {
            clock = clock.add(const Duration(minutes: 10));
            expect(review.studentName, isNull);
          } else {
            await session.access(rejected: oldLease);
          }
          expect(await pending.timeout(const Duration(seconds: 2)), isNull);
          await detached.future.timeout(const Duration(seconds: 2));
          expect(body.hasListener, isFalse);
          expect(caller.isCancelled, isFalse);
          expect(review.studentName, isNull);
          expect(review.recorded, isNull);
          clock = now;
          body.add(Uint8List.fromList('true}'.codeUnits));
          await Future<void>.delayed(Duration.zero);
          expect(delivered, 1);
          expect(review.recorded, isNull);
          final requests = wire.requests.length;
          expect(await confirm(review), ActivityParticipationOutcome.notSent);
          expect(await directory.observeActivityParticipation(review, cancel: CancelToken()), isNull);
          expect(wire.requests.length, requests);
          expect(wire.markerPuts, 1);
        } finally {
          await body.close().timeout(const Duration(seconds: 2));
          expect(body.isClosed, isTrue);
        }
      });
    }

    testWidgets('existing group category opens exact learner and positive review without automatic write', (tester) async {
      wire.participant = true;
      await tester.pumpWidget(ProviderScope(overrides: [
        workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
      ], child: const EduverseApp(initialLocation: '/workspace')));
      await tester.pumpAndSettle();
      for (final title in ['Oak Grove', 'My classes', firstAssignment['label'], 'Group activities']) {
        await tester.tap(find.text(title as String));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), day28);
      await tester.tap(find.text('View group activities'));
      await tester.pumpAndSettle();
      final group = find.text('Check Art participation');
      await tester.ensureVisible(group);
      await tester.tap(group.hitTestable());
      await tester.pumpAndSettle();
      expect(wire.requests.where((r) => r.path == _markerPath), isEmpty);
      final learner = find.text('Check Synthetic student 005 · S-005');
      await tester.ensureVisible(learner);
      await tester.tap(learner.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('No positive observation recorded'), findsOneWidget);
      final review = find.text('Review positive observation');
      await tester.ensureVisible(review);
      await tester.tap(review.hitTestable());
      await tester.pumpAndSettle();
      expect(wire.markerPuts, 0);
      final confirm = find.text('Confirm positive observation');
      await tester.ensureVisible(confirm);
      await tester.tap(confirm.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Positive observation recorded'), findsOneWidget);
      expect(wire.markerPuts, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
