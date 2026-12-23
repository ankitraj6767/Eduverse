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
    show AppLifecycleState, FilledButton, Scrollable, Size;

import 'my_children_test.dart' show activeMember, membershipPath, otherMember;
import 'class_roster_test.dart' show studentAt;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _base = '/api/v1/schools/$schoolId';
const _cap = '$_base/academic-rollover/capabilities';
const _years = '$_base/academic-years';
const _grants = [
  'academic_rollover.preview',
  'academics.manage',
  'academics.read',
  'students.read',
];
final _member = {...activeMember, 'permissions': _grants};
String _id(int n) => '01faf405-46c1-4d93-835f-${n.toString().padLeft(12, '0')}';
String _classes(int year) => '$_years/${_id(year)}/classes';
final _preview = '${_classes(1)}/${_id(11)}/rollover-preview';
const _labels = ('2026–27', '2027–28');
const _dates = (('2026-06-01', '2027-05-31'), ('2027-06-01', '2028-05-31'));
const _classLabels = ('Grade Seven', 'Grade Eight');
const _sections = ('A', 'B');

Map<String, Object?> _year(int year) => {
  'id': _id(year),
  'label': year == 1 ? _labels.$1 : _labels.$2,
  'startsOn': year == 1 ? _dates.$1.$1 : _dates.$2.$1,
  'endsOn': year == 1 ? _dates.$1.$2 : _dates.$2.$2,
};
Map<String, Object?> _course(int year) => {
  'id': _id(year + 10),
  'yearId': _id(year),
  'label': year == 1 ? _classLabels.$1 : _classLabels.$2,
  'section': year == 1 ? _sections.$1 : _sections.$2,
};
Map<String, Object?> _offering(int year) {
  final academic = _year(year);
  final course = _course(year);
  return {
    'yearId': academic['id'],
    'yearLabel': academic['label'],
    'startsOn': academic['startsOn'],
    'endsOn': academic['endsOn'],
    'classId': course['id'],
    'classLabel': course['label'],
    'section': course['section'],
  };
}

Map<String, Object?> _counts({bool next = true}) => {
  'total': 21,
  'readyNewPlacement': next ? 8 : 0,
  'readyExistingTargetPlacement': next ? 3 : 0,
  'alreadyPromoted': 5,
  'otherPromotion': 2,
  'targetClassConflict': next ? 3 : 0,
  'targetNotNextYear': next ? 0 : 14,
};

Map<String, Object?> _summary({bool next = true}) => {
  'policy': 'manual-next-year-v1',
  'source': _offering(1),
  'target': _offering(2),
  'schoolToday': '2027-05-31',
  'targetIsNextYear': next,
  'snapshot': List.filled(64, 'e').join(),
  'counts': _counts(next: next),
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member]),
  _cap => (200, {'enabled': true}),
  _years => (200, [_year(1), _year(2)]),
  _ when r.path == _classes(1) => (200, [_course(1)]),
  _ when r.path == _classes(2) => (200, [_course(2)]),
  _ when r.path == _preview => (200, _summary()),
  _ => (404, null),
};

class _PrivateRolloverAdapter extends DirectoryAdapter {
  _PrivateRolloverAdapter(super.reply);

  String? rawCapability;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (code, body) = await reply(options);
    return ResponseBody.fromString(
      options.path == _cap && rawCapability != null
          ? rawCapability!
          : jsonEncode(body),
      code,
      headers: {
        'content-type': ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member);
  final forbidden = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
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

  Future<RolloverSelection> select() async {
    final years = await directory.rolloverYears(school);
    final source = (await directory.rolloverClasses(
      school,
      years.first,
    )).single;
    final targets = await directory.rolloverYears(school, source: source);
    expect(targets.map((item) => item.label), [_labels.$2]);
    final target = (await directory.rolloverClasses(
      school,
      targets.single,
    )).single;
    return RolloverSelection.review(source, target)!;
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      155,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    String entry = 'Academic rollover preview',
  }) async {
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
    await tap(tester, entry);
  }

  Future<void> choose(WidgetTester tester) async {
    await tap(tester, _labels.$1);
    await tap(tester, 'Grade Seven · Section A');
    await tap(tester, _labels.$2);
    await tap(tester, 'Grade Eight · Section B');
  }

  test(
    'every independent granted picker role and current module capability required before options',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (403, null) : _standard(r),
      );
      await signIn(adapter);
      for (final permission in _grants) {
        final missing = SchoolMembership.fromJson({
          ...activeMember,
          'permissions': _grants.where((item) => item != permission).toList(),
        });
        await expectLater(directory.rolloverYears(missing), forbidden);
      }
      expect(adapter.requests, isEmpty);
      await expectLater(directory.rolloverYears(school), forbidden);
      expect(adapter.requests.map((r) => r.path), [membershipPath, _cap]);
    },
  );

  test(
    'preview revalidates exact source and target plus current grants without learner reads',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final plan = await select();
      expect(RolloverSelection.review(plan.source, plan.source), isNull);
      final before = adapter.requests.length;
      final preview = await directory.previewAcademicRollover(school, plan);
      expect(preview.targetIsNextYear, isTrue);
      expect(preview.schoolToday, DateTime.utc(2027, 5, 31));
      expect(preview.counts.total, 21);
      expect(preview.counts.readyNew, 8);
      expect(preview.counts.readyExisting, 3);
      expect(preview.counts.alreadyRecorded, 5);
      expect(preview.counts.otherDestination, 2);
      expect(preview.counts.targetClassConflict, 3);
      expect(preview.counts.targetNotNextYear, 0);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        membershipPath,
        _cap,
        _years,
        _classes(1),
        _classes(2),
        _preview,
        membershipPath,
        _cap,
      ]);
      final request = adapter.requests.singleWhere((r) => r.path == _preview);
      expect(request.queryParameters, {
        'targetYearId': _id(2),
        'targetClassId': _id(12),
      });
      expect(
        adapter.requests.every(
          (r) =>
              r.method == 'GET' &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      expect(
        adapter.requests.where((r) => r.path.contains('/students')),
        isEmpty,
      );
    },
  );

  test(
    'other scope, directory or lock epoch cannot reuse selections',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await signIn(adapter);
      final plan = await select();
      final before = adapter.requests.length;
      final other = SchoolMembership.fromJson({
        ...otherMember,
        'permissions': _grants,
      });
      await expectLater(
        directory.previewAcademicRollover(other, plan),
        forbidden,
      );
      await expectLater(
        SchoolDirectory(dio, session).previewAcademicRollover(school, plan),
        forbidden,
      );
      await expectLater(
        directory.rolloverYears(other, source: plan.source),
        forbidden,
      );
      session.suspendProtectedReads();
      await expectLater(
        directory.previewAcademicRollover(school, plan),
        forbidden,
      );
      expect(adapter.requests, hasLength(before));
    },
  );

  test(
    'changed exact selection or revoked role stops prior to protected counts',
    () async {
      var rename = false;
      var revoke = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          membershipPath when revoke => (
            200,
            [
              {
                ..._member,
                'permissions': ['students.read'],
              },
            ],
          ),
          _ when r.path == _classes(2) && rename => (
            200,
            [
              {..._course(2), 'label': 'New label'},
            ],
          ),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final plan = await select();
      rename = true;
      await expectLater(
        directory.previewAcademicRollover(school, plan),
        throwsA(RolloverPreviewIssue.changedSelection),
      );
      expect(adapter.requests.last.path, _classes(2));
      revoke = true;
      await expectLater(
        directory.previewAcademicRollover(school, plan),
        forbidden,
      );
      expect(adapter.requests.last.path, membershipPath);
      expect(adapter.requests.where((r) => r.path == _preview), isEmpty);
    },
  );

  test(
    'role revoked just after exact preview never publishes counts',
    () async {
      var revoke = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _preview) revoke = true;
        return r.path == _cap && revoke ? (403, null) : _standard(r);
      });
      await signIn(adapter);
      final plan = await select();
      await expectLater(
        directory.previewAcademicRollover(school, plan),
        forbidden,
      );
      expect(adapter.requests.last.path, _cap);
    },
  );

  test(
    'wrong path projection, unexpected rows or inconsistent counts fail closed; replay counted before next-year check',
    () async {
      await signIn(DirectoryAdapter(_standard));
      final plan = await select();
      for (final invalidBody in [
        {
          ..._summary(),
          'learners': ['Hidden name'],
        },
        {..._summary(), 'policy': 'future-policy'},
        {..._summary(), 'snapshot': 'not-a-sha'},
        {..._summary(), 'schoolToday': 'not-a-day'},
        {
          ..._summary(),
          'counts': {..._counts(), 'total': 22},
        },
        {
          ..._summary(),
          'counts': {..._counts(), 'total': 1001, 'readyNewPlacement': 988},
        },
        {
          ..._summary(),
          'counts': {
            ..._counts(),
            'readyNewPlacement': 7,
            'targetNotNextYear': 1,
          },
        },
        {
          ..._summary(),
          'counts': {
            ..._counts(next: false),
            'readyNewPlacement': 1,
            'targetNotNextYear': 13,
          },
          'targetIsNextYear': false,
        },
      ]) {
        dio.httpClientAdapter = DirectoryAdapter(
          (r) => r.path == _preview ? (200, invalidBody) : _standard(r),
        );
        await expectLater(
          directory.previewAcademicRollover(school, plan),
          invalid,
        );
      }
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _preview
            ? (
                200,
                {
                  ..._summary(),
                  'target': {..._offering(2), 'classId': _id(99)},
                },
              )
            : _standard(r),
      );
      await expectLater(
        directory.previewAcademicRollover(school, plan),
        forbidden,
      );
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => r.path == _preview ? (200, _summary(next: false)) : _standard(r),
      );
      final replay = await directory.previewAcademicRollover(school, plan);
      expect(replay.targetIsNextYear, isFalse);
      expect(replay.counts.alreadyRecorded, 5);
      expect(replay.counts.targetNotNextYear, 14);
    },
  );

  testWidgets(
    'large text needs explicit exact cohort review and shows only counts',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await open(tester, adapter);
      await choose(tester);
      expect(adapter.requests.where((r) => r.path == _preview), isEmpty);
      await tap(tester, 'Run cohort preview');
      await tester.scrollUntilVisible(
        find.text('Total in source class').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('21'), findsOneWidget);
      expect(find.text(_id(11)), findsNothing);
      expect(find.text(List.filled(64, 'e').join()), findsNothing);
      expect(find.text('Promote'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('selected rollover route loads only explicit first page and observes selected reasons, then clears on relock', (tester) async {
    final rosterPath='${_classes(1)}/${_id(11)}/students',selectedPath='$_preview/selected';
    Map<String,Object?> learner(int n)=>{'id':_id(30+n),
      'studentNumber':'S-$n','displayName':'Synthetic rollover learner $n'};
    final adapter=_PrivateRolloverAdapter((r){
      if(r.path==rosterPath){
        expect(r.method,'GET');expect(r.queryParameters,{'limit':50});
        return (200,[learner(1),learner(2),learner(3)]);
      }
      if(r.path==selectedPath){
        expect(r.method,'POST');expect(r.queryParameters,isEmpty);
        expect(r.data,{'targetYearId':_id(2),'targetClassId':_id(12),'studentIds':[_id(31),_id(33)]});
        return (200,{'schoolId':schoolId,'sourceYearId':_id(1),'sourceClassId':_id(11),
          'targetYearId':_id(2),'targetClassId':_id(12),'schoolDay':'2027-05-31',
          'policy':'manual-next-year-v1','targetIsNextYear':true,
          'rows':[{'studentId':_id(31),'reason':'READY_NEW_PLACEMENT'},
            {'studentId':_id(33),'reason':'OTHER_PROMOTION'}],
          'counts':{'total':2,'readyNewPlacement':1,'readyExistingTargetPlacement':0,
            'alreadyPromoted':0,'otherPromotion':1,'targetClassConflict':0,'targetNotNextYear':0}});
      }
      return _standard(r);
    });
    List<RequestOptions> requests(String path)=>adapter.requests.where((r)=>r.path==path).toList();
    await open(tester,adapter);
    await choose(tester);
    expect(requests(rosterPath),isEmpty);expect(requests(selectedPath),isEmpty);
    await tap(tester,'Review selected known learner reasons');
    expect(find.text('Selected learner rollover reason preview'),findsOneWidget);
    expect(requests(rosterPath),isEmpty);expect(requests(selectedPath),isEmpty);
    Future<void> perform(String label,Finder ready) async {
      final button=find.text(label);
      await tester.scrollUntilVisible(button,125,scrollable:find.byType(Scrollable).first);
      await tester.pump();
      expect(button.hitTestable(),findsOneWidget);
      await tester.runAsync(()async{await tester.tap(button.hitTestable());});
      for(var attempt=0;attempt<100;attempt++){
        await tester.runAsync(()async{await Future<void>.delayed(const Duration(milliseconds:10));});
        await tester.pump();
        if(ready.evaluate().isNotEmpty)break;
      }
      expect(ready,findsOneWidget);
    }
    await perform('Load first authorized roster page',find.text('Selected learners: 0 of at most 50'));
    expect(requests(rosterPath),hasLength(1));expect(requests(selectedPath),isEmpty);
    final check=find.widgetWithText(FilledButton,'Check exact selected recorded reasons');
    await tester.scrollUntilVisible(check,125,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(tester.widget<FilledButton>(check).onPressed,isNull);
    await tester.scrollUntilVisible(find.text('Synthetic rollover learner 1'),-125,
      scrollable:find.byType(Scrollable).first);
    await tester.pump();
    await tap(tester,'Synthetic rollover learner 1');
    await tap(tester,'Synthetic rollover learner 3');
    expect(requests(selectedPath),isEmpty);
    await tester.scrollUntilVisible(check,125,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(tester.widget<FilledButton>(check).onPressed,isNotNull);
    await perform('Check exact selected recorded reasons',
      find.text('Change selected learners'));
    expect(requests(selectedPath),hasLength(1));
    expect(requests(rosterPath),hasLength(3));
    expect(requests(_preview),isEmpty);
    final reason=find.text(RecordedLearnerRolloverReason.otherPromotion.label);
    await tester.scrollUntilVisible(reason,-120,scrollable:find.byType(Scrollable).first);
    await tester.pump();
    expect(reason,findsOneWidget);
    expect(find.text('Synthetic rollover learner 2 · S-2'),findsNothing);
    expect(find.text(_id(31)),findsNothing);
    expect(find.text('Review exact single-learner apply'),findsNothing);
    expect(adapter.requests.where((r)=>r.method!='GET'),hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Workspace hidden'),findsOneWidget);
    expect(reason,findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Oak Grove'),findsOneWidget);
    expect(requests(selectedPath),hasLength(1));
  });

  testWidgets('a known placement opens one deliberate exact rollover read', (
    tester,
  ) async {
    const students = '$_base/students';
    final student = studentAt(1);
    final placement = '$students/${student['id']}/placements';
    final exact = '$_preview/students/${student['id']}';
    final snapshot = _summary()['snapshot']!;
    final response = {
      'reason': 'ALREADY_PROMOTED',
      'canUseManualPromotion': true,
      'snapshot': snapshot,
    };
    var enabled = true;
    var wrongSource = false, wrongTarget = false, revokeAfterExact = false;
    var mode = 0;
    final adapter = _PrivateRolloverAdapter((r) {
      if (r.path == membershipPath && !enabled) {
        return (
          200,
          [
            {
              ..._member,
              'permissions': ['academics.read', 'students.read'],
            },
          ],
        );
      }
      if (r.path == students) return (200, [student]);
      if (r.path == placement) return (200, [_offering(1)]);
      if (r.path == _classes(1) && wrongSource) {
        return (
          200,
          [
            {..._course(1), 'id': _id(91)},
          ],
        );
      }
      if (r.path == _preview && wrongTarget) {
        return (200, {..._summary(), 'target': _offering(1)});
      }
      if (r.path == exact) {
        if (revokeAfterExact) enabled = false;
        return switch (mode) {
          1 => (409, null),
          2 => (200, {...response, 'snapshot': List.filled(64, 'f').join()}),
          3 => (200, {...response, 'studentId': 'must-not-render'}),
          _ => (200, response),
        };
      }
      return _standard(r);
    });
    List<RequestOptions> pointReads() =>
        adapter.requests.where((r) => r.path == exact).toList();
    const openExact = 'Review rollover for this placement';
    const check = 'Check this learner’s rollover record';
    const recorded = 'A promotion to the selected target was recorded';
    const unavailable =
        'The exact rollover record could not be verified. No reason is shown.';

    await open(tester, adapter, entry: 'Student directory');
    await tap(tester, student['displayName']!);
    expect(find.text('Placement history'), findsOneWidget);
    expect(pointReads(), isEmpty);
    expect(find.text(openExact), findsOneWidget);
    wrongSource = true;
    await tap(tester, openExact);
    expect(find.text('Choose target academic year'), findsNothing);
    expect(pointReads(), isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    wrongSource = false;
    await tap(tester, openExact);
    expect(find.text('Choose target academic year'), findsOneWidget);
    expect(find.text('Choose source academic year'), findsNothing);
    await tap(tester, _labels.$2);
    await tap(tester, 'Grade Eight · Section B');
    expect(find.text('Review selected known learner reasons'),findsNothing);
    wrongTarget = true;
    await tap(tester, 'Review this rollover context');
    expect(find.text(check), findsNothing);
    expect(pointReads(), isEmpty);
    wrongTarget = false;
    await tap(tester, 'Check context again');
    expect(find.text(check), findsOneWidget);
    expect(pointReads(), isEmpty);

    await tap(tester, check);
    expect(find.text(recorded), findsOneWidget);
    expect(pointReads(), hasLength(1));
    expect(pointReads().single.queryParameters, {
      'targetYearId': _id(2),
      'targetClassId': _id(12),
      'expectedSnapshot': snapshot,
      'expectedSchoolDay': '2027-05-31',
    });
    expect(find.text(student['id']!), findsNothing);
    expect(find.text('Promote learner'), findsNothing);

    for (final fault in [1, 2, 3]) {
      await tap(tester, 'Back to review this rollover context');
      mode = fault;
      await tap(tester, check);
      expect(find.text(unavailable), findsOneWidget);
      expect(find.text(recorded), findsNothing);
      expect(find.text('must-not-render'), findsNothing);
    }

    await tap(tester, 'Back to review this rollover context');
    mode = 0;
    revokeAfterExact = true;
    await tap(tester, check);
    expect(find.text(unavailable), findsOneWidget);
    expect(find.text(recorded), findsNothing);
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    expect(
      adapter.requests.where((r) => r.path.startsWith('$_preview/students/')),
      hasLength(5),
    );
    expect(adapter.requests.where((r) => r.path == students), hasLength(1));
  });

  testWidgets(
    'exact single-learner ready review avoids a cohort and fails closed',
    (tester) async {
      const students = '$_base/students';
      final student = studentAt(1);
      final placement = '$students/${student['id']}/placements';
      final exact =
          '${_classes(1)}/${_id(11)}/rollover-review/students/${student['id']}';
      final fingerprint = List.filled(64, 'd').join();
      final ready = {
        'fingerprint': fingerprint,
        'schoolDay': '2027-05-31',
        'schoolTimezone': 'Asia/Kolkata',
        'reason': 'READY_NEW_PLACEMENT',
        'applyAvailable': false,
      };
      var enabled = true;
      var wrongTarget = false;
      var mode = 0;
      final adapter = _PrivateRolloverAdapter((r) {
        if (r.path == membershipPath && !enabled) {
          return (
            200,
            [
              {..._member, 'permissions': ['academics.read', 'students.read']},
            ],
          );
        }
        if (r.path == students) return (200, [student]);
        if (r.path == placement) return (200, [_offering(1)]);
        if (r.path == _classes(2) && wrongTarget) {
          return (200, [{..._course(2), 'label': 'Changed target'}]);
        }
        if (r.path == _preview) return (422, null);
        if (r.path == exact) {
          if (mode == 7) enabled = false;
          return switch (mode) {
            1 => (200, {...ready, 'reason': 'READY_EXISTING_TARGET_PLACEMENT'}),
            2 => (200, {...ready, 'fingerprint': 'invalid'}),
            3 => (200, {...ready, 'schoolDay': '2027-02-30'}),
            4 => (200, {...ready, 'schoolTimezone': 'not a timezone'}),
            5 => (200, {...ready, 'applyAvailable': true}),
            6 => (200, {...ready, 'learner': 'must-not-render'}),
            8 => (409, null),
            _ => (200, ready),
          };
        }
        return _standard(r);
      });
      List<RequestOptions> reads() =>
          adapter.requests.where((r) => r.path == exact).toList();
      const openReady = 'Read exact single-learner review';
      const refresh = 'Check exact ready review again';
      const unavailable =
          'The exact ready review could not be verified. No reason is shown.';
      final newLabel = RecordedLearnerRolloverReason.sourcePlacementOnly.label;
      final existingLabel = RecordedLearnerRolloverReason.exactTargetPlacement.label;

      await open(tester, adapter, entry: 'Student directory');
      await tap(tester, student['displayName']!);
      await tap(tester, 'Review rollover for this placement');
      await tap(tester, _labels.$2);
      await tap(tester, 'Grade Eight · Section B');
      expect(reads(), isEmpty);

      wrongTarget = true;
      await tap(tester, openReady);
      expect(find.text(unavailable), findsOneWidget);
      expect(reads(), isEmpty);
      wrongTarget = false;
      adapter.rawCapability = r'{"enabled":false,"enabl\u0065d":true}';
      await tap(tester, refresh);
      expect(find.text(unavailable), findsOneWidget);
      expect(reads(), isEmpty);
      adapter.rawCapability = null;
      await tap(tester, refresh);
      final readyText = find.text(newLabel);
      if (readyText.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          readyText,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(readyText, findsOneWidget);
      expect(find.text('School timezone: Asia/Kolkata'), findsOneWidget);
      expect(reads(), hasLength(1));
      expect(reads().single.queryParameters, {
        'targetYearId': _id(2),
        'targetClassId': _id(12),
      });
      expect(find.text(fingerprint), findsNothing);
      expect(find.text(student['id']!), findsNothing);

      mode = 1;
      await tap(tester, refresh);
      final existing = find.text(existingLabel);
      if (existing.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          existing,
          100,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(existing, findsOneWidget);
      for (final fault in [2, 3, 4, 5, 6, 8, 7]) {
        mode = fault;
        await tap(tester, refresh);
        expect(find.text(unavailable), findsOneWidget);
        expect(find.text(newLabel), findsNothing);
        expect(find.text(existingLabel), findsNothing);
        expect(find.text('School timezone: Asia/Kolkata'), findsNothing);
        expect(find.text('must-not-render'), findsNothing);
      }
      expect(adapter.requests.where((r) => r.path == _preview), isEmpty);
      expect(adapter.requests.where((r) => r.path == students), hasLength(1));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(reads(), hasLength(9));
      expect(find.text('Promote learner'), findsNothing);
    },
  );

  testWidgets('oversized cohort gives a safe explicit no-results receipt', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == _preview
          ? (422, {'message': 'Private internal diagnostic must not appear.'})
          : _standard(r),
    );
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Run cohort preview');
    expect(find.text('Source cohort is too large'), findsOneWidget);
    expect(
      find.textContaining('No partial result was returned'),
      findsOneWidget,
    );
    expect(find.textContaining('Private internal diagnostic'), findsNothing);
    expect(find.text('Total in source class'), findsNothing);
    await tap(tester, 'Start a new preview');
    expect(find.text('Choose source academic year'), findsOneWidget);
  });

  testWidgets('lock cancels in-flight counts and cannot attach late result', (
    tester,
  ) async {
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter(
      (r) => r.path == _preview ? pending.future : _standard(r),
    );
    await open(tester, adapter);
    await choose(tester);
    await tap(tester, 'Run cohort preview', settle: false);
    for (var i = 0; i < 25 && adapter.requests.last.path != _preview; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final old = adapter.requests.last;
    expect(old.path, _preview);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(old.cancelToken?.isCancelled, isTrue);
    pending.complete((200, _summary()));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Total in source class'), findsNothing);
    expect(find.text('Choose target class'), findsNothing);
    expect(adapter.requests.where((r) => r.path == _preview), hasLength(1));
  });
}
