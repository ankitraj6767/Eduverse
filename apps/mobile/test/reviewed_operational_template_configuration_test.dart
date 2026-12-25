import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now, issued;

const _root = '/api/v1/schools/$schoolId/operational-checklists';
const _cap = '$_root/capabilities', _templates = '$_root/templates', _put = '$_templates/OPENING';
const _id = '10274131-70d2-43c0-9c66-384276b91c25';
const _peer = '10274131-70d2-43c0-9c66-384276b91c26';
const _read = 'operational_checklists.read', _configure = 'operational_checklists.configure';
const _beforeCodes = ['SHARED_AREAS_READY', 'CLASSROOM_LAYOUT_READY'];
const _afterCodes = ['EQUIPMENT_STORED', 'SHARED_AREAS_READY'];
const _desired = [RoutineCode.equipment, RoutineCode.sharedAreas];
final _member = {...activeMember, 'permissions': [_read, _configure]};
final _school = SchoolMembership.fromJson(_member);

Map<String, Object?> row({int revision = 2, bool active = true,
    List<String> codes = _beforeCodes, String id = _id, String kind = 'OPENING'}) => {
  'id': id, 'kind': kind, 'revision': revision + (active ? 0 : 1), 'version': revision,
  'state': active ? 'ACTIVE' : 'RETIRED', 'itemCodes': codes,
};

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  late DirectoryAdapter api;
  late DateTime clock;
  late Map<String, Object?> current;
  Object? pointOverride, receiptOverride;
  bool grant = true, readGrant = true, duplicate = false, capability = true, activeRead = true;
  bool lost = false, commit = true, lateLoss = false;
  String day = '2028-02-29';
  String? fault;
  int puts = 0;
  Completer<void>? held, started;

  setUp(() async {
    clock = now; current = row(); pointOverride = null; receiptOverride = null;
    grant = true; readGrant = true; duplicate = false; capability = true; activeRead = true;
    lost = false; commit = true; lateLoss = false; day = '2028-02-29';
    fault = null; puts = 0; held = null; started = null;
    session = WorkspaceSession(FakeAuth()..onRefresh = (_) => issued('routine-rotated', expires: 600),
      MemoryVault(), now: () => clock);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(InterceptorsWrapper(onResponse: (r, h) {
      r.headers.set('Cache-Control', 'no-store');
      if (r.requestOptions.path == _templates || r.requestOptions.path == _put) {
        switch (fault) {
          case 'range': r.headers.set('Content-Range', 'bytes 0-15/30');
          case 'public': r.headers.set('Cache-Control', 'public');
          case 'charset': r.headers.set('Content-Type', 'application/json; charset=iso-8859-1');
          case 'status': r.statusCode = 201;
          case 'length': r.headers.set('Content-Length', '1');
        }
      }
      h.next(r);
    }));
    api = DirectoryAdapter((r) async {
      if (r.path == membershipPath) {
        final member = {..._member, 'permissions': [if (readGrant) _read, if (grant) _configure]};
        return (200, [member, if (duplicate) member]);
      }
      if (r.path == _cap) {
        return (200, {
        'canRead': activeRead, 'canConfigure': capability, 'canComplete': false,
        'canClose': false, 'schoolToday': day,
        });
      }
      if (r.path == _templates && r.method == 'GET') {
        return (200, pointOverride ?? [current, row(id: _peer, kind: 'CLOSING')]);
      }
      if (r.path == _put && r.method == 'PUT') {
        puts++;
        final data = r.data as Map;
        expect(data['expectedRevision'], current['revision']);
        expect(data.keys.toSet(), {'expectedRevision', 'itemCodes'});
        if (commit) {
          final revision = (current['revision'] as int) + 1;
          current = {...current, 'revision': revision, 'version': revision, 'itemCodes': data['itemCodes']};
        }
        started?.complete(); await held?.future;
        if (lateLoss) grant = false;
        return lost ? (503, null) : (200, receiptOverride ?? {
          'id': _id, 'state': 'ACTIVE', 'revision': current['revision'],
        });
      }
      throw StateError('Unexpected day, retirement, child or write route');
    });
    dio.httpClientAdapter = api;
    directory = SchoolDirectory(dio, session);
    await session.restore(); await session.signIn();
  });
  tearDown(() { session.dispose(); dio.close(force: true); });

  Future<(RoutineTemplate, AccessLease)> selection() async {
    final lease = await session.access();
    final catalogue = await directory.operationalRoutines(_school);
    return (catalogue.templates.firstWhere((t) => t.kind == RoutineKind.opening), lease);
  }
  Future<ReviewedRoutineTemplateConfiguration> review({
      List<RoutineCode> codes = _desired, CancelToken? lifetime}) async {
    final (selected, lease) = await selection();
    return directory.reviewRoutineTemplateConfiguration(_school, selected, lease, codes,
        cancel: lifetime ?? CancelToken());
  }
  Future<RoutineTemplateConfigurationOutcome> confirm(ReviewedRoutineTemplateConfiguration r, {bool confirmed = true}) =>
      directory.confirmRoutineTemplateConfiguration(_school, r, confirmed: confirmed, cancel: CancelToken());
  Future<RoutineTemplateConfigurationOutcome> check(ReviewedRoutineTemplateConfiguration r) =>
      directory.checkRoutineTemplateConfiguration(_school, r, cancel: CancelToken());

  test('existing active template membership change uses exactly one private CAS and known complete readback', () async {
    final r = await review(), competing = await review();
    expect(r.kind, RoutineKind.opening);
    expect(r.expectedRevision, 2); expect(r.currentCodes, [RoutineCode.sharedAreas, RoutineCode.layout]);
    expect(r.desiredCodes, _desired);
    final before = api.requests.length;
    expect(await confirm(r, confirmed: false), RoutineTemplateConfigurationOutcome.notSent);
    expect(api.requests, hasLength(before));
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.recorded);
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.notSent);
    expect(await confirm(competing), RoutineTemplateConfigurationOutcome.notSent);
    expect(puts, 1);
    expect(api.requests.singleWhere((r) => r.method == 'PUT').data,
      {'expectedRevision': 2, 'itemCodes': _afterCodes});
    expect(current, row(revision: 3, codes: _afterCodes));
    expect(r.mayCheck, isFalse);
    expect(api.requests.where((r) => r.path.contains('/days/') || r.path.contains('/retire')), isEmpty);
  });

  test('invalid empty/repeated/no-op/pure reorder proposals cannot contact any endpoint', () async {
    final (selected, lease) = await selection();
    final before = api.requests.length;
    for (final invalid in [
      <RoutineCode>[], [RoutineCode.sharedAreas, RoutineCode.sharedAreas],
      [RoutineCode.sharedAreas, RoutineCode.layout], [RoutineCode.layout, RoutineCode.sharedAreas],
    ]) {
      await expectLater(directory.reviewRoutineTemplateConfiguration(_school, selected, lease, invalid,
          cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    }
    expect(api.requests, hasLength(before));
    expect(puts, 0);
  });

  test('existing pure reorder and new membership lane share same exact revision one-attempt fence', () async {
    final (selected, lease) = await selection();
    final configuration = await directory.reviewRoutineTemplateConfiguration(
      _school, selected, lease, _desired, cancel: CancelToken());
    final order = await directory.reviewRoutineTemplateOrder(_school, selected,
      [RoutineCode.layout, RoutineCode.sharedAreas], cancel: CancelToken());
    commit = false; lost = true;
    expect(await confirm(configuration), RoutineTemplateConfigurationOutcome.uncertain);
    expect(await directory.saveRoutineTemplateOrder(_school, order, cancel: CancelToken()),
      RoutineTemplateOrderResult.notSent);
    expect(puts, 1);
  });

  test('read plus configure and current capabilities are independent prerequisites', () async {
    final (selected, lease) = await selection();
    for (final reason in ['read', 'configure', 'capability', 'duplicate', 'school day']) {
      readGrant = reason != 'read'; grant = reason != 'configure';
      capability = reason != 'capability'; duplicate = reason == 'duplicate';
      day = reason == 'school day' ? '2028-03-01' : '2028-02-29';
      await expectLater(directory.reviewRoutineTemplateConfiguration(
        _school, selected, lease, _desired, cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    }
    expect(puts, 0);
  });

  test('obsolete bearer or retired selected template cannot enter configuration', () async {
    final (selected, lease) = await selection();
    await session.access(rejected: lease);
    await expectLater(directory.reviewRoutineTemplateConfiguration(_school, selected, lease, _desired,
      cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    current = row(active: false);
    await expectLater(review(), throwsA(isA<DirectoryFailure>()));
    expect(puts, 0);
  });

  test('strict finite complete template list and private wire reject malformed or duplicate selections', () async {
    final (selected, lease) = await selection();
    for (final override in [
      [row(), row(id: _peer)],
      [row(), row(kind: 'CLOSING')],
      [{...row(), 'extra': true}],
      [row(codes: ['SHARED_AREAS_READY', 'SHARED_AREAS_READY'])],
      [row(codes: ['UNKNOWN'])],
      [row(revision: 3)], <Object?>[],
    ]) {
      pointOverride = override;
      await expectLater(directory.reviewRoutineTemplateConfiguration(_school, selected, lease, _desired,
        cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    }
    pointOverride = null;
    for (final bad in ['public', 'range', 'charset', 'status', 'length']) {
      fault = bad;
      await expectLater(directory.reviewRoutineTemplateConfiguration(_school, selected, lease, _desired,
        cancel: CancelToken()), throwsA(isA<DirectoryFailure>()));
    }
    expect(puts, 0);
  });

  test('changed exact selected template after review sends nothing', () async {
    final r = await review();
    current = row(revision: 3);
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.notSent);
    expect(puts, 0);
  });

  test('lost response can only check known kind and matching exact ordered membership', () async {
    final r = await review(); lost = true;
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    expect(await check(r), RoutineTemplateConfigurationOutcome.observed);
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.notSent);
    expect(puts, 1); expect(r.mayCheck, isFalse);
  });

  test('exact unchanged old template permits noncausal later check; contradictory point is sticky', () async {
    final r = await review(); lost = true;
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.uncertain);
    final saved = current;
    pointOverride = [row()];
    expect(await check(r), RoutineTemplateConfigurationOutcome.uncertain);
    expect(r.mayCheck, isTrue);
    pointOverride = [row(revision: 3, codes: _afterCodes.reversed.toList())];
    expect(await check(r), RoutineTemplateConfigurationOutcome.uncertain);
    expect(r.mayCheck, isFalse);
    pointOverride = [saved];
    final before = api.requests.length;
    expect(await check(r), RoutineTemplateConfigurationOutcome.uncertain);
    expect(api.requests, hasLength(before)); expect(puts, 1);
  });

  test('missing exact known kind in complete catalogue is contradiction not false observation', () async {
    final r = await review(); lost = true;
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.uncertain);
    pointOverride = [row(id: _peer, kind: 'CLOSING')];
    expect(await check(r), RoutineTemplateConfigurationOutcome.uncertain);
    expect(r.mayCheck, isFalse);
    pointOverride = null;
    expect(await check(r), RoutineTemplateConfigurationOutcome.uncertain);
    expect(puts, 1);
  });

  test('wrong receipt and late configure grant loss do not release attempt fence', () async {
    final r = await review();
    receiptOverride = {'id': _peer, 'revision': 3, 'state': 'ACTIVE'};
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.uncertain);
    expect(r.mayCheck, isFalse);
    current = row(revision: 4); receiptOverride = null;
    final next = await review(); lateLoss = true;
    expect(await confirm(next), RoutineTemplateConfigurationOutcome.uncertain);
    expect(await check(next), RoutineTemplateConfigurationOutcome.uncertain);
    expect(puts, 2);
  });

  for (final loss in ['rotation', 'raw suspension']) {
    test('held configuration on $loss cancels only owned operation and hides late receipt', () async {
      final r = await review(), caller = CancelToken();
      held = Completer<void>(); started = Completer<void>();
      final pending = directory.confirmRoutineTemplateConfiguration(_school, r, confirmed: true, cancel: caller);
      await started!.future;
      final old = await session.access();
      if (loss == 'rotation') {
        await session.access(rejected: old);
      } else {
        session.suspendProtectedReads();
      }
      try {
        expect(r.kind, isNull); expect(r.currentCodes, isEmpty); expect(r.desiredCodes, isEmpty);
        expect(await pending.timeout(const Duration(seconds: 2)), RoutineTemplateConfigurationOutcome.uncertain);
        expect(api.requests.singleWhere((r) => r.method == 'PUT').cancelToken?.isCancelled, isTrue);
        expect(caller.isCancelled, isFalse);
      } finally { held!.complete(); }
      expect(await check(r), RoutineTemplateConfigurationOutcome.uncertain);
      expect(await confirm(r), RoutineTemplateConfigurationOutcome.notSent);
      expect(puts, 1);
    });
  }

  test('idle bearer expiry and cancelled review lifetime clear the exact selected code proposal', () async {
    final token = CancelToken(), r = await review(lifetime: token);
    token.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(r.retainsRoutineConfigurationOwnershipForTesting, isFalse);
    expect(r.currentCodes, isEmpty); expect(r.desiredCodes, isEmpty);
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.notSent);
    final next = await review();
    clock = clock.add(const Duration(days: 1));
    expect(next.kind, isNull); expect(next.expectedRevision, isNull);
    expect(await confirm(next), RoutineTemplateConfigurationOutcome.notSent);
    expect(puts, 0);
  });
  test('explicit forget clears retained exact lease and key without any network action', () async {
    final r = await review();
    expect(r.retainsRoutineConfigurationOwnershipForTesting, isTrue);
    final before = api.requests.length;
    r.forget();
    expect(r.retainsRoutineConfigurationOwnershipForTesting, isFalse);
    expect(r.kind, isNull); expect(r.desiredCodes, isEmpty);
    expect(await confirm(r), RoutineTemplateConfigurationOutcome.notSent);
    expect(api.requests, hasLength(before));
  });

  test('initial held private template body is detached on exact bearer rotation', () async {
    final (selected, lease) = await selection();
    final caller = CancelToken(), listening = Completer<void>();
    final detached = Completer<void>(), release = Completer<void>();
    final body = StreamController<Uint8List>(onListen: () {
      if (!listening.isCompleted) listening.complete();
    }, onCancel: () {
      if (!detached.isCompleted) detached.complete();
      return release.future;
    });
    dio.interceptors.add(InterceptorsWrapper(onResponse: (reply, handler) {
      if (reply.requestOptions.path == _templates) {
        reply.data = ResponseBody(body.stream, 200, headers: {
          'content-type': ['application/json'], 'cache-control': ['no-store'],
        });
      }
      handler.next(reply);
    }));
    final pending = directory.reviewRoutineTemplateConfiguration(_school, selected, lease, _desired,
        cancel: caller);
    final rejected = expectLater(pending.timeout(const Duration(seconds: 2)), throwsA(isA<DirectoryFailure>()));
    try {
      await listening.future.timeout(const Duration(seconds: 2));
      await session.access(rejected: lease);
      await rejected;
      await detached.future.timeout(const Duration(seconds: 2));
      expect(release.isCompleted, isFalse);
      expect(caller.isCancelled, isFalse);
      expect(api.requests.last.cancelToken?.isCancelled, isTrue);
      expect(puts, 0);
    } finally {
      release.complete();
      await body.close();
    }
  });

  for (final loss in ['rotation', 'raw suspension', 'original lifetime cancellation']) {
    test('silent post-header receipt stream on $loss is detached without waiting for cleanup', () async {
      final lifetime = CancelToken();
      final r = await review(lifetime: lifetime), caller = CancelToken(), listening = Completer<void>();
      final detached = Completer<void>(), release = Completer<void>();
      final body = StreamController<Uint8List>(onListen: () {
        if (!listening.isCompleted) listening.complete();
      }, onCancel: () {
        if (!detached.isCompleted) detached.complete();
        return release.future;
      });
      dio.interceptors.add(InterceptorsWrapper(onResponse: (reply, handler) {
        if (reply.requestOptions.path == _put) {
          reply.data = ResponseBody(body.stream, 200, headers: {
            'content-type': ['application/json'], 'cache-control': ['no-store'],
          });
        }
        handler.next(reply);
      }));
      final pending = directory.confirmRoutineTemplateConfiguration(_school, r, confirmed: true, cancel: caller);
      try {
        await listening.future.timeout(const Duration(seconds: 2));
        final old = await session.access();
        if (loss == 'rotation') {
          await session.access(rejected: old);
        } else if (loss == 'raw suspension') {
          session.suspendProtectedReads();
        } else {
          lifetime.cancel();
        }
        expect(await pending.timeout(const Duration(seconds: 2)), RoutineTemplateConfigurationOutcome.uncertain);
        await detached.future.timeout(const Duration(seconds: 2));
        expect(release.isCompleted, isFalse);
        expect(caller.isCancelled, isFalse);
        expect(r.retainsRoutineConfigurationOwnershipForTesting, isFalse);
        expect(r.desiredCodes, isEmpty);
        expect(await check(r), RoutineTemplateConfigurationOutcome.uncertain);
        expect(await confirm(r), RoutineTemplateConfigurationOutcome.notSent);
        expect(puts, 1);
      } finally {
        release.complete();
        await body.close();
      }
    });
  }

}
