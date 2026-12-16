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
import 'package:material_ui/material_ui.dart' show Scrollable;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _academicPin = 'Pinned: Academic years and classes';
const _pinTitle = 'Pinned: School examination schedule';
const _schoolPins = '/api/v1/schools/$schoolId/workspace-quick-links';
const _otherPins = '/api/v1/schools/$anotherSchoolId/workspace-quick-links';
const _schoolYears = '/api/v1/schools/$schoolId/academic-years';
const _schoolExams = '/api/v1/schools/$schoolId/exam-sessions';
final _school = {
  ...activeMember,
  'permissions': ['workspace_quick_links.read', 'exams.read'],
};
final _other = {
  ...otherMember,
  'permissions': ['exams.read'],
};

typedef _PinReply = ({
  String body,
  int status,
  List<String> cache,
  List<String>? range,
});

_PinReply _pin({
  String body = '{"links":["EXAM_CALENDAR"]}',
  int status = 200,
  List<String> cache = const ['no-store'],
  List<String>? range,
}) => (body: body, status: status, cache: cache, range: range);

class _Adapter extends DirectoryAdapter {
  _Adapter(this.quick, {required List<Map<String, Object?>> Function() members})
    : super(
        (options) => switch (options.path) {
          membershipPath => (200, members()),
          _schoolExams || _schoolYears => (200, []),
          _ => (404, null),
        },
      );

  final FutureOr<_PinReply> Function() quick;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _schoolPins) return super.fetch(options, data, cancel);
    requests.add(options);
    final result = await quick();
    return ResponseBody.fromString(
      result.body,
      result.status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': result.cache,
        'content-range': ?result.range,
      },
    );
  }
}

class _MembershipReplyAdapter extends _Adapter {
  _MembershipReplyAdapter(this.membershipsReply)
    : super(_pin, members: () => [_school, _other]);

  final ({int status, Object? body, bool withRange}) Function()
  membershipsReply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != membershipPath) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    final reply = membershipsReply();
    return ResponseBody.fromString(
      jsonEncode(reply.body),
      reply.status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (reply.withRange) 'content-range': ['bytes 0-10/200'],
      },
    );
  }
}

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(_Adapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> mount(WidgetTester tester, _Adapter adapter) async {
    await signIn(adapter);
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
  }

  Future<void> openSchool(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
  }

  test(
    'one bound GET accepts only complete no-store known configuration',
    () async {
      var response = _pin(
        body: '{"links":["SCHOOL_CALENDAR","EXAM_CALENDAR","CURRICULUM"]}',
      );
      final adapter = _Adapter(
        () => response,
        members: () => [_school, _other],
      );
      await signIn(adapter);
      final school = SchoolMembership.fromJson(_school);
      Future<bool> read() =>
          directory.pinnedStaffExamSchedule(school, cancel: CancelToken());

      expect(await read(), isTrue);
      expect(adapter.requests.map((r) => r.path), [
        membershipPath,
        _schoolPins,
        membershipPath,
      ]);
      final request = adapter.requests.singleWhere(
        (r) => r.path == _schoolPins,
      );
      expect(request.method, 'GET');
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.queryParameters, isEmpty);
      expect(request.data, isNull);
      for (final rejected in [
        _pin(body: '{"links":["CURRICULUM","SCHOOL_CALENDAR"]}'),
        _pin(body: '{"links":["EXAM_CALENDAR","FUTURE_LAYOUT"]}'),
        _pin(body: '{"links":["EXAM_CALENDAR","EXAM_CALENDAR"]}'),
        _pin(body: '{"links":[],"links":["EXAM_CALENDAR"]}'),
        _pin(body: '{"links":["EXAM_CALENDAR"],"schemaVersion":2}'),
        _pin(body: '{"links":["EXAM_CALENDAR"]} ${' ' * 513}'),
        _pin(status: 206),
        _pin(range: ['bytes 0-10/200']),
        _pin(cache: []),
        _pin(cache: ['no-store, public, max-age=600']),
        _pin(status: 403),
      ]) {
        response = rejected;
        expect(await read(), isFalse, reason: rejected.toString());
      }
      final beforeOther = adapter.requests.length;
      expect(
        await directory.pinnedStaffExamSchedule(
          SchoolMembership.fromJson(_other),
          cancel: CancelToken(),
        ),
        isFalse,
      );
      expect(adapter.requests, hasLength(beforeOther));
    },
  );

  test(
    'stale grants and partial fresh memberships never reach the pin',
    () async {
      var status = 200;
      var withRange = false;
      var members = [_school, _other];
      final adapter = _MembershipReplyAdapter(
        () => (status: status, body: members, withRange: withRange),
      );
      await signIn(adapter);
      final stale = SchoolMembership.fromJson(_school);
      Future<bool> read() =>
          directory.pinnedStaffExamSchedule(stale, cancel: CancelToken());

      status = 206;
      expect(await read(), isFalse);
      status = 200;
      withRange = true;
      expect(await read(), isFalse);
      withRange = false;
      members = [
        {
          ..._school,
          'permissions': ['exams.read'],
        },
        _other,
      ];
      expect(await read(), isFalse);
      members = [
        {
          ..._school,
          'permissions': ['workspace_quick_links.read'],
        },
        _other,
      ];
      expect(await read(), isFalse);
      members = [_other];
      expect(await read(), isFalse);
      expect(
        adapter.requests.map((request) => request.path),
        List.filled(5, membershipPath),
      );

      // Production's ordinary matching 200 array carries no range header.
      members = [_school, _other];
      expect(await read(), isTrue);
      expect(adapter.requests.skip(5).map((request) => request.path), [
        membershipPath,
        _schoolPins,
        membershipPath,
      ]);
    },
  );

  testWidgets(
    'configuration refresh adds one optional shortcut, then rechecks on human tap',
    (tester) async {
      var response = _pin(body: '{"links":["CURRICULUM"]}');
      final adapter = _Adapter(
        () => response,
        members: () => [_school, _other],
      );
      await mount(tester, adapter);
      await openSchool(tester, 'Oak Grove');
      expect(find.text(_pinTitle), findsNothing);

      response = _pin();
      await back(tester);
      await openSchool(tester, 'Oak Grove');
      expect(find.text(_pinTitle), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _schoolExams), isEmpty);

      response = _pin(status: 403);
      await tester.tap(find.text(_pinTitle));
      await tester.pumpAndSettle();
      expect(find.text(_pinTitle), findsNothing);
      expect(adapter.requests.where((r) => r.path == _schoolExams), isEmpty);

      response = _pin();
      await back(tester);
      await openSchool(tester, 'Oak Grove');
      expect(find.text(_pinTitle), findsOneWidget);
      await tester.tap(find.text(_pinTitle));
      await tester.pumpAndSettle();
      expect(
        find.text('No examination sessions are scheduled.'),
        findsOneWidget,
      );
      final paths = adapter.requests.map((r) => r.path).toList();
      expect(paths.sublist(paths.length - 5), [
        membershipPath,
        _schoolPins,
        membershipPath,
        membershipPath,
        _schoolExams,
      ]);
      expect(paths.where((path) => path == _schoolExams), hasLength(1));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  test('losing academic access during the response filters just that pin',
      () async {
    var grants = ['workspace_quick_links.read', 'exams.read', 'academics.read'];
    final selected = SchoolMembership.fromJson({
      ..._school,
      'permissions': grants,
    });
    final adapter = _Adapter(
      () {
        grants = ['workspace_quick_links.read', 'exams.read'];
        return _pin(body: '{"links":["ACADEMIC_SETUP","EXAM_CALENDAR"]}');
      },
      members: () => [{..._school, 'permissions': grants}, _other],
    );
    await signIn(adapter);
    expect(
      await directory.staffWorkspacePins(selected, cancel: CancelToken()),
      [StaffWorkspacePin.examSchedule],
    );
    expect(adapter.requests.map((r) => r.path), [
      membershipPath,
      _schoolPins,
      membershipPath,
    ]);
  });

  testWidgets(
    'ordered academic pin opens only after a fresh exact permission proof',
    (tester) async {
      var grants = ['workspace_quick_links.read', 'exams.read', 'academics.read'];
      final adapter = _Adapter(
        () => _pin(
          body: '{"links":["ACADEMIC_SETUP","SCHOOL_CALENDAR","EXAM_CALENDAR"]}',
        ),
        members: () => [
          {..._school, 'permissions': grants},
          _other,
        ],
      );
      await mount(tester, adapter);
      await openSchool(tester, 'Oak Grove');
      final academicPin = find.text(_academicPin);
      expect(academicPin, findsOneWidget);
      expect(find.text(_pinTitle), findsOneWidget);
      expect(
        tester.getTopLeft(academicPin).dy,
        lessThan(tester.getTopLeft(find.text(_pinTitle)).dy),
      );
      expect(adapter.requests.where((r) => r.path == _schoolPins), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _schoolYears), isEmpty);

      grants = ['workspace_quick_links.read', 'exams.read'];
      await tester.tap(academicPin);
      await tester.pumpAndSettle();
      expect(academicPin, findsNothing);
      expect(find.text(_pinTitle), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _schoolYears), isEmpty);

      grants = ['workspace_quick_links.read', 'exams.read', 'academics.read'];
      await back(tester);
      await openSchool(tester, 'Oak Grove');
      await tester.tap(academicPin);
      await tester.pumpAndSettle();
      expect(adapter.requests.where((r) => r.path == _schoolYears), hasLength(1));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'former school completion cannot add a shortcut to another school',
    (tester) async {
      final pending = Completer<_PinReply>();
      final adapter = _Adapter(
        () => pending.future,
        members: () => [_school, _other],
      );
      await mount(tester, adapter);
      await openSchool(tester, 'Oak Grove');
      expect(
        adapter.requests.where((r) => r.path == _schoolPins),
        hasLength(1),
      );
      await back(tester);
      await openSchool(tester, 'Cedar Creek');
      pending.complete(_pin());
      await tester.pumpAndSettle();
      expect(find.text(_pinTitle), findsNothing);
      expect(adapter.requests.where((r) => r.path == _otherPins), isEmpty);

      final regular = find.text('School examination schedule').hitTestable();
      await tester.scrollUntilVisible(
        regular,
        190,
        scrollable: find.byType(Scrollable).first,
      );
      expect(regular, findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/exam-sessions')),
        isEmpty,
      );
    },
  );
}
