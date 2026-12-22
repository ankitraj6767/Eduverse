// Optional exact signed staff admission read. Not a device OAuth test.
// Run only with the disposable native stack and explicit shell lane grant.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:flutter_test/flutter_test.dart';

const _origin = 'http://127.0.0.1:18080';
const _issuer = 'http://localhost:18081/realms/eduverse';
const _actors = ['registrar', 'reviewer', 'publisher', 'guardian', 'student'];
const _syntheticEmails = {
  'registrar': 'registrar@example.test',
  'reviewer': 'platform@example.test',
  'publisher': 'school-owner@example.test',
  'guardian': 'new-member@example.test',
  'student': 'synthetic-report-card-student@example.test',
};
const _loopbackOptIn = 'EDUVERSE_SIGNED_DART_STAFF_ADMISSION';
const _fixturePath = 'EDUVERSE_SIGNED_DART_STAFF_ADMISSION_FIXTURE';
const _cedar = 'ab100000-0000-4000-8000-000000000001';
const _willow = 'ab100000-0000-4000-8000-000000000002';
const _case = 'ad960000-0000-4000-8003-000000000004';
const _pipeline = 'ad960000-0000-4000-8001-000000000001';
const _cedarCases = '/api/v1/schools/$_cedar/admission-cases';
const _willowCases = '/api/v1/schools/$_willow/admission-cases';
const _detail = '$_cedarCases/$_case';
const _history = '$_detail/history';
const _pipelinePath = '/api/v1/schools/$_cedar/admission-pipelines/$_pipeline';

bool _permittedPath(Uri uri) {
  final query = uri.queryParametersAll;
  if (uri.path == _cedarCases || uri.path == _willowCases || uri.path == _history) {
    return query.length == 1 && query['limit']?.length == 1 && query['limit']?.single == '50';
  }
  return !uri.hasQuery && ['/api/v1/me/schools', _detail, _pipelinePath].contains(uri.path);
}

class _DirectLocalHttp extends HttpOverrides {
  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      'DIRECT';
}

class _FixtureGateway implements AuthorizationGateway {
  _FixtureGateway(this.token);

  final TokenSet token;

  @override
  Future<TokenSet?> signIn() async => token;

  @override
  Future<TokenSet> refresh(String refreshToken) async =>
      throw StateError('Fixture refresh not permitted.');

  @override
  Future<void> endSession(String idToken) async =>
      throw StateError('Fixture browser session not available.');
}

class _MemoryVault implements RefreshVault {
  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String refreshToken) async => _value = refreshToken;

  @override
  Future<void> erase() async => _value = null;
}

class _Scenario {
  _Scenario(TokenSet token)
    : session = WorkspaceSession(_FixtureGateway(token), _MemoryVault()),
      dio = Dio(
        BaseOptions(
          baseUrl: _origin,
          followRedirects: false,
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 8),
        ),
      ) {
    directory = SchoolDirectory(dio, session);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final uri = options.uri;
          if (uri.scheme != 'http' ||
              uri.host != '127.0.0.1' ||
              uri.port != 18080 ||
              uri.userInfo.isNotEmpty ||
              uri.hasFragment ||
              options.method != 'GET' ||
              options.followRedirects ||
              options.headers['Authorization'] != 'Bearer ${token.accessToken}' ||
              !_permittedPath(uri)) {
            handler.reject(
              DioException(requestOptions: options, error: 'Fixture refused.'),
            );
            return;
          }
          requests++;
          handler.next(options);
        },
      ),
    );
  }

  final WorkspaceSession session;
  final Dio dio;
  late final SchoolDirectory directory;
  int requests = 0;

  Future<void> signIn() async {
    await session.restore();
    await session.signIn();
    expect(session.phase, SessionPhase.signedIn);
  }

  void dispose() {
    session.dispose();
    dio.close(force: true);
  }
}

Never _refuseFixture() => throw StateError('Refused unsafe or stale fixture.');

Future<Map<String, TokenSet>> _loadFixture() async {
  // No bearer values from CLI/env. The local launcher creates this readonly
  // input to the test inside a private, independently owned runtime directory.
  final path = Platform.environment[_fixturePath];
  if (Platform.environment[_loopbackOptIn] != '1' ||
      path == null ||
      !RegExp(
        r'^/(?:tmp|workspace/shared)/edu-auth-check\.[a-zA-Z0-9]{6}/report-fixtures\.json$',
      ).hasMatch(path)) {
    _refuseFixture();
  }
  try {
    final file = File(path);
    final parent = file.parent;
    if (await parent.resolveSymbolicLinks() != parent.path ||
        await file.resolveSymbolicLinks() != path ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        ((await parent.stat()).mode & 0x1ff) != 0x1c0) {
      _refuseFixture();
    }
    final stat = await file.stat();
    if ((stat.mode & 0x1ff) != 0x180 || stat.size < 100 || stat.size > 80000) {
      _refuseFixture();
    }
    final envelope = jsonDecode(await file.readAsString());
    if (envelope case {'tokens': final Map<String, dynamic> tokens}) {
      if (tokens.length != _actors.length) _refuseFixture();
      final result = <String, TokenSet>{};
      final subjects = <String>{};
      final now = DateTime.now().toUtc();
      for (final actor in _actors) {
        final raw = tokens[actor];
        if (raw is! String ||
            raw.length > 16384 ||
            !RegExp(r'^[\w-]+\.[\w-]+\.[\w-]+$').hasMatch(raw)) {
          _refuseFixture();
        }
        final payload = raw.split('.')[1];
        final claim = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(payload))),
        );
        if (claim is! Map<String, dynamic>) _refuseFixture();
        final subject = claim['sub'];
        final audience = claim['aud'];
        final email = claim['email'];
        final expiry = claim['exp'];
        if (claim['iss'] != _issuer ||
            !(audience == 'eduverse-api' ||
                audience is List && audience.contains('eduverse-api')) ||
            subject is! String ||
            !RegExp(
              r'^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$',
            ).hasMatch(subject) ||
            !subjects.add(subject) ||
            email != _syntheticEmails[actor] ||
            (actor == 'guardian' && envelope['guardianSubject'] != subject) ||
            claim['email_verified'] != (actor != 'reviewer') ||
            expiry is! int ||
            expiry < 1 ||
            expiry > 4102444800) {
          _refuseFixture();
        }
        final expiresAt = DateTime.fromMillisecondsSinceEpoch(
          expiry * 1000,
          isUtc: true,
        );
        if (expiresAt.difference(now).inSeconds < 45 ||
            expiresAt.difference(now).inSeconds > 301) {
          _refuseFixture();
        }
        // Claim inspection confines local fixture usage; only the real Spring
        // resource server validates signature and authorizes this exact actor.
        result[actor] = TokenSet(
          raw,
          expiresAt,
          refreshToken: 'local-nonrefreshable-test-sentinel',
        );
      }
      return result;
    }
    _refuseFixture();
  } catch (_) {
    // File/JSON/parser exceptions may embed sensitive input. Drop them.
    _refuseFixture();
  }
}


Matcher _failure(DirectoryFailureKind kind) => throwsA(
  isA<DirectoryFailure>().having((error) => error.kind, 'kind', kind),
);

void main() {
  test(
    'authenticated exact staff admission progress uses real Dart HTTP and Keycloak',
    () async {
      final tokens = await _loadFixture();
      await HttpOverrides.runWithHttpOverrides(() async {
        final staff = _Scenario(tokens['registrar']!);
        final guardian = _Scenario(tokens['guardian']!);
        final willow = SchoolMembership.fromJson({
          'id': _willow, 'slug': 'willow-school', 'displayName': 'Willow School',
          'permissions': ['admissions.read'],
        });
        try {
          await staff.signIn();
          await guardian.signIn();
          final memberships = await staff.directory.memberships(retryUnauthorized: false);
          expect(memberships.length, 1, reason: 'one exact current synthetic school');
          final school = memberships.single;
          expect(school.id == _cedar && school.canReadAdmissions, isTrue);
          expect(await guardian.directory.memberships(retryUnauthorized: false), isEmpty);
          final page = await staff.directory.admissionCases(school, cancel: CancelToken());
          expect(page.cases.length, 6);
          expect(page.next, isNull);
          expect(page.cases.every((row) => row.reference.startsWith('QA-REF-STATUS-')), isTrue);
          final chosen = page.cases.singleWhere((row) => row.reference == 'QA-REF-STATUS-4');
          expect(chosen.outcome, AdmissionOutcome.withdrawn);
          final progress = await staff.directory.admissionProgress(
            school, chosen.link, cancel: CancelToken(),
          );
          expect(progress.$1.reference == chosen.reference &&
              progress.$1.outcome == AdmissionOutcome.withdrawn &&
              progress.$1.stageLabel == 'QA Private Workflow Withdrawn', isTrue);
          expect(progress.$3.next, isNull);
          expect(progress.$3.records.length, 2);
          expect(progress.$3.records.first.previousStage, isNull);
          expect(progress.$3.records.first.nextStage, 'start');
          expect(progress.$3.records.last.previousStage, 'start');
          expect(progress.$3.records.last.nextStage, 'withdrawn');
          expect(progress.$3.records.first.occurredAt.toUtc() == DateTime.utc(2025, 2, 4, 9, 10), isTrue);
          expect(progress.$3.records.last.occurredAt.toUtc() == DateTime.utc(2025, 2, 5, 9, 10), isTrue);
          expect(progress.$2['withdrawn'] == progress.$1.stageLabel, isTrue);

          final beforeForeign = staff.requests;
          await expectLater(staff.directory.readAdmissionCase(willow, chosen.link), _failure(DirectoryFailureKind.forbidden));
          expect(staff.requests, beforeForeign, reason: 'foreign selected link refused locally');
          await expectLater(staff.directory.admissionCases(willow), _failure(DirectoryFailureKind.forbidden));
          expect(staff.requests, beforeForeign + 1, reason: 'actual signed server tenant denial');
          await expectLater(guardian.directory.admissionCases(school), _failure(DirectoryFailureKind.forbidden));
          expect(guardian.requests, 2, reason: 'actual signed nonmember denied');

          expect(staff.requests, 7, reason: 'membership, list, progress three reads + grant reproof, foreign denial');
          await staff.session.signOut();
          final afterSignOut = staff.requests;
          await expectLater(staff.directory.readAdmissionCase(school, chosen.link), _failure(DirectoryFailureKind.forbidden));
          expect(staff.requests, afterSignOut);
        } finally {
          staff.dispose();
          guardian.dispose();
        }
      }, _DirectLocalHttp());
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
