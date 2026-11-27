// Optional local signed-wire acceptance, not a device OAuth test.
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
const _loopbackOptIn = 'EDUVERSE_SIGNED_DART_STATUS';
const _fixturePath = 'EDUVERSE_SIGNED_DART_STATUS_FIXTURE';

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
              uri.hasQuery ||
              uri.hasFragment ||
              options.method != 'GET' ||
              options.followRedirects ||
              !RegExp(
                r'^/api/v1/public/schools/[a-z0-9-]+/admission-forms/'
                r'[a-z0-9-]+/my-application/verified-status$',
              ).hasMatch(uri.path)) {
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
            email is! String ||
            !email.endsWith('@example.test') ||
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

ApplicantStatusAddress _address(String slug, String key) =>
    ApplicantStatusAddress.tryParse(slug, key)!;

Matcher _failure(DirectoryFailureKind kind) => throwsA(
  isA<DirectoryFailure>().having((error) => error.kind, 'kind', kind),
);

void _checkStatus(
  ApplicantStatus? response,
  ApplicantStatusOutcome outcome,
  int day,
) {
  expect(response != null, isTrue, reason: 'expected exact applicant status');
  final row = response!;
  expect(row.outcome, outcome);
  expect(
    DateTime.tryParse(row.submittedAt)?.toUtc() ==
        DateTime.utc(2025, 2, day, 9, 10),
    isTrue,
    reason: 'expected pinned synthetic submission time',
  );
}

void main() {
  test(
    'authenticated exact applicant status uses real Dart HTTP and Keycloak',
    () async {
      final tokens = await _loadFixture();
      // flutter_test installs an HTTP 400 stub for widget bindings. Explicitly
      // use a scoped standard Dart client here, without modifying production.
      await HttpOverrides.runWithHttpOverrides(() async {
        final owner = _Scenario(tokens['guardian']!);
        final secondOwner = _Scenario(tokens['student']!);
        final unverified = _Scenario(tokens['reviewer']!);
        final willowOwner = _Scenario(tokens['publisher']!);
        final staff = _Scenario(tokens['registrar']!);
        final actors = [owner, secondOwner, unverified, willowOwner, staff];
        final closed = _address('cedar-school', 'closed-application');
        final willowSame = _address('willow-school', 'closed-application');
        try {
          await owner.session.restore();
          await expectLater(
            owner.directory.verifiedApplicantStatus(closed),
            _failure(DirectoryFailureKind.signInRequired),
          );
          expect(owner.requests, 0);

          // Owner has already restored above. Repeated restore is a no-op.
          for (final actor in actors) {
            await actor.signIn();
          }
          _checkStatus(
            await owner.directory.verifiedApplicantStatus(closed),
            ApplicantStatusOutcome.open,
            1,
          );
          _checkStatus(
            await secondOwner.directory.verifiedApplicantStatus(closed),
            ApplicantStatusOutcome.rejected,
            6,
          );
          _checkStatus(
            await willowOwner.directory.verifiedApplicantStatus(willowSame),
            ApplicantStatusOutcome.admitted,
            7,
          );
          _checkStatus(
            await owner.directory.verifiedApplicantStatus(
              _address('cedar-school', 'withdrawn-application'),
            ),
            ApplicantStatusOutcome.withdrawn,
            4,
          );

          for (final (actor, address) in [
            (owner, willowSame),
            (willowOwner, closed),
            (staff, closed),
            (owner, _address('inactive-status-school', 'closed-application')),
            (owner, _address('cedar-school', 'empty-application')),
            (secondOwner, _address('cedar-school', 'withdrawn-application')),
          ]) {
            expect(
              await actor.directory.verifiedApplicantStatus(address) == null,
              isTrue,
              reason: 'no exact readable receipt',
            );
          }
          await expectLater(
            unverified.directory.verifiedApplicantStatus(
              _address('cedar-school', 'unverified-application'),
            ),
            _failure(DirectoryFailureKind.forbidden),
          );
          expect(
            actors.fold<int>(0, (count, actor) => count + actor.requests),
            11,
          );
          await owner.session.signOut();
          final sent = owner.requests;
          await expectLater(
            owner.directory.verifiedApplicantStatus(closed),
            _failure(DirectoryFailureKind.signInRequired),
          );
          expect(owner.requests, sent);
        } finally {
          for (final actor in actors) {
            actor.dispose();
          }
        }
      }, _DirectLocalHttp());
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
