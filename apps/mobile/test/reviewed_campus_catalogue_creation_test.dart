import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable, TextField, CheckboxListTile, FilledButton;
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _path = '/api/v1/schools/$schoolId/campuses';
const _cap = '$_path/capabilities';
const _manage = 'campuses.directory.manage';
const _read = 'campuses.directory.read';
const _id = 'ad510321-0000-4000-8000-000000000001';
const _code = 'NORTH_1', _label = 'Synthetic North Campus';
final _member = {...activeMember, 'permissions': [_manage]};
final _school = SchoolMembership.fromJson(_member);

void main() {
  late WorkspaceSession session;
  late DateTime clock;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late bool granted, enabled, duplicate, renamed, read, lateLoss, lost;
  late String bearer, expectedCode;
  late Object? receipt, observationReceipt, observationPoint;
  String? fault;
  Future<void> Function()? afterPost;

  setUp(() async {
    granted = enabled = true;
    duplicate = renamed = read = lateLoss = lost = false;
    bearer = 'Bearer access-initial';
    expectedCode = _code;
    receipt = {'id': _id, 'revision': 0};
    observationReceipt = {'id': _id, 'revision': 0};
    observationPoint = {'id': _id, 'code': _code, 'label': _label, 'state': 'ACTIVE', 'revision': 0};
    fault = null;
    afterPost = null;
    clock = now;
    session = WorkspaceSession(
      FakeAuth()..onRefresh = (_) => issued('campus-rotated', expires: 600),
      MemoryVault(), now: () => clock,
    );
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (r, h) {
      r.headers.set('Cache-Control', 'no-store');
      if (r.requestOptions.method == 'POST') {
        if (fault == 'age') r.headers.set('Age', '2');
        if (fault == 'cache') r.headers.set('Cache-Control', ['no-store', 'no-store']);
        if (fault == 'length') r.headers.set('Content-Length', '1');
        if (fault == 'encoding') r.headers.set('Content-Encoding', 'br');
        if (fault == 'public') r.headers.set('Cache-Control', 'public');
        final raw = switch (fault) {
          'duplicate-field' => '{"id":"$_id","id":"$_id","revision":0}',
          'trailing' => '{"id":"$_id","revision":0} {}',
          'exponent' => '{"id":"$_id","revision":0e0}',
          _ => null,
        };
        if (raw != null) r.data = ResponseBody.fromString(raw, 201);
      }
      if (r.requestOptions.path == _cap && fault == 'cap') {
        r.headers.set('Cache-Control', 'public');
      }
      h.next(r);
    }));
    api = DirectoryAdapter((r) async {
      expect(r.headers['Authorization'], bearer);
      expect(r.headers['Cache-Control'], 'no-store');
      expect(r.followRedirects, isFalse);
      expect(r.queryParameters, isEmpty);
      if (r.method == 'POST') {
        if (r.path == '$_path/creation/observation') {
          expect(r.data, {'code': expectedCode, 'label': _label});
          expect(granted && read && enabled, isTrue);
          return (200, observationReceipt);
        }
        expect(r.path, _path);
        expect(r.data, {'code': expectedCode, 'label': _label});
        if (lateLoss) granted = false;
        await afterPost?.call();
        return lost ? (503, null) : (201, receipt);
      }
      expect(r.method, 'GET');
      expect(r.data, isNull);
      if (r.path == membershipPath) {
        final row = {
          ..._member,
          if (renamed) 'displayName': 'Changed School',
          'permissions': [if (granted) _manage, if (read) _read],
        };
        return (200, [row, if (duplicate) row]);
      }
      if (r.path == _cap) {
        return (200, {'canRead': read, 'canManage': enabled});
      }
      if (r.path == '$_path/$_id') {
        expect(granted && read && enabled, isTrue);
        return (200, observationPoint);
      }
      throw StateError('Unexpected campus catalogue scan or private point read');
    });
    dio.httpClientAdapter = api;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });
  tearDown(() { session.dispose(); dio.close(force: true); });

  Future<ReviewedCampusCatalogueCreation> review({
    String code = ' north_1 ', String label = ' $_label ',
  }) => directory.reviewCampusCatalogueCreation(
    _school, code, label, cancel: CancelToken(),
  );
  Future<CampusCatalogueCreationOutcome> confirm(
    ReviewedCampusCatalogueCreation r, {bool checked = true}
  ) => directory.confirmCampusCatalogueCreation(
    _school, r, confirmed: checked, cancel: CancelToken(),
  );
  int posts() => api.requests.where((r) => r.method == 'POST').length;

  test('exact native raw bounds and Java strip; explicit NFC-invariant ASCII subset', () {
    expect(reviewCampusCatalogueCreationText('\u3000north_1\t', ' $_label '),
      (code: _code, label: _label));
    expect(reviewCampusCatalogueCreationText('a-9', "Site's (North) & Annex"),
      (code: 'A-9', label: "Site's (North) & Annex"));
    for (final code in ['', '-A', 'A/B', 'A\u00a0', 'ß', 'A\nB',
      List.filled(33, 'a').join(), '${List.filled(128, ' ').join()}A']) {
      expect(reviewCampusCatalogueCreationText(code, _label), isNull);
    }
    for (final label in ['', '...', 'Cafe\u0301', 'Café', 'A\u00a0B',
      'A\nB', 'A/B', String.fromCharCode(0xd800),
      List.filled(101, 'a').join(), '${List.filled(256, ' ').join()}A']) {
      expect(reviewCampusCatalogueCreationText(_code, label), isNull);
    }
  });

  test('manage-only exact private receipt, explicit confirmation and no read-grant escalation', () async {
    expect(_school.canCreateCampusCatalogue, isTrue);
    expect(_school.canReadCampusCatalogue, isFalse);
    final r = await review(), competitor = await review(code: 'NORTH_1');
    expect(r.text, (code: _code, label: _label));
    expect(posts(), 0);
    final before = api.requests.length;
    expect(await confirm(r, checked: false), CampusCatalogueCreationOutcome.notSent);
    expect(api.requests.length, before);
    expect(await confirm(r), CampusCatalogueCreationOutcome.recorded);
    expect(posts(), 1);
    expect(r.text, isNull);
    expect(api.requests.skip(before).map((r) => r.path),
      [membershipPath, _cap, membershipPath, _path, membershipPath, _cap, membershipPath]);
    final after = api.requests.length;
    expect(await confirm(r), CampusCatalogueCreationOutcome.notSent);
    expect(await confirm(competitor), CampusCatalogueCreationOutcome.notSent);
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length, after);
    expectedCode = 'SOUTH_2';
    final next = await review(code: 'south_2');
    expect(await confirm(next), CampusCatalogueCreationOutcome.recorded);
    expect(posts(), 2);
  });

  test('read-only or broad grant, disabled capability, duplicate and changed membership fail closed', () async {
    final school = SchoolMembership.fromJson({
      ..._member, 'permissions': [_read, 'academics.manage'],
    });
    final before = api.requests.length;
    await expectLater(directory.reviewCampusCatalogueCreation(
      school, _code, _label, cancel: CancelToken(),
    ), failure(DirectoryFailureKind.forbidden));
    expect(api.requests.length, before);
    final r = await review();
    duplicate = true;
    expect(await confirm(r), CampusCatalogueCreationOutcome.notSent);
    expect(posts(), 0);
    duplicate = false; granted = false;
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
    granted = true; enabled = false;
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
    enabled = true; renamed = true;
    await expectLater(review(), failure(DirectoryFailureKind.forbidden));
    renamed = false; fault = 'cap';
    await expectLater(review(), failure(DirectoryFailureKind.invalidResponse));
    expect(posts(), 0);
  });

  for (final kind in ['lost', 'age', 'cache', 'length', 'encoding', 'public',
    'wrong-id', 'wrong-revision', 'extra-key', 'duplicate-field', 'trailing', 'exponent']) {
    test('uncertain $kind receipt fences the code without any recovery scan or retry', () async {
      final r = await review();
      if (kind == 'lost') {
        lost = true;
      } else if (kind == 'wrong-id') {
        receipt = {'id': 'ad510321-0000-1000-8000-000000000001', 'revision': 0};
      } else if (kind == 'wrong-revision') {
        receipt = {'id': _id, 'revision': 1};
      } else if (kind == 'extra-key') {
        receipt = {'id': _id, 'revision': 0, 'code': _code};
      } else {
        fault = kind;
      }
      expect(await confirm(r), CampusCatalogueCreationOutcome.uncertain);
      expect(r.text, isNull);
      final before = api.requests.length;
      expect(await confirm(r), CampusCatalogueCreationOutcome.notSent);
      await expectLater(review(code: 'north_1', label: 'Different label'),
        failure(DirectoryFailureKind.forbidden));
      expect(api.requests.length, before);
      expect(posts(), 1);
    });
  }

  test('late manager loss suppresses acknowledgement even with directory.read', () async {
    read = true;
    final r = await review();
    lateLoss = true;
    expect(await confirm(r), CampusCatalogueCreationOutcome.uncertain);
    expect(r.text, isNull);
    expect(posts(), 1);
    expect(api.requests.last.path, membershipPath);
  });

  test('held dispatch blocks competing confirmation and bearer rotation erases review', () async {
    final r = await review(), competing = await review(), lease = await session.access();
    final start = Completer<void>(), release = Completer<void>();
    afterPost = () async { start.complete(); await release.future; };
    final pending = confirm(r);
    await start.future;
    try {
      final before = api.requests.length;
      expect(await confirm(r), CampusCatalogueCreationOutcome.notSent);
      expect(await confirm(competing), CampusCatalogueCreationOutcome.notSent);
      expect(api.requests.length, before);
      final generation = session.generation;
      await session.access(rejected: lease);
      bearer = 'Bearer campus-rotated';
      expect(session.generation, generation);
      expect(r.text, isNull);
      expect(competing.text, isNull);
    } finally {
      release.complete();
    }
    expect(await pending, CampusCatalogueCreationOutcome.uncertain);
    expect(posts(), 1);
  });

  final bothSchool = SchoolMembership.fromJson({..._member, 'permissions': [_manage, _read]});
  Future<ReviewedCampusCatalogueCreation> uncertainBoth() async {
    read = true;
    final r = await directory.reviewCampusCatalogueCreation(bothSchool, _code, _label, cancel: CancelToken());
    lost = true;
    expect(await directory.confirmCampusCatalogueCreation(bothSchool, r, confirmed: true, cancel: CancelToken()),
      CampusCatalogueCreationOutcome.uncertain);
    expect(directory.canObserveCampusCatalogueCreation(bothSchool,r),isTrue);
    return r;
  }

  test('exact both-grant observation is private and never resends creation', () async {
    final r = await uncertainBoth();
    expect(posts(),1);
    expect(await directory.observeCampusCatalogueCreation(bothSchool,r,cancel:CancelToken()),CampusCatalogueCreationOutcome.observed);
    expect(r.text,isNull);
    expect(api.requests.where((x)=>x.method=='POST').map((x)=>x.path),[_path,'$_path/creation/observation']);
    expect(api.requests.where((x)=>x.path=='$_path/$_id').length,1);
    expect(await directory.confirmCampusCatalogueCreation(bothSchool,r,confirmed:true,cancel:CancelToken()),CampusCatalogueCreationOutcome.notSent);
    expect(posts(),2);
  });
  for (final variant in ['grant','module','receipt','point','rotation']) {
    test('creation observation $variant cannot disclose evidence or resend', () async {
      final r = await uncertainBoth();
      switch (variant) {
        case 'grant': read=false;break;
        case 'module': enabled=false;break;
        case 'receipt': observationReceipt={'id':_id,'revision':1};break;
        case 'point': observationPoint={'id':_id,'code':_code,'label':'Different','state':'ACTIVE','revision':0};break;
        default:
          await session.access(rejected:await session.access());
          bearer='Bearer campus-rotated';
      }
      expect(await directory.observeCampusCatalogueCreation(bothSchool,r,cancel:CancelToken()),CampusCatalogueCreationOutcome.uncertain);
      expect(r.text,isNull);
      expect(api.requests.where((x)=>x.path==_path&&x.method=='POST').length,1);
      expect(api.requests.where((x)=>x.path=='$_path/creation/observation').length,
        ['receipt','point'].contains(variant)?1:0);
      expect(await directory.confirmCampusCatalogueCreation(bothSchool,r,confirmed:true,cancel:CancelToken()),CampusCatalogueCreationOutcome.notSent);
    });
  }

  test('idle observed expiry scrubs retained exact campus observation without new requests', () async {
    final r = await uncertainBoth();
    final before = api.requests.length;
    clock = clock.add(const Duration(minutes: 10));
    expect(r.text, isNull);
    clock = now;
    expect(r.text, isNull);
    expect(await directory.observeCampusCatalogueCreation(bothSchool,r,cancel:CancelToken()),CampusCatalogueCreationOutcome.uncertain);
    expect(await directory.confirmCampusCatalogueCreation(bothSchool,r,confirmed:true,cancel:CancelToken()),CampusCatalogueCreationOutcome.notSent);
    expect(api.requests.length,before);
    expect(posts(),1);
  });

  for (final loss in ['observed expiry', 'bearer rotation']) {
    test('held campus observation detaches on $loss without late revival or resend', () async {
      final r = await uncertainBoth();
      final oldLease = await session.access();
      final caller = CancelToken();
      final listening = Completer<void>(), detached = Completer<void>(), prefix = Completer<void>();
      var delivered = 0;
      final body = StreamController<Uint8List>.broadcast(
        onListen: () { if (!listening.isCompleted) listening.complete(); },
        onCancel: () { if (!detached.isCompleted) detached.complete(); },
      );
      dio.interceptors.add(InterceptorsWrapper(onResponse: (reply, handler) {
        if (reply.requestOptions.path == '$_path/creation/observation') {
          reply.data = ResponseBody(body.stream.map((chunk) {
            delivered++;
            if (!prefix.isCompleted) prefix.complete();
            return chunk;
          }), 200, headers: {'content-type': ['application/json'], 'cache-control': ['no-store']});
        }
        handler.next(reply);
      }));
      final pending = directory.observeCampusCatalogueCreation(bothSchool,r,cancel:caller);
      try {
        await listening.future.timeout(const Duration(seconds: 2));
        expect(body.hasListener,isTrue);
        body.add(Uint8List.fromList('{"id":"$_id",'.codeUnits));
        await prefix.future.timeout(const Duration(seconds: 2));
        expect(delivered,1);
        if (loss == 'observed expiry') {
          clock = clock.add(const Duration(minutes: 10));
          expect(r.text,isNull);
        } else {
          await session.access(rejected:oldLease);
          bearer='Bearer campus-rotated';
        }
        expect(await pending.timeout(const Duration(seconds: 2)),CampusCatalogueCreationOutcome.uncertain);
        await detached.future.timeout(const Duration(seconds: 2));
        expect(body.hasListener,isFalse);
        expect(caller.isCancelled,isFalse);
        expect(r.text,isNull);
        clock=now;
        body.add(Uint8List.fromList('"revision":0}'.codeUnits));
        await Future<void>.delayed(Duration.zero);
        expect(delivered,1);
        expect(r.text,isNull);
        final requests=api.requests.length;
        expect(await directory.observeCampusCatalogueCreation(bothSchool,r,cancel:CancelToken()),CampusCatalogueCreationOutcome.uncertain);
        expect(await directory.confirmCampusCatalogueCreation(bothSchool,r,confirmed:true,cancel:CancelToken()),CampusCatalogueCreationOutcome.notSent);
        expect(api.requests.length,requests);
        expect(api.requests.where((x)=>x.path==_path&&x.method=='POST').length,1);
        expect(api.requests.where((x)=>x.path=='$_path/$_id'),isEmpty);
      } finally {
        await body.close().timeout(const Duration(seconds: 2));
        expect(body.isClosed,isTrue);
      }
    });
  }

  test('protected read relock clears review before any dispatch', () async {
    final r = await review(), before = api.requests.length;
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    expect(r.text, isNull);
    expect(await confirm(r), CampusCatalogueCreationOutcome.notSent);
    expect(api.requests.length, before);
    expect(posts(), 0);
  });

  Future<Finder> visible(WidgetTester tester, Finder target) async {
    if (target.hitTestable().evaluate().isEmpty) {
      if (target.evaluate().length == 1) {
        await tester.ensureVisible(target);
        await tester.pump();
      } else {
        await tester.scrollUntilVisible(target, 180,
          scrollable: find.byType(Scrollable).first, maxScrolls: 120);
        await tester.pump();
      }
    }
    expect(target.hitTestable(), findsOneWidget);
    return target.hitTestable();
  }

  Future<void> waitShown(WidgetTester tester, String text) async {
    for (var i = 0; i < 120; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pump(const Duration(milliseconds: 20));
      if (find.text(text).evaluate().isNotEmpty) break;
    }
    expect(find.text(text), findsOneWidget);
  }

  Future<void> tap(WidgetTester tester, String label, String shown) async {
    final target = await visible(tester, find.text(label));
    await tester.runAsync(() async { await tester.tap(target); });
    await waitShown(tester, shown);
  }

  Future<void> openTools(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
    ], child: const EduverseApp(initialLocation: '/workspace')));
    await tester.pumpAndSettle();
    await tap(tester, 'Oak Grove', 'School tools · Read only');
  }

  Future<void> openCreation(WidgetTester tester) async {
    await openTools(tester);
    await tap(tester, 'Review campus catalogue creation', 'Create one campus catalogue entry');
    expect(posts(), 0);
    expect(api.requests.where((r) => r.path == _cap), isNotEmpty);
    expect(api.requests.where((r) => r.path == _path), isEmpty);
  }

  Future<void> prepareCreation(WidgetTester tester) async {
    final code = find.byWidgetPredicate((w) => w is TextField &&
      w.decoration?.labelText == 'Campus catalogue code');
    final label = find.byWidgetPredicate((w) => w is TextField &&
      w.decoration?.labelText == 'Campus catalogue label');
    await visible(tester, code);
    await tester.enterText(code, 'north_1');
    await visible(tester, label);
    await tester.enterText(label, _label);
    await tap(tester, 'Review exact campus catalogue entry', 'Exact reviewed campus catalogue entry');
    expect(posts(), 0);
    expect(find.text('Catalogue code: $_code'), findsOneWidget);
    expect(find.text('Catalogue label: $_label'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'Create reviewed campus catalogue entry');
    await visible(tester, button);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    final control = find.byType(CheckboxListTile);
    await visible(tester, control);
    await tester.tap(control);
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  }

  testWidgets('manage-only tile proves current capability before inputs, requires checkbox, records one receipt', (tester) async {
    await openCreation(tester);
    await prepareCreation(tester);
    await tap(tester, 'Create reviewed campus catalogue entry',
      'Campus catalogue creation recorded by the exact private native receipt. No assignment or physical location change was requested.');
    expect(posts(), 1);
    expect(find.text('Catalogue code: $_code'), findsNothing);
    expect(find.text('Catalogue label: $_label'), findsNothing);
    expect(find.text('Create reviewed campus catalogue entry'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(api.requests.where((r) => r.path == _path && r.method == 'GET'), isEmpty);
    await tap(tester, 'Return to school tools', 'School tools · Read only');
  });

  testWidgets('both-grant uncertain creation offers exact read-only observation and hides reviewed text', (tester) async {
    read=true;
    await openCreation(tester);
    await prepareCreation(tester);
    lost=true;
    await tap(tester,'Create reviewed campus catalogue entry',
      'The campus catalogue creation outcome could not be verified. Do not resend. Check only the exact reviewed entry.');
    expect(find.text('Catalogue code: $_code'),findsNothing);
    expect(find.text('Catalogue label: $_label'),findsNothing);
    await tap(tester,'Check exact campus catalogue entry without creating',
      'The exact initial campus catalogue entry is currently observed. This does not establish which request created it.');
    expect(posts(),2);
    expect(find.text('Create reviewed campus catalogue entry'),findsNothing);
  });

  testWidgets('cached manager with disabled current capability never mounts creation inputs', (tester) async {
    enabled = false;
    await openTools(tester);
    await tap(tester, 'Review campus catalogue creation', 'Campus catalogue creation unavailable');
    expect(find.byType(TextField), findsNothing);
    expect(posts(), 0);
    expect(api.requests.where((r) => r.path == _path), isEmpty);
  });

  testWidgets('late management loss hides reviewed metadata and no resend exists', (tester) async {
    await openCreation(tester);
    await prepareCreation(tester);
    lateLoss = true;
    await tap(tester, 'Create reviewed campus catalogue entry',
      'The campus catalogue creation outcome could not be verified. Do not resend or search by code. Ask an authorized directory reader if needed.');
    expect(posts(), 1);
    expect(find.text('Catalogue code: $_code'), findsNothing);
    expect(find.text('Catalogue label: $_label'), findsNothing);
    expect(find.text('Create reviewed campus catalogue entry'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(api.requests.where((r) => r.path == _path && r.method == 'GET'), isEmpty);
  });

  testWidgets('same-generation bearer loss clears review and requires fresh entry', (tester) async {
    await openCreation(tester);
    await prepareCreation(tester);
    final lease = await session.access();
    await tester.runAsync(() async { await session.access(rejected: lease); });
    bearer = 'Bearer campus-rotated';
    await tester.pumpAndSettle();
    expect(find.text('Catalogue code: $_code'), findsNothing);
    expect(find.text('Catalogue label: $_label'), findsNothing);
    expect(find.text('Create reviewed campus catalogue entry'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(posts(), 0);
  });

  testWidgets('raw protected relock clears unsubmitted input and does not auto-open after resume', (tester) async {
    await openCreation(tester);
    final code = find.byWidgetPredicate((w) => w is TextField &&
      w.decoration?.labelText == 'Campus catalogue code');
    await visible(tester, code);
    await tester.enterText(code, 'secret-code');
    final epoch = session.suspendProtectedReads();
    await session.resumeProtectedReads(epoch, revalidate: false);
    await tester.pumpAndSettle();
    expect(find.text('secret-code'), findsNothing);
    expect(find.text('Review exact campus catalogue entry'), findsNothing);
    expect(posts(), 0);
  });
}
