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
    show AppLifecycleState, Card, Scrollable, Size;

import 'academic_browse_test.dart' show firstId, secondId;
import 'class_roster_test.dart' show firstClassId, member, studentAt;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _grant = 'placement_lifecycle.preview';
const _all = ['academics.read', 'academics.manage', 'students.read', _grant];
const _students = '/api/v1/schools/$schoolId/students';
final _learner = studentAt(1);
final _other = studentAt(2);
String _history(Map<String, String> student) =>
    '$_students/${student['id']}/placements';
String _path(String year, String classId, Map<String, String> student) =>
    '/api/v1/schools/$schoolId/academic-years/$year/classes/$classId/students/${student['id']}/placement-transition-context';
final _exact = _path(firstId, firstClassId, _learner);
const _laterClass = '220ebd61-9840-4986-998b-5f3705cfad48';
final _laterExact = _path(secondId, _laterClass, _learner);
const _action = 'View placement transition context';
const _refresh = 'Refresh placement transition context';
const _heading = 'Placement transition context';
const _past = {
  'yearId': firstId,
  'yearLabel': 'Prior academic year',
  'startsOn': '2028-02-29',
  'endsOn': '2029-02-28',
  'classId': firstClassId,
  'classLabel': 'Prior class',
  'section': 'North',
};
const _later = {
  'yearId': secondId,
  'yearLabel': 'Later academic year',
  'startsOn': '2029-03-01',
  'endsOn': '2030-02-28',
  'classId': _laterClass,
  'classLabel': 'Later class',
  'section': 'West',
};
Map<String, Object?> _member([List<String> grants = _all]) => {
  ...member,
  'permissions': grants,
};
Map<String, Object?> _record({bool inside = false}) => {
  'schoolToday': '2029-03-01',
  'timezone': 'Asia/Kathmandu',
  'sourceYearContainsSchoolToday': inside,
  'hasExactOutgoingPromotion': false,
  'otherPlacementYearIncludesSchoolToday': true,
  'hasLaterDatedPlacementYear': true,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member()]),
  _students => (200, [_learner, _other]),
  _ when r.path == _history(_learner) || r.path == _history(_other) => (
    200,
    [_later, _past],
  ),
  _ when r.path == _exact => (200, _record()),
  _ when r.path == _laterExact => (200, _record(inside: true)),
  _ => (404, null),
};

class _TransitionEnvelopeAdapter extends DirectoryAdapter {
  _TransitionEnvelopeAdapter(super.reply);

  String? cacheControl = 'no-store';
  String media = 'application/json';
  bool ranged = false,privateMembership=true,rangedMembership=false;
  String? exactAge,exactLength,exactEncoding;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    if(options.path==membershipPath){
      if(privateMembership)response.headers['cache-control']=['no-store'];
      if(rangedMembership)response.headers['content-range']=['bytes 0-10/99'];
      return response;
    }
    if (options.path != _exact && options.path != _laterExact) {
      return response;
    }
    response.headers[Headers.contentTypeHeader] = [media];
    if (cacheControl case final value?) {
      response.headers['cache-control'] = [value];
    }
    if (ranged) response.headers['content-range'] = ['bytes 0-80/200'];
    if(exactAge case final age?)response.headers['age']=[age];
    if(exactLength case final length?)response.headers['content-length']=[length];
    if(exactEncoding case final encoding?)response.headers['content-encoding']=[encoding];
    return response;
  }
}

class _RawTransitionAdapter extends DirectoryAdapter {
  _RawTransitionAdapter() : super(_standard);

  List<Uint8List> chunks = const [];
  Stream<Uint8List>? heldBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if(options.path!=_exact){
      final response=await super.fetch(options,data,cancel);
      if(options.path==membershipPath)response.headers['cache-control']=['no-store'];
      return response;
    }
    requests.add(options);
    return ResponseBody(
      heldBody??Stream.fromIterable(chunks),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }

  void setBody(String raw) {
    final bytes = utf8.encode(raw);
    final split = bytes.length ~/ 2;
    chunks = [
      Uint8List.fromList(bytes.sublist(0, split)),
      Uint8List.fromList(bytes.sublist(split)),
    ];
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DateTime clock;
  final school = SchoolMembership.fromJson(_member());
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);
  final signedOut = failure(DirectoryFailureKind.signInRequired);

  setUp(() {
    clock=now;
    session = WorkspaceSession(FakeAuth()..onRefresh=(_)=>issued('rotated',expires:600), MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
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

  Future<(StudentPlacementLink, List<StudentPlacement>)> choose() async {
    final selected = (await directory.students(
      school,
    )).students.first.placement!;
    return (selected, await directory.studentPlacements(school, selected));
  }

  Future<PlacementTransitionContext> read(
    (StudentPlacementLink, List<StudentPlacement>) selection, {
    bool latest = false,
    SchoolMembership? selectedSchool,
    StudentPlacementLink? selectedLearner,
    SchoolDirectory? selectedDirectory,
    CancelToken? cancel,
  }) => (selectedDirectory ?? directory).readPlacementTransitionContext(
    selectedSchool ?? school,
    selectedLearner ?? selection.$1,
    latest ? selection.$2.first : selection.$2.last,
    cancel: cancel ?? CancelToken(),
  );

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final text = find.text(label);
    final target =
        (label == _action
                ? find.descendant(
                    of: find.ancestor(
                      of: find.text('Later academic year'),
                      matching: find.byType(Card),
                    ),
                    matching: text,
                  )
                : text)
            .hitTestable();
    await tester.scrollUntilVisible(
      target,
      125,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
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
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'Student directory');
    await tap(tester, _learner['displayName']!);
  }

  test(
    'exact emitted placement, no-store GET and strict staff reproof',
    () async {
      final adapter = _TransitionEnvelopeAdapter(_standard);
      await signIn(adapter);
      final selection = await choose();
      final context = await read(selection);
      expect(context.schoolToday, DateTime.utc(2029, 3));
      expect(context.timezone, 'Asia/Kathmandu');
      expect(context.sourceYearContainsSchoolToday, isFalse);
      expect(context.hasExactOutgoingPromotion, isFalse);
      expect(context.otherPlacementYearIncludesSchoolToday, isTrue);
      expect(context.hasLaterDatedPlacementYear, isTrue);
      expect(adapter.requests.map((r) => r.path), [
        _students,
        _history(_learner),
        membershipPath,
        _exact,
        membershipPath,
      ]);
      final exact = adapter.requests[3];
      expect(exact.method, 'GET');
      expect(exact.queryParameters, isEmpty);
      expect(exact.data, isNull);
      expect(exact.followRedirects, isFalse);
      expect(exact.headers['Cache-Control'], 'no-store');
      expect(
        (await read(selection, latest: true)).sourceYearContainsSchoolToday,
        isTrue,
      );
      expect(adapter.requests[6].path, _laterExact);
    },
  );

  test(
    'foreign learner, school, directory, suspended or changed epoch and signed-out handles cannot probe',
    () async {
      final adapter = _TransitionEnvelopeAdapter(_standard);
      await signIn(adapter);
      final selection = await choose();
      final currentLearners = await directory.students(school);
      final foreignSchool = SchoolMembership.fromJson({
        ..._member(),
        'id': '25ae1571-a96c-40ed-8529-a25617d67576',
      });
      final before = adapter.requests.length;
      for (final item in currentLearners.students) {
        await expectLater(
          read(selection, selectedLearner: item.placement),
          forbidden,
        );
      }
      await expectLater(
        read(selection, selectedSchool: foreignSchool),
        forbidden,
      );
      await expectLater(
        read(selection, selectedDirectory: SchoolDirectory(dio, session)),
        forbidden,
      );
      await expectLater(
        read(selection, cancel: CancelToken()..cancel()),
        forbidden,
      );
      final epoch = session.suspendProtectedReads();
      await expectLater(read(selection), forbidden);
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(read(selection), forbidden);
      await session.signOut();
      await session.signIn();
      await expectLater(read(selection), forbidden);
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'any missing independent effective grant or revoked membership blocks before and after body',
    () async {
      List<Map<String, Object?>>? members;
      var exactRan = false;
      var postCheck = false;
      final adapter = _TransitionEnvelopeAdapter((r) {
        if (r.path == membershipPath &&
            members != null &&
            (!postCheck || exactRan)) {
          return (200, members);
        }
        if (r.path == _exact) exactRan = true;
        return _standard(r);
      });
      await signIn(adapter);
      final selection = await choose();
      for (final grant in _all) {
        members = [_member(_all.where((p) => p != grant).toList())];
        await expectLater(read(selection), forbidden);
      }
      members = [];
      await expectLater(read(selection), forbidden);
      expect(exactRan, isFalse);
      postCheck = true;
      await expectLater(read(selection), forbidden);
      expect(exactRan, isTrue);
      expect(adapter.requests.where((r) => r.path == _exact), hasLength(1));
    },
  );

  test(
    'denied, absent or unauthorized exact context never probes any fallback or retries',
    () async {
      var exactStatus = 404;
      var memberStatus = 200;
      final adapter = _TransitionEnvelopeAdapter(
        (r) => switch (r.path) {
          _ when r.path == _exact => (exactStatus, _record()),
          membershipPath when memberStatus == 401 => (401, null),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final selection = await choose();
      for (final status in [403, 404, 401]) {
        exactStatus = status;
        final start = adapter.requests.length;
        await expectLater(
          read(selection),
          status == 401 ? signedOut : forbidden,
        );
        expect(adapter.requests.skip(start).map((r) => r.path), [
          membershipPath,
          _exact,
        ]);
      }
      memberStatus = 401;
      final start = adapter.requests.length;
      await expectLater(read(selection), signedOut);
      expect(adapter.requests.skip(start).map((r) => r.path), [membershipPath]);
    },
  );

  test(
    'strict six facts reject malformed date/zone, unsupported payload or changed window',
    () async {
      Object? payload = _record();
      final adapter = _TransitionEnvelopeAdapter(
        (r) => r.path == _exact ? (200, payload) : _standard(r),
      );
      await signIn(adapter);
      final selection = await choose();
      for (final wrong in [
        null,
        [],
        {..._record(), 'eligibility': true},
        {..._record()}..remove('hasExactOutgoingPromotion'),
        {..._record(), 'schoolToday': '2029-02-29'},
        {..._record(), 'timezone': 'Asia/Kathmandu\nOther'},
        {..._record(), 'hasLaterDatedPlacementYear': null},
        {..._record(), 'otherPlacementYearIncludesSchoolToday': 'true'},
        _record(inside: true),
      ]) {
        payload = wrong;
        await expectLater(read(selection), invalid);
      }
      payload = {..._record(inside: true), 'schoolToday': _past['endsOn']};
      expect((await read(selection)).sourceYearContainsSchoolToday, isTrue);
    },
  );

  test(
    'raw streamed object rejects repeated plain or equivalent escaped keys',
    () async {
      final adapter = _RawTransitionAdapter();
      await signIn(adapter);
      final selection = await choose();
      final valid = jsonEncode(_record());
      // A legal escape has the same field identity and is fine once.
      adapter.setBody(valid.replaceFirst('"timezone"', r'"time\u007aone"'));
      expect((await read(selection)).timezone, 'Asia/Kathmandu');
      for (final duplicate in ['"timezone"', r'"time\u007aone"']) {
        // A naive decoded Map would silently collapse the duplicate to the
        // expected six fields, and its later valid value would look safe.
        adapter.setBody('{$duplicate:"Unexpected/Zone",${valid.substring(1)}');
        final before = adapter.requests.length;
        await expectLater(read(selection), invalid);
        expect(adapter.requests.skip(before).map((r) => r.path), [
          membershipPath,
          _exact,
        ]);
      }
    },
  );

  test(
    'wire byte bound rejects oversized body and cancels its own request',
    () async {
      final adapter = _RawTransitionAdapter();
      await signIn(adapter);
      final selection = await choose();
      final valid = jsonEncode(_record());
      adapter.setBody(valid.padRight(2048));
      expect((await read(selection)).timezone, 'Asia/Kathmandu');
      adapter.setBody(valid.padRight(2049));
      final cancel = CancelToken();
      final before = adapter.requests.length;
      await expectLater(read(selection, cancel: cancel), invalid);
      expect(cancel.isCancelled, isFalse);
      final owned=adapter.requests.last.cancelToken;
      expect(identical(owned,cancel),isFalse);
      expect(owned?.isCancelled,isTrue);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        _exact,
      ]);
      adapter.chunks = [
        Uint8List.fromList([0xc0, 0xaf]),
      ];
      await expectLater(read(selection), invalid);
    },
  );


  test('exact bearer proof rejects duplicate, mismatched, nonprivate or incomplete membership before context',()async{
    Object? members=[_member()];
    final adapter=_TransitionEnvelopeAdapter((r)=>r.path==membershipPath?(200,members):_standard(r));
    await signIn(adapter);
    final selection=await choose();
    for(final malformed in <Object>[
      [_member(),_member()],
      [_member([..._all,_grant])],
    ]){
      members=malformed;
      await expectLater(read(selection),invalid);
    }
    for(final changed in <Object>[
      [{..._member(),'slug':'changed-school'}],
      [{..._member(),'displayName':'Changed school'}],
    ]){
      members=changed;
      await expectLater(read(selection),forbidden);
    }
    members=[_member()];
    adapter.privateMembership=false;
    await expectLater(read(selection),invalid);
    adapter.privateMembership=true;adapter.rangedMembership=true;
    await expectLater(read(selection),invalid);
    expect(adapter.requests.where((r)=>r.path==_exact),isEmpty);
  });

  test('private context rejects duplicate cache directives age length and unsupported coding without final proof',()async{
    final adapter=_TransitionEnvelopeAdapter(_standard);
    await signIn(adapter);
    final selection=await choose();
    for(final bad in ['cache','age','length','coding']){
      adapter.cacheControl=bad=='cache'?'no-store, no-store':'no-store';
      adapter.exactAge=bad=='age'?'1':null;
      adapter.exactLength=bad=='length'?'1':null;
      adapter.exactEncoding=bad=='coding'?'br':null;
      final before=adapter.requests.length;
      await expectLater(read(selection),invalid);
      expect(adapter.requests.skip(before).map((r)=>r.path),[membershipPath,_exact]);
      expect(adapter.requests.last.cancelToken?.isCancelled,isTrue);
    }
  });

  for(final held in ['headers','final membership']){
    test('rotation during held $held cancels only owned read and does not issue late suffix',()async{
      final entered=Completer<void>(),finish=Completer<(int,Object?)>();
      var exactRan=false;
      final adapter=_TransitionEnvelopeAdapter((r){
        if(r.path==_exact){
          exactRan=true;
          if(held=='headers'){entered.complete();return finish.future;}
        }
        if(held=='final membership'&&exactRan&&r.path==membershipPath){entered.complete();return finish.future;}
        return _standard(r);
      });
      await signIn(adapter);
      final selection=await choose(),lease=await session.access(),caller=CancelToken();
      final pending=read(selection,cancel:caller),rejected=expectLater(pending,signedOut);
      await entered.future;
      final owned=adapter.requests.last.cancelToken,count=adapter.requests.length;
      try{
        expect(identical(owned,caller),isFalse);
        await session.access(rejected:lease);
        await rejected.timeout(const Duration(seconds:2));
        expect(owned?.isCancelled,isTrue);expect(caller.isCancelled,isFalse);
        expect(adapter.requests.length,count);
      }finally{finish.complete(held=='headers'?(200,_record()):(200,[_member()]));}
      await Future<void>.delayed(const Duration(milliseconds:50));
      expect(adapter.requests.length,count);
      expect(caller.isCancelled,isFalse);
      expect(adapter.requests.where((r)=>r.path==_exact),hasLength(1));
    });
  }

  test('rotation interrupts held partial body before a late suffix and preserves caller token',()async{
    final adapter=_RawTransitionAdapter();
    final listened=Completer<void>(),body=StreamController<Uint8List>(onListen:()=>listened.complete());
    adapter.heldBody=body.stream;
    await signIn(adapter);
    final selection=await choose(),lease=await session.access(),caller=CancelToken();
    final pending=read(selection,cancel:caller),rejected=expectLater(pending,signedOut);
    await listened.future;
    final bytes=utf8.encode(jsonEncode(_record())),split=bytes.length~/2;
    body.add(Uint8List.fromList(bytes.sublist(0,split)));
    await Future<void>.delayed(Duration.zero);
    final count=adapter.requests.length,owned=adapter.requests.last.cancelToken;
    try{
      await session.access(rejected:lease);
      await rejected.timeout(const Duration(seconds:2));
      expect(owned?.isCancelled,isTrue);expect(caller.isCancelled,isFalse);
      expect(adapter.requests.length,count);
    }finally{
      body.add(Uint8List.fromList(bytes.sublist(split)));
      unawaited(body.close());
    }
    await Future<void>.delayed(const Duration(milliseconds:50));
    expect(adapter.requests.length,count);
    expect(adapter.requests.where((r)=>r.path==_exact),hasLength(1));
    expect(caller.isCancelled,isFalse);
  });

  testWidgets(
    'explicit exact row only; large text shows facts without names, actions, or target',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = _TransitionEnvelopeAdapter(_standard);
      await open(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _laterExact), isEmpty);
      await tap(tester, _action);
      expect(find.text(_heading), findsOneWidget);
      expect(
        adapter.requests.where((r) => r.path == _laterExact),
        hasLength(1),
      );
      expect(adapter.requests.where((r) => r.path == _exact), isEmpty);
      expect(
        find.textContaining('School zone: Asia/Kathmandu'),
        findsOneWidget,
      );
      expect(
        find.textContaining('They do not establish current enrollment'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Another recorded placement year starts later').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(_learner['displayName']!), findsNothing);
      expect(find.text(_laterClass), findsNothing);
      expect(find.text('Promote student'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('provenance alone does not show transition context or probe it', (
    tester,
  ) async {
    final adapter = _TransitionEnvelopeAdapter(
      (r) => r.path == membershipPath
          ? (
              200,
              [
                _member([
                  'academics.read',
                  'students.read',
                  'academics.manage',
                  'placement_provenance.read',
                ]),
              ],
            )
          : _standard(r),
    );
    await open(tester, adapter);
    expect(find.text('Placement history'), findsOneWidget);
    expect(find.text('View recorded placement details'), findsWidgets);
    expect(find.text(_action), findsNothing);
    expect(
      adapter.requests.where(
        (r) => r.path.endsWith('/placement-transition-context'),
      ),
      isEmpty,
    );
  });

  test('valid-looking exact facts require complete private JSON and do not reach the final grant proof', () async {
    final adapter = _TransitionEnvelopeAdapter(_standard);
    await signIn(adapter);
    final selection = await choose();
    for (final (cache, media, ranged) in [
      ('no-store', 'application/json', true),
      (null, 'application/json', false),
      ('public, no-store', 'application/json', false),
      ('no-store', 'text/plain', false),
      ('no-store', 'application/json; charset=other', false),
    ]) {
      adapter.cacheControl = cache;
      adapter.media = media;
      adapter.ranged = ranged;
      final before = adapter.requests.length;
      await expectLater(read(selection), invalid);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        _exact,
      ]);
      expect(adapter.requests.last.cancelToken?.isCancelled, isTrue);
    }
    adapter.cacheControl = 'Private, No-Store';
    adapter.media = 'application/json; charset=UTF-8';
    adapter.ranged = false;
    final proof = await read(selection);
    expect(proof.hasExactOutgoingPromotion, isFalse);
    expect(adapter.requests.reversed.take(3).map((r) => r.path), [
      membershipPath,
      _exact,
      membershipPath,
    ]);
  });

  testWidgets(
    'ranged placement response cannot say whether this exact outgoing promotion occurred',
    (tester) async {
      final adapter = _TransitionEnvelopeAdapter(_standard)..ranged = true;
      await open(tester, adapter);
      final before = adapter.requests.length;
      await tap(tester, _action);
      // Named stock witness: stock accepts the ranged 200's well-formed body
      // as recorded facts and therefore does not show this unavailable state.
      expect(
        find.text('Placement transition context could not be verified'),
        findsOneWidget,
      );
      expect(
        find.text('Outgoing promotion recorded for this placement'),
        findsNothing,
      );
      expect(find.text(_heading), findsNothing);
      expect(find.textContaining('Asia/Kathmandu'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        _laterExact,
      ]);

      adapter.ranged = false;
      final beforeRetry = adapter.requests.length;
      await tap(tester, 'Try again');
      expect(find.text(_heading), findsOneWidget);
      expect(
        find.text('Outgoing promotion recorded for this placement'),
        findsOneWidget,
      );
      expect(adapter.requests.skip(beforeRetry).map((r) => r.path), [
        membershipPath,
        _laterExact,
        membershipPath,
      ]);
      expect(adapter.requests.any((r) => r.path == _exact), isFalse);
      expect(
        adapter.requests.every((r) => r.method == 'GET' && r.data == null),
        isTrue,
      );
    },
  );

  testWidgets('initial preview grant loss before the first context load settles without facts or automatic reload',(tester)async{
    var gone=false;
    final adapter=_TransitionEnvelopeAdapter((r)=>gone&&r.path==membershipPath
      ?(200,[_member(['academics.read','students.read','academics.manage'])]):_standard(r));
    await open(tester,adapter);
    gone=true;
    final before=adapter.requests.length;
    await tap(tester,_action);
    expect(find.text('Access no longer available'),findsOneWidget);
    expect(find.text(_heading),findsNothing);
    expect(find.textContaining('Asia/Kathmandu'),findsNothing);
    expect(adapter.requests.skip(before).map((r)=>r.path),[membershipPath]);
    final count=adapter.requests.length;
    await tester.pump(const Duration(milliseconds:600));
    expect(adapter.requests.length,count);
  });

  testWidgets(
    'revoked effective preview on refresh removes prior facts with no body request',
    (tester) async {
      var gone = false;
      final adapter = _TransitionEnvelopeAdapter(
        (r) => gone && r.path == membershipPath
            ? (
                200,
                [
                  _member([
                    'academics.read',
                    'students.read',
                    'academics.manage',
                  ]),
                ],
              )
            : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, _action);
      expect(find.text(_heading), findsOneWidget);
      gone = true;
      await tap(tester, _refresh);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text(_heading), findsNothing);
      expect(find.textContaining('Asia/Kathmandu'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _laterExact),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'foreground lock cancels exact request, rejects late facts and does not reopen on resume',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = _TransitionEnvelopeAdapter(
        (r) => r.path == _laterExact ? pending.future : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, _action, settle: false);
      for (
        var i = 0;
        i < 25 && adapter.requests.last.path != _laterExact;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final exact = adapter.requests.last;
      expect(exact.path, _laterExact);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(exact.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _record(inside: true)));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_heading), findsNothing);
      expect(find.textContaining('Asia/Kathmandu'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _laterExact),
        hasLength(1),
      );
    },
  );

  for(final loss in ['rotation','idle expiry']){
    testWidgets('retained placement context scrubs on $loss without automatic reload',(tester)async{
      final adapter=_TransitionEnvelopeAdapter(_standard);
      await open(tester,adapter);await tap(tester,_action);
      expect(find.text(_heading),findsOneWidget);
      expect(find.textContaining('Asia/Kathmandu'),findsOneWidget);
      final count=adapter.requests.length;
      if(loss=='rotation'){final lease=await session.access();await session.access(rejected:lease);}
      else{clock=now.add(const Duration(days:1));await tester.pump(const Duration(milliseconds:300));}
      await tester.pumpAndSettle();
      expect(find.text(_heading),findsNothing);
      expect(find.textContaining('Asia/Kathmandu'),findsNothing);
      expect(find.text('Outgoing promotion recorded for this placement'),findsNothing);
      expect(find.text(_refresh),findsNothing);
      expect(adapter.requests.length,count);
    });
  }
}
