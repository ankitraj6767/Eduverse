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
    show AppLifecycleState, Offset, Scrollable, Size, TextField;

import 'assigned_classes_test.dart' show firstAssignment, myClassesPath;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _membership = '/api/v1/me/schools';
const _decide = 'attendance.corrections.decide';
const _day = '2026-12-09';
const _nextDay = '2026-12-10';
const _schoolClass = 'My assigned Grade One';
const _entry = 'Attendance correction review';
const _read = 'Read correction records';
const _positive = 'Review learner';
const _first = 'First page entry';
const _second = 'Deferred second page entry';
const _empty = 'No correction records were returned on this verified page.';
const _unknown = 'The exact correction records could not be verified';
const _denied = 'Access no longer available';
const _student = 'dc72a4ad-2d28-415f-8d2a-000000000007';
const _reason = 'Corrected school sign-in entry. <b>Plain text</b>';
final _classPath =
    '/api/v1/schools/$schoolId/academic-years/${firstAssignment['yearId']}/classes/${firstAssignment['classId']}';
String _queue(String date) => '$_classPath/attendance/$date/corrections';
final _list = _queue(_day);
final _caps = '$_list/capabilities';

final _assignment = {
  ...firstAssignment,
  'startsOn': '2026-08-01', 'endsOn': '2027-06-30',
  // Reviewer has no attendance marking or requester authority.
  'canMarkAttendance': false,
};

const _labels = {
  'canRequest': false,
  'canDecide': true,
  'requiresApprovalForExisting': true,
  'classLabel': _schoolClass,
  'section': 'A',
  'yearLabel': 'Assigned year',
};

String _correctionId(int i) =>
    'ca72a4ad-2d28-415f-8d2a-${i.toString().padLeft(12, '0')}';

Map<String, Object?> _row(
  int i, {
  String? name = _positive,
  bool approved = false,
}) => {
  'id': _correctionId(i),
  'studentId': _student,
  'studentName': name,
  'originalStatus': 'ABSENT',
  'requestedStatus': 'LATE',
  'originalRevision': 2,
  'state': approved ? 'APPROVED' : 'PENDING',
  'revision': approved ? 1 : 0,
  'reason': _reason,
  'decisionReason': approved ? 'Read the missing arrival record.' : null,
  'canDecide': !approved,
};

ResponseBody _wire(
  Object? body, {
  int status = 200,
  bool range = false,
  bool private = true,
  String media = 'application/json',
  String? raw,
}) => ResponseBody.fromString(
  raw ?? jsonEncode(body),
  status,
  headers: {
    'content-type': [media],
    if (private) 'cache-control': ['no-store'],
    if (range) 'content-range': ['bytes 0-9/10'],
  },
);

class _ReviewFake implements HttpClientAdapter {
  _ReviewFake({this.grants = const [_decide]});

  List<String> grants;
  final calls = <RequestOptions>[];
  int listReads = 0;
  bool assigned = true;
  bool disableAfter = false;
  bool revokeAfter = false;
  bool noStoreAssignment = false;
  int windowStatus = 200;
  Object? labels = _labels;
  FutureOr<ResponseBody> Function(RequestOptions r)? reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    if (options.method != 'GET') return _wire(null, status: 405);
    final path = options.path;
    if (path == _membership) {
      return _wire([
        {
          ...allowedSchool,
          'permissions': revokeAfter && listReads > 0 ? [] : grants,
        },
      ]);
    }
    if (path == myClassesPath) {
      return _wire(
        assigned && !(disableAfter && listReads > 0) ? [_assignment] : [],
        private: !noStoreAssignment,
      );
    }
    if (path == _caps || path == '${_queue(_nextDay)}/capabilities') {
      if (windowStatus != 200) return _wire(null, status: windowStatus);
      return _wire(labels);
    }
    if (path == _list || path == _queue(_nextDay)) {
      listReads++;
      final chosen = reply;
      return chosen == null
          ? _wire([_row(1), _row(2, name: null, approved: true)])
          : await chosen(options);
    }
    return _wire(null, status: 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<void> tapText(
    WidgetTester t,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    if (target.evaluate().isEmpty) {
      try {
        await t.scrollUntilVisible(
          target,
          110,
          maxScrolls: 35,
          scrollable: find.byType(Scrollable).first,
        );
      } on StateError {
        fail(
          'Could not find "$label" in the ordinary assigned-class workspace.',
        );
      }
    }
    expect(target, findsOneWidget);
    await t.tap(target);
    if (settle) await t.pumpAndSettle();
  }

  Future<void> openClass(
    WidgetTester t,
    _ReviewFake api, {
    bool narrow = false,
  }) async {
    if (narrow) {
      t.view.physicalSize = const Size(320, 680);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    addTearDown(() {
      session.dispose();
      dio.close(force: true);
    });
    await session.restore();
    await session.signIn();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, SchoolDirectory(dio, session)),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await t.pumpAndSettle();
    await tapText(t, 'Oak Grove');
    await tapText(t, 'My classes');
    await tapText(t, _schoolClass);
  }

  Future<void> inputDay(
    WidgetTester t,
    String day, {
    bool settle = true,
  }) async {
    final field = find.byType(TextField);
    if (field.hitTestable().evaluate().isEmpty) {
      await t.scrollUntilVisible(
        field.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await t.enterText(field, day);
    await t.pumpAndSettle();
    await tapText(t, _read, settle: settle);
  }

  testWidgets(
    'DECIDE-only assigned reviewer opens exact day read only at phone width',
    (t) async {
      final api = _ReviewFake();
      await openClass(t, api, narrow: true);
      await tapText(t, _entry);
      expect(api.listReads, 0);
      api.calls.clear();
      await inputDay(t, _day);

      final row = find.text(_positive);
      if (row.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          row,
          105,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(row, findsOneWidget);
      expect(find.text('Review state: Pending review'), findsOneWidget);
      expect(find.text('Recorded at request: Absent'), findsOneWidget);
      expect(find.text('Requested change: Late'), findsOneWidget);
      expect(find.text('Request reason: $_reason'), findsWidgets);
      final reviewed = find.text(
        'Recorded review reason: Read the missing arrival record.',
      );
      if (reviewed.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          reviewed,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(reviewed, findsOneWidget);
      expect(find.textContaining(_student), findsNothing);
      expect(find.textContaining(_correctionId(1)), findsNothing);
      expect(find.text('Approve correction'), findsNothing);
      expect(find.text('Reject correction'), findsNothing);
      expect(find.text('Request correction'), findsNothing);
      expect(t.takeException(), isNull);
      expect(api.calls.map((r) => r.path), [
        _membership,
        myClassesPath,
        _caps,
        _list,
        _membership,
        myClassesPath,
        _caps,
      ]);
      expect(
        api.calls.every(
          (r) =>
              r.method == 'GET' &&
              r.data == null &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'request and broad management but no DECIDE never open the reviewer tool',
    (t) async {
      final api = _ReviewFake(
        grants: ['attendance.corrections.request', 'attendance.manage'],
      );
      await openClass(t, api);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await t.pumpAndSettle();
      expect(find.text(_entry), findsNothing);
      expect(api.calls.where((r) => r.path.contains('/corrections')), isEmpty);
    },
  );

  testWidgets(
    'invalid or unverified assignment/date/capability never probes correction list',
    (t) async {
      final api = _ReviewFake();
      await openClass(t, api);
      await tapText(t, _entry);
      await inputDay(t, '2026-02-30');
      expect(find.textContaining('Enter a valid YYYY-MM-DD'), findsOneWidget);
      expect(api.listReads, 0);
      api.noStoreAssignment = true;
      await inputDay(t, _day);
      expect(find.text(_unknown), findsOneWidget);
      expect(api.calls.last.path, myClassesPath);
      expect(api.calls.where((r) => r.path == _caps), isEmpty);
      await tapText(t, 'Change school date');
      api.noStoreAssignment = false;
      api.labels = {..._labels, 'section': 'Another section'};
      await inputDay(t, _day);
      expect(find.text(_denied), findsOneWidget);
      expect(api.calls.last.path, _caps);
      expect(api.listReads, 0);
      await tapText(t, 'Change school date');
      api.labels = {..._labels, 'canRequest': true, 'canDecide': false};
      await inputDay(t, _day);
      expect(find.text(_denied), findsOneWidget);
      expect(api.listReads, 0);
      await tapText(t, 'Change school date');
      api.labels = _labels;
      api.windowStatus = 400;
      await inputDay(t, _day);
      expect(find.text(_unknown), findsOneWidget);
      expect(api.calls.last.path, _caps);
      expect(api.listReads, 0);
      expect(find.text(_empty), findsNothing);
    },
  );

  testWidgets(
    'partial and inconsistent rows never look empty; only verified empty on retry',
    (t) async {
      final api = _ReviewFake();
      await openClass(t, api);
      await tapText(t, _entry);
      final json = jsonEncode([_row(1)]);
      final controls = [
        _wire([], status: 206),
        _wire([], range: true),
        _wire([], private: false),
        _wire([], media: 'text/html'),
        _wire([_row(2), _row(1)]),
        _wire([_row(1), _row(1)]),
        _wire([
          {..._row(1, approved: true), 'canDecide': true},
        ]),
        _wire(
          null,
          raw: json.replaceFirst(
            '"reason":',
            r'"reas\u006fn":"changed","reason":',
          ),
        ),
      ];
      for (var index = 0; index < controls.length; index++) {
        api.reply = (_) => controls[index];
        if (index == 0) {
          await inputDay(t, _day);
        } else {
          await tapText(t, 'Try again');
        }
        expect(find.text(_unknown), findsOneWidget, reason: 'control $index');
        expect(find.text(_empty), findsNothing);
        expect(find.text(_positive), findsNothing);
      }
      api.reply = (_) => _wire([]);
      await tapText(t, 'Try again');
      expect(find.text(_empty), findsOneWidget);
      expect(find.text(_unknown), findsNothing);
      expect(api.listReads, controls.length + 1);
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'late assignment and reviewer denial never display received private rows',
    (t) async {
      final api = _ReviewFake()..disableAfter = true;
      await openClass(t, api);
      await tapText(t, _entry);
      await inputDay(t, _day);
      expect(find.text(_denied), findsOneWidget);
      expect(find.text(_positive), findsNothing);
      expect(api.calls.last.path, myClassesPath);
      expect(api.listReads, 1);
      await tapText(t, 'Change school date');
      api.disableAfter = false;
      final prior = api.listReads;
      api.reply = (_) {
        api.revokeAfter = true;
        return _wire([_row(1)]);
      };
      await inputDay(t, _day);
      expect(find.text(_denied), findsOneWidget);
      expect(find.text(_positive), findsNothing);
      expect(api.calls.last.path, _membership);
      expect(api.listReads, prior + 1);
    },
  );

  testWidgets(
    'review pagination and changing date preserve exact authorized scope only',
    (t) async {
      final api = _ReviewFake()
        ..reply = (r) {
          if (r.path != _list) return _wire([]);
          if (r.queryParameters['after'] != null) {
            return _wire([_row(16, name: _second)]);
          }
          return _wire(
            List.generate(
              16,
              (i) => _row(
                i + 1,
                name: i == 0
                    ? _first
                    : i == 15
                    ? _second
                    : 'Synthetic row ${i + 1}',
              ),
            ),
          );
        };
      await openClass(t, api);
      await tapText(t, _entry);
      await inputDay(t, _day);
      expect(find.text(_first), findsOneWidget);
      expect(find.text(_second), findsNothing);
      await tapText(t, 'Next page');
      expect(find.text(_second), findsOneWidget);
      expect(find.text(_first), findsNothing);
      await tapText(t, 'Change school date');
      expect(find.text(_day), findsOneWidget);
      await inputDay(t, _nextDay);
      expect(find.text(_empty), findsOneWidget);
      expect(find.text(_second), findsNothing);
      final queries = api.calls
          .where((r) => r.path.endsWith('/corrections'))
          .toList();
      expect(queries.map((r) => r.path), [_list, _list, _queue(_nextDay)]);
      expect(queries.map((r) => r.queryParameters), [
        {'limit': 16},
        {'limit': 16, 'after': _correctionId(15)},
        {'limit': 16},
      ]);
    },
  );

  testWidgets(
    'exact selected correction rechecks row and never reverts a terminal result',
    (t) async {
      final api = _ReviewFake()
        ..reply = (r) => _wire([_row(1)]);
      await openClass(t, api);
      await tapText(t, _entry);
      await inputDay(t, _day);
      api.calls.clear();
      await tapText(t, 'Open exact correction');
      expect(find.text('Exact recorded correction'), findsOneWidget);
      expect(find.text(_positive), findsOneWidget);
      expect(api.calls.map((r) => r.path), [
        _membership,
        myClassesPath,
        _caps,
        _list,
        _membership,
        myClassesPath,
        _caps,
      ]);
      final read = api.calls.singleWhere((r) => r.path == _list);
      expect(read.queryParameters, {
        'limit': 1,
        'after': _correctionId(0),
      });

      api.reply = (_) => _wire([_row(1, approved: true)]);
      await tapText(t, 'Refresh exact correction');
      expect(find.text('Review state: Approved'), findsOneWidget);
      api.reply = (_) => _wire([_row(1)]);
      await tapText(t, 'Refresh exact correction');
      expect(
        find.text('This exact correction could not be verified'),
        findsOneWidget,
      );
      expect(find.text(_positive), findsNothing);
      expect(find.text('Review state: Pending review'), findsNothing);
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
      expect(find.text('Approve correction'), findsNothing);
      expect(find.text('Reject correction'), findsNothing);
    },
  );

  testWidgets(
    'exact read never shows a replacement row or a late revoked result',
    (t) async {
      final api = _ReviewFake()..reply = (_) => _wire([_row(1)]);
      await openClass(t, api);
      await tapText(t, _entry);
      await inputDay(t, _day);

      api.reply = (_) => _wire([_row(2, name: 'Unselected learner')]);
      await tapText(t, 'Open exact correction');
      expect(
        find.text('This exact correction could not be verified'),
        findsOneWidget,
      );
      expect(find.text(_positive), findsNothing);
      expect(find.text('Unselected learner'), findsNothing);

      api.reply = (_) => _wire([
        {..._row(1), 'canDecide': false},
      ]);
      await tapText(t, 'Try again');
      final ineligible = find.text(
        'The server does not currently list this request as eligible for your review.',
      );
      if (ineligible.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          ineligible,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(ineligible, findsOneWidget);
      expect(find.text('Approve correction'), findsNothing);
      expect(find.text('Reject correction'), findsNothing);

      api.reply = (_) {
        api.revokeAfter = true;
        return _wire([_row(1)]);
      };
      await tapText(t, 'Refresh exact correction');
      expect(find.text(_denied), findsOneWidget);
      expect(find.text(_positive), findsNothing);
      expect(api.calls.last.path, _membership);
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'relock cancels pending private review with no stale row or automatic replay',
    (t) async {
      final pending = Completer<ResponseBody>();
      final api = _ReviewFake()..reply = (_) => pending.future;
      await openClass(t, api);
      await tapText(t, _entry);
      await inputDay(t, _day, settle: false);
      for (var i = 0; i < 25 && api.listReads == 0; i++) {
        await t.pump(const Duration(milliseconds: 40));
      }
      expect(api.listReads, 1);
      final sent = api.calls.last;
      expect(sent.path, _list);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(sent.cancelToken?.isCancelled, isTrue);
      pending.complete(_wire([_row(1)]));
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text(_positive), findsNothing);
      expect(api.listReads, 1);
    },
  );
}
