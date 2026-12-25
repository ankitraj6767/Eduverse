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
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, TextField;

import 'my_children_test.dart'
    show activeMember, anotherSchoolId, membershipPath, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _tile = 'Exam grading scales';
const _aList = '/api/v1/schools/$schoolId/exam-grading-scales';
const _bList = '/api/v1/schools/$anotherSchoolId/exam-grading-scales';
const _onlyRead = ['exams.read'];
final _a = {
  ...activeMember,
  'permissions': ['exams.manage'],
};
final _b = {
  ...otherMember,
  'permissions': ['exams.manage'],
};
final _reader = {...activeMember, 'permissions': _onlyRead};

String _id(int i) => 'dc72a4ad-2d28-415f-8d2a-${i.toString().padLeft(12, '0')}';
Map<String, Object?> _row(int i) => {
  'id': _id(i),
  'key': 'scale-$i',
  'label': 'School scale $i',
  'version': 2,
};
const _detail = '$_aList/dc72a4ad-2d28-415f-8d2a-000000000001';
Map<String, Object?> _exact() => {
  ..._row(1),
  'bands': [
    {'minimumPercent': 90.01, 'gradeLabel': 'Distinction'},
    {'minimumPercent': 33.5, 'gradeLabel': 'Pass'},
    {'minimumPercent': 0, 'gradeLabel': 'Below pass'},
  ],
};

class _Raw extends DirectoryAdapter {
  _Raw(this.raw, super.reply);
  final String? Function(RequestOptions) raw;
  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final body = raw(request);
    if (body == null) return super.fetch(request, data, cancel);
    requests.add(request);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late Dio dio;
  late SchoolDirectory directory;
  late WorkspaceSession session;
  late DateTime clock;
  final a = SchoolMembership.fromJson(_a);
  final b = SchoolMembership.fromJson(_b);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    clock = now;
    session = WorkspaceSession(
      FakeAuth()..onRefresh = (_) => issued('grade-rotated', expires: 600),
      MemoryVault(), now: () => clock,
    );
    dio.interceptors.add(InterceptorsWrapper(onResponse: (response, handler) {
      response.headers.set('Cache-Control', 'no-store');
      handler.next(response);
    }));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<void> open(WidgetTester tester, String school) async {
    await tester.tap(find.text(school));
    await tester.pumpAndSettle();
    final tile = find.text(_tile).hitTestable();
    await tester.scrollUntilVisible(
      tile,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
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

  test(
    'management alone, exact catalogue provenance, cursor and fresh server scope',
    () async {
      var revoked = false;
      var disabled = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? _reader : _a, _b]),
          _aList when disabled => (403, null),
          _aList when r.queryParameters['after'] != null => (200, [_row(16)]),
          _aList => (200, List.generate(15, (i) => _row(i + 1))),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.staffGradeScales(
          SchoolMembership.fromJson(_reader),
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, isEmpty);
      final page = await directory.staffGradeScales(a, cancel: CancelToken());
      final selection = page.rows.first;
      await expectLater(
        directory.staffGradeScaleBands(b, selection, cancel: CancelToken()),
        denied,
      );
      await expectLater(
        directory.staffGradeScales(b, after: page.next, cancel: CancelToken()),
        denied,
      );
      expect(adapter.requests, hasLength(3));
      final bands = await directory.staffGradeScaleBands(
        a,
        selection,
        cancel: CancelToken(),
      );
      expect(bands.map((band) => band.minimumPercent), [
        '90.01%',
        '33.5%',
        '0%',
      ]);
      final last = await directory.staffGradeScales(
        a,
        after: page.next,
        cancel: CancelToken(),
      );
      expect(last.rows.single.label, 'School scale 16');
      expect(last.next, isNull);
      expect(adapter.requests.lastWhere((r) => r.path == _aList).queryParameters, {
        'after': _id(15),
        'limit': 15,
      });
      disabled = true;
      await expectLater(
        directory.staffGradeScales(a, cancel: CancelToken()),
        denied,
      );
      revoked = true;
      await expectLater(
        directory.staffGradeScaleBands(a, selection, cancel: CancelToken()),
        denied,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: false);
      await expectLater(
        directory.staffGradeScaleBands(a, selection, cancel: CancelToken()),
        denied,
      );
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(1));
      expect(
        adapter.requests
            .where((r) => r.path == _aList || r.path == _detail)
            .every(
              (r) =>
                  r.method == 'GET' &&
                  !r.followRedirects &&
                  r.headers['Cache-Control'] == 'no-store',
            ),
        isTrue,
      );
    },
  );

  test(
    'strict immutable detail and finite exact fixed precision; malformed streams fail closed',
    () async {
      String? raw;
      final adapter = _Raw(
        (r) => r.path == _detail ? raw : null,
        (r) => switch (r.path) {
          membershipPath => (200, [_a]),
          _aList => (200, [_row(1)]),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final selection = (await directory.staffGradeScales(
        a,
        cancel: CancelToken(),
      )).rows.single;
      final valid = jsonEncode(_exact());
      final invalid = failure(DirectoryFailureKind.invalidResponse);
      for (final candidate in [
        jsonEncode({..._exact(), 'version': 3}),
        jsonEncode({..._exact(), 'id': _id(2)}),
        jsonEncode({..._exact(), 'student': 'not permitted'}),
        valid.replaceFirst('90.01', '1e2'),
        valid.replaceFirst('90.01', '90. 01'),
        valid.replaceFirst('90.01', '90.001'),
        valid.replaceFirst('90.01', '100.01'),
        valid.replaceFirst('90.01', '33.50'),
        valid.replaceFirst('"minimumPercent":0', '"minimumPercent":1'),
        valid.replaceFirst(
          '"gradeLabel":',
          r'"grade\u004cabel":"Old","gradeLabel":',
        ),
        valid.padRight(48 * 1024 + 1),
      ]) {
        raw = candidate;
        final caller = CancelToken();
        await expectLater(
          directory.staffGradeScaleBands(a, selection, cancel: caller),
          invalid,
        );
        expect(caller.isCancelled, isFalse);
      }
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
      raw = valid.replaceFirst('90.01', '100.00').replaceFirst('33.5', '0.01');
      expect(
        (await directory.staffGradeScaleBands(
          a,
          selection,
          cancel: CancelToken(),
        )).map((band) => band.minimumPercent),
        ['100%', '0.01%', '0%'],
      );
    },
  );

  testWidgets(
    'read-only staff view recovers no cached thresholds on current revocation',
    (tester) async {
      var revoked = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [revoked ? _reader : _a]),
          _aList => (200, [_row(1)]),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      expect(find.text('Version 2'), findsOneWidget);
      expect(adapter.requests.any((r) => r.path == _detail), isFalse);
      await tester.tap(find.text('School scale 1'));
      await tester.pumpAndSettle();
      expect(find.text('Minimum: 90.01%'), findsOneWidget);
      expect(find.text('Distinction'), findsOneWidget);
      expect(find.text('Edit grading scale'), findsNothing);
      Future<void> checkExample() async {
        await tester.tap(find.text('Preview an example grade'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), '100');
        await tester.enterText(find.byType(TextField).at(1), '100');
        final check = find.text('Check example grade');
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(check), alignment: 0.5);
        await tester.pumpAndSettle();
        expect(check.hitTestable(), findsOneWidget);
        await tester.tap(check.hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Example grade: Distinction'), findsOneWidget);
      }

      final refresh = find.text('Refresh thresholds');
      await checkExample();
      await tester.scrollUntilVisible(
        refresh,
        -110,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Preview an example grade'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Example grade: Distinction'), findsNothing);

      await checkExample();
      revoked = true;
      await tester.scrollUntilVisible(
        refresh,
        -110,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Distinction'), findsNothing);
      expect(find.text('Example grade: Distinction'), findsNothing);
      expect(find.text('Preview an example grade'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(2));
    },
  );

  testWidgets(
    'example grade uses the exact selected scale with no traffic or rounding',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a]),
          _aList => (200, [_row(1)]),
          _detail => (200, _exact()),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      expect(find.text('Preview an example grade'), findsNothing);
      await tester.tap(find.text('School scale 1'));
      await tester.pumpAndSettle();
      final preview = find.text('Preview an example grade');
      expect(preview, findsOneWidget);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.textContaining('Not an official result'), findsOneWidget);
      final before = List.of(adapter.requests);
      final earnedField = find.byType(TextField).at(0);
      final maximumField = find.byType(TextField).at(1);
      final check = find.text('Check example grade');
      for (final (earned, maximum, grade) in [
        ('134', '400', 'Pass'),
        ('133.99', '400', 'Below pass'),
        ('90.01', '100', 'Distinction'),
        ('90.00', '100', 'Pass'),
        ('0', '999999.99', 'Below pass'),
        ('999999.99', '999999.99', 'Distinction'),
        ('0', '0', null),
        ('-1', '100', null),
        ('11', '10', null),
        ('1000000', '1000000', null),
        ('12.345', '100', null),
        ('1e1', '100', null),
      ]) {
        await tester.ensureVisible(earnedField);
        await tester.enterText(earnedField, earned);
        await tester.enterText(maximumField, maximum);
        await tester.pumpAndSettle();
        expect(find.textContaining('Example grade: '), findsNothing);
        await tester.ensureVisible(check);
        await tester.tap(check);
        await tester.pumpAndSettle();
        if (grade == null) {
          expect(
            find.textContaining('Maximum points must be positive'),
            findsOneWidget,
          );
          expect(find.textContaining('Example grade: '), findsNothing);
        } else {
          expect(find.text('Example grade: $grade'), findsOneWidget);
          expect(
            find.textContaining('Maximum points must be positive'),
            findsNothing,
          );
        }
      }
      expect(adapter.requests, before);
      expect(
        adapter.requests.every((request) => request.method == 'GET'),
        isTrue,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Workspace hidden'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('Example grade: '), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a ranged scale detail cannot authorize an example preview', (
    tester,
  ) async {
    var ranged = true;
    final adapter = DirectoryAdapter(
      (r) => switch (r.path) {
        membershipPath => (200, [_a]),
        _aList => (200, [_row(1)]),
        _detail => (200, _exact()),
        _ => (404, null),
      },
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (ranged && response.requestOptions.path == _detail) {
            response.headers.set('Content-Range', 'items 0-0/2');
          }
          handler.next(response);
        },
      ),
    );
    await mount(tester, adapter);
    await open(tester, 'Oak Grove');
    await tester.tap(find.text('School scale 1'));
    await tester.pumpAndSettle();
    expect(find.text('Grading thresholds could not be loaded'), findsOneWidget);
    expect(find.text('Distinction'), findsNothing);
    expect(find.text('Preview an example grade'), findsNothing);
    ranged = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Preview an example grade'), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == _detail), hasLength(2));
    expect(
      adapter.requests.every((request) => request.method == 'GET'),
      isTrue,
    );
  });

  testWidgets(
    'changing school while exact detail awaits cancels and ignores late bands',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [_a, _b]),
          _aList => (200, [_row(1)]),
          _detail => pending.future,
          _bList => (200, [_row(7)]),
          _ => (404, null),
        },
      );
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tester.tap(find.text('School scale 1'));
      await tester.pump();
      for (var i = 0; i < 25 && adapter.requests.last.path != _detail; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final held = adapter.requests.last;
      expect(held.path, _detail);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
      expect(held.cancelToken?.isCancelled, isTrue);
      await open(tester, 'Cedar Creek');
      pending.complete((200, _exact()));
      await tester.pumpAndSettle();
      expect(find.text('School scale 7'), findsOneWidget);
      expect(find.text('Distinction'), findsNothing);
      expect(
        adapter.requests
            .where((r) => r.path.startsWith(_bList))
            .map((r) => r.path),
        [_bList],
      );
    },
  );

  test('late current management or school identity loss suppresses both list and exact bands', () async {
    var revoke = false, loseOnRead = false, rename = false;
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) {
        return (200, [if (revoke) _reader else {
          ..._a, if (rename) 'displayName': 'Changed school',
        }]);
      }
      if (r.path == _aList || r.path == _detail) {
        if (loseOnRead) revoke = true;
        return r.path == _aList ? (200, [_row(1)]) : (200, _exact());
      }
      throw StateError('Unexpected grade route');
    });
    await signIn(adapter);
    final selected = (await directory.staffGradeScales(a, cancel: CancelToken())).rows.single;
    expect(adapter.requests.map((r) => r.path), [membershipPath, _aList, membershipPath]);
    loseOnRead = true;
    await expectLater(directory.staffGradeScaleBands(a, selected, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    revoke = false;
    await expectLater(directory.staffGradeScales(a, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    loseOnRead = false; revoke = false; rename = true;
    final before = adapter.requests.length;
    await expectLater(directory.staffGradeScales(a, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.length, before + 1);
    expect(adapter.requests.last.path, membershipPath);
    expect(adapter.requests.where((r) => r.path == _detail), hasLength(1));
  });

  test('same-generation bearer rotation rejects a held exact response and obsolete row/cursor', () async {
    final held = Completer<(int, Object?)>(), hit = Completer<void>();
    var holdDetail = true;
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, [_a]);
      if (r.path == _aList) return (200, List.generate(15, (i) => _row(i + 1)));
      if (r.path == _detail) {
        if (holdDetail) {
          hit.complete();
          return held.future;
        }
        return (200, _exact());
      }
      throw StateError('Unexpected grade route');
    });
    await signIn(adapter);
    final page = await directory.staffGradeScales(a, cancel: CancelToken());
    final old = await session.access();
    final pending = directory.staffGradeScaleBands(a, page.rows.first, cancel: CancelToken());
    final denied = expectLater(pending, failure(DirectoryFailureKind.signInRequired));
    await hit.future;
    final generation = session.generation;
    await session.access(rejected: old);
    expect(session.generation, generation);
    held.complete((200, _exact()));
    await denied;
    final before = adapter.requests.length;
    await expectLater(directory.staffGradeScaleBands(a, page.rows.first, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    await expectLater(directory.staffGradeScales(a, after: page.next, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(adapter.requests.length, before);
    holdDetail = false;
    final fresh = await directory.staffGradeScales(a, cancel: CancelToken());
    expect((await directory.staffGradeScaleBands(a, fresh.rows.first, cancel: CancelToken())).first.label,
      'Distinction');
    expect(adapter.requests.skip(before).every((r) =>
      r.headers['Authorization'] == 'Bearer grade-rotated'), isTrue);
  });

  test('duplicate current memberships fail before grade transport, no retry or fallback', () async {
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, [_a, _a]);
      throw StateError('Unexpected grade route');
    });
    await signIn(adapter);
    await expectLater(directory.staffGradeScales(a, cancel: CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    expect(adapter.requests.map((r) => r.path), [membershipPath]);
  });

  test('native private response envelope required on list and exact point, no retries', () async {
    String? fault;
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_a]),
      _aList => (200, [_row(1)]),
      _detail => (200, _exact()),
      _ => (404, null),
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse: (r, h) {
      if (r.requestOptions.path == _aList || r.requestOptions.path == _detail) {
        switch (fault) {
          case 'public': r.headers.set('Cache-Control', 'public');
          case 'duplicate': r.headers.set('Cache-Control', ['no-store','no-store']);
          case 'range': r.headers.set('Content-Range', 'bytes 0-9/10');
          case 'age': r.headers.set('Age', '1');
          case 'media': r.headers.set('Content-Type', 'text/html');
          case 'length': r.headers.set('Content-Length', '1');
          case 'encoding': r.headers.set('Content-Encoding', 'br');
        }
      }
      h.next(r);
    }));
    await signIn(adapter);
    final selected = (await directory.staffGradeScales(a, cancel: CancelToken())).rows.single;
    for (final value in ['public','duplicate','range','age','media','length','encoding']) {
      fault = value;
      final before = adapter.requests.length;
      await expectLater(directory.staffGradeScales(a, cancel: CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
      await expectLater(directory.staffGradeScaleBands(a, selected, cancel: CancelToken()),
        failure(DirectoryFailureKind.invalidResponse));
      expect(adapter.requests.skip(before).map((r) => r.path),
        [membershipPath, _aList, membershipPath, _detail]);
    }
  });

  test('Unicode labels and native exact fixed precision remain unchanged', () async {
    final row = {..._row(1), 'label': 'विद्यालय'};
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_a]),
      _aList => (200, [row]),
      _detail => (200, {...row, 'bands': [
        {'minimumPercent': 66.01, 'gradeLabel': 'उत्कृष्ट'},
        {'minimumPercent': 0, 'gradeLabel': 'उत्तीर्ण'},
      ]}),
      _ => (404, null),
    });
    await signIn(adapter);
    final selected = (await directory.staffGradeScales(a, cancel: CancelToken())).rows.single;
    expect(selected.label, 'विद्यालय');
    final bands = await directory.staffGradeScaleBands(a, selected, cancel: CancelToken());
    expect(bands.map((b) => b.label), ['उत्कृष्ट','उत्तीर्ण']);
    expect(bands.map((b) => b.minimumPercent), ['66.01%','0%']);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });
  Future<void> tapGrade(WidgetTester tester, String text, {double step = 100}) async {
    final target = find.text(text).hitTestable();
    await tester.scrollUntilVisible(target, step, scrollable: find.byType(Scrollable).first);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> enterGrade(WidgetTester tester, String label, String value) async {
    final field = find.widgetWithText(TextField, label);
    await tester.scrollUntilVisible(field, 100, scrollable: find.byType(Scrollable).first);
    await tester.enterText(field, value);
    await tester.pumpAndSettle();
  }

  Future<void> fillGrade(WidgetTester tester, {required bool initial}) async {
    if (initial) await enterGrade(tester, 'Scale key', 'new-scale');
    await enterGrade(tester, 'New scale label', ' New scale ');
    await enterGrade(tester, 'Band 1 minimum percent', '99.99');
    await enterGrade(tester, 'Band 1 grade label', 'High');
    await tapGrade(tester, 'Add grading band');
    await enterGrade(tester, 'Band 2 minimum percent', '0');
    await enterGrade(tester, 'Band 2 grade label', 'Base');
    await tapGrade(tester, 'Review proposed version');
  }

  for (final initial in [true, false]) {
    testWidgets('deliberate ${initial ? 'initial' : 'next'} grade version: exact review then one CAS', (tester) async {
      Map<String, Object?>? saved;
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath) return (200, [_a]);
        if (r.path == _aList && r.method == 'GET') return (200, [_row(1)]);
        if (r.path == _detail) return (200, _exact());
        if (r.path == _aList && r.method == 'POST') {
          final input = jsonDecode(r.data as String) as Map<String, Object?>;
          saved = {
            'id': _id(2), 'key': input['key'], 'label': input['label'],
            'version': (input['expectedVersion'] as int) + 1, 'bands': input['bands'],
          };
          return (201, saved);
        }
        if (r.path == '$_aList/${_id(2)}') return (200, saved);
        return (404, null);
      });
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      if (initial) {
        await tapGrade(tester, 'Review an initial grading scale version');
      } else {
        await tester.tap(find.text('School scale 1'));
        await tester.pumpAndSettle();
        await tapGrade(tester, 'Review a next grading scale version');
        expect(find.textContaining('Selected existing version:'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'Scale key'), findsNothing);
      }
      await fillGrade(tester, initial: initial);
      expect(find.text('Expected current version: ${initial ? 0 : 2}'), findsOneWidget);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await tapGrade(tester, 'I confirm this exact immutable version.');
      await tapGrade(tester, 'Confirm version creation');
      expect(find.text('New immutable grading scale version recorded.'), findsOneWidget);
      final write = adapter.requests.singleWhere((r) => r.method == 'POST');
      expect(jsonDecode(write.data as String), {
        'key': initial ? 'new-scale' : 'scale-1', 'label': 'New scale',
        'expectedVersion': initial ? 0 : 2,
        'bands': [
          {'minimumPercent': 99.99, 'gradeLabel': 'High'},
          {'minimumPercent': 0, 'gradeLabel': 'Base'},
        ],
      });
      expect(adapter.requests.where((r) => r.path == '$_aList/${_id(2)}'), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _aList && r.method == 'GET'), hasLength(1));
      expect(find.text('Confirm version creation'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('uncertain grade receipt permits only known exact GET check', (tester) async {
    Map<String, Object?>? saved;
    var failPoint = true;
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, [_a]);
      if (r.path == _aList && r.method == 'GET') return (200, [_row(1)]);
      if (r.path == _aList && r.method == 'POST') {
        final input = jsonDecode(r.data as String) as Map<String, Object?>;
        saved = {'id': _id(2), 'key': input['key'], 'label': input['label'], 'version': 1, 'bands': input['bands']};
        return (201, saved);
      }
      if (r.path == '$_aList/${_id(2)}') return failPoint ? (503, null) : (200, saved);
      return (404, null);
    });
    await mount(tester, adapter);
    await open(tester, 'Oak Grove');
    await tapGrade(tester, 'Review an initial grading scale version');
    await fillGrade(tester, initial: true);
    await tapGrade(tester, 'I confirm this exact immutable version.');
    await tapGrade(tester, 'Confirm version creation');
    expect(find.textContaining('Do not submit again.'), findsOneWidget);
    expect(find.text('Confirm version creation'), findsNothing);
    failPoint = false;
    await tapGrade(tester, 'Check exact recorded version');
    expect(find.textContaining('not proof of the original submission response'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    expect(adapter.requests.where((r) => r.path == _aList && r.method == 'GET'), hasLength(1));
    expect(adapter.requests.where((r) => r.path == '$_aList/${_id(2)}'), hasLength(2));
    expect(find.text('Check exact recorded version'), findsNothing);
  });

  for (final loss in ['rotation', 'raw suspension', 'idle expiry']) {
    testWidgets('reviewed grade proposal clears on $loss without a write or automatic read', (tester) async {
      final adapter = DirectoryAdapter((r) => switch (r.path) {
        membershipPath => (200, [_a]),
        _aList => (200, [_row(1)]),
        _detail => (200, _exact()),
        _ => (404, null),
      });
      await mount(tester, adapter);
      await open(tester, 'Oak Grove');
      await tapGrade(tester, 'Review an initial grading scale version');
      await fillGrade(tester, initial: true);
      expect(find.text('Proposed label: New scale'), findsOneWidget);
      final before = adapter.requests.length;
      if (loss == 'rotation') {
        final old = await session.access();
        await session.access(rejected: old);
      } else if (loss == 'raw suspension') {
        session.suspendProtectedReads();
      } else {
        clock = clock.add(const Duration(days: 1));
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.pumpAndSettle();
      expect(find.text('Grading scale review access changed'), findsOneWidget);
      expect(find.text('Proposed label: New scale'), findsNothing);
      expect(find.text('Confirm version creation'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests, hasLength(before));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('invalid manual coverage cannot reach review or send', (tester) async {
    final adapter = DirectoryAdapter((r) => switch (r.path) {
      membershipPath => (200, [_a]),
      _aList => (200, [_row(1)]),
      _ => (404, null),
    });
    await mount(tester, adapter);
    await open(tester, 'Oak Grove');
    await tapGrade(tester, 'Review an initial grading scale version');
    await enterGrade(tester, 'Scale key', 'new-scale');
    await enterGrade(tester, 'New scale label', 'New scale');
    await enterGrade(tester, 'Band 1 minimum percent', '90.01');
    await enterGrade(tester, 'Band 1 grade label', 'High');
    final before = adapter.requests.length;
    await tapGrade(tester, 'Review proposed version');
    expect(find.textContaining('Review unavailable.'), findsOneWidget);
    expect(find.text('Confirm version creation'), findsNothing);
    expect(adapter.requests, hasLength(before));
  });

  testWidgets('held version POST after bearer rotation cannot expose receipt or resend', (tester) async {
    final held = Completer<(int, Object?)>();
    Map<String, Object?>? saved;
    final adapter = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, [_a]);
      if (r.path == _aList && r.method == 'GET') return (200, [_row(1)]);
      if (r.path == _aList && r.method == 'POST') {
        final input = jsonDecode(r.data as String) as Map<String, Object?>;
        saved = {'id': _id(2), 'key': input['key'], 'label': input['label'], 'version': 1, 'bands': input['bands']};
        return held.future;
      }
      if (r.path == '$_aList/${_id(2)}') return (200, saved);
      return (404, null);
    });
    await mount(tester, adapter);
    await open(tester, 'Oak Grove');
    await tapGrade(tester, 'Review an initial grading scale version');
    await fillGrade(tester, initial: true);
    await tapGrade(tester, 'I confirm this exact immutable version.');
    final button = find.text('Confirm version creation').hitTestable();
    await tester.scrollUntilVisible(button, 100, scrollable: find.byType(Scrollable).first);
    await tester.tap(button);
    for (var i = 0; i < 20 && adapter.requests.last.method != 'POST'; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final write = adapter.requests.last;
    expect(write.method, 'POST');
    final before = adapter.requests.length;
    final old = await session.access();
    await session.access(rejected: old);
    await tester.pumpAndSettle();
    expect(find.text('Grading scale review access changed'), findsOneWidget);
    held.complete((201, saved));
    await tester.pumpAndSettle();
    expect(find.text('New immutable grading scale version recorded.'), findsNothing);
    expect(find.text('Confirm version creation'), findsNothing);
    expect(find.text('Check exact recorded version'), findsNothing);
    expect(adapter.requests, hasLength(before));
    expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    expect(adapter.requests.where((r) => r.path == '$_aList/${_id(2)}'), isEmpty);
  });

}
