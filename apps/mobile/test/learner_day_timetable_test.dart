import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/learner_day_timetable_wire.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:eduverse_mobile/features/workspace/presentation/learner_day_timetable_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Key, MaterialApp, Scaffold, Scrollable, TextField;

import 'workspace_directory_test.dart'
    show allowedSchool, failure, restrictedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _on = '2028-02-29';
const _own = '/api/v1/schools/$schoolId/my-student';
const _exact = '/api/v1/schools/$schoolId/my-timetable/day';
const _today = '$_exact/today';
const _periodId = '43a895db-8db1-4d41-aa8b-e42a47e19120';
const _course = 'Synthetic algebra';

Map<String, Object?> _wire({
  String school = schoolId,
  String on = _on,
  bool empty = false,
}) => {
  'schoolId': school,
  'on': on,
  'yearId': '5810652c-1544-499c-ba75-7a198d373320',
  'classId': '340195cf-a365-48b5-9019-0ed531b4b9f4',
  'termId': '570acd50-0c64-4c73-9e1c-aafd5c643121',
  'regularPeriods': [
    if (!empty)
      {
        'id': _periodId,
        'subjectCode': 'ALG-1',
        'subjectLabel': _course,
        'startsAt': '09:00',
        'endsAt': '09:45',
      },
  ],
};

typedef _Response = ({
  int status,
  String body,
  Map<String, List<String>> headers,
});

_Response _json(int status, Object? data) => (
  status: status,
  body: data == null ? '' : jsonEncode(data),
  headers: {
    Headers.contentTypeHeader: ['application/json'],
    'cache-control': ['no-store'],
  },
);

class _TimetableAdapter implements HttpClientAdapter {
  _TimetableAdapter(this.respond);
  final FutureOr<_Response> Function(RequestOptions) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    expect(options.method, 'GET');
    expect(data, isNull);
    expect(options.data, isNull);
    expect(options.followRedirects, isFalse);
    expect(options.headers['Cache-Control'], 'no-store');
    final reply = await respond(options);
    return ResponseBody.fromString(
      reply.body,
      reply.status,
      headers: reply.headers,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final school = SchoolMembership.fromJson(allowedSchool);
  final otherSchool = SchoolMembership.fromJson(restrictedSchool);
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;

  setUp(() async {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(
      BaseOptions(baseUrl: 'https://learner-timetable-fixture.invalid'),
    );
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<void> openOwnHomework(WidgetTester tester) async {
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
    final homework = find.text('My homework').hitTestable();
    await tester.scrollUntilVisible(
      homework,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(homework);
    await tester.pumpAndSettle();
  }

  testWidgets('school tools or staff grants never replace own learner proof', (
    tester,
  ) async {
    final adapter = _TimetableAdapter(
      (r) => switch (r.path) {
        '/api/v1/me/schools' => _json(200, [
          {
            ...allowedSchool,
            'permissions': ['academics.read', 'students.read'],
          },
        ]),
        _own => _json(404, null),
        _ => throw StateError('Unexpected non-learner path: ${r.path}'),
      },
    );
    dio.httpClientAdapter = adapter;
    await openOwnHomework(tester);
    expect(find.text('Open my regular periods'), findsNothing);
    expect(find.byType(LearnerDayTimetableView), findsNothing);
    expect(adapter.requests.map((r) => r.path), ['/api/v1/me/schools', _own]);
  });

  testWidgets(
    'verified learner entry reproves on tap, then clears on late role loss',
    (tester) async {
      var linked = true;
      var removeOnExact = false;
      _Response exactForRegisteredView(RequestOptions request) {
        expect(request.queryParameters, {'on': _on});
        if (removeOnExact) linked = false;
        return _json(200, _wire());
      }

      final adapter = _TimetableAdapter(
        (r) => switch (r.path) {
          '/api/v1/me/schools' => _json(200, [
            {...allowedSchool, 'permissions': <String>[]},
          ]),
          _own =>
            linked
                ? _json(200, {'displayName': 'Synthetic learner'})
                : _json(404, null),
          '/api/v1/schools/$schoolId/my-student-homework' => _json(200, []),
          _exact => exactForRegisteredView(r),
          _ => throw StateError('Unexpected learner path: ${r.path}'),
        },
      );
      dio.httpClientAdapter = adapter;
      await openOwnHomework(tester);
      final entry = find.text('Open my regular periods');
      expect(entry, findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      linked = false;
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(
        find.text('Learner access could not be verified.'),
        findsOneWidget,
      );
      expect(find.byType(LearnerDayTimetableView), findsNothing);
      linked = true;
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(LearnerDayTimetableView), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      final date = find.byKey(const Key('learner-recorded-periods-date'));
      await tester.enterText(date, _on);
      final check = find.text('Check recorded periods');
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text(_course), findsOneWidget);
      removeOnExact = true;
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text(_course), findsNothing);
      expect(
        find.textContaining('Recorded periods are unavailable'),
        findsOneWidget,
      );
      expect(
        find.text('No recorded regular periods for this date.'),
        findsNothing,
      );
    },
  );

  test(
    'one explicit date selects one school; own learner is reproved',
    () async {
      final adapter = _TimetableAdapter((r) {
        if (r.path == _own) {
          expect(r.queryParameters, isEmpty);
          return _json(200, {'displayName': 'Synthetic learner'});
        }
        expect(r.path, _exact);
        expect(r.queryParameters, {'on': _on});
        return _json(200, _wire());
      });
      dio.httpClientAdapter = adapter;
      final result = await directory.learnerRecordedRegularPeriods(
        school,
        _on,
        cancel: CancelToken(),
      );
      expect(result?.on, _on);
      expect(result?.schoolId, schoolId);
      expect(result?.regularPeriods.single.subjectLabel, _course);
      expect(adapter.requests.map((r) => r.path), [_own, _exact, _own]);
      await expectLater(
        directory.learnerRecordedRegularPeriods(
          school,
          '2027-02-29',
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests, hasLength(3));
    },
  );

  test('unlinked account stops before period transport or fallback', () async {
    final adapter = _TimetableAdapter((r) {
      expect(r.path, _own);
      return _json(404, null);
    });
    dio.httpClientAdapter = adapter;
    await expectLater(
      directory.learnerRecordedRegularPeriods(
        school,
        _on,
        cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests.map((r) => r.path), [_own]);
  });

  test('only full private exact results can become a verified empty', () async {
    final exact = _json(200, _wire(empty: true));
    final possibilities = [
      (status: 206, body: exact.body, headers: exact.headers),
      (
        status: 200,
        body: exact.body,
        headers: {
          ...exact.headers,
          'content-range': ['bytes 0-99/310'],
        },
      ),
      (
        status: 200,
        body: exact.body,
        headers: {
          ...exact.headers,
          'cache-control': ['public,max-age=3600'],
        },
      ),
      (
        status: 200,
        body: exact.body,
        headers: {
          ...exact.headers,
          'content-type': ['text/plain'],
        },
      ),
      _json(200, _wire(school: otherSchool.id, empty: true)),
      _json(200, _wire(on: '2028-03-01', empty: true)),
    ];
    for (final response in possibilities) {
      final adapter = _TimetableAdapter((r) {
        if (r.path == _own) return _json(200, {'displayName': 'Synthetic'});
        expect(r.path, _exact);
        return response;
      });
      dio.httpClientAdapter = adapter;
      await expectLater(
        directory.learnerRecordedRegularPeriods(
          school,
          _on,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(adapter.requests.map((r) => r.path), [_own, _exact]);
    }
  });

  test(
    'neutral 404 differs from empty and late own role loss rejects both',
    () async {
      var reads = 0;
      var lost = false;
      var exact = _json(404, null);
      final adapter = _TimetableAdapter((r) {
        if (r.path == _own) {
          reads++;
          return lost
              ? _json(403, null)
              : _json(200, {'displayName': 'Synthetic'});
        }
        expect(r.path, _exact);
        return exact;
      });
      dio.httpClientAdapter = adapter;
      Future<LearnerRecordedDay?> check() => directory
          .learnerRecordedRegularPeriods(school, _on, cancel: CancelToken());
      expect(await check(), isNull);
      expect(reads, 1);
      exact = _json(200, _wire(empty: true));
      expect((await check())!.regularPeriods, isEmpty);
      expect(reads, 3);
      for (final empty in [true, false]) {
        dio.httpClientAdapter = _TimetableAdapter((r) {
          if (r.path == _own) {
            return lost
                ? _json(403, null)
                : _json(200, {'displayName': 'Synthetic'});
          }
          expect(r.path, _exact);
          lost = true;
          return _json(200, _wire(empty: empty));
        });
        lost = false;
        await expectLater(check(), failure(DirectoryFailureKind.forbidden));
      }
    },
  );

  test(
    'scope epoch invalidation cannot return an in-flight exact day',
    () async {
      final started = Completer<void>();
      final response = Completer<_Response>();
      final adapter = _TimetableAdapter((r) {
        if (r.path == _own) return _json(200, {'displayName': 'Synthetic'});
        expect(r.path, _exact);
        started.complete();
        return response.future;
      });
      dio.httpClientAdapter = adapter;
      final read = directory.learnerRecordedRegularPeriods(
        school,
        _on,
        cancel: CancelToken(),
      );
      final assertion = expectLater(read, throwsA(isA<DirectoryFailure>()));
      await started.future;
      session.suspendProtectedReads();
      response.complete(_json(200, _wire()));
      await assertion;
      expect(adapter.requests.map((r) => r.path), [_own, _exact]);
    },
  );

  test('closed period wire rejects duplicate or authority-bearing fields', () {
    final good = jsonEncode(_wire());
    final wrong = [
      good.replaceFirst('"schoolId":', '"on":"$_on","schoolId":'),
      good.replaceFirst('"classId":', '"\u006fn":"$_on","classId":'),
      good.replaceFirst(
        '"subjectCode":',
        '"teacherSubject":"private","subjectCode":',
      ),
      good.replaceFirst(
        '"subjectLabel":',
        '"subjectCode":"DUP","subjectLabel":',
      ),
      good.replaceFirst('09:45', '08:00'),
      '$good{}',
    ];
    for (final body in wrong) {
      expect(
        () => parseLearnerRecordedDay(body, schoolId: schoolId, on: _on),
        throwsFormatException,
      );
    }
  });

  testWidgets(
    'explicit learner date, neutral late denial, safe same-day retry',
    (tester) async {
      var requestCount = 0;
      var authorized = true;
      var empty = false;
      final adapter = _TimetableAdapter((r) {
        if (r.path == _own) {
          return authorized
              ? _json(200, {'displayName': 'Synthetic'})
              : _json(404, null);
        }
        expect(r.path, _exact);
        expect(r.queryParameters, {'on': _on});
        requestCount++;
        if (requestCount == 2) authorized = false; // Lost during native reply.
        return _json(200, _wire(empty: empty));
      });
      dio.httpClientAdapter = adapter;
      final runtime = WorkspaceRuntime(session, directory);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LearnerDayTimetableView(school: school, runtime: runtime),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requests, isEmpty);
      final date = find.byKey(const Key('learner-recorded-periods-date'));
      final check = find.text('Check recorded periods');
      await tester.enterText(date, _on);
      expect(adapter.requests, isEmpty);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text(_course), findsOneWidget);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text(_course), findsNothing);
      expect(
        find.textContaining('Recorded periods are unavailable'),
        findsOneWidget,
      );
      expect(
        find.text('No recorded regular periods for this date.'),
        findsNothing,
      );
      authorized = true;
      empty = true;
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(
        find.text('No recorded regular periods for this date.'),
        findsOneWidget,
      );
      expect(requestCount, 3);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LearnerDayTimetableView(
              school: otherSchool,
              runtime: runtime,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No recorded regular periods for this date.'),
        findsNothing,
      );
      expect(
        requestCount,
        3,
      ); // A school switch cannot silently fetch or reuse the old day.
    },
  );
  test('explicit Today uses one server-selected date, same bearer and own proof; empty and unavailable differ',()async{
    var exact=_json(200,_wire(on:'2028-03-01'));
    final adapter=_TimetableAdapter((r){
      expect(r.queryParameters,isEmpty);
      expect(r.headers['Authorization'],'Bearer access-initial');
      if(r.path==_own)return _json(200,{'displayName':'Synthetic learner'});
      expect(r.path,_today);
      return exact;
    });
    dio.httpClientAdapter=adapter;
    Future<LearnerRecordedDay?> read()=>directory.learnerRecordedRegularPeriodsToday(school,cancel:CancelToken());
    final result=await read();
    expect(result?.on,'2028-03-01'); // Different from the synthetic device clock.
    expect(result?.regularPeriods.single.subjectLabel,_course);
    expect(adapter.requests.map((r)=>r.path),[_own,_today,_own]);
    exact=_json(200,_wire(on:'2028-03-02',empty:true));
    expect((await read())?.regularPeriods,isEmpty);
    exact=_json(404,null);
    expect(await read(),isNull);
    expect(adapter.requests.where((r)=>r.path==_exact),isEmpty);
  });

  test('Today strict private wire and server date, no false empty or malformed own proof',()async{
    final good=_json(200,_wire());
    final cases=[
      _json(200,_wire(on:'2027-02-29')),
      _json(200,_wire(on:'2028-2-29')),
      _json(200,_wire(school:otherSchool.id)),
      _json(200,{..._wire(),'termId':'00000000-0000-0000-0000-000000000000'}),
      _json(200,{..._wire(),'subject':'private'}),
      (status:200,body:good.body,headers:{...good.headers,'cache-control':['no-store','no-store']}),
      (status:200,body:good.body,headers:{...good.headers,'cache-control':['public']}),
      (status:200,body:good.body,headers:{...good.headers,'age':['9']}),
      (status:200,body:good.body,headers:{...good.headers,'content-length':['1']}),
      (status:200,body:good.body,headers:{...good.headers,'content-encoding':['br']}),
      (status:200,body:good.body,headers:{...good.headers,'content-range':['bytes 0-10/11']}),
      (status:200,body:good.body,headers:{...good.headers,'content-type':['text/plain']}),
      (status:206,body:good.body,headers:good.headers),
      (status:302,body:good.body,headers:good.headers),
    ];
    for(final exact in cases){
      final adapter=_TimetableAdapter((r){
        if(r.path==_own)return _json(200,{'displayName':'Synthetic learner'});
        expect(r.path,_today);
        return exact;
      });
      dio.httpClientAdapter=adapter;
      await expectLater(directory.learnerRecordedRegularPeriodsToday(school,cancel:CancelToken()),
        throwsA(isA<DirectoryFailure>()));
      expect(adapter.requests.map((r)=>r.path),[_own,_today]);
    }
    for(final own in [_json(404,null),_json(200,{'displayName':'Synthetic learner','email':'private'})]){
      final adapter=_TimetableAdapter((r){expect(r.path,_own);return own;});
      dio.httpClientAdapter=adapter;
      await expectLater(directory.learnerRecordedRegularPeriodsToday(school,cancel:CancelToken()),
        throwsA(isA<DirectoryFailure>()));
      expect(adapter.requests.map((r)=>r.path),[_own]);
    }
  });

  test('Today result cannot survive late own link loss or changed account projection',()async{
    for(final different in [false,true]){
      var returned=false;
      final adapter=_TimetableAdapter((r){
        if(r.path==_own) {
          return returned
              ?different?_json(200,{'displayName':'Different learner'}):_json(404,null)
              :_json(200,{'displayName':'Synthetic learner'});
        }
        expect(r.path,_today);
        returned=true;
        return _json(200,_wire());
      });
      dio.httpClientAdapter=adapter;
      await expectLater(directory.learnerRecordedRegularPeriodsToday(school,cancel:CancelToken()),
        failure(DirectoryFailureKind.forbidden));
      expect(adapter.requests.map((r)=>r.path),[_own,_today,_own]);
    }
  });

  test('Today same-generation bearer rotation and protected-read relock cannot show late results',()async{
    session.dispose();
    var clock=now;
    final auth=FakeAuth()..onRefresh=(_)=>issued('access-rotated',expires:600);
    session=WorkspaceSession(auth,MemoryVault(),now:()=>clock);
    directory=SchoolDirectory(dio,session);
    await session.restore();await session.signIn();
    final generation=session.generation;
    final adapter=_TimetableAdapter((r){
      if(r.path==_own)return _json(200,{'displayName':'Synthetic learner'});
      expect(r.path,_today);
      clock=now.add(const Duration(seconds:280));
      return _json(200,_wire());
    });
    dio.httpClientAdapter=adapter;
    await expectLater(directory.learnerRecordedRegularPeriodsToday(school,cancel:CancelToken()),
      failure(DirectoryFailureKind.signInRequired));
    expect(session.generation,generation);
    expect((await session.access()).token,'access-rotated');
    expect(adapter.requests.map((r)=>r.path),[_own,_today]);
    final started=Completer<void>(),lateReply=Completer<_Response>();
    dio.httpClientAdapter=_TimetableAdapter((r){
      if(r.path==_own)return _json(200,{'displayName':'Synthetic learner'});
      expect(r.path,_today);
      started.complete();return lateReply.future;
    });
    final result=expectLater(directory.learnerRecordedRegularPeriodsToday(school,cancel:CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    await started.future;
    session.suspendProtectedReads();
    lateReply.complete(_json(200,_wire()));
    await result;
  });

  testWidgets('Today is an explicit learner tool; server date shown and denied/empty are distinct with no manual fallback or resume fetch',(tester)async{
    var exact=_json(200,_wire(on:'2028-03-01'));
    final adapter=_TimetableAdapter((r){
      if(r.path=='/api/v1/me/schools')return _json(200,[{...allowedSchool,'permissions':<String>[]}]);
      if(r.path==_own)return _json(200,{'displayName':'Synthetic learner'});
      if(r.path=='/api/v1/schools/$schoolId/my-student-homework')return _json(200,[]);
      expect(r.path,_today);
      expect(r.queryParameters,isEmpty);
      return exact;
    });
    dio.httpClientAdapter=adapter;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await openOwnHomework(tester);
    await tester.tap(find.text('Open my regular periods'));
    await tester.pumpAndSettle();
    expect(adapter.requests.where((r)=>r.path==_today||r.path==_exact),isEmpty);
    final field=find.byKey(const Key('learner-recorded-periods-date'));
    await tester.enterText(field,'2028-02-29');
    expect(adapter.requests.where((r)=>r.path==_today||r.path==_exact),isEmpty);
    final today=find.text("Check today's recorded periods");
    Future<void> checkToday()async{
      await tester.scrollUntilVisible(today,100,scrollable:find.byType(Scrollable).first);
      await tester.pump();
      expect(today.hitTestable(),findsOneWidget);
      await tester.tap(today.hitTestable());
      await tester.pumpAndSettle();
    }
    await checkToday();
    expect(tester.widget<TextField>(field).controller!.text,isEmpty);
    expect(find.text('School today at check: 2028-03-01'),findsOneWidget);
    expect(find.text(_course),findsOneWidget);
    exact=_json(404,null);
    await checkToday();
    expect(find.text(_course),findsNothing);
    expect(find.textContaining("Today's recorded periods are unavailable"),findsOneWidget);
    expect(find.text('No recorded regular periods for this date.'),findsNothing);
    exact=_json(200,_wire(on:'2028-03-02',empty:true));
    await checkToday();
    expect(find.text('School today at check: 2028-03-02'),findsOneWidget);
    expect(find.text('No recorded regular periods for this date.'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==_today),hasLength(3));
    expect(adapter.requests.where((r)=>r.path==_exact),isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(find.text('School today at check: 2028-03-02'),findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'),findsOneWidget);
    expect(adapter.requests.where((r)=>r.path==_today),hasLength(3));
  });

}
