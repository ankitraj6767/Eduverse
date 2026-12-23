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
import 'package:material_ui/material_ui.dart';

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _entry = 'Read recorded exam marks';
const _school = '/api/v1/schools/$schoolId';
const _exams = '$_school/exam-mark-sessions';
const _exam = 'af72a4ad-2d28-415f-8d2a-000000000002';
const _secondExam = 'af72a4ad-2d28-415f-8d2a-000000000003';
const _examPoint = '$_exams/$_exam';
const _secondExamPoint = '$_exams/$_secondExam';
const _pupil = 'bf72a4ad-2d28-415f-8d2a-000000000048';
const _mode = '$_school/exam-sessions/$_exam/mark-roster-mode';
const _secondMode = '$_school/exam-sessions/$_secondExam/mark-roster-mode';
const _splitRoster = '$_school/exam-sessions/$_exam/recorded-mark-roster';
const _roster = '$_school/exam-sessions/$_exam/mark-roster';
const _mark = '$_school/exam-sessions/$_exam/students/$_pupil/mark';
const _secondRoster = '$_school/exam-sessions/$_secondExam/mark-roster';
const _secondMark = '$_school/exam-sessions/$_secondExam/students/$_pupil/mark';
const _title = 'Term Mathematics';
const _name = 'Synthetic Pupil';
const _sibling = 'Another Roster Entry';
const _details = 'Recorded mark';
const _score = '74.5 / 80 points';
const _approved = 'Current version approved';
const _released =
    'Version 1 remains recorded as released; current version is private';
const _error = 'This exact recorded mark could not be verified';

Map<String, Object?> _sessionRow({String? id, Object? max = 80}) => {
  'id': id ?? _exam,
  'title': id == null ? _title : 'Other exam',
  'examOn': '2031-03-20',
  'classLabel': 'Year 7',
  'section': 'A',
  'subjectLabel': 'Mathematics',
  'state': 'PUBLISHED',
  'maximumPoints': max,
};
Map<String, Object?> _studentRow(String id, String name) => {
  'studentId': id,
  'studentName': name,
};
Map<String, Object?> _recorded() => {
  'version': 2,
  'revision': 4,
  'approvedVersion': 2,
  'releasedVersion': 1,
  'status': 'SCORED',
  'points': 74.50,
  'maximumPoints': 80,
  'gradeLabel': 'Private grade',
};

ResponseBody _wire(
  Object? data, {
  int code = 200,
  bool private = true,
  bool ranged = false,
  String type = 'application/json',
  String? raw,
}) => ResponseBody.fromString(
  raw ?? jsonEncode(data),
  code,
  headers: {
    'content-type': [type],
    if (private)
      'cache-control': ['no-cache, no-store, max-age=0, must-revalidate'],
    if (ranged) 'content-range': ['bytes 0-999/1000'],
  },
);

class _MarksFake implements HttpClientAdapter {
  _MarksFake({this.grants = const ['exams.marks.approve']});
  List<String> grants;
  final calls = <RequestOptions>[];
  int exactCount = 0;
  String mode = 'LEGACY';
  String? lateMode;
  ResponseBody Function()? modeReply;
  bool hiddenBefore = false;
  bool hiddenAfter = false;
  Object? maximum = 80;
  int lateRosterStatus = 200;
  bool revokeAfter = false;
  FutureOr<ResponseBody> Function()? onMark;
  Future<ResponseBody>? lateMembership;
  List<Map<String, Object?>>? examPage;
  ResponseBody Function(String id)? examPointReply;
  Map<String,Object?>? lateExamPoint;
  int metadataCount = 0;
  List<Map<String, Object?>>? rosterFirst, rosterNext;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? bytes,
    Future<void>? cancel,
  ) async {
    calls.add(request);
    if (request.method != 'GET') return _wire(null, code: 405);
    switch (request.path) {
      case membershipPath:
        if (exactCount > 0 && lateMembership != null) return lateMembership!;
        return _wire([
          {
            ...activeMember,
            'permissions': (revokeAfter && exactCount > 0)
                ? ['exams.manage']
                : grants,
          },
        ]);
      case _exams:
        return _wire(examPage ?? [_sessionRow(max: maximum)]);
      case _examPoint:
      case _secondExamPoint:
        metadataCount++;
        expect(request.queryParameters,isEmpty);
        final id = request.path == _examPoint ? _exam : _secondExam;
        if (examPointReply != null) return examPointReply!(id);
        if (exactCount > 0 && lateExamPoint != null) return _wire(lateExamPoint);
        final rows = examPage ?? [_sessionRow(max: maximum)];
        final known = rows.where((row) => row['id'] == id);
        return known.isEmpty ? _wire(null,code:404) : _wire(known.single);
      case _mode:
      case _secondMode:
        final currentMode = exactCount > 0 && lateMode != null ? lateMode : mode;
        return modeReply?.call() ?? _wire({
          'schoolId': schoolId,
          'examId': request.path == _mode ? _exam : _secondExam,
          'mode': currentMode,
          'firstAvailable': false,
          'recordedAvailable': currentMode == 'SPLIT',
        });
      case _splitRoster:
      case _roster:
      case _secondRoster:
        if (exactCount > 0 && lateRosterStatus != 200) {
          return _wire(null, code: lateRosterStatus);
        }
        if (request.queryParameters['after'] != null && rosterNext != null) {
          return _wire(rosterNext);
        }
        if (rosterFirst != null) return _wire(rosterFirst);
        return _wire([
          if (!hiddenBefore && !(hiddenAfter && exactCount > 0))
            _studentRow(_pupil, _name),
          _studentRow('bf72a4ad-2d28-415f-8d2a-000000000049', _sibling),
        ]);
      case _mark:
      case _secondMark:
        exactCount++;
        return onMark == null ? _wire(_recorded()) : await onMark!();
      default:
        return _wire(null, code: 404);
    }
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<void> tap(WidgetTester t, String text, {bool settle = true}) async {
    final button = find.text(text).hitTestable();
    if (button.evaluate().isEmpty) {
      try {
        await t.scrollUntilVisible(
          button,
          150,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 40,
        );
      } on StateError {
        fail('Could not find "$text" through the visible workspace tools.');
      }
    }
    await t.tap(button);
    if (settle) await t.pumpAndSettle();
  }

  Future<void> mount(
    WidgetTester t,
    _MarksFake api, {
    bool compact = false,
  }) async {
    if (compact) {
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
    await tap(t, activeMember['displayName']! as String);
  }

  Future<void> selectExam(WidgetTester t) async {
    await tap(t, _entry);
    await tap(t, _title);
    if (find.text(_name).evaluate().isEmpty) {
      await t.scrollUntilVisible(
        find.text(_name),
        100,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 20,
      );
    }
    expect(find.text(_name), findsOneWidget);
    if (find.text(_sibling).evaluate().isEmpty) {
      await t.scrollUntilVisible(
        find.text(_sibling),
        100,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(find.text(_sibling), findsOneWidget);
    if (find.text(_name).hitTestable().evaluate().isEmpty) {
      await t.scrollUntilVisible(
        find.text(_name).hitTestable(),
        -100,
        scrollable: find.byType(Scrollable).first,
      );
    }
  }

  testWidgets('explicit SPLIT uses only the recorded roster and preserves read-only mark', (t) async {
    final api = _MarksFake()..mode = 'SPLIT';
    await mount(t, api);
    await selectExam(t);
    expect(find.text('Recorded-mark roster'), findsOneWidget);
    await tap(t, _name);
    expect(find.text(_score), findsOneWidget);
    expect(api.calls.where((r) => r.path == _splitRoster), hasLength(3));
    expect(api.calls.where((r) => r.path == _roster || r.path.contains('first-mark-candidates')), isEmpty);
    expect(api.calls.every((r) => r.method == 'GET'), isTrue);
  });

  testWidgets('unknown or denied mode cannot fall back to a mixed legacy roster', (t) async {
    final api = _MarksFake()..modeReply = () => _wire(null, code: 404);
    await mount(t, api);
    await tap(t, _entry);
    await tap(t, _title);
    expect(find.text(_name), findsNothing);
    expect(api.calls.where((r) => r.path == _roster || r.path == _splitRoster), isEmpty);
    api.modeReply = () => _wire({
      'schoolId': schoolId, 'examId': _exam, 'mode': 'LEGACY',
      'firstAvailable': false, 'recordedAvailable': true,
    });
    await tap(t, 'Try again');
    expect(find.text(_name), findsNothing);
    expect(api.calls.where((r) => r.path == _roster || r.path == _splitRoster), isEmpty);
    api.modeReply = () => _wire({
      'schoolId': schoolId, 'examId': _secondExam, 'mode': 'SPLIT',
      'firstAvailable': false, 'recordedAvailable': true,
    });
    await tap(t, 'Try again');
    expect(find.text(_name), findsNothing);
    expect(api.calls.where((r) => r.path == _roster || r.path == _splitRoster), isEmpty);
  });

  testWidgets('held split learner cannot enter legacy roster after mode change', (t) async {
    final api = _MarksFake()..mode = 'SPLIT';
    await mount(t, api);
    await selectExam(t);
    api.mode = 'LEGACY';
    await tap(t, _name);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text(_name), findsNothing);
    expect(api.exactCount, 0);
    expect(api.calls.where((r) => r.path == _roster), isEmpty);
  });

  testWidgets('changed mode after exact saved mark suppresses details with no fallback', (t) async {
    final api = _MarksFake()..mode = 'SPLIT'..lateMode = 'LEGACY';
    await mount(t, api);
    await selectExam(t);
    await tap(t, _name);
    expect(api.exactCount, 1);
    expect(find.text(_score), findsNothing);
    expect(find.text(_name), findsNothing);
    expect(api.calls.where((r) => r.path == _roster), isEmpty);
  });

  testWidgets('ordinary staff exact mark is read only at phone width', (
    t,
  ) async {
    final api = _MarksFake();
    await mount(t, api, compact: true);
    await selectExam(t);
    api.calls.clear();
    await tap(t, _name);
    expect(find.text(_details), findsOneWidget);
    expect(find.textContaining(_name), findsOneWidget);
    for (final value in [_score, _approved, _released]) {
      final visible = find.text(value).hitTestable();
      if (visible.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          visible,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(visible, findsOneWidget);
    }
    expect(find.text(_sibling), findsNothing);
    expect(find.textContaining(_pupil), findsNothing);
    expect(find.text('Private grade'), findsNothing);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Release'), findsNothing);
    expect(find.text('Record mark'), findsNothing);
    expect(t.takeException(), isNull);
    expect(api.calls.map((r) => r.path), [
      membershipPath,
      _examPoint,
      _mode,
      _roster,
      _mode,
      _mark,
      _examPoint,
      _mode,
      _roster,
      _mode,
      membershipPath,
    ]);
    expect(
      api.calls.every(
        (r) =>
            r.method == 'GET' &&
            !r.followRedirects &&
            r.headers['Cache-Control'] == 'no-store',
      ),
      isTrue,
    );
  });

  testWidgets(
    'same-title mark review shows only the verified exact exam date and class after retry',
    (t) async {
      const otherDay = 'Thursday, March 20, 2031';
      const chosenDay = 'Saturday, March 22, 2031';
      final api = _MarksFake()
        ..examPage = [
          _sessionRow(),
          {
            ..._sessionRow(id: _secondExam),
            'title': _title,
            'examOn': '2031-03-22',
            'classLabel': 'Year 8',
            'section': 'B',
            'subjectLabel': 'Geometry',
          },
        ]
        ..onMark = () => _wire(null, code: 503);
      await mount(t, api);
      await tap(t, _entry);
      expect(find.text(_title), findsNWidgets(2));
      await t.tap(find.textContaining(chosenDay).hitTestable());
      await t.pumpAndSettle();
      api.calls.clear();
      await tap(t, _name);
      expect(find.text(_error), findsOneWidget);
      expect(find.textContaining(chosenDay), findsNothing);
      expect(find.textContaining('Geometry'), findsNothing);
      expect(find.text(_score), findsNothing);
      expect(api.calls.map((r) => r.path), [
        membershipPath,
        _secondExamPoint,
        _secondMode,
        _secondRoster,
        _secondMode,
        _secondMark,
      ]);

      api.calls.clear();
      api.onMark = () => _wire(_recorded());
      await tap(t, 'Try again');
      expect(
        find.text('Exam date: $chosenDay\nYear 8 · Section B · Geometry'),
        findsOneWidget,
      );
      expect(find.textContaining(otherDay), findsNothing);
      expect(find.text(_score), findsOneWidget);
      expect(api.calls.map((r) => r.path), [
        membershipPath,
        _secondExamPoint,
        _secondMode,
        _secondRoster,
        _secondMode,
        _secondMark,
        _secondExamPoint,
        _secondMode,
        _secondRoster,
        _secondMode,
        membershipPath,
      ]);
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);

      api.grants = ['exams.manage', 'exams.read'];
      api.calls.clear();
      await tap(t, 'Check this exact mark again');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining(chosenDay), findsNothing);
      expect(find.textContaining('Geometry'), findsNothing);
      expect(find.text(_score), findsNothing);
      expect(api.calls.map((r) => r.path), [membershipPath]);
    },
  );

  testWidgets(
    'manage and schedule without distinct mark grant neither offer nor read',
    (t) async {
      final api = _MarksFake(grants: ['exams.manage', 'exams.read']);
      await mount(t, api);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -2400));
      await t.pumpAndSettle();
      expect(find.text(_entry), findsNothing);
      expect(
        api.calls.where(
          (r) => r.path == _exams || r.path == _roster || r.path == _mark,
        ),
        isEmpty,
      );
    },
  );

  testWidgets('unset maximum is not a mark selector or request', (t) async {
    final api = _MarksFake(grants: ['exams.marks.enter'])..maximum = null;
    await mount(t, api);
    await tap(t, _entry);
    await tap(t, _title);
    expect(
      find.textContaining('No permanent mark maximum is set'),
      findsOneWidget,
    );
    expect(
      api.calls.where((r) => r.path == _roster || r.path == _mark),
      isEmpty,
    );
  });

  testWidgets(
    'exact student must remain on the fresh private roster before asking for their mark',
    (t) async {
      final api = _MarksFake(grants: ['exams.marks.publish']);
      await mount(t, api);
      await selectExam(t);
      api.hiddenBefore = true;
      await tap(t, _name);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.textContaining(_name), findsNothing);
      expect(api.exactCount, 0);
    },
  );

  testWidgets(
    'exact mark success remains invisible if the final roster loses the selected student',
    (t) async {
      final api = _MarksFake()..hiddenAfter = true;
      await mount(t, api);
      await selectExam(t);
      await tap(t, _name);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_score), findsNothing);
      expect(find.textContaining(_name), findsNothing);
      expect(api.exactCount, 1);
      expect(api.calls.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets('final roster refusal discards an otherwise valid private mark', (
    t,
  ) async {
    final api = _MarksFake()..lateRosterStatus = 403;
    await mount(t, api);
    await selectExam(t);
    await tap(t, _name);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text(_score), findsNothing);
    expect(find.textContaining(_name), findsNothing);
    expect(api.exactCount, 1);
    expect(api.calls.last.path, _roster);
  });

  testWidgets('late membership denial suppresses the exact mark and name', (
    t,
  ) async {
    final api = _MarksFake()..revokeAfter = true;
    await mount(t, api);
    await selectExam(t);
    await tap(t, _name);
    expect(find.text('Access no longer available'), findsOneWidget);
    expect(find.text(_score), findsNothing);
    expect(find.textContaining(_name), findsNothing);
    expect(api.exactCount, 1);
    expect(api.calls.last.path, membershipPath);
  });

  testWidgets(
    'incomplete and contradictory receipt never display; explicit exact recheck recovers',
    (t) async {
      final normal = jsonEncode(_recorded());
      final samples = <ResponseBody>[
        _wire(_recorded(), code: 206),
        _wire(_recorded(), ranged: true),
        _wire(_recorded(), private: false),
        _wire(_recorded(), type: 'text/html'),
        _wire({..._recorded(), 'maximumPoints': 81}),
        _wire({..._recorded(), 'approvedVersion': null, 'releasedVersion': 2}),
        _wire({..._recorded(), 'points': 80.01}),
        _wire({..._recorded(), 'points': null}),
        _wire(
          null,
          raw: normal.replaceFirst('"points":', r'"po\u0069nts":7,"points":'),
        ),
        _wire(null, raw: normal.padRight(4097)),
        _wire(null, code: 404),
      ];
      var index = 0;
      final api = _MarksFake()
        ..onMark = () =>
            index < samples.length ? samples[index++] : _wire(_recorded());
      await mount(t, api);
      await selectExam(t);
      await tap(t, _name);
      for (var i = 0; i < samples.length; i++) {
        expect(find.text(_error), findsOneWidget, reason: 'envelope $i');
        expect(find.text(_score), findsNothing);
        expect(find.textContaining(_name), findsNothing);
        await tap(t, 'Try again');
      }
      expect(find.text(_score), findsOneWidget);
      expect(api.exactCount, samples.length + 1);
      expect(
        api.calls.where((r) => r.path == _mark).every((r) => r.method == 'GET'),
        isTrue,
      );
    },
  );

  testWidgets(
    'relock while final permission check is pending suppresses late verified body',
    (t) async {
      final pending = Completer<ResponseBody>();
      final api = _MarksFake()..lateMembership = pending.future;
      await mount(t, api);
      await selectExam(t);
      await tap(t, _name, settle: false);
      for (
        var i = 0;
        i < 30 &&
            (api.exactCount == 0 || api.calls.last.path != membershipPath);
        i++
      ) {
        await t.pump(const Duration(milliseconds: 30));
      }
      expect(api.exactCount, 1);
      final last = api.calls.last;
      expect(last.path, membershipPath);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(last.cancelToken?.isCancelled, isTrue);
      api.lateMembership = null;
      pending.complete(
        _wire([
          {...activeMember, 'permissions': api.grants},
        ]),
      );
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text(_score), findsNothing);
      expect(find.textContaining(_name), findsNothing);
      expect(api.exactCount, 1);
    },
  );

  testWidgets(
    'visible second roster page stays exact through selection and Back',
    (t) async {
      String filler(int i) =>
          'bf72a4ad-2d28-415f-8d2a-${i.toString().padLeft(12, '0')}';
      final api = _MarksFake()
        ..rosterFirst = [
          ...List.generate(
            15,
            (i) => _studentRow(filler(i + 1), 'Filler student ${i + 1}'),
          ),
          _studentRow(_pupil, _name),
        ]
        ..rosterNext = [_studentRow(_pupil, _name)];
      await mount(t, api);
      await tap(t, _entry);
      await tap(t, _title);
      expect(find.text(_name), findsNothing);
      await tap(t, 'Next page');
      await tap(t, _name);
      expect(find.text(_score), findsOneWidget);
      await tap(t, 'Back to this exam roster');
      expect(find.text(_name), findsOneWidget);
      expect(find.text('Filler student 1'), findsNothing);
      expect(
        api.calls
            .where((r) => r.path == _roster)
            .skip(1)
            .map((r) => r.queryParameters['after']),
        everyElement(filler(15)),
      );
      expect(api.exactCount, 1);
    },
  );

  test('exact known mark-session metadata replaces old list page and never broadens mark authority', () async {
    final api = _MarksFake();
    final dio = Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    final session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    addTearDown((){session.dispose();dio.close(force:true);});
    await session.restore();await session.signIn();
    final directory=SchoolDirectory(dio,session);
    final school=SchoolMembership.fromJson({...activeMember,'permissions':api.grants});
    final selected=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    api.examPage=[_sessionRow(id:_secondExam)];
    api.examPointReply=(id)=>_wire(_sessionRow());
    final rows=(await directory.staffMarkRoster(school,selected,cancel:CancelToken())).rows;
    expect(rows.first.name,_name);
    expect(api.calls.where((r)=>r.path==_exams),hasLength(1));
    expect(api.calls.where((r)=>r.path==_examPoint),hasLength(2));
    expect(api.calls.where((r)=>r.path==_secondExamPoint),isEmpty);
    final mark=await directory.staffRecordedMark(school,rows.first,cancel:CancelToken());
    expect(mark.points,'74.5');
    expect(api.calls.where((r)=>r.path==_exams),hasLength(1));
    expect(api.calls.where((r)=>r.path==_examPoint),hasLength(4));
    expect(api.calls.every((r)=>r.method=='GET'),isTrue);
  });

  test('first metadata mismatch, unavailable or malformed stops before roster or marks, late drift discards exact mark', () async {
    final api = _MarksFake();
    final dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    final session=WorkspaceSession(FakeAuth(),MemoryVault(),now:()=>now);
    addTearDown((){session.dispose();dio.close(force:true);});
    await session.restore();await session.signIn();
    final directory=SchoolDirectory(dio,session);
    final school=SchoolMembership.fromJson({...activeMember,'permissions':api.grants});
    final selected=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    final changed=[
      {..._sessionRow(),'id':_secondExam},
      {..._sessionRow(),'maximumPoints':81},
      {..._sessionRow(),'maximumPoints':null},
      {..._sessionRow(),'title':'Different title'},
      {..._sessionRow(),'examOn':'2031-03-21'},
      {..._sessionRow(),'classLabel':'Year 8'},
      {..._sessionRow(),'section':'B'},
      {..._sessionRow(),'subjectLabel':'Geometry'},
      {..._sessionRow(),'state':'CANCELLED'},
      {..._sessionRow(),'surplus':'Forbidden additional field'},
    ];
    final responses=[
      for(final row in changed) ()=>_wire(row),
      ()=>_wire(null,code:404),
      ()=>_wire(_sessionRow(),private:false),
      ()=>_wire(_sessionRow(),type:'text/html'),
      ()=>_wire(_sessionRow(),ranged:true),
    ];
    for(final response in responses){
      api.examPointReply=(_)=>response();
      await expectLater(directory.staffMarkRoster(school,selected,cancel:CancelToken()),
        throwsA(isA<DirectoryFailure>()));
    }
    expect(api.calls.where((r)=>r.path==_roster||r.path==_mode||r.path==_mark),isEmpty);
    expect(api.calls.where((r)=>r.path==_exams),hasLength(1));
    api.examPointReply=null;
    final pupil=(await directory.staffMarkRoster(school,selected,cancel:CancelToken())).rows.first;
    api.lateExamPoint={..._sessionRow(),'state':'CANCELLED'};
    await expectLater(directory.staffRecordedMark(school,pupil,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(api.exactCount,1);
    expect(api.calls.where((r)=>r.path==_exams),hasLength(1));
    expect(api.calls.last.path,_examPoint);
    expect(api.calls.every((r)=>r.method=='GET'),isTrue);
  });

  test('point bearer rotation withholds metadata before any roster and late operator loss withholds selected roster', () async {
    var clock=now;
    final api=_MarksFake();
    final dio=Dio(BaseOptions(baseUrl:'https://api.example.test'))..httpClientAdapter=api;
    final session=WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600),
      MemoryVault(),now:()=>clock);
    addTearDown((){session.dispose();dio.close(force:true);});
    await session.restore();await session.signIn();
    final directory=SchoolDirectory(dio,session);
    final school=SchoolMembership.fromJson({...activeMember,'permissions':api.grants});
    final selected=(await directory.staffMarkExams(school,cancel:CancelToken())).rows.single;
    api.examPointReply=(_){
      clock=now.add(const Duration(seconds:280));
      return _wire(_sessionRow());
    };
    await expectLater(directory.staffMarkRoster(school,selected,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(api.calls.where((r)=>r.path==_mode||r.path==_roster||r.path==_mark),isEmpty);
    api.examPointReply=(_){
      api.grants=['exams.manage'];
      return _wire(_sessionRow());
    };
    await expectLater(directory.staffMarkRoster(school,selected,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(api.calls.where((r)=>r.path==_exams),hasLength(1));
    expect(api.exactCount,0);
  });
}
