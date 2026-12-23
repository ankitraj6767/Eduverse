import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState, Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart' show Scrollable, Offset;
import 'package:material_ui/material_ui.dart' show ListTile, TextField;
import 'package:flutter_test/flutter_test.dart';

import 'workspace_directory_test.dart'
    show DirectoryAdapter, allowedSchool, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const membershipPath = '/api/v1/me/schools';
const casesPath = '/api/v1/schools/$schoolId/admission-cases';
const firstCaseId = 'ba011fe8-75a3-4fd1-8ab1-000000000001';
const secondCaseId = 'ba011fe8-75a3-4fd1-8ab1-000000000002';
const firstCasePath = '$casesPath/$firstCaseId';
const secondCasePath = '$casesPath/$secondCaseId';
const historyPath = '$firstCasePath/history';
const pipelineId = 'c33f0baa-5d2d-4430-861a-e864231b1a95';
const pipelinePath =
    '/api/v1/schools/$schoolId/admission-pipelines/$pipelineId';
const pipeline = {
  'id': pipelineId,
  'stages': [
    {'key': 'evidence', 'label': 'Documents requested'},
    {'key': 'committee', 'label': 'Panel review'},
    {'key': 'offer', 'label': 'Offer issued'},
  ],
};
final admissionsMember = {
  ...allowedSchool,
  'permissions': ['admissions.read'],
};

const enrollmentPath = '$firstCasePath/enrollment';
const syntheticStudentId = '4fa13c69-86ba-4d87-b013-5892d5f2161f';
const syntheticStudentNumber = 'SYN-42';
const recordedPlacementsPath =
    '/api/v1/schools/$schoolId/students/$syntheticStudentId/placements';
const _noStore = 'no-cache, no-store, max-age=0, must-revalidate';
class _PrivateAdmissionProgressAdapter extends DirectoryAdapter {
  _PrivateAdmissionProgressAdapter(super.reply);

  bool publicMembership = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    if (options.path == membershipPath) {
      response.headers['cache-control'] = [
        publicMembership ? 'public, no-store' : _noStore,
      ];
    }
    return response;
  }
}

const _bonafidePath =
    '/api/v1/schools/$schoolId/students/$syntheticStudentId/certificates';
const _bonafideCapabilitiesPath = '$_bonafidePath/capabilities';

const _invoiceId = '282cc0ea-f492-4dca-9a54-12998bdd2001';
const _invoicePlan = '282cc0ea-f492-4dca-9a54-12998bdd2002';
const _invoiceOther = '282cc0ea-f492-4dca-9a54-12998bdd2003';
const _invoiceRoot = '/api/v1/schools/$schoolId/fee-invoices';
const _invoiceLocator = '$_invoiceRoot/issued/reference-lookup';
const _invoicePath = '$_invoiceRoot/$_invoiceId';
const _invoiceReference = 'FEE-ABCDEF1234567890ABCDEF1234567890';
const _invoiceIssue = '2026-11-25T12:00:00.123456+05:30';
const _invoiceLineLabel = 'PRIVATE-SYNTHETIC-LINE';
const _invoiceSummary = {
  'id': _invoiceId,
  'planId': _invoicePlan,
  'studentId': syntheticStudentId,
  'reference': _invoiceReference,
  'currency': 'INR',
  'state': 'ISSUED',
  'createdAt': '2026-11-25T12:00:00+05:30',
  'issuedAt': _invoiceIssue,
  'revision': 2,
  'currencyMinorDigits': 2,
};
Map<String, Object?> _invoiceDetail([
  Map<String, Object?> overrides = const {},
]) => {
  'invoice': {..._invoiceSummary, ...overrides},
  'lines': [
    {'label': _invoiceLineLabel, 'amountMinor': 9903939, 'dueOn': '2027-03-01'},
  ],
  'totalMinor': 9903939,
};

String _bonafideId(int index) =>
    '857f0dd5-fc9b-46bc-9f6a-${index.toString().padLeft(12, '0')}';

Map<String, Object?> _bonafideRow(int index, String state) => {
  'id': _bonafideId(index),
  'reference': 'BC-$index',
  'kind': 'BONAFIDE',
  'schoolLabel': 'Historic School',
  'studentLabel': 'Historic synthetic learner',
  'academicYearLabel': 'Historic 2030',
  'classLabel': 'Private captured class',
  'section': 'Private captured section',
  'capturedOn': '2030-12-01',
  'issuedOn': state == 'RELEASED' || state == 'WITHDRAWN' ? '2030-12-02' : null,
  'state': state,
  'revision': 2,
};

Map<String, Object?> _bonafideCapabilities({bool review = true}) => {
  'canDraft': false,
  'canReview': review,
  'canPublish': false,
  'schoolToday': '2030-12-01',
  'schoolLabel': 'Different current school label',
  'studentLabel': 'Different current learner label',
  'eligibleYears': <Object>[],
};

Map<String, Object?> _recordedPlacement(int i) => {
  'yearId': '9390b2dc-021c-4e80-8070-00000000000$i',
  'yearLabel': i == 2 ? 'Second school year' : 'First school year',
  'startsOn': i == 2 ? '2030-08-17' : '2029-08-18',
  'endsOn': i == 2 ? '2031-06-30' : '2030-06-30',
  'classId': 'bb011fe8-75a3-4fd1-8ab1-00000000000$i',
  'classLabel': i == 2 ? 'Grade Blue' : 'Grade Green',
  'section': i == 2 ? 'West' : 'East',
};

String _placementDetailsPath(int i) {
  final row = _recordedPlacement(i);
  return '/api/v1/schools/$schoolId/academic-years/${row['yearId']}'
      '/classes/${row['classId']}/students/$syntheticStudentId/placement-provenance';
}

const _secondPlacementInstant = '2030-08-17T19:17:00.123456789+05:45';
const _firstPlacementInstant = '2029-08-18T19:17:00+05:45';
const _outgoingPromotion = '2031-03-19T13:45:00+05:45';

Map<String, Object?> _admissionPlacementDetails(int i) {
  final row = _recordedPlacement(i);
  return {
    'schoolToday': '2031-04-15',
    'timezone': 'Asia/Kathmandu',
    'academicYearStartsOn': row['startsOn'],
    'academicYearEndsOn': row['endsOn'],
    'placementRecordedAt': i == 2
        ? _secondPlacementInstant
        : _firstPlacementInstant,
    'outgoingPromotionRecordedAt': i == 2 ? null : _outgoingPromotion,
  };
}

ResponseBody _placementResponse(
  Object? data, {
  int code = 200,
  bool private = true,
  bool ranged = false,
  String type = 'application/json',
  String? raw,
}) => ResponseBody.fromString(
  raw ?? jsonEncode(data),
  code,
  headers: {
    'content-type': [type],
    if (private) 'cache-control': [_noStore],
    if (ranged) 'content-range': ['bytes 0-99/100'],
  },
);

class _EnrollmentWidgetAdapter extends DirectoryAdapter {
  _EnrollmentWidgetAdapter({
    this.students = true,
    this.academics = false,
    this.certificates = false,
    this.invoiceRead = false,
    this.placementDetails = false,
  }) : super((_) => (404, null));

  final bool students;
  final bool academics;
  final bool certificates;
  final bool invoiceRead;
  bool invoiceReadCurrent = true;
  int invoiceReads = 0;
  FutureOr<ResponseBody> Function()? invoiceReply;
  final bool placementDetails;
  bool placementDetailsAvailable = true;
  FutureOr<ResponseBody> Function(RequestOptions)? placementDetailsReply;
  bool academicsAvailable = true;
  bool certificatesAvailable = true;
  bool certificateCapability = true;
  FutureOr<ResponseBody> Function(RequestOptions)? bonafideReply;
  bool? Function()? hasCurrentAcademics;
  Map<String, Object?> Function()? currentCase;
  FutureOr<(int, Object?)> Function()? enrollmentReply;
  FutureOr<ResponseBody> Function()? placementReply;

  Future<(int, Object?)> _readEnrollment() async {
    final reply = enrollmentReply;
    return reply == null ? (200, _enrollmentReceipt) : await reply();
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(r);
    if (r.path == _invoiceLocator && r.method == 'POST') {
      return _placementResponse({
        'id': _invoiceId,
        'planId': _invoicePlan,
        'issuedAt': '2026-11-25T06:30:00.123456Z',
      });
    }
    if (r.path == _invoicePath && r.method == 'GET') {
      invoiceReads++;
      return invoiceReply == null
          ? _placementResponse(_invoiceDetail())
          : await invoiceReply!();
    }
    if (r.path == _bonafideCapabilitiesPath) {
      return _placementResponse(
        _bonafideCapabilities(review: certificateCapability),
      );
    }
    if (r.path == _bonafidePath) {
      final reply = bonafideReply;
      return reply == null
          ? _placementResponse([
              _bonafideRow(1, 'DRAFT'),
              _bonafideRow(2, 'APPROVED'),
              _bonafideRow(3, 'RELEASED'),
              _bonafideRow(4, 'WITHDRAWN'),
            ])
          : await reply(r);
    }
    if (r.path == recordedPlacementsPath) {
      final reply = placementReply;
      return reply == null
          ? _placementResponse([_recordedPlacement(2), _recordedPlacement(1)])
          : await reply();
    }

    for (final year in [1, 2]) {
      if (r.path == _placementDetailsPath(year)) {
        final reply = placementDetailsReply;
        return reply == null
            ? _placementResponse(_admissionPlacementDetails(year))
            : await reply(r);
      }
    }
    final (code, body) = switch (r.path) {
      membershipPath => (
        200,
        [
          {
            ...admissionsMember,
            'permissions': [
              'admissions.read',
              if (invoiceRead && invoiceReadCurrent) 'fees.read',
              if (students) 'students.read',
              if (certificates && certificatesAvailable) 'certificates.review',
              if (academics &&
                  (hasCurrentAcademics?.call() ?? academicsAvailable))
                'academics.read',
              if (placementDetails && placementDetailsAvailable) ...[
                'academics.manage',
                'placement_provenance.read',
              ],
            ],
          },
        ],
      ),
      casesPath => (200, [caseAt(1, decided: true, revision: 1), caseAt(2)]),
      // The exact selected revision comes from the visible coherent detail
      // (revision 2), not the earlier case list (revision 1).
      firstCasePath => (
        200,
        currentCase?.call() ?? caseAt(1, decided: true, revision: 2),
      ),
      secondCasePath => (200, caseAt(2)),
      pipelinePath => (200, pipeline),
      historyPath => (200, [event(0), event(1), event(2)]),
      '$secondCasePath/history' => (200, [event(0)]),
      enrollmentPath => await _readEnrollment(),
      _ => (404, null),
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      code,
      headers: {
        'content-type': ['application/json'],
        'cache-control': [_noStore],
      },
    );
  }
}

const _enrollmentReceipt = {
  'caseId': firstCaseId,
  'studentId': syntheticStudentId,
  'studentNumber': syntheticStudentNumber,
  'enrolledAt': '2026-11-25T10:15:00+05:30',
};

Map<String, Object?> caseAt(int i, {bool decided = false, int revision = 0}) =>
    {
      'id': 'ba011fe8-75a3-4fd1-8ab1-${i.toString().padLeft(12, '0')}',
      'pipelineId': pipelineId,
      'reference': 'CASE-$i',
      'applicantName': 'Synthetic applicant $i',
      'stageKey': decided ? 'offer' : 'evidence',
      'stageLabel': decided ? 'Offer issued' : 'Documents requested',
      'outcome': decided ? 'ADMITTED' : 'OPEN',
      'revision': revision,
    };

Map<String, Object?> event(int i) => {
  'revision': i,
  'previousStage': i == 0
      ? null
      : i == 1
      ? 'evidence'
      : 'committee',
  'nextStage': i == 0
      ? 'evidence'
      : i == 1
      ? 'committee'
      : 'offer',
  'occurredAt': '2028-02-29T09:10:12.123456+05:30',
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(admissionsMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
  }

  Future<void> openSchool(WidgetTester tester, DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await signIn();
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
  }

  Future<void> openCases(WidgetTester tester, DirectoryAdapter adapter) async {
    await openSchool(tester, adapter);
    final button = find.text('Admissions cases');
    await tester.scrollUntilVisible(button, 140,
      scrollable: find.byType(Scrollable).first);
    final tile = find.ancestor(of: button, matching: find.byType(ListTile));
    expect(tile, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(tile.hitTestable(), findsOneWidget);
    await tester.tap(tile.hitTestable());
    await tester.pumpAndSettle();
  }

  test(
    'GET list, detail, configured history labels and exact UUID/revision cursors',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          casesPath =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, (i) => caseAt(i + 1)))
                : (200, [caseAt(51)]),
          firstCasePath => (200, caseAt(1, decided: true, revision: 52)),
          pipelinePath => (200, pipeline),
          historyPath =>
            r.queryParameters['after'] == null
                ? (200, List.generate(50, event))
                : (200, [event(50)]),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = await directory.admissionCases(school);
      final second = await directory.admissionCases(school, after: first.next);
      expect(second.cases.single.reference, 'CASE-51');
      expect(second.next, isNull);
      final link = first.cases.first.link;
      final details = await directory.readAdmissionCase(school, link);
      expect(details.outcome, AdmissionOutcome.admitted);
      expect(details.stageLabel, 'Offer issued');
      final labels = await directory.admissionStageLabels(school, link);
      expect(labels['committee'], 'Panel review');
      final history = await directory.admissionHistory(school, link);
      expect(history.records.first.previousStage, isNull);
      expect(
        history.records.first.occurredAt.toUtc(),
        DateTime.utc(2028, 2, 29, 3, 40, 12, 123, 456),
      );
      final more = await directory.admissionHistory(
        school,
        link,
        after: history.next,
      );
      expect(more.records.single.nextStage, 'offer');
      expect(more.next, isNull);
      expect(adapter.requests.map((r) => r.path), [
        casesPath,
        casesPath,
        firstCasePath,
        pipelinePath,
        historyPath,
        historyPath,
      ]);
      expect(adapter.requests[1].queryParameters, {
        'limit': 50,
        'after': caseAt(50)['id'],
      });
      expect(adapter.requests.last.queryParameters, {'limit': 50, 'after': 49});
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.data, isNull);
      }
    },
  );

  test(
    'checks read permission, school, case and privacy epoch before traffic',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          casesPath => (200, List.generate(50, (i) => caseAt(i + 1))),
          historyPath => (200, List.generate(50, event)),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      await expectLater(
        directory.admissionCases(SchoolMembership.fromJson(allowedSchool)),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, isEmpty);
      final page = await directory.admissionCases(school);
      final otherSchool = SchoolMembership.fromJson({
        ...admissionsMember,
        'id': '31d6ac26-acfc-44f0-9121-90aa09241b11',
      });
      final first = page.cases.first.link;
      final second = page.cases[1].link;
      await expectLater(
        directory.readAdmissionCase(otherSchool, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.admissionCases(otherSchool, after: page.next),
        failure(DirectoryFailureKind.forbidden),
      );
      final history = await directory.admissionHistory(school, first);
      await expectLater(
        directory.admissionHistory(school, second, after: history.next),
        failure(DirectoryFailureKind.forbidden),
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(
        directory.readAdmissionCase(school, first),
        failure(DirectoryFailureKind.forbidden),
      );
      await expectLater(
        directory.admissionCases(school, after: page.next),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  test(
    'invalid case, pipeline, history scope and event timestamps fail closed',
    () async {
      var detail = caseAt(2, revision: 5);
      Map<String, Object?> labels = {...pipeline, 'id': firstCaseId};
      List<Map<String, Object?>> history = [event(0)];
      dio.httpClientAdapter = DirectoryAdapter(
        (r) => switch (r.path) {
          casesPath => (200, [caseAt(1, revision: 4)]),
          firstCasePath => (200, detail),
          pipelinePath => (200, labels),
          historyPath => (200, history),
          _ => (404, null),
        },
      );
      await signIn();
      final link = (await directory.admissionCases(school)).cases.single.link;
      await expectLater(
        directory.readAdmissionCase(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      detail = caseAt(1, revision: 3);
      await expectLater(
        directory.readAdmissionCase(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      await expectLater(
        directory.admissionStageLabels(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      labels = {
        ...pipeline,
        'stages': [
          {'key': 'evidence', 'label': 'A'},
          {'key': 'evidence', 'label': 'B'},
        ],
      };
      await expectLater(
        directory.admissionStageLabels(school, link),
        failure(DirectoryFailureKind.invalidResponse),
      );
      for (final rows in [
        [
          {...event(0), 'occurredAt': '2028-02-30T09:00:00Z'},
        ],
        [
          {...event(0), 'occurredAt': '2028-02-29T09:00:00'},
        ],
        [
          {...event(1), 'previousStage': null},
        ],
        [event(1), event(0)],
      ]) {
        history = rows;
        await expectLater(
          directory.admissionHistory(school, link),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'admission progress makes a bounded coherent read for one exact case',
    () async {
      var detail = caseAt(1, decided: true, revision: 2);
      var history = [event(0), event(1), event(2)];
      final adapter = _PrivateAdmissionProgressAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [admissionsMember]),
          casesPath => (200, [caseAt(1)]),
          firstCasePath => (200, detail),
          pipelinePath => (200, pipeline),
          historyPath => (200, history),
          _ => (404, null),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final selection = (await directory.admissionCases(
        school,
      )).cases.single.link;
      Future<AdmissionProgressPage> progress() =>
          directory.admissionProgress(school, selection, cancel: CancelToken());
      expect((await progress()).$1.stageLabel, 'Offer issued');

      detail = {...detail, 'stageLabel': 'Other configured label'};
      await expectLater(
        progress(),
        failure(DirectoryFailureKind.invalidResponse),
      );
      detail = caseAt(1, decided: true, revision: 2);
      history = [
        event(0),
        event(1),
        {...event(2), 'nextStage': 'evidence'},
      ];
      await expectLater(
        progress(),
        failure(DirectoryFailureKind.invalidResponse),
      );
      history = [event(0), event(1), event(2), event(3)];
      await expectLater(
        progress(),
        failure(DirectoryFailureKind.invalidResponse),
      );

      history = [event(0), event(1)];
      expect((await progress()).$3.records, hasLength(2));
      expect(adapter.requests.skip(1).map((r) => r.path), [
        for (var i = 0; i < 5; i++) ...[
          firstCasePath,
          pipelinePath,
          historyPath,
          if (i == 0 || i == 4) membershipPath,
        ],
      ]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final lockAccess in [false, true]) {
    test(
      'a retired case history never opens final proof (lock: $lockAccess)',
      () async {
        final historyStarted = Completer<void>();
        final history = Completer<(int, Object?)>();
        final adapter = _PrivateAdmissionProgressAdapter((r) {
          if (r.path == historyPath) {
            historyStarted.complete();
            return history.future;
          }
          return switch (r.path) {
            membershipPath => (200, [admissionsMember]),
            casesPath => (200, [caseAt(1)]),
            firstCasePath => (200, caseAt(1, decided: true, revision: 2)),
            pipelinePath => (200, pipeline),
            _ => (404, null),
          };
        });
        dio.httpClientAdapter = adapter;
        await signIn();
        final selection = (await directory.admissionCases(
          school,
        )).cases.single.link;
        final before = adapter.requests.length;
        final cancel = CancelToken();
        final read = directory.admissionProgress(
          school,
          selection,
          cancel: cancel,
        );
        final observed = expectLater(
          read,
          failure(
            lockAccess
                ? DirectoryFailureKind.signInRequired
                : DirectoryFailureKind.unavailable,
          ),
        );

        await historyStarted.future;
        if (lockAccess) {
          session.suspendProtectedReads();
        } else {
          cancel.cancel();
        }
        history.complete((200, [event(0), event(1), event(2)]));
        await observed;
        final calls = adapter.requests.skip(before).toList();
        expect(calls.map((r) => r.path), [
          firstCasePath,
          pipelinePath,
          historyPath,
        ]);
        expect(calls.last.queryParameters, {'limit': 50});
        expect(calls.every((r) => r.method == 'GET' && r.data == null), isTrue);
      },
    );
  }

  testWidgets('staff without admissions.read do not see an admissions entry', (
    tester,
  ) async {
    final adapter = DirectoryAdapter(
      (r) => r.path == membershipPath ? (200, [allowedSchool]) : (404, null),
    );
    await openSchool(tester, adapter);
    await tester.drag(find.byType(Scrollable), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('Admissions cases'), findsNothing);
    expect(adapter.requests.single.path, membershipPath);
  });

  testWidgets(
    'case detail shows configured history and decision without enrollment claims or write actions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = _PrivateAdmissionProgressAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [admissionsMember]),
          casesPath => (200, [caseAt(1)]),
          firstCasePath => (200, caseAt(1, decided: true, revision: 2)),
          pipelinePath => (200, pipeline),
          historyPath => (200, [event(0), event(1), event(2)]),
          _ => (404, null),
        },
      );
      await openCases(tester, adapter);
      expect(find.text('Decision: Not decided'), findsOneWidget);
      await tester.tap(find.text('Synthetic applicant 1'));
      await tester.pumpAndSettle();
      expect(find.text('Reference: CASE-1'), findsOneWidget);
      expect(find.text('Stage: Offer issued'), findsOneWidget);
      expect(find.text('Decision: Admitted'), findsOneWidget);
      expect(
        find.text('An admission decision is not an enrollment confirmation.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('From Panel review to Offer issued'),
        140,
      );
      expect(find.text('From Panel review to Offer issued'), findsOneWidget);
      expect(find.text(firstCaseId), findsNothing);
      expect(find.text('Enroll student'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'changing cases cancels late requests; revoked detail hides applicant data',
    (tester) async {
      final old = Completer<(int, Object?)>();
      var denied = false;
      final adapter = _PrivateAdmissionProgressAdapter(
        (r) => switch (r.path) {
          membershipPath => (200, [admissionsMember]),
          casesPath => (200, [caseAt(1), caseAt(2)]),
          firstCasePath => old.future,
          secondCasePath => denied ? (403, null) : (200, caseAt(2)),
          pipelinePath => (200, pipeline),
          '$secondCasePath/history' => (200, [event(0)]),
          _ => (404, null),
        },
      );
      await openCases(tester, adapter);
      await tester.tap(find.text('Synthetic applicant 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final oldRequest = adapter.requests.last;
      expect(oldRequest.path, firstCasePath);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(oldRequest.cancelToken?.isCancelled, isTrue);
      await tester.tap(find.text('Synthetic applicant 2'));
      await tester.pumpAndSettle();
      expect(find.text('Stage history'), findsOneWidget);
      old.complete((200, caseAt(1, decided: true)));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic applicant 1'), findsNothing);
      denied = true;
      await tester.tap(find.text('Refresh case'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Synthetic applicant 2'), findsNothing);
    },
  );

  for (final cacheable in [false, true]) {
    testWidgets(
      'late admission history requires current private case access (cacheable: $cacheable)',
      (tester) async {
        final pending = Completer<(int, Object?)>();
        var lost = false;
        final adapter = _PrivateAdmissionProgressAdapter(
          (r) => switch (r.path) {
            membershipPath => (
              200,
              lost
                  ? [
                      allowedSchool,
                      {
                        ...admissionsMember,
                        'id': '9274728f-226c-4182-945e-71ab02178597',
                        'slug': 'other-synthetic-school',
                        'displayName': 'Different school',
                      },
                    ]
                  : [admissionsMember],
            ),
            casesPath => (200, [caseAt(1)]),
            firstCasePath => (200, caseAt(1, decided: true, revision: 2)),
            pipelinePath => (200, pipeline),
            historyPath => pending.future,
            _ => (404, null),
          },
        );
        await openCases(tester, adapter);
        final before = adapter.requests.length;
        await tester.tap(find.text('Synthetic applicant 1'));
        for (var i = 0; i < 25 && adapter.requests.length < before + 3; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(adapter.requests.skip(before).map((r) => r.path), [
          firstCasePath,
          pipelinePath,
          historyPath,
        ]);
        expect(find.text('Reference: CASE-1'), findsNothing);
        expect(find.text('Stage: Offer issued'), findsNothing);

        lost = !cacheable;
        adapter.publicMembership = cacheable;
        pending.complete((200, [event(0), event(1), event(2)]));
        await tester.pumpAndSettle();
        expect(
          find.text(
            cacheable
                ? 'Admission case could not be loaded'
                : 'Access no longer available',
          ),
          findsOneWidget,
        );
        expect(find.text('Synthetic applicant 1'), findsNothing);
        expect(find.text('Reference: CASE-1'), findsNothing);
        expect(find.text('Decision: Admitted'), findsNothing);
        expect(find.text('Stage history'), findsNothing);
        final reads = adapter.requests.skip(before).toList();
        expect(reads.map((r) => r.path), [
          firstCasePath,
          pipelinePath,
          historyPath,
          membershipPath,
        ]);
        expect(reads.last.queryParameters, isEmpty);
        expect(reads.last.headers['Accept'], 'application/json');
        expect(reads.last.headers['Cache-Control'], 'no-store');
        expect(reads.last.followRedirects, isFalse);
        expect(reads.every((r) => r.method == 'GET' && r.data == null), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  const checkEnrollment = 'Check recorded enrollment';
  const confirmed = 'Recorded enrollment confirmed.';
  const failed = 'Recorded enrollment could not be verified.';

  Future<void> openAdmitted(
    WidgetTester tester,
    _EnrollmentWidgetAdapter adapter,
  ) async {
    await openCases(tester, adapter);
    await tester.tap(find.text('Synthetic applicant 1'));
    await tester.pumpAndSettle();
  }

  testWidgets('staff explicitly check the exact current enrollment status', (
    tester,
  ) async {
    final adapter = _EnrollmentWidgetAdapter();
    await openAdmitted(tester, adapter);
    expect(find.text('Decision: Admitted'), findsOneWidget);
    expect(find.text(confirmed), findsNothing);
    expect(adapter.requests.where((r) => r.path == enrollmentPath), isEmpty);

    final requestStart = adapter.requests.length;
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();

    expect(find.text(confirmed), findsOneWidget);
    expect(find.textContaining(syntheticStudentId), findsNothing);
    expect(find.textContaining(syntheticStudentNumber), findsNothing);
    expect(find.text('Enroll student'), findsNothing);
    final reads = adapter.requests.skip(requestStart).toList();
    expect(reads.map((r) => r.path), [
      firstCasePath,
      enrollmentPath,
      firstCasePath,
      membershipPath,
    ]);
    expect(reads.every((r) => r.method == 'GET' && r.data == null), isTrue);

    await tester.tap(find.text('Refresh case'));
    await tester.pumpAndSettle();
    expect(find.text(confirmed), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == enrollmentPath),
      hasLength(1),
    );
  });

  testWidgets('admissions-only staff cannot ask for recorded enrollment', (
    tester,
  ) async {
    final adapter = _EnrollmentWidgetAdapter(students: false);
    await openAdmitted(tester, adapter);
    expect(find.text('Decision: Admitted'), findsOneWidget);
    expect(find.text(checkEnrollment), findsNothing);
    expect(find.text(confirmed), findsNothing);
    expect(adapter.requests.where((r) => r.path == enrollmentPath), isEmpty);
  });

  testWidgets('denial clears previous confirmation without replacing case', (
    tester,
  ) async {
    final adapter = _EnrollmentWidgetAdapter();
    await openAdmitted(tester, adapter);
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();
    expect(find.text(confirmed), findsOneWidget);

    final response = Completer<(int, Object?)>();
    adapter.enrollmentReply = () => response.future;
    final start = adapter.requests.length;
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();
    expect(find.text(confirmed), findsNothing);
    expect(find.text('Checking recorded enrollment…'), findsOneWidget);
    response.complete((403, null));
    await tester.pumpAndSettle();

    expect(find.text(failed), findsOneWidget);
    expect(find.text(confirmed), findsNothing);
    expect(find.text('Decision: Admitted'), findsOneWidget);
    expect(adapter.requests.skip(start).map((r) => r.path), [
      firstCasePath,
      enrollmentPath,
    ]);
  });

  testWidgets('moving to a different case discards the delayed confirmation', (
    tester,
  ) async {
    final response = Completer<(int, Object?)>();
    final adapter = _EnrollmentWidgetAdapter()
      ..enrollmentReply = () => response.future;
    await openAdmitted(tester, adapter);
    await tester.tap(find.text(checkEnrollment));
    await tester.pumpAndSettle();
    final previous = adapter.requests.last;
    expect(previous.path, enrollmentPath);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(previous.cancelToken?.isCancelled, isTrue);
    await tester.tap(find.text('Synthetic applicant 2'));
    await tester.pumpAndSettle();
    response.complete((200, _enrollmentReceipt));
    await tester.pumpAndSettle();

    expect(find.text('Reference: CASE-2'), findsOneWidget);
    expect(find.text('Reference: CASE-1'), findsNothing);
    expect(find.text(confirmed), findsNothing);
    expect(find.text(failed), findsNothing);
    expect(find.text(checkEnrollment), findsNothing);
    expect(
      adapter.requests.where((r) => r.path == enrollmentPath),
      hasLength(1),
    );
  });

  const placements = 'View recorded placements';
  const placementsUnknown = 'Recorded placements could not be verified.';
  const placementsEmpty =
      'No placement records were returned for this enrolled student.';
  const placementsRetry = 'Try checking recorded placements again';

  Future<void> tapPlacementControl(WidgetTester t, Finder label) async {
    final visible = label.hitTestable();
    if (visible.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        visible,
        110,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(visible, findsOneWidget);
    await t.tap(visible);
    await t.pumpAndSettle();
  }

  Future<void> checkEnrollmentForPlacement(
    WidgetTester t,
    _EnrollmentWidgetAdapter api,
  ) async {
    await openAdmitted(t, api);
    expect(find.text(placements), findsNothing);
    await tapPlacementControl(t, find.text(checkEnrollment));
    expect(find.text(confirmed), findsOneWidget);
    expect(
      api.requests.where((r) => r.path == recordedPlacementsPath),
      isEmpty,
    );
  }

  Future<void> readPlacements(
    WidgetTester t, [
    String label = placements,
  ]) async {
    final button = find.text(label);
    expect(
      button,
      findsOneWidget,
      reason: 'The existing exact admissions case must offer "$label".',
    );
    await tapPlacementControl(t, button);
  }

  testWidgets(
    'authorized staff can open only recorded placement history from the verified enrollment',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 680);
      t.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _EnrollmentWidgetAdapter(academics: true);
      await checkEnrollmentForPlacement(t, api);
      final start = api.requests.length;
      // Same immutable instant; display numbers aren't enrollment versions.
      api.enrollmentReply = () => (
        200,
        {
          ..._enrollmentReceipt,
          'studentNumber': 'RENUMBERED-42',
          'enrolledAt': '2026-11-25T04:45:00Z',
        },
      );
      await readPlacements(t);
      expect(find.text('Second school year'), findsOneWidget);
      expect(find.text('First school year'), findsOneWidget);
      expect(find.text('Grade Blue · West'), findsOneWidget);
      expect(find.text('Grade Green · East'), findsOneWidget);
      expect(
        find.text('These records do not identify a current class.'),
        findsOneWidget,
      );
      expect(find.textContaining(syntheticStudentId), findsNothing);
      expect(find.textContaining('RENUMBERED-42'), findsNothing);
      expect(find.text('Enroll student'), findsNothing);
      expect(find.text('Move student'), findsNothing);
      expect(t.takeException(), isNull);
      final reads = api.requests.skip(start).toList();
      expect(reads.map((r) => r.path), [
        membershipPath,
        firstCasePath,
        enrollmentPath,
        recordedPlacementsPath,
        enrollmentPath,
        firstCasePath,
        membershipPath,
      ]);
      expect(
        reads.every(
          (r) =>
              r.method == 'GET' &&
              r.data == null &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      final hide = find.text('Hide recorded placements');
      await tapPlacementControl(t, hide);
      expect(find.text('Second school year'), findsNothing);
      if (find.text('Reference: CASE-1').evaluate().isEmpty) {
        await t.scrollUntilVisible(
          find.text('Reference: CASE-1'),
          -120,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(find.text('Reference: CASE-1'), findsOneWidget);
    },
  );

  testWidgets(
    'losing academics at the enrollment check preserves enrollment without a placement action',
    (t) async {
      final api = _EnrollmentWidgetAdapter(academics: true);
      await openAdmitted(t, api);
      api.academicsAvailable = false;
      await t.tap(find.text(checkEnrollment));
      await t.pumpAndSettle();
      expect(find.text(confirmed), findsOneWidget);
      expect(find.text(placements), findsNothing);
      expect(
        api.requests.where((r) => r.path == recordedPlacementsPath),
        isEmpty,
      );
    },
  );

  testWidgets(
    'changed exact case or learner receipt cannot request placements',
    (t) async {
      final api = _EnrollmentWidgetAdapter(academics: true);
      await checkEnrollmentForPlacement(t, api);
      final start = api.requests.length;
      api.currentCase = () => caseAt(1, decided: true, revision: 3);
      await readPlacements(t);
      expect(find.text(placementsUnknown), findsOneWidget);
      expect(api.requests.skip(start).map((r) => r.path), [
        membershipPath,
        firstCasePath,
      ]);
      api.currentCase = null;
      final start2 = api.requests.length;
      api.enrollmentReply = () => (
        200,
        {
          ..._enrollmentReceipt,
          'studentId': 'ee011fe8-75a3-4fd1-8ab1-000000000001',
        },
      );
      await readPlacements(t, placementsRetry);
      expect(find.text(placementsUnknown), findsOneWidget);
      expect(api.requests.skip(start2).map((r) => r.path), [
        membershipPath,
        firstCasePath,
        enrollmentPath,
      ]);
      expect(find.text(placementsEmpty), findsNothing);
    },
  );

  testWidgets(
    'only a verified empty history is empty, not incomplete cache or ambiguous placement content',
    (t) async {
      final api = _EnrollmentWidgetAdapter(academics: true);
      await checkEnrollmentForPlacement(t, api);
      final valid = [_recordedPlacement(2), _recordedPlacement(1)];
      final controls = [
        _placementResponse([], code: 206),
        _placementResponse([], ranged: true),
        _placementResponse([], private: false),
        _placementResponse([], type: 'text/html'),
        _placementResponse(valid.reversed.toList()),
        _placementResponse([_recordedPlacement(2), _recordedPlacement(2)]),
        _placementResponse([
          {..._recordedPlacement(2), 'extra': 'not part of the record'},
        ]),
        _placementResponse(
          null,
          raw: jsonEncode(
            valid,
          ).replaceFirst('"yearLabel":', r'"yearLabel":"old","yearLabel":'),
        ),
        _placementResponse(null, code: 404),
      ];
      for (var i = 0; i < controls.length; i++) {
        api.placementReply = () => controls[i];
        await readPlacements(t, i == 0 ? placements : placementsRetry);
        expect(
          find.text(placementsUnknown),
          findsOneWidget,
          reason: 'control $i',
        );
        expect(find.text(placementsEmpty), findsNothing);
        expect(find.text('Second school year'), findsNothing);
      }
      api.placementReply = () => _placementResponse([]);
      await readPlacements(t, placementsRetry);
      expect(find.text(placementsEmpty), findsOneWidget);
      expect(find.text(placementsUnknown), findsNothing);
      expect(api.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets(
    'final receipt and membership reproof hide private placement rows when scope changes',
    (t) async {
      final api = _EnrollmentWidgetAdapter(academics: true);
      await checkEnrollmentForPlacement(t, api);
      var freshEnrollments = 0;
      api.enrollmentReply = () {
        return (
          200,
          freshEnrollments++ == 0
              ? _enrollmentReceipt
              : {
                  ..._enrollmentReceipt,
                  'enrolledAt': '2026-11-25T10:16:00+05:30',
                },
        );
      };
      await readPlacements(t);
      expect(find.text(placementsUnknown), findsOneWidget);
      expect(find.text('Second school year'), findsNothing);
      expect(api.requests.last.path, enrollmentPath);
      api.enrollmentReply = null;
      final start = api.requests.length;
      api.hasCurrentAcademics = () => api.requests
          .skip(start)
          .every((r) => r.path != recordedPlacementsPath);
      await readPlacements(t, placementsRetry);
      expect(find.text(placementsUnknown), findsOneWidget);
      expect(find.text('Second school year'), findsNothing);
      expect(api.requests.last.path, membershipPath);
    },
  );

  testWidgets('app relock drops a pending read and its late placement names', (
    t,
  ) async {
    final api = _EnrollmentWidgetAdapter(academics: true);
    await checkEnrollmentForPlacement(t, api);
    final pending = Completer<ResponseBody>();
    api.placementReply = () => pending.future;
    await t.tap(find.text(placements));
    await t.pumpAndSettle();
    final request = api.requests.last;
    expect(request.path, recordedPlacementsPath);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete(_placementResponse([_recordedPlacement(2)]));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Second school year'), findsNothing);
    expect(find.text(placements), findsNothing);
    expect(
      api.requests.where((r) => r.path == recordedPlacementsPath),
      hasLength(1),
    );
  });

  const secondDetails = 'Check placement details for Second school year';
  const firstDetails = 'Check placement details for First school year';
  const secondRetry = 'Check placement details again for Second school year';
  const detailsUnknown = 'Exact placement details could not be verified.';

  testWidgets(
    'admitted learner opens only the selected exact placement provenance, then returns to the same case',
    (t) async {
      final api = _EnrollmentWidgetAdapter(
        academics: true,
        placementDetails: true,
      );
      await checkEnrollmentForPlacement(t, api);
      await readPlacements(t);
      expect(
        api.requests.where((r) => r.path.endsWith('/placement-provenance')),
        isEmpty,
      );
      expect(find.text('Second school year'), findsOneWidget);
      expect(find.text('Grade Blue · West'), findsOneWidget);
      expect(
        find.text(secondDetails),
        findsOneWidget,
        reason:
            'The verified exact placement should offer its existing detail.',
      );
      final start = api.requests.length;
      await tapPlacementControl(t, find.text(secondDetails));
      expect(find.text(_secondPlacementInstant), findsOneWidget);
      expect(find.text(_firstPlacementInstant), findsNothing);
      expect(find.textContaining('Asia/Kathmandu'), findsOneWidget);
      expect(
        find.textContaining('do not establish current enrollment'),
        findsOneWidget,
      );
      expect(find.textContaining(syntheticStudentId), findsNothing);
      expect(
        find.textContaining(_recordedPlacement(2)['classId']! as String),
        findsNothing,
      );
      expect(api.requests.skip(start).map((r) => r.path), [
        membershipPath,
        firstCasePath,
        enrollmentPath,
        _placementDetailsPath(2),
        enrollmentPath,
        firstCasePath,
        membershipPath,
      ]);
      expect(
        api.requests
            .skip(start)
            .every(
              (r) =>
                  r.method == 'GET' &&
                  r.data == null &&
                  !r.followRedirects &&
                  r.headers['Cache-Control'] == 'no-store',
            ),
        isTrue,
      );
      await tapPlacementControl(t, find.text(firstDetails));
      expect(find.text(_secondPlacementInstant), findsNothing);
      expect(find.text(_firstPlacementInstant), findsOneWidget);
      expect(find.text(_outgoingPromotion), findsOneWidget);
      expect(
        api.requests
            .where((r) => r.path.endsWith('/placement-provenance'))
            .map((r) => r.path),
        [_placementDetailsPath(2), _placementDetailsPath(1)],
      );
      await tapPlacementControl(t, find.text('Hide placement details'));
      expect(find.text(_firstPlacementInstant), findsNothing);
      await tapPlacementControl(t, find.text('Hide recorded placements'));
      expect(find.text(confirmed), findsOneWidget);
      expect(api.requests.where((r) => r.method != 'GET'), isEmpty);
    },
  );

  testWidgets('placement history alone does not authorize provenance', (
    t,
  ) async {
    final api = _EnrollmentWidgetAdapter(academics: true);
    await checkEnrollmentForPlacement(t, api);
    await readPlacements(t);
    expect(find.text('Second school year'), findsOneWidget);
    expect(find.text(secondDetails), findsNothing);
    expect(
      api.requests.where((r) => r.path.endsWith('/placement-provenance')),
      isEmpty,
    );
  });

  testWidgets(
    'a partial or contradictory placement detail clears private output and permits exact read-only retry',
    (t) async {
      final api = _EnrollmentWidgetAdapter(
        academics: true,
        placementDetails: true,
      );
      await checkEnrollmentForPlacement(t, api);
      await readPlacements(t);
      await tapPlacementControl(t, find.text(secondDetails));
      expect(find.text(_secondPlacementInstant), findsOneWidget);
      final valid = _admissionPlacementDetails(2);
      final controls = [
        _placementResponse(valid, code: 206),
        _placementResponse(valid, ranged: true),
        _placementResponse(valid, private: false),
        _placementResponse(
          valid,
          type: 'application/json; charset=utf-8, text/html',
        ),
        _placementResponse(_admissionPlacementDetails(1)),
        _placementResponse(
          null,
          raw: jsonEncode(valid).replaceFirst(
            '"timezone":',
            r'"timez\u006fne":"Asia/Kolkata","timezone":',
          ),
        ),
        _placementResponse(null, code: 404),
      ];
      for (final rejected in controls) {
        api.placementDetailsReply = (_) => rejected;
        await tapPlacementControl(t, find.text(secondRetry));
        expect(find.text(detailsUnknown), findsOneWidget);
        expect(find.text(_secondPlacementInstant), findsNothing);
        expect(find.text(_firstPlacementInstant), findsNothing);
        expect(find.textContaining('Asia/Kathmandu'), findsNothing);
      }
      api.placementDetailsReply = (_) =>
          _placementResponse(valid, type: 'Application/JSON; charset=UTF-8');
      await tapPlacementControl(t, find.text(secondRetry));
      expect(find.text(detailsUnknown), findsNothing);
      expect(find.text(_secondPlacementInstant), findsOneWidget);
      expect(api.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(
        api.requests
            .where((r) => r.path.endsWith('/placement-provenance'))
            .map((r) => r.path),
        List.filled(controls.length + 2, _placementDetailsPath(2)),
      );
    },
  );

  testWidgets(
    'fresh role before and after the native exact read governs what can be shown',
    (t) async {
      final api = _EnrollmentWidgetAdapter(
        academics: true,
        placementDetails: true,
      );
      await checkEnrollmentForPlacement(t, api);
      await readPlacements(t);
      api.placementDetailsAvailable = false;
      final start = api.requests.length;
      await tapPlacementControl(t, find.text(secondDetails));
      expect(find.text(detailsUnknown), findsOneWidget);
      expect(api.requests.skip(start).map((r) => r.path), [membershipPath]);

      api.placementDetailsAvailable = true;
      api.placementDetailsReply = (_) {
        api.placementDetailsAvailable = false;
        return _placementResponse(_admissionPlacementDetails(2));
      };
      await tapPlacementControl(t, find.text(secondRetry));
      expect(find.text(detailsUnknown), findsOneWidget);
      expect(find.text(_secondPlacementInstant), findsNothing);
      expect(api.requests.last.path, membershipPath);
      expect(
        api.requests.where((r) => r.path == _placementDetailsPath(2)),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'later enrollment reproof rejects even valid placement metadata for the former selected case relationship',
    (t) async {
      final api = _EnrollmentWidgetAdapter(
        academics: true,
        placementDetails: true,
      );
      await checkEnrollmentForPlacement(t, api);
      await readPlacements(t);
      api.placementDetailsReply = (_) {
        api.enrollmentReply = () => (
          200,
          {
            ..._enrollmentReceipt,
            'studentId': 'ee011fe8-75a3-4fd1-8ab1-000000000001',
          },
        );
        return _placementResponse(_admissionPlacementDetails(2));
      };
      await tapPlacementControl(t, find.text(secondDetails));
      expect(find.text(detailsUnknown), findsOneWidget);
      expect(find.text(_secondPlacementInstant), findsNothing);
      expect(api.requests.last.path, enrollmentPath);
      expect(
        api.requests.where((r) => r.path == _placementDetailsPath(2)),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'relock cancels selected placement provenance and drops a late reply',
    (t) async {
      final api = _EnrollmentWidgetAdapter(
        academics: true,
        placementDetails: true,
      );
      await checkEnrollmentForPlacement(t, api);
      await readPlacements(t);
      final delayed = Completer<ResponseBody>();
      api.placementDetailsReply = (_) => delayed.future;
      await tapPlacementControl(t, find.text(secondDetails));
      final request = api.requests.last;
      expect(request.path, _placementDetailsPath(2));
      expect(find.text('Checking exact placement details…'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(request.cancelToken?.isCancelled, isTrue);
      delayed.complete(_placementResponse(_admissionPlacementDetails(2)));
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text(_secondPlacementInstant), findsNothing);
      expect(find.text(secondDetails), findsNothing);
      expect(find.text(detailsUnknown), findsNothing);
      expect(
        api.requests.where((r) => r.path == _placementDetailsPath(2)),
        hasLength(1),
      );
    },
  );

  const invoiceEntry = 'Check a known issued invoice for this case';
  const invoiceSubmit = 'Check exact invoice ownership';
  const invoiceBack = 'Back to recorded enrollment';
  const invoiceSuccess =
      'The issued invoice is recorded for the learner enrolled on this case.';
  const invoiceUnavailable =
      'Could not verify an issued invoice for this case.';

  Future<void> openInvoiceCheck(
    WidgetTester t,
    _EnrollmentWidgetAdapter api,
  ) async {
    await openAdmitted(t, api);
    expect(find.text(invoiceEntry), findsNothing);
    await tapPlacementControl(t, find.text(checkEnrollment));
    expect(find.text(confirmed), findsOneWidget);
    expect(api.requests.where((r) => r.path.startsWith(_invoiceRoot)), isEmpty);
    expect(find.text(invoiceEntry), findsOneWidget);
    final before = api.requests.length;
    await tapPlacementControl(t, find.text(invoiceEntry));
    expect(api.requests.length, before);
    expect(find.text(invoiceSuccess), findsNothing);
  }

  Future<void> submitInvoice(
    WidgetTester t, {
    bool wait = true,
    String value = _invoiceReference,
  }) async {
    final field = find.byType(TextField).hitTestable();
    if (field.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        field,
        105,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(t.widget<TextField>(field).obscureText, isTrue);
    await t.enterText(field, value);
    await t.pumpAndSettle();
    final submit = find.text(invoiceSubmit).hitTestable();
    if (submit.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        submit,
        100,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(submit, findsOneWidget);
    await t.tap(submit);
    if (wait) await t.pumpAndSettle();
  }

  testWidgets(
    'staff can verify one known issued invoice from the exact enrolled case without exposing detail',
    (t) async {
      final api = _EnrollmentWidgetAdapter(invoiceRead: true);
      await openInvoiceCheck(t, api);
      api.requests.clear();
      await submitInvoice(t, value: ' ${_invoiceReference.toLowerCase()} ');
      expect(find.text(invoiceSuccess), findsOneWidget);
      expect(find.textContaining('does not confirm payment'), findsOneWidget);
      expect(api.requests.map((r) => (r.method, r.path)), [
        ('GET', membershipPath),
        ('GET', firstCasePath),
        ('GET', enrollmentPath),
        ('GET', membershipPath),
        ('POST', _invoiceLocator),
        ('GET', membershipPath),
        ('GET', _invoicePath),
        ('GET', enrollmentPath),
        ('GET', firstCasePath),
        ('GET', membershipPath),
      ]);
      final posted = api.requests[4];
      final detail = api.requests[6];
      expect(posted.data, {'reference': _invoiceReference});
      expect(posted.uri.query, isEmpty);
      expect(detail.data, isNull);
      expect(detail.uri.query, isEmpty);
      expect(detail.followRedirects, isFalse);
      expect(detail.headers['Cache-Control'], 'no-store');
      for (final private in [
        _invoiceReference,
        _invoiceId,
        _invoicePlan,
        syntheticStudentId,
        syntheticStudentNumber,
        _invoiceLineLabel,
        '9903939',
        'INR',
      ]) {
        expect(find.textContaining(private), findsNothing);
      }
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );

      final after = api.requests.length;
      await tapPlacementControl(t, find.text(invoiceBack));
      expect(find.text(confirmed), findsOneWidget);
      expect(find.text(invoiceSuccess), findsNothing);
      expect(find.text(invoiceEntry), findsOneWidget);
      await tapPlacementControl(t, find.text(invoiceEntry));
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(api.requests.length, after);
    },
  );

  testWidgets(
    'the exact case still needs its independent current fees.read grant before an invoice request',
    (t) async {
      final without = _EnrollmentWidgetAdapter();
      await openAdmitted(t, without);
      await tapPlacementControl(t, find.text(checkEnrollment));
      expect(find.text(confirmed), findsOneWidget);
      expect(find.text(invoiceEntry), findsNothing);
      expect(
        without.requests.where((r) => r.path.startsWith(_invoiceRoot)),
        isEmpty,
      );
    },
  );

  testWidgets(
    'wrong learner, wrong issue instant and invalid envelopes never imply ownership or show data',
    (t) async {
      final api = _EnrollmentWidgetAdapter(invoiceRead: true);
      await openInvoiceCheck(t, api);
      final tests = <ResponseBody Function()>[
        () => _placementResponse(_invoiceDetail({'studentId': _invoiceOther})),
        () => _placementResponse(
          _invoiceDetail({'issuedAt': '2026-11-25T12:01:00+05:30'}),
        ),
        () => _placementResponse(
          _invoiceDetail({'issuedAt': '2026-11-25T12:00:00.123456001+05:30'}),
        ),
        () => _placementResponse(_invoiceDetail({'id': _invoiceOther})),
        () => _placementResponse(
          _invoiceDetail({'reference': 'FEE-00000000000000000000000000000000'}),
        ),
        () => _placementResponse(_invoiceDetail(), code: 206),
        () => _placementResponse(_invoiceDetail(), ranged: true),
        () => _placementResponse(_invoiceDetail(), private: false),
        () => _placementResponse(
          _invoiceDetail(),
          type: 'application/json, text/plain',
        ),
        () => _placementResponse({..._invoiceDetail(), 'totalMinor': 1}),
        () => _placementResponse(
          null,
          raw: jsonEncode(
            _invoiceDetail(),
          ).replaceFirst('"studentId":', r'"studentId":"foreign","studentId":'),
        ),
      ];
      for (var i = 0; i < tests.length; i++) {
        api.invoiceReply = tests[i];
        api.requests.clear();
        await submitInvoice(t);
        expect(find.text(invoiceSuccess), findsNothing, reason: 'case $i');
        expect(
          find.text(invoiceUnavailable),
          findsOneWidget,
          reason: 'case $i',
        );
        expect(find.textContaining(_invoiceLineLabel), findsNothing);
        expect(api.requests.map((r) => (r.method, r.path)), [
          ('GET', membershipPath),
          ('GET', firstCasePath),
          ('GET', enrollmentPath),
          ('GET', membershipPath),
          ('POST', _invoiceLocator),
          ('GET', membershipPath),
          ('GET', _invoicePath),
        ]);
      }
      api.invoiceReply = null;
      await submitInvoice(t);
      expect(find.text(invoiceSuccess), findsOneWidget);
    },
  );

  for (final failure in [
    'early grant',
    'late grant',
    'changed enrollment',
    'changed case',
  ]) {
    testWidgets('private positive ownership never survives $failure', (
      t,
    ) async {
      final api = _EnrollmentWidgetAdapter(invoiceRead: true);
      await openInvoiceCheck(t, api);
      api.requests.clear();
      if (failure == 'early grant') {
        api.invoiceReadCurrent = false;
      } else {
        api.invoiceReply = () {
          if (failure == 'late grant') api.invoiceReadCurrent = false;
          if (failure == 'changed enrollment') {
            api.enrollmentReply = () =>
                (200, {..._enrollmentReceipt, 'studentId': _invoiceOther});
          }
          if (failure == 'changed case') {
            api.currentCase = () => caseAt(1, decided: true, revision: 3);
          }
          return _placementResponse(_invoiceDetail());
        };
      }
      await submitInvoice(t);
      expect(find.text(invoiceSuccess), findsNothing);
      expect(find.text(invoiceUnavailable), findsOneWidget);
      expect(find.textContaining(_invoiceLineLabel), findsNothing);
      expect(
        api.requests.where((r) => r.method == 'POST'),
        hasLength(failure == 'early grant' ? 0 : 1),
      );
      expect(
        api.requests.where((r) => r.method == 'PUT' || r.method == 'DELETE'),
        isEmpty,
      );
      if (failure == 'early grant') {
        expect(api.requests.map((r) => r.path), [membershipPath]);
      }
    });
  }

  for (final relock in [true, false]) {
    testWidgets(
      'an in-flight ownership read is discarded on ${relock ? "relock" : "Back"}',
      (t) async {
        final api = _EnrollmentWidgetAdapter(invoiceRead: true);
        await openInvoiceCheck(t, api);
        final pending = Completer<ResponseBody>();
        api.invoiceReply = () => pending.future;
        await submitInvoice(t, wait: false);
        for (var i = 0; i < 25 && api.invoiceReads == 0; i++) {
          await t.pump(const Duration(milliseconds: 25));
        }
        expect(api.invoiceReads, 1);
        final exact = api.requests.last;
        expect(exact.path, _invoicePath);
        if (relock) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await t.pump();
        } else {
          await tapPlacementControl(t, find.text(invoiceBack));
          expect(find.text(confirmed), findsOneWidget);
        }
        expect(exact.cancelToken?.isCancelled, isTrue);
        final before = api.requests.length;
        pending.complete(_placementResponse(_invoiceDetail()));
        await t.pumpAndSettle();
        expect(api.requests.length, before);
        if (relock) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pumpAndSettle();
          expect(find.text(invoiceEntry), findsNothing);
        } else {
          expect(find.text(invoiceEntry), findsOneWidget);
        }
        expect(find.text(invoiceSuccess), findsNothing);
        expect(find.textContaining(_invoiceLineLabel), findsNothing);
        expect(api.invoiceReads, 1);
      },
    );
  }

  testWidgets(
    'independent invoice and Bonafide controls coexist and are reachable on a narrow large-text case',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 680);
      t.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = _EnrollmentWidgetAdapter(
        invoiceRead: true,
        certificates: true,
      );
      await openInvoiceCheck(t, api);
      expect(find.text('Review Bonafide certificate records'), findsOneWidget);
      await submitInvoice(t);
      final result = find.text(invoiceSuccess).hitTestable();
      for (var i = 0; i < 12 && result.evaluate().isEmpty; i++) {
        await t.drag(find.byType(Scrollable).first, const Offset(0, -100));
        await t.pumpAndSettle();
      }
      expect(result, findsOneWidget);
      expect(t.takeException(), isNull);
      expect(api.requests.where((r) => r.path == _bonafidePath), isEmpty);
      expect(api.invoiceReads, 1);
    },
  );

  const openBonafide = 'Review Bonafide certificate records';
  const bonafideUnknown = 'Bonafide certificate records could not be verified.';
  const bonafideForbidden =
      'Bonafide records are no longer available for review.';
  const bonafideRetry = 'Try checking Bonafide records again';
  const bonafideEmpty = 'No Bonafide certificate records on this page.';

  Future<void> confirmForBonafide(
    WidgetTester tester,
    _EnrollmentWidgetAdapter api,
  ) async {
    await openAdmitted(tester, api);
    expect(find.text(openBonafide), findsNothing);
    await tapPlacementControl(tester, find.text(checkEnrollment));
    expect(find.text(confirmed), findsOneWidget);
    expect(
      api.requests.where((r) => r.path == _bonafideCapabilitiesPath),
      isEmpty,
    );
    expect(api.requests.where((r) => r.path == _bonafidePath), isEmpty);
  }

  testWidgets(
    'authorized staff open the exact enrolled learner Bonafide records without a write',
    (tester) async {
      final api = _EnrollmentWidgetAdapter(certificates: true);
      await confirmForBonafide(tester, api);
      expect(find.text(openBonafide), findsOneWidget);
      final before = api.requests.length;
      await tapPlacementControl(tester, find.text(openBonafide));
      expect(find.text('Private draft'), findsOneWidget);
      expect(find.text('Approved, still private'), findsOneWidget);
      expect(find.text('Released in Eduverse'), findsOneWidget);
      expect(find.text('Withdrawn'), findsOneWidget);
      expect(find.text('BC-3'), findsOneWidget);
      expect(find.textContaining(syntheticStudentId), findsNothing);
      expect(find.textContaining(_bonafideId(3)), findsNothing);
      expect(find.textContaining('Historic synthetic learner'), findsNothing);
      expect(find.text('Draft Bonafide certificate'), findsNothing);
      expect(find.text('Download PDF'), findsNothing);
      final routes = api.requests.skip(before).toList();
      expect(routes.map((r) => r.path), [
        membershipPath,
        firstCasePath,
        enrollmentPath,
        _bonafideCapabilitiesPath,
        _bonafidePath,
        enrollmentPath,
        firstCasePath,
        membershipPath,
        _bonafideCapabilitiesPath,
      ]);
      expect(
        routes.firstWhere((r) => r.path == _bonafidePath).queryParameters,
        {'limit': 21},
      );
      expect(
        routes.every(
          (r) =>
              r.method == 'GET' &&
              r.data == null &&
              r.headers['Cache-Control'] == 'no-store' &&
              !r.followRedirects,
        ),
        isTrue,
      );
      await tapPlacementControl(
        tester,
        find.text('Hide Bonafide certificate records'),
      );
      expect(find.text('BC-3'), findsNothing);
      expect(find.text(confirmed), findsOneWidget);
    },
  );

  testWidgets('the Bonafide lane requires its independent existing grant', (
    tester,
  ) async {
    final api = _EnrollmentWidgetAdapter(academics: true);
    await confirmForBonafide(tester, api);
    expect(find.text(openBonafide), findsNothing);
    expect(find.text(placements), findsOneWidget);
    expect(
      api.requests.where((r) => r.path.contains('/certificates')),
      isEmpty,
    );
  });

  testWidgets(
    'a different recorded learner cannot become a certificate target',
    (tester) async {
      final api = _EnrollmentWidgetAdapter(certificates: true);
      await confirmForBonafide(tester, api);
      api.enrollmentReply = () => (
        200,
        {
          ..._enrollmentReceipt,
          'studentId': '8a3a7ebd-5f9c-4178-a8dd-876d8c4b1184',
        },
      );
      final before = api.requests.length;
      await tapPlacementControl(tester, find.text(openBonafide));
      expect(find.text(bonafideForbidden), findsOneWidget);
      expect(find.text(bonafideEmpty), findsNothing);
      expect(find.text(bonafideRetry), findsNothing);
      expect(api.requests.skip(before).map((r) => r.path), [
        membershipPath,
        firstCasePath,
        enrollmentPath,
      ]);
    },
  );

  testWidgets(
    'role loss during the final enrollment proof hides all Bonafide rows',
    (tester) async {
      final api = _EnrollmentWidgetAdapter(certificates: true);
      await confirmForBonafide(tester, api);
      api.bonafideReply = (_) {
        api.certificatesAvailable = false;
        return _placementResponse([_bonafideRow(7, 'RELEASED')]);
      };
      await tapPlacementControl(tester, find.text(openBonafide));
      expect(find.text(bonafideForbidden), findsOneWidget);
      expect(find.text('BC-7'), findsNothing);
      expect(find.text(bonafideEmpty), findsNothing);
      expect(find.text(bonafideRetry), findsNothing);
      expect(api.requests.where((r) => r.path == _bonafidePath), hasLength(1));
      expect(api.requests.last.path, membershipPath);
    },
  );

  testWidgets('a false independent Bonafide capability cannot open the list', (
    tester,
  ) async {
    final api = _EnrollmentWidgetAdapter(certificates: true);
    await confirmForBonafide(tester, api);
    api.certificateCapability = false;
    await tapPlacementControl(tester, find.text(openBonafide));
    expect(find.text(bonafideForbidden), findsOneWidget);
    expect(find.text(bonafideEmpty), findsNothing);
    expect(api.requests.last.path, _bonafideCapabilitiesPath);
    expect(api.requests.where((r) => r.path == _bonafidePath), isEmpty);
  });

  testWidgets('incomplete Bonafide replies offer manual same-page read only', (
    tester,
  ) async {
    final api = _EnrollmentWidgetAdapter(certificates: true);
    await confirmForBonafide(tester, api);
    final rows = [_bonafideRow(1, 'APPROVED')];
    final bad = [
      _placementResponse(rows, code: 206),
      _placementResponse(rows, ranged: true),
      _placementResponse(rows, private: false),
      _placementResponse([
        {..._bonafideRow(1, 'APPROVED'), 'issuedOn': '2030-12-02'},
      ]),
      _placementResponse(
        null,
        raw: jsonEncode(
          rows,
        ).replaceFirst('"state":', r'"state":"RELEASED","state":'),
      ),
    ];
    for (var i = 0; i < bad.length; i++) {
      api.bonafideReply = (_) => bad[i];
      await tapPlacementControl(
        tester,
        find.text(i == 0 ? openBonafide : bonafideRetry),
      );
      expect(find.text(bonafideUnknown), findsOneWidget);
      expect(find.text(bonafideEmpty), findsNothing);
      expect(find.text('BC-1'), findsNothing);
      expect(api.requests.last.path, _bonafidePath);
    }
    api.bonafideReply = (_) => _placementResponse(rows);
    await tapPlacementControl(tester, find.text(bonafideRetry));
    expect(find.text('BC-1'), findsOneWidget);
    expect(find.text('Approved, still private'), findsOneWidget);
    final lists = api.requests.where((r) => r.path == _bonafidePath);
    expect(lists, hasLength(bad.length + 1));
    expect(
      lists.every(
        (r) =>
            r.method == 'GET' &&
            r.queryParameters.length == 1 &&
            r.queryParameters['limit'] == 21,
      ),
      isTrue,
    );
  });

  testWidgets(
    'an exact Bonafide second page rechecks the same enrolled learner',
    (tester) async {
      final api = _EnrollmentWidgetAdapter(certificates: true);
      await confirmForBonafide(tester, api);
      api.bonafideReply = (r) => _placementResponse(
        r.queryParameters['after'] == null
            ? List.generate(21, (i) => _bonafideRow(i + 1, 'DRAFT'))
            : [_bonafideRow(21, 'RELEASED')],
      );
      await tapPlacementControl(tester, find.text(openBonafide));
      expect(find.text('BC-21'), findsNothing);
      final next = find.text('Next Bonafide records page').hitTestable();
      await tester.scrollUntilVisible(
        next,
        500,
        maxScrolls: 40,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('BC-21'), findsOneWidget);
      expect(find.text('Released in Eduverse'), findsOneWidget);
      expect(find.text('BC-1'), findsNothing);
      expect(find.text('Next Bonafide records page'), findsNothing);
      expect(
        api.requests
            .where((r) => r.path == _bonafidePath)
            .map((r) => r.queryParameters),
        [
          {'limit': 21},
          {'limit': 21, 'after': _bonafideId(20)},
        ],
      );
    },
  );

  testWidgets('relock discards a late private Bonafide list response', (
    tester,
  ) async {
    final api = _EnrollmentWidgetAdapter(certificates: true);
    await confirmForBonafide(tester, api);
    final pending = Completer<ResponseBody>();
    api.bonafideReply = (_) => pending.future;
    final action = find.text(openBonafide).hitTestable();
    expect(action, findsOneWidget);
    await tester.tap(action);
    for (
      var i = 0;
      i < 25 && !api.requests.any((r) => r.path == _bonafidePath);
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    final request = api.requests.last;
    expect(request.path, _bonafidePath);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(request.cancelToken?.isCancelled, isTrue);
    pending.complete(_placementResponse([_bonafideRow(31, 'RELEASED')]));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('BC-31'), findsNothing);
    expect(find.text(openBonafide), findsNothing);
    expect(api.requests.where((r) => r.path == _bonafidePath), hasLength(1));
  });
}
