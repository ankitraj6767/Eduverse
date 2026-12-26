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
import 'package:material_ui/material_ui.dart' show FilledButton, Scrollable, TextField, SizedBox;

import 'academic_browse_test.dart' show firstId;
import 'assigned_classes_test.dart'
    show firstAssignment, membershipPath, myClassesPath, secondAssignment;
import 'class_roster_test.dart' show firstClassId, secondClassId;
import 'workspace_directory_test.dart' show allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/announcements';
const _capabilities = '$_root/capabilities';
const _id = '7daa7ca4-3c00-4306-abcd-000000000081';
const _detail = '$_root/$_id';
const _publication = '$_detail/publication';
const _edit = '$_detail/draft';
const _editedTitle = 'Bring a green notebook';
const _editedBody = 'Use the green notebook next class.';
const _title = 'Bring a blue notebook';
const _body = 'Please bring a blue notebook to the next class.';
const _publish = 'Publish class announcement';
const _confirmation = 'I reviewed this exact announcement and class.';
final _author = {
  ...allowedSchool,
  'permissions': <String>['announcements.manage'],
};
Map<String, Object?> _notice({
  String id = _id,
  String schoolClass = firstClassId,
  String state = 'DRAFT',
  int revision = 3,
  String body = _body,
}) => {
  'id': id,
  'yearId': firstId,
  'classId': schoolClass,
  'title': _title,
  'body': body,
  'state': state,
  'revision': revision,
  'publishedAt': state == 'DRAFT' ? null : '2028-02-29T12:34:56Z',
};

class _NoticeAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final permissions = <String>['announcements.manage'];
  bool assigned = true;
  bool enabled = true;
  bool canManage = true;
  bool commitPublication = true;
  bool dropCreationReceipt=false;
  bool dropResponse = false;
  bool dropEditResponse = false;
  bool malformedEditReceipt = false;
  ResponseBody? heldEditBody;
  bool noStore = true;
  bool contentRange = false;
  String mediaType = 'application/json';
  Completer<void>? detailEntered;
  Completer<void>? detailRelease;
  Completer<void>? writeEntered;
  Completer<void>? writeRelease;
  int? httpStatus;
  String? brokenPath;
  Map<String, Object?> row = _notice();

  List<RequestOptions> get writes =>
      requests.where((request) => request.method != 'GET').toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final path = options.path;
    var status = 200;
    Object? body;
    switch (path) {
      case membershipPath:
        body = [{..._author, 'permissions': permissions}];
        break;
      case myClassesPath:
        body = [if (assigned) firstAssignment, secondAssignment];
        break;
      case _capabilities:
        if (!enabled) status = 403;
        body = {
          'canRead': true,
          'canManage': canManage,
          'schoolWideManage': false,
        };
        break;
      case _root:
        if(options.method=='POST'){
          final data=options.data as Map<String,Object?>;
          expect(options.queryParameters,isEmpty);
          expect(data,{'yearId':firstId,'classId':firstClassId,'title':'New private class title','body':'New private class body.'});
          row={..._notice(revision:0),'title':data['title'],'body':data['body']};
          status=dropCreationReceipt?503:201;body=dropCreationReceipt?null:row;
        }else{body=[row];}
        break;
      case _detail:
        body = row;
        final detailSignal = detailEntered;
        final detailGate = detailRelease;
        if (detailSignal != null && detailGate != null && !detailSignal.isCompleted) {
          detailSignal.complete();
          await detailGate.future;
        }
        break;
      case _edit:
        expect(options.method, 'PUT');
        expect(options.queryParameters, {'year': firstId, 'schoolClass': firstClassId});
        final data = options.data as Map<String, Object?>;
        expect(data, {'title': _editedTitle, 'body': _editedBody, 'expectedRevision': 3});
        row = {...row, 'title': data['title'], 'body': data['body'], 'revision': 4};
        if (heldEditBody != null) return heldEditBody!;
        if (dropEditResponse) {status=503;body=null;}
        else {body=malformedEditReceipt?{...row,'classId':secondClassId}:row;}
        break;
      case _publication:
        expect(options.method, 'PUT');
        final data = options.data as Map<String, Object?>;
        if (commitPublication) {
          final next = (data['expectedRevision']! as int) + 1;
          row = data['state'] == 'WITHDRAWN'
              ? {...row, 'state': 'WITHDRAWN', 'revision': next}
              : _notice(state: 'PUBLISHED', revision: next);
        }
        if (dropResponse) throw StateError('synthetic response lost');
        body = row;
        final writeSignal = writeEntered;
        final writeGate = writeRelease;
        if (writeSignal != null && writeGate != null && !writeSignal.isCompleted) {
          writeSignal.complete();
          await writeGate.future;
        }
        break;
      default:
        status = 404;
        break;
    }
    final broken = path == brokenPath;
    return ResponseBody.fromString(
      jsonEncode(body),
      broken ? (httpStatus ?? status) : status,
      headers: {
        Headers.contentTypeHeader: [broken ? mediaType : 'application/json'],
        if (!broken || noStore) 'cache-control': ['no-store'],
        if (broken && contentRange) 'content-range': ['bytes 0-10/30'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Matcher _publicationFailure(ClassNoticePublicationIssue issue) =>
    throwsA(isA<ClassNoticePublicationFailure>().having(
      (error) => error.issue, 'issue', issue,
    ));

void main() {
  late WorkspaceSession session;
  late DateTime clock;
  late Dio dio;
  late SchoolDirectory directory;
  late _NoticeAdapter adapter;
  final school = SchoolMembership.fromJson(_author);

  setUp(() async {
    clock=now;
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => clock);
    adapter = _NoticeAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.httpClientAdapter = adapter;
    directory = SchoolDirectory(dio, session);
    await session.restore();
    await session.signIn();
  });

  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<StaffClassNoticeChoice> select(AssignedClass assigned) async =>
      (await directory.staffClassNoticeDrafts(
        school,
        assigned,
        cancel: CancelToken(),
      )).drafts.single;

  test('held selection only publishes the freshly verified exact draft once', () async {
    final assigned = (await directory.myClasses(school)).first;
    final choice = await select(assigned);
    final checked = await directory.checkStaffClassNotice(
      school, assigned, choice, cancel: CancelToken(),
    );
    expect(checked.body, _body);
    expect(checked.state, StaffClassNoticeState.draft);
    expect(adapter.writes, isEmpty);

    await directory.publishReviewedStaffClassNotice(
      school, assigned, checked, cancel: CancelToken(),
    );
    final write = adapter.writes.single;
    expect(write.path, _publication);
    expect(write.followRedirects, isFalse);
    expect(write.headers['Authorization'], 'Bearer access-initial');
    expect(write.queryParameters, {'year': firstId, 'schoolClass': firstClassId});
    expect(write.data, {'state': 'PUBLISHED', 'expectedRevision': 3});
    expect(directory.canOfferStaffClassPublication(school, assigned, checked), isFalse);
    await expectLater(
      directory.publishReviewedStaffClassNotice(
        school, assigned, checked, cancel: CancelToken(),
      ),
      _publicationFailure(ClassNoticePublicationIssue.alreadyAttempted),
    );
    expect(adapter.writes, hasLength(1));
  });

  test('no write for re-scoped, altered, revoked, disabled or malformed reviews', () async {
    final classes = await directory.myClasses(school);
    final assigned = classes.first;
    final choice = await select(assigned);
    final checked = await directory.checkStaffClassNotice(
      school, assigned, choice, cancel: CancelToken(),
    );
    final foreign = SchoolMembership.fromJson({
      ..._author,
      'id': '5d233609-8816-4edc-a126-fc84729e52e1',
    });
    final beforeForeign = adapter.requests.length;
    await expectLater(
      directory.checkStaffClassNotice(
        foreign, assigned, choice, cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    expect(adapter.requests, hasLength(beforeForeign));
    Future<void> publish() => directory.publishReviewedStaffClassNotice(
      school, assigned, checked, cancel: CancelToken(),
    );
    await expectLater(
      directory.checkStaffClassNotice(
        school, classes.last, choice, cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );

    adapter.row = _notice(revision: 4, body: 'Changed draft');
    await expectLater(publish(), _publicationFailure(ClassNoticePublicationIssue.stale));
    adapter.row = _notice();
    adapter.assigned = false;
    await expectLater(publish(), failure(DirectoryFailureKind.forbidden));
    adapter.assigned = true;
    adapter.permissions.clear();
    await expectLater(publish(), failure(DirectoryFailureKind.forbidden));
    adapter.permissions.add('announcements.manage');
    adapter.enabled = false;
    await expectLater(publish(), failure(DirectoryFailureKind.forbidden));
    adapter.enabled = true;
    adapter.canManage = false;
    await expectLater(publish(), failure(DirectoryFailureKind.forbidden));
    adapter.canManage = true;
    adapter.row = _notice(schoolClass: secondClassId);
    await expectLater(publish(), failure(DirectoryFailureKind.invalidResponse));
    adapter.row = _notice();
    for (final (status, partial, noStore) in [
      (206, false, true),
      (200, true, true),
      (200, false, false),
    ]) {
      adapter.brokenPath = _detail;
      adapter.httpStatus = status;
      adapter.contentRange = partial;
      adapter.noStore = noStore;
      await expectLater(publish(), failure(DirectoryFailureKind.invalidResponse));
    }
    adapter.contentRange = false;
    adapter.noStore = true;
    adapter.mediaType = 'text/plain';
    await expectLater(publish(), failure(DirectoryFailureKind.invalidResponse));
    expect(adapter.writes, isEmpty);
  });

  test('late grant, assignment and module revocations conceal a held exact response', () async {
    final assigned = (await directory.myClasses(school)).first;
    final choice = await select(assigned);

    for (final revoke in <void Function()>[
      adapter.permissions.clear,
      () => adapter.assigned = false,
      () => adapter.enabled = false,
    ]) {
      final entered = adapter.detailEntered = Completer<void>();
      final release = adapter.detailRelease = Completer<void>();
      final denied = expectLater(
        directory.checkStaffClassNotice(
          school, assigned, choice, cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      await entered.future.timeout(const Duration(seconds: 5));
      revoke();
      release.complete();
      await denied;

      adapter.permissions
        ..clear()
        ..add('announcements.manage');
      adapter.assigned = true;
      adapter.enabled = true;
    }
    expect(adapter.writes, isEmpty);
  });

  test('late access revocation after the PUT prevents claiming a receipt', () async {
    final assigned = (await directory.myClasses(school)).first;
    final choice = await select(assigned);
    final checked = await directory.checkStaffClassNotice(
      school, assigned, choice, cancel: CancelToken(),
    );
    final entered = adapter.writeEntered = Completer<void>();
    final release = adapter.writeRelease = Completer<void>();
    final unconfirmed = expectLater(
      directory.publishReviewedStaffClassNotice(
        school, assigned, checked, cancel: CancelToken(),
      ),
      _publicationFailure(ClassNoticePublicationIssue.unconfirmed),
    );
    await entered.future.timeout(const Duration(seconds: 5));
    adapter.assigned = false;
    release.complete();
    await unconfirmed;

    await expectLater(
      directory.checkStaffClassNotice(
        school, assigned, choice, cancel: CancelToken(),
      ),
      failure(DirectoryFailureKind.forbidden),
    );
    adapter.assigned = true;
    final current = await directory.checkStaffClassNotice(
      school, assigned, choice, cancel: CancelToken(),
    );
    expect(current.state, StaffClassNoticeState.published);
    expect(adapter.writes, hasLength(1));
  });

  test('uncertain response permits only scoped reads after reopening the same revision', () async {
    final assigned = (await directory.myClasses(school)).first;
    final choice = await select(assigned);
    final checked = await directory.checkStaffClassNotice(
      school, assigned, choice, cancel: CancelToken(),
    );
    adapter.commitPublication = false;
    adapter.brokenPath = _publication;
    adapter.contentRange = true;
    await expectLater(
      directory.publishReviewedStaffClassNotice(
        school, assigned, checked, cancel: CancelToken(),
      ),
      _publicationFailure(ClassNoticePublicationIssue.unconfirmed),
    );
    final start = adapter.requests.length;
    final reopenedClass = (await directory.myClasses(school)).first;
    final reopenedChoice = await select(reopenedClass);
    final current = await directory.checkStaffClassNotice(
      school, reopenedClass, reopenedChoice, cancel: CancelToken(),
    );
    expect(current.state, StaffClassNoticeState.draft);
    expect(directory.canOfferStaffClassPublication(school, reopenedClass, current), isFalse);
    await expectLater(
      directory.publishReviewedStaffClassNotice(
        school, reopenedClass, current, cancel: CancelToken(),
      ),
      _publicationFailure(ClassNoticePublicationIssue.alreadyAttempted),
    );
    expect(adapter.requests.skip(start).every((request) => request.method == 'GET'), isTrue);
    expect(adapter.writes, hasLength(1));
  });

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> openDrafts(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        workspaceProvider.overrideWithValue(WorkspaceRuntime(session, directory)),
      ],
      child: const EduverseApp(initialLocation: '/workspace'),
    ));
    await tester.pumpAndSettle();
    await tap(tester, 'Oak Grove');
    await tap(tester, 'My classes');
    await tap(tester, 'My assigned Grade One');
    await tap(tester, 'Class announcement drafts');
  }

  testWidgets('ordinary assigned-class UI confirms once and checks current publication without resending', (tester) async {
    await openDrafts(tester);
    expect(find.text(_body), findsNothing);
    await tap(tester, _title);
    expect(find.text(_body), findsOneWidget);
    expect(find.textContaining('Oak Grove · My assigned Grade One · Section A · Assigned year'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, _publish)).onPressed, isNull);
    expect(adapter.writes, isEmpty);

    adapter.dropResponse = true;
    await tap(tester, _confirmation);
    await tap(tester, _publish);
    expect(find.textContaining('Publication could not be confirmed'), findsOneWidget);
    expect(find.text(_body), findsNothing);
    expect(adapter.writes, hasLength(1));

    final start = adapter.requests.length;
    await tap(tester, 'Check this announcement');
    expect(find.text('Current status: published in Eduverse'), findsOneWidget);
    expect(find.text(_publish), findsNothing);
    expect(adapter.requests.skip(start).where((request) => request.path == _detail), hasLength(1));
    expect(adapter.requests.skip(start).every((request) => request.method == 'GET'), isTrue);
  });

  testWidgets(
    'manual exact class notice check shows its original publication, not withdrawal or delivery',
    (tester) async {
      const label = 'First published in Eduverse:';
      const timestamp = '$label 2028-02-29 12:34:56.123456 UTC';
      const first = '2028-02-29T18:04:56.123456+05:30';
      final publication = find.text(timestamp);

      await openDrafts(tester);
      await tap(tester, _title);
      expect(find.textContaining(label), findsNothing);
      expect(find.text(_body), findsOneWidget);
      final start = adapter.requests.length;

      adapter.row = {
        ..._notice(state: 'PUBLISHED', revision: 4),
        'publishedAt': first,
      };
      await tap(tester, 'Check this announcement');
      expect(
        find.text('Current status: published in Eduverse'),
        findsOneWidget,
      );
      expect(publication, findsOneWidget);
      expect(find.text(_publish), findsNothing);

      adapter.row = {
        ..._notice(state: 'WITHDRAWN', revision: 5),
        'publishedAt': first,
      };
      await tap(tester, 'Check this announcement');
      expect(find.text('Current status: withdrawn'), findsOneWidget);
      expect(publication, findsOneWidget);
      expect(find.text(_publish), findsNothing);

      adapter.row = {...adapter.row, 'publishedAt': null};
      await tap(tester, 'Check this announcement');
      expect(
        find.text('This announcement could not be verified.'),
        findsOneWidget,
      );
      expect(find.textContaining(label), findsNothing);
      expect(find.text(_body), findsNothing);

      adapter.assigned = false;
      adapter.row = {
        ..._notice(state: 'WITHDRAWN', revision: 5),
        'publishedAt': first,
      };
      await tap(tester, 'Check this announcement');
      expect(find.textContaining(label), findsNothing);
      expect(find.text(_body), findsNothing);

      final checks = adapter.requests.skip(start).toList();
      expect(checks.where((request) => request.path == _detail), hasLength(3));
      expect(checks.where((request) => request.path == _root), isEmpty);
      expect(checks.every((request) => request.method == 'GET'), isTrue);
      expect(adapter.writes, isEmpty);
    },
  );

  Future<StaffClassNotice> selectedPublished(AssignedClass assigned) async {
    final page = await directory.staffClassNoticeDrafts(school, assigned, published: true, cancel: CancelToken());
    return directory.checkStaffClassNotice(school, assigned, page.drafts.single, cancel: CancelToken());
  }

  test('exact published withdrawal confirms once and retains original publication time', () async {
    adapter.row = _notice(state: 'PUBLISHED', revision: 4);
    final assigned = (await directory.myClasses(school)).first;
    expect((await directory.staffClassNoticeDrafts(school, assigned, cancel: CancelToken())).drafts, isEmpty);
    final current = await selectedPublished(assigned);
    final held = await selectedPublished(assigned);
    expect(directory.canOfferStaffClassWithdrawal(school, assigned, current), isTrue);
    expect(adapter.writes, isEmpty);
    expect(await directory.withdrawReviewedStaffClassNotice(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.recorded);
    expect(await directory.withdrawReviewedStaffClassNotice(school, assigned, held, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.notSent);
    expect(adapter.writes.single.data, {'state': 'WITHDRAWN', 'expectedRevision': 4});
    expect(adapter.row['publishedAt'], '2028-02-29T12:34:56Z');
    expect(adapter.writes.single.queryParameters, {'year': firstId, 'schoolClass': firstClassId});
  });

  test('uncertain publication blocks opposite action until exact own reviewed observation', () async {
    final assigned = (await directory.myClasses(school)).first;
    final draft = await directory.checkStaffClassNotice(school, assigned, await select(assigned), cancel: CancelToken());
    adapter.dropResponse = true;
    await expectLater(directory.publishReviewedStaffClassNotice(school, assigned, draft, cancel: CancelToken()),
        _publicationFailure(ClassNoticePublicationIssue.unconfirmed));
    final current = await selectedPublished(assigned);
    expect(directory.canOfferStaffClassWithdrawal(school, assigned, current), isFalse);
    expect(await directory.withdrawReviewedStaffClassNotice(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.notSent);
    final observed = await directory.checkClassNoticeAfterPublication(school, assigned, draft, cancel: CancelToken());
    expect(directory.canOfferStaffClassWithdrawal(school, assigned, observed), isTrue);
    expect(adapter.writes, hasLength(1));
  });

  test('lost withdrawal does not permit competing mutation or false receipt; exact recovery only', () async {
    adapter.row = _notice(state: 'PUBLISHED', revision: 4);
    final assigned = (await directory.myClasses(school)).first;
    final current = await selectedPublished(assigned);
    adapter.dropResponse = true;
    expect(await directory.withdrawReviewedStaffClassNotice(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.uncertain);
    final saved = adapter.row;
    adapter.row = {...saved, 'publishedAt': '2028-02-28T12:34:56Z'};
    expect(await directory.checkReviewedStaffClassWithdrawal(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.uncertain);
    adapter.row = saved;
    adapter.assigned = false;
    expect(await directory.checkReviewedStaffClassWithdrawal(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.uncertain);
    adapter.assigned = true;
    expect(await directory.checkReviewedStaffClassWithdrawal(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.observed);
    expect(adapter.writes, hasLength(1));
  });

  test('stale or revoked exact published review cannot withdraw', () async {
    adapter.row = _notice(state: 'PUBLISHED', revision: 4);
    final classes = await directory.myClasses(school), assigned = classes.first;
    final current = await selectedPublished(assigned);
    expect(await directory.withdrawReviewedStaffClassNotice(school, classes.last, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.notSent);
    adapter.row = _notice(state: 'PUBLISHED', revision: 5);
    expect(await directory.withdrawReviewedStaffClassNotice(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.notSent);
    adapter.row = _notice(state: 'PUBLISHED', revision: 4);
    adapter.permissions.clear();
    expect(await directory.withdrawReviewedStaffClassNotice(school, assigned, current, cancel: CancelToken()), ClassNoticeWithdrawalOutcome.notSent);
    expect(adapter.writes, isEmpty);
  });

  testWidgets('published-only class mode requires explicit withdrawal and lost send gives GET-only recovery', (tester) async {
    adapter.row = _notice(state: 'PUBLISHED', revision: 4);
    await openDrafts(tester);
    expect(find.text(_title), findsNothing);
    await tap(tester, 'View published class notices');
    await tap(tester, _title);
    expect(find.text(_body), findsOneWidget);
    expect(adapter.writes, isEmpty);
    final withdraw = find.widgetWithText(FilledButton, 'Withdraw exact class announcement');
    expect(tester.widget<FilledButton>(withdraw).onPressed, isNull);
    await tap(tester, 'I reviewed this exact published notice and class.');
    adapter.dropResponse = true;
    await tap(tester, 'Withdraw exact class announcement');
    expect(find.textContaining('Withdrawal could not be confirmed'), findsOneWidget);
    expect(find.text(_body), findsNothing);
    await tap(tester, 'Check exact recorded withdrawal only');
    expect(find.textContaining('does not prove which attempt'), findsOneWidget);
    expect(adapter.writes.single.data, {'state': 'WITHDRAWN', 'expectedRevision': 4});
  });

  testWidgets('incomplete exact draft exposes no body, confirmation or write', (tester) async {
    await openDrafts(tester);
    adapter.brokenPath = _detail;
    adapter.contentRange = true;
    await tap(tester, _title);
    expect(find.text('This announcement could not be verified.'), findsOneWidget);
    expect(find.text(_body), findsNothing);
    expect(find.text(_confirmation), findsNothing);
    expect(find.text(_publish), findsNothing);
    expect(adapter.writes, isEmpty);
  });
  Future<void> openCreation(WidgetTester tester)async{
    await openDrafts(tester);await tap(tester,'Create private class draft');
  }
  Future<void> prepareCreation(WidgetTester tester)async{
    await openCreation(tester);
    Future<void> enter(String label,String value)async{
      final target=find.widgetWithText(TextField,label).hitTestable();
      await tester.scrollUntilVisible(target,120,scrollable:find.byType(Scrollable).first);
      await tester.enterText(target,value);await tester.pumpAndSettle();
    }
    await enter('Class draft title',' New private class title ');
    await enter('Class draft body',' New private class body. ');
    await tap(tester,'Review exact class draft');
    expect(find.text('Reviewed title: New private class title'),findsOneWidget);
    expect(find.text('Reviewed body: New private class body.'),findsOneWidget);
  }
  testWidgets('class draft author confirms exact fixed class and year once, no publication or delivery',(tester)async{
    await prepareCreation(tester);
    expect(find.textContaining('Oak Grove · My assigned Grade One · Section A · Assigned year'),findsOneWidget);
    expect(adapter.writes,isEmpty);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Save private class draft once')).onPressed,isNull);
    await tap(tester,'Confirm this exact private class draft once');await tap(tester,'Save private class draft once');
    expect(find.textContaining('Nothing was published or sent'),findsOneWidget);
    expect(adapter.writes,hasLength(1));expect(adapter.writes.single.method,'POST');
    expect(adapter.requests.where((r)=>r.path==_publication),isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('creation denied after selected pager has no title or body form',(tester)async{
    await openDrafts(tester);adapter.canManage=false;
    await tap(tester,'Create private class draft');
    expect(find.text('Current class draft authority could not be verified. No draft is offered.'),findsOneWidget);
    expect(find.widgetWithText(TextField,'Class draft title'),findsNothing);
    expect(adapter.writes,isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('published list never offers draft creation',(tester)async{
    await openDrafts(tester);await tap(tester,'View published class notices');
    expect(find.text('Create private class draft'),findsNothing);
    expect(adapter.writes,isEmpty);
  });
  testWidgets('unknown class draft send offers no scan, check or resend without receipt',(tester)async{
    await prepareCreation(tester);adapter.dropCreationReceipt=true;
    await tap(tester,'Confirm this exact private class draft once');await tap(tester,'Save private class draft once');
    expect(find.textContaining('Do not resend or search'),findsOneWidget);
    expect(find.text('Save private class draft once'),findsNothing);
    expect(find.text('Check exact class draft without saving'),findsNothing);
    expect(adapter.writes,hasLength(1));expect(adapter.requests.where((r)=>r.path==_detail),isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('known receipt uncertainty offers only exact current class point check',(tester)async{
    await prepareCreation(tester);adapter.brokenPath=_detail;adapter.httpStatus=503;
    await tap(tester,'Confirm this exact private class draft once');await tap(tester,'Save private class draft once');
    expect(find.text('Save private class draft once'),findsNothing);
    adapter.brokenPath=null;
    await tap(tester,'Check exact class draft without saving');
    expect(find.textContaining('Exact private class draft observed'),findsOneWidget);
    expect(adapter.writes,hasLength(1));
    expect(adapter.requests.where((r)=>r.path==_detail),hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for(final loss in ['raw','rotation','expiry','return']){
    testWidgets('owned class draft preview retires on $loss before another save',(tester)async{
      await prepareCreation(tester);
      if(loss=='raw'){session.suspendProtectedReads();}
      else if(loss=='rotation'){await session.access(rejected:await session.access());}
      else if(loss=='expiry'){clock=now.add(const Duration(days:1));await tester.pump(const Duration(milliseconds:300));}
      else{await tap(tester,'Return to class drafts');}
      await tester.pumpAndSettle();
      expect(find.text('Reviewed title: New private class title'),findsNothing);
      expect(find.text('Reviewed body: New private class body.'),findsNothing);
      expect(find.text('Save private class draft once'),findsNothing);
      expect(adapter.writes,isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }



  Future<StaffClassNotice> selectedDraft(AssignedClass assigned) async =>
      directory.checkStaffClassNotice(school,assigned,await select(assigned),cancel:CancelToken());
  Future<ReviewedClassNoticeEdit> reviewEdit(AssignedClass assigned,StaffClassNotice selected) async =>
      directory.reviewClassNoticeEdit(school,assigned,selected,await session.access(),
        ' $_editedTitle ',' $_editedBody ',cancel:CancelToken());
  Future<ClassNoticeEditOutcome> confirmEdit(ReviewedClassNoticeEdit review,{bool confirmed=true,CancelToken? caller}) =>
      directory.confirmClassNoticeEdit(school,review,confirmed:confirmed,cancel:caller??CancelToken());
  Future<ClassNoticeEditOutcome> checkEdit(ReviewedClassNoticeEdit review) =>
      directory.checkClassNoticeEdit(school,review,cancel:CancelToken());

  test('exact existing assigned draft edit requires explicit confirmation and one revision-bound write',()async{
    final assigned=(await directory.myClasses(school)).first;
    final selected=await selectedDraft(assigned);
    final a=await reviewEdit(assigned,selected),b=await reviewEdit(assigned,selected);
    expect(a.text,(title:_editedTitle,body:_editedBody));
    expect(await confirmEdit(a,confirmed:false),ClassNoticeEditOutcome.notSent);
    expect(adapter.writes,isEmpty);
    expect(await confirmEdit(a),ClassNoticeEditOutcome.recorded);
    expect(await confirmEdit(a),ClassNoticeEditOutcome.notSent);
    expect(await confirmEdit(b),ClassNoticeEditOutcome.notSent);
    expect(adapter.writes.single.path,_edit);
    expect(adapter.row['state'],'DRAFT');expect(adapter.row['publishedAt'],isNull);
    expect(directory.canOfferStaffClassPublication(school,assigned,selected),isFalse);
  });

  test('no-op and invalid class edit text never create a review or write',()async{
    final assigned=(await directory.myClasses(school)).first;
    final selected=await selectedDraft(assigned);
    final lease=await session.access();
    for(final proposal in [(_title,_body),('',_body),('Title\u0000',_body)]){
      await expectLater(directory.reviewClassNoticeEdit(school,assigned,selected,lease,
        proposal.$1,proposal.$2,cancel:CancelToken()),failure(DirectoryFailureKind.forbidden));
    }
    expect(adapter.writes,isEmpty);
  });

  for(final loss in ['grant','module','assignment','revision','class']){
    test('fresh exact class draft edit denies $loss before dispatch',()async{
      final assigned=(await directory.myClasses(school)).first;
      final selected=await selectedDraft(assigned),review=await reviewEdit(assigned,selected);
      if(loss=='grant'){adapter.permissions.clear();}
      else if(loss=='module'){adapter.enabled=false;}
      else if(loss=='assignment'){adapter.assigned=false;}
      else if(loss=='revision'){adapter.row=_notice(revision:4);}
      else{adapter.row=_notice(schoolClass:secondClassId);}
      expect(await confirmEdit(review),ClassNoticeEditOutcome.notSent);
      expect(adapter.writes,isEmpty);
    });
  }

  for(final malformed in [false,true]){
    test('uncertain class edit uses exact read-only observation and shares publication fence $malformed',()async{
      final assigned=(await directory.myClasses(school)).first;
      final selected=await selectedDraft(assigned),review=await reviewEdit(assigned,selected);
      adapter.dropEditResponse=!malformed;adapter.malformedEditReceipt=malformed;
      expect(await confirmEdit(review),ClassNoticeEditOutcome.uncertain);
      final current=await selectedDraft(assigned);
      expect(directory.canOfferStaffClassPublication(school,assigned,current),isFalse);
      final start=adapter.requests.length;
      expect(await checkEdit(review),ClassNoticeEditOutcome.observed);
      expect(adapter.requests.skip(start).every((r)=>r.method=='GET'),isTrue);
      expect(adapter.requests.skip(start).where((r)=>r.path==_detail),hasLength(1));
      expect(await confirmEdit(review),ClassNoticeEditOutcome.notSent);
      expect(adapter.writes,hasLength(1));
      final fresh=await selectedDraft(assigned);
      expect(directory.canOfferStaffClassPublication(school,assigned,fresh),isTrue);
    });
  }

  for(final loss in ['expiry','rotation']){
    test('held class edit response detaches on $loss with no late revival or resend',()async{
      final assigned=(await directory.myClasses(school)).first;
      final selected=await selectedDraft(assigned),review=await reviewEdit(assigned,selected);
      final lease=await session.access(),caller=CancelToken();
      final listening=Completer<void>(),detached=Completer<void>(),prefix=Completer<void>();
      var delivered=0;
      final stream=StreamController<Uint8List>.broadcast(
        onListen:(){if(!listening.isCompleted)listening.complete();},
        onCancel:(){if(!detached.isCompleted)detached.complete();},
      );
      adapter.heldEditBody=ResponseBody(stream.stream.map((chunk){
        delivered++;if(!prefix.isCompleted)prefix.complete();return chunk;
      }),200,headers:{'content-type':['application/json'],'cache-control':['no-store']});
      final pending=confirmEdit(review,caller:caller);
      try{
        await listening.future.timeout(const Duration(seconds:2));
        stream.add(Uint8List.fromList('{"id":"$_id",'.codeUnits));
        await prefix.future.timeout(const Duration(seconds:2));
        expect(delivered,1);
        if(loss=='expiry'){clock=now.add(const Duration(days:1));expect(review.text,isNull);}
        else{await session.access(rejected:lease);}
        expect(await pending.timeout(const Duration(seconds:2)),ClassNoticeEditOutcome.uncertain);
        await detached.future.timeout(const Duration(seconds:2));
        expect(stream.hasListener,isFalse);expect(caller.isCancelled,isFalse);expect(review.text,isNull);
        clock=now;stream.add(Uint8List.fromList('"state":"DRAFT"}'.codeUnits));
        await Future<void>.delayed(Duration.zero);expect(delivered,1);expect(review.text,isNull);
        final before=adapter.requests.length;
        expect(await confirmEdit(review),ClassNoticeEditOutcome.notSent);
        expect(await checkEdit(review),ClassNoticeEditOutcome.uncertain);
        expect(adapter.requests.length,before);expect(adapter.writes,hasLength(1));
      }finally{await stream.close().timeout(const Duration(seconds:2));}
    });
  }

  testWidgets('current exact class draft opens edit preview without sending or publishing',(tester)async{
    await openDrafts(tester);await tap(tester,_title);
    await tap(tester,'Edit exact private class draft');
    Future<void> enter(String label,String value)async{
      final target=find.widgetWithText(TextField,label).hitTestable();
      await tester.scrollUntilVisible(target,120,scrollable:find.byType(Scrollable).first);
      await tester.enterText(target,value);await tester.pumpAndSettle();
    }
    await enter('Class draft title',' $_editedTitle ');await enter('Class draft body',' $_editedBody ');
    await tap(tester,'Review exact class draft edit');
    expect(find.text('Reviewed title: $_editedTitle'),findsOneWidget);
    expect(find.text('Reviewed body: $_editedBody'),findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Save private class draft edit once')).onPressed,isNull);
    expect(adapter.writes,isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
