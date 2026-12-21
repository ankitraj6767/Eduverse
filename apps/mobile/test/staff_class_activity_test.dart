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

class _ActivityAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool loseGrantAfterRead = false;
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
                }
              : {
                  ...allowedSchool,
                  'permissions': ['class_activities.record'],
                },
        ]),
      ),
      myClassesPath => (200, jsonEncode([firstAssignment])),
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

  setUp(() async {
    wire = _ActivityAdapter();
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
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
}
