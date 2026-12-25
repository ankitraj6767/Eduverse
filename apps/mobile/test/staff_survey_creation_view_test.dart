import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show FilledButton, Scrollable, ScrollableState, TextField;

import 'class_roster_test.dart' show member;
import 'my_children_test.dart' show membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _root = '/api/v1/schools/$schoolId/staff-surveys';
const _caps = '$_root/capabilities';
const _id = 'ca02400c-7a20-41a0-8dc1-88ac07076902';
const _point = '$_root/$_id';
const _privacy = 'Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const _guidance = 'Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.';
const _receipt = {'id': _id, 'state': 'DRAFT', 'revision': 0};
final _manager = {...member, 'permissions': ['surveys.manage']};
final _reader = {...member, 'permissions': ['surveys.results.read']};

void main() {
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late Dio dio;
  late DirectoryAdapter api;
  late DateTime clock;
  late List<Map<String,Object>> memberships;
  Map<String,Object?>? saved;
  int postStatus = 201, pointStatus = 200;
  bool capable = true;
  Completer<(int,Object?)>? held;
  Completer<void>? started;

  setUp(() async {
    clock = now; memberships = [_manager]; saved = null;
    postStatus = 201; pointStatus = 200; capable = true;
    held = null; started = null;
    session = WorkspaceSession(FakeAuth()..onRefresh = (_) => issued('rotated', expires: 600),
      MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    api = DirectoryAdapter((r) {
      if (r.path == membershipPath) return (200, memberships);
      if (r.path == _caps) {
        return (200, {'canManage': capable, 'canRespond': false,
          'canReadResults': false, 'privacyNotice': _privacy, 'authorGuidance': _guidance});
      }
      if (r.path == _root && r.method == 'POST') {
        final body = r.data as Map<String,Object?>;
        saved = {..._receipt, 'title': body['title'], 'questions': body['questions']};
        if (held != null) { started!.complete(); return held!.future; }
        return (postStatus, _receipt);
      }
      if (r.path == _point && r.method == 'GET') return (pointStatus, saved);
      return (404, null);
    });
    dio.httpClientAdapter = api;
    dio.interceptors.add(InterceptorsWrapper(onResponse: (r,h) {
      r.headers.set('Cache-Control', 'no-store'); h.next(r);
    }));
    directory = SchoolDirectory(dio, session);
    await session.restore(); await session.signIn();
  });
  tearDown(() { session.dispose(); dio.close(force: true); });

  int posts() => api.requests.where((r) => r.method == 'POST').length;
  int points() => api.requests.where((r) => r.path == _point).length;
  void noListOrOtherWrite() {
    expect(api.requests.where((r) => r.path == _root && r.method == 'GET'), isEmpty);
    expect(api.requests.where((r) => r.method != 'GET' &&
      !(r.method == 'POST' && r.path == _root)), isEmpty);
  }

  Future<void> tap(WidgetTester tester, String label, {double step = 145}) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(target, step, scrollable: find.byType(Scrollable).first);
    expect(target, findsOneWidget);
    await tester.tap(target); await tester.pumpAndSettle();
  }
  Future<void> mount(WidgetTester tester, {bool open = true}) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      workspaceProvider.overrideWithValue(WorkspaceRuntime(session,directory)),
    ], child: const EduverseApp(initialLocation: '/workspace')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove')); await tester.pumpAndSettle();
    if (open) {
      await tap(tester, 'Edit staff survey drafts');
      await tap(tester, 'Review new private staff survey');
    }
  }
  Future<void> enter(WidgetTester tester, String label, String value) async {
    final field = find.widgetWithText(TextField,label).hitTestable();
    await tester.scrollUntilVisible(field,145,scrollable: find.byType(Scrollable).first);
    await tester.enterText(field,value); await tester.pumpAndSettle();
  }
  Future<void> prepare(WidgetTester tester, {bool expectReview = true}) async {
    await enter(tester,'New survey title',' New team survey ');
    await enter(tester,'New question 1',' Choose a process ');
    await enter(tester,'New question 1, choice 1',' Written ');
    await enter(tester,'New question 1, choice 2','Meeting');
    await tap(tester,'Review exact new survey');
    if (expectReview) {
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
      scroll.position.jumpTo(scroll.position.minScrollExtent);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('reviewed survey creation is exact and private with one POST only', (tester) async {
    await mount(tester); await prepare(tester);
    expect(find.text('Exact reviewed unpublished survey'), findsOneWidget);
    expect(find.text('New team survey'), findsOneWidget);
    expect(posts(),0);
    final button = find.widgetWithText(FilledButton,'Create reviewed private survey');
    await tester.scrollUntilVisible(button.hitTestable(),145,scrollable: find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(button).onPressed,isNull);
    await tap(tester,'I confirm creating this exact private draft once.',step:-145);
    await tap(tester,'Create reviewed private survey');
    expect(find.textContaining('Not open for responses.'),findsOneWidget);
    expect(api.requests.singleWhere((r) => r.method=='POST').data, {
      'title':'New team survey','questions':[{'prompt':'Choose a process','choices':['Written','Meeting']}],
    });
    expect(posts(),1); expect(points(),1); noListOrOtherWrite();
    expect(find.text('Create reviewed private survey'),findsNothing);
  });

  for (final known in [true,false]) {
    testWidgets('uncertain survey receipt known=$known never resends or scans', (tester) async {
      await mount(tester); await prepare(tester);
      if (known) { pointStatus=503; } else { postStatus=503; }
      await tap(tester,'I confirm creating this exact private draft once.');
      await tap(tester,'Create reviewed private survey');
      expect(find.textContaining('Do not resend or search by title.'),findsOneWidget);
      expect(posts(),1); expect(points(),known?1:0);
      if (known) {
        pointStatus=200;
        await tap(tester,'Check exact known survey draft only');
        expect(find.textContaining('does not prove which request created it'),findsOneWidget);
        expect(points(),2);
      } else {
        expect(find.text('Check exact known survey draft only'),findsNothing);
      }
      expect(posts(),1); noListOrOtherWrite();
      expect(find.text('Create reviewed private survey'),findsNothing);
    });
  }

  for (final loss in ['raw suspension','rotation','expiry']) {
    testWidgets('private survey review clears on $loss with no write or new read', (tester) async {
      await mount(tester); await prepare(tester);
      expect(find.text('New team survey'),findsOneWidget);
      final before = api.requests.length;
      if (loss=='raw suspension') {
        session.suspendProtectedReads();
      } else if (loss=='rotation') {
        final old=await session.access(); await session.access(rejected:old);
      } else {
        clock=now.add(const Duration(days:1)); await tester.pump(const Duration(milliseconds:300));
      }
      await tester.pumpAndSettle();
      expect(find.text('New team survey'),findsNothing);
      expect(find.byType(TextField),findsNothing);
      expect(find.text('Create reviewed private survey'),findsNothing);
      expect(posts(),0); expect(api.requests.length,before);
    });
  }

  testWidgets('idle loss clears owned input before next frame and stale review is inert', (tester) async {
    await mount(tester);
    await enter(tester,'New survey title','SECRET DRAFT');
    final field=find.widgetWithText(TextField,'New survey title');
    final controller=tester.widget<TextField>(field).controller!;
    final button=find.widgetWithText(FilledButton,'Review exact new survey');
    await tester.scrollUntilVisible(button.hitTestable(),145,scrollable: find.byType(Scrollable).first);
    final stale=tester.widget<FilledButton>(button).onPressed!;
    final before=api.requests.length;
    (String,int)? snapshot;
    clock=now.add(const Duration(days:1));
    Timer(const Duration(milliseconds:300), () {
      final value=controller.text;
      stale(); snapshot=(value,api.requests.length);
    });
    await tester.pump(const Duration(milliseconds:300));
    expect(snapshot,('',before));
    await tester.pumpAndSettle();
    expect(posts(),0); expect(find.byType(TextField),findsNothing);
  });

  testWidgets('read-only role cannot enter new survey creation', (tester) async {
    memberships=[_reader];
    await mount(tester,open:false);
    expect(find.text('Edit staff survey drafts'),findsNothing);
    expect(find.text('Review new private staff survey'),findsNothing);
    expect(posts(),0);
  });

  testWidgets('revoked native manage stops before any creation review', (tester) async {
    await mount(tester);
    capable=false;
    await prepare(tester,expectReview:false);
    expect(find.text('Exact reviewed unpublished survey'),findsNothing);
    expect(find.byType(TextField),findsNothing);
    expect(posts(),0); noListOrOtherWrite();
  });

  testWidgets('held dispatched survey cannot reveal a late receipt after raw suspension', (tester) async {
    await mount(tester); await prepare(tester);
    await tap(tester,'I confirm creating this exact private draft once.');
    held=Completer<(int,Object?)>(); started=Completer<void>();
    final button=find.text('Create reviewed private survey').hitTestable();
    await tester.scrollUntilVisible(button,145,scrollable: find.byType(Scrollable).first);
    await tester.tap(button);
    for (var i=0; i<20 && !started!.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds:20));
    }
    expect(started!.isCompleted,isTrue);
    expect(posts(),1);
    try {
      session.suspendProtectedReads();
      await tester.pump();
      expect(find.text('New team survey'),findsNothing);
      expect(find.text('Create reviewed private survey'),findsNothing);
    } finally {
      held!.complete((201,_receipt));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('confirmed by receipt'),findsNothing);
    expect(find.text('Check exact known survey draft only'),findsNothing);
    expect(posts(),1); expect(points(),0); noListOrOtherWrite();
  });
}
