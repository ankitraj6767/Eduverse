import 'dart:ui' show SemanticsAction;

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/design_system/edu_theme.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, Color, FilledButton, Scrollable, Size, Theme;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show DirectoryAdapter, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _appearance = '/api/v1/schools/$schoolId/workspace-appearance';
const _library = '/api/v1/schools/$schoolId/my-library/capability';
const _button = 'Search or browse catalog';
const _extreme = Color(0xffffff00);

void main() {
  for (final mode in Brightness.values) {
    for (final branded in [false, true]) {
      testWidgets(
        '${mode.name} ${branded ? "yellow seed" : "neutral"} workspace library text and button contrast',
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = mode;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await tester.binding.setSurfaceSize(const Size(810, 980));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
          final session = WorkspaceSession(
            FakeAuth(),
            MemoryVault(),
            now: () => now,
          );
          addTearDown(() => dio.close(force: true));
          addTearDown(session.dispose);
          final directory = SchoolDirectory(dio, session);
          final adapter = DirectoryAdapter(
            (r) => switch (r.path) {
              membershipPath => (200, [activeMember]),
              _library => (200, {'enabled': true}),
              _appearance when branded => (
                200,
                {'schoolId': schoolId, 'schemaVersion': 1, 'accent': '#FFFF00'},
              ),
              _ => (404, null),
            },
          );
          dio.httpClientAdapter = adapter;
          await session.restore();
          await session.signIn();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                workspaceProvider.overrideWithValue(
                  WorkspaceRuntime.withSchoolAppearance(session, directory),
                ),
              ],
              child: const EduverseApp(initialLocation: '/workspace'),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Oak Grove'));
          await tester.pumpAndSettle();
          final tool = find.text('Library catalog').hitTestable();
          await tester.scrollUntilVisible(
            tool,
            160,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(tool);
          await tester.pumpAndSettle();

          final heading = find.text('Library catalog').hitTestable();
          final button = find
              .widgetWithText(FilledButton, _button)
              .hitTestable();
          expect(heading, findsOneWidget);
          expect(button, findsOneWidget);
          final rendered = Theme.of(tester.element(button)).colorScheme;
          final expected = EduTheme.build(
            mode,
            brand: branded ? _extreme : EduTheme.seed,
          ).colorScheme;
          expect(rendered, expected);
          final header = tester.getSemantics(heading).getSemanticsData();
          expect(header.label, 'Library catalog\nOak Grove');
          expect(header.flagsCollection.isHeader, isTrue);
          final action = tester.getSemantics(button).getSemanticsData();
          expect(action.label, _button);
          expect(action.flagsCollection.isButton, isTrue);
          expect(action.hasAction(SemanticsAction.tap), isTrue);

          await expectLater(tester, meetsGuideline(textContrastGuideline));
          expect(adapter.requests.map((r) => r.path), [
            membershipPath,
            _appearance,
            _library,
          ]);
        },
      );
    }
  }
}
