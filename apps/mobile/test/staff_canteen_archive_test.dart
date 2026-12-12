import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Size;

import 'my_children_test.dart' show activeMember, membershipPath;
import 'workspace_directory_test.dart' show schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _date = '2027-03-09';
const _category = '745ca638-bdb3-4b7a-ba86-000000000001';
const _root = '/api/v1/schools/$schoolId/canteen';
const _caps = '$_root/capabilities';
const _categories = '$_root/categories';
const _menus = '$_categories/$_category/menus';
const _member = '/api/v1/schools/$schoolId/my-canteen/capabilities';
const _check = 'Check recorded withdrawal';
const _title = 'Recorded menu withdrawal';
const _oldDraft = 'Earlier draft menu';
const _oldPublished = 'Earlier published menu';
const _replacement = 'Replacement menu';
const _food = 'Previously saved foods';
const _first = 'First-page menu';
const _draft = 'Draft abandoned';
const _published = 'Published, then withdrawn';
const _unverified =
    'The withdrawal disposition for this menu could not be verified';
const _denied = 'Access no longer available';

String _id(int i) => '745ca638-bdb3-4b7a-ba86-${i.toString().padLeft(12, '0')}';
String _detail(int i) => '$_menus/${_id(i)}';
String _archive(int i) => '${_detail(i)}/archived-disposition';

Map<String, Object?> _saved(int i, String title, String state, int revision) =>
    {
      'id': _id(i),
      'categoryLabel': title,
      'servingOn': _date,
      'startsAt': '12:15',
      'endsAt': '13:00',
      'timezone': 'Asia/Kolkata',
      'foods': [_food],
      'state': state,
      'revision': revision,
    };

Map<String, Object?> _archiveRow(int i) => {
  'schoolId': schoolId,
  'categoryId': _category,
  'menuId': _id(i),
  'servingOn': _date,
  'revision': i == 21 ? 1 : 2,
  'disposition': i == 21 ? 'ABANDONED_DRAFT' : 'PUBLISHED_THEN_WITHDRAWN',
};

ResponseBody _wire(
  Object? body, {
  int status = 200,
  bool private = true,
  bool ranged = false,
  String media = 'application/json',
  String? raw,
}) => ResponseBody.fromString(
  raw ?? jsonEncode(body),
  status,
  headers: {
    'content-type': [media],
    if (private) 'cache-control': ['no-store'],
    if (ranged) 'content-range': ['bytes 0-99/100'],
  },
);

class _ArchiveFake implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  int archiveReads = 0;
  bool pageTwo = false;
  bool denyFinalCap = false;
  bool revokeFinal = false;
  bool weakCapability = false;
  FutureOr<ResponseBody> Function(RequestOptions)? reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? bytes,
    Future<void>? cancel,
  ) async {
    calls.add(r);
    if (r.method != 'GET') return _wire(null, status: 405);
    if (r.path == _archive(21) || r.path == _archive(22)) {
      archiveReads++;
      final custom = reply;
      return custom == null
          ? _wire(_archiveRow(r.path == _archive(21) ? 21 : 22))
          : await custom(r);
    }
    final draft = _saved(21, _oldDraft, 'WITHDRAWN', 1);
    final published = _saved(22, _oldPublished, 'WITHDRAWN', 2);
    final replacement = _saved(23, _replacement, 'PUBLISHED', 1);
    return switch (r.path) {
      membershipPath => _wire([
        {
          ...activeMember,
          'permissions': revokeFinal && archiveReads > 0
              ? []
              : ['canteen.read'],
        },
      ]),
      _member => _wire({
        'enabled': true,
        'schoolToday': _date,
        'disclaimer': 'Planned foods only.',
      }),
      _caps => _wire({
        'canRead': !(denyFinalCap && archiveReads > 0),
        'canConfigureCategories': false,
        'canDraft': false,
        'canPublish': false,
        'schoolToday': _date,
        'timezone': 'Asia/Kolkata',
        'guidance': 'Enter food names only.',
      }, private: !weakCapability),
      _categories => _wire([
        {
          'id': _category,
          'code': 'LUNCH',
          'label': 'Saved lunch',
          'enabled': true,
          'revision': 0,
        },
      ]),
      _menus when pageTwo && r.queryParameters['after'] == null => _wire(
        List.generate(
          12,
          (i) => _saved(
            i + 1,
            i == 0 ? _first : 'Other menu ${i + 1}',
            'DRAFT',
            0,
          ),
        ),
      ),
      _menus => _wire([draft, published, replacement]),
      _ when r.path == _detail(21) => _wire(draft),
      _ when r.path == _detail(22) => _wire(published),
      _ when r.path == _detail(23) => _wire(replacement),
      _ => _wire(null, status: 404),
    };
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<void> tap(WidgetTester t, String label, {bool settle = true}) async {
    final target = find.text(label).hitTestable();
    if (target.evaluate().isEmpty) {
      try {
        await t.scrollUntilVisible(
          target,
          140,
          maxScrolls: 100,
          scrollable: find.byType(Scrollable).first,
        );
      } on StateError {
        fail('Could not find "$label" on the exact saved menu.');
      }
    }
    expect(target, findsOneWidget);
    await t.tap(target);
    if (settle) await t.pumpAndSettle();
  }

  Future<void> openMenus(
    WidgetTester t,
    _ArchiveFake api, {
    bool narrow = false,
  }) async {
    if (narrow) {
      t.view.physicalSize = const Size(320, 680);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = api;
    final session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    addTearDown(() {
      session.dispose();
      dio.close(force: true);
    });
    await session.restore();
    await session.signIn();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, SchoolDirectory(dio, session)),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, 'Oak Grove');
    await tap(t, 'Canteen menus');
    await tap(t, 'Review staff meal schedules');
    await tap(t, 'Saved lunch');
  }

  testWidgets(
    'staff can check the exact terminal menu withdrawal at phone width and return to page two',
    (t) async {
      final api = _ArchiveFake()..pageTwo = true;
      await openMenus(t, api, narrow: true);
      await tap(t, 'Next page');
      await tap(t, _oldPublished);
      expect(api.archiveReads, 0);
      final start = api.calls.length;
      await tap(t, _check);
      expect(find.text(_title), findsOneWidget);
      final recorded = find.text(_published);
      if (recorded.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          recorded,
          105,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(recorded, findsOneWidget);
      expect(find.text(_draft), findsNothing);
      final limitation = find.textContaining(
        'does not confirm whether meals were served',
      );
      if (limitation.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          limitation,
          105,
          scrollable: find.byType(Scrollable).first,
        );
      }
      expect(limitation, findsOneWidget);
      expect(find.text(_replacement), findsNothing);
      expect(find.text(_food), findsNothing);
      expect(find.textContaining(_id(22)), findsNothing);
      expect(t.takeException(), isNull);
      final reads = api.calls.skip(start).toList();
      expect(reads.map((r) => r.path), [
        membershipPath,
        _caps,
        _archive(22),
        membershipPath,
        _caps,
      ]);
      expect(reads[2].queryParameters, {'day': _date});
      expect(
        reads.every(
          (r) =>
              r.method == 'GET' &&
              r.data == null &&
              !r.followRedirects &&
              r.headers['Cache-Control'] == 'no-store',
        ),
        isTrue,
      );
      await tap(t, 'Back to this saved menu');
      expect(api.calls.where((r) => r.path == _detail(22)), hasLength(2));
      await tap(t, 'Back to saved menus');
      expect(
        api.calls
            .where((r) => r.path == _menus)
            .map((r) => r.queryParameters['after']),
        [null, _id(12), _id(12)],
      );
      expect(find.text(_first), findsNothing);
      expect(
        api.calls.where(
          (r) => r.path.contains('current-on-date') || r.path == _detail(23),
        ),
        isEmpty,
      );
    },
  );

  testWidgets(
    'draft abandonment is distinct and a current same-day replacement has no archive action',
    (t) async {
      final api = _ArchiveFake();
      await openMenus(t, api);
      await tap(t, _replacement);
      expect(find.text(_check), findsNothing);
      await tap(t, 'Back to saved menus');
      await tap(t, _oldDraft);
      await tap(t, _check);
      expect(find.text(_draft), findsOneWidget);
      expect(find.text(_published), findsNothing);
      expect(api.calls.where((r) => r.path == _archive(21)), hasLength(1));
      expect(api.calls.where((r) => r.path == _archive(23)), isEmpty);
    },
  );

  testWidgets(
    'partial, malformed, or different archive proof never substitutes another menu',
    (t) async {
      final api = _ArchiveFake();
      await openMenus(t, api);
      await tap(t, _oldDraft);
      final row = _archiveRow(21);
      final controls = [
        _wire(null, status: 404, raw: ''),
        _wire(row, status: 206),
        _wire(row, ranged: true),
        _wire(row, private: false),
        _wire(row, media: 'text/plain'),
        _wire({...row, 'schoolId': _id(200)}),
        _wire({...row, 'categoryId': _id(2)}),
        _wire({...row, 'menuId': _id(22)}),
        _wire({...row, 'servingOn': '2027-03-08'}),
        _wire({...row, 'revision': 2}),
        _wire({...row, 'disposition': 'PUBLISHED_THEN_WITHDRAWN'}),
        _wire({...row, 'actor': 'Never part of the archive projection'}),
        _wire(
          null,
          raw: jsonEncode(
            row,
          ).replaceFirst('"menuId":', r'"men\u0075Id":"duplicate","menuId":'),
        ),
      ];
      for (var i = 0; i < controls.length; i++) {
        api.reply = (_) => controls[i];
        await tap(t, i == 0 ? _check : 'Try again');
        expect(find.text(_unverified), findsOneWidget, reason: 'control $i');
        expect(find.text(_draft), findsNothing);
        expect(find.text(_published), findsNothing);
        expect(find.text(_replacement), findsNothing);
        expect(find.text(_food), findsNothing);
      }
      api.reply = null;
      await tap(t, 'Try again');
      expect(find.text(_draft), findsOneWidget);
      expect(
        api.calls.where(
          (r) =>
              r.path == _archive(22) ||
              r.path == _detail(23) ||
              r.path.contains('current-on-date'),
        ),
        isEmpty,
      );
      expect(api.archiveReads, controls.length + 1);
    },
  );

  testWidgets(
    'missing private capability fails closed before the archive read',
    (t) async {
      final api = _ArchiveFake();
      await openMenus(t, api);
      await tap(t, _oldDraft);
      api.weakCapability = true;
      await tap(t, _check);
      expect(find.text(_unverified), findsOneWidget);
      expect(find.text(_draft), findsNothing);
      expect(api.archiveReads, 0);
      expect(api.calls.last.path, _caps);
    },
  );

  testWidgets(
    'late capability or membership removal hides the returned exact archive',
    (t) async {
      final api = _ArchiveFake()..denyFinalCap = true;
      await openMenus(t, api);
      await tap(t, _oldDraft);
      await tap(t, _check);
      expect(find.text(_denied), findsOneWidget);
      expect(find.text(_draft), findsNothing);
      expect(find.text(_food), findsNothing);
      expect(api.calls.last.path, _caps);
      api.denyFinalCap = false;
      await tap(t, 'Back to this saved menu');
      api.reply = (_) {
        api.revokeFinal = true;
        return _wire(_archiveRow(21));
      };
      await tap(t, _check);
      expect(find.text(_denied), findsOneWidget);
      expect(find.text(_draft), findsNothing);
      expect(api.calls.last.path, membershipPath);
      expect(api.archiveReads, 2);
    },
  );

  testWidgets(
    'relock cancels an exact archive read and never promotes its late result',
    (t) async {
      final pending = Completer<ResponseBody>();
      final api = _ArchiveFake()..reply = (_) => pending.future;
      await openMenus(t, api);
      await tap(t, _oldDraft);
      await tap(t, _check, settle: false);
      for (var i = 0; i < 30 && api.archiveReads == 0; i++) {
        await t.pump(const Duration(milliseconds: 30));
      }
      expect(api.archiveReads, 1);
      final request = api.calls.last;
      expect(request.path, _archive(21));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(request.cancelToken?.isCancelled, isTrue);
      pending.complete(_wire(_archiveRow(21)));
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text(_draft), findsNothing);
      expect(find.text(_check), findsNothing);
      expect(api.archiveReads, 1);
    },
  );
}
