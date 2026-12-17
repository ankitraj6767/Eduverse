import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:eduverse_mobile/app/eduverse_app.dart';
import 'package:eduverse_mobile/features/workspace/auth/workspace_session.dart';
import 'package:eduverse_mobile/features/workspace/data/school_directory.dart';
import 'package:eduverse_mobile/features/workspace/data/workspace_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show AppLifecycleState, Scrollable, Semantics, TextField;

import 'my_children_test.dart'
    show
        activeMember,
        child,
        childrenPath,
        fullPage,
        membershipPath,
        otherMember;
import 'workspace_directory_test.dart' show DirectoryAdapter, failure, schoolId;
import 'workspace_session_test.dart' show FakeAuth, MemoryVault, now;

const _calendar = '/api/v1/schools/$schoolId/my-calendar';
const _cap =
    '/api/v1/schools/$schoolId/calendar-event-registration/capabilities';
const _student = '/api/v1/schools/$schoolId/my-student';
const _title = 'Synthetic science showcase';
const _start = '2028-03-10';
const _end = '2028-03-20';
const _opens = '2028-03-01';
const _closes = '2028-03-09';
const _today = '2028-03-02';
String _eventId(int n) =>
    'f6105b0e-cc5c-476b-b6d9-${n.toString().padLeft(12, '0')}';
String _seatId(int n) =>
    'a6105b0e-cc5c-476b-b6d9-${n.toString().padLeft(12, '0')}';
String _seat(int n) => '$_calendar/events/${_eventId(n)}/registration';
String _linked(int event, int n) =>
    '${_seat(event)}/children/${child(n)['studentId']}';
String _cancel(int n) => '${_seat(1)}/${_seatId(n)}/cancellation';

Map<String, Object?> _event(
  int n, {
  String kind = 'EVENT',
  String title = _title,
}) => {
  'id': _eventId(n),
  'kind': kind,
  'title': title,
  'startsOn': _start,
  'endsOn': _start,
  'classLabel': null,
  'section': null,
};
Map<String, Object?> _roles({bool own = true, bool linked = true}) => {
  'canReadCapacity': true,
  'canManageCapacity': false,
  'canRegisterSelf': own,
  'canReadLinkedChildren': linked,
  'schoolToday': _today,
};
Map<String, Object?> _receipt(int n, {bool cancelled = false}) => {
  'id': _seatId(n),
  'state': cancelled ? 'CANCELLED' : 'REGISTERED',
  'revision': cancelled ? 1 : 0,
};
Map<String, Object?> _snapshot({
  bool registered = false,
  bool guardian = false,
  bool offered = true,
  int seat = 1,
}) => {
  'enabled': true,
  'accepting': offered,
  'seatAvailable': offered,
  'canRegister': !guardian && offered && !registered,
  'canCancel': !guardian && registered,
  'opensOn': _opens,
  'closesOn': _closes,
  'schoolToday': _today,
  'registration': registered ? _receipt(seat) : null,
};

(int, Object?) _standard(RequestOptions r) => switch (r.path) {
  membershipPath => (200, [activeMember]),
  _calendar => (
    200,
    [_event(1), _event(2, kind: 'CLOSURE', title: 'Synthetic school closure')],
  ),
  _cap => (200, _roles()),
  _student => (200, {'displayName': 'Verified synthetic learner'}),
  childrenPath => (200, [child(1)]),
  _ when r.path == _seat(1) && r.method == 'POST' => (201, _receipt(1)),
  _ when r.path == _seat(1) => (200, _snapshot()),
  _ when r.path == _linked(1, 1) => (
    200,
    _snapshot(registered: true, guardian: true),
  ),
  _ when r.path == _cancel(1) => (200, _receipt(1, cancelled: true)),
  _ => (404, null),
};

Matcher _issue(EventRegistrationWriteIssue issue) => throwsA(
  isA<EventRegistrationWriteFailure>().having(
    (value) => value.issue,
    'issue',
    issue,
  ),
);

void main() {
  late WorkspaceSession session;
  late Dio dio;
  late SchoolDirectory directory;
  final school = SchoolMembership.fromJson(activeMember);
  final range = SchoolCalendarRange.tryParse(_start, _end)!;
  final denied = failure(DirectoryFailureKind.forbidden);
  final invalid = failure(DirectoryFailureKind.invalidResponse);

  setUp(() {
    session = WorkspaceSession(FakeAuth(), MemoryVault(), now: () => now);
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (response.requestOptions.path == childrenPath &&
              response.headers.value('cache-control') == null) {
            response.headers.set('Cache-Control', 'no-store');
          }
          handler.next(response);
        },
      ),
    );
    directory = SchoolDirectory(dio, session);
  });
  tearDown(() {
    session.dispose();
    dio.close(force: true);
  });

  Future<void> signIn(DirectoryAdapter adapter) async {
    dio.httpClientAdapter = adapter;
    await session.restore();
    await session.signIn();
  }

  Future<PublishedCalendarEvent> scoped(DirectoryAdapter adapter) async {
    await signIn(adapter);
    return (await directory.myCalendar(school, range)).events.first;
  }

  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    final target = find.text(label).hitTestable();
    await tester.scrollUntilVisible(
      target,
      125,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(target);
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DirectoryAdapter adapter) async {
    await signIn(adapter);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workspaceProvider.overrideWithValue(
            WorkspaceRuntime(session, directory),
          ),
        ],
        child: const EduverseApp(initialLocation: '/workspace'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oak Grove'));
    await tester.pumpAndSettle();
    await tap(tester, 'School calendar');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), _start);
    await tester.enterText(fields.at(1), _end);
    await tester.pump();
    await tap(tester, 'Show published calendar');
    expect(find.text('View event registration'), findsOneWidget);
    await tap(tester, 'View event registration');
  }

  test(
    'second-page event provenance rechecks original calendar cursor and exact active membership',
    () async {
      var exists = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _calendar => (
            200,
            r.queryParameters.containsKey('after')
                ? exists
                      ? [_event(51)]
                      : <Object>[]
                : List.generate(50, (i) => _event(i + 1)),
          ),
          _ when r.path == _seat(51) => (200, _snapshot()),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final page = await directory.myCalendar(school, range);
      final original = (await directory.myCalendar(
        school,
        range,
        after: page.next,
      )).events.single;
      final before = adapter.requests.length;
      final result = await directory.eventRegistration(school, original);
      expect(result.canRegister, isTrue);
      expect(adapter.requests.skip(before).map((r) => r.path), [
        _cap,
        membershipPath,
        _calendar,
        _student,
        _seat(51),
      ]);
      expect(adapter.requests[before + 2].queryParameters, {
        'from': _start,
        'to': _end,
        'limit': 50,
        'after': _eventId(50),
      });
      exists = false;
      await expectLater(directory.eventRegistration(school, original), denied);
      expect(adapter.requests.where((r) => r.path == _seat(51)), hasLength(1));
      await expectLater(
        directory.eventRegistration(
          SchoolMembership.fromJson(otherMember),
          original,
        ),
        denied,
      );
      final epoch = session.suspendProtectedReads();
      await session.resumeProtectedReads(epoch, revalidate: true);
      await expectLater(directory.eventRegistration(school, original), denied);
    },
  );

  test(
    'closures, disabled optional capability and changed published event never probe seats',
    () async {
      var disabled = true;
      var renamed = false;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap when disabled => (404, null),
          _calendar when renamed => (200, [_event(1, title: 'Changed event')]),
          _ => _standard(r),
        },
      );
      await signIn(adapter);
      final page = await directory.myCalendar(school, range);
      final before = adapter.requests.length;
      await expectLater(
        directory.eventRegistrationAccess(school, page.events.last),
        denied,
      );
      expect(adapter.requests.length, before);
      final flags = await directory.eventRegistrationAccess(
        school,
        page.events.first,
      );
      expect(flags.own, isFalse);
      expect(flags.linked, isFalse);
      await expectLater(
        directory.eventRegistration(school, page.events.first),
        denied,
      );
      disabled = false;
      renamed = true;
      await expectLater(
        directory.eventRegistration(school, page.events.first),
        denied,
      );
      expect(
        adapter.requests.where((r) => r.path.startsWith('$_calendar/events/')),
        isEmpty,
      );
    },
  );

  test(
    'guardian uses exact original linked child page only and never obtains write proofs',
    () async {
      var linked = true;
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _cap => (200, _roles(own: false)),
          childrenPath => (
            200,
            r.queryParameters.containsKey('after')
                ? linked
                      ? [child(51)]
                      : <Object>[]
                : fullPage(),
          ),
          _ when r.path == _linked(1, 51) => (
            200,
            _snapshot(registered: true, guardian: true),
          ),
          _ => _standard(r),
        },
      );
      final event = await scoped(adapter);
      final page = await directory.eventRegistrationChildren(school, event);
      final selected = (await directory.eventRegistrationChildren(
        school,
        event,
        after: page.next,
      )).children.single;
      final result = await directory.eventRegistration(
        school,
        event,
        child: selected,
      );
      expect(result.state, EventSeatState.registered);
      expect(ReviewedEventRegistration.review(result), isNull);
      expect(ReviewedEventCancellation.review(result), isNull);
      final trace = adapter.requests.skip(adapter.requests.length - 3).toList();
      expect(trace.map((r) => r.path), [
        childrenPath,
        _linked(1, 51),
        childrenPath,
      ]);
      for (final proof in [trace.first, trace.last]) {
        expect(proof.queryParameters, {
          'limit': 50,
          'after': child(50)['studentId'],
        });
      }
      expect(trace[1].queryParameters, isEmpty);
      linked = false;
      await expectLater(
        directory.eventRegistration(school, event, child: selected),
        denied,
      );
      await expectLater(directory.eventRegistration(school, event), denied);
      expect(
        adapter.requests.where((r) => r.path == _linked(1, 51)),
        hasLength(1),
      );
      expect(
        adapter.requests.where((r) => r.path == _student || r.path == _seat(1)),
        isEmpty,
      );
    },
  );

  test(
    'mismatched date window, seat revision, write capability or owner metadata fail closed',
    () async {
      var view = _snapshot();
      var other = _snapshot(registered: true, guardian: true);
      final adapter = DirectoryAdapter(
        (r) => switch (r.path) {
          _ when r.path == _seat(1) => (200, view),
          _ when r.path == _linked(1, 1) => (200, other),
          _ => _standard(r),
        },
      );
      final event = await scoped(adapter);
      for (final changes in <Map<String, Object?>>[
        {'ownerName': 'Confidential'},
        {'opensOn': null},
        {'closesOn': _start},
        {'schoolToday': _start},
        {
          'registration': {..._receipt(1), 'revision': 1},
        },
        {'canCancel': true},
        {'accepting': false},
        {'seatAvailable': false},
      ]) {
        view = {..._snapshot(), ...changes};
        await expectLater(directory.eventRegistration(school, event), invalid);
      }
      final selected = (await directory.eventRegistrationChildren(
        school,
        event,
      )).children.single;
      other = {...other, 'canCancel': true};
      await expectLater(
        directory.eventRegistration(school, event, child: selected),
        invalid,
      );
    },
  );

  test(
    'one same-operation retry only after fresh exact lookup, never a third write',
    () async {
      var num = 0;
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'POST') {
          num++;
          return (503, null);
        }
        return _standard(r);
      });
      final event = await scoped(adapter);
      final initial = await directory.eventRegistration(school, event);
      final reviewed = ReviewedEventRegistration.review(initial)!;
      expect(
        (await directory.checkEventRegistrationRetry(school, reviewed)).retry,
        isNull,
      );
      Future<void> start() => directory.submitReviewedEventRegistration(
        school,
        reviewed,
        cancel: CancelToken(),
      );
      await expectLater(
        start(),
        _issue(EventRegistrationWriteIssue.unconfirmed),
      );
      await expectLater(start(), _issue(EventRegistrationWriteIssue.denied));
      final checked = await directory.checkEventRegistrationRetry(
        school,
        reviewed,
      );
      expect(adapter.requests.last.path, _seat(1));
      expect(adapter.requests.last.method, 'GET');
      final retry = checked.retry!;
      Future<void> retryWrite() => directory.retryReviewedEventRegistration(
        school,
        retry,
        cancel: CancelToken(),
      );
      await expectLater(
        retryWrite(),
        _issue(EventRegistrationWriteIssue.unconfirmed),
      );
      expect(
        (await directory.checkEventRegistrationRetry(school, reviewed)).retry,
        isNull,
      );
      await expectLater(
        retryWrite(),
        _issue(EventRegistrationWriteIssue.denied),
      );
      expect(num, 2);
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(jsonEncode(writes.first.data), jsonEncode(writes.last.data));
      expect((writes.first.data as Map).keys, ['operationId']);
      expect(
        (writes.first.data as Map)['operationId'],
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
    },
  );

  test(
    'cancel is freshly reviewed exact existing revision and the intent is single-use',
    () async {
      var newSeat = false;
      final adapter = DirectoryAdapter(
        (r) => r.path == _seat(1)
            ? (
                200,
                _snapshot(
                  registered: true,
                  offered: false,
                  seat: newSeat ? 2 : 1,
                ),
              )
            : _standard(r),
      );
      final event = await scoped(adapter);
      final initial = await directory.eventRegistration(school, event);
      final reviewed = ReviewedEventCancellation.review(initial)!;
      Future<void> send(ReviewedEventCancellation review) =>
          directory.cancelReviewedEventRegistration(
            school,
            review,
            cancel: CancelToken(),
          );
      newSeat = true;
      await expectLater(
        send(reviewed),
        _issue(EventRegistrationWriteIssue.stale),
      );
      expect(adapter.requests.where((r) => r.method == 'PUT'), isEmpty);
      newSeat = false;
      await expectLater(
        send(reviewed),
        _issue(EventRegistrationWriteIssue.denied),
      );
      await send(
        ReviewedEventCancellation.review(
          await directory.eventRegistration(school, event),
        )!,
      );
      final write = adapter.requests.last;
      expect(write.path, _cancel(1));
      expect(write.data, {'expectedRevision': 0});
      expect(write.followRedirects, isFalse);
    },
  );

  testWidgets(
    'explicit review, exact check, then same request retry when still unconfirmed',
    (tester) async {
      var posts = 0;
      final adapter = DirectoryAdapter(
        (r) => r.method == 'POST'
            ? (++posts == 1 ? (503, null) : (200, _receipt(1)))
            : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'My event registration');
      await tap(tester, 'Review event registration');
      expect(posts, 0);
      await tap(tester, 'Confirm event registration');
      expect(posts, 1);
      expect(find.text('Retry original event registration'), findsNothing);
      await tester.tap(find.text('Check current registration'));
      await tester.pumpAndSettle();
      expect(adapter.requests.last.path, _seat(1));
      expect(adapter.requests.last.method, 'GET');
      await tap(tester, 'Review original request');
      await tap(tester, 'Retry original event registration');
      expect(posts, 2);
      expect(find.text('Registration request confirmed'), findsOneWidget);
      final writes = adapter.requests.where((r) => r.method == 'POST').toList();
      expect(writes.first.data, writes.last.data);
    },
  );

  testWidgets('confirmed active seat after uncertainty suppresses retry', (
    tester,
  ) async {
    var started = false;
    final adapter = DirectoryAdapter((r) {
      if (r.method == 'POST') {
        started = true;
        return (503, null);
      }
      if (r.path == _seat(1) && started) {
        return (200, _snapshot(registered: true));
      }
      return _standard(r);
    });
    await open(tester, adapter);
    await tap(tester, 'My event registration');
    await tap(tester, 'Review event registration');
    await tap(tester, 'Confirm event registration');
    await tester.tap(find.text('Check current registration'));
    await tester.pumpAndSettle();
    expect(find.text('Status: Registered'), findsOneWidget);
    expect(find.text('Review original request'), findsNothing);
    expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
  });

  testWidgets(
    'own registration status distinguishes school days and exposes a live region without actions',
    (tester) async {
      var schoolDay = '2028-02-29';
      final adapter = DirectoryAdapter(
        (r) => r.path == _seat(1)
            ? (200, {..._snapshot(offered: false), 'schoolToday': schoolDay})
            : _standard(r),
      );
      await open(tester, adapter);
      await tap(tester, 'My event registration');

      void expectStatus(String message) {
        final text = find.text(message);
        expect(text, findsOneWidget);
        expect(
          find.ancestor(
            of: text,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('Review event registration'), findsNothing);
      }

      expectStatus('Registration has not opened yet.');
      schoolDay = _closes;
      await tap(tester, 'Refresh event registration');
      expectStatus('Registration intake is not currently open.');
      expect(find.text('Registration has not opened yet.'), findsNothing);
      schoolDay = _start;
      await tap(tester, 'Refresh event registration');
      expectStatus('The registration window has closed.');
      expect(
        find.text('Registration intake is not currently open.'),
        findsNothing,
      );
      expect(adapter.requests.where((r) => r.path == _seat(1)), hasLength(3));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'guardian chooses linked child and sees no identity or write controls in seat view',
    (tester) async {
      final adapter = DirectoryAdapter(
        (r) => r.path == _cap ? (200, _roles(own: false)) : _standard(r),
      );
      await open(tester, adapter);
      expect(find.text('My event registration'), findsNothing);
      await tap(tester, 'Linked child registration');
      expect(adapter.requests.where((r) => r.path == _linked(1, 1)), isEmpty);
      await tap(tester, 'Linked child 1');
      expect(find.text('Status: Registered'), findsOneWidget);
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text(_seatId(1)), findsNothing);
      expect(find.text('Review event registration'), findsNothing);
      expect(find.text('Review event cancellation'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'late child link loss with a retained sibling withholds the seat status',
    (tester) async {
      final pending = Completer<(int, Object?)>();
      var unlinked = false;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap) return (200, _roles(own: false));
        if (r.path == childrenPath) {
          return (200, [if (!unlinked) child(1), child(2)]);
        }
        if (r.path == _linked(1, 1)) return pending.future;
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'Linked child registration');
      await tap(tester, 'Linked child 1', settle: false);
      for (var i = 0;
          i < 20 && adapter.requests.last.path != _linked(1, 1);
          i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(adapter.requests.last.path, _linked(1, 1));
      expect(find.text('Status: Registered'), findsNothing);
      final before = adapter.requests.length;
      unlinked = true;
      pending.complete((200, _snapshot(registered: true, guardian: true)));
      await tester.pumpAndSettle();
      expect(find.text('Linked registration could not be verified'), findsOneWidget);
      expect(find.text('Status: Registered'), findsNothing);
      expect(find.text('No registration is recorded.'), findsNothing);
      expect(find.text('Linked child 2'), findsNothing);
      expect(find.text(_seatId(1)), findsNothing);
      expect(find.text('Review event cancellation'), findsNothing);
      expect(adapter.requests.skip(before).map((r) => (r.method, r.path)), [
        ('GET', childrenPath),
      ]);
      expect(adapter.requests.last.queryParameters, {'limit': 50});
      expect(adapter.requests.last.data, isNull);
      expect(adapter.requests.where((r) => r.path == _linked(1, 1)), hasLength(1));
      expect(adapter.requests.where((r) => r.path == _linked(1, 2)), isEmpty);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'linked exact 404 gives neutral retry and another child without inferring eligibility',
    (tester) async {
      var missing = true;
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap) return (200, _roles(own: false));
        if (r.path == childrenPath) return (200, [child(1), child(2)]);
        if (r.path == _linked(1, 1)) {
          return missing
              ? (404, null)
              : (200, _snapshot(registered: true, guardian: true));
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'Linked child registration');
      await tap(tester, 'Linked child 1');
      expect(find.text('Linked registration could not be verified'), findsOneWidget);
      expect(find.text('Status: Registered'), findsNothing);
      expect(find.text('No registration is recorded.'), findsNothing);
      expect(find.text('No registration is visible for this linked child and event.'),
          findsNothing);
      expect(find.text('Linked child 1'), findsNothing);
      expect(find.text('Review event registration'), findsNothing);

      missing = false;
      await tap(tester, 'Check this linked registration again');
      expect(find.text('Status: Registered'), findsOneWidget);
      missing = true;
      await tap(tester, 'Refresh event registration');
      expect(find.text('Linked registration could not be verified'), findsOneWidget);
      await tap(tester, 'Choose another linked child');
      expect(find.text('Choose a linked child'), findsOneWidget);
      expect(find.text('Linked child 2'), findsOneWidget);
      final reads = adapter.requests.where((r) => r.path.startsWith(_seat(1)));
      expect(reads.map((r) => r.path),
          [_linked(1, 1), _linked(1, 1), _linked(1, 1)]);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'a complete guardian receipt without a visible seat does not prove absence',
    (tester) async {
      final adapter = DirectoryAdapter((r) {
        if (r.path == _cap) return (200, _roles(own: false));
        if (r.path == _linked(1, 1)) return (200, _snapshot(guardian: true));
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'Linked child registration');
      await tap(tester, 'Linked child 1');
      expect(find.text('No registration is visible for this linked child and event.'),
          findsOneWidget);
      expect(find.text('No registration is recorded.'), findsNothing);
      expect(find.text('Review event registration'), findsNothing);
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
    },
  );

  testWidgets(
    'app-lock cancels pending write and never reveals late registered state',
    (tester) async {
      final waiting = Completer<(int, Object?)>();
      final sent = Completer<void>();
      final adapter = DirectoryAdapter((r) {
        if (r.method == 'POST') {
          sent.complete();
          return waiting.future;
        }
        return _standard(r);
      });
      await open(tester, adapter);
      await tap(tester, 'My event registration');
      await tap(tester, 'Review event registration');
      await tap(tester, 'Confirm event registration', settle: false);
      await tester.pump();
      for (var i = 0; i < 40 && !sent.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(sent.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      waiting.complete((201, _receipt(1)));
      await tester.pump();
      expect(find.text('Registration request confirmed'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Oak Grove'), findsOneWidget);
      expect(find.text(_title), findsNothing);
      expect(find.text('Retry original event registration'), findsNothing);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );
}
