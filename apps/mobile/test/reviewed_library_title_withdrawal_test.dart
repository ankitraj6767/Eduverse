import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scrollable,FilledButton;

import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _base = '/api/v1/schools/$schoolId/library/books';
const _id = 'ad510321-0000-4000-8000-000000000001';
const _point = '$_base/$_id', _state = '$_point/state';
const _title = 'Synthetic title', _author = 'Synthetic author', _isbn = '9780306406157';
final _member = {...activeMember, 'permissions': ['library.manage']};
final _school = SchoolMembership.fromJson(_member);

Map<String, Object?> row({String state = 'PUBLISHED', int revision = 2,
    String? author = _author, String? isbn = _isbn}) => {
  'id': _id, 'title': _title, 'author': author, 'isbn': isbn,
  'state': state, 'revision': revision, 'activeCopies': 2, 'availableCopies': 1,
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late DateTime clock;
  late Map<String, Object?> current;
  Object? receiptOverride, pointOverride;
  bool granted = true, duplicate = false, lost = false, lateLoss = false, unauthorized = false;
  String? fault;
  int puts = 0, pointStatus = 200;
  Completer<void>? held, started;

  setUp(() async {
    clock = now; current = row(); receiptOverride = null; pointOverride = null;
    granted = true; duplicate = false; lost = false; lateLoss = false; unauthorized = false;
    fault = null; puts = 0; pointStatus = 200; held = null; started = null;
    session = WorkspaceSession(FakeAuth()..onRefresh = (_) => issued('withdraw-rotated', expires: 600),
        MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (reply, handler) {
      reply.headers.set('Cache-Control', 'no-store');
      if (reply.requestOptions.path == _point || reply.requestOptions.path == _state) {
        switch (fault) {
          case 'public': reply.headers.set('Cache-Control', 'public');
          case 'range': reply.headers.set('Content-Range', 'bytes 0-15/30');
          case 'length': reply.headers.set('Content-Length', '1');
          case 'charset': reply.headers.set('Content-Type', 'application/json; charset=iso-8859-1');
          case 'status': reply.statusCode = 201;
        }
      }
      handler.next(reply);
    }));
    api = DirectoryAdapter((r) async {
      if (r.path == membershipPath) {
        final member = granted ? _member : {..._member, 'permissions': ['library.read']};
        return (200, [member, if (duplicate) member]);
      }
      if (r.path == _base && r.method == 'GET') return (200, [current]);
      if(r.path=='/api/v1/schools/$schoolId/my-library/capability')return (200,{'enabled':true});
      expect(r.followRedirects, isFalse);
      expect(r.queryParameters, isEmpty);
      expect(r.headers['Cache-Control'], 'no-store');
      if (r.path == _point && r.method == 'GET') {
        return unauthorized ? (401, null) : (pointStatus, pointOverride ?? current);
      }
      if (r.path != _state || r.method != 'PUT') return (404, null);
      expect(r.data, {'state': 'DRAFT', 'expectedRevision': current['revision']});
      expect(current['state'], 'PUBLISHED');
      puts++;
      current = {...current, 'state': 'DRAFT', 'revision': (current['revision'] as int) + 1,
        'activeCopies': 3, 'availableCopies': 2};
      started?.complete(); await held?.future;
      if (lateLoss) granted = false;
      return lost ? (503, null) : (200, receiptOverride ?? {...current, 'availableCopies': 1});
    });
    dio.httpClientAdapter = api;
    directory = SchoolDirectory(dio, session);
    await session.restore(); await session.signIn();
  });
  tearDown(() { session.dispose(); dio.close(force: true); });

  Future<(StaffCatalogBook, AccessLease)> selection([SchoolMembership? school]) async {
    final lease = await session.access();
    final selected = (await directory.staffLibraryBooks(school ?? _school, cancel: CancelToken())).rows.single;
    return (selected, lease);
  }

  Future<ReviewedLibraryTitleWithdrawal> review({CancelToken? lifetime}) async {
    final (book, lease) = await selection();
    return directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: lifetime ?? CancelToken());
  }
  Future<LibraryTitleWithdrawalOutcome> confirm(ReviewedLibraryTitleWithdrawal review, {bool checked = true}) =>
      directory.confirmLibraryTitleWithdrawal(_school, review, confirmed: checked, cancel: CancelToken());
  Future<LibraryTitleWithdrawalOutcome> check(ReviewedLibraryTitleWithdrawal review) =>
      directory.checkLibraryTitleWithdrawal(_school, review, cancel: CancelToken());
  int lists() => api.requests.where((r) => r.path == _base).length;
  int points() => api.requests.where((r) => r.path == _point).length;

  test('exact published selection and current manager confirm one DRAFT CAS only', () async {
    final r = await review();
    final alternate = await review();
    expect(r.title, _title); expect(r.author, _author); expect(r.isbn, _isbn);
    expect(r.expectedRevision, 2);
    final before = api.requests.length;
    expect(await confirm(r, checked: false), LibraryTitleWithdrawalOutcome.notSent);
    expect(api.requests, hasLength(before));
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.recorded);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    expect(await confirm(alternate), LibraryTitleWithdrawalOutcome.notSent);
    expect(puts, 1); expect(points(), 4); expect(lists(), 2);
    expect(current['state'], 'DRAFT'); expect(current['revision'], 3);
    expect(api.requests.where((r) => r.method == 'PUT').single.path, _state);
    expect(api.requests.where((r) => r.path.contains('/copies') || r.path.contains('/loans')), isEmpty);
  });

  test('reader, foreign selection, wrong state and stale same-generation lease cannot begin review', () async {
    final (book, lease) = await selection();
    final other = SchoolMembership.fromJson(_member);
    await expectLater(directory.reviewLibraryTitleWithdrawal(other, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    await session.access(rejected: lease);
    await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    final reader = SchoolMembership.fromJson({..._member, 'permissions': ['library.read']});
    final (readChoice, currentLease) = await selection(reader);
    expect(directory.canReviewLibraryTitleWithdrawal(reader, readChoice), isFalse);
    await expectLater(directory.reviewLibraryTitleWithdrawal(reader, readChoice, currentLease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    for (final state in ['DRAFT', 'ARCHIVED']) {
      current = row(state: state);
      await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    }
    expect(puts, 0); expect(points(), 0);
  });

  test('strict private point and exact immutable metadata required; coverage is not physical availability', () async {
    final (book, lease) = await selection();
    for (final point in [
      {...row(), 'title': 'Wrong'},
      row(author: null), row(isbn: null), row(revision: 3),
      {...row(), 'extra': true}, {...row(), 'availableCopies': 3},
      {...row(), 'id': 'ad510321-0000-4000-8000-000000000002'},
    ]) {
      pointOverride = point;
      await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()));
    }
    pointOverride = null;
    for (final mode in ['public', 'range', 'length', 'charset', 'status']) {
      fault = mode;
      await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
        throwsA(isA<DirectoryFailure>()));
    }
    fault = null;
    duplicate = true;
    await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(puts, 0);
  });

  test('changed selected revision and late current grant loss prevent dispatch', () async {
    final r = await review();
    current = row(revision: 3);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    current = row();
    granted = false;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    expect(puts, 0);
  });

  test('lost write response can only check the exact known title, no duplicate dispatch or list scan', () async {
    final r = await review();
    final competing = await review();
    lost = true;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    expect(await confirm(competing), LibraryTitleWithdrawalOutcome.notSent);
    final before = lists();
    expect(await check(r), LibraryTitleWithdrawalOutcome.observed);
    expect(r.mayCheck, isFalse);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    expect(lists(), before); expect(puts, 1);
  });

  test('wrong exact receipt or later contradictory point is sticky', () async {
    final r = await review();
    receiptOverride = {...row(state: 'DRAFT', revision: 3), 'title': 'Different'};
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(r.mayCheck, isFalse);
    expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
    current = row(revision: 4); receiptOverride = null;
    final next = await review(); lost = true;
    expect(await confirm(next), LibraryTitleWithdrawalOutcome.uncertain);
    current = row(state: 'DRAFT', revision: 6);
    expect(await check(next), LibraryTitleWithdrawalOutcome.uncertain);
    current = row(state: 'DRAFT', revision: 5);
    expect(await check(next), LibraryTitleWithdrawalOutcome.uncertain);
    expect(next.mayCheck, isFalse);
    expect(puts, 2);
  });

  for (final drift in ['same revision metadata', 'same revision state', 'regressed revision']) {
    test('contradictory $drift is sticky even if a later point matches', () async {
      final r = await review();
      lost = true;
      expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
      final exact = current;
      pointOverride = switch (drift) {
        'same revision metadata' => {...row(), 'title': 'Different'},
        'same revision state' => row(state: 'DRAFT'),
        _ => row(revision: 1),
      };
      expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
      expect(r.mayCheck, isFalse);
      pointOverride = exact;
      final before = api.requests.length;
      expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
      expect(api.requests, hasLength(before));
      expect(puts, 1);
    });
  }

  test('exact unchanged original is not proof of failure and permits a later GET-only observation', () async {
    final r = await review();
    lost = true;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    final exact = current;
    pointOverride = row();
    expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    pointOverride = exact;
    expect(await check(r), LibraryTitleWithdrawalOutcome.observed);
    expect(r.mayCheck, isFalse);
    expect(puts, 1);
  });

  test('late grant loss prevents success and known-only check cannot authorize itself', () async {
    final r = await review(); lateLoss = true;
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
    expect(puts, 1); expect(points(), 2);
  });

  for (final loss in ['rotation', 'raw suspension']) {
    test('held withdrawal on $loss clears retained metadata and suppresses receipt', () async {
      final r = await review();
      held = Completer<void>(); started = Completer<void>();
      final pending = confirm(r);
      await started!.future;
      final lease = await session.access();
      if (loss == 'rotation') {
        await session.access(rejected: lease);
      } else {
        session.suspendProtectedReads();
      }
      expect(r.title, isNull); expect(r.expectedRevision, isNull);
      expect(r.mayCheck, isFalse);
      held!.complete();
      expect(await pending, LibraryTitleWithdrawalOutcome.uncertain);
      expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
      expect(await check(r), LibraryTitleWithdrawalOutcome.uncertain);
      expect(puts, 1); expect(points(), 2);
    });
  }

  test('expiry or cancelled review lifetime cannot reopen a title', () async {
    final lifetime = CancelToken(), r = await review(lifetime: lifetime);
    lifetime.cancel();
    expect(r.title, isNull);
    expect(await confirm(r), LibraryTitleWithdrawalOutcome.notSent);
    final other = await review();
    clock = now.add(const Duration(days: 1));
    expect(other.expectedRevision, isNull);
    expect(await confirm(other), LibraryTitleWithdrawalOutcome.notSent);
    expect(puts, 0);
  });

  test('transport 401 does not refresh/retry the selected old title', () async {
    final (book, lease) = await selection();
    unauthorized = true;
    await expectLater(directory.reviewLibraryTitleWithdrawal(_school, book, lease, cancel: CancelToken()),
      throwsA(isA<DirectoryFailure>()));
    expect(points(), 1); expect(puts, 0);
    expect(session.isCurrentBearer(lease), isTrue);
  });

  Future<Finder> visible(WidgetTester tester,Finder finder,{double step=130})async{
    if(finder.hitTestable().evaluate().isEmpty){
      if(finder.evaluate().length==1){await tester.ensureVisible(finder);await tester.pump();}
      else{await tester.scrollUntilVisible(finder,step,scrollable:find.byType(Scrollable).first,maxScrolls:100);await tester.pump();}
    }
    expect(finder.hitTestable(),findsOneWidget);return finder.hitTestable();
  }
  Future<void> tap(WidgetTester tester,String label,{double step=130})async{
    await tester.tap(await visible(tester,find.text(label),step:step));await tester.pumpAndSettle();
  }
  Future<void> openDetail(WidgetTester tester)async{
    await tester.pumpWidget(ProviderScope(overrides:[workspaceProvider.overrideWithValue(
      WorkspaceRuntime(session,directory,libraryNavigation:LibraryNavigationCapabilityGateway(dio,session)),
    )],child:const EduverseApp(initialLocation:'/workspace')));
    await tester.pumpAndSettle();
    await tap(tester,'Oak Grove');await tap(tester,'Library catalog');await tap(tester,'Review staff book register');
    await tap(tester,'Synthetic title');
  }

  Future<void> openWithdrawal(WidgetTester tester)async{
    await openDetail(tester);await tap(tester,'Review withdrawal of this published title');
  }
  testWidgets('selected published title withdraws exact one revision with private read-back',(tester)async{
    await openWithdrawal(tester);
    expect(find.text('Expected revision: 2'),findsOneWidget);
    final button=find.widgetWithText(FilledButton,'Confirm exact title withdrawal');
    await visible(tester,button);expect(tester.widget<FilledButton>(button).onPressed,isNull);expect(puts,0);
    await tap(tester,'I confirm withdrawing this exact title once.',step:-130);await tap(tester,'Confirm exact title withdrawal');
    expect(find.text('Exact title withdrawn to private draft and matching revision verified.'),findsOneWidget);
    expect(puts,1);expect(current['state'],'DRAFT');expect(current['revision'],3);
    expect(api.requests.where((r)=>r.path.contains('/copies')||r.path.contains('/loans')),isEmpty);
    expect(find.text('Confirm exact title withdrawal'),findsNothing);
  });
  testWidgets('withdrawal review scrubs on raw scope suspension without mutation',(tester)async{
    await openWithdrawal(tester);final before=api.requests.length;
    session.suspendProtectedReads();await tester.pumpAndSettle();
    expect(find.text('Expected revision: 2'),findsNothing);expect(find.text('Confirm exact title withdrawal'),findsNothing);
    expect(puts,0);expect(api.requests.length,before);
  });
  testWidgets('withdrawal uncertain can only check exact title and never resend',(tester)async{
    await openWithdrawal(tester);lost=true;
    await tap(tester,'I confirm withdrawing this exact title once.');await tap(tester,'Confirm exact title withdrawal');
    expect(find.text('Title withdrawal could not be confirmed. Do not resend.'),findsOneWidget);expect(puts,1);
    final before=lists();await tap(tester,'Check exact title revision only');
    expect(find.textContaining('does not prove which request changed it.'),findsOneWidget);
    expect(puts,1);expect(lists(),before);
  });
}
