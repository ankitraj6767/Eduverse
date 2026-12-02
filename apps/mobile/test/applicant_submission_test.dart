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
    show
        AppLifecycleState,
        FilledButton,
        OutlinedButton,
        Scrollable,
        Size,
        TextField,
        ValueKey;

import 'workspace_directory_test.dart' show DirectoryAdapter;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _slug = 'oak-grove';
const _key = 'senior-entry';
const _addressPath = '/application-submit/$_slug/$_key';
const _form = '/api/v1/public/schools/$_slug/admission-forms/$_key';
const _status = '$_form/my-application/verified-status';
const _post = '$_form/applications';
const _name = 'Synthetic Applicant';
const _lookupLabel = 'Check and open this form';
const _confirmLabel = 'Confirm and send application';
const _statusLinkLabel = 'Go to my application status';
const _timestamp = '2029-02-05T06:10:00Z';

Map<String, Object?> _formPayload({String title = 'Senior school entry'}) => {
  'formKey': _key,
  'title': title,
  'guidance': 'Select an entry option.',
  'questions': [
    {
      'key': 'entry-track',
      'label': 'Entry track',
      'required': true,
      'options': ['Synthetic track A', 'Synthetic track B'],
    },
    {
      'key': 'session',
      'label': 'Session',
      'required': false,
      'options': ['Synthetic morning', 'Synthetic afternoon'],
    },
  ],
};

const _prior = {'outcome': 'OPEN', 'submittedAt': _timestamp};
const _opaqueReceipt = {
  'reference': 'APP-00000000000000000000000000000001',
  'outcome': 'OPEN',
  'submittedAt': _timestamp,
};

(int, Object?) _standard(RequestOptions request) => switch (request.path) {
  _status => (404, null),
  _form => (200, _formPayload()),
  _post => (200, _opaqueReceipt),
  _ => (404, null),
};

class _StalledReceiptAdapter extends DirectoryAdapter {
  _StalledReceiptAdapter(this.receipt) : super(_standard);

  final Stream<Uint8List> receipt;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.method == 'POST' && options.path == _post) {
      requests.add(options);
      return ResponseBody(
        receipt,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return super.fetch(options, data, cancel);
  }
}

class _PostHandoffStatusAdapter extends DirectoryAdapter {
  _PostHandoffStatusAdapter(this.pendingStatus) : super(_standard);

  final Stream<Uint8List> pendingStatus;
  int statusChecks = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path == _status &&
        requests.any((request) => request.path == _post)) {
      requests.add(options);
      final headers = {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      };
      return ++statusChecks == 1
          ? ResponseBody(pendingStatus, 200, headers: headers)
          : ResponseBody.fromString(
              '{"outcome":"OPEN","submittedAt":"$_timestamp"}',
              200,
              headers: headers,
            );
    }
    return super.fetch(options, data, cancel);
  }
}

Matcher _issue(ApplicantSubmissionIssue value) => throwsA(
  isA<ApplicantSubmissionFailure>().having((e) => e.issue, 'issue', value),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final address = ApplicantStatusAddress.tryParse(_slug, _key)!;
  final notSent = _issue(ApplicantSubmissionIssue.notSent);
  final uncertain = _issue(ApplicantSubmissionIssue.unconfirmed);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> finishSignIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<ApplicantSubmissionAccess> open() =>
      directory.openApplicantSubmission(address, cancel: CancelToken());

  ReviewedApplicantSubmission seal(ApplicantSubmissionAccess access) =>
      directory.reviewApplicantSubmission(
        address,
        access,
        applicantName: ' $_name ',
        answers: {'entry-track': 'Synthetic track B'},
      )!;

  Future<void> confirm(
    ReviewedApplicantSubmission review, [
    CancelToken? token,
  ]) => directory.confirmApplicantSubmission(
    address,
    review,
    cancel: token ?? CancelToken(),
  );

  Future<void> mount(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool signedIn = true,
    bool runtimeAvailable = true,
  }) async {
    if (signedIn) {
      await finishSignIn(adapter);
    } else {
      dio.httpClientAdapter = adapter;
      await session.restore();
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            runtimeAvailable ? WorkspaceRuntime(session, directory) : null,
          ),
        ],
        child: const EduverseApp(initialLocation: _addressPath),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(
    WidgetTester tester,
    String text, {
    bool settle = true,
  }) async {
    final finder = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      finder,
      100,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(finder);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> fillReview(WidgetTester tester) async {
    await tap(tester, _lookupLabel);
    final name = find.byKey(const ValueKey('private-applicant-name'));
    await tester.enterText(name, _name);
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tap(tester, 'Synthetic track B');
    await tap(tester, 'Review application');
  }

  test(
    'exact authenticated verified reproof and fresh anonymous form, one deliberate private POST',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await finishSignIn(adapter);
      expect(adapter.requests, isEmpty);
      final access = await open();
      final review = seal(access);
      expect(review.applicantName, _name);
      expect(review.answers, {'entry-track': 'Synthetic track B'});
      expect(review.answers.clear, throwsUnsupportedError);
      expect(adapter.requests.map((r) => r.path), [_status, _form]);
      await confirm(review);
      final requests = adapter.requests;
      expect(requests.map((r) => r.path), [
        _status,
        _form,
        _status,
        _form,
        _post,
      ]);
      for (final read in requests.where((r) => r.path == _form)) {
        expect(read.headers.containsKey('Authorization'), isFalse);
        expect(read.headers['Cache-Control'], 'no-store');
        expect(read.followRedirects, isFalse);
      }
      final sent = requests.last;
      expect(sent.method, 'POST');
      expect(sent.queryParameters, isEmpty);
      expect(sent.followRedirects, isFalse);
      expect(sent.headers['Cache-Control'], 'no-store');
      expect(sent.headers['Authorization'], startsWith('Bearer '));
      expect(sent.data, {
        'applicantName': _name,
        'answers': {'entry-track': 'Synthetic track B'},
      });
      await expectLater(confirm(review), notSent);
    },
  );

  test(
    'never opens composition with existing status, wrong token or missing current form',
    () async {
      var status = 403;
      var published = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _status => (status, status == 200 ? _prior : null),
          _form when !published => (404, null),
          _ => _standard(r),
        },
      );
      await finishSignIn(adapter);
      for (final no in [401, 403, 200]) {
        status = no;
        final before = adapter.requests.length;
        await expectLater(open(), notSent);
        expect(adapter.requests.skip(before).map((r) => r.path), [_status]);
      }
      status = 404;
      published = false;
      await expectLater(open(), notSent);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test(
    'draft validation only allows supported choices and current exact form and epoch',
    () async {
      final adapter = DirectoryAdapter(_standard);
      await finishSignIn(adapter);
      final access = await open();
      final other = ApplicantStatusAddress.tryParse(_slug, 'different')!;
      const okay = {'entry-track': 'Synthetic track B'};
      ReviewedApplicantSubmission? review(
        ApplicantStatusAddress route,
        String name,
        Map<String, String> values,
      ) => directory.reviewApplicantSubmission(
        route,
        access,
        applicantName: name,
        answers: values,
      );
      expect(review(other, _name, okay), isNull);
      expect(review(address, ' ', okay), isNull);
      expect(review(address, 'First\nSecond', okay), isNull);
      expect(review(address, List.filled(161, 'x').join(), okay), isNull);
      expect(review(address, _name, {}), isNull);
      expect(
        review(address, _name, {'entry-track': 'Invented option'}),
        isNull,
      );
      expect(review(address, _name, {...okay, 'invented': 'Unlisted'}), isNull);
      final sealed = seal(access);
      final epoch = session.suspendProtectedReads();
      await expectLater(confirm(sealed), notSent);
      await session.resumeProtectedReads(epoch, revalidate: true);
      expect(review(address, _name, okay), isNull);
      await expectLater(confirm(sealed), notSent);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test(
    'before dispatch closure, changed visible form or preflight cancellation never submits',
    () async {
      var title = 'Senior school entry';
      var hasPrior = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _form => (200, _formPayload(title: title)),
          _status when hasPrior => (200, _prior),
          _ => _standard(r),
        },
      );
      await finishSignIn(adapter);
      var review = seal(await open());
      title = 'A different form';
      await expectLater(confirm(review), notSent);
      review = seal(await open());
      hasPrior = true;
      final before = adapter.requests.length;
      await expectLater(confirm(review), notSent);
      expect(adapter.requests.skip(before).map((r) => r.path), [_status]);
      hasPrior = false;
      review = seal(await open());
      await expectLater(confirm(review, CancelToken()..cancel()), notSent);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test('same review and disjoint reviews coalesce to one exact POST', () async {
    final hit = Completer<void>();
    final pending = Completer<(int, Object?)>();
    final adapter = DirectoryAdapter((r) {
      if (r.path != _post) return _standard(r);
      if (!hit.isCompleted) hit.complete();
      return pending.future;
    });
    await finishSignIn(adapter);
    final review1 = seal(await open());
    final review2 = seal(await open());
    final first = confirm(review1);
    final doubleTap = expectLater(confirm(review1), notSent);
    final other = expectLater(confirm(review2), notSent);
    await hit.future;
    pending.complete((200, _opaqueReceipt));
    await Future.wait([first, doubleTap, other]);
    expect(adapter.requests.where((r) => r.path == _post), hasLength(1));
  });

  test(
    'ambiguous write consumes runtime address through lock and sign-out',
    () async {
      final hit = Completer<void>();
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path != _post) return _standard(r);
        if (!hit.isCompleted) hit.complete();
        return pending.future;
      });
      await finishSignIn(adapter);
      final reviewed = seal(await open());
      final token = CancelToken();
      final check = expectLater(confirm(reviewed, token), uncertain);
      await hit.future;
      token.cancel();
      await check;
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await session.signOut();
      await session.signIn();
      final before = adapter.requests.length;
      await expectLater(open(), notSent);
      expect(adapter.requests, hasLength(before));
      // Exact status is still manually usable; a null is never replay permission.
      expect(await directory.verifiedApplicantStatus(address), isNull);
      await expectLater(open(), notSent);
      pending.complete((200, _opaqueReceipt));
      expect(adapter.requests.where((r) => r.path == _post), hasLength(1));
    },
  );

  test(
    'non-200 POST and a late acknowledgement never imply replay permission',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _post ? (502, null) : _standard(r),
      );
      await finishSignIn(adapter);
      final review = seal(await open());
      await expectLater(confirm(review), uncertain);
      await expectLater(open(), notSent);
      expect(adapter.requests.where((r) => r.path == _post), hasLength(1));
    },
  );

  testWidgets(
    'without private runtime or verified app sign-in, no fields or calls',
    (tester) async {
      final adapter = DirectoryAdapter(_standard);
      await mount(tester, adapter, signedIn: false, runtimeAvailable: false);
      expect(
        find.text('Private sign-in is unavailable in this build.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(adapter.requests, isEmpty);
    },
  );

  testWidgets('private name opts out of input learning and autofill', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(_standard);
    await mount(tester, adapter);
    await tap(tester, _lookupLabel);
    final name = find.byKey(const ValueKey('private-applicant-name'));
    expect(tester.widget<TextField>(name).autofillHints, isNull);
    await tester.showKeyboard(name);
    final input = tester.testTextInput.setClientArgs!;
    expect(input['enableIMEPersonalizedLearning'], isFalse);
    expect(input['enableSuggestions'], isFalse);
    expect(input['autocorrect'], isFalse);
    expect(input.containsKey('autofill'), isFalse);
    expect(adapter.requests.where((r) => r.path == _post), isEmpty);
  });

  testWidgets(
    'private review is deliberate, clears applicant details and sends status only',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(390, 790));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = DirectoryAdapter(_standard);
      await mount(tester, adapter);
      expect(adapter.requests, isEmpty);
      await fillReview(tester);
      expect(find.text('Applicant: $_name'), findsOneWidget);
      expect(find.text('Entry track: Synthetic track B'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _post), isEmpty);
      await tap(tester, _confirmLabel);
      expect(
        find.textContaining('does not confirm which details were stored'),
        findsOneWidget,
      );
      expect(find.textContaining(_name), findsNothing);
      expect(find.textContaining('APP-'), findsNothing);
      expect(find.text(_confirmLabel), findsNothing);
      expect(adapter.requests.where((r) => r.path == _status), hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'after submission a slow verified status expires and can be checked again without a second send',
    (tester) async {
      final cleanup = Completer<void>();
      final cancelled = Completer<void>();
      final delayed = StreamController<Uint8List>(
        onCancel: () {
          cancelled.complete();
          return cleanup.future;
        },
      );
      addTearDown(() {
        cleanup.complete();
        unawaited(delayed.close());
      });
      dio.options.receiveTimeout = const Duration(seconds: 12);
      final adapter = _PostHandoffStatusAdapter(delayed.stream);
      await mount(tester, adapter);
      await fillReview(tester);
      await tap(tester, _confirmLabel);
      final handoff = adapter.requests.length;
      await tap(tester, _statusLinkLabel);
      expect(adapter.requests, hasLength(handoff));

      await tap(tester, 'Check my application', settle: false);
      for (var i = 0; i < 25 && !delayed.hasListener; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(delayed.hasListener, isTrue);
      final retired = adapter.requests.last;
      expect(retired.path, _status);
      expect(retired.method, 'GET');
      expect(retired.headers['Cache-Control'], 'no-store');
      final check = find.widgetWithText(FilledButton, 'Check my application');
      expect(tester.widget<FilledButton>(check).onPressed, isNull);
      for (var i = 0; i < 4; i++) {
        delayed.add(Uint8List.fromList([32]));
        await tester.pump(const Duration(seconds: 5));
        expect(retired.cancelToken?.isCancelled, isFalse);
      }
      // At 20s bytes are still arriving. At 26s the whole-read deadline
      // has passed but Dio's inter-chunk timer has not. Do not settle here:
      // it would advance old implementations into their later idle timeout.
      delayed.add(Uint8List.fromList([32]));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(
        retired.cancelToken?.isCancelled,
        isTrue,
        reason:
            'the whole-read deadline retires the status GET before idle timeout',
      );
      expect(cancelled.isCompleted, isTrue);
      expect(cleanup.isCompleted, isFalse);
      expect(
        find.text('The application status could not be checked. Try again.'),
        findsOneWidget,
      );
      expect(find.text('Under review'), findsNothing);
      expect(find.textContaining(_timestamp), findsNothing);
      expect(adapter.requests, hasLength(handoff + 1));
      expect(tester.widget<FilledButton>(check).onPressed, isNotNull);

      await tap(tester, 'Check my application');
      expect(find.text('Under review'), findsOneWidget);
      expect(find.textContaining(_timestamp), findsOneWidget);
      expect(find.textContaining(_name), findsNothing);
      expect(find.textContaining('APP-'), findsNothing);
      expect(
        adapter.requests
            .skip(handoff)
            .map((request) => (request.method, request.path)),
        [('GET', _status), ('GET', _status)],
      );
      expect(adapter.requests.where((r) => r.path == _post), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('lock disposes reviewed input; a fresh check never auto-sends', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(_standard);
    await mount(tester, adapter);
    await fillReview(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.textContaining(_name), findsNothing);
    expect(find.text(_confirmLabel), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining(_name), findsNothing);
    expect(find.text(_lookupLabel), findsOneWidget);
    expect(adapter.requests.where((r) => r.path == _post), isEmpty);
  });

  testWidgets(
    'timeout clears dispatched review and requires manual choice-free status',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter(
        (r) => r.path == _post ? pending.future : _standard(r),
      );
      await mount(tester, adapter);
      await fillReview(tester);
      await tap(tester, _confirmLabel, settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _post; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final sent = adapter.requests.last;
      expect(sent.path, _post);
      await tester.pump(const Duration(seconds: 26));
      await tester.pumpAndSettle();
      expect(sent.cancelToken?.isCancelled, isTrue);
      expect(
        find.textContaining('may have reached the school'),
        findsOneWidget,
      );
      expect(find.textContaining(_name), findsNothing);
      expect(find.text(_lookupLabel), findsNothing);
      pending.complete((200, _opaqueReceipt));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('may have reached the school'),
        findsOneWidget,
      );
      expect(adapter.requests.where((r) => r.path == _post), hasLength(1));
    },
  );

  testWidgets(
    'status navigation cannot interrupt an in-form send; a stalled body permits a later manual read',
    (tester) async {
      final cleanup = Completer<void>();
      final onCancel = Completer<void>();
      final receipt = StreamController<Uint8List>(
        onCancel: () {
          onCancel.complete();
          return cleanup.future;
        },
      );
      addTearDown(() {
        cleanup.complete();
        unawaited(receipt.close());
      });
      final adapter = _StalledReceiptAdapter(receipt.stream);
      await mount(tester, adapter);
      await fillReview(tester);
      await tap(tester, _confirmLabel, settle: false);
      for (var i = 0; i < 25 && !receipt.hasListener; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(receipt.hasListener, isTrue);
      final sent = adapter.requests.last;
      expect(sent.path, _post);
      expect(sent.method, 'POST');
      receipt.add(Uint8List.fromList([123])); // First byte only; no EOF.
      await tester.pump();

      final statusLink = find.widgetWithText(OutlinedButton, _statusLinkLabel);
      expect(tester.widget<OutlinedButton>(statusLink).onPressed, isNull);
      expect(
        find.textContaining('Leaving this screen does not confirm'),
        findsOneWidget,
      );
      expect(find.textContaining(_name), findsNothing);
      expect(sent.cancelToken?.isCancelled, isFalse);

      await tester.pump(const Duration(seconds: 26));
      await tester.pumpAndSettle();
      expect(sent.cancelToken?.isCancelled, isTrue);
      expect(onCancel.isCompleted, isTrue);
      expect(cleanup.isCompleted, isFalse);
      expect(
        find.textContaining('may have reached the school'),
        findsOneWidget,
      );
      expect(find.text(_lookupLabel), findsNothing);
      expect(tester.widget<OutlinedButton>(statusLink).onPressed, isNotNull);

      final count = adapter.requests.length;
      await tap(tester, _statusLinkLabel);
      expect(find.text('Application status'), findsOneWidget);
      expect(adapter.requests, hasLength(count));
      await tap(tester, 'Check my application');
      expect(adapter.requests, hasLength(count + 1));
      expect(adapter.requests.last.path, _status);
      expect(adapter.requests.last.method, 'GET');
      expect(
        adapter.requests.where((request) => request.method == 'POST'),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
