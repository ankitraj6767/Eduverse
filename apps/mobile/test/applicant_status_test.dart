import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/schools/data/public_school_transport.dart';
import 'package:eduverse_mobile/features/schools/data/school_providers.dart';
import 'package:eduverse_mobile/features/schools/domain/school_brand.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/applicant_status_wire.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size;

import 'school_lookup_widget_test.dart' show FakeRepository, brand;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, issued, now;

class _ReadySchoolRepository extends FakeRepository {
  @override
  Future<SchoolBrand> fetchBrand(
    SchoolSlug slug, {
    CancelToken? cancelToken,
  }) async => brand(slug.value, 'Oak Grove School', 0xff87461a);
}

const _route = '/application-status/oak-grove/grade-one';
const _preview = '/schools/oak-grove/admission-forms/grade-one';
const _formPath = '/api/v1/public/schools/oak-grove/admission-forms/grade-one';
const _status = '$_formPath/my-application/verified-status';
const _submitted = '2028-02-29T12:06:39.123456+05:45';
const _unavailable =
    'No application status is available for this form and account.';
const _manual = 'Check my application';
Map<String, Object?> _answer([String outcome = 'OPEN']) => {
  'outcome': outcome,
  'submittedAt': _submitted,
};

final class _StatusAdapter extends DirectoryAdapter {
  _StatusAdapter(super.reply);

  Map<String, List<String>> envelope = {
    Headers.contentTypeHeader: ['application/json'],
    'cache-control': ['no-store'],
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final (code, value) = await reply(options);
    return ResponseBody.fromString(jsonEncode(value), code, headers: envelope);
  }
}

final class _RawStatusAdapter extends DirectoryAdapter {
  _RawStatusAdapter() : super((_) => throw StateError('Unexpected request'));
  String wire = '{"outcome":"OPEN","submittedAt":"$_submitted"}';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      wire,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late FakeAuth auth;
  late MemoryVault vault;
  late SchoolDirectory directory;
  final address = ApplicantStatusAddress.tryParse('oak-grove', 'grade-one')!;

  setUp(() {
    auth = FakeAuth();
    vault = MemoryVault();
    session = WorkspaceSession(auth, vault, now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://private.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> start(DirectoryAdapter adapter, {bool signed = false}) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    if (signed) await session.signIn();
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      110,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    DirectoryAdapter adapter, {
    bool signed = false,
    bool configured = true,
    String route = _route,
    Dio? publicDio,
    FakeRepository? publicRepo,
  }) async {
    await start(adapter, signed: signed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            configured ? WorkspaceRuntime(session, directory) : null,
          ),
          if (publicDio != null)
            publicSchoolDioProvider.overrideWithValue(publicDio),
          if (publicRepo != null)
            schoolRepositoryProvider.overrideWithValue(publicRepo),
        ],
        child: EduverseApp(initialLocation: route),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('only canonical exact form locators can be constructed', () {
    expect(address.publicPreview, _preview);
    for (final (slug, key) in [
      ('Oak-grove', 'grade-one'),
      (' oak-grove', 'grade-one'),
      ('oak-grove\n', 'grade-one'),
      ('oak/grove', 'grade-one'),
      ('oak-grove', '../grade-one'),
      ('oak-grove', 'Grade-one'),
      ('oak-grove', 'grade%2Fone'),
      ('oak-grove', ''),
      ('', 'grade-one'),
    ]) {
      expect(ApplicantStatusAddress.tryParse(slug, key), isNull);
    }
  });

  test(
    'exact private read after signed-in lease, no membership/public discovery; closed outcomes only',
    () async {
      final adapter = _StatusAdapter((_) => (200, _answer('ADMITTED')));
      await start(adapter);
      await expectLater(
        directory.verifiedApplicantStatus(address),
        failure(DirectoryFailureKind.signInRequired),
      );
      expect(adapter.requests, isEmpty);
      await session.signIn();
      final result = await directory.verifiedApplicantStatus(address);
      expect(result!.outcome, ApplicantStatusOutcome.admitted);
      expect(result.submittedAt, _submitted);
      expect(vault.writes, ['refresh-initial']);
      final r = adapter.requests.single;
      expect(r.path, _status);
      expect(r.uri.host, 'private.example.test');
      expect(r.method, 'GET');
      expect(r.headers['Authorization'], 'Bearer access-initial');
      expect(r.headers['Cache-Control'], 'no-store');
      expect(r.followRedirects, isFalse);
      expect(r.queryParameters, isEmpty);
      expect(r.data, isNull);
    },
  );

  test(
    'fails closed on expanded receipt, bad state/time/offset, wrong scope or authorization',
    () async {
      Object data = _answer();
      int code = 200;
      final adapter = _StatusAdapter((_) => (code, data));
      await start(adapter, signed: true);
      for (final wrong in [
        {..._answer(), 'reference': 'Hidden'},
        {..._answer(), 'applicantName': 'Hidden'},
        _answer('UNKNOWN'),
        {'outcome': 'OPEN', 'submittedAt': '2028-02-30T12:00:00Z'},
        {'outcome': 'OPEN', 'submittedAt': '2028-02-29T12:00:00'},
        {'outcome': 'OPEN', 'submittedAt': '2028-02-29T12:00:00+18:05'},
        {'outcome': 'OPEN', 'other': _submitted},
      ]) {
        data = wrong;
        await expectLater(
          directory.verifiedApplicantStatus(address),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      data = _answer();
      code = 404;
      final alternate = ApplicantStatusAddress.tryParse(
        'other-campus',
        'different-form',
      )!;
      expect(await directory.verifiedApplicantStatus(alternate), isNull);
      expect(
        adapter.requests.last.path,
        '/api/v1/public/schools/other-campus/admission-forms/different-form/my-application/verified-status',
      );
      code = 403;
      await expectLater(
        directory.verifiedApplicantStatus(address),
        failure(DirectoryFailureKind.forbidden),
      );
      code = 401;
      final count = adapter.requests.length;
      await expectLater(
        directory.verifiedApplicantStatus(address),
        failure(DirectoryFailureKind.signInRequired),
      );
      expect(adapter.requests, hasLength(count + 1));
      expect(auth.refreshes, isEmpty);
    },
  );

  test('valid status JSON still requires a complete no-store 200', () async {
    var status = 200;
    final adapter = _StatusAdapter((_) => (status, _answer()));
    await start(adapter, signed: true);
    final valid = adapter.envelope;
    for (final (code, headers) in <(int, Map<String, List<String>>)>[
      (202, valid),
      (206, valid),
      (200, {...valid, 'content-range': ['bytes 0-10/100']}),
      (200, {Headers.contentTypeHeader: ['application/json']}),
      (200, {...valid, 'cache-control': ['public, max-age=60']}),
      (200, {...valid, 'cache-control': ['no-store=false']}),
      (200, {...valid, 'cache-control': ['private="x,no-store,y"']}),
      (200, {...valid, Headers.contentTypeHeader: ['text/plain']}),
    ]) {
      status = code;
      adapter.envelope = headers;
      final caller = CancelToken();
      final before = adapter.requests.length;
      await expectLater(
        directory.verifiedApplicantStatus(address, cancel: caller),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(caller.isCancelled, isFalse);
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', _status),
      ]);
    }

    adapter.envelope = {
      Headers.contentTypeHeader: ['application/json; charset=UTF-8'],
      'cache-control': ['private, NO-STORE'],
    };
    expect(
      (await directory.verifiedApplicantStatus(address))?.outcome,
      ApplicantStatusOutcome.open,
    );
    expect(auth.refreshes, isEmpty);
  });

  testWidgets(
    'an incomplete response hides earlier status and can only be checked again manually',
    (tester) async {
      var status = 200;
      var outcome = 'ADMITTED';
      final adapter = _StatusAdapter((_) => (status, _answer(outcome)));
      await open(tester, adapter, signed: true);
      await tap(tester, _manual);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.textContaining(_submitted), findsOneWidget);

      status = 206;
      await tap(tester, 'Refresh status');
      expect(
        find.text('The application status could not be checked. Try again.'),
        findsOneWidget,
      );
      expect(find.text('Approved'), findsNothing);
      expect(find.textContaining(_submitted), findsNothing);
      expect(adapter.requests, hasLength(2));

      status = 200;
      outcome = 'OPEN';
      await tap(tester, _manual);
      expect(find.text('Under review'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [_status, _status, _status]);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'status read rejects duplicate wire keys instead of showing either value',
    () async {
      final adapter = _RawStatusAdapter();
      await start(adapter, signed: true);
      expect(
        (await directory.verifiedApplicantStatus(address))?.outcome,
        ApplicantStatusOutcome.open,
      );
      for (final invalid in [
        '{"outcome":"OPEN","outcome":"ADMITTED","submittedAt":"$_submitted"}',
        '{"submittedAt":"$_submitted","submittedAt":"$_submitted","outcome":"OPEN"}',
        r'{"\u006futcome":"OPEN","outcome":"ADMITTED","submittedAt":"'
            '$_submitted"}',
      ]) {
        adapter.wire = invalid;
        await expectLater(
          directory.verifiedApplicantStatus(address),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      expect(
        adapter.requests.map((request) => request.path),
        List.filled(4, _status),
      );
      expect(adapter.requests.map((request) => request.method).toSet(), {
        'GET',
      });
      expect(auth.refreshes, isEmpty);
    },
  );

  test(
    'oversized proof aborts only its bounded transport, not its caller',
    () async {
      final adapter = _RawStatusAdapter();
      final valid = adapter.wire;
      adapter.wire = '${' ' * verifiedApplicantStatusMaxBytes}$valid';
      final caller = CancelToken();
      await start(adapter, signed: true);

      await expectLater(
        directory.verifiedApplicantStatus(address, cancel: caller),
        failure(DirectoryFailureKind.invalidResponse),
      );
      final rejected = adapter.requests.single;
      expect(rejected.path, _status);
      expect(rejected.responseType, ResponseType.stream);
      expect(rejected.receiveDataWhenStatusError, isFalse);
      expect(rejected.cancelToken, isNot(same(caller)));
      expect(rejected.cancelToken?.isCancelled, isTrue);
      expect(caller.isCancelled, isFalse);

      adapter.wire = valid;
      expect(
        (await directory.verifiedApplicantStatus(
          address,
          cancel: caller,
        ))?.outcome,
        ApplicantStatusOutcome.open,
      );
      expect(adapter.requests.map((r) => r.path), [_status, _status]);
      expect(adapter.requests.last.cancelToken?.isCancelled, isFalse);
      expect(auth.refreshes, isEmpty);
    },
  );

  testWidgets(
    'oversized status finishes with an explicit retry, not a stuck spinner',
    (tester) async {
      final adapter = _RawStatusAdapter();
      final valid = adapter.wire;
      adapter.wire = '${' ' * verifiedApplicantStatusMaxBytes}$valid';
      await open(tester, adapter, signed: true);

      await tap(tester, _manual);
      expect(
        find.text('The application status could not be checked. Try again.'),
        findsOneWidget,
      );
      expect(find.text('Under review'), findsNothing);
      expect(adapter.requests, hasLength(1));

      adapter.wire = valid;
      await tap(tester, _manual);
      expect(find.text('Under review'), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [_status, _status]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'explicit check only after existing sign-in; sign-out clears status and another account sees nothing',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(365, 705));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final adapter = _StatusAdapter(
        (r) =>
            r.path == _status &&
                r.headers['Authorization'] == 'Bearer access-initial'
            ? (200, _answer('ADMITTED'))
            : (404, null),
      );
      await open(tester, adapter);
      expect(find.text('Sign in'), findsOneWidget);
      expect(adapter.requests, isEmpty);
      await tap(tester, 'Sign in');
      expect(find.text(_manual), findsOneWidget);
      expect(adapter.requests, isEmpty);
      await tap(tester, _manual);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.textContaining(_submitted), findsOneWidget);
      expect(
        find.text('Approval is not confirmation of enrollment.'),
        findsOneWidget,
      );
      expect(find.textContaining('reference'), findsNothing);
      expect(find.textContaining('Cancel application'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [_status]);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.textContaining(_submitted), findsNothing);
      auth.login = issued('another-account', refresh: 'another-refresh');
      await tap(tester, 'Sign in');
      expect(adapter.requests, hasLength(1));
      await tap(tester, _manual);
      expect(find.text(_unavailable), findsOneWidget);
      expect(find.text('Approved'), findsNothing);
      expect(adapter.requests.map((r) => r.path), [_status, _status]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'app lock cancels request and next unlocked screen waits for explicit new check',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var calls = 0;
      final adapter = _StatusAdapter((r) {
        if (r.path != _status) return (404, null);
        return ++calls == 1 ? pending.future : (403, null);
      });
      await open(tester, adapter, signed: true);
      await tap(tester, _manual, settle: false);
      for (var i = 0; i < 25 && adapter.requests.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final request = adapter.requests.single;
      expect(request.path, _status);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _answer('ADMITTED')));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Approved'), findsNothing);
      expect(find.textContaining(_submitted), findsNothing);
      expect(adapter.requests, hasLength(1));
      await tap(tester, _manual);
      expect(find.text(_unavailable), findsOneWidget);
      expect(adapter.requests.map((r) => r.path), [_status, _status]);
    },
  );

  testWidgets(
    'previously visible status stays cleared after immediate relock and resume',
    (tester) async {
      final adapter = _StatusAdapter((_) => (200, _answer('WITHDRAWN')));
      await open(tester, adapter, signed: true);
      await tap(tester, _manual);
      expect(find.text('Withdrawn'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Withdrawn'), findsNothing);
      expect(find.textContaining(_submitted), findsNothing);
      expect(find.text(_manual), findsOneWidget);
      expect(adapter.requests, hasLength(1));
    },
  );

  testWidgets(
    'closed preview remains anonymous and links to separate private exact address',
    (tester) async {
      final public = Dio(BaseOptions(baseUrl: 'https://public.example.test'));
      addTearDown(public.close);
      final anonymous = DirectoryAdapter((_) => (404, null));
      public.httpClientAdapter = anonymous;
      final repo = _ReadySchoolRepository();
      final private = _StatusAdapter((_) => (200, _answer()));
      await open(
        tester,
        private,
        route: _preview,
        signed: true,
        publicDio: public,
        publicRepo: repo,
      );
      expect(find.text('This form is no longer available'), findsOneWidget);
      expect(private.requests, isEmpty);
      expect(anonymous.requests.single.path, _formPath);
      expect(anonymous.requests.single.headers['Authorization'], isNull);
      await tap(tester, 'Check my application status');
      expect(private.requests, isEmpty);
      await tap(tester, _manual);
      expect(find.text('Under review'), findsOneWidget);
      expect(private.requests.single.path, _status);
      expect(anonymous.requests, hasLength(1));
    },
  );

  testWidgets(
    'unconfigured builds do not request private data or show sign-in',
    (tester) async {
      final adapter = _StatusAdapter((_) => (200, _answer()));
      await open(tester, adapter, configured: false);
      expect(
        find.text('Private sign-in is unavailable in this build.'),
        findsOneWidget,
      );
      expect(find.text(_manual), findsNothing);
      expect(find.text('Sign in'), findsNothing);
      expect(adapter.requests, isEmpty);
    },
  );
}
