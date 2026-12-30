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

import 'academic_browse_test.dart' show firstClass, firstClassesPath, firstYear, yearsPath;
import 'assigned_classes_test.dart' show firstAssignment, myClassesPath;
import 'workspace_directory_test.dart' show allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, issued, MemoryVault, now;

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
  FutureOr<ResponseBody> Function(RequestOptions r)? decisionReply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    final path = options.path;
    if (options.method == 'PUT' &&
        path == '$_list/${_correctionId(1)}/decision' &&
        decisionReply != null) {
      return await decisionReply!(options);
    }
    if (options.method != 'GET') return _wire(null, status: 405);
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


const _managedGrants = [
  'academics.read', 'students.read', 'attendance.read', 'attendance.manage', _decide,
];
final _managedYear = {...firstYear, 'startsOn': '2026-08-01', 'endsOn': '2027-06-30'};
final _managedPath = "$firstClassesPath/${firstClass['id']}/attendance/$_day/corrections";
final _managedLabels = {
  ..._labels, 'classLabel': firstClass['label'], 'yearLabel': firstYear['label'],
};

class _ManagedCorrectionFake implements HttpClientAdapter {
  List<String> grants = _managedGrants;
  final calls = <RequestOptions>[];
  int listReads = 0;
  bool revokeAfter = false;
  bool badLabels = false;
  bool privateList = true;
  bool wrongExact = false;
  Completer<ResponseBody>? pending;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? data, Future<void>? cancel) async {
    calls.add(options);
    if (options.method != 'GET') return _wire(null, status: 405);
    if (options.path == _membership) {
      return _wire([{
        ...allowedSchool,
        'permissions': revokeAfter && listReads > 0
            ? grants.where((grant) => grant != 'attendance.manage').toList()
            : grants,
      }]);
    }
    if (options.path == yearsPath) return _wire([_managedYear]);
    if (options.path == firstClassesPath) return _wire([firstClass]);
    if (options.path == '$_managedPath/capabilities') {
      return _wire(badLabels ? {..._managedLabels, 'section': 'Other'} : _managedLabels);
    }
    if (options.path == _managedPath) {
      listReads++;
      if (pending case final wait?) return await wait.future;
      final exact = options.queryParameters['limit'] == 1;
      return _wire([_row(exact && wrongExact ? 2 : 1)], private: privateList);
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

  const decisionReason = 'Reviewed the synthetic school record.';
  const verified =
      'Recorded decision verified. This is not a current attendance mark.';
  const uncertain =
      'The decision could not be verified. Check the exact record; do not resend.';

  Map<String, Object?> decided(String decision) => {
    ..._row(1, approved: true),
    'state': decision == 'APPROVE' ? 'APPROVED' : 'REJECTED',
    'decisionReason': decisionReason,
  };

  Future<void> reviewDecision(
    WidgetTester t,
    _ReviewFake api, {
    String decision = 'APPROVE',
  }) async {
    await openClass(t, api);
    await tapText(t, _entry);
    await inputDay(t, _day);
    await tapText(t, 'Open exact correction');
    await tapText(
      t,
      decision == 'APPROVE' ? 'Review approval' : 'Review rejection',
    );
    final field = find.byType(TextField);
    if (field.hitTestable().evaluate().isEmpty) {
      await t.scrollUntilVisible(
        field.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await t.enterText(field, decisionReason);
    await t.pumpAndSettle();
    await tapText(t, 'Review decision');
    expect(api.calls.where((r) => r.method != 'GET'), isEmpty);
  }

  for (final decision in ['APPROVE', 'REJECT']) {
    testWidgets('confirmed $decision checks a terminal receipt and exact readback',
        (t) async {
      final api = _ReviewFake()..reply = (_) => _wire([_row(1)]);
      api.decisionReply = (_) {
        api.reply = (_) => _wire([decided(decision)]);
        return _wire(decided(decision));
      };
      await reviewDecision(t, api, decision: decision);
      api.calls.clear();
      await tapText(t, 'Confirm decision');
      expect(find.text(verified), findsOneWidget);
      final writes = api.calls.where((r) => r.method != 'GET').toList();
      expect(writes, hasLength(1));
      final write = writes.single;
      expect(write.method, 'PUT');
      expect(write.path, '$_list/${_correctionId(1)}/decision');
      expect(write.data, {
        'expectedRevision': 0,
        'decision': decision,
        'reason': decisionReason,
      });
      expect(write.followRedirects, isFalse);
      expect(write.headers['Cache-Control'], 'no-store');
      final index = api.calls.indexOf(write);
      expect(api.calls.take(index).map((r) => r.path), [
        _membership, myClassesPath, _caps, _list,
        _membership, myClassesPath, _caps,
      ]);
      expect(api.calls.skip(index + 1).map((r) => r.path), [
        _membership, myClassesPath, _caps, _list,
        _membership, myClassesPath, _caps,
      ]);
      await tapText(t, 'Check exact correction');
      expect(
        find.text(
          decision == 'APPROVE'
              ? 'Review state: Approved'
              : 'Review state: Rejected',
        ),
        findsOneWidget,
      );
      expect(api.calls.where((r) => r.method != 'GET'), hasLength(1));
    });
  }

  for (final mode in ['revoked', 'stale', 'foreign']) {
    testWidgets('$mode before confirmation sends no decision', (t) async {
      final api = _ReviewFake()..reply = (_) => _wire([_row(1)]);
      await reviewDecision(t, api);
      if (mode == 'revoked') {
        api.grants = [];
      } else if (mode == 'stale') {
        api.reply = (_) => _wire([decided('REJECT')]);
      } else {
        api.reply = (_) => _wire([_row(2, name: 'Unselected learner')]);
      }
      await tapText(t, 'Confirm decision');
      expect(find.text(verified), findsNothing);
      expect(find.textContaining('No decision was sent.'), findsOneWidget);
      expect(find.text('Unselected learner'), findsNothing);
      expect(api.calls.where((r) => r.method != 'GET'), isEmpty);
    });
  }

  for (final mode in ['malformed', 'lost', 'late revocation']) {
    testWidgets('$mode after send leaves decision unconfirmed without resend',
        (t) async {
      final api = _ReviewFake()..reply = (_) => _wire([_row(1)]);
      await reviewDecision(t, api);
      api.decisionReply = (_) {
        // Simulate a possible committed decision; only an independent
        // authoritative response can establish the subsequent record state.
        api.reply = (_) => _wire([decided('APPROVE')]);
        if (mode == 'malformed') {
          return _wire({...decided('APPROVE'), 'id': _correctionId(2)});
        }
        if (mode == 'lost') return _wire(null, status: 503);
        api.revokeAfter = true;
        return _wire(decided('APPROVE'));
      };
      await tapText(t, 'Confirm decision');
      expect(find.text(uncertain), findsOneWidget);
      expect(find.text(verified), findsNothing);
      expect(api.calls.where((r) => r.method != 'GET'), hasLength(1));
      await tapText(t, 'Check exact correction');
      if (mode == 'late revocation') {
        expect(find.text(_denied), findsOneWidget);
        expect(find.text(_positive), findsNothing);
      } else {
        expect(find.text('Review state: Approved'), findsOneWidget);
      }
      expect(find.text(verified), findsNothing);
      expect(api.calls.where((r) => r.method != 'GET'), hasLength(1));
    });
  }

  testWidgets(
    'uncertain pending decision remains fenced after closing and reopening reviewer',
    (t) async {
      final api = _ReviewFake()..reply = (_) => _wire([_row(1)]);
      await reviewDecision(t, api);
      api.decisionReply = (_) => _wire(null, status: 503);
      await tapText(t, 'Confirm decision');
      expect(find.text(uncertain), findsOneWidget);
      expect(api.calls.where((r) => r.method != 'GET'), hasLength(1));

      // Deliberately dispose the review view while keeping the signed account
      // and directory alive. The server still returns a pending correction.
      await tapText(t, 'Back to correction records');
      await tapText(t, 'Change school date');
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await tapText(t, _entry);
      await inputDay(t, _day);
      await tapText(t, 'Open exact correction');
      expect(find.text('Review state: Pending review'), findsOneWidget);
      final fence = find.text(
        'A decision was attempted in this account session. Review the recorded result; do not resend.',
      );
      if (fence.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          fence,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(fence, findsOneWidget);
      expect(find.text('Review approval'), findsNothing);
      expect(find.text('Review rejection'), findsNothing);
      expect(api.calls.where((r) => r.method != 'GET'), hasLength(1));
    },
  );

  Future<(
    SchoolMembership,
    AssignedClass,
    AttendanceCorrectionReviewDay,
    AttendanceCorrectionReviewRow,
  )> exactDirectoryRow(SchoolDirectory directory) async {
    final school = (await directory.memberships()).single;
    final assigned = (await directory.myClasses(school)).single;
    final day = directory.selectAssignedCorrectionReviewDay(
      school,
      assigned,
      _day,
    )!;
    final page = await directory.assignedCorrectionReviewPage(
      school,
      assigned,
      day,
      cancel: CancelToken(),
    );
    final row = await directory.exactAssignedCorrectionReview(
      school,
      assigned,
      day,
      page.rows.single,
      cancel: CancelToken(),
    );
    return (school, assigned, day, row);
  }

  test('an uncertain decision fence survives foreground relock in same account',
      () async {
    final api = _ReviewFake();
    api.reply = (_) => _wire([_row(1)]);
    api.decisionReply = (_) => _wire(null, status: 503);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    addTearDown(() {
      session.dispose();
      dio.close(force: true);
    });
    await session.restore();
    await session.signIn();
    final directory = SchoolDirectory(dio, session);
    final (school, assigned, day, row) = await exactDirectoryRow(directory);
    final review = row.reviewDecision(
      AttendanceReviewDecision.approve,
      decisionReason,
    )!;
    final oldLease = await session.access();
    final generation = session.generation;
    await expectLater(
      directory.decideAssignedCorrection(
        school, assigned, day, review, cancel: CancelToken(),
      ),
      throwsA(AttendanceReviewDecisionIssue.unconfirmed),
    );
    expect(directory.hasAttemptedCorrectionDecision(row), isTrue);
    expect(api.calls.where((r) => r.method == 'PUT'), hasLength(1));

    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: true);
    expect(session.generation, generation);
    expect(session.isCurrent(oldLease), isFalse);
    final (newSchool, newAssigned, newDay, newRow) =
        await exactDirectoryRow(directory);
    expect(newRow.state, AttendanceCorrectionState.pending);
    expect(directory.hasAttemptedCorrectionDecision(newRow), isTrue);

    final another = newRow.reviewDecision(
      AttendanceReviewDecision.reject,
      decisionReason,
    )!;
    final before = api.calls.length;
    await expectLater(
      directory.decideAssignedCorrection(
        newSchool, newAssigned, newDay, another, cancel: CancelToken(),
      ),
      throwsA(AttendanceReviewDecisionIssue.unconfirmed),
    );
    expect(api.calls.length, before);
    expect(api.calls.where((r) => r.method == 'PUT'), hasLength(1));
  });

  test('new account generation clears old fence but cannot use old review or lease',
      () async {
    final api = _ReviewFake();
    api.reply = (_) => _wire([_row(1)]);
    api.decisionReply = (_) => _wire(null, status: 503);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final auth = FakeAuth();
    final session = WorkspaceSession(auth, MemoryVault(), now: () => now);
    addTearDown(() {
      session.dispose();
      dio.close(force: true);
    });
    await session.restore();
    await session.signIn();
    final directory = SchoolDirectory(dio, session);
    final (oldSchool, oldAssigned, oldDay, oldRow) =
        await exactDirectoryRow(directory);
    final oldLease = await session.access();
    final oldGeneration = session.generation;
    // Keep another unopened review handle as well as the attempted one.
    final untouchedOldReview = oldRow.reviewDecision(
      AttendanceReviewDecision.reject,
      decisionReason,
    )!;
    await expectLater(
      directory.decideAssignedCorrection(
        oldSchool,
        oldAssigned,
        oldDay,
        oldRow.reviewDecision(AttendanceReviewDecision.approve, decisionReason)!,
        cancel: CancelToken(),
      ),
      throwsA(AttendanceReviewDecisionIssue.unconfirmed),
    );
    expect(directory.hasAttemptedCorrectionDecision(oldRow), isTrue);

    await session.signOut();
    auth.login = issued('access-next', refresh: 'refresh-next');
    await session.signIn();
    expect(session.generation, isNot(oldGeneration));
    expect(session.isCurrent(oldLease), isFalse);
    await expectLater(
      session.access(rejected: oldLease),
      throwsA(isA<NoWorkspaceSession>()),
    );
    final beforeOld = api.calls.length;
    await expectLater(
      directory.decideAssignedCorrection(
        oldSchool, oldAssigned, oldDay, untouchedOldReview,
        cancel: CancelToken(),
      ),
      throwsA(AttendanceReviewDecisionIssue.denied),
    );
    expect(api.calls.length, beforeOld);

    final (newSchool, newAssigned, newDay, newRow) =
        await exactDirectoryRow(directory);
    expect(directory.hasAttemptedCorrectionDecision(oldRow), isFalse);
    expect(directory.hasAttemptedCorrectionDecision(newRow), isFalse);
    expect(newRow.state, AttendanceCorrectionState.pending);
    await expectLater(
      directory.decideAssignedCorrection(
        newSchool,
        newAssigned,
        newDay,
        newRow.reviewDecision(AttendanceReviewDecision.approve, decisionReason)!,
        cancel: CancelToken(),
      ),
      throwsA(AttendanceReviewDecisionIssue.unconfirmed),
    );
    final writes = api.calls.where((r) => r.method == 'PUT').toList();
    expect(writes, hasLength(2));
    expect(writes.first.headers['Authorization'], 'Bearer access-initial');
    expect(writes.last.headers['Authorization'], 'Bearer access-next');
    expect(directory.hasAttemptedCorrectionDecision(newRow), isTrue);
  });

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

  Future<(SchoolDirectory, SchoolMembership, AcademicYear, AcademicClass, WorkspaceSession)>
      managedDirectory(_ManagedCorrectionFake api) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    addTearDown(() { session.dispose(); dio.close(force: true); });
    await session.restore();
    await session.signIn();
    final directory = SchoolDirectory(dio, session);
    final school = (await directory.memberships()).single;
    final year = (await directory.academicYears(school)).single;
    final course = (await directory.academicClasses(school, year)).single;
    return (directory, school, year, course, session);
  }

  Future<void> openManagedClass(WidgetTester t, _ManagedCorrectionFake api) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    addTearDown(() {
      session.dispose();
      dio.close(force: true);
    });
    await session.restore();
    await session.signIn();
    final directory = SchoolDirectory(dio, session);
    await t.pumpWidget(ProviderScope(
      overrides: [workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory))],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await t.pumpAndSettle();
    for (final label in ['Oak Grove', 'Academic years and classes', 'Year One', 'Grade One']) {
      await tapText(t, label);
    }
    await tapText(t, _entry);
  }

  test('school-wide correction observation requires exact selected class and reads only', () async {
    final api = _ManagedCorrectionFake();
    final (directory, school, year, course, _) = await managedDirectory(api);
    final day = directory.selectManagedCorrectionObservationDay(school, year, course, _day)!;
    final page = await directory.managedCorrectionObservationPage(school, day, cancel: CancelToken());
    final row = page.rows.single;
    expect(row.studentName, _positive);
    expect(row.canReviewDecision, isFalse);
    expect(row.reviewDecision(AttendanceReviewDecision.approve, 'Synthetic observation'), isNull);
    final exact = await directory.exactManagedCorrectionObservation(
      school, day, row, cancel: CancelToken());
    expect(exact.sameCorrection(row), isTrue);
    expect(exact.canReviewDecision, isFalse);
    final reads = api.calls.where((call) => call.path == _managedPath).toList();
    expect(reads.map((call) => call.queryParameters['limit']), [16, 1]);
    expect(reads.last.queryParameters['after'], isNotNull);
    expect(reads.every((call) => !call.followRedirects && call.headers['Cache-Control'] == 'no-store'), isTrue);
    expect(api.calls.every((call) => call.method == 'GET' && call.path != myClassesPath), isTrue);
  });

  test('school-wide correction observation requires existing management and decision grants', () async {
    final api = _ManagedCorrectionFake();
    final (directory, school, year, course, _) = await managedDirectory(api);
    final day = directory.selectManagedCorrectionObservationDay(school, year, course, _day)!;
    for (final missing in ['attendance.manage', _decide, 'attendance.read']) {
      final limited = SchoolMembership.fromJson({...allowedSchool,
        'permissions': _managedGrants.where((grant) => grant != missing).toList()});
      expect(directory.selectManagedCorrectionObservationDay(limited, year, course, _day), isNull);
      await expectLater(directory.managedCorrectionObservationPage(limited, day, cancel: CancelToken()),
        failure(DirectoryFailureKind.forbidden));
    }
    expect(api.listReads, 0);
    expect(api.calls.where((call) => call.path.endsWith('/capabilities')), isEmpty);
  });

  test('school-wide correction observation discards late grant loss', () async {
    final api = _ManagedCorrectionFake()..revokeAfter = true;
    final (directory, school, year, course, _) = await managedDirectory(api);
    final day = directory.selectManagedCorrectionObservationDay(school, year, course, _day)!;
    await expectLater(directory.managedCorrectionObservationPage(school, day, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.listReads, 1);
    expect(api.calls.every((call) => call.method == 'GET'), isTrue);
  });

  test('school-wide correction observation refuses mismatched capability labels before reading', () async {
    final api = _ManagedCorrectionFake()..badLabels = true;
    final (directory, school, year, course, _) = await managedDirectory(api);
    final day = directory.selectManagedCorrectionObservationDay(school, year, course, _day)!;
    await expectLater(directory.managedCorrectionObservationPage(school, day, cancel: CancelToken()),
      failure(DirectoryFailureKind.forbidden));
    expect(api.listReads, 0);
  });

  test('school-wide correction observation refuses a non-private page', () async {
    final api = _ManagedCorrectionFake()..privateList = false;
    final (directory, school, year, course, _) = await managedDirectory(api);
    final day = directory.selectManagedCorrectionObservationDay(school, year, course, _day)!;
    await expectLater(directory.managedCorrectionObservationPage(school, day, cancel: CancelToken()),
      failure(DirectoryFailureKind.invalidResponse));
    expect(api.listReads, 1);
  });

  test('school-wide correction observation refuses an unverified exact record', () async {
    final api = _ManagedCorrectionFake();
    final (directory, school, year, course, _) = await managedDirectory(api);
    final day = directory.selectManagedCorrectionObservationDay(school, year, course, _day)!;
    final page = await directory.managedCorrectionObservationPage(school, day, cancel: CancelToken());
    api.wrongExact = true;
    await expectLater(directory.exactManagedCorrectionObservation(school, day, page.rows.single,
      cancel: CancelToken()), failure(DirectoryFailureKind.invalidResponse));
    expect(api.listReads, 2);
    expect(api.calls.every((call) => call.method == 'GET'), isTrue);
  });

  testWidgets('school-wide manager opens a correction record but receives no action controls', (t) async {
    final api = _ManagedCorrectionFake();
    await openManagedClass(t, api);
    await t.enterText(find.byType(TextField), _day);
    await tapText(t, 'Read school correction records');
    expect(find.text(_positive), findsOneWidget);
    await tapText(t, 'Open exact correction record');
    expect(find.text('Exact recorded correction'), findsOneWidget);
    expect(find.text('Review approval'), findsNothing);
    expect(find.text('Review rejection'), findsNothing);
    expect(api.calls.every((call) => call.method == 'GET'), isTrue);
  });

  testWidgets('school-wide observation relock cancels its pending read without replay', (t) async {
    final pending = Completer<ResponseBody>();
    final api = _ManagedCorrectionFake()..pending = pending;
    await openManagedClass(t, api);
    await t.enterText(find.byType(TextField), _day);
    await tapText(t, 'Read school correction records', settle: false);
    for (var i = 0; i < 25 && api.listReads == 0; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(api.listReads, 1);
    final sent = api.calls.last;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(sent.cancelToken?.isCancelled, isTrue);
    pending.complete(_wire([_row(1)]));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text(_positive), findsNothing);
    expect(api.listReads, 1);
  });
}
