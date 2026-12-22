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
import 'package:material_ui/material_ui.dart' show AppLifecycleState, Scrollable;

import 'academic_browse_test.dart'
    show firstClassesPath, firstId, firstYear, membership, secondId, secondYear, yearsPath;
import 'my_children_test.dart' show membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _point = '$yearsPath/$firstId/configuration-comparison';
const _tool = 'Compare year configuration';
const _choose = 'Choose target academic year';
const _target = 'Compare with Year Two';
final _manager = {...membership, 'permissions': ['academics.read', 'academics.manage']};
const _class = {'label': 'Synthetic class', 'section': 'A', 'status': 'MATCHED'};
const _subject = {
  'code': 'MATH', 'sourceLabel': 'Original math', 'targetLabel': 'Updated math',
  'status': 'DIFFERENT',
};
const _term = {
  'label': 'Synthetic term', 'sourceStartsOn': '2028-03-01',
  'sourceEndsOn': '2028-05-31', 'targetStartsOn': null, 'targetEndsOn': null,
  'status': 'SOURCE_ONLY',
};
Map<String, Object?> _body() => {
  'schoolId': schoolId, 'source': firstYear, 'target': secondYear,
  'classes': [_class], 'subjects': [_subject], 'terms': [_term],
};

class _Raw extends DirectoryAdapter {
  _Raw(this.wire, super.reply);
  final String? Function() wire;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request, Stream<Uint8List>? data, Future<void>? cancel,
  ) async {
    if (request.path != _point || wire() == null) {
      return super.fetch(request, data, cancel);
    }
    requests.add(request);
    return ResponseBody.fromString(wire()!, 200, headers: {
      Headers.contentTypeHeader: ['application/json'], 'cache-control': ['no-store'],
    });
  }
}

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  var cacheable = false;
  var partial = false;
  final school = SchoolMembership.fromJson(_manager);

  setUp(() {
    cacheable = false;
    partial = false;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
      response.headers.set('Cache-Control',
          cacheable && response.requestOptions.path == _point ? 'public' : 'no-store');
      if (partial && response.requestOptions.path == _point) {
        response.headers.set('Content-Range', 'items 0-1/3');
      }
      handler.next(response);
    }));
    directory = SchoolDirectory(dio, session);
  });

  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<void> signIn(DirectoryAdapter fixture) async {
    dio.httpClientAdapter = fixture;
    await session.restore();
    await session.signIn();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter fixture) async {
    await signIn(fixture);
    await tester.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Academic years and classes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Year One'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label, {bool settle = true}) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(target, 140, scrollable: find.byType(Scrollable).first);
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  test('exact existing year pair and manager grant pre/post; no learner or changes', () async {
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_manager]),
      yearsPath => (200, [firstYear, secondYear]),
      _point => (200, _body()),
      _ => (404, null),
    });
    await signIn(adapter);
    final years = await directory.academicYears(school);
    final targets = await directory.academicConfigurationTargets(school, years.first, cancel: CancelToken());
    expect(targets.single.id, secondId);
    final before = adapter.requests.length;
    final result = await directory.compareAcademicConfiguration(school, years.first, targets.single, cancel: CancelToken());
    expect(result.source.id, firstId);
    expect(result.target.id, secondId);
    expect(result.classes.single.status, AcademicConfigurationStatus.matched);
    expect(result.subjects.single.status, AcademicConfigurationStatus.different);
    expect(result.terms.single.targetStartsOn, isNull);
    final calls = adapter.requests.skip(before).toList();
    expect(calls.map((r) => r.path), [membershipPath, _point, membershipPath]);
    expect(calls[1].queryParameters, {'targetYearId': secondId});
    expect(calls.every((r) => r.method == 'GET' && !r.followRedirects), isTrue);
    final denied = SchoolMembership.fromJson(membership);
    await expectLater(directory.compareAcademicConfiguration(denied, years.first, targets.single, cancel: CancelToken()), failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.compareAcademicConfiguration(school, years.first, years.first, cancel: CancelToken()), failure(DirectoryFailureKind.invalidResponse));
    final other = SchoolMembership.fromJson({...otherMember, 'permissions': ['academics.read', 'academics.manage']});
    await expectLater(directory.compareAcademicConfiguration(other, years.first, targets.single, cancel: CancelToken()), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.length, before + 3);
  });

  test('reject wrong scope, duplicates, inconsistent markers, malformed dates and excessive rows', () async {
    Object? body = _body();
    String? raw;
    final adapter = _Raw(() => raw, (r) => switch (r.path) {
      membershipPath => (200, [_manager]),
      yearsPath => (200, [firstYear, secondYear]),
      _point => (200, body),
      _ => (404, null),
    });
    await signIn(adapter);
    final years = await directory.academicYears(school);
    Future<AcademicConfigurationComparison> read() => directory.compareAcademicConfiguration(
      school, years.first, years.last, cancel: CancelToken());
    for (final wrong in [
      {..._body(), 'schoolId': otherMember['id']},
      {..._body(), 'target': firstYear},
    ]) {
      body = wrong;
      await expectLater(read(), failure(DirectoryFailureKind.forbidden));
    }
    for (final invalid in [
      {..._body(), 'extra': []},
      {..._body(), 'classes': [_class, _class]},
      {..._body(), 'classes': [{..._class, 'status': 'DIFFERENT'}]},
      {..._body(), 'subjects': [{..._subject, 'status': 'MATCHED'}]},
      {..._body(), 'subjects': [{..._subject, 'targetLabel': null, 'status': 'TARGET_ONLY'}]},
      {..._body(), 'terms': [{..._term, 'sourceEndsOn': '2028-02-30'}]},
      {..._body(), 'terms': [{..._term, 'sourceEndsOn': null}]},
      {..._body(), 'classes': List.generate(401, (i) => {
        'label': 'Synthetic ${i.toString().padLeft(3, '0')}', 'section': 'A', 'status': 'MATCHED',
      })},
    ]) {
      body = invalid;
      await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    }
    raw = jsonEncode(_body()).replaceFirst('"code":"MATH"', '"code":"MATH","co\\u0064e":"OTHER"');
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    raw = ' '.padRight(2000001);
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
  });

  test('late grant loss and partial/cacheable comparison do not return a result', () async {
    var managed = true;
    var revoke = false;
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, [managed ? _manager : membership]);
      if (r.path == yearsPath) return (200, [firstYear, secondYear]);
      if (r.path == _point) {
        if (revoke) managed = false;
        return (200, _body());
      }
      return (404, null);
    });
    await signIn(adapter);
    final years = await directory.academicYears(school);
    Future<AcademicConfigurationComparison> read() => directory.compareAcademicConfiguration(
      school, years.first, years.last, cancel: CancelToken());
    cacheable = true;
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    cacheable = false;
    partial = true;
    await expectLater(read(), failure(DirectoryFailureKind.invalidResponse));
    partial = false;
    revoke = true;
    await expectLater(read(), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.last.path, membershipPath);
    final previous = adapter.requests.where((r) => r.path == _point).length;
    await expectLater(read(), failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.where((r) => r.path == _point), hasLength(previous));
  });

  testWidgets('explicit source and target view shows stored comparison, no copy', (tester) async {
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_manager]),
      yearsPath => (200, [firstYear, secondYear]),
      firstClassesPath => (200, []),
      _point => (200, _body()),
      _ => (404, null),
    });
    await open(tester, adapter);
    await tap(tester, _tool);
    expect(adapter.requests.where((r) => r.path == _point), isEmpty);
    await tap(tester, _choose);
    expect(adapter.requests.where((r) => r.path == _point), isEmpty);
    await tap(tester, _target);
    expect(find.text('Exact year configuration comparison'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Original math'), 140, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Updated math'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == _point), hasLength(1));
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ordinary read-only academic grant cannot open comparison', (tester) async {
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [membership]),
      yearsPath => (200, [firstYear, secondYear]),
      firstClassesPath => (200, []),
      _ => (404, null),
    });
    await open(tester, adapter);
    expect(find.text(_tool), findsNothing);
    expect(adapter.requests.where((r) => r.path == _point), isEmpty);
  });

  testWidgets('foreground lock cancels late comparison and never automatically rereads', (tester) async {
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_manager]),
      yearsPath => (200, [firstYear, secondYear]),
      firstClassesPath => (200, []),
      _point => pending.future,
      _ => (404, null),
    });
    await open(tester, adapter);
    await tap(tester, _tool);
    await tap(tester, _choose);
    await tap(tester, _target, settle: false);
    for (var i = 0; i < 40 && !adapter.requests.any((r) => r.path == _point); i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final request = adapter.requests.singleWhere((r) => r.path == _point);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete((200, _body()));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Exact year configuration comparison'), findsNothing);
    expect(find.textContaining('Original math'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _point), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
