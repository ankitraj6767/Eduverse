import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../design_system/edu_theme.dart';
import '../features/schools/presentation/public_admission_forms_screen.dart';
import '../features/schools/presentation/school_screens.dart';
import '../features/workspace/presentation/applicant_status_screen.dart';
import '../features/workspace/presentation/applicant_submission_screen.dart';
import '../features/workspace/presentation/workspace_lifecycle.dart';
import '../features/workspace/presentation/workspace_screen.dart';

String? _catalogueAfter(GoRouterState state) {
  final values = state.uri.queryParametersAll['after'];
  return values == null ? null : values.length == 1 ? values.single : '';
}

class EduverseApp extends StatefulWidget {
  const EduverseApp({super.key, this.initialLocation});

  final String? initialLocation;

  @override
  State<EduverseApp> createState() => _EduverseAppState();
}

class _EduverseAppState extends State<EduverseApp> {
  late final _router = GoRouter(
    initialLocation: widget.initialLocation,
    routes: [
      GoRoute(path: '/', builder: (_, _) => const FindSchoolScreen()),
      GoRoute(
        path: '/workspace',
        builder: (_, _) => const WorkspaceLifecycle(child: WorkspaceScreen()),
      ),
      GoRoute(
        name: 'applicant-submission',
        path: '/application-submit/:slug/:formKey',
        builder: (_, state) => ApplicantSubmissionRoute(
          rawSlug: state.pathParameters['slug']!,
          rawFormKey: state.pathParameters['formKey']!,
        ),
      ),
      GoRoute(
        name: 'applicant-status',
        path: '/application-status/:slug/:formKey',
        builder: (_, state) => ApplicantStatusRoute(
          rawSlug: state.pathParameters['slug']!,
          rawFormKey: state.pathParameters['formKey']!,
        ),
      ),
      GoRoute(
        path: '/schools/:slug',
        builder: (_, state) =>
            SchoolScreen(rawSlug: state.pathParameters['slug']!),
        routes: [
          GoRoute(
            path: 'admission-forms',
            builder: (_, state) => PublicAdmissionFormsScreen(
              rawSlug: state.pathParameters['slug']!,
              rawAfter: _catalogueAfter(state),
            ),
            routes: [
              GoRoute(
                path: ':formKey',
                builder: (_, state) => PublicAdmissionFormsScreen(
                  rawSlug: state.pathParameters['slug']!,
                  rawFormKey: state.pathParameters['formKey']!,
                  rawAfter: _catalogueAfter(state),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (_, _) => const SchoolStatusScreen(
      title: 'Page unavailable',
      message: 'Return to school search to open an available school.',
    ),
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Eduverse',
    routerConfig: _router,
    theme: EduTheme.build(Brightness.light),
    darkTheme: EduTheme.build(Brightness.dark),
  );
}
