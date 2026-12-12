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
    show AppLifecycleState, Scrollable, Size;

import 'academic_browse_test.dart'
    show firstClass, firstClassesPath, firstYear, secondYear, yearsPath;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _read = 'staff_terminology.read';
const _configure = 'staff_terminology.configure';
const _academics = 'academics.read';
const _roster = 'students.read';
const _path = '/api/v1/schools/$schoolId/staff-terminology';
const _grants = [_academics, _roster, _read];
final _exactRoster = '$firstClassesPath/${firstClass['id']}/students';
const _builtIn = {
  'classSingular': 'Class',
  'classPlural': 'Classes',
  'sectionSingular': 'Section',
  'sectionPlural': 'Sections',
};
const _custom = {
  'classSingular': 'Cohort',
  'classPlural': 'Cohorts',
  'sectionSingular': 'Division',
  'sectionPlural': 'Divisions',
};
const _profile = {'classTerm': 'COHORT', 'sectionTerm': 'DIVISION'};

Map<String, Object?> _member([List<String> grants = _grants]) => {
  ...allowedSchool,
  'permissions': grants,
};

Map<String, Object?> _record({
  String locale = 'en-IN',
  bool applies = true,
  int revision = 4,
  Map<String, Object?> labels = _custom,
  Map<String, Object?> profile = _profile,
}) => {
  'revision': revision,
  'schoolLocale': locale,
  'appliesToLocale': applies,
  'profile': profile,
  'labels': labels,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [_member()]),
  yearsPath => (200, [firstYear, secondYear]),
  firstClassesPath => (200, [firstClass]),
  _path => (200, _record()),
  _ when r.path == _exactRoster => (200, []),
  _ => (404, null),
};

const _configEntry = 'Configure staff academic labels';
const _confirmLabels = 'Confirm staff labels';
const _newProfile = {'classTerm': 'GRADE', 'sectionTerm': 'GROUP'};
const _newLabels = {
  'classSingular': 'Grade',
  'classPlural': 'Grades',
  'sectionSingular': 'Group',
  'sectionPlural': 'Groups',
};
final _editorMember = _member([_academics, _roster, _configure]);

class _TermConfigWire extends DirectoryAdapter {
  _TermConfigWire() : super(_standard);
  bool grant = true, moduleOn = true, updated = false;
  bool lost = false, dropWithoutCommit = false, wrongReceipt = false;
  bool lateDenied = false, range = false;
  String locale = 'en-IN';
  int revision = 4;
  Completer<void>? pending;
  List<RequestOptions> get writes =>
      requests.where((r) => r.method != 'GET').toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    final canSave = request.path == _path && request.method == 'PUT';
    var status = 200;
    Object? body;
    final english = locale.startsWith('en');
    if (request.path == membershipPath) {
      body = [grant && !(updated && lateDenied) ? _editorMember : _member()];
    } else if (request.path == _path) {
      if (!moduleOn) {
        status = 403;
      } else {
        if (canSave) {
          await pending?.future;
          if (!dropWithoutCommit) {
            updated = true;
            revision++;
          }
          status = lost || dropWithoutCommit ? 503 : 200;
        }
        if (status == 200) {
          final useNew = updated && !(canSave && wrongReceipt);
          body = _record(
            locale: locale,
            applies: english,
            revision: revision,
            labels: !english
                ? _builtIn
                : useNew
                ? _newLabels
                : _custom,
            profile: useNew ? _newProfile : _profile,
          );
        }
      }
    } else {
      final fallback = _standard(request);
      status = fallback.$1;
      body = fallback.$2;
    }
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        'content-type': ['application/json'],
        'cache-control': ['no-store'],
        if (canSave && range) 'content-range': ['bytes 0-10/100'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(_member());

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

  Future<void> tap(WidgetTester tester, String label, {bool settle = true}) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      120,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> classes(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool selectYear = true,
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
    for (final name in [
      'Oak Grove',
      'Academic years and classes',
      if (selectYear) 'Year One',
    ]) {
      await tap(tester, name);
    }
  }

  Future<void> reviewTerms(WidgetTester tester, _TermConfigWire fixture) async {
    await classes(tester, fixture, selectYear: false);
    expect(find.text('Academic years'), findsOneWidget);
    expect(find.text(_configEntry), findsOneWidget);
    await tap(tester, _configEntry);
    await tap(tester, 'Grade');
    await tap(tester, 'Group');
    await tap(tester, 'Review staff labels');
    expect(find.text('Review staff display labels'), findsOneWidget);
    expect(fixture.writes, isEmpty);
  }

  for (final locale in ['en-IN', 'hi-IN']) {
    testWidgets(
      'authorized exact settings can save both approved terms in $locale',
      (tester) async {
        final fixture = _TermConfigWire()..locale = locale;
        await reviewTerms(tester, fixture);
        await tap(tester, _confirmLabels);
        expect(find.text('Staff academic labels saved'), findsOneWidget);
        if (locale == 'hi-IN') {
          expect(find.textContaining('will not be applied'), findsOneWidget);
        }
        expect(fixture.writes.single.path, _path);
        expect(fixture.writes.single.method, 'PUT');
        expect(fixture.writes.single.data, {
          'expectedRevision': 4,
          'expectedSchoolLocale': locale,
          'classTerm': 'GRADE',
          'sectionTerm': 'GROUP',
        });
      },
    );
  }

  for (final drift in ['revision', 'locale', 'module unavailable', 'revoked']) {
    testWidgets('changed $drift never sends the reviewed configuration', (
      tester,
    ) async {
      final fixture = _TermConfigWire();
      await reviewTerms(tester, fixture);
      if (drift == 'revision') fixture.revision++;
      if (drift == 'locale') fixture.locale = 'en-GB';
      if (drift == 'module unavailable') fixture.moduleOn = false;
      if (drift == 'revoked') fixture.grant = false;
      await tap(tester, _confirmLabels);
      expect(find.text('Staff academic labels saved'), findsNothing);
      expect(fixture.writes, isEmpty);
    });
  }

  for (final issue in ['lost', 'wrong receipt', 'ranged receipt']) {
    testWidgets(
      '$issue can only check earlier reviewed choices without another write',
      (tester) async {
        final fixture = _TermConfigWire()
          ..lost = issue == 'lost'
          ..wrongReceipt = issue == 'wrong receipt'
          ..range = issue == 'ranged receipt';
        await reviewTerms(tester, fixture);
        await tap(tester, _confirmLabels);
        expect(find.text('The label update is unconfirmed'), findsOneWidget);
        if (issue == 'ranged receipt') {
          expect(fixture.writes.single.cancelToken?.isCancelled, isTrue);
        }
        expect(find.text(_confirmLabels), findsNothing);
        fixture.locale = 'en-GB';
        await tap(tester, 'Check recorded labels');
        expect(find.text('The label update is unconfirmed'), findsOneWidget);
        fixture.locale = 'en-IN';
        await tap(tester, 'Check recorded labels');
        expect(find.text('The reviewed labels are recorded'), findsOneWidget);
        expect(fixture.writes, hasLength(1));
      },
    );
  }

  testWidgets('late access loss hides written acknowledgment', (tester) async {
    final fixture = _TermConfigWire()..lateDenied = true;
    await reviewTerms(tester, fixture);
    await tap(tester, _confirmLabels);
    expect(find.text('Staff label settings are unavailable'), findsOneWidget);
    expect(find.text('Staff academic labels saved'), findsNothing);
    expect(fixture.writes, hasLength(1));
  });

  test('same school locale and revision cannot send twice from independently reviewed handles', () async {
    final fixture = _TermConfigWire()..dropWithoutCommit = true;
    await signIn(fixture);
    final editor = SchoolMembership.fromJson(_editorMember);
    final cancel = CancelToken();
    final row = await directory.staffTerminologySettings(
      editor,
      cancel: cancel,
    );
    Future<ReviewedStaffTerminology> preview() =>
        directory.reviewStaffTerminologySettings(
          editor,
          row,
          StaffClassLabelChoice.grade,
          StaffSectionLabelChoice.group,
          cancel: cancel,
        );
    final a = await preview(), b = await preview();
    final result = await Future.wait([
      directory.saveReviewedStaffTerminology(editor, a, cancel: cancel),
      directory.saveReviewedStaffTerminology(editor, b, cancel: cancel),
    ]);
    expect(
      result,
      unorderedEquals([
        TerminologyWriteOutcome.uncertain,
        TerminologyWriteOutcome.notSent,
      ]),
    );
    expect(fixture.writes, hasLength(1));
  });

  testWidgets('relock hides late exact terminology save', (tester) async {
    final pending = Completer<void>();
    final fixture = _TermConfigWire()..pending = pending;
    await reviewTerms(tester, fixture);
    await tap(tester, _confirmLabels, settle: false);
    for (var i = 0; i < 45 && fixture.writes.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final request = fixture.writes.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Staff academic labels saved'), findsNothing);
    expect(find.text(_confirmLabels), findsNothing);
    expect(fixture.writes, hasLength(1));
  });

  testWidgets('read-only staff do not get the terminology editor', (
    tester,
  ) async {
    final fixture = _TermConfigWire()..grant = false;
    await classes(tester, fixture, selectYear: false);
    expect(find.text(_configEntry), findsNothing);
    expect(fixture.writes, isEmpty);
  });

  test(
    'read or configure plus academics grant; exact optional nonmutating protected GET',
    () async {
      var grants = _grants;
      final adapter = DirectoryAdapter(
        (r) =>
            r.path == membershipPath ? (200, [_member(grants)]) : _standard(r),
      );
      await signIn(adapter);
      for (final grant in [_read, _configure]) {
        grants = [_academics, grant];
        final start = adapter.requests.length;
        final labels = await directory.staffAcademicLabels(
          SchoolMembership.fromJson(_member(grants)),
        );
        expect(labels.classSingular, 'Cohort');
        expect(labels.classPlural, 'Cohorts');
        expect(labels.sectionSingular, 'Division');
        expect(labels.sectionPlural, 'Divisions');
        expect(adapter.requests.skip(start).map((r) => r.path), [
          membershipPath,
          _path,
          membershipPath,
        ]);
        final req = adapter.requests[start + 1];
        expect(req.method, 'GET');
        expect(req.queryParameters, isEmpty);
        expect(req.data, isNull);
        expect(req.followRedirects, isFalse);
        expect(req.headers['Cache-Control'], 'no-store');
      }
    },
  );

  test(
    'no initial gate or invalid epoch does not request profile; fresh revocation masks it',
    () async {
      var current = [_academics];
      var lookedUp = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == membershipPath) {
          return (
            200,
            [
              _member(lookedUp ? [_academics] : current),
            ],
          );
        }
        if (r.path == _path) lookedUp = true;
        return _standard(r);
      });
      await signIn(adapter);
      for (final grants in [
        [_academics],
        [_read],
        [_configure, 'lesson_plans.assigned'],
      ]) {
        expect(
          await directory.staffAcademicLabels(
            SchoolMembership.fromJson(_member(grants)),
          ),
          same(StaffAcademicLabels.builtIn),
        );
      }
      expect(adapter.requests, isEmpty);
      expect(
        await directory.staffAcademicLabels(school),
        same(StaffAcademicLabels.builtIn),
      );
      expect(adapter.requests.map((r) => r.path), [membershipPath]);
      current = _grants;
      expect(
        await directory.staffAcademicLabels(school),
        same(StaffAcademicLabels.builtIn),
      );
      expect(adapter.requests.where((r) => r.path == _path), hasLength(1));
      session.suspendProtectedReads();
      expect(
        await directory.staffAcademicLabels(school),
        same(StaffAcademicLabels.builtIn),
      );
      expect(adapter.requests.where((r) => r.path == _path), hasLength(1));
    },
  );

  test(
    'unsupported locale, absent/off, unauthenticated and malformed profile never supply custom text',
    () async {
      Object response = _record();
      var status = 200;
      final adapter = DirectoryAdapter(
        (r) => r.path == _path ? (status, response) : _standard(r),
      );
      await signIn(adapter);
      for (final data in [
        _record(locale: 'hi-IN', applies: false, labels: _builtIn),
        _record(locale: 'hi-IN'),
        _record(locale: 'en-US', applies: false, labels: _builtIn),
        _record(locale: 'en_XX'),
        _record(locale: 'en\nUS'),
        _record(revision: -1),
        _record(revision: 0),
        _record(revision: 9007199254740992),
        _record(profile: {..._profile, 'classTerm': 'COURSE'}),
        _record(labels: {..._custom, 'classPlural': 'Classes'}),
        _record(labels: {..._custom, 'classSingular': 'Click a URL'}),
        _record(labels: {..._custom, 'unknown': 'Extra'}),
        {..._record(), 'extra': 'Unrequested'},
        {..._record()}..remove('profile'),
        _record(
          revision: 0,
          labels: _builtIn,
          profile: {'classTerm': 'CLASS', 'sectionTerm': 'SECTION'},
        ),
      ]) {
        response = data;
        expect(
          await directory.staffAcademicLabels(school),
          same(StaffAcademicLabels.builtIn),
        );
      }
      response = _record();
      for (final code in [401, 403, 404, 503]) {
        status = code;
        final start = adapter.requests.length;
        expect(
          await directory.staffAcademicLabels(school),
          same(StaffAcademicLabels.builtIn),
        );
        expect(adapter.requests.skip(start).map((r) => r.path), [
          membershipPath,
          _path,
        ]);
      }
    },
  );

  testWidgets(
    'narrow staff class list and tools update generic headers only; roster stays unchanged',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await classes(tester, adapter, selectYear: false);
      expect(adapter.requests.where((r) => r.path == _path), isEmpty);
      await tap(tester, 'Year One');
      expect(find.text('Year One'), findsOneWidget);
      expect(find.text('Cohorts and divisions'), findsOneWidget);
      expect(find.text('Grade One'), findsOneWidget);
      expect(find.text('Division: A'), findsOneWidget);
      await tap(tester, 'Grade One');
      expect(find.text('Grade One'), findsOneWidget);
      expect(find.text('Division: A'), findsOneWidget);
      await tap(tester, 'Class roster');
      expect(
        find.textContaining('Section: A · Year One · Class roster'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _path), hasLength(2));
      expect(
        adapter.requests.where((r) => r.path == _exactRoster),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'optional unsupported or disabled feature keeps class data and built-in labels',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _path
            ? (200, _record(locale: 'kn-IN', applies: false, labels: _builtIn))
            : _standard(r),
      );
      await classes(tester, adapter);
      expect(find.text('Classes and sections'), findsOneWidget);
      expect(find.text('Grade One'), findsOneWidget);
      expect(find.text('Section: A'), findsOneWidget);
      expect(find.text('Cohorts and divisions'), findsNothing);
      await tap(tester, 'Grade One');
      expect(find.text('Section: A'), findsOneWidget);
    },
  );

  testWidgets(
    'pending optional request leaves built-ins usable; app lock cancels and next entry reproves',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var next = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _path) return next ? (403, null) : pending.future;
        return _standard(r);
      });
      await classes(tester, adapter);
      expect(find.text('Classes and sections'), findsOneWidget);
      expect(find.text('Grade One'), findsOneWidget);
      final old = adapter.requests.singleWhere((r) => r.path == _path);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _record()));
      await tester.pumpAndSettle();
      next = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Cohorts and divisions'), findsNothing);
      for (final name in [
        'Oak Grove',
        'Academic years and classes',
        'Year One',
      ]) {
        await tap(tester, name);
      }
      expect(find.text('Classes and sections'), findsOneWidget);
      expect(find.text('Cohorts and divisions'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _path), hasLength(2));
    },
  );
}
