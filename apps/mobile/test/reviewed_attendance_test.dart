import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, ChoiceChip, Focus, Scrollable;

import 'assigned_classes_test.dart'
    show firstAssignment, myClassesPath, staffMember;
import 'attendance_batch_test.dart' show issue, setupResponse;
import 'class_attendance_test.dart'
    show entry, projection28, pickFirstAttendanceDay;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

final _legacy = projection28.replaceFirst('/roster', '/batch');
final _baseCap = '$_legacy/capabilities';
final _reviewed = '$_legacy/reviewed';
final _cap = '$_reviewed/capabilities';
final _verify = '$_reviewed/verify';
final _date = DateTime.utc(2028, 2, 28);

Map<String, Object?> _receipt(RequestOptions r) {
  final body = r.data as Map<String, Object?>;
  return {
    'operationId': body['operationId'],
    'appliedCount': (body['marks'] as List).length,
  };
}

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  _ when r.path == _cap => (200, {'enabled': true}),
  _ when r.path == _reviewed && r.method == 'PUT' => (201, _receipt(r)),
  _ when r.path == _verify && r.method == 'POST' => (
    200,
    {'receipt': _receipt(r)},
  ),
  _ => setupResponse(r),
};

class _RawReceiptAdapter extends DirectoryAdapter {
  _RawReceiptAdapter(this.wire) : super(_standard);

  final ResponseBody? Function(RequestOptions) wire;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = wire(options);
    if (response == null) return super.fetch(options, data, cancel);
    requests.add(options);
    return response;
  }
}

ResponseBody _wire(
  String text, {
  int status = 200,
  String mime = 'application/json',
}) => ResponseBody.fromString(
  text,
  status,
  headers: {
    Headers.contentTypeHeader: [mime],
  },
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(staffMember);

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

  Future<(AssignedClass, ReviewedAttendanceAccess)> enter(
    DirectoryAdapter adapter,
  ) async {
    await signIn(adapter);
    final assignment = (await directory.myClasses(school)).single;
    final access = await directory.reviewedAttendanceAccess(
      school,
      assignment,
      _date,
      cancel: CancelToken(),
    );
    return (assignment, access!);
  }

  Future<ReviewedAttendancePlan> planFor(
    AssignedClass assigned,
    ReviewedAttendanceAccess access, {
    AttendanceBatchCursor? after,
  }) async {
    final sheet = await directory.reviewedAttendanceSheet(
      school,
      assigned,
      access,
      _date,
      after: after,
      cancel: CancelToken(),
    );
    return directory.sealReviewedAttendance(school, assigned, access, sheet, {
      sheet.learners.first: AttendanceStatus.present,
    })!;
  }

  Future<PendingReviewedAttendance> sendUnknown(
    AssignedClass assigned,
    ReviewedAttendancePlan plan,
  ) async {
    try {
      await directory.sendReviewedAttendance(
        school,
        assigned,
        plan,
        cancel: CancelToken(),
      );
    } on ReviewedAttendanceUnconfirmed catch (unknown) {
      return unknown.pending;
    }
    throw StateError('Expected an unconfirmed save to yield a sealed proof');
  }

  Future<void> tap(
    WidgetTester tester,
    Finder finder, {
    bool settle = true,
    double step = 140,
  }) async {
    final target = finder.hitTestable();
    await tester.scrollUntilVisible(
      target,
      step,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> openOfficial(
    WidgetTester tester,
    DirectoryAdapter adapter,
  ) async {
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
    await tap(tester, find.text('My classes'));
    await tap(tester, find.text('My assigned Grade One'));
    await tap(tester, find.text('Class attendance'));
    await pickFirstAttendanceDay(tester, '28');
  }

  Future<void> markReviewed(WidgetTester tester, {bool confirm = true}) async {
    await tap(tester, find.text('Check receipt mode availability'));
    await tap(tester, find.text('Mark attendance with receipt'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Present').first);
    await tap(tester, find.text('Review selected marks'), step: -140);
    if (confirm) await tap(tester, find.text('Confirm and save 1 mark'));
  }

  test(
    'strict exact discovery and date/scope before any reviewed roster or send',
    () async {
      var reply = (404, null) as (int, Object?);
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? reply : _standard(r),
      );
      await signIn(adapter);
      final assigned = (await directory.myClasses(school)).single;
      expect(
        await directory.reviewedAttendanceAccess(
          school,
          assigned,
          _date,
          cancel: CancelToken(),
        ),
        isNull,
      );
      reply = (200, {'enabled': true, 'unexpected': 1});
      await expectLater(
        directory.reviewedAttendanceAccess(
          school,
          assigned,
          _date,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      reply = (200, {'enabled': true});
      final access = (await directory.reviewedAttendanceAccess(
        school,
        assigned,
        _date,
        cancel: CancelToken(),
      ))!;
      final before = adapter.requests.length;
      await expectLater(
        directory.reviewedAttendanceSheet(
          school,
          assigned,
          access,
          DateTime.utc(2028, 2, 29),
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(before));
      expect(
        adapter.requests.where(
          (r) => r.path == projection28 || r.method != 'GET',
        ),
        isEmpty,
      );
    },
  );

  test('sealed plan can be claimed once even while awaiting preflight', () async {
    final adapter = DirectoryAdapter(_standard);
    final (assigned, access) = await enter(adapter);
    final plan = await planFor(assigned, access);
    final first = directory.sendReviewedAttendance(
      school,
      assigned,
      plan,
      cancel: CancelToken(),
    );
    await expectLater(
      directory.sendReviewedAttendance(
        school,
        assigned,
        plan,
        cancel: CancelToken(),
      ),
      issue(AttendanceBatchIssue.invalidDraft),
    );
    expect((await first).appliedCount, 1);
    final writes = adapter.requests.where((r) => r.method != 'GET').toList();
    expect(writes, hasLength(1));
    final write = writes.single;
    expect(write.path, _reviewed);
    expect(write.method, 'PUT');
    expect(write.followRedirects, isFalse);
    expect(write.headers['Cache-Control'], 'no-store');
    expect(write.data, {
      'operationId': matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
      'marks': [
        {
          'studentId': entry(1)['studentId'],
          'status': 'PRESENT',
          'expectedRevision': 0,
        },
      ],
    });
  });

  test(
    'null receipt is inconclusive; exact manual verify never rereads revisions or resends',
    () async {
      var proofCalls = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed) return (503, null);
        if (r.path == _verify) {
          proofCalls++;
          return (200, {'receipt': proofCalls == 1 ? null : _receipt(r)});
        }
        return _standard(r);
      });
      final (assigned, access) = await enter(adapter);
      final plan = await planFor(assigned, access);
      final pending = await sendUnknown(assigned, plan);
      expect(pending, isNot(isA<ReviewedAttendancePlan>()));
      final before = adapter.requests.length;
      // The claimed write remains unusable while the separate historical
      // proof is pending. No preflight or second write may be attempted.
      await expectLater(
        directory.sendReviewedAttendance(
          school,
          assigned,
          plan,
          cancel: CancelToken(),
        ),
        issue(AttendanceBatchIssue.invalidDraft),
      );
      expect(adapter.requests, hasLength(before));
      expect(
        await directory.verifyReviewedAttendance(
          school,
          assigned,
          pending,
          cancel: CancelToken(),
        ),
        isNull,
      );
      final confirmed = await directory.verifyReviewedAttendance(
        school,
        assigned,
        pending,
        cancel: CancelToken(),
      );
      expect(confirmed?.appliedCount, 1);
      final afterObservation = adapter.requests.length;
      await expectLater(
        directory.sendReviewedAttendance(
          school,
          assigned,
          plan,
          cancel: CancelToken(),
        ),
        issue(AttendanceBatchIssue.invalidDraft),
      );
      expect(adapter.requests, hasLength(afterObservation));
      expect(adapter.requests.skip(before).map((r) => r.path), [
        myClassesPath,
        _cap,
        _baseCap,
        _verify,
        myClassesPath,
        _cap,
        _baseCap,
        _verify,
      ]);
      final write = adapter.requests.singleWhere((r) => r.method == 'PUT');
      for (final proof in adapter.requests.where((r) => r.method == 'POST')) {
        expect(proof.path, _verify);
        expect(proof.queryParameters, isEmpty);
        expect(proof.followRedirects, isFalse);
        expect(proof.headers['Cache-Control'], 'no-store');
        expect(jsonEncode(proof.data), jsonEncode(write.data));
      }
      expect(adapter.requests.where((r) => r.path == _legacy), isEmpty);
    },
  );

  test(
    'held verification from a rotated bearer cannot confirm; fresh check can',
    () async {
      final held = Completer<(int, Object?)>();
      final started = Completer<void>();
      var attempts = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed) return (503, null);
        if (r.path == _verify) {
          if (++attempts == 1) {
            started.complete();
            return held.future;
          }
        }
        return _standard(r);
      });
      final (assigned, access) = await enter(adapter);
      final pending = await sendUnknown(
        assigned,
        await planFor(assigned, access),
      );
      final oldBearer = await session.access();
      final caller = CancelToken();
      final first = directory.verifyReviewedAttendance(
        school,
        assigned,
        pending,
        cancel: caller,
      );
      final rejected = expectLater(
        first,
        failure(DirectoryFailureKind.unavailable),
      );
      await started.future;
      final oldRead = adapter.requests.last;
      final fresh = await session.access(rejected: oldBearer);
      expect(session.isCurrentBearer(oldBearer), isFalse);
      expect(session.isCurrentBearer(fresh), isTrue);
      held.complete((200, {'receipt': _receipt(oldRead)}));
      await rejected;
      expect(caller.isCancelled, isFalse);
      expect(attempts, 1);
      final receipt = await directory.verifyReviewedAttendance(
        school,
        assigned,
        pending,
        cancel: CancelToken(),
      );
      expect(receipt?.appliedCount, 1);
      final operations = adapter.requests
          .where((r) => r.method != 'GET')
          .toList();
      expect(operations.map((r) => (r.method, r.path)), [
        ('PUT', _reviewed),
        ('POST', _verify),
        ('POST', _verify),
      ]);
      expect(operations[1].data, operations[0].data);
      expect(operations[2].data, operations[0].data);
      expect(
        operations[1].headers['Authorization'],
        'Bearer ${oldBearer.token}',
      );
      expect(
        operations[2].headers['Authorization'],
        'Bearer ${fresh.token}',
      );
    },
  );

  test(
    'verification-only proof preserves exact reviewed correction revision',
    () async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _reviewed ? (503, null) : _standard(r),
      );
      final (assigned, access) = await enter(adapter);
      final sheet = await directory.reviewedAttendanceSheet(
        school,
        assigned,
        access,
        _date,
        cancel: CancelToken(),
      );
      final plan = directory.sealReviewedAttendance(
        school,
        assigned,
        access,
        sheet,
        {sheet.learners[1]: AttendanceStatus.absent},
      )!;
      final pending = await sendUnknown(assigned, plan);
      final before = adapter.requests.length;
      final receipt = await directory.verifyReviewedAttendance(
        school,
        assigned,
        pending,
        cancel: CancelToken(),
      );
      expect(receipt?.appliedCount, 1);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        myClassesPath,
        _cap,
        _baseCap,
        _verify,
      ]);
      final writes = adapter.requests.where((r) => r.method != 'GET').toList();
      expect(writes.map((r) => (r.method, r.path)), [
        ('PUT', _reviewed),
        ('POST', _verify),
      ]);
      expect(writes.first.data, {
        'operationId': isA<String>(),
        'marks': [
          {
            'studentId': entry(2)['studentId'],
            'status': 'ABSENT',
            'expectedRevision': 7,
          },
        ],
      });
      expect(jsonEncode(writes.last.data), jsonEncode(writes.first.data));
    },
  );

  test(
    'review revocation, changed marks, closure, and correction policy stop before send',
    () async {
      var scenario = 'original';
      final adapter = DirectoryAdapter(
        (r) => switch (scenario) {
          'revoked' when r.path == _cap => (404, null),
          'closed' when r.path == _baseCap => (
            200,
            {'closed': true, 'requiresApprovalForExisting': false},
          ),
          'policy' when r.path == _baseCap => (
            200,
            {'closed': false, 'requiresApprovalForExisting': true},
          ),
          'changed' when r.path == projection28 => (
            200,
            [entry(1, status: 'ABSENT', revision: 1)],
          ),
          _ => _standard(r),
        },
      );
      final (assigned, access) = await enter(adapter);
      for (final (caseName, kind) in [
        ('revoked', AttendanceBatchIssue.accessLost),
        ('closed', AttendanceBatchIssue.closed),
        ('policy', AttendanceBatchIssue.policyChanged),
        ('changed', AttendanceBatchIssue.stale),
      ]) {
        scenario = 'original';
        final plan = await planFor(assigned, access);
        scenario = caseName;
        await expectLater(
          directory.sendReviewedAttendance(
            school,
            assigned,
            plan,
            cancel: CancelToken(),
          ),
          issue(kind),
        );
      }
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  test(
    'minor receipt mismatches stay unconfirmed and verify refuses malformed response',
    () async {
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed) {
          return (201, {..._receipt(r), 'appliedCount': 2});
        }
        if (r.path == _verify) {
          return (
            200,
            {
              'receipt': {..._receipt(r), 'marks': []},
            },
          );
        }
        return _standard(r);
      });
      final (assigned, access) = await enter(adapter);
      final pending = await sendUnknown(
        assigned,
        await planFor(assigned, access),
      );
      await expectLater(
        directory.verifyReviewedAttendance(
          school,
          assigned,
          pending,
          cancel: CancelToken(),
        ),
        failure(DirectoryFailureKind.invalidResponse),
      );
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.method),
        ['PUT', 'POST'],
      );
    },
  );

  test('repeated raw save fields remain unconfirmed with no resend', () async {
    var useEscapedKey = false;
    final adapter = _RawReceiptAdapter((r) {
      if (r.path != _reviewed) return null;
      final operation = _receipt(r)['operationId'];
      final key = useEscapedKey ? r'applied\u0043ount' : 'appliedCount';
      return _wire(
        '{"operationId":"$operation","appliedCount":2,"$key":1}',
        status: 201,
      );
    });
    final (assigned, access) = await enter(adapter);
    for (final useEscape in [false, true]) {
      useEscapedKey = useEscape;
      final caller = CancelToken();
      final plan = await planFor(assigned, access);
      await expectLater(
        directory.sendReviewedAttendance(
          school,
          assigned,
          plan,
          cancel: caller,
        ),
        throwsA(isA<ReviewedAttendanceUnconfirmed>()),
      );
      expect(caller.isCancelled, isFalse);
    }
    expect(
      adapter.requests
          .where((r) => r.method != 'GET')
          .map((r) => (r.method, r.path)),
      [('PUT', _reviewed), ('PUT', _reviewed)],
    );
  });

  test(
    'only exact raw receipt/null accepted, never a repeated wrapper or nested key',
    () async {
      var verify = 'wrapper';
      final adapter = _RawReceiptAdapter((r) {
        if (r.path == _reviewed) return _wire('', status: 503);
        if (r.path != _verify) return null;
        final operation = _receipt(r)['operationId'];
        final exact = '{"appliedCount":1,"operationId":"$operation"}';
        return _wire(switch (verify) {
          'wrapper' => '{"receipt":null,"receipt":$exact}',
          'escaped wrapper' => '{"receipt":null,"r\\u0065ceipt":$exact}',
          'nested' =>
            '{"receipt":{"operationId":"$operation","appliedCount":2,"appliedCount":1}}',
          'escaped nested' =>
            '{"receipt":{"operationId":"$operation","appliedCount":2,"applied\\u0043ount":1}}',
          'fraction' =>
            '{"receipt":{"operationId":"$operation","appliedCount":1.0}}',
          'trailing' => '{"receipt":null}{}',
          'absent' => '{"receipt":null}',
          _ => '{"receipt":$exact}',
        }, mime: 'application/json; charset="UTF-8"');
      });
      final (assigned, access) = await enter(adapter);
      final pending = await sendUnknown(
        assigned,
        await planFor(assigned, access),
      );
      Future<ReviewedAttendanceReceipt?> read() =>
          directory.verifyReviewedAttendance(
            school,
            assigned,
            pending,
            cancel: CancelToken(),
          );

      for (final scenario in [
        'wrapper',
        'escaped wrapper',
        'nested',
        'escaped nested',
        'fraction',
        'trailing',
      ]) {
        verify = scenario;
        await expectLater(
          read(),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      verify = 'absent';
      expect(await read(), isNull);
      verify = 'exact';
      expect((await read())?.appliedCount, 1);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(8));
    },
  );

  test(
    'bounded transfer accepts inclusive limit and aborts malformed wire without cancelling caller',
    () async {
      var scenario = 'inclusive';
      final adapter = _RawReceiptAdapter((r) {
        if (r.path == _reviewed) return _wire('', status: 503);
        if (r.path != _verify) return null;
        const exact = '{"receipt":null}';
        return switch (scenario) {
          'inclusive' => _wire(exact.padRight(512)),
          'oversize' => _wire(exact.padRight(513)),
          'type' => _wire(exact, mime: 'text/plain'),
          'charset' => _wire(
            exact,
            mime: 'application/json; charset=ISO-8859-1',
          ),
          'untagged' => ResponseBody.fromString(exact, 200),
          _ => ResponseBody.fromBytes(
            [0xff],
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          ),
        };
      });
      final (assigned, access) = await enter(adapter);
      final pending = await sendUnknown(
        assigned,
        await planFor(assigned, access),
      );
      final caller = CancelToken();
      Future<ReviewedAttendanceReceipt?> read() => directory
          .verifyReviewedAttendance(school, assigned, pending, cancel: caller);

      expect(await read(), isNull);
      for (final invalid in [
        'oversize',
        'type',
        'charset',
        'untagged',
        'utf8',
      ]) {
        scenario = invalid;
        await expectLater(
          read(),
          failure(DirectoryFailureKind.invalidResponse),
        );
        expect(caller.isCancelled, isFalse);
        final transport = adapter.requests.last.cancelToken;
        expect(transport, isNot(same(caller)));
        expect(transport?.isCancelled, invalid != 'utf8');
      }
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(6));
    },
  );

  testWidgets(
    'total receipt deadline aborts only the transport and leaves one save unconfirmed',
    (tester) async {
      final wire = StreamController<Uint8List>();
      addTearDown(wire.close);
      final adapter = _RawReceiptAdapter((r) {
        if (r.path != _reviewed) return null;
        return ResponseBody(
          wire.stream,
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });
      await openOfficial(tester, adapter);
      await markReviewed(tester, confirm: false);
      await tap(tester, find.text('Confirm and save 1 mark'), settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _reviewed; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final dispatched = adapter.requests.last;
      expect((dispatched.method, dispatched.path), ('PUT', _reviewed));
      wire.add(Uint8List.fromList(utf8.encode('{')));
      await tester.pump(const Duration(seconds: 10));
      wire.add(Uint8List.fromList(utf8.encode(' ')));
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(dispatched.cancelToken?.isCancelled, isTrue);
      expect(
        find.text('Attendance save could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Check whether saved'), findsOneWidget);
      expect(find.textContaining('Receipt confirmed'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed],
      );
    },
  );

  test(
    'review receipt separately reloads exact later official page with live newer revisions',
    () async {
      var committed = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed) committed = true;
        if (r.path == projection28) {
          return (
            200,
            r.queryParameters['after'] == null
                ? List.generate(50, (i) => entry(i + 1))
                : [
                    entry(
                      51,
                      status: committed ? 'LATE' : null,
                      revision: committed ? 5 : null,
                    ),
                  ],
          );
        }
        return _standard(r);
      });
      final (assigned, access) = await enter(adapter);
      final first = await directory.reviewedAttendanceSheet(
        school,
        assigned,
        access,
        _date,
        cancel: CancelToken(),
      );
      final plan = await planFor(assigned, access, after: first.next);
      final receipt = await directory.sendReviewedAttendance(
        school,
        assigned,
        plan,
        cancel: CancelToken(),
      );
      expect(receipt.fromLaterRosterPage, isTrue);
      final official = await directory.currentRosterAfterReviewedAttendance(
        school,
        assigned,
        _date,
        receipt,
        cancel: CancelToken(),
      );
      expect(official.entries.single.status, AttendanceStatus.late);
      expect(adapter.requests.last.path, projection28);
      expect(
        adapter.requests.last.queryParameters['after'],
        entry(50)['studentNumber'],
      );
    },
  );

  testWidgets(
    'legacy remains separate; unavailable exact capability shows no reviewed entry',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (404, null) : _standard(r),
      );
      await openOfficial(tester, adapter);
      expect(adapter.requests.where((r) => r.path == _cap), isEmpty);
      expect(find.text('Mark attendance'), findsOneWidget);
      await tap(tester, find.text('Check receipt mode availability'));
      expect(
        find.text('Receipt mode is not available for this class and date.'),
        findsOneWidget,
      );
      expect(find.text('Mark attendance with receipt'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets(
    'receipt re-entry refuses a newly closed exact day without reading another roster',
    (tester) async {
      var closed = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _baseCap) {
          return (200, {'closed': closed, 'requiresApprovalForExisting': true});
        }
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      await tap(tester, find.text('Check receipt mode availability'));
      await tap(tester, find.text('Mark attendance with receipt'));
      expect(
        find.text(
          'Existing marks need an approved correction and cannot be changed here.',
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(ChoiceChip, 'Present').hitTestable(),
        findsWidgets,
      );
      // Online-only guidance pushes this later roster row below the header.
      await tester.scrollUntilVisible(
        find.text('Direct changes are unavailable for this mark.').hitTestable(),
        110,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('Direct changes are unavailable for this mark.'),
        findsOneWidget,
      );
      closed = true;

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Mark attendance with receipt'), findsNothing);
      final beforeCheck = adapter.requests.length;
      await tap(tester, find.text('Check receipt mode availability'));
      expect(
        find.text('Receipt mode is not available for this class and date.'),
        findsOneWidget,
      );
      expect(find.text('Mark attendance with receipt'), findsNothing);
      final checkpoint = adapter.requests.skip(beforeCheck).toList();
      expect(checkpoint.map((r) => r.path), [myClassesPath, _cap, _baseCap]);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets(
    'reviewed pre-dispatch failure protects temporary choices without receipt or resend',
    (tester) async {
      var disconnected = false;
      final adapter = DirectoryAdapter((r) {
        if (disconnected && r.path == _baseCap && r.method == 'GET') {
          throw DioException.connectionError(
            requestOptions: r,
            reason: 'Synthetic connection loss before reviewed attendance save',
          );
        }
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      await tap(tester, find.text('Check receipt mode availability'));
      await tap(tester, find.text('Mark attendance with receipt'));
      expect(
        find.textContaining('Online only. Unsaved selections'),
        findsOneWidget,
      );
      await tap(tester, find.widgetWithText(ChoiceChip, 'Present').first);
      await tap(tester, find.text('Review selected marks'), step: -140);
      expect(
        find.textContaining('Online only. Unsaved selections'),
        findsOneWidget,
      );
      final beforeFailure = adapter.requests.length;
      disconnected = true;
      await tap(tester, find.text('Confirm and save 1 mark'));
      expect(adapter.requests.last.path, _baseCap);
      expect(
        adapter.requests.skip(beforeFailure).every((r) => r.method == 'GET'),
        isTrue,
      );
      expect(find.text('Attendance could not be verified'), findsOneWidget);
      expect(find.textContaining('No save was attempted'), findsOneWidget);
      expect(find.text('Check whether saved'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);

      final afterFailure = adapter.requests.length;
      disconnected = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(afterFailure));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard unsent selections?'), findsOneWidget);
      expect(find.text('Check whether saved'), findsNothing);
      await tap(tester, find.text('Keep selections'));
      expect(find.text('Attendance could not be verified'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(adapter.requests, hasLength(afterFailure));
      await tap(tester, find.text('Return to official attendance'));
      expect(find.text('Discard unsent selections?'), findsOneWidget);
      await tap(tester, find.text('Discard and return'));
      expect(
        adapter.requests.skip(afterFailure).map((r) => (r.method, r.path)),
        [('GET', myClassesPath), ('GET', projection28)],
      );
      await tap(tester, find.text('Check receipt mode availability'));
      await tap(tester, find.text('Mark attendance with receipt'));
      expect(find.text('Selected: 0 of up to 50'), findsOneWidget);
      expect(find.text('Check whether saved'), findsNothing);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'raw protected-read suspension scrubs reviewed pre-dispatch prompt',
    (tester) async {
      var disconnected = false;
      final adapter = DirectoryAdapter((r) {
        if (disconnected && r.path == _baseCap && r.method == 'GET') {
          throw DioException.connectionError(
            requestOptions: r,
            reason: 'Synthetic pre-dispatch connection loss',
          );
        }
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      await markReviewed(tester, confirm: false);
      disconnected = true;
      await tap(tester, find.text('Confirm and save 1 mark'));
      await tap(tester, find.text('Return to official attendance'));
      expect(find.text('Discard unsent selections?'), findsOneWidget);
      final before = adapter.requests.length;
      final epoch = session.suspendProtectedReads();
      await tester.pumpAndSettle();
      expect(find.text('Discard unsent selections?'), findsNothing);
      expect(find.text('Keep selections'), findsNothing);
      expect(find.textContaining('selection has not been sent'), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Check whether saved'), findsNothing);
      await session.resumeProtectedReads(epoch, revalidate: false);
      await tester.pumpAndSettle();
      expect(
        find.text('Attendance selections are no longer available'),
        findsOneWidget,
      );
      expect(find.text('Discard unsent selections?'), findsNothing);
      expect(adapter.requests, hasLength(before));
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'uncertain save clears private choices; late matching proof then reloads current official marks',
    (tester) async {
      var statusesChanged = false;
      var checks = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed) return (503, null);
        if (r.path == _verify) {
          checks++;
          if (checks == 1) return (200, {'receipt': null});
          statusesChanged = true;
          return (200, {'receipt': _receipt(r)});
        }
        if (r.path == projection28 && statusesChanged) {
          return (200, [entry(1, status: 'EXCUSED', revision: 4)]);
        }
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      await markReviewed(tester, confirm: false);
      expect(adapter.requests.where((r) => r.method != 'GET'), isEmpty);
      await tap(tester, find.text('Confirm and save 1 mark'));
      expect(
        find.text('Attendance save could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Synthetic student 001'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      await tap(tester, find.text('Check whether saved'));
      expect(
        find.textContaining('does not prove the original save failed'),
        findsOneWidget,
      );
      await tap(tester, find.text('Check whether saved'));
      expect(
        find.text(
          'Receipt confirmed for 1 attendance mark in the submitted batch.',
        ),
        findsOneWidget,
      );
      expect(find.text('Attendance: Excused'), findsOneWidget);
      expect(find.text('Attendance: Present'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed, _verify, _verify],
      );
    },
  );

  for (final (rotateFirst, settleEarly) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'raw suspension after reviewed PUT detaches without usable receipt locator (rotate first: $rotateFirst, settle before tick: $settleEarly)',
      (tester) async {
        final wire = Completer<(int, Object?)>();
        final adapter = DirectoryAdapter((r) {
          if (r.path == _reviewed && r.method == 'PUT') return wire.future;
          return _standard(r);
        });
        await openOfficial(tester, adapter);
        await markReviewed(tester, confirm: false);
        await tap(tester, find.text('Confirm and save 1 mark'), settle: false);
        for (
          var i = 0;
          i < 25 && adapter.requests.last.path != _reviewed;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        final write = adapter.requests.last;
        expect((write.method, write.path), ('PUT', _reviewed));
        final before = adapter.requests.length;
        if (rotateFirst) {
          final generation = session.generation;
          final old = await session.access();
          await session.access(rejected: old);
          expect(session.generation, generation);
          expect(session.isCurrentBearer(old), isFalse);
          await tester.pump();
          expect(write.cancelToken?.isCancelled, isFalse);
          expect(adapter.requests, hasLength(before));
        }
        final epoch = session.suspendProtectedReads();

        void expectUnknown() {
          expect(
            find.text('Attendance save outcome unavailable'),
            findsOneWidget,
          );
          expect(
            find.textContaining('may have reached the school'),
            findsOneWidget,
          );
          expect(
            find.textContaining('Current marks do not prove'),
            findsOneWidget,
          );
          expect(find.text('Synthetic student 001'), findsNothing);
          expect(find.byType(ChoiceChip), findsNothing);
          expect(find.text('Check whether saved'), findsNothing);
          expect(find.textContaining('Receipt confirmed'), findsNothing);
          expect(find.textContaining('Nothing was saved'), findsNothing);
          expect(find.text('Discard unsent selections?'), findsNothing);
        }

        if (settleEarly) {
          // No fake time advances after the raw epoch changes. The held PUT
          // settles before the next periodic tick, after raw resume.
          expect(write.cancelToken?.isCancelled, isFalse);
          await session.resumeProtectedReads(epoch, revalidate: false);
          wire.complete((503, null));
          for (var i = 0; i < 5; i++) {
            await tester.pump();
          }
          expectUnknown();
          expect(adapter.requests, hasLength(before));
        } else {
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pumpAndSettle();
          expectUnknown();
          expect(write.cancelToken?.isCancelled, isFalse);
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          await tap(tester, find.text('Return to official attendance'));
          expectUnknown();
          expect(adapter.requests, hasLength(before));
          expect(write.cancelToken?.isCancelled, isFalse);
          // Even a late error cannot create a receipt locator for a changed
          // protected epoch or make the former write eligible for a resend.
          wire.complete((503, null));
          await tester.pumpAndSettle();
          expectUnknown();
          expect(adapter.requests, hasLength(before));
          await session.resumeProtectedReads(epoch, revalidate: false);
          await tester.pumpAndSettle();
          expectUnknown();
          expect(adapter.requests, hasLength(before));
        }
        await tap(tester, find.text('Return to official attendance'));
        expect(
          adapter.requests.skip(before).map((r) => (r.method, r.path)),
          [('GET', myClassesPath), ('GET', projection28)],
        );
        expect(find.text('Check whether saved'), findsNothing);
        expect(find.textContaining('Receipt confirmed'), findsNothing);
        expect(
          adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
          [_reviewed],
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'reviewed receipt survives both Back controls and an unconfirmed exit',
    (tester) async {
      final wire = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed && r.method == 'PUT') return wire.future;
        if (r.path == _verify && r.method == 'POST') {
          return (200, {'receipt': null});
        }
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      final originalOfficial = adapter.requests
          .where((r) => r.path == projection28)
          .single;
      await markReviewed(tester, confirm: false);
      await tap(tester, find.text('Confirm and save 1 mark'), settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _reviewed; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final save = adapter.requests.last;
      expect((save.method, save.path), ('PUT', _reviewed));

      final beforeBack = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      expect(save.cancelToken?.isCancelled, isFalse);
      expect(adapter.requests, hasLength(beforeBack));

      // Bearer rotation scrubs draft presentation but must never cancel an
      // already dispatched write or reinterpret the result as unsent.
      final generation = session.generation;
      final old = await session.access();
      await session.access(rejected: old);
      expect(session.generation, generation);
      expect(session.isCurrentBearer(old), isFalse);
      await tester.pump();
      expect(save.cancelToken?.isCancelled, isFalse);
      expect(adapter.requests, hasLength(beforeBack));

      wire.complete((503, null));
      await tester.pumpAndSettle();
      expect(
        find.text('Attendance save could not be confirmed'),
        findsOneWidget,
      );
      final beforeSystemBack = adapter.requests.length;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(beforeSystemBack));
      expect(find.text('Check whether saved'), findsOneWidget);
      expect(find.text('Discard unsent selections?'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);

      await tap(tester, find.text('Check whether saved'));
      expect(
        find.textContaining('does not prove the original save failed'),
        findsOneWidget,
      );
      final verify = adapter.requests.last;
      expect((verify.method, verify.path), ('POST', _verify));
      expect(verify.data, save.data);

      final beforeExit = adapter.requests.length;
      final opener = find.text('Return to official attendance');
      await tester.scrollUntilVisible(
        opener.hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      final openerFocus = Focus.of(tester.element(opener));
      openerFocus.requestFocus();
      await tester.pump();
      expect(openerFocus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.text('Close this attendance receipt check?'),
        findsOneWidget,
      );
      expect(find.text('Check whether saved'), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);
      final destructive = find.text('Close receipt check and return');
      expect(
        Focus.of(tester.element(destructive)).hasPrimaryFocus,
        isFalse,
      );
      expect(adapter.requests, hasLength(beforeExit));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Check whether saved'), findsOneWidget);
      expect(
        find.textContaining('does not prove the original save failed'),
        findsOneWidget,
      );
      expect(adapter.requests, hasLength(beforeExit));

      await tap(tester, find.text('Return to official attendance'));
      await tap(tester, find.text('Keep receipt check'));
      expect(find.text('Check whether saved'), findsOneWidget);
      expect(adapter.requests, hasLength(beforeExit));
      await tap(tester, find.text('Return to official attendance'));
      await tap(tester, find.text('Close receipt check and return'));
      final refreshed = adapter.requests.skip(beforeExit).toList();
      expect(refreshed.map((r) => (r.method, r.path)), [
        ('GET', myClassesPath),
        ('GET', projection28),
      ]);
      expect(refreshed.first.queryParameters, isEmpty);
      expect(refreshed.last.queryParameters, originalOfficial.queryParameters);
      expect(refreshed.every((r) => r.data == null), isTrue);
      expect(find.text('Check whether saved'), findsNothing);
      expect(find.text('Attendance save could not be confirmed'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed, _verify],
      );
    },
  );

  testWidgets(
    'receipt 401 preserves uncertainty and only offers explicit sign-out',
    (tester) async {
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed && r.method == 'PUT') return (503, null);
        if (r.path == _verify && r.method == 'POST') return (401, null);
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      await markReviewed(tester);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed],
      );
      await tap(tester, find.text('Check whether saved'));

      final rejected = adapter.requests.last;
      expect((rejected.method, rejected.path), ('POST', _verify));
      final requests = adapter.requests.toList();
      expect(session.phase, SessionPhase.signedIn);
      expect(
        find.text('Attendance save could not be confirmed'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'The batch may have reached the school. Your session is no longer accepted.',
        ),
        findsOneWidget,
      );
      expect(find.text('Check whether saved'), findsNothing);
      expect(find.text('Return to official attendance'), findsNothing);
      expect(find.textContaining('Confirm and save'), findsNothing);
      expect(find.text('Synthetic student 001'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);

      // The workspace AppBar Back normally refreshes official marks.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        find.text('Attendance save could not be confirmed'),
        findsOneWidget,
      );
      expect(adapter.requests, requests);

      await tap(tester, find.text('Sign out'));
      expect(session.phase, SessionPhase.signedOut);
      expect(find.text('Sign in to your workspace'), findsOneWidget);
      expect(find.text('Attendance save could not be confirmed'), findsNothing);
      expect(adapter.requests, requests);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed, _verify],
      );
    },
  );

  testWidgets(
    'receipt valid but current rows unavailable; same school role denial then clears receipt',
    (tester) async {
      var committed = false;
      var revoked = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed) committed = true;
        if (r.path == projection28 && committed) return (503, null);
        if (r.path == myClassesPath && revoked) {
          return (
            200,
            [
              {...firstAssignment, 'canMarkAttendance': false},
            ],
          );
        }
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      await markReviewed(tester);
      expect(
        find.text(
          'Receipt confirmed for the submitted batch. Current attendance could not be refreshed.',
        ),
        findsOneWidget,
      );
      expect(find.text('Synthetic student 001'), findsNothing);
      revoked = true;
      await tap(tester, find.text('Try again'));
      expect(
        find.text('Attendance access is no longer available.'),
        findsOneWidget,
      );
      expect(find.textContaining('Receipt confirmed'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'PUT'), hasLength(1));
    },
  );

  testWidgets(
    'lock cancels pending verification and no later callback restores confirmation',
    (tester) async {
      final wire = Completer<(int, Object?)>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _reviewed) return (503, null);
        if (r.path == _verify) return wire.future;
        return _standard(r);
      });
      await openOfficial(tester, adapter);
      await markReviewed(tester);
      await tap(tester, find.text('Check whether saved'), settle: false);
      for (var i = 0; i < 25 && adapter.requests.last.path != _verify; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      final old = adapter.requests.last;
      expect(old.path, _verify);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(old.cancelToken?.isCancelled, isTrue);
      wire.complete((200, {'receipt': _receipt(old)}));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.textContaining('Receipt confirmed'), findsNothing);
      expect(find.text('Check whether saved'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed, _verify],
      );
    },
  );
  test(
    'pending proof cannot cross a protected epoch or reverify after capability, closure or policy denial',
    () async {
      var stage = '';
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _reviewed => (503, null),
          _ when r.path == _cap && stage == 'revoked' => (404, null),
          _ when r.path == _baseCap && stage == 'closed' => (
            200,
            {'closed': true, 'requiresApprovalForExisting': false},
          ),
          _ when r.path == _baseCap && stage == 'policy' => (
            200,
            {'closed': false, 'requiresApprovalForExisting': true},
          ),
          _ => _standard(r),
        },
      );
      final (assigned, access) = await enter(adapter);
      final sheet = await directory.reviewedAttendanceSheet(
        school,
        assigned,
        access,
        _date,
        cancel: CancelToken(),
      );
      final plan = directory.sealReviewedAttendance(
        school,
        assigned,
        access,
        sheet,
        {sheet.learners[1]: AttendanceStatus.present},
      )!;
      final pending = await sendUnknown(assigned, plan);
      final denied = failure(DirectoryFailureKind.forbidden);
      for (final scenario in ['revoked', 'closed', 'policy']) {
        stage = scenario;
        await expectLater(
          directory.verifyReviewedAttendance(
            school,
            assigned,
            pending,
            cancel: CancelToken(),
          ),
          denied,
        );
      }
      final requests = adapter.requests.length;
      session.suspendProtectedReads();
      await expectLater(
        directory.verifyReviewedAttendance(
          school,
          assigned,
          pending,
          cancel: CancelToken(),
        ),
        denied,
      );
      expect(adapter.requests, hasLength(requests));
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed],
      );
    },
  );

  testWidgets(
    'lost selected roster scope on verify clears the proof without asserting failure',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _reviewed => (503, null),
          _ when r.path == _verify => (
            404,
            {'message': 'Private student diagnostic'},
          ),
          _ => _standard(r),
        },
      );
      await openOfficial(tester, adapter);
      await markReviewed(tester);
      await tap(tester, find.text('Check whether saved'));
      expect(
        find.text('Attendance save could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Check whether saved'), findsNothing);
      expect(find.textContaining('Nothing was saved'), findsNothing);
      expect(find.textContaining('Private student diagnostic'), findsNothing);
      expect(
        adapter.requests.where((r) => r.method != 'GET').map((r) => r.path),
        [_reviewed, _verify],
      );
    },
  );
}
