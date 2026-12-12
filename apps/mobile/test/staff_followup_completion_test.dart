import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/staff_followup_create_trace.dart' show followupTraceJson;
import 'workspace_directory_test.dart' show allowedSchool, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _root = '/api/v1/schools/$schoolId/staff-followups';
const _cap = '$_root/capabilities';
const _mine = '$_root/mine';
const _id = '3baed394-76d5-41ed-8568-000000000001';
const _exact = '$_mine/$_id';
const _state = '$_exact/state';
const _scope = {
  'schoolToday': '2028-03-01',
  'latestDueOn': '2028-05-30',
  'timezone': 'Asia/Kathmandu',
};
const _open = {
  'id': _id,
  'kind': 'CHECK_SHARED_EQUIPMENT',
  'priority': 'HIGH',
  'dueOn': '2028-02-29',
  'timezone': 'America/Los_Angeles',
  'state': 'OPEN',
  'revision': 1,
};
final _closed = {..._open, 'state': 'COMPLETED', 'revision': 2};
final _dismissed = {..._open, 'state': 'DISMISSED', 'revision': 2};
const _receipt = {'id': _id, 'state': 'COMPLETED', 'revision': 2};
const _dismissReceipt = {'id': _id, 'state': 'DISMISSED', 'revision': 2};
const _range = {
  'content-range': ['items 0-0/2'],
};
const _header = {
  'content-type': ['application/json; charset="utf-8"'],
  'cache-control': ['private, no-store'],
};

typedef _Step = ({
  String method,
  String path,
  FutureOr<ResponseBody> Function(RequestOptions) respond,
});

_Step _c([int status = 200]) => (
  method: 'GET',
  path: _cap,
  respond: (_) => followupTraceJson(status, _scope),
);
_Step _e([
  int status = 200,
  Object? row = _open,
  Map<String, List<String>> headers = const {},
]) => (
  method: 'GET',
  path: _exact,
  respond: (_) => followupTraceJson(status, row, overrides: headers),
);
_Step _put([
  int status = 200,
  Object? receipt = _receipt,
  Map<String, List<String>> headers = const {},
]) => (
  method: 'PUT',
  path: _state,
  respond: (_) => followupTraceJson(status, receipt, overrides: headers),
);
_Step _putBytes(List<int> bytes) => (
  method: 'PUT',
  path: _state,
  respond: (_) => ResponseBody.fromBytes(bytes, 200, headers: _header),
);
_Step _pending(
  String path,
  String method,
  Completer<RequestOptions> started,
  Completer<ResponseBody> reply,
) => (
  path: path,
  method: method,
  respond: (request) {
    started.complete(request);
    return reply.future;
  },
);

List<_Step> _list() => [
  _c(),
  (method: 'GET', path: _mine, respond: (_) => followupTraceJson(200, [_open])),
  _c(),
];
List<_Step> _review() => [_c(), _e(), _c()];
List<_Step> _submit() => [_c(), _e()];

/// Fail the test even if the adapter assertion was sanitized by transport.
final class _Trace implements HttpClientAdapter {
  _Trace(Iterable<_Step> script, {this.expectedTerminal = 'COMPLETED'})
    : _steps = Queue.of(script);
  final Queue<_Step> _steps;
  final String expectedTerminal;
  final _violations = <Object>[];
  int puts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    final _Step step;
    try {
      expect(_steps, isNotEmpty, reason: 'Unexpected request or replay');
      step = _steps.removeFirst();
      expect(request.uri.origin, 'https://api.example.test');
      expect(request.method, step.method);
      expect(request.path, step.path);
      expect(request.headers['Authorization'], 'Bearer access-initial');
      expect(request.headers['Accept'], 'application/json');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, isFalse);
      expect(request.cancelToken, isNotNull);
      expect(
        request.queryParameters,
        request.path == _mine ? {'limit': 30} : {},
      );
      if (step.method == 'PUT') {
        expect(++puts, 1, reason: 'A terminal transition cannot be replayed');
        expect(request.responseType, ResponseType.stream);
        expect(request.receiveDataWhenStatusError, isFalse);
        expect(request.contentType, Headers.jsonContentType);
        final wire = BytesBuilder();
        await for (final chunk in body!) {
          expect(chunk.length + wire.length, lessThanOrEqualTo(256));
          wire.add(chunk);
        }
        expect(jsonDecode(utf8.decode(wire.takeBytes())), {
          'expectedRevision': 1,
          'state': expectedTerminal,
        });
      } else {
        expect(body, isNull);
      }
    } catch (error) {
      _violations.add(error);
      rethrow;
    }
    return step.respond(request);
  }

  void done({required int writes}) {
    expect(_violations, isEmpty);
    expect(_steps, isEmpty, reason: 'Expected exact request missing');
    expect(puts, writes);
  }

  @override
  void close({bool force = false}) {}
}

Matcher _issue(StaffFollowupCompletionIssue issue) => throwsA(same(issue));

void main() {
  late Dio dio;
  late WorkspaceSession session;
  late SchoolDirectory directory;
  late CancelToken lifetime;
  final school = SchoolMembership.fromJson({
    ...allowedSchool,
    'permissions': ['staff_followups.own'],
  });
  final noGrant = SchoolMembership.fromJson(allowedSchool);
  final otherSchool = SchoolMembership.fromJson({
    ...allowedSchool,
    'id': '1cb2f972-f312-4234-b392-cd2a7ff69c6b',
    'permissions': ['staff_followups.own'],
  });

  setUp(() async {
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    directory = SchoolDirectory(dio, session);
    lifetime = CancelToken();
    await session.restore();
    await session.signIn();
  });
  tearDown(() {
    if (!lifetime.isCancelled) lifetime.cancel();
    session.dispose();
    dio.close(force: true);
  });

  _Trace fixture(List<_Step> script, {String expectedTerminal = 'COMPLETED'}) {
    final trace = _Trace(script, expectedTerminal: expectedTerminal);
    dio.httpClientAdapter = trace;
    return trace;
  }

  Future<StaffFollowupRecord> selected() async =>
      (await directory.ownStaffFollowups(
        school,
        cancel: lifetime,
      )).records.single;
  Future<ReviewedStaffFollowupCompletion> review() async =>
      directory.prepareOwnStaffFollowupCompletion(
        school,
        await selected(),
        lifetime: lifetime,
      );

  test(
    'double confirmation during exact OPEN preflight cannot resend',
    () async {
      final started = Completer<RequestOptions>();
      final pending = Completer<ResponseBody>();
      final trace = fixture([
        ..._list(),
        ..._review(),
        _c(),
        _pending(_exact, 'GET', started, pending),
        _put(),
        _e(200, _closed),
        _c(),
      ]);
      final handle = await review();
      final submit = directory.completeReviewedOwnStaffFollowup(school, handle);
      await started.future;
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      expect(trace.puts, 0);
      pending.complete(followupTraceJson(200, _open));
      expect(
        (await submit).disposition,
        StaffFollowupCompletionDisposition.markedComplete,
      );
      trace.done(writes: 1);
    },
  );

  for (final (at, exactAndFinal) in [
    ('exact', [_e(403)]),
    ('final', [_e(200, _closed), _c(403)]),
  ]) {
    test(
      'valid PUT followed by $at denial never yields content or another action',
      () async {
        final trace = fixture([
          ..._list(),
          ..._review(),
          ..._submit(),
          _put(),
          ...exactAndFinal,
        ]);
        final handle = await review();
        await expectLater(
          directory.completeReviewedOwnStaffFollowup(school, handle),
          _issue(StaffFollowupCompletionIssue.denied),
        );
        await expectLater(
          directory.checkReviewedOwnStaffFollowupCompletion(school, handle),
          _issue(StaffFollowupCompletionIssue.unconfirmed),
        );
        await expectLater(
          directory.completeReviewedOwnStaffFollowup(school, handle),
          _issue(StaffFollowupCompletionIssue.unconfirmed),
        );
        trace.done(writes: 1);
      },
    );
  }

  test(
    'an overdue open record keeps its historical due and zone through a single proven completion',
    () async {
      final last = Completer<ResponseBody>();
      final lastStarted = Completer<RequestOptions>();
      final trace = fixture([
        ..._list(),
        ..._review(),
        ..._submit(),
        _put(),
        _e(200, _closed),
        _pending(_cap, 'GET', lastStarted, last),
      ]);
      final handle = await review();
      expect(trace.puts, 0);
      expect(handle.record.dueOn, DateTime.utc(2028, 2, 29));
      expect(handle.record.recordedZone, 'America/Los_Angeles');
      final attempt = directory.completeReviewedOwnStaffFollowup(
        school,
        handle,
      );
      await lastStarted.future;
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      last.complete(followupTraceJson(200, _scope));
      final result = await attempt;
      expect(
        result.disposition,
        StaffFollowupCompletionDisposition.markedComplete,
      );
      expect(result.record.state, StaffFollowupState.completed);
      expect(result.record.dueOn, handle.record.dueOn);
      expect(result.record.recordedZone, handle.record.recordedZone);
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      trace.done(writes: 1);
    },
  );

  test(
    'no unauthorised, cross-school, or cross-directory review/submit',
    () async {
      final trace = fixture([..._list(), ..._review()]);
      final row = await selected();
      for (final scope in [noGrant, otherSchool]) {
        await expectLater(
          directory.prepareOwnStaffFollowupCompletion(
            scope,
            row,
            lifetime: lifetime,
          ),
          _issue(StaffFollowupCompletionIssue.denied),
        );
      }
      final valid = await directory.prepareOwnStaffFollowupCompletion(
        school,
        row,
        lifetime: lifetime,
      );
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(otherSchool, valid),
        _issue(StaffFollowupCompletionIssue.denied),
      );
      await expectLater(
        SchoolDirectory(
          dio,
          session,
        ).completeReviewedOwnStaffFollowup(school, valid),
        _issue(StaffFollowupCompletionIssue.denied),
      );
      trace.done(writes: 0);
    },
  );

  for (final (name, failure, expected) in [
    (
      'changed open fields',
      _e(200, {..._open, 'priority': 'NORMAL'}),
      StaffFollowupCompletionIssue.stale,
    ),
    ('already completed', _e(200, _closed), StaffFollowupCompletionIssue.stale),
    (
      'already dismissed',
      _e(200, _dismissed),
      StaffFollowupCompletionIssue.stale,
    ),
    ('partial row', _e(206), StaffFollowupCompletionIssue.notSent),
    (
      'ranged row',
      _e(200, _open, _range),
      StaffFollowupCompletionIssue.notSent,
    ),
    (
      'invalid row revision',
      _e(200, {..._open, 'revision': 2}),
      StaffFollowupCompletionIssue.notSent,
    ),
    ('denied exact own record', _e(404), StaffFollowupCompletionIssue.denied),
  ]) {
    test('confirm preflight $name does not PUT or grant a retry', () async {
      final trace = fixture([..._list(), ..._review(), _c(), failure]);
      final handle = await review();
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(expected),
      );
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      trace.done(writes: 0);
    });
  }

  test('stale before review shows neither a new handle nor a write', () async {
    final trace = fixture([..._list(), _c(), _e(200, _dismissed)]);
    await expectLater(review(), _issue(StaffFollowupCompletionIssue.stale));
    trace.done(writes: 0);
  });

  for (final (name, row, expected) in [
    ('winner completed', _closed, StaffFollowupState.completed),
    ('winner dismissed', _dismissed, StaffFollowupState.dismissed),
    ('still open', _open, StaffFollowupState.open),
  ]) {
    test(
      '409 $name gives an explicit exact GET only, with no attribution',
      () async {
        final trace = fixture([
          ..._list(),
          ..._review(),
          ..._submit(),
          _put(409),
          _e(200, row),
          _c(),
        ]);
        final handle = await review();
        await expectLater(
          directory.completeReviewedOwnStaffFollowup(school, handle),
          _issue(StaffFollowupCompletionIssue.checkExactFollowup),
        );
        await expectLater(
          directory.completeReviewedOwnStaffFollowup(school, handle),
          _issue(StaffFollowupCompletionIssue.unconfirmed),
        );
        final outcome = await directory.checkReviewedOwnStaffFollowupCompletion(
          school,
          handle,
        );
        expect(
          outcome.disposition,
          StaffFollowupCompletionDisposition.observedCurrentState,
        );
        expect(outcome.record.state, expected);
        await expectLater(
          directory.completeReviewedOwnStaffFollowup(school, handle),
          _issue(StaffFollowupCompletionIssue.unconfirmed),
        );
        trace.done(writes: 1);
      },
    );
  }

  final wire = jsonEncode(_receipt);
  for (final (name, invalidReceipt) in [
    ('queued', _put(202)),
    ('partial', _put(206)),
    ('ranged', _put(200, _receipt, _range)),
    (
      'cacheable',
      _put(200, _receipt, {
        'cache-control': ['public, no-store'],
      }),
    ),
    (
      'invalid media',
      _put(200, _receipt, {
        'content-type': ['application/json; charset=latin1'],
      }),
    ),
    (
      'wrong ID',
      _put(200, {..._receipt, 'id': '3baed394-76d5-41ed-8568-000000000002'}),
    ),
    ('wrong terminal state', _put(200, {..._receipt, 'state': 'DISMISSED'})),
    ('wrong revision', _put(200, {..._receipt, 'revision': 2.0})),
    (
      'private extension',
      _put(200, {..._receipt, 'staffSubject': 'not expected'}),
    ),
    (
      'aliased duplicate revision',
      _putBytes(
        utf8.encode(
          wire.replaceFirst('"revision":2', r'"rev\u0069sion":1,"revision":2'),
        ),
      ),
    ),
    ('bad UTF8', _putBytes([255, 254])),
    ('oversized', _putBytes(List.filled(8193, 32))),
    (
      'timeout',
      (
        path: _state,
        method: 'PUT',
        respond: (RequestOptions request) => throw DioException(
          requestOptions: request,
          type: DioExceptionType.receiveTimeout,
        ),
      ),
    ),
  ]) {
    test('$name is never success and never triggers another PUT', () async {
      final trace = fixture([
        ..._list(),
        ..._review(),
        ..._submit(),
        invalidReceipt,
      ]);
      final handle = await review();
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.checkExactFollowup),
      );
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      trace.done(writes: 1);
    });
  }

  for (final status in [401, 403, 404]) {
    test('hard PUT denial $status cannot get a result or retry', () async {
      final trace = fixture([
        ..._list(),
        ..._review(),
        ..._submit(),
        _put(status),
      ]);
      final handle = await review();
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.denied),
      );
      await expectLater(
        directory.checkReviewedOwnStaffFollowupCompletion(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      trace.done(writes: 1);
    });
  }

  test(
    'valid PUT plus final partial proof cannot claim a confirmed write later',
    () async {
      final trace = fixture([
        ..._list(),
        ..._review(),
        ..._submit(),
        _put(),
        _e(200, _closed),
        _c(206),
        _e(200, _closed),
        _c(),
      ]);
      final handle = await review();
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.checkExactFollowup),
      );
      final result = await directory.checkReviewedOwnStaffFollowupCompletion(
        school,
        handle,
      );
      expect(
        result.disposition,
        StaffFollowupCompletionDisposition.observedCurrentState,
      );
      expect(result.record.state, StaffFollowupState.completed);
      trace.done(writes: 1);
    },
  );

  test(
    'wrong immutable exact row after a valid receipt cannot be displayed or recovered',
    () async {
      final trace = fixture([
        ..._list(),
        ..._review(),
        ..._submit(),
        _put(),
        _e(200, {..._closed, 'dueOn': '2028-03-01'}),
      ]);
      final handle = await review();
      await expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      await expectLater(
        directory.checkReviewedOwnStaffFollowupCompletion(school, handle),
        _issue(StaffFollowupCompletionIssue.unconfirmed),
      );
      trace.done(writes: 1);
    },
  );

  for (final stage in ['preflight', 'put', 'exact', 'final']) {
    test(
      'late $stage after relock cannot continue; old authority is not revived',
      () async {
        final started = Completer<RequestOptions>();
        final response = Completer<ResponseBody>();
        final trace = fixture([
          ..._list(),
          ..._review(),
          if (stage == 'preflight') ...[
            _c(),
            _pending(_exact, 'GET', started, response),
          ] else ...[
            ..._submit(),
            if (stage == 'put')
              _pending(_state, 'PUT', started, response)
            else ...[
              _put(),
              if (stage == 'exact')
                _pending(_exact, 'GET', started, response)
              else ...[
                _e(200, _closed),
                _pending(_cap, 'GET', started, response),
              ],
            ],
          ],
        ]);
        final handle = await review();
        final rejected = expectLater(
          directory.completeReviewedOwnStaffFollowup(school, handle),
          _issue(StaffFollowupCompletionIssue.denied),
        );
        await started.future;
        final epoch = session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch, revalidate: false);
        response.complete(
          followupTraceJson(200, switch (stage) {
            'preflight' => _open,
            'put' => _receipt,
            'exact' => _closed,
            _ => _scope,
          }),
        );
        await rejected;
        await expectLater(
          directory.checkReviewedOwnStaffFollowupCompletion(school, handle),
          _issue(StaffFollowupCompletionIssue.denied),
        );
        trace.done(writes: stage == 'preflight' ? 0 : 1);
      },
    );
  }

  test(
    'cancelling the pane during one PUT ignores the late result and makes no other request',
    () async {
      final started = Completer<RequestOptions>();
      final response = Completer<ResponseBody>();
      final trace = fixture([
        ..._list(),
        ..._review(),
        ..._submit(),
        _pending(_state, 'PUT', started, response),
      ]);
      final handle = await review();
      final rejected = expectLater(
        directory.completeReviewedOwnStaffFollowup(school, handle),
        _issue(StaffFollowupCompletionIssue.denied),
      );
      final put = await started.future;
      lifetime.cancel();
      await rejected;
      expect(put.cancelToken?.isCancelled, isTrue);
      response.complete(followupTraceJson(200, _receipt));
      trace.done(writes: 1);
    },
  );
  group('explicit own Dismiss action, never delete or repeat', () {
    Future<ReviewedStaffFollowupDismissal> reviewDismissal() async =>
        directory.prepareOwnStaffFollowupDismissal(
          school,
          await selected(),
          lifetime: lifetime,
        );

    test(
      'dismisses one overdue exact own OPEN item and keeps it readable',
      () async {
        final started = Completer<RequestOptions>();
        final pending = Completer<ResponseBody>();
        final trace = fixture([
          ..._list(),
          ..._review(),
          _c(),
          _pending(_exact, 'GET', started, pending),
          _put(200, _dismissReceipt),
          _e(200, _dismissed),
          _c(),
          _c(),
          _e(200, _dismissed),
          _c(),
        ], expectedTerminal: 'DISMISSED');
        final review = await reviewDismissal();
        expect(trace.puts, 0);
        final submitted = directory.dismissReviewedOwnStaffFollowup(
          school,
          review,
        );
        await started.future;
        await expectLater(
          directory.dismissReviewedOwnStaffFollowup(school, review),
          throwsA(same(StaffFollowupDismissalIssue.unconfirmed)),
        );
        expect(trace.puts, 0);
        pending.complete(followupTraceJson(200, _open));
        final result = await submitted;
        expect(result.disposition, StaffFollowupDismissalDisposition.dismissed);
        expect(result.record.state, StaffFollowupState.dismissed);
        expect(result.record.dueOn, DateTime.utc(2028, 2, 29));
        expect(result.record.recordedZone, 'America/Los_Angeles');
        expect(result.record.priority, StaffFollowupPriority.high);
        final retained = await directory.readOwnStaffFollowup(
          school,
          result.record,
          cancel: lifetime,
        );
        expect(retained.state, StaffFollowupState.dismissed);
        expect(retained.dueOn, result.record.dueOn);
        await expectLater(
          directory.dismissReviewedOwnStaffFollowup(school, review),
          throwsA(same(StaffFollowupDismissalIssue.unconfirmed)),
        );
        trace.done(writes: 1);
      },
    );

    test(
      'retains normal Complete and never dismisses an already-completed row',
      () async {
        final trace = fixture([
          ..._list(),
          ..._review(),
          ..._review(),
          ..._submit(),
          _put(200, _receipt),
          _e(200, _closed),
          _c(),
          _c(),
          _e(200, _closed),
        ]);
        final own = await selected();
        final completion = await directory.prepareOwnStaffFollowupCompletion(
          school,
          own,
          lifetime: lifetime,
        );
        final dismissal = await directory.prepareOwnStaffFollowupDismissal(
          school,
          own,
          lifetime: lifetime,
        );
        final result = await directory.completeReviewedOwnStaffFollowup(
          school,
          completion,
        );
        expect(
          result.disposition,
          StaffFollowupCompletionDisposition.markedComplete,
        );
        expect(result.record.state, StaffFollowupState.completed);
        await expectLater(
          directory.dismissReviewedOwnStaffFollowup(school, dismissal),
          throwsA(same(StaffFollowupDismissalIssue.stale)),
        );
        trace.done(writes: 1);
      },
    );

    for (final (name, wrongReceipt, actual) in [
      ('Complete receipt', _put(200, _receipt), _closed),
      (
        'wrong Dismissed revision',
        _put(200, {..._dismissReceipt, 'revision': 1}),
        _dismissed,
      ),
      (
        'wrong exact ID',
        _put(200, {
          ..._dismissReceipt,
          'id': '3baed394-76d5-41ed-8568-000000000002',
        }),
        _open,
      ),
      ('partial', _put(206, _dismissReceipt), _dismissed),
      ('ranged', _put(200, _dismissReceipt, _range), _dismissed),
      ('conflicting status', _put(409, _dismissReceipt), _open),
    ]) {
      test(
        '$name never claims dismissal; one exact current read is neutral',
        () async {
          final trace = fixture([
            ..._list(),
            ..._review(),
            ..._submit(),
            wrongReceipt,
            _e(200, actual),
            _c(),
          ], expectedTerminal: 'DISMISSED');
          final dismissal = await reviewDismissal();
          await expectLater(
            directory.dismissReviewedOwnStaffFollowup(school, dismissal),
            throwsA(same(StaffFollowupDismissalIssue.checkExactFollowup)),
          );
          await expectLater(
            directory.dismissReviewedOwnStaffFollowup(school, dismissal),
            throwsA(same(StaffFollowupDismissalIssue.unconfirmed)),
          );
          final checked = await directory
              .checkReviewedOwnStaffFollowupDismissal(school, dismissal);
          expect(
            checked.disposition,
            StaffFollowupDismissalDisposition.observedCurrentState,
          );
          expect(checked.record.state.name.toUpperCase(), actual['state']);
          await expectLater(
            directory.dismissReviewedOwnStaffFollowup(school, dismissal),
            throwsA(same(StaffFollowupDismissalIssue.unconfirmed)),
          );
          trace.done(writes: 1);
        },
      );
    }

    test(
      'no Dismiss without same school/grant and current exact OPEN proof',
      () async {
        final trace = fixture([
          ..._list(),
          ..._review(),
          _c(),
          _e(200, _dismissed),
        ], expectedTerminal: 'DISMISSED');
        final row = await selected();
        for (final scope in [noGrant, otherSchool]) {
          await expectLater(
            directory.prepareOwnStaffFollowupDismissal(
              scope,
              row,
              lifetime: lifetime,
            ),
            throwsA(same(StaffFollowupDismissalIssue.denied)),
          );
        }
        final review = await directory.prepareOwnStaffFollowupDismissal(
          school,
          row,
          lifetime: lifetime,
        );
        await expectLater(
          directory.dismissReviewedOwnStaffFollowup(school, review),
          throwsA(same(StaffFollowupDismissalIssue.stale)),
        );
        trace.done(writes: 0);
      },
    );

    for (final (name, steps) in [
      ('write', [_put(403, _dismissReceipt)]),
      ('exact own check', [_put(200, _dismissReceipt), _e(403)]),
      (
        'final capability',
        [_put(200, _dismissReceipt), _e(200, _dismissed), _c(403)],
      ),
    ]) {
      test(
        'denied $name gives no late result and no repeat/alternate action',
        () async {
          final trace = fixture([
            ..._list(),
            ..._review(),
            ..._submit(),
            ...steps,
          ], expectedTerminal: 'DISMISSED');
          final review = await reviewDismissal();
          await expectLater(
            directory.dismissReviewedOwnStaffFollowup(school, review),
            throwsA(same(StaffFollowupDismissalIssue.denied)),
          );
          await expectLater(
            directory.checkReviewedOwnStaffFollowupDismissal(school, review),
            throwsA(same(StaffFollowupDismissalIssue.unconfirmed)),
          );
          trace.done(writes: 1);
        },
      );
    }

    test(
      'relock during final Dismiss proof retires this handle, even after resume',
      () async {
        final started = Completer<RequestOptions>();
        final pending = Completer<ResponseBody>();
        final trace = fixture([
          ..._list(),
          ..._review(),
          ..._submit(),
          _put(200, _dismissReceipt),
          _e(200, _dismissed),
          _pending(_cap, 'GET', started, pending),
        ], expectedTerminal: 'DISMISSED');
        final review = await reviewDismissal();
        final denied = expectLater(
          directory.dismissReviewedOwnStaffFollowup(school, review),
          throwsA(same(StaffFollowupDismissalIssue.denied)),
        );
        await started.future;
        final epoch = session.suspendProtectedReads();
        await session.resumeProtectedReads(epoch, revalidate: false);
        pending.complete(followupTraceJson(200, _scope));
        await denied;
        await expectLater(
          directory.checkReviewedOwnStaffFollowupDismissal(school, review),
          throwsA(same(StaffFollowupDismissalIssue.denied)),
        );
        trace.done(writes: 1);
      },
    );
  });
}
