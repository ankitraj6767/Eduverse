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

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    final (status, payload) = switch (path) {
      membershipPath => (
        200,
        jsonEncode([
          allowed
              ? _schoolJson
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
    if (path == _logPath && loseGrantAfterRead) allowed = false;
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
      expect(find.text('School date: $day28 · Asia/Kolkata'), findsOneWidget);
      await tester.tap(find.text('Choose another date'));
      await tester.pumpAndSettle();
      expect(find.text('Story time'), findsNothing);
      expect(wire.requests.every((r) => r.method == 'GET'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
