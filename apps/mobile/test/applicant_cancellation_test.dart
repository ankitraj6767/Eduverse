import 'dart:async';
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

import 'workspace_directory_test.dart' show DirectoryAdapter;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _route = '/application-status/oak-grove/grade-one';
const _base =
    '/api/v1/public/schools/oak-grove/admission-forms/grade-one/my-application';
const _status = '$_base/verified-status';
const _cancel = '$_base/cancellation';
const _submit = '2028-03-01T06:42:01.123456Z';
const _check = 'Check my application';
const _review = 'Review application cancellation';
const _confirm = 'Confirm application cancellation';
const _fresh = 'Check current status';
const _accepted =
    'Cancellation was accepted. Check current status to verify the recorded outcome.';
const _unknown =
    'Cancellation could not be confirmed. Check current status before taking another action.';
const _notSent =
    'This attempt did not send a cancellation request. Check current status before reviewing again.';

Map<String, Object?> _statusBody([String outcome = 'OPEN']) => {
  'outcome': outcome,
  'submittedAt': _submit,
};
Map<String, Object?> _context({
  int rev = 3,
  bool can = true,
  String outcome = 'OPEN',
}) => {'outcome': outcome, 'revision': rev, 'canCancel': can};
Map<String, Object?> _receipt([int revision = 4]) => {
  'outcome': 'WITHDRAWN',
  'revision': revision,
};
(int, Object?) _ordinary(RequestOptions r) => switch ((r.method, r.path)) {
  ('GET', _status) => (200, _statusBody()),
  ('GET', _cancel) => (200, _context()),
  ('PUT', _cancel) => (200, _receipt()),
  _ => (404, null),
};

class _CancellationAdapter extends DirectoryAdapter {
  _CancellationAdapter(super.reply);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    if (options.method == 'GET' &&
        options.path == _status &&
        response.statusCode == 200) {
      // Match the native verified-status success envelope.
      response.headers['cache-control'] = ['no-store'];
    }
    return response;
  }
}

Iterable<RequestOptions> _puts(DirectoryAdapter wire) =>
    wire.requests.where((r) => r.method == 'PUT');

Matcher _issue(ApplicantCancellationIssue issue, {bool? beforeSubmit}) {
  final error = isA<ApplicantCancellationFailure>().having(
    (e) => e.issue,
    'issue',
    issue,
  );
  return throwsA(
    beforeSubmit == null
        ? error
        : error.having((e) => e.beforeSubmit, 'beforeSubmit', beforeSubmit),
  );
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final address = ApplicantStatusAddress.tryParse('oak-grove', 'grade-one')!;

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://private.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> start(DirectoryAdapter wire) async {
    dio.httpClientAdapter = wire;
    await session.restore();
    await session.signIn();
  }

  Future<ApplicantStatus> basis() async =>
      (await directory.verifiedApplicantStatus(address))!;

  Future<ReviewedApplicantCancellation> review() async =>
      directory.reviewApplicantCancellation(
        address,
        await basis(),
        cancel: CancelToken(),
      );

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
    double step = 100,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      step,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    await start(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: _route),
      ),
    );
    await tester.pumpAndSettle();
  }

  test(
    'exact repeated read authorization and revision, one conditional PUT, no PII',
    () async {
      final wire = _CancellationAdapter(_ordinary);
      await start(wire);
      final reviewed = await review();
      await directory.confirmApplicantCancellation(
        address,
        reviewed,
        cancel: CancelToken(),
      );
      await expectLater(
        directory.confirmApplicantCancellation(
          address,
          reviewed,
          cancel: CancelToken(),
        ),
        _issue(ApplicantCancellationIssue.stale),
      );
      expect(wire.requests.map((r) => (r.method, r.path)), [
        ('GET', _status),
        ('GET', _status),
        ('GET', _cancel),
        ('GET', _status),
        ('GET', _cancel),
        ('PUT', _cancel),
      ]);
      final put = _puts(wire).single;
      expect(put.data, {'expectedRevision': 3});
      expect(put.uri.host, 'private.example.test');
      expect(put.queryParameters, isEmpty);
      expect(put.headers['Authorization'], 'Bearer access-initial');
      expect(put.headers['Cache-Control'], 'no-store');
      expect(put.followRedirects, isFalse);
    },
  );

  test(
    'same exact address and active private scope; no remint across another directory/epoch',
    () async {
      final wire = _CancellationAdapter(_ordinary);
      await start(wire);
      final opened = await basis();
      final alternate = ApplicantStatusAddress.tryParse(
        'oak-grove',
        'other-grade',
      )!;
      final differentSchool = ApplicantStatusAddress.tryParse(
        'willow-grove',
        'grade-one',
      )!;
      final anotherDirectory = SchoolDirectory(dio, session);
      for (final wrong in [alternate, differentSchool]) {
        await expectLater(
          directory.reviewApplicantCancellation(
            wrong,
            opened,
            cancel: CancelToken(),
          ),
          _issue(ApplicantCancellationIssue.unavailable),
        );
      }
      await expectLater(
        anotherDirectory.reviewApplicantCancellation(
          address,
          opened,
          cancel: CancelToken(),
        ),
        _issue(ApplicantCancellationIssue.unavailable),
      );
      expect(wire.requests, hasLength(1));
      final reviewed = await directory.reviewApplicantCancellation(
        address,
        opened,
        cancel: CancelToken(),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      final before = wire.requests.length;
      await expectLater(
        directory.confirmApplicantCancellation(
          address,
          reviewed,
          cancel: CancelToken(),
        ),
        _issue(ApplicantCancellationIssue.signInRequired),
      );
      expect(wire.requests, hasLength(before));
    },
  );

  test(
    'changed revision, lost option, closed state and verified owner reproof stop before any write',
    () async {
      Map<String, Object?> context = _context();
      Map<String, Object?> outcome = _statusBody();
      var getStatus = 200;
      final wire = _CancellationAdapter(
        (r) => switch ((r.method, r.path)) {
          ('GET', _status) => (getStatus, outcome),
          ('GET', _cancel) => (200, context),
          _ => _ordinary(r),
        },
      );
      await start(wire);
      Future<void> rejection(
        void Function() changed,
        ApplicantCancellationIssue expected,
      ) async {
        context = _context();
        outcome = _statusBody();
        getStatus = 200;
        final reviewed = await review();
        changed();
        await expectLater(
          directory.confirmApplicantCancellation(
            address,
            reviewed,
            cancel: CancelToken(),
          ),
          _issue(expected, beforeSubmit: true),
        );
      }

      await rejection(
        () => context = _context(rev: 4),
        ApplicantCancellationIssue.stale,
      );
      await rejection(
        () => context = _context(can: false),
        ApplicantCancellationIssue.unavailable,
      );
      await rejection(
        () => outcome = _statusBody('ADMITTED'),
        ApplicantCancellationIssue.stale,
      );
      await rejection(
        () => getStatus = 403,
        ApplicantCancellationIssue.unavailable,
      );
      await rejection(
        () =>
            outcome = {..._statusBody(), 'submittedAt': '2028-03-02T12:00:00Z'},
        ApplicantCancellationIssue.stale,
      );
      await rejection(
        () => context = {..._context(), 'stateReason': 'Hidden'},
        ApplicantCancellationIssue.notSent,
      );
      expect(_puts(wire), isEmpty);
    },
  );

  test(
    'malformed eligibility and receipt, lost transport and CAS refusal are not automatically retried',
    () async {
      Map<String, Object?> context = _context();
      var status = 200;
      Object? receipt = _receipt();
      final wire = _CancellationAdapter(
        (r) => switch ((r.method, r.path)) {
          ('GET', _cancel) => (200, context),
          ('PUT', _cancel) => (status, receipt),
          _ => _ordinary(r),
        },
      );
      await start(wire);
      final opened = await basis();
      for (final invalid in [
        {..._context(), 'revision': -1},
        {..._context(), 'revision': 3.0},
        {..._context(), 'revision': 9007199254740991},
        _context(outcome: 'WITHDRAWN'),
        {..._context(), 'canCancel': 'true'},
      ]) {
        context = invalid;
        await expectLater(
          directory.reviewApplicantCancellation(
            address,
            opened,
            cancel: CancelToken(),
          ),
          _issue(ApplicantCancellationIssue.notSent),
        );
      }
      expect(_puts(wire), isEmpty);
      context = _context();
      for (final (code, data, expected) in [
        (503, null, ApplicantCancellationIssue.unconfirmed),
        (200, _receipt(5), ApplicantCancellationIssue.unconfirmed),
        (
          200,
          {..._receipt(), 'reference': 'Hidden'},
          ApplicantCancellationIssue.unconfirmed,
        ),
        (409, null, ApplicantCancellationIssue.stale),
        (400, null, ApplicantCancellationIssue.notSent),
        (403, null, ApplicantCancellationIssue.unavailable),
      ]) {
        status = code;
        receipt = data;
        final reviewed = await review();
        final count = _puts(wire).length;
        await expectLater(
          directory.confirmApplicantCancellation(
            address,
            reviewed,
            cancel: CancelToken(),
          ),
          _issue(expected, beforeSubmit: false),
        );
        await expectLater(
          directory.confirmApplicantCancellation(
            address,
            reviewed,
            cancel: CancelToken(),
          ),
          _issue(ApplicantCancellationIssue.stale),
        );
        expect(_puts(wire), hasLength(count + 1));
      }
    },
  );

  testWidgets(
    'stalled read-only cancellation review restores an explicit status check',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        tester.platformDispatcher.textScaleFactorTestValue = 1.45;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.binding.setSurfaceSize(const Size(365, 705));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final late = Completer<(int, Object?)>();
        var holdReview = true;
        final wire = _CancellationAdapter((r) {
          if (holdReview && r.method == 'GET' && r.path == _cancel) {
            return late.future;
          }
          return _ordinary(r);
        });
        await open(tester, wire);
        await tap(tester, _check);
        await tap(tester, _review, settle: false);
        for (var i = 0; i < 25 && wire.requests.last.path != _cancel; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        final stalled = wire.requests.last;
        expect((stalled.method, stalled.path), ('GET', _cancel));
        expect(_puts(wire), isEmpty);
        await tester.pump(const Duration(seconds: 23));
        expect(find.bySemanticsLabel('Checking cancellation'), findsOneWidget);
        expect(find.text(_fresh), findsNothing);

        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(find.bySemanticsLabel('Checking cancellation'), findsNothing);
        expect(
          find.text(
            'Cancellation review timed out. Check current status before reviewing again.',
          ),
          findsOneWidget,
        );
        expect(find.text(_fresh), findsOneWidget);
        expect(find.text(_confirm), findsNothing);
        expect(stalled.cancelToken?.isCancelled, isTrue);
        final before = wire.requests.length;

        holdReview = false;
        await tap(tester, _fresh);
        expect(wire.requests.skip(before).map((r) => (r.method, r.path)), [
          ('GET', _status),
        ]);
        expect(find.text('Under review'), findsOneWidget);
        late.complete((200, _context()));
        await tester.pumpAndSettle();
        expect(find.text(_confirm), findsNothing);
        expect(find.text('Under review'), findsOneWidget);
        expect(_puts(wire), isEmpty);
        final newReview = wire.requests.length;
        await tap(tester, _review);
        expect(wire.requests.skip(newReview).map((r) => (r.method, r.path)), [
          ('GET', _status),
          ('GET', _cancel),
        ]);
        expect(find.text('Cancel this application?'), findsOneWidget);
        final confirm = find.text(_confirm).hitTestable();
        await tester.scrollUntilVisible(
          confirm,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(confirm, findsOneWidget);
        expect(_puts(wire), isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'only explicit confirmation sends; trusted receipt is not current status; manual reload verifies',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var withdrawn = false;
      final wire = _CancellationAdapter((r) {
        if (r.method == 'PUT') withdrawn = true;
        if (r.path == _status && withdrawn) {
          return (200, _statusBody('WITHDRAWN'));
        }
        return _ordinary(r);
      });
      await open(tester, wire);
      expect(find.text(_review), findsNothing);
      await tap(tester, _check);
      expect(wire.requests.where((r) => r.path == _cancel), isEmpty);
      await tap(tester, _review);
      expect(_puts(wire), isEmpty);
      expect(find.textContaining('The school retains'), findsOneWidget);
      expect(find.text('Cancel this application?'), findsOneWidget);
      expect(
        find.textContaining('does not withdraw a learner or change enrollment'),
        findsOneWidget,
      );
      expect(find.textContaining(_submit), findsNothing);
      await tap(tester, _confirm);
      expect(_puts(wire), hasLength(1));
      expect(find.text(_accepted), findsOneWidget);
      expect(find.text('Withdrawn'), findsNothing);
      expect(wire.requests.last.method, 'PUT');
      await tap(tester, _fresh);
      expect(find.text('Withdrawn'), findsOneWidget);
      expect(find.text(_review), findsNothing);
      expect(_puts(wire), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  for (final blockStatus in [true, false]) {
    testWidgets(
      '${blockStatus ? 'late applicant proof' : 'late cancellation eligibility'} denial is definitely not sent',
      (tester) async {
        var denied = false;
        final blocked = blockStatus ? _status : _cancel;
        final wire = _CancellationAdapter((r) {
          if (denied && r.method == 'GET' && r.path == blocked) {
            return (403, null);
          }
          return _ordinary(r);
        });
        await open(tester, wire);
        await tap(tester, _check);
        await tap(tester, _review);
        denied = true;
        var before = wire.requests.length;
        await tap(tester, _confirm);
        expect(wire.requests.skip(before).map((r) => (r.method, r.path)), [
          ('GET', _status),
          if (!blockStatus) ('GET', _cancel),
        ]);
        expect(_puts(wire), isEmpty);
        expect(find.text(_notSent), findsOneWidget);
        expect(find.text(_unknown), findsNothing);
        expect(find.text(_accepted), findsNothing);
        expect(find.text(_confirm), findsNothing);
        expect(find.text('Under review'), findsNothing);

        denied = false;
        before = wire.requests.length;
        await tap(tester, _fresh);
        expect(wire.requests.skip(before).map((r) => (r.method, r.path)), [
          ('GET', _status),
        ]);
        expect(find.text('Under review'), findsOneWidget);
        expect(find.text(_notSent), findsNothing);
        expect(_puts(wire), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'ambiguous request clears review, no automatic reads/writes and only manual recheck',
    (tester) async {
      final wire = _CancellationAdapter(
        (r) => r.method == 'PUT' ? (503, null) : _ordinary(r),
      );
      await open(tester, wire);
      for (final label in [_check, _review, _confirm]) {
        await tap(tester, label);
      }
      expect(find.text(_unknown), findsOneWidget);
      expect(find.text(_notSent), findsNothing);
      expect(find.text(_confirm), findsNothing);
      expect(find.text('Under review'), findsNothing);
      expect(find.text('Withdrawn'), findsNothing);
      expect(wire.requests.last.method, 'PUT');
      expect(_puts(wire), hasLength(1));
      await tap(tester, _fresh);
      expect(find.text('Under review'), findsOneWidget);
      expect(_puts(wire), hasLength(1));
    },
  );

  testWidgets(
    'back abandons review; locked stale callback cannot show receipt or automatically retry',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final wire = _CancellationAdapter(
        (r) => r.method == 'PUT' ? pending.future : _ordinary(r),
      );
      await open(tester, wire);
      for (final label in [_check, _review, 'Back without cancelling']) {
        await tap(tester, label);
      }
      expect(_puts(wire), isEmpty);
      expect(find.text(_confirm), findsNothing);
      for (final label in [_check, _review]) {
        await tap(tester, label);
      }
      await tap(tester, _confirm, settle: false);
      for (var i = 0; i < 25 && _puts(wire).isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final sent = _puts(wire).single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(sent.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _receipt()));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(_accepted), findsNothing);
      expect(find.text(_confirm), findsNothing);
      expect(find.text(_check), findsOneWidget);
      expect(_puts(wire), hasLength(1));
    },
  );
}
