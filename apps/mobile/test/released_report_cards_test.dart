import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable;

import 'my_children_test.dart'
    show
        activeMember,
        anotherSchoolId,
        otherMember,
        child,
        childrenPath,
        otherChildrenPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _memberships = '/api/v1/me/schools';
const _proof = '/api/v1/schools/$schoolId/my-student';
const _cards = '/api/v1/schools/$schoolId/my-report-cards';
const _year = '225b8523-8548-4c76-90d6-71bc1ac11cee';
const _term = 'f4a4aef0-d8b7-4961-8c7e-000000000001';
const _legacyDetail =
    '/api/v1/schools/$schoolId/academic-years/$_year/terms/$_term/my-report-card';
const _detail = '$_legacyDetail/exact';
const _cursorHeader = 'X-Eduverse-Report-Cursor';
const _versionHeader = 'X-Eduverse-Report-Version';
final _familyCards = '$_cards/children/${child(1)['studentId']}';
final _legacyFamilyDetail = '$_legacyDetail/children/${child(1)['studentId']}';
final _familyDetail = '$_legacyFamilyDetail/exact';
const _remarks =
    'Improve your diagrams. <em>Practice</em> https://example.test/just-text';

Map<String, Object?> _summary(int i) => {
  'cursor': '16227e9b-64bc-4802-8983-${i.toString().padLeft(12, '0')}',
  'yearId': _year,
  'termId': 'f4a4aef0-d8b7-4961-8c7e-${i.toString().padLeft(12, '0')}',
  'termLabel': 'Synthetic term $i',
  'templateLabel': 'Progress report',
  'version': 7,
};

// Fires after _read validates the response lease, while parsing its final
// report-summary field and before the public list's late child proof starts.
class _ScopeSwitchingReportRow extends MapBase<String, Object?> {
  _ScopeSwitchingReportRow(this._row, this._switchScope);

  final Map<String, Object?> _row;
  final void Function() _switchScope;
  bool _switched = false;

  @override
  Object? operator [](Object? key) {
    if (key == 'version' && !_switched) {
      _switched = true;
      _switchScope();
    }
    return _row[key];
  }

  @override
  void operator []=(String key, Object? value) => _row[key] = value;

  @override
  Iterable<String> get keys => _row.keys;

  @override
  Object? remove(Object? key) => _row.remove(key);

  @override
  void clear() => _row.clear();
}

class _ReportDirectoryAdapter extends DirectoryAdapter {
  _ReportDirectoryAdapter(super.reply, {this.otherPrivateReportList});

  final String? otherPrivateReportList;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    final response = await super.fetch(options, data, cancel);
    final path = options.path;
    if (path.endsWith('/my-children') ||
        path.startsWith('$_cards/children/') ||
        path == otherPrivateReportList ||
        (path.contains('/my-report-card/children/') &&
            path.endsWith('/exact'))) {
      response.headers['cache-control'] = ['no-store'];
    }
    return response;
  }
}

class _DetailEnvelopeAdapter extends _ReportDirectoryAdapter {
  _DetailEnvelopeAdapter(
    super.reply, {
    required this.ranged,
    this.detailPath = _detail,
    this.detail,
  });

  final bool ranged;
  final String detailPath;
  final Map<String, Object?>? detail;
  bool incomplete = true;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != detailPath) return super.fetch(options, data, cancel);
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(detail ?? _card),
      incomplete && !ranged ? 206 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
        if (incomplete && ranged) 'content-range': ['bytes 0-511/1024'],
      },
    );
  }
}

final _card = {
  'version': 7,
  'studentName': 'Synthetic learner',
  'classLabel': 'Primary',
  'section': 'C',
  'termLabel': 'Synthetic term 1',
  'templateLabel': 'Progress report',
  'sections': [
    {'kind': 'TEACHER_REMARKS', 'heading': 'Learning reflections'},
    {'kind': 'EXAM_RESULTS', 'heading': 'Assessment details'},
    {'kind': 'ATTENDANCE_SUMMARY', 'heading': 'School attendance'},
    {'kind': 'PRINCIPAL_REMARKS', 'heading': 'Principal notes'},
  ],
  'exams': [
    {
      'examTitle': 'Graph project',
      'subjectLabel': 'Mathematics',
      'status': 'SCORED',
      'points': 9.09,
      'maximumPoints': 10.5,
      'gradeLabel': 'A',
    },
    {
      'examTitle': 'Reading quiz',
      'subjectLabel': 'Language',
      'status': 'EXEMPT',
      'points': null,
      'maximumPoints': 20,
      'gradeLabel': null,
    },
  ],
  'attendance': [
    {'status': 'PRESENT', 'recordedDays': 12},
    {'status': 'EXCUSED', 'recordedDays': 1},
  ],
  'teacherRemarks': _remarks,
  'principalRemarks': null,
};

class _WireAdapter extends _ReportDirectoryAdapter {
  _WireAdapter(super.reply);
  String wire = jsonEncode(_card);
  String? cacheControl = 'no-store';
  String media = 'application/json';
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _detail && options.path != _familyDetail) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    return ResponseBody.fromString(
      wire,
      200,
      headers: {
        Headers.contentTypeHeader: [media],
        if (cacheControl != null) 'cache-control': [cacheControl!],
      },
    );
  }
}

class _ReportProofEnvelopeAdapter extends _ReportDirectoryAdapter {
  _ReportProofEnvelopeAdapter(super.reply, {required this.ranged});

  final bool ranged;
  String? incompletePath;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != incompletePath) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    final (status, payload) = await reply(options);
    expect(status, 200);
    return ResponseBody.fromString(
      jsonEncode(payload),
      ranged ? 200 : 206,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        'cache-control': ['no-store'],
        if (ranged) 'content-range': ['items 0-0/2'],
      },
    );
  }
}

enum _GuardianListEnvelope { partial, ranged, missingPrivacy, publicCache }

class _GuardianListEnvelopeAdapter extends _ReportDirectoryAdapter {
  _GuardianListEnvelopeAdapter(
    super.reply, {
    required this.problem,
    this.incompleteRow = 51,
  });

  final _GuardianListEnvelope problem;
  final int incompleteRow;
  bool incomplete = true;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _familyCards ||
        options.queryParameters['after'] == null) {
      return super.fetch(options, data, cancel);
    }
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode([_summary(incomplete ? incompleteRow : 52)]),
      incomplete && problem == _GuardianListEnvelope.partial ? 206 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (!incomplete || problem != _GuardianListEnvelope.missingPrivacy)
          'cache-control': [
            if (incomplete && problem == _GuardianListEnvelope.publicCache)
              'public, max-age=90, no-store'
            else
              'private, No-Store',
          ],
        if (incomplete && problem == _GuardianListEnvelope.ranged)
          'content-range': ['items 50-50/52'],
      },
    );
  }
}

final _familyPdf = '$_legacyFamilyDetail/pdf';
final _syntheticPdf = utf8.encode('%PDF-1.4\nSynthetic transport sentinel, not renderer proof.\n%%EOF\n');

class _GuardianPdfAdapter extends _ReportDirectoryAdapter {
  _GuardianPdfAdapter(super.reply);
  int status = 200;
  List<int> pdf = _syntheticPdf;
  String? problem;
  void Function()? onPdf;
  int pdfGets = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? data,
      Future<void>? cancel) async {
    if (options.path != _familyPdf) return super.fetch(options, data, cancel);
    requests.add(options);
    pdfGets++;
    expect(options.method, 'GET');
    expect(options.followRedirects, isFalse);
    expect(options.queryParameters, {'version':'7'});
    expect(options.headers[_cursorHeader], _summary(1)['cursor']);
    expect(options.headers[_versionHeader], '7');
    expect(options.headers['Accept'], 'application/pdf');
    expect(options.headers['Accept-Encoding'], 'identity');
    expect(options.headers['Cache-Control'], 'no-store');
    expect(options.headers['Authorization'], 'Bearer access-initial');
    expect(data,isNull);
    onPdf?.call();
    return ResponseBody.fromBytes(pdf, status, headers: {
      'content-type':[problem=='media'?'text/html':'application/pdf'],
      if(problem!='cache') 'cache-control': [
        'no-store', if(problem=='duplicate') 'no-store',
      ],
      'content-disposition': [problem=='filename'
          ? 'attachment; filename="private-name.pdf"'
          : 'attachment; filename="Eduverse-Report-Card.pdf"'],
      if(problem!='marker') 'x-eduverse-report-selection':['exact-v1'],
      if(problem!='nosniff') 'x-content-type-options':['nosniff'],
      if(problem=='ranged') 'content-range':['bytes 0-5/10'],
      if(problem=='age') 'age':['10'],
      if(problem=='encoding') 'content-encoding':['gzip'],
      if(problem!='streamOversize') 'content-length':[
        problem=='length'?'1':problem=='advertisedOversize'?'3000001':pdf.length.toString()],
      if(status==302) 'location':['https://other.example.test/private'],
    });
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final other = SchoolMembership.fromJson(otherMember);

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

  Future<void> tapInList(
    WidgetTester tester,
    String text, [
    double step = 100,
  ]) async {
    final entry = find.text(text).hitTestable();
    await tester.scrollUntilVisible(
      entry,
      step,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(entry);
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, DirectoryAdapter adapter) async {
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

  (int, Object?) standard(RequestOptions r) => switch (r.path) {
    _memberships => (200, [activeMember]),
    _proof => (200, {'displayName': 'Synthetic learner'}),
    childrenPath => (200, [child(1), child(2)]),
    _cards => (200, [_summary(1)]),
    _detail => (200, _card),
    _ when r.path == _familyCards => (200, [_summary(1)]),
    _ when r.path == _familyDetail => (200, _card),
    _ => (404, null),
  };

  test(
    'own details recheck exact cursor and return precise marks in template order',
    () async {
      final adapter = _ReportDirectoryAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final item = (await directory.releasedReportCards(school)).cards.single;
      final card = (await directory.releasedReportCard(school, item))!;
      expect(card.version, 7);
      expect(card.sections.first.kind, ReleasedReportSectionKind.teacher);
      expect(card.exams.first.points, '9.09');
      expect(card.exams.first.maximumPoints, '10.50');
      expect(card.exams.last.status, ExamResultStatus.exempt);
      expect(card.exams.last.points, isNull);
      expect(card.attendance.first.recordedDays, 12);
      expect(card.principalRemarks, isNull);
      expect(adapter.requests.map((r) => r.path), [
        _proof,
        _cards,
        _proof,
        _cards,
        _detail,
      ]);
      expect(adapter.requests.last.queryParameters, isEmpty);
      for (final request in adapter.requests) {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer access-initial');
        expect(request.headers['Cache-Control'], 'no-store');
        expect(request.followRedirects, isFalse);
        expect(request.data, isNull);
        expect(
          request.headers[_cursorHeader],
          request.path == _detail ? _summary(1)['cursor'] : isNull,
        );
        expect(
          request.headers[_versionHeader],
          request.path == _detail ? '7' : isNull,
        );
      }
    },
  );

  test(
    'a relink after the reverified list cannot open another own report and never falls back',
    () async {
      final first = _summary(1);
      final second = {...first, 'cursor': _summary(2)['cursor']};
      var replaced = false;
      final adapter = _ReportDirectoryAdapter((request) {
        if (request.path == _cards) {
          return (200, [replaced ? second : first]);
        }
        if (request.path == _detail) {
          expect(request.headers[_versionHeader], '7');
          if (!replaced) {
            expect(request.headers[_cursorHeader], first['cursor']);
            // The new link took effect after /my-student and the reloaded page.
            replaced = true;
            return (404, null);
          }
          expect(request.headers[_cursorHeader], second['cursor']);
          return (200, _card);
        }
        // An old backend could return the new learner's same-looking report.
        // It must never be requested as a fallback for the old selection.
        if (request.path == _legacyDetail) return (200, _card);
        return standard(request);
      });
      dio.httpClientAdapter = adapter;
      await signIn();

      final old = (await directory.releasedReportCards(school)).cards.single;
      expect(await directory.releasedReportCard(school, old), isNull);
      expect(adapter.requests.map((request) => request.path), [
        _proof,
        _cards,
        _proof,
        _cards,
        _detail,
      ]);

      expect(await directory.releasedReportCard(school, old), isNull);
      expect(adapter.requests.map((request) => request.path), [
        _proof,
        _cards,
        _proof,
        _cards,
        _detail,
        _proof,
        _cards,
      ]);

      final current = (await directory.releasedReportCards(
        school,
      )).cards.single;
      expect((await directory.releasedReportCard(school, current))?.version, 7);
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(2));
      expect(adapter.requests.where((r) => r.path == _legacyDetail), isEmpty);
    },
  );

  test(
    'a renewed own historical report cannot transfer to another school or guardian audience',
    () async {
      const originalYear = '225b8523-8548-4c76-90d6-71bc1ac11cea';
      const repeatedTerm = 'Synthetic same-named term';
      final initialRows = List.generate(50, (i) => _summary(i + 1));
      final history = {
        ..._summary(51),
        'yearId': originalYear,
        'termLabel': repeatedTerm,
      };
      final after = initialRows.last['cursor'];
      final historicalRoute =
          '/academic-years/$originalYear/terms/${history['termId']}/my-report-card';
      final own = '/api/v1/schools/$schoolId$historicalRoute/exact';
      final otherOwn = '/api/v1/schools/${other.id}$historicalRoute/exact';
      final otherProof = '/api/v1/schools/${other.id}/my-student';
      final otherList = '/api/v1/schools/${other.id}/my-report-cards';
      final guardianRoute =
          '/api/v1/schools/$schoolId$historicalRoute/children/${child(1)['studentId']}';
      var version = 7;
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path == _cards || r.path == otherList) {
          return r.queryParameters['after'] == after
              ? (
                  200,
                  [
                    {...history, 'version': version},
                  ],
                )
              : (200, initialRows);
        }
        if (r.path == own || r.path == otherOwn || r.path == guardianRoute) {
          return (
            200,
            {..._card, 'version': version, 'termLabel': repeatedTerm},
          );
        }
        if (r.path == otherProof) {
          return (200, {'displayName': 'Synthetic other learner'});
        }
        return standard(r);
      });
      dio.httpClientAdapter = adapter;
      await signIn();

      final page = await directory.releasedReportCards(school);
      final old = (await directory.releasedReportCards(
        school,
        after: page.next,
      )).cards.single;
      final linked = (await directory.reportCardChildren(
        school,
      )).children.first;
      version = 8;
      final beforeOld = adapter.requests.length;
      expect(await directory.releasedReportCard(school, old), isNull);
      expect(adapter.requests.skip(beforeOld).map((r) => r.path), [
        _proof,
        _cards,
      ]);
      expect(adapter.requests.last.queryParameters, {
        'limit': 50,
        'after': after,
      });

      final fresh = (await directory.releasedReportCards(
        school,
        after: page.next,
      )).cards.single;
      final denied = failure(DirectoryFailureKind.forbidden);
      final beforeDenied = adapter.requests.length;
      await expectLater(directory.releasedReportCard(other, fresh), denied);
      await expectLater(
        directory.releasedReportCard(school, fresh, child: linked),
        denied,
      );
      expect(adapter.requests, hasLength(beforeDenied));

      final accepted = await directory.releasedReportCard(school, fresh);
      expect(accepted?.version, 8);
      expect(adapter.requests.skip(beforeDenied).map((r) => r.path), [
        _proof,
        _cards,
        own,
      ]);
      expect(adapter.requests[beforeDenied + 1].queryParameters, {
        'limit': 50,
        'after': after,
      });
      final detail = adapter.requests.last;
      expect(detail.headers[_cursorHeader], history['cursor']);
      expect(detail.headers[_versionHeader], '8');
      expect(detail.headers['Cache-Control'], 'no-store');
      expect(detail.followRedirects, isFalse);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      expect(adapter.requests.where((r) => r.path == guardianRoute), isEmpty);
      expect(adapter.requests.where((r) => r.path == otherOwn), isEmpty);
    },
  );

  test(
    'guardian paging uses exact authorized child and source comparison before read',
    () async {
      final adapter = _ReportDirectoryAdapter(
        (r) => r.path == _familyCards
            ? r.queryParameters['after'] == null
                  ? (200, List.generate(50, (i) => _summary(i + 1)))
                  : (200, [_summary(51)])
            : (r.path.endsWith('/reports-disabled') ||
                  r.path.contains('/terms/'))
            ? (404, null)
            : standard(r),
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.reportCardChildren(
        school,
      )).children.first;
      final first = await directory.releasedReportCards(school, child: linked);
      final second = await directory.releasedReportCards(
        school,
        child: linked,
        after: first.next,
      );
      expect(second.cards.single.termLabel, 'Synthetic term 51');
      expect(
        await directory.releasedReportCard(
          school,
          second.cards.single,
          child: linked,
        ),
        isNull,
      );
      expect(
        adapter.requests
            .where((r) => r.path == _familyCards)
            .map((r) => r.queryParameters['after']),
        [null, _summary(50)['cursor'], _summary(50)['cursor']],
      );
      expect(
        adapter.requests.last.path,
        contains(
          '/terms/${_summary(51)['termId']}/my-report-card/children/${child(1)['studentId']}/exact',
        ),
      );
      expect(
        adapter.requests.last.headers[_cursorHeader],
        _summary(51)['cursor'],
      );
      expect(adapter.requests.last.headers[_versionHeader], '7');
      expect(
        adapter.requests.every((r) => r.path != _proof && r.path != _cards),
        isTrue,
      );
    },
  );

  test(
    'a scope change during first-page report parsing cannot start the late roster GET',
    () async {
      final adapter = _ReportDirectoryAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.reportCardChildren(
        school,
      )).children.first;
      final originalEpoch = session.protectedReadEpoch;
      final originalGeneration = session.generation;
      int? changedEpoch;
      Future<void>? resumed;
      dio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) {
            if (response.requestOptions.path == _familyCards) {
              final rows = response.data as List<Object?>;
              final row = rows.single as Map<String, Object?>;
              response.data = [
                _ScopeSwitchingReportRow(row, () {
                  final epoch = session.suspendProtectedReads();
                  changedEpoch = epoch;
                  // Restore active reads without network activity. This
                  // makes old-scope work unsafe even though reads are open.
                  resumed = session.resumeProtectedReads(
                    epoch,
                    revalidate: false,
                  );
                }),
              ];
            }
            handler.next(response);
          },
        ),
      );
      final before = adapter.requests.length;
      await expectLater(
        directory.releasedReportCards(school, child: linked),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(changedEpoch, greaterThan(originalEpoch));
      await resumed!;
      expect(session.protectedReadsSuspended, isFalse);
      expect(session.generation, originalGeneration);
      final requests = adapter.requests.skip(before).toList();
      expect(requests.map((request) => request.path), [
        childrenPath,
        _familyCards,
      ]);
      expect(requests.first.queryParameters, {'limit': 50});
      expect(requests.every((request) => request.method == 'GET'), isTrue);
    },
  );

  test(
    'guardian requires the selected cursor and version even if legacy detail would succeed',
    () async {
      var exactAvailable = false;
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path == _legacyFamilyDetail) return (200, _card);
        if (r.path == _familyDetail) {
          return exactAvailable ? (200, _card) : (404, null);
        }
        return standard(r);
      });
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.reportCardChildren(
        school,
      )).children.first;
      final item = (await directory.releasedReportCards(
        school,
        child: linked,
      )).cards.single;
      final before = adapter.requests.length;
      expect(
        await directory.releasedReportCard(school, item, child: linked),
        isNull,
      );
      expect(adapter.requests.skip(before).map((r) => r.path), [
        childrenPath,
        _familyCards,
        _familyDetail,
      ]);
      final requested = adapter.requests.last;
      expect(requested.headers[_cursorHeader], _summary(1)['cursor']);
      expect(requested.headers[_versionHeader], '7');
      expect(requested.headers['Cache-Control'], 'no-store');
      expect(requested.queryParameters, isEmpty);
      expect(requested.followRedirects, isFalse);

      exactAvailable = true;
      final accepted = await directory.releasedReportCard(
        school,
        item,
        child: linked,
      );
      expect(accepted?.teacherRemarks, _remarks);
      expect(
        adapter.requests.where((r) => r.path == _familyDetail),
        hasLength(2),
      );
      expect(
        adapter.requests.where((r) => r.path == _legacyFamilyDetail),
        isEmpty,
      );
    },
  );

  test(
    'linked exact detail rejects an unverified cache or media envelope',
    () async {
      final adapter = _WireAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.reportCardChildren(
        school,
      )).children.first;
      final item = (await directory.releasedReportCards(
        school,
        child: linked,
      )).cards.single;
      for (final (cache, media) in [
        (null, 'application/json'),
        ('public, no-store', 'application/json'),
        ('no-store', 'text/html'),
      ]) {
        adapter.cacheControl = cache;
        adapter.media = media;
        await expectLater(
          directory.releasedReportCard(school, item, child: linked),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      expect(
        adapter.requests.where((r) => r.path == _familyDetail),
        hasLength(3),
      );
      expect(
        adapter.requests.where((r) => r.path == _legacyFamilyDetail),
        isEmpty,
      );
    },
  );

  test(
    'list and detail are fail closed for revoked links, cross-child and stale versions',
    () async {
      var unlinked = false;
      var version = 7;
      var detailVersion = 7;
      final adapter = _ReportDirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when unlinked => (200, [child(2)]),
          _ when r.path == _familyCards => (
            200,
            [
              {..._summary(1), 'version': version},
            ],
          ),
          _ when r.path == _familyDetail => (
            200,
            {..._card, 'version': detailVersion},
          ),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.reportCardChildren(school)).children;
      final item = (await directory.releasedReportCards(
        school,
        child: linked.first,
      )).cards.single;
      final denied = failure(DirectoryFailureKind.forbidden);
      await expectLater(
        directory.releasedReportCard(school, item, child: linked.last),
        denied,
      );
      await expectLater(
        directory.releasedReportCard(other, item, child: linked.first),
        denied,
      );
      await expectLater(directory.releasedReportCard(school, item), denied);
      version = 8;
      expect(
        await directory.releasedReportCard(school, item, child: linked.first),
        isNull,
      );
      expect(adapter.requests.where((r) => r.path == _familyDetail), isEmpty);
      version = 7;
      detailVersion = 8;
      expect(
        await directory.releasedReportCard(school, item, child: linked.first),
        isNull,
      );
      unlinked = true;
      await expectLater(
        directory.releasedReportCard(school, item, child: linked.first),
        denied,
      );
      expect(adapter.requests.last.path, childrenPath);
      session.suspendProtectedReads();
      final count = adapter.requests.length;
      await expectLater(
        directory.releasedReportCard(school, item, child: linked.first),
        denied,
      );
      expect(adapter.requests, hasLength(count));
    },
  );

  test(
    'malformed section disclosures and unrepresentable wire decimals are rejected',
    () async {
      final adapter = _WireAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final item = (await directory.releasedReportCards(school)).cards.single;
      for (final wire in [
        jsonEncode(_card).replaceFirst('9.09', '9.09000000000000000001'),
        jsonEncode({
          ..._card,
          'attendance': [
            {'status': 'EXCUSED', 'recordedDays': 0},
          ],
        }),
        jsonEncode({
          ..._card,
          'sections': [
            {'kind': 'TEACHER_REMARKS', 'heading': 'Only remarks'},
          ],
        }),
        jsonEncode({..._card, 'templateLabel': 'Unexpected'}),
      ]) {
        adapter.wire = wire;
        await expectLater(
          directory.releasedReportCard(school, item),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
    },
  );

  test(
    'duplicate envelope versions cannot impersonate a changed release',
    () async {
      final adapter = _WireAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final item = (await directory.releasedReportCards(school)).cards.single;
      final newer = jsonEncode({..._card, 'version': 8});
      adapter.wire = newer;
      expect(await directory.releasedReportCard(school, item), isNull);
      for (final key in ['version', r'ver\u0073ion']) {
        adapter.wire = '{"$key":7,${newer.substring(1)}';
        await expectLater(
          directory.releasedReportCard(school, item),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      expect(adapter.requests.where((r) => r.path == _detail), hasLength(3));
    },
  );

  test(
    'ambiguous section headings and attendance counts fail exact release verification',
    () async {
      final adapter = _WireAdapter(standard);
      dio.httpClientAdapter = adapter;
      await signIn();
      final guardian = (await directory.reportCardChildren(
        school,
      )).children.first;
      final item = (await directory.releasedReportCards(
        school,
        child: guardian,
      )).cards.single;
      final wire = jsonEncode(_card);
      for (final bad in [
        wire.replaceFirst(
          '"heading":"School attendance"',
          r'"he\u0061ding":"Earlier", "heading":"School attendance"',
        ),
        wire.replaceFirst(
          '"recordedDays":12',
          '"recordedDays":10,"recordedDays":12',
        ),
        wire.replaceFirst(
          '"status":"EXCUSED"',
          r'"sta\u0074us":"ABSENT","status":"EXCUSED"',
        ),
        jsonEncode({..._card, 'version': 8}).replaceFirst(
          '"recordedDays":12',
          '"recordedDays":10,"recordedDays":12',
        ),
      ]) {
        expect(bad, isNot(wire));
        adapter.wire = bad;
        await expectLater(
          directory.releasedReportCard(school, item, child: guardian),
          failure(DirectoryFailureKind.invalidResponse),
        );
      }
      adapter.wire = wire;
      final valid = await directory.releasedReportCard(
        school,
        item,
        child: guardian,
      );
      expect(valid?.attendance.first.recordedDays, 12);
      expect(valid?.sections[2].heading, 'School attendance');
      expect(valid?.exams.first.points, '9.09');
      expect(
        adapter.requests.where((r) => r.path == _familyDetail),
        hasLength(5),
      );
      expect(adapter.requests.where((r) => r.path == _detail), isEmpty);
    },
  );

  test('exact report detail reads a bounded UTF-8 stream', () async {
    final adapter = _WireAdapter(standard);
    dio.httpClientAdapter = adapter;
    await signIn();
    final item = (await directory.releasedReportCards(school)).cards.single;
    final exact = await directory.releasedReportCard(school, item);
    expect(exact?.teacherRemarks, _remarks);
    expect(adapter.requests.last.responseType, ResponseType.stream);
    expect(adapter.requests.last.receiveDataWhenStatusError, isFalse);
    adapter.wire = '${adapter.wire}${' ' * (512 * 1024)}';
    final cancel = CancelToken();
    await expectLater(
      directory.releasedReportCard(school, item, cancel: cancel),
      failure(DirectoryFailureKind.invalidResponse),
    );
    expect(cancel.isCancelled, isTrue);
    expect(adapter.requests.last.path, _detail);
  });

  test(
    'same-version label drift requires a fresh linked report selection',
    () async {
      var summary = _summary(1);
      var snapshot = _card;
      final adapter = _ReportDirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _familyCards => (200, [summary]),
          _ when r.path == _familyDetail => (200, snapshot),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.reportCardChildren(
        school,
      )).children.first;
      final item = (await directory.releasedReportCards(
        school,
        child: linked,
      )).cards.single;
      for (final field in ['termLabel', 'templateLabel']) {
        summary = {..._summary(1), field: 'Revised label'};
        snapshot = {..._card, field: 'Revised label'};
        expect(
          await directory.releasedReportCard(school, item, child: linked),
          isNull,
        );
        expect(adapter.requests.where((r) => r.path == _familyDetail), isEmpty);
      }

      final refreshed = (await directory.releasedReportCards(
        school,
        child: linked,
      )).cards.single;
      final exact = await directory.releasedReportCard(
        school,
        refreshed,
        child: linked,
      );
      expect(exact?.templateLabel, 'Revised label');
      expect(exact?.studentName, 'Synthetic learner');
      expect(
        adapter.requests.where((r) => r.path == _familyDetail),
        hasLength(1),
      );
    },
  );

  test(
    'linked child shortcut binds the exact issued page and still rechecks that child',
    () async {
      final secondTarget = '$_cards/children/${child(51)['studentId']}';
      final sourceCursor = child(50)['studentId'];
      var revoked = false;
      final adapter = _ReportDirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when r.queryParameters['after'] == null => (
            200,
            List.generate(50, (i) => child(i + 1)),
          ),
          childrenPath when r.queryParameters['after'] == sourceCursor => (
            200,
            [revoked ? child(52) : child(51)],
          ),
          _ when r.path == secondTarget => (200, [_summary(1)]),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final first = await directory.myChildren(school);
      final second = await directory.myChildren(school, after: first.next);
      final selected = second.children.single;
      final before = adapter.requests.length;
      expect(
        directory.reportCardChildFromLinkedPage(school, first, selected),
        isNull,
      );
      expect(
        directory.reportCardChildFromLinkedPage(
          SchoolMembership.fromJson(otherMember),
          second,
          selected,
        ),
        isNull,
      );
      expect(
        SchoolDirectory(
          dio,
          session,
        ).reportCardChildFromLinkedPage(school, second, selected),
        isNull,
      );
      final target = directory.reportCardChildFromLinkedPage(
        school,
        second,
        selected,
      )!;
      expect(adapter.requests, hasLength(before));
      expect(
        (await directory.releasedReportCards(
          school,
          child: target,
        )).verifiedChildName,
        'Linked child 51',
      );
      expect(adapter.requests[before].queryParameters['after'], sourceCursor);
      final authorizedRead = adapter.requests.skip(before).toList();
      expect(authorizedRead.map((r) => r.path), [
        childrenPath,
        secondTarget,
        childrenPath,
      ]);
      expect(authorizedRead.last.queryParameters['after'], sourceCursor);

      revoked = true;
      await expectLater(
        directory.releasedReportCards(school, child: target),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(adapter.requests.last.path, childrenPath);
      final epoch = session.suspendProtectedReads();
      expect(
        directory.reportCardChildFromLinkedPage(school, second, selected),
        isNull,
      );
      await session.resumeProtectedReads(epoch, revalidate: false);
      expect(
        directory.reportCardChildFromLinkedPage(school, second, selected),
        isNull,
      );
      expect(
        adapter.requests.where((r) => r.path == secondTarget),
        hasLength(1),
      );
    },
  );

  test(
    'linked report page uses the freshly authorized name but details stay historical',
    () async {
      var renamed = false;
      var revoked = false;
      final adapter = _ReportDirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when revoked => (200, [child(2)]),
          childrenPath when renamed => (
            200,
            [
              {...child(1), 'displayName': 'Corrected linked learner'},
              child(2),
            ],
          ),
          _ => standard(r),
        },
      );
      dio.httpClientAdapter = adapter;
      await signIn();
      final linked = (await directory.reportCardChildren(
        school,
      )).children.first;
      expect(linked.displayName, 'Linked child 1');
      renamed = true;
      final page = await directory.releasedReportCards(school, child: linked);
      expect(page.verifiedChildName, 'Corrected linked learner');
      final detail = await directory.releasedReportCard(
        school,
        page.cards.single,
        child: linked,
      );
      expect(detail!.studentName, 'Synthetic learner');
      expect(
        (await directory.releasedReportCards(school)).verifiedChildName,
        isNull,
      );
      final reportRequests = adapter.requests
          .where((r) => r.path == _familyCards || r.path == _familyDetail)
          .length;
      revoked = true;
      await expectLater(
        directory.releasedReportCards(school, child: linked),
        failure(DirectoryFailureKind.forbidden),
      );
      expect(
        adapter.requests.where(
          (r) => r.path == _familyCards || r.path == _familyDetail,
        ),
        hasLength(reportRequests),
      );
    },
  );

  testWidgets(
    'guardian report refresh replaces the stale child name and clears denied content',
    (tester) async {
      var renamed = false;
      var revoked = false;
      final adapter = _ReportDirectoryAdapter(
        (r) => switch (r.path) {
          childrenPath when revoked => (200, [child(2)]),
          childrenPath when renamed => (
            200,
            [
              {...child(1), 'displayName': 'Corrected linked learner'},
              child(2),
            ],
          ),
          _ => standard(r),
        },
      );
      await mount(tester, adapter);
      await tapInList(tester, 'Linked report cards');
      await tapInList(tester, 'Linked child 1');
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      renamed = true;
      await tapInList(tester, 'Refresh report cards');
      expect(find.text('Oak Grove · Corrected linked learner'), findsOneWidget);
      expect(find.text('Oak Grove · Linked child 1'), findsNothing);
      expect(find.text('Synthetic term 1'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _familyDetail), isEmpty);
      revoked = true;
      await tapInList(tester, 'Refresh report cards');
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Oak Grove · Corrected linked learner'), findsNothing);
      expect(find.text('Synthetic term 1'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _familyCards),
        hasLength(2),
      );
    },
  );

  testWidgets(
    'My children goes straight to exact linked reports and Back cancels a pending proof',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var held = false;
      var reads = 0;
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path == childrenPath) {
          if (++reads == 2) {
            held = true;
            return pending.future;
          }
          return (200, [child(1)]);
        }
        return standard(r);
      });
      await mount(tester, adapter);
      await tapInList(tester, 'My children');
      final shortcut = find.text('View released report cards').hitTestable();
      await tester.scrollUntilVisible(shortcut, 125);
      await tester.tap(shortcut);
      await tester.pump();
      for (var i = 0; i < 10 && !held; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(held, isTrue);
      final proof = adapter.requests.last;
      expect(proof.path, childrenPath);
      expect(find.text('Choose a linked child'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(proof.cancelToken?.isCancelled, isTrue);
      pending.complete((200, [child(1)]));
      await tester.pumpAndSettle();
      expect(find.text('My children'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == _familyCards), isEmpty);

      await tapInList(tester, 'View released report cards');
      expect(find.text('Oak Grove · Linked child 1'), findsOneWidget);
      expect(find.text('Choose a linked child'), findsNothing);
      expect(
        adapter.requests.where((r) => r.path == _familyCards),
        hasLength(1),
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('My children'), findsOneWidget);
    },
  );

  testWidgets(
    'linked path exposes names only in chooser and marks only in detail',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 670);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final adapter = _ReportDirectoryAdapter(standard);
      await mount(tester, adapter);
      expect(adapter.requests.where((r) => r.path == childrenPath), isEmpty);
      expect(find.text('Linked child 1'), findsNothing);
      await tapInList(tester, 'Linked report cards');
      expect(find.text('Linked child 1'), findsOneWidget);
      await tapInList(tester, 'Linked child 1');
      expect(find.text('Synthetic term 1'), findsOneWidget);
      expect(find.text('Graph project'), findsNothing);
      expect(adapter.requests.where((r) => r.path == _familyDetail), isEmpty);
      await tapInList(tester, 'Synthetic term 1');
      final remarks = find.text(_remarks).hitTestable();
      await tester.scrollUntilVisible(remarks, 125);
      expect(find.text('Learning reflections'), findsOneWidget);
      final grade = find.text('Grade: A').hitTestable();
      await tester.scrollUntilVisible(grade, 125);
      expect(find.text('Points: 9.09 out of 10.50'), findsOneWidget);
      expect(find.text(child(1)['studentId']!), findsNothing);
      expect(find.text('Download'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'guardian reads a selected section without requests or losing the full report',
    (tester) async {
      final adapter = _ReportDirectoryAdapter(standard);
      await mount(tester, adapter);
      await tapInList(tester, 'Linked report cards');
      await tapInList(tester, 'Linked child 1');
      await tapInList(tester, 'Synthetic term 1');
      final requestCount = adapter.requests.length;
      await tapInList(tester, 'Attendance only');
      expect(find.text('School attendance'), findsOneWidget);
      expect(find.text('Learning reflections'), findsNothing);
      expect(find.text('Assessment details'), findsNothing);
      await tapInList(tester, 'Teacher remarks only');
      expect(find.text('Learning reflections'), findsOneWidget);
      expect(find.text('School attendance'), findsNothing);
      await tapInList(tester, 'Full report');
      expect(find.text('Learning reflections'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Assessment details'), 125);
      expect(find.text('Assessment details'), findsOneWidget);
      expect(adapter.requests, hasLength(requestCount));
    },
  );

  testWidgets(
    'own report refresh respects the chosen section without retaining pending content',
    (tester) async {
      Completer<(int, Object?)>? pending;
      var omitRemarks = false;
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path != _detail) return standard(r);
        final waiting = pending;
        if (waiting != null) return waiting.future;
        if (!omitRemarks) return standard(r);
        return (
          200,
          {
            ..._card,
            'sections': [
              {'kind': 'EXAM_RESULTS', 'heading': 'Assessment details'},
            ],
            'attendance': [],
            'teacherRemarks': null,
          },
        );
      });
      await mount(tester, adapter);
      await tapInList(tester, 'My report cards');
      await tapInList(tester, 'Synthetic term 1');
      await tapInList(tester, 'Teacher remarks only');
      expect(find.text('Learning reflections'), findsOneWidget);
      expect(find.text('Assessment details'), findsNothing);

      final receipt = Completer<(int, Object?)>();
      pending = receipt;
      final readsBefore = adapter.requests.length;
      final refresh = find.text('Refresh report card').hitTestable();
      await tester.scrollUntilVisible(
        refresh,
        -125,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(refresh);
      for (
        var i = 0;
        i < 25 && adapter.requests.length < readsBefore + 3;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.requests.skip(readsBefore).map((r) => r.path), [
        _proof,
        _cards,
        _detail,
      ]);
      expect(find.text('Learning reflections'), findsNothing);
      expect(find.text(_remarks), findsNothing);
      expect(find.text('Assessment details'), findsNothing);
      pending = null;
      receipt.complete((200, _card));
      await tester.pumpAndSettle();
      expect(find.text('Reading: Teacher remarks'), findsOneWidget);
      expect(find.text('Learning reflections'), findsOneWidget);
      expect(find.text('School attendance'), findsNothing);
      expect(find.text('Assessment details'), findsNothing);

      // A response without the chosen section must not silently broaden reading.
      omitRemarks = true;
      await tapInList(tester, 'Refresh report card', -125);
      expect(
        find.textContaining('That section is not present in this report.'),
        findsOneWidget,
      );
      expect(find.text(_remarks), findsNothing);
      expect(find.text('Assessment details'), findsNothing);
      final count = adapter.requests.length;
      await tapInList(tester, 'Full report');
      expect(find.text('Assessment details'), findsOneWidget);
      expect(adapter.requests, hasLength(count));
      expect(tester.takeException(), isNull);
    },
  );

  for (final guardian in [false, true]) {
    testWidgets(
      '${guardian ? 'guardian' : 'own'} historical report returns to its exact fresh source page',
      (tester) async {
        const historicalYear = '225b8523-8548-4c76-90d6-71bc1ac11cea';
        const matchingLabel = 'Synthetic repeated term';
        final historyTerm = _summary(51)['termId'];
        final initialRows = List.generate(50, (i) => _summary(i + 1));
        initialRows[0] = {...initialRows[0], 'termLabel': matchingLabel};
        final historical = {
          ..._summary(51),
          'yearId': historicalYear,
          'termLabel': matchingLabel,
        };
        final anchor = initialRows.last['cursor'];
        final listPath = guardian ? _familyCards : _cards;
        final currentPath =
            '/api/v1/schools/$schoolId/academic-years/$historicalYear'
            '/terms/$historyTerm/my-report-card';
        final historicalPath = guardian
            ? '$currentPath/children/${child(1)['studentId']}/exact'
            : '$currentPath/exact';
        final adapter = _ReportDirectoryAdapter((r) {
          if (r.path == listPath) {
            return r.queryParameters['after'] == anchor
                ? (200, [historical])
                : (200, initialRows);
          }
          if (r.path == historicalPath) {
            return (
              200,
              {
                ..._card,
                'termLabel': matchingLabel,
                'classLabel': 'Original classroom before promotion',
              },
            );
          }
          return standard(r);
        });
        await mount(tester, adapter);
        await tapInList(
          tester,
          guardian ? 'Linked report cards' : 'My report cards',
        );
        if (guardian) await tapInList(tester, 'Linked child 1');
        await tapInList(tester, 'Next page', 300);
        await tapInList(tester, matchingLabel);
        expect(
          find.textContaining('Original classroom before promotion'),
          findsOneWidget,
        );
        final opened = adapter.requests.lastWhere(
          (request) => request.path == historicalPath,
        );
        expect(opened.path, historicalPath);
        expect(opened.headers[_cursorHeader], historical['cursor']);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Return to first page'), findsOneWidget);
        expect(
          find.textContaining('Original classroom before promotion'),
          findsNothing,
        );
        final listRead = adapter.requests.lastWhere((r) => r.path == listPath);
        expect(listRead.queryParameters, {'limit': 50, 'after': anchor});
        expect(adapter.requests.last.path, guardian ? childrenPath : listPath);
        expect(
          adapter.requests.where((r) => r.path == historicalPath),
          hasLength(1),
        );

        await tapInList(tester, matchingLabel);
        expect(
          find.textContaining('Original classroom before promotion'),
          findsOneWidget,
        );
        expect(
          adapter.requests.where((r) => r.path == historicalPath),
          hasLength(2),
        );
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        await tapInList(
          tester,
          guardian ? 'Linked child 1' : 'My report cards',
        );
        final reset = adapter.requests.lastWhere((r) => r.path == listPath);
        expect(reset.queryParameters, {'limit': 50});
        expect(adapter.requests.last.path, guardian ? childrenPath : listPath);
      },
    );
  }

  testWidgets(
    'same-session workspace controller replacement drops the restored report page',
    (tester) async {
      final first = List.generate(50, (i) => _summary(i + 1));
      final later = _summary(51);
      final originalAfter = first.last['cursor'];
      final laterPath = _detail.replaceFirst(
        '/terms/$_term/',
        '/terms/${later['termId']}/',
      );
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path == _cards) {
          return r.queryParameters['after'] == originalAfter
              ? (200, [later])
              : (200, first);
        }
        if (r.path == laterPath) {
          return (200, {..._card, 'termLabel': later['termLabel']});
        }
        return standard(r);
      });
      await mount(tester, adapter);
      await tapInList(tester, 'My report cards');
      await tapInList(tester, 'Next page', 300);
      await tapInList(tester, 'Synthetic term 51');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Return to first page'), findsOneWidget);
      expect(adapter.requests.last.queryParameters['after'], originalAfter);

      final provider = ProviderScope.containerOf(
        tester.element(find.byType(EduverseApp)),
        listen: false,
      );
      final generation = session.generation;
      final epoch = session.protectedReadEpoch;
      final before = adapter.requests.length;
      provider.updateOverrides([
        workspaceProvider.overrideWithValue(
          WorkspaceRuntime(session, SchoolDirectory(dio, session)),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(session.generation, generation);
      expect(session.protectedReadEpoch, epoch);
      expect(find.text('Your schools'), findsOneWidget);
      expect(find.text('Synthetic term 51'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => r.path), [_memberships]);

      await tapInList(tester, 'Oak Grove');
      await tapInList(tester, 'My report cards');
      expect(adapter.requests.last.path, _cards);
      expect(adapter.requests.last.queryParameters, {'limit': 50});
      expect(find.text('Return to first page'), findsNothing);
      expect(adapter.requests.where((r) => r.path == laterPath), hasLength(1));
    },
  );

  for (final ranged in [false, true]) {
    testWidgets(
      'own exact report hides ${ranged ? 'ranged 200' : '206'} before retry',
      (tester) async {
        final adapter = _DetailEnvelopeAdapter(standard, ranged: ranged);
        await mount(tester, adapter);
        await tapInList(tester, 'My report cards');
        await tapInList(tester, 'Synthetic term 1');
        expect(find.text('Report card could not be verified'), findsOneWidget);
        expect(find.text('Learning reflections'), findsNothing);
        expect(find.text('Released report card not available'), findsNothing);
        expect(find.text(_remarks), findsNothing);

        adapter.incomplete = false;
        final start = adapter.requests.length;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(find.text('Learning reflections'), findsOneWidget);
        expect(adapter.requests.skip(start).map((r) => r.path), [
          _proof,
          _cards,
          _detail,
        ]);
        final reads = adapter.requests.where((r) => r.path == _detail);
        expect(reads, hasLength(2));
        for (final read in reads) {
          expect(read.queryParameters, isEmpty);
          expect(read.headers[_cursorHeader], _summary(1)['cursor']);
          expect(read.headers[_versionHeader], '7');
          expect(read.method, 'GET');
        }
        expect(adapter.requests.where((r) => r.path == _legacyDetail), isEmpty);
        expect(adapter.requests.where((r) => r.path == _familyDetail), isEmpty);
      },
    );
  }

  for (final ranged in [false, true]) {
    for (final incompletePath in [_proof, _cards]) {
      final gate = incompletePath == _proof ? 'learner identity' : 'summary';
      testWidgets('own selected report rejects '
          '${ranged ? 'ranged 200' : '206'} $gate before detail', (
        tester,
      ) async {
        final adapter = _ReportProofEnvelopeAdapter(standard, ranged: ranged);
        await mount(tester, adapter);
        await tapInList(tester, 'My report cards');
        expect(find.text('Synthetic term 1'), findsOneWidget);
        expect(adapter.requests.where((r) => r.path == _detail), isEmpty);

        adapter.incompletePath = incompletePath;
        final opening = adapter.requests.length;
        await tapInList(tester, 'Synthetic term 1');
        expect(find.text('Report card could not be verified'), findsOneWidget);
        expect(find.text('Learning reflections'), findsNothing);
        expect(find.text('Released report card not available'), findsNothing);
        expect(find.text(_remarks), findsNothing);
        expect(
          adapter.requests.skip(opening).map((r) => r.path),
          incompletePath == _proof ? [_proof] : [_proof, _cards],
        );

        adapter.incompletePath = null;
        final retry = adapter.requests.length;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(find.text('Learning reflections'), findsOneWidget);
        final requests = adapter.requests.skip(retry).toList();
        expect(requests.map((r) => r.path), [_proof, _cards, _detail]);
        expect(requests[1].queryParameters, {'limit': 50});
        expect(requests.last.queryParameters, isEmpty);
        expect(requests.last.headers[_cursorHeader], _summary(1)['cursor']);
        expect(requests.last.headers[_versionHeader], '7');
        expect(adapter.requests.where((r) => r.path == _detail), hasLength(1));
        expect(adapter.requests.where((r) => r.path == _legacyDetail), isEmpty);
        expect(adapter.requests.where((r) => r.path == _familyDetail), isEmpty);
      });
    }
  }

  for (final ranged in [false, true]) {
    testWidgets(
      'guardian detail hides ${ranged ? 'ranged 200' : '206'} and retries the same child and report page',
      (tester) async {
        final firstPage = List.generate(50, (i) => _summary(i + 1));
        final after = firstPage.last['cursor'];
        final selected = _summary(51);
        final selectedLabel = selected['termLabel'] as String;
        final exactDetailPath = _familyDetail.replaceFirst(
          '/terms/$_term/',
          '/terms/${selected['termId']}/',
        );
        const privateClass = 'Synthetic captured guardian classroom';
        final adapter = _DetailEnvelopeAdapter(
          (r) => r.path == _familyCards
              ? (
                  200,
                  r.queryParameters['after'] == after ? [selected] : firstPage,
                )
              : standard(r),
          ranged: ranged,
          detailPath: exactDetailPath,
          detail: {
            ..._card,
            'termLabel': selectedLabel,
            'classLabel': privateClass,
          },
        );
        await mount(tester, adapter);
        await tapInList(tester, 'Linked report cards');
        await tapInList(tester, 'Linked child 1');
        await tapInList(tester, 'Next page', 300);
        expect(find.text(selectedLabel), findsOneWidget);

        final beforeDetail = adapter.requests.length;
        await tapInList(tester, selectedLabel);
        expect(find.text('Report card could not be verified'), findsOneWidget);
        expect(find.text('Released report card not available'), findsNothing);
        expect(find.textContaining(privateClass), findsNothing);
        expect(find.text('Synthetic learner'), findsNothing);
        expect(find.text('Learning reflections'), findsNothing);
        expect(find.text('Graph project'), findsNothing);
        expect(find.text(_remarks), findsNothing);
        expect(find.text('Download'), findsNothing);

        final beforeRetry = adapter.requests.length;
        adapter.incomplete = false;
        await tester.pumpAndSettle();
        expect(adapter.requests, hasLength(beforeRetry));
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();

        expect(find.textContaining(privateClass), findsOneWidget);
        expect(find.text('Learning reflections'), findsOneWidget);
        expect(find.text('Report card could not be verified'), findsNothing);
        expect(find.text('Download'), findsNothing);

        final detailReads = adapter.requests.skip(beforeDetail).toList();
        expect(detailReads.map((r) => r.path), [
          childrenPath,
          _familyCards,
          exactDetailPath,
          childrenPath,
          _familyCards,
          exactDetailPath,
          childrenPath,
        ]);
        for (final offset in [0, 3]) {
          expect(detailReads[offset].queryParameters, {'limit': 50});
          expect(detailReads[offset + 1].queryParameters, {
            'limit': 50,
            'after': after,
          });
          final detail = detailReads[offset + 2];
          expect(detail.queryParameters, isEmpty);
          expect(detail.headers[_cursorHeader], selected['cursor']);
          expect(
            detail.headers[_versionHeader],
            selected['version'].toString(),
          );
        }
        expect(detailReads.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'own report withdrawal announces the unavailable heading without recycling private content',
    (tester) async {
      const unavailable = 'Released report card not available';
      var withdraw = false;
      var denied = false;
      final adapter = _ReportDirectoryAdapter(
        (r) => switch (r.path) {
          _proof when denied => (404, null),
          _detail when withdraw => (404, null),
          _ => standard(r),
        },
      );
      await mount(tester, adapter);
      await tapInList(tester, 'My report cards');
      await tapInList(tester, 'Synthetic term 1');
      expect(find.text('Learning reflections'), findsOneWidget);
      await tapInList(tester, 'Teacher remarks only');
      withdraw = true;
      var before = adapter.requests.length;
      await tapInList(tester, 'Refresh report card');
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _proof,
        _cards,
        _detail,
      ]);
      final heading = find.text(unavailable);
      expect(heading, findsOneWidget);
      final semantics = tester.ensureSemantics();
      try {
        expect(
          tester.semantics.find(heading),
          isSemantics(
            label: unavailable,
            isHeader: true,
            isLiveRegion: true,
            hasTapAction: false,
          ),
        );
      } finally {
        semantics.dispose();
      }
      expect(find.text('Teacher remarks only'), findsNothing);
      expect(find.text('Learning reflections'), findsNothing);
      await tapInList(tester, 'Back to report cards');
      expect(find.text('Synthetic term 1'), findsOneWidget);
      expect(heading, findsNothing);

      denied = true;
      before = adapter.requests.length;
      await tapInList(tester, 'Synthetic term 1');
      expect(adapter.requests.skip(before).map((r) => r.path), [_proof]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(heading, findsNothing);
    },
  );

  for (final problem in ['revoked', 'public-cache']) {
    testWidgets(
      'guardian refresh holds a valid report if the fresh child proof is $problem',
      (tester) async {
        Completer<(int, Object?)>? confirmLink;
        var waitingForLink = false;
        final adapter = _ReportDirectoryAdapter((request) {
          if (request.path == _familyDetail && confirmLink != null) {
            waitingForLink = true;
            return (200, _card);
          }
          if (request.path == childrenPath && waitingForLink) {
            return confirmLink!.future;
          }
          return standard(request);
        });
        dio.interceptors.add(
          InterceptorsWrapper(
            onResponse: (response, handler) {
              if (waitingForLink &&
                  problem == 'public-cache' &&
                  response.requestOptions.path == childrenPath) {
                response.headers.set('Cache-Control', 'public, no-store');
              }
              handler.next(response);
            },
          ),
        );
        await mount(tester, adapter);
        await tapInList(tester, 'Linked report cards');
        await tapInList(tester, 'Linked child 1');
        await tapInList(tester, 'Synthetic term 1');
        expect(find.text('Learning reflections'), findsOneWidget);

        final cut = adapter.requests.length;
        final proof = confirmLink = Completer<(int, Object?)>();
        await tester.tap(find.text('Refresh report card').hitTestable());
        for (var i = 0; i < 40 && adapter.requests.length < cut + 4; i++) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        final reads = adapter.requests.skip(cut).toList();
        expect(reads.map((r) => r.path), [
          childrenPath,
          _familyCards,
          _familyDetail,
          childrenPath,
        ]);
        expect(reads.last.queryParameters, reads.first.queryParameters);
        expect(reads[2].headers[_versionHeader], '7');
        expect(find.text('Learning reflections'), findsNothing);
        expect(find.text(_remarks), findsNothing);

        final revoked = problem == 'revoked';
        proof.complete((200, [child(revoked ? 2 : 1)]));
        await tester.pumpAndSettle();
        expect(
          find.text(
            revoked
                ? 'Access no longer available'
                : 'Report card could not be verified',
          ),
          findsOneWidget,
        );
        expect(find.text('Learning reflections'), findsNothing);
        expect(find.text(_remarks), findsNothing);
        expect(find.text('Try again'), revoked ? findsNothing : findsOneWidget);
        expect(adapter.requests, hasLength(cut + 4));
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'guardian report refresh announces unavailable content without claiming a revoked link',
    (tester) async {
      const unavailable = 'Released report card not available';
      Completer<(int, Object?)>? pending;
      var denied = false;
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path == childrenPath && denied) return (200, [child(2)]);
        final waiting = pending;
        if (r.path == _familyDetail && waiting != null) {
          return waiting.future;
        }
        return standard(r);
      });
      await mount(tester, adapter);
      await tapInList(tester, 'Linked report cards');
      await tapInList(tester, 'Linked child 1');
      await tapInList(tester, 'Synthetic term 1');
      expect(find.text('Learning reflections'), findsOneWidget);

      final response = Completer<(int, Object?)>();
      pending = response;
      var before = adapter.requests.length;
      final refresh = find.text('Refresh report card').hitTestable();
      await tester.tap(refresh);
      for (var i = 0; i < 25 && adapter.requests.length < before + 3; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.requests.skip(before).map((r) => r.path), [
        childrenPath,
        _familyCards,
        _familyDetail,
      ]);
      expect(find.text(unavailable), findsNothing);
      expect(find.text('Learning reflections'), findsNothing);
      expect(find.text(_remarks), findsNothing);
      pending = null;
      response.complete((404, null));
      await tester.pumpAndSettle();

      final heading = find.text(unavailable);
      expect(heading, findsOneWidget);
      final semantics = tester.ensureSemantics();
      try {
        expect(
          tester.semantics.find(heading),
          isSemantics(
            label: unavailable,
            isHeader: true,
            isLiveRegion: true,
            hasTapAction: false,
          ),
        );
      } finally {
        semantics.dispose();
      }
      expect(find.text('Access no longer available'), findsNothing);
      expect(find.text('Learning reflections'), findsNothing);
      expect(find.text(_remarks), findsNothing);

      before = adapter.requests.length;
      await tapInList(tester, 'Back to report cards');
      expect(adapter.requests.skip(before).map((r) => r.path), [
        childrenPath,
        _familyCards,
        childrenPath,
      ]);
      expect(find.text('Synthetic term 1'), findsOneWidget);
      expect(heading, findsNothing);

      denied = true;
      before = adapter.requests.length;
      await tapInList(tester, 'Synthetic term 1');
      expect(adapter.requests.skip(before).map((r) => r.path), [childrenPath]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(heading, findsNothing);
      expect(find.text(_remarks), findsNothing);
    },
  );

  testWidgets(
    'guardian retry rechecks the exact historical page and never switches to another learner',
    (tester) async {
      const historicalYear = '225b8523-8548-4c76-90d6-71bc1ac11cea';
      const historicalTerm = 'Synthetic original-year term';
      const classLabel = 'Synthetic original classroom';
      final first = List.generate(50, (i) => _summary(i + 1));
      final historical = {
        ..._summary(51),
        'yearId': historicalYear,
        'termLabel': historicalTerm,
      };
      final after = first.last['cursor'];
      final exactReport =
          '/api/v1/schools/$schoolId/academic-years/$historicalYear'
          '/terms/${historical['termId']}/my-report-card/children/${child(1)['studentId']}/exact';
      final otherReports = '$_cards/children/${child(2)['studentId']}';
      var unavailable = false;
      var revoked = false;
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path == childrenPath && revoked) return (200, [child(2)]);
        if (r.path == _familyCards) {
          return r.queryParameters['after'] == after
              ? (200, [historical])
              : (200, first);
        }
        if (r.path == exactReport) {
          return unavailable
              ? (503, null)
              : (
                  200,
                  {
                    ..._card,
                    'termLabel': historicalTerm,
                    'classLabel': classLabel,
                  },
                );
        }
        if (r.path == otherReports) return (200, []);
        return standard(r);
      });
      await mount(tester, adapter);
      await tapInList(tester, 'Linked report cards');
      await tapInList(tester, 'Linked child 1');
      await tapInList(tester, 'Next page', 300);
      await tapInList(tester, historicalTerm);
      expect(find.textContaining(classLabel), findsOneWidget);

      Future<void> failRefresh() async {
        unavailable = true;
        final before = adapter.requests.length;
        await tapInList(tester, 'Refresh report card');
        expect(adapter.requests.skip(before).map((r) => r.path), [
          childrenPath,
          _familyCards,
          exactReport,
        ]);
        expect(find.text('Report card could not be verified'), findsOneWidget);
        expect(find.textContaining(classLabel), findsNothing);
        expect(find.text(_remarks), findsNothing);
      }

      await failRefresh();
      unavailable = false;
      var before = adapter.requests.length;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(before).map((r) => r.path), [
        childrenPath,
        _familyCards,
        exactReport,
        childrenPath,
      ]);
      expect(adapter.requests[before + 1].queryParameters, {
        'limit': 50,
        'after': after,
      });
      expect(find.textContaining(classLabel), findsOneWidget);

      await failRefresh();
      revoked = true;
      before = adapter.requests.length;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(adapter.requests.skip(before).map((r) => r.path), [childrenPath]);
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.textContaining(classLabel), findsNothing);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text('Linked child 2'), findsOneWidget);
      expect(adapter.requests.where((r) => r.path == otherReports), isEmpty);
      await tapInList(tester, 'Linked child 2');
      final sibling = adapter.requests.lastWhere((r) => r.path == otherReports);
      expect(sibling.queryParameters, {'limit': 50});
      expect(adapter.requests.last.path, childrenPath);
      expect(find.textContaining(classLabel), findsNothing);
      expect(find.text(_remarks), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  for (final nextPage in [false, true]) {
    testWidgets(
      'linked report list withholds rows after in-flight unlink (next: $nextPage)',
      (tester) async {
        final first = List.generate(50, (i) => _summary(i + 1));
        const hiddenTerm = 'Synthetic term received after unlink';
        const hiddenTemplate = 'Synthetic template received after unlink';
        var linked = true;
        final adapter = _ReportDirectoryAdapter((r) {
          if (r.path == childrenPath && !linked) return (200, [child(2)]);
          if (r.path == _familyCards) {
            if (nextPage && r.queryParameters['after'] == null) {
              return (200, first);
            }
            linked = false;
            return (
              200,
              [
                {
                  ..._summary(51),
                  'termLabel': hiddenTerm,
                  'templateLabel': hiddenTemplate,
                },
              ],
            );
          }
          return standard(r);
        });
        await mount(tester, adapter);
        await tapInList(tester, 'Linked report cards');
        if (nextPage) {
          await tapInList(tester, 'Linked child 1');
          expect(find.text('Synthetic term 1'), findsOneWidget);
        }

        final before = adapter.requests.length;
        if (nextPage) {
          await tapInList(tester, 'Next page', 300);
        } else {
          await tapInList(tester, 'Linked child 1');
        }
        expect(find.text('Access no longer available'), findsOneWidget);
        expect(find.textContaining('Linked child 1'), findsNothing);
        expect(find.text('Synthetic term 1'), findsNothing);
        expect(find.text(hiddenTerm), findsNothing);
        expect(find.textContaining(hiddenTemplate), findsNothing);
        expect(find.text('Check report availability'), findsNothing);
        final attempted = adapter.requests.skip(before).toList();
        expect(attempted.map((r) => r.path), [
          childrenPath,
          _familyCards,
          childrenPath,
        ]);
        expect(attempted[1].queryParameters, {
          'limit': 50,
          if (nextPage) 'after': first.last['cursor'],
        });
        expect(attempted.first.queryParameters, attempted.last.queryParameters);
        expect(attempted.every((r) => r.method == 'GET'), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scenario in [
    'same report',
    'another report',
    'late unlink',
    'unlink during offer',
  ]) {
    testWidgets(
      'linked report replacement requires explicit exact selection: $scenario',
      (tester) async {
        final original = _summary(1);
        var updated = false;
        var revoked = false;
        final adapter = _ReportDirectoryAdapter((r) {
          if (r.path == childrenPath && revoked) return (200, [child(2)]);
          if (r.path == _familyCards) {
            if (!updated) return (200, [original]);
            if (scenario == 'unlink during offer') revoked = true;
            return (
              200,
              [
                {
                  ...original,
                  'version': 8,
                  if (scenario == 'another report')
                    'cursor': _summary(2)['cursor'],
                },
              ],
            );
          }
          if (r.path == _familyDetail) {
            expect(r.headers[_cursorHeader], original['cursor']);
            expect(r.headers[_versionHeader], '8');
            return (200, {..._card, 'version': 8});
          }
          return standard(r);
        });
        await mount(tester, adapter);
        await tapInList(tester, 'Linked report cards');
        await tapInList(tester, 'Linked child 1');

        updated = true;
        final before = adapter.requests.length;
        await tapInList(tester, 'Synthetic term 1');
        expect(adapter.requests.skip(before).map((r) => r.path), [
          childrenPath,
          _familyCards,
          if (scenario != 'another report') childrenPath,
        ]);
        expect(find.text(_remarks), findsNothing);
        if (scenario == 'unlink during offer') {
          expect(find.text('Access no longer available'), findsOneWidget);
          expect(find.text('A newer report version is available'), findsNothing);
          expect(find.text('Open newly released version'), findsNothing);
          expect(
            adapter.requests.where((r) => r.path == _familyDetail),
            isEmpty,
          );
          return;
        }
        if (scenario == 'another report') {
          expect(find.text('Open newly released version'), findsNothing);
          expect(
            find.text('Released report card not available'),
            findsOneWidget,
          );
          return;
        }

        expect(
          find.text('A newer report version is available'),
          findsOneWidget,
        );
        revoked = scenario == 'late unlink';
        final explicit = adapter.requests.length;
        await tester.tap(find.text('Open newly released version'));
        await tester.pumpAndSettle();
        expect(adapter.requests.skip(explicit).map((r) => r.path), [
          childrenPath,
          if (!revoked) ...[_familyCards, _familyDetail, childrenPath],
        ]);
        if (revoked) {
          expect(find.text('Access no longer available'), findsOneWidget);
          expect(find.text(_remarks), findsNothing);
        } else {
          expect(find.textContaining('Released version: 8'), findsOneWidget);
        }
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'same guardian school switch suppresses a deferred exact report with colliding local identity',
    (tester) async {
      const oakChild = 'Oak synthetic linked learner';
      const cedarChild = 'Cedar synthetic linked learner';
      const oakRemarks = 'Oak private synthetic report remark';
      const cedarRemarks = 'Cedar private synthetic report remark';
      final sameChild = child(1);
      final sharedRow = _summary(1);
      final oakExact = Completer<(int, Object?)>();
      final cedarExact = Completer<(int, Object?)>();
      final cedarCards = _familyCards.replaceFirst(schoolId, anotherSchoolId);
      final cedarDetail = _familyDetail.replaceFirst(schoolId, anotherSchoolId);
      final adapter = _ReportDirectoryAdapter(
        (r) => switch (r.path) {
          _memberships => (200, [activeMember, otherMember]),
          childrenPath => (
            200,
            [
              {...sameChild, 'displayName': oakChild},
            ],
          ),
          otherChildrenPath => (
            200,
            [
              {...sameChild, 'displayName': cedarChild},
            ],
          ),
          _ when r.path == _familyCards || r.path == cedarCards => (
            200,
            [sharedRow],
          ),
          _ when r.path == _familyDetail => oakExact.future,
          _ when r.path == cedarDetail => cedarExact.future,
          _ => (404, null),
        },
        otherPrivateReportList: cedarCards,
      );

      Future<RequestOptions> openPending(String path) async {
        final entry = find.text('Synthetic term 1').hitTestable();
        expect(entry, findsOneWidget);
        await tester.tap(entry);
        for (
          var i = 0;
          i < 40 && !adapter.requests.any((r) => r.path == path);
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        final exact = adapter.requests.singleWhere((r) => r.path == path);
        expect(exact.headers[_cursorHeader], sharedRow['cursor']);
        expect(exact.headers[_versionHeader], sharedRow['version'].toString());
        expect(exact.cancelToken?.isCancelled, isFalse);
        return exact;
      }

      Future<void> back() async {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }

      await mount(tester, adapter);
      final signedGeneration = session.generation;
      final signedEpoch = session.protectedReadEpoch;
      await tapInList(tester, 'Linked report cards');
      await tapInList(tester, oakChild);
      final former = await openPending(_familyDetail);
      expect(find.text(oakRemarks), findsNothing);

      await back(); // Exact report → linked child's report history.
      expect(former.cancelToken?.isCancelled, isTrue);
      expect(oakExact.isCompleted, isFalse);
      await back(); // Report history → linked child chooser.
      await back(); // Linked child chooser → school features.
      await back(); // School features → school chooser.
      expect(find.text('Your schools'), findsOneWidget);
      await tapInList(tester, 'Cedar Creek');
      await tapInList(tester, 'Linked report cards');
      expect(find.text(oakChild), findsNothing);
      await tapInList(tester, cedarChild);

      final current = await openPending(cedarDetail);
      expect(oakExact.isCompleted, isFalse);
      expect(cedarExact.isCompleted, isFalse);
      expect(find.text(oakRemarks), findsNothing);
      expect(find.text(cedarRemarks), findsNothing);

      cedarExact.complete((200, {..._card, 'teacherRemarks': cedarRemarks}));
      await tester.pumpAndSettle();
      expect(find.text(cedarRemarks), findsOneWidget);
      expect(find.text(oakRemarks), findsNothing);
      expect(current.cancelToken?.isCancelled, isFalse);
      expect(session.generation, signedGeneration);
      expect(session.protectedReadEpoch, signedEpoch);
      final requestCount = adapter.requests.length;

      oakExact.complete((200, {..._card, 'teacherRemarks': oakRemarks}));
      await tester.pumpAndSettle();
      expect(find.text(oakRemarks), findsNothing);
      expect(find.text(cedarRemarks), findsOneWidget);
      expect(adapter.requests, hasLength(requestCount));
      expect(
        adapter.requests
            .where((r) => r.path.contains('/my-report-card/'))
            .map((r) => r.path),
        [_familyDetail, cedarDetail],
      );
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'return from one child restores its fresh chooser page for a sibling and never crosses denial or privacy reset',
    (tester) async {
      final firstPage = List.generate(50, (i) => child(i + 1));
      final anchor = firstPage.last['studentId']!;
      final firstSibling = '$_cards/children/${child(51)['studentId']}';
      final secondSibling = '$_cards/children/${child(52)['studentId']}';
      var laterDenied = false;
      final adapter = _ReportDirectoryAdapter((r) {
        if (r.path == childrenPath) {
          return r.queryParameters['after'] == anchor
              ? laterDenied
                    ? (403, null)
                    : (200, [child(51), child(52)])
              : (200, firstPage);
        }
        if (r.path == firstSibling) return (200, [_summary(1)]);
        if (r.path == secondSibling) return (200, [_summary(2)]);
        return standard(r);
      });
      await mount(tester, adapter);
      await tapInList(tester, 'Linked report cards');
      await tapInList(tester, 'Next page', 300);
      await tapInList(tester, 'Linked child 51');
      expect(find.text('Oak Grove · Linked child 51'), findsOneWidget);
      expect(find.text('Synthetic term 1'), findsOneWidget);

      final readsBeforeBack = adapter.requests.length;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests
            .skip(readsBeforeBack)
            .map((r) => [r.path, r.queryParameters]),
        [
          [
            childrenPath,
            {'limit': 50, 'after': anchor},
          ],
        ],
      );
      expect(find.text('Return to first page'), findsOneWidget);
      expect(find.text('Synthetic term 1'), findsNothing);
      await tapInList(tester, 'Linked child 52');
      expect(find.text('Oak Grove · Linked child 52'), findsOneWidget);
      expect(find.text('Oak Grove · Linked child 51'), findsNothing);
      expect(find.text('Synthetic term 2'), findsOneWidget);
      final siblingRead = adapter.requests.lastWhere(
        (r) => r.path == secondSibling,
      );
      expect(siblingRead.queryParameters, {'limit': 50});
      expect(adapter.requests.last.path, childrenPath);
      expect(adapter.requests.last.queryParameters['after'], anchor);
      expect(
        adapter.requests.where((r) => r.path == firstSibling),
        hasLength(1),
      );

      laterDenied = true;
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Access no longer available'), findsOneWidget);
      expect(find.text('Linked child 52'), findsNothing);
      expect(find.text('Synthetic term 2'), findsNothing);
      expect(find.text('Retry'), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tapInList(tester, 'Oak Grove');
      final restored = adapter.requests.length;
      await tapInList(tester, 'Linked report cards');
      expect(
        adapter.requests.skip(restored).map((r) => [r.path, r.queryParameters]),
        [
          [
            childrenPath,
            {'limit': 50},
          ],
        ],
      );
      expect(find.text('Linked child 1'), findsOneWidget);
      expect(find.text('Return to first page'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'privacy lock cancels pending details and never restores the report',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      final adapter = _ReportDirectoryAdapter(
        (r) => r.path == _detail ? pending.future : standard(r),
      );
      await mount(tester, adapter);
      await tapInList(tester, 'My report cards');
      final selection = find.text('Synthetic term 1').hitTestable();
      await tester.scrollUntilVisible(selection, 120);
      await tester.tap(selection);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final request = adapter.requests.last;
      expect(request.path, _detail);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete((200, _card));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Learning reflections'), findsNothing);
      expect(find.text(_remarks), findsNothing);
    },
  );

  for (final ranged in [false, true]) {
    testWidgets(
      'linked report chooser and exact report reject incomplete audience proof (ranged: $ranged)',
      (tester) async {
        final later = child(51);
        final laterName = later['displayName']!;
        final laterId = later['studentId']!;
        final after = child(50)['studentId'];
        final listed = '$_cards/children/$laterId';
        final exact = '$_legacyDetail/children/$laterId/exact';
        var linked = true;
        final adapter = _ReportProofEnvelopeAdapter(
          (r) => switch (r.path) {
            childrenPath => (
              200,
              r.queryParameters['after'] == null
                  ? List.generate(50, (i) => child(i + 1))
                  : linked
                  ? [later]
                  : [],
            ),
            _ when r.path == listed => (200, [_summary(1)]),
            _ when r.path == exact => (200, _card),
            _ => standard(r),
          },
          ranged: ranged,
        );
        await mount(tester, adapter);
        await tapInList(tester, 'Linked report cards');
        expect(find.text('Linked child 1'), findsOneWidget);
        adapter.incompletePath = childrenPath;
        final next = adapter.requests.length;
        await tapInList(tester, 'Next page', 300);
        expect(
          find.text('Linked children could not be verified'),
          findsOneWidget,
        );
        expect(find.text(laterName), findsNothing);
        expect(adapter.requests.skip(next).map((r) => r.path), [childrenPath]);

        adapter.incompletePath = null;
        await tapInList(tester, 'Try again');
        expect(find.text(laterName), findsOneWidget);
        expect(adapter.requests.last.queryParameters, {
          'limit': 50,
          'after': after,
        });
        adapter.incompletePath = childrenPath;
        final listStart = adapter.requests.length;
        await tapInList(tester, laterName);
        expect(find.text('Report cards could not be verified'), findsOneWidget);
        expect(find.textContaining(laterName), findsNothing);
        expect(find.text('Check report availability'), findsNothing);
        expect(adapter.requests.skip(listStart).map((r) => r.path), [
          childrenPath,
        ]);

        adapter.incompletePath = null;
        await tapInList(tester, 'Try again');
        expect(find.text('Synthetic term 1'), findsOneWidget);
        expect(adapter.requests.skip(listStart + 1).map((r) => r.path), [
          childrenPath,
          listed,
          childrenPath,
        ]);
        adapter.incompletePath = childrenPath;
        final detailStart = adapter.requests.length;
        await tapInList(tester, 'Synthetic term 1');
        expect(find.text('Report card could not be verified'), findsOneWidget);
        expect(find.text('Learning reflections'), findsNothing);
        expect(find.text(_remarks), findsNothing);
        expect(adapter.requests.skip(detailStart).map((r) => r.path), [
          childrenPath,
        ]);

        adapter.incompletePath = null;
        await tapInList(tester, 'Try again');
        expect(find.text('Learning reflections'), findsOneWidget);
        final recovered = adapter.requests.skip(detailStart + 1).toList();
        expect(recovered.map((r) => r.path), [
          childrenPath,
          listed,
          exact,
          childrenPath,
        ]);
        expect(recovered[2].headers[_cursorHeader], _summary(1)['cursor']);
        expect(recovered[2].headers[_versionHeader], '7');

        linked = false;
        final revoke = adapter.requests.length;
        await tapInList(tester, 'Refresh report card');
        expect(find.text('Access no longer available'), findsOneWidget);
        expect(find.text('Learning reflections'), findsNothing);
        expect(find.text(_remarks), findsNothing);
        expect(adapter.requests.skip(revoke).map((r) => r.path), [
          childrenPath,
        ]);
        for (final request
            in adapter.requests.where((r) => r.path == childrenPath).skip(1)) {
          expect(request.queryParameters, {'limit': 50, 'after': after});
        }
        expect(
          adapter.requests.where(
            (r) => r.path == _detail || r.path == _legacyFamilyDetail,
          ),
          isEmpty,
        );
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final proof in const {
    '206': _GuardianListEnvelope.partial,
    'ranged 200': _GuardianListEnvelope.ranged,
    'missing privacy policy': _GuardianListEnvelope.missingPrivacy,
    'contradictory cache policy': _GuardianListEnvelope.publicCache,
  }.entries) {
    testWidgets(
      'linked report list retries the same child page after ${proof.key}',
      (tester) async {
        final adapter = _GuardianListEnvelopeAdapter(
          (r) => r.path == _familyCards
              ? (200, List.generate(50, (i) => _summary(i + 1)))
              : standard(r),
          problem: proof.value,
        );
        await mount(tester, adapter);
        await tapInList(tester, 'Linked report cards');
        await tapInList(tester, 'Linked child 1');
        expect(find.text('Check report availability'), findsOneWidget);

        await tapInList(tester, 'Next page', 300);
        expect(find.text('Report cards could not be verified'), findsOneWidget);
        expect(find.text('Synthetic term 51'), findsNothing);
        expect(find.text('Check report availability'), findsNothing);
        expect(
          find.text('No more released report cards were found.'),
          findsNothing,
        );

        final beforeRetry = adapter.requests.length;
        adapter.incomplete = false;
        await tester.pumpAndSettle();
        expect(adapter.requests, hasLength(beforeRetry));
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();

        expect(find.text('Synthetic term 52'), findsOneWidget);
        expect(find.text('Synthetic term 51'), findsNothing);
        expect(find.text('Check report availability'), findsOneWidget);
        final requests = adapter.requests
            .where((r) => r.path.startsWith('$_cards/children/'))
            .toList();
        expect(requests.map((r) => r.path), [
          _familyCards,
          _familyCards,
          _familyCards,
        ]);
        expect(requests.map((r) => r.queryParameters), [
          {'limit': 50},
          {'limit': 50, 'after': _summary(50)['cursor']},
          {'limit': 50, 'after': _summary(50)['cursor']},
        ]);
        expect(
          adapter.requests.any(
            (r) =>
                r.path.contains('/terms/') ||
                r.path.contains('/my-report-card-availability'),
          ),
          isFalse,
        );
        expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }

  testWidgets(
    'an already selected linked report needs a fresh private history proof before detail',
    (tester) async {
      final selected = _summary(52);
      final label = selected['termLabel'] as String;
      final exact = _familyDetail.replaceFirst(
        '/terms/$_term/',
        '/terms/${selected['termId']}/',
      );
      final wire = _GuardianListEnvelopeAdapter(
        (r) => switch (r.path) {
          _ when r.path == _familyCards => (
            200,
            List.generate(50, (i) => _summary(i + 1)),
          ),
          _ when r.path == exact => (200, {..._card, 'termLabel': label}),
          _ => standard(r),
        },
        problem: _GuardianListEnvelope.missingPrivacy,
        incompleteRow: 52,
      )..incomplete = false;
      await mount(tester, wire);
      await tapInList(tester, 'Linked report cards');
      await tapInList(tester, 'Linked child 1');
      await tapInList(tester, 'Next page', 300);
      expect(find.text(label), findsOneWidget);

      wire.incomplete = true;
      final beforeOpen = wire.requests.length;
      await tapInList(tester, label);
      expect(find.text('Report card could not be verified'), findsOneWidget);
      expect(find.text('Released report card not available'), findsNothing);
      expect(find.text('Learning reflections'), findsNothing);
      expect(wire.requests.skip(beforeOpen).map((r) => r.path), [
        childrenPath,
        _familyCards,
      ]);

      wire.incomplete = false;
      await tester.pumpAndSettle();
      expect(wire.requests.length, beforeOpen + 2);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Learning reflections'), findsOneWidget);
      final actual = wire.requests.skip(beforeOpen).toList();
      expect(actual.map((r) => r.path), [
        childrenPath,
        _familyCards,
        childrenPath,
        _familyCards,
        exact,
        childrenPath,
      ]);
      for (final index in [1, 3]) {
        expect(actual[index].queryParameters, {
          'limit': 50,
          'after': _summary(50)['cursor'],
        });
      }
      expect(actual[4].headers[_cursorHeader], selected['cursor']);
      expect(actual[4].headers[_versionHeader], '7');
      expect(actual[4].queryParameters, isEmpty);
      expect(actual.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets('no guardian links means no discovery or detail request', (
    tester,
  ) async {
    final adapter = _ReportDirectoryAdapter(
      (r) => r.path == childrenPath ? (200, []) : standard(r),
    );
    await mount(tester, adapter);
    await tapInList(tester, 'Linked report cards');
    expect(
      find.text('No active children are linked to your account.'),
      findsOneWidget,
    );
    expect(adapter.requests.map((r) => r.path), [_memberships, childrenPath]);
  });
  Future<(ReportCardChild, ReportCardSelection)> selectGuardianPdf() async {
    final selectedChild = (await directory.reportCardChildren(school)).children.first;
    final selection = (await directory.releasedReportCards(school,
      child: selectedChild)).cards.single;
    return (selectedChild, selection);
  }

  test('guardian PDF exact current child and release returns disposable in-memory bytes only', () async {
    final adapter = _GuardianPdfAdapter(standard);
    dio.httpClientAdapter = adapter;
    await signIn();
    final selected = await selectGuardianPdf();
    final cancel = CancelToken();
    final handle = await directory.guardianReportPdf(school,selected.$1,selected.$2,
      cancel:cancel);
    final held = (await handle.currentBytes())!;
    expect(held, _syntheticPdf);
    expect(adapter.pdfGets,1);
    final request = adapter.requests.singleWhere((row)=>row.path==_familyPdf);
    final before = adapter.requests.takeWhile((row)=>row!=request);
    final after = adapter.requests.skipWhile((row)=>row!=request).skip(1);
    expect(before.any((row)=>row.path==_familyDetail),isTrue);
    expect(after.any((row)=>row.path==_familyDetail),isTrue);
    expect(after.last.path,childrenPath);
    expect(adapter.requests.where((row)=>row.path=='$_legacyDetail/pdf' ||
      row.path==_legacyFamilyDetail),isEmpty);
    expect(()=>held[0]=0,throwsUnsupportedError);
    handle.dispose();
    expect(await handle.currentBytes(),isNull);
    expect(held.every((value)=>value==0),isTrue);
  });

  test('guardian PDF rejects malformed private envelope, redirect, partial and bounded bytes', () async {
    final adapter = _GuardianPdfAdapter(standard);
    dio.httpClientAdapter = adapter;
    await signIn();
    final selected=await selectGuardianPdf();
    Future<GuardianReportPdf> read()=>directory.guardianReportPdf(school,selected.$1,selected.$2,
      cancel:CancelToken());
    for(final problem in ['media','cache','duplicate','filename','marker','nosniff','ranged',
      'age','encoding','length','advertisedOversize']){
      adapter.problem=problem;
      await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
    }
    adapter.problem=null;
    for(final status in [302,206,503]){
      adapter.status=status;
      await expectLater(read(),failure(DirectoryFailureKind.unavailable));
    }
    adapter.status=200;
    adapter.pdf=utf8.encode('<html>not a PDF</html>');
    await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
    adapter.pdf=utf8.encode('%PDF-1.4\nMissing end');
    await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
    adapter.problem='streamOversize';
    adapter.pdf=Uint8List(3000001);
    await expectLater(read(),failure(DirectoryFailureKind.invalidResponse));
    expect(adapter.requests.where((row)=>row.path.contains('other.example.test')),isEmpty);
    expect(adapter.requests.where((row)=>row.path=='$_legacyDetail/pdf'),isEmpty);
  });

  test('guardian PDF late link revocation or newer same-term release never exposes held bytes', () async {
    var revoked = false, replaced = false;
    final adapter = _GuardianPdfAdapter((request){
      if(request.path==childrenPath && revoked)return (200,[child(2)]);
      if(request.path==_familyCards && replaced)return (200,[{..._summary(1),'version':8}]);
      return standard(request);
    });
    dio.httpClientAdapter = adapter;
    await signIn();
    final selected=await selectGuardianPdf();
    adapter.onPdf=()=>revoked=true;
    await expectLater(directory.guardianReportPdf(school,selected.$1,selected.$2,
      cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    revoked=false;
    adapter.onPdf=()=>replaced=true;
    await expectLater(directory.guardianReportPdf(school,selected.$1,selected.$2,
      cancel:CancelToken()),throwsA(isA<DirectoryFailure>()));
    expect(adapter.pdfGets,2);
  });

  test('guardian PDF cancellation and foreground relock zero retained views', () async {
    final adapter=_GuardianPdfAdapter(standard);
    dio.httpClientAdapter=adapter;
    await signIn();
    final selected=await selectGuardianPdf();
    final cancel=CancelToken();
    final handle=await directory.guardianReportPdf(school,selected.$1,selected.$2,cancel:cancel);
    final held=(await handle.currentBytes())!;
    cancel.cancel();
    expect(await handle.currentBytes(),isNull);
    expect(held.every((value)=>value==0),isTrue);
    final second=await directory.guardianReportPdf(school,selected.$1,selected.$2,cancel:CancelToken());
    final secondBytes=(await second.currentBytes())!;
    session.suspendProtectedReads();
    expect(secondBytes.every((value)=>value==0),isTrue);
    expect(await second.currentBytes(),isNull);
    expect(adapter.pdfGets,2);
  });

  test('guardian PDF same-generation bearer rotation zeroes held view before accessor', () async {
    final adapter = _GuardianPdfAdapter(standard);
    dio.httpClientAdapter = adapter;
    await signIn();
    final selected = await selectGuardianPdf();
    final handle = await directory.guardianReportPdf(school,selected.$1,selected.$2,
        cancel:CancelToken());
    final held = (await handle.currentBytes())!;
    final old = await session.access();
    final rotated = await session.access(rejected: old);
    expect(rotated.generation, old.generation);
    expect(rotated.token, isNot(old.token));
    expect(held.every((value)=>value==0),isTrue);
    expect(await handle.currentBytes(),isNull);
    expect(adapter.pdfGets,1);
  });

  test('guardian PDF raw relock during pending response cancels its owned lease', () async {
    final adapter = _GuardianPdfAdapter(standard);
    dio.httpClientAdapter = adapter;
    await signIn();
    final selected = await selectGuardianPdf();
    final cancel = CancelToken();
    var immediatelyCancelled = false;
    adapter.onPdf = () {
      session.suspendProtectedReads();
      immediatelyCancelled = cancel.isCancelled;
    };
    await expectLater(directory.guardianReportPdf(school,selected.$1,selected.$2,
      cancel:cancel),throwsA(isA<DirectoryFailure>()));
    expect(immediatelyCancelled,isTrue);
    expect(adapter.pdfGets,1);
  });

}
