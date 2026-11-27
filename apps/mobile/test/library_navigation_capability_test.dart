import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/library_navigation_capability.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

import 'my_children_test.dart' show activeMember, anotherSchoolId, otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _capA = '/api/v1/schools/$schoolId/my-library/capability';
const _capB = '/api/v1/schools/$anotherSchoolId/my-library/capability';

class _RawCapability extends DirectoryAdapter {
  _RawCapability() : super((_) => (404, null));

  String body = '{"enabled":true}';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    if (options.path != _capA) return super.fetch(options, data, cancel);
    requests.add(options);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late LibraryNavigationCapabilityGateway gateway;
  final a = SchoolMembership.fromJson(activeMember);
  final b = SchoolMembership.fromJson(otherMember);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    gateway = LibraryNavigationCapabilityGateway(dio, session);
  });

  tearDown(() {
    dio.close(force: true);
    session.dispose();
  });

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  test(
    'only exact authorized no-store capability GET; no records or fallback',
    () async {
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _capA => (200, {'enabled': true}),
          _capB => (403, null),
          _ => (404, null),
        },
      );
      await signIn(adapter);
      final ready = await gateway.check(a, cancel: CancelToken());
      expect(gateway.canShow(a, ready), isTrue);
      expect(gateway.canShow(b, ready), isFalse);
      expect(await gateway.check(b, cancel: CancelToken()), isNull);
      expect(adapter.requests.map((r) => r.path), [_capA, _capB]);
      for (final r in adapter.requests) {
        expect(r.method, 'GET');
        expect(r.data, isNull);
        expect(r.queryParameters, isEmpty);
        expect(r.followRedirects, isFalse);
        expect(r.headers['Authorization'], startsWith('Bearer '));
        expect(r.headers['Cache-Control'], 'no-store');
      }
    },
  );

  test(
    'strict byte-bounded single-key JSON rejects malformed or extra evidence',
    () async {
      final adapter = _RawCapability();
      await signIn(adapter);
      adapter.body = ' { "enab\\u006ced" : true } \r\n';
      expect(
        gateway.canShow(a, await gateway.check(a, cancel: CancelToken())),
        isTrue,
      );
      for (final raw in [
        '{"enabled":false}',
        '{"enabled":"true"}',
        '{"enabled":1}',
        '{"enabled":true,"enabled":true}',
        r'{"enabled":false,"enab\u006ced":true}',
        '{"enabled":true,"books":[]}',
        '{"enabled":true}{"enabled":true}',
        '[{"enabled":true}]',
        '{"enabled":true}\u0000',
      ]) {
        adapter.body = raw;
        expect(await gateway.check(a, cancel: CancelToken()), isNull);
      }
      adapter.body = '{"enabled":true}'.padRight(193);
      final cancel = CancelToken();
      expect(await gateway.check(a, cancel: cancel), isNull);
      expect(cancel.isCancelled, isTrue);
      expect(adapter.requests.every((r) => r.path == _capA), isTrue);
    },
  );

  test(
    'absence or refusal never retries or probes a different source',
    () async {
      var status = 401;
      final adapter = DirectoryAdapter((_) => (status, null));
      await signIn(adapter);
      for (final code in [401, 403, 404, 500]) {
        status = code;
        expect(await gateway.check(a, cancel: CancelToken()), isNull);
      }
      expect(adapter.requests.map((r) => r.path), List.filled(4, _capA));
    },
  );

  test(
    'a prior proof cannot cross member instance, owner, epoch or account',
    () async {
      final adapter = DirectoryAdapter((_) => (200, {'enabled': true}));
      await signIn(adapter);
      final marker = await gateway.check(a, cancel: CancelToken());
      expect(gateway.canShow(a, marker), isTrue);
      expect(
        gateway.canShow(SchoolMembership.fromJson(activeMember), marker),
        isFalse,
      );
      expect(
        LibraryNavigationCapabilityGateway(dio, session).canShow(a, marker),
        isFalse,
      );
      final oldEpoch = session.suspendProtectedReads();
      final before = adapter.requests.length;
      expect(gateway.canShow(a, marker), isFalse);
      expect(await gateway.check(a, cancel: CancelToken()), isNull);
      expect(adapter.requests, hasLength(before));
      await session.resumeProtectedReads(oldEpoch, revalidate: true);
      expect(gateway.canShow(a, marker), isFalse);
      final fresh = await gateway.check(a, cancel: CancelToken());
      expect(gateway.canShow(a, fresh), isTrue);
      await session.signOut();
      await session.signIn();
      expect(gateway.canShow(a, fresh), isFalse);
    },
  );

  test(
    'late selected-school result cannot replace another school or cancelled scope',
    () async {
      final delivered = Completer<(int, Object?)>();
      final hit = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.path == _capA) {
          if (!hit.isCompleted) hit.complete();
          return delivered.future;
        }
        return (200, {'enabled': true});
      });
      await signIn(adapter);
      final cancelA = CancelToken();
      final old = gateway.check(a, cancel: cancelA);
      await hit.future;
      final current = await gateway.check(b, cancel: CancelToken());
      expect(gateway.canShow(b, current), isTrue);
      expect(gateway.canShow(a, current), isFalse);
      cancelA.cancel();
      delivered.complete((200, {'enabled': true}));
      expect(await old, isNull);
      expect(gateway.canShow(b, current), isTrue);
    },
  );

  test(
    'late capability after lock is not accepted, even after session revalidation',
    () async {
      final delivered = Completer<(int, Object?)>();
      final hit = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (!hit.isCompleted) hit.complete();
        return delivered.future;
      });
      await signIn(adapter);
      final token = CancelToken();
      final old = gateway.check(a, cancel: token);
      await hit.future;
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      delivered.complete((200, {'enabled': true}));
      expect(await old, isNull);
      expect(token.isCancelled, isTrue);
    },
  );

  test(
    'cancelled proof is not visible after the checked selection is dropped',
    () async {
      final adapter = DirectoryAdapter((_) => (200, {'enabled': true}));
      await signIn(adapter);
      final cancel = CancelToken();
      final marker = await gateway.check(a, cancel: cancel);
      expect(gateway.canShow(a, marker), isTrue);
      cancel.cancel();
      expect(gateway.canShow(a, marker), isFalse);
      expect(await gateway.check(a, cancel: cancel), isNull);
      expect(adapter.requests, hasLength(1));
    },
  );
}
