import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

typedef FollowupCreateTraceStep = ({
  String method,
  String path,
  FutureOr<ResponseBody> Function(RequestOptions) reply,
});

/// Synthetic test adapter only. Never contacts a network or seeds school data.
final class StaffFollowupCreateTrace implements HttpClientAdapter {
  StaffFollowupCreateTrace({
    required this.school,
    required this.bearer,
    required Map<String, String> reviewed,
    required Iterable<FollowupCreateTraceStep> script,
  }) : _expectedReview = Map<String, String>.unmodifiable(reviewed),
       _script = Queue.of(script);

  final String school;
  final String bearer;
  final Queue<FollowupCreateTraceStep> _script;
  final Map<String, String> _expectedReview;
  final requests = <RequestOptions>[];
  final _violations = <Object>[];
  Uint8List? _firstWrite;
  int posts = 0;

  String get root => '/api/v1/schools/$school/staff-followups';
  String get capability => '$root/capabilities';
  String get creation => '$root/mine';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final FollowupCreateTraceStep next;
    try {
      expect(
        _script,
        isNotEmpty,
        reason: 'Unexpected extra or replayed request',
      );
      next = _script.removeFirst();
      expect(options.method, next.method);
      expect(options.uri.origin, 'https://api.example.test');
      expect(options.path, next.path);
      expect(options.queryParameters, isEmpty);
      expect(options.followRedirects, isFalse);
      expect(options.cancelToken, isNotNull);
      final headers = {
        for (final entry in options.headers.entries)
          entry.key.toLowerCase(): entry.value,
      };
      expect(headers['authorization'], 'Bearer $bearer');
      expect(headers['accept'], 'application/json');
      expect(headers['cache-control'], 'no-store');
      if (options.method == 'POST') {
        expect(options.path, anyOf(creation, '$creation/creation-observation'));
        if (options.path == creation) {
          expect(_firstWrite, isNull, reason:'A creation may be sent only once');
        } else {
          expect(_firstWrite, isNotNull, reason:'Observation requires the original attempted creation');
        }
        expect(options.responseType, ResponseType.stream);
        final body = BytesBuilder();
        if (data == null) throw StateError('Create request has no wire body');
        await for (final chunk in data) {
          if (chunk.length > 8192 - body.length) {
            throw StateError('Synthetic request exceeds fixture bound');
          }
          body.add(chunk);
        }
        final bytes = body.takeBytes();
        final decoded = jsonDecode(utf8.decode(bytes));
        expect(decoded, isA<Map<String, Object?>>());
        final payload = decoded as Map<String, Object?>;
        expect(
          payload.keys,
          unorderedEquals([
            'operationId',
            'kind',
            'priority',
            'dueOn',
            'expectedSchoolDay',
            'expectedTimezone',
          ]),
        );
        expect(payload['operationId'], matches(_operationId));
        final withoutOperation = {...payload}..remove('operationId');
        expect(withoutOperation, _expectedReview);
        if (_firstWrite case final previous?) {
          expect(
            bytes,
            orderedEquals(previous),
            reason: 'Observation changed original wire body',
          );
        } else {
          _firstWrite = bytes;
        }
        posts++;
      } else {
        expect(options.method, 'GET');
        expect(options.data, isNull);
      }
    } catch (error) {
      _violations.add(error);
      rethrow;
    }
    // A deliberate synthetic Dio timeout or an awaited late reply is not a
    // trace violation.
    return next.reply(options);
  }

  void expectFinished({required int expectedPosts}) {
    expect(
      _violations,
      isEmpty,
      reason: 'Transport swallowed a fixture violation',
    );
    expect(_script, isEmpty, reason: 'Expected scoped request did not occur');
    expect(posts, expectedPosts);
  }

  @override
  void close({bool force = false}) {}
}

final _operationId = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

ResponseBody followupTraceJson(
  int status,
  Object? value, {
  Map<String, List<String>> overrides = const {},
}) => ResponseBody.fromString(
  jsonEncode(value),
  status,
  headers: {
    'content-type': ['application/json'],
    'cache-control': ['no-store'],
    ...overrides,
  },
);
