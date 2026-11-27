import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/appauth_gateway.dart';
import '../auth/workspace_config.dart';
import '../auth/workspace_session.dart';
import 'library_navigation_capability.dart';
import 'school_directory.dart';

final workspaceProvider = Provider<WorkspaceRuntime?>((ref) {
  final supported =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final config = WorkspaceConfig.tryCreate(
    apiUrl: const String.fromEnvironment('EDU_API_ORIGIN'),
    issuerUrl: const String.fromEnvironment('EDU_OIDC_ISSUER'),
    allowDebugCallback: kDebugMode && supported,
  );
  if (config == null) return null;

  final dio = Dio(
    BaseOptions(
      baseUrl: config.apiOrigin.toString(),
      followRedirects: false,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );
  final session = WorkspaceSession(
    AppAuthGateway(config),
    SecureRefreshVault(config),
  );
  ref.onDispose(() {
    dio.close(force: true);
    session.dispose();
  });
  unawaited(session.restore());
  return WorkspaceRuntime.forSchoolWorkspace(dio, session);
});

typedef WorkspaceAppearanceReader =
    Future<int?> Function(
      SchoolMembership school, {
      required CancelToken cancel,
    });

class WorkspaceRuntime {
  const WorkspaceRuntime(this.session, this.directory, {this.libraryNavigation})
    : schoolAppearance = null;

  const WorkspaceRuntime._(
    this.session,
    this.directory,
    this.schoolAppearance,
    this.libraryNavigation,
  );

  factory WorkspaceRuntime.forSchoolWorkspace(
    Dio dio,
    WorkspaceSession session,
  ) => WorkspaceRuntime.withSchoolAppearance(
    session,
    SchoolDirectory(dio, session),
    libraryNavigation: LibraryNavigationCapabilityGateway(dio, session),
  );

  factory WorkspaceRuntime.withSchoolAppearance(
    WorkspaceSession session,
    SchoolDirectory directory, {
    LibraryNavigationCapabilityGateway? libraryNavigation,
  }) => WorkspaceRuntime._(
    session,
    directory,
    directory.workspaceSchoolAccent,
    libraryNavigation,
  );

  final WorkspaceSession session;
  final SchoolDirectory directory;
  final WorkspaceAppearanceReader? schoolAppearance;
  final LibraryNavigationCapabilityGateway? libraryNavigation;
}
