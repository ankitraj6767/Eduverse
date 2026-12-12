import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, FilledButton, Scrollable, Size, TextField;

import 'academic_browse_test.dart'
    show
        firstClass,
        firstClassesPath,
        firstId,
        firstYear,
        secondYear,
        yearsPath;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _schoolPath = '/api/v1/me/schools';
const _calendar = '/api/v1/schools/$schoolId/calendar-events';
final _agenda = '$firstClassesPath/${firstClass['id']}/agenda';
const _schoolDay = '2028-02-29';
const _title = 'Synthetic closure preparation';
const _id = 'f74b1897-09bc-4f4e-865e-000000000002';
const _beforeId = 'f74b1897-09bc-4f4e-865e-000000000001';
const _entry = 'Draft class closure';
const _review = 'Review closure draft';
const _submit = 'Save private draft';
const _saved =
    'Private class closure draft saved. It was verified as unpublished.';

Map<String, Object?> _input([String day = _schoolDay]) => {
  'yearId': firstId,
  'classId': firstClass['id'],
  'title': _title,
  'kind': 'CLOSURE',
  'startsOn': day,
  'endsOn': day,
};

Map<String, Object?> _receipt([String day = _schoolDay]) => {
  ..._input(day),
  'id': _id,
  'state': 'DRAFT',
  'revision': 0,
  'yearLabel': 'Year One',
  'classLabel': 'Grade One',
  'section': 'A',
};

ResponseBody _json(
  int status,
  Object? raw, {
  Map<String, List<String>> extra = const {},
}) => ResponseBody.fromString(
  jsonEncode(raw),
  status,
  headers: {
    'content-type': ['application/json'],
    'cache-control': ['no-store'],
    ...extra,
  },
);

class _CalendarRequests extends DirectoryAdapter {
  _CalendarRequests({
    this.manage = true,
    this.writeEnabled = true,
    this.onPost,
    this.onExact,
  }) : super((_) => (404, null));

  bool manage;
  bool writeEnabled;
  int agendaStatus = 200;
  int posts = 0;
  int exactReads = 0;
  bool changedClassProof = false;
  bool revokeDuringAgenda = false;
  final FutureOr<ResponseBody> Function()? onPost;
  final FutureOr<ResponseBody> Function()? onExact;

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(r);
    if (r.path == _calendar && r.method == 'POST') {
      expect(r.queryParameters, isEmpty);
      expect(r.data, _input());
      expect(data, isNotNull);
      expect(r.headers['Authorization'], 'Bearer access-initial');
      expect(r.headers['Cache-Control'], 'no-store');
      expect(r.followRedirects, isFalse);
      posts++;
      return onPost?.call() ?? _json(201, _receipt());
    }
    expect(r.method, 'GET');
    expect(data, isNull);
    if (r.path == _calendar) {
      expect(r.queryParameters, {
        'from': _schoolDay,
        'to': _schoolDay,
        'limit': 1,
        'after': _beforeId,
      });
      expect(r.followRedirects, isFalse);
      exactReads++;
      return onExact?.call() ?? _json(200, [_receipt()]);
    }
    if (r.path == _agenda) {
      final day = r.queryParameters['from'];
      expect(day, r.queryParameters['to']);
      expect(r.queryParameters.keys, unorderedEquals(['from', 'to']));
      if (changedClassProof) return _json(404, null);
      if (revokeDuringAgenda) manage = false;
      return _json(agendaStatus, {
        'from': day,
        'to': day,
        'timezone': 'Asia/Kolkata',
        'calendar': writeEnabled ? {'items': [], 'truncated': false} : null,
        'exams': null,
      });
    }
    return switch (r.path) {
      _schoolPath => _json(200, [
        {
          ...allowedSchool,
          'permissions': [
            'academics.read',
            manage ? 'calendar.manage' : 'calendar.read',
          ],
        },
      ]),
      yearsPath => _json(200, [firstYear, secondYear]),
      firstClassesPath => _json(200, [firstClass]),
      _ => _json(404, null),
    };
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      125,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, _CalendarRequests adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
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
    for (final target in [
      'Oak Grove',
      'Academic years and classes',
      'Year One',
      'Grade One',
    ]) {
      await tap(tester, target);
    }
  }

  Future<void> edit(WidgetTester tester, {String day = _schoolDay}) async {
    for (final (label, value) in [
      ('Closure title', _title),
      ('School date', day),
    ]) {
      final field = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
      );
      await tester.scrollUntilVisible(
        field.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, value);
    }
  }

  Future<void> prepare(WidgetTester tester) async {
    await tap(tester, _entry);
    await edit(tester);
    await tap(tester, _review);
    expect(find.text(_submit), findsOneWidget);
  }

  testWidgets(
    'staff saves one reviewed private closure for the exact class and leap day',
    (tester) async {
      final adapter = _CalendarRequests();
      await open(tester, adapter);
      expect(find.text(_entry), findsOneWidget);
      tester.view.physicalSize = const Size(320, 850);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await prepare(tester);
      expect(adapter.posts, 0);
      expect(find.textContaining('February 29, 2028'), findsOneWidget);
      expect(
        find.textContaining('Grade One · Section A · Year One'),
        findsOneWidget,
      );
      expect(find.text(_title), findsOneWidget);
      final duplicate = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, _submit))
          .onPressed!;
      await tap(tester, _submit, settle: false);
      duplicate();
      for (var i = 0; i < 25 && adapter.posts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.posts, 1);
      await tester.pumpAndSettle();
      expect(find.text(_saved), findsOneWidget);
      expect(find.textContaining(_id), findsNothing);
      expect(find.text('Publish'), findsNothing);
      expect(adapter.exactReads, 1);
      expect(adapter.requests.where((r) => r.path == _agenda), hasLength(2));
      expect(adapter.requests.where((r) => r.method != 'GET'), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('read-only calendar never offers the draft tool', (tester) async {
    final adapter = _CalendarRequests(manage: false);
    await open(tester, adapter);
    expect(find.text('Class agenda'), findsOneWidget);
    expect(find.text(_entry), findsNothing);
    expect(adapter.posts, 0);
  });

  testWidgets(
    'date outside the selected year is refused before further requests',
    (tester) async {
      final adapter = _CalendarRequests();
      await open(tester, adapter);
      await tap(tester, _entry);
      await edit(tester, day: '2028-02-28');
      final mark = adapter.requests.length;
      await tap(tester, _review);
      expect(find.textContaining('within this academic year'), findsOneWidget);
      expect(find.text(_submit), findsNothing);
      expect(adapter.requests.length, mark);
    },
  );

  for (final status in [206, 200]) {
    testWidgets(
      'missing or partial exact day proof never allows review $status',
      (tester) async {
        final adapter = _CalendarRequests(writeEnabled: false)
          ..agendaStatus = status;
        await open(tester, adapter);
        await tap(tester, _entry);
        await edit(tester);
        await tap(tester, _review);
        expect(find.text(_submit), findsNothing);
        expect(adapter.posts, 0);
      },
    );
  }

  testWidgets(
    'removed year or class between review and confirm prevents POST',
    (tester) async {
      final adapter = _CalendarRequests();
      await open(tester, adapter);
      await prepare(tester);
      adapter.changedClassProof = true;
      await tap(tester, _submit);
      expect(find.textContaining('Access to draft a closure'), findsOneWidget);
      expect(find.text(_title), findsNothing);
      expect(find.text(_saved), findsNothing);
      expect(adapter.posts, 0);
    },
  );

  testWidgets('loss of manage during live class proof stops before POST', (
    tester,
  ) async {
    final adapter = _CalendarRequests();
    await open(tester, adapter);
    await prepare(tester);
    adapter.revokeDuringAgenda = true;
    await tap(tester, _submit);
    expect(find.textContaining('Access to draft a closure'), findsOneWidget);
    expect(find.text(_saved), findsNothing);
    expect(adapter.posts, 0);
    expect(adapter.requests.last.path, _schoolPath);
  });

  testWidgets(
    'school-wide or wrong class receipt never verifies exact creation',
    (tester) async {
      final adapter = _CalendarRequests(
        onPost: () => _json(201, {..._receipt(), 'classId': null}),
      );
      await open(tester, adapter);
      await prepare(tester);
      await tap(tester, _submit);
      expect(
        find.textContaining('This request cannot be identified'),
        findsOneWidget,
      );
      expect(find.text(_saved), findsNothing);
      expect(find.text('Check exact draft receipt'), findsNothing);
      expect(adapter.posts, 1);
      expect(adapter.exactReads, 0);
    },
  );

  for (final status in [503, 201]) {
    testWidgets(
      'missing or ranged receipt never guesses or replays draft $status',
      (tester) async {
        final adapter = _CalendarRequests(
          onPost: () => _json(
            status,
            _receipt(),
            extra: {
              if (status == 201) 'Content-Range': ['bytes 1-2/40'],
            },
          ),
        );
        await open(tester, adapter);
        await prepare(tester);
        await tap(tester, _submit);
        expect(
          find.textContaining('This request cannot be identified'),
          findsOneWidget,
        );
        expect(find.text(_saved), findsNothing);
        expect(find.text('Check exact draft receipt'), findsNothing);
        expect(find.text(_submit), findsNothing);
        expect(adapter.exactReads, 0);
        await tap(tester, 'Back to class tools');
        await tap(tester, 'Leave without confirming');
        await tap(tester, _entry);
        await edit(tester);
        await tap(tester, _review);
        expect(
          find.textContaining('This visit will not send it again.'),
          findsOneWidget,
        );
        expect(adapter.posts, 1);
        expect(adapter.exactReads, 0);
      },
    );
  }

  testWidgets(
    'known valid receipt permits only exact read after transient readback',
    (tester) async {
      var healthy = false;
      final adapter = _CalendarRequests(
        onExact: () => healthy ? _json(200, [_receipt()]) : _json(503, null),
      );
      await open(tester, adapter);
      await prepare(tester);
      await tap(tester, _submit);
      expect(find.textContaining('Check its exact receipt'), findsOneWidget);
      expect(find.text(_saved), findsNothing);
      expect(find.text(_submit), findsNothing);
      healthy = true;
      await tap(tester, 'Check exact draft receipt');
      expect(find.text(_saved), findsOneWidget);
      expect(adapter.exactReads, 2);
      expect(adapter.posts, 1);
    },
  );

  testWidgets(
    'relock after POST dispatch masks late receipt and never checks or resends',
    (tester) async {
      final pending = Completer<ResponseBody>();
      final adapter = _CalendarRequests(onPost: () => pending.future);
      await open(tester, adapter);
      await prepare(tester);
      await tap(tester, _submit, settle: false);
      for (var i = 0; i < 25 && adapter.posts == 0; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(adapter.posts, 1);
      final request = adapter.requests.last;
      expect(request.path, _calendar);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete(_json(201, _receipt()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_saved), findsNothing);
      expect(find.text(_title), findsNothing);
      expect(adapter.posts, 1);
      expect(adapter.exactReads, 0);
    },
  );
}
