import 'dart:async';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/design_system/edu_theme.dart';
import 'package:eduverse_mobile/features/schools/data/school_providers.dart';
import 'package:eduverse_mobile/features/schools/data/school_repository.dart';
import 'package:eduverse_mobile/features/schools/domain/school_brand.dart';
import 'package:eduverse_mobile/features/schools/presentation/school_screens.dart'
    show SchoolScreen;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeRepository implements SchoolRepository {
  final calls = <SchoolSlug>[];
  final responses = <Completer<SchoolBrand>>[];
  final cancellations = <CancelToken?>[];

  @override
  Future<SchoolBrand> fetchBrand(SchoolSlug slug, {CancelToken? cancelToken}) {
    calls.add(slug);
    cancellations.add(cancelToken);
    final completer = Completer<SchoolBrand>();
    responses.add(completer);
    return completer.future;
  }
}

SchoolBrand brand(String slug, String name, int seed) => SchoolBrand(
  slug: SchoolSlug.tryParse(slug)!,
  displayName: name,
  brandColor: seed,
  locale: 'en-IN',
  timezone: 'Asia/Kolkata',
);

Widget app(FakeRepository repository, {String? initialLocation}) =>
    ProviderScope(
      overrides: [schoolRepositoryProvider.overrideWithValue(repository)],
      child: EduverseApp(initialLocation: initialLocation),
    );

Future<void> search(WidgetTester tester, String code) async {
  await tester.enterText(find.byType(TextFormField), code);
  final open = find.widgetWithText(FilledButton, 'Open school');
  await tester.ensureVisible(open);
  await tester.tap(open);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('mismatched school input never reaches the repository', (
    tester,
  ) async {
    final repository = FakeRepository();
    await tester.pumpWidget(app(repository));
    await search(tester, '../admin');
    expect(
      find.text('Enter a valid school code, such as oak-grove.'),
      findsOneWidget,
    );
    expect(repository.calls, isEmpty);
  });

  testWidgets(
    'looks up and themes each school, without showing old school details',
    (tester) async {
      final repository = FakeRepository();
      await tester.pumpWidget(app(repository));
      await search(tester, ' OAK-GROVE ');
      expect(find.text('Finding your school'), findsOneWidget);
      expect(repository.calls.single.value, 'oak-grove');

      repository.responses[0].complete(
        brand('oak-grove', 'Oak Grove School', 0xff87461a),
      );
      await tester.pumpAndSettle();
      final first = find.text('Oak Grove School');
      expect(first, findsOneWidget);
      final firstColor = Theme.of(tester.element(first)).colorScheme.primary;

      final another = find.text('Find another school');
      await tester.ensureVisible(another);
      await tester.tap(another);
      await tester.pumpAndSettle();
      expect(repository.cancellations.first!.isCancelled, isTrue);
      await search(tester, 'maple-hill');
      expect(find.text('Oak Grove School'), findsNothing);
      repository.responses[1].complete(
        brand('maple-hill', 'Maple Hill School', 0xff152d88),
      );
      await tester.pumpAndSettle();
      final second = find.text('Maple Hill School');
      expect(second, findsOneWidget);
      final secondColor = Theme.of(tester.element(second)).colorScheme.primary;
      expect(secondColor, isNot(firstColor));
      expect(find.text('Asia/Kolkata'), findsOneWidget);

      final thirdSchool = find.text('Find another school');
      await tester.ensureVisible(thirdSchool);
      await tester.tap(thirdSchool);
      await tester.pumpAndSettle();
      await search(tester, 'ridge-view');
      expect(find.text('Maple Hill School'), findsNothing);
      repository.responses[2].complete(
        SchoolBrand.fromJson({
          'slug': 'ridge-view',
          'displayName': 'रिज व्यू विद्यालय',
          'brandColor': {'version': 2, 'seed': '#152D88'},
          'locale': 'hi-IN',
          'timezone': 'Asia/Kolkata',
        }),
      );
      await tester.pumpAndSettle();
      final third = find.text('रिज व्यू विद्यालय');
      expect(third, findsOneWidget);
      final theme = Theme.of(tester.element(third));
      expect(
        theme.colorScheme.primary,
        EduTheme.build(theme.brightness).colorScheme.primary,
      );
      expect(theme.colorScheme.primary, isNot(firstColor));
      expect(theme.colorScheme.primary, isNot(secondColor));
      expect(find.text('Browse admission forms'), findsOneWidget);
    },
  );

  testWidgets(
    'visible public school reloads the exact published theme after app resume',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final repository = FakeRepository();
      await tester.pumpWidget(
        app(repository, initialLocation: '/schools/oak-grove'),
      );
      await tester.pump();
      expect(repository.calls.map((slug) => slug.value), ['oak-grove']);
      repository.responses.single.complete(
        brand('oak-grove', 'Oak Grove School', 0xff87461a),
      );
      await tester.pumpAndSettle();
      final original = find.text('Oak Grove School');
      final initialTheme = Theme.of(tester.element(original));
      final neutral = EduTheme.build(initialTheme.brightness).colorScheme;
      expect(initialTheme.colorScheme, isNot(neutral));

      Future<void> resume() async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 30));
      }

      await resume();
      expect(repository.calls.map((slug) => slug.value), [
        'oak-grove',
        'oak-grove',
      ]);
      expect(repository.cancellations.first!.isCancelled, isTrue);
      final pending = find.text('Finding your school');
      expect(original, findsNothing);
      expect(Theme.of(tester.element(pending)).colorScheme, neutral);
      const newSeed = Color(0xff152d88);
      repository.responses.last.complete(
        brand('oak-grove', 'Oak Grove School updated', 0xff152d88),
      );
      await tester.pumpAndSettle();
      final updated = find.text('Oak Grove School updated');
      expect(
        Theme.of(tester.element(updated)).colorScheme,
        EduTheme.build(initialTheme.brightness, brand: newSeed).colorScheme,
      );

      await resume();
      expect(repository.calls, hasLength(3));
      expect(updated, findsNothing);
      repository.responses.last.complete(
        SchoolBrand.fromJson({
          'slug': 'oak-grove',
          'displayName': 'Oak Grove with a new theme version',
          'brandColor': {'version': 2, 'seed': '#87461A'},
          'locale': 'en-IN',
          'timezone': 'Asia/Kolkata',
        }),
      );
      await tester.pumpAndSettle();
      final fallback = find.text('Oak Grove with a new theme version');
      expect(Theme.of(tester.element(fallback)).colorScheme, neutral);
      expect(find.text('Browse admission forms'), findsOneWidget);

      await resume();
      expect(repository.calls, hasLength(4));
      repository.responses.last.completeError(
        const SchoolFailure(SchoolFailureKind.notFound),
      );
      await tester.pumpAndSettle();
      expect(find.text('School not found'), findsOneWidget);
      expect(fallback, findsNothing);
      expect(find.text('Browse admission forms'), findsNothing);
      expect(
        repository.calls.every((slug) => slug.value == 'oak-grove'),
        isTrue,
      );
    },
  );

  testWidgets(
    'a covered school profile does not start a brand reload on resume',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final repository = FakeRepository();
      await tester.pumpWidget(
        app(repository, initialLocation: '/schools/oak-grove'),
      );
      await tester.pump();
      repository.responses.single.complete(
        brand('oak-grove', 'Oak Grove School', 0xff87461a),
      );
      await tester.pumpAndSettle();
      final forms = find.text('Browse admission forms');
      await tester.ensureVisible(forms);
      await tester.tap(forms);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back to school profile'), findsOneWidget);
      expect(find.byType(SchoolScreen, skipOffstage: false), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(repository.calls.map((slug) => slug.value), ['oak-grove']);
    },
  );

  testWidgets('school search fits a narrow viewport with enlarged text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(app(FakeRepository()));
    await tester.ensureVisible(find.text('Open school'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'deep linked school can retry temporary failure and surface not found',
    (tester) async {
      final repository = FakeRepository();
      await tester.pumpWidget(
        app(repository, initialLocation: '/schools/oak-grove'),
      );
      await tester.pump();
      repository.responses.single.completeError(
        const SchoolFailure(SchoolFailureKind.unavailable),
      );
      await tester.pumpAndSettle();
      expect(find.text('Could not reach the directory'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(repository.calls.length, 2);
      repository.responses.last.completeError(
        const SchoolFailure(SchoolFailureKind.notFound),
      );
      await tester.pumpAndSettle();
      expect(find.text('School not found'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    },
  );
}
