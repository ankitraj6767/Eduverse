part of 'school_directory.dart';

class _CalendarEventProvenance {
  const _CalendarEventProvenance(this.scope, this.before);
  final _SchoolCalendarScope scope;
  final SchoolCalendarCursor? before;
}

class EventRegistrationAccess {
  const EventRegistrationAccess._(this.own, this.linked);
  final bool own;
  final bool linked;
}

class EventRegistrationChild {
  const EventRegistrationChild._(
    this._scope,
    this._event,
    this._student,
    this._before,
    this.displayName,
  );
  final _SchoolCalendarScope _scope;
  final String _event;
  final String _student;
  final LinkedChildCursor? _before;
  final String displayName;
}

class EventRegistrationChildCursor {
  const EventRegistrationChildCursor._(this._scope, this._event, this._next);
  final _SchoolCalendarScope _scope;
  final String _event;
  final LinkedChildCursor _next;
}

class EventRegistrationChildrenPage {
  const EventRegistrationChildrenPage._(this.children, this.next);
  final List<EventRegistrationChild> children;
  final EventRegistrationChildCursor? next;
}

enum EventSeatState {
  registered('Registered'),
  cancelled('Cancelled');

  const EventSeatState(this.label);
  final String label;
}

class _EventSeatReceipt {
  const _EventSeatReceipt(this.id, this.state, this.revision);
  final String id;
  final EventSeatState state;
  final int revision;

  static _EventSeatReceipt parse(Object? value) {
    if (value is! Map<String, Object?> || value.length != 3) throw _invalid;
    final state = switch (value['state']) {
      'REGISTERED' => EventSeatState.registered,
      'CANCELLED' => EventSeatState.cancelled,
      _ => throw _invalid,
    };
    final rev = value['revision'];
    if (rev is! int || rev != (state == EventSeatState.registered ? 0 : 1)) {
      throw _invalid;
    }
    return _EventSeatReceipt(_id(value), state, rev);
  }

  bool matches(_EventSeatReceipt? other) =>
      other != null &&
      id == other.id &&
      state == other.state &&
      revision == other.revision;
}

/// The exact linked read intentionally does not disclose why a 404 occurred.
class LinkedEventRegistrationUnavailable implements Exception {
  const LinkedEventRegistrationUnavailable();
}

class EventRegistrationSnapshot {
  const EventRegistrationSnapshot._(
    this.event,
    this._child,
    this.enabled,
    this.accepting,
    this.seatAvailable,
    this.canRegister,
    this.canCancel,
    this.opensOn,
    this.closesOn,
    this.schoolToday,
    this._seat,
  );
  final PublishedCalendarEvent event;
  final EventRegistrationChild? _child;
  final bool enabled;
  final bool accepting;
  final bool seatAvailable;
  final bool canRegister;
  final bool canCancel;
  final DateTime? opensOn;
  final DateTime? closesOn;
  final DateTime schoolToday;
  final _EventSeatReceipt? _seat;
  EventSeatState? get state => _seat?.state;

  static EventRegistrationSnapshot _parse(
    PublishedCalendarEvent event,
    EventRegistrationChild? child,
    Map<String, Object?> row,
  ) {
    if (row.length != 9 ||
        !row.containsKey('opensOn') ||
        !row.containsKey('closesOn') ||
        !row.containsKey('registration')) {
      throw _invalid;
    }
    bool flag(String name) {
      final value = row[name];
      if (value is! bool) throw _invalid;
      return value;
    }

    final enabled = flag('enabled');
    final accepting = flag('accepting');
    final available = flag('seatAvailable');
    final register = flag('canRegister');
    final cancel = flag('canCancel');
    final today = _date(row, 'schoolToday');
    final open = row['opensOn'] == null ? null : _date(row, 'opensOn');
    final close = row['closesOn'] == null ? null : _date(row, 'closesOn');
    final seat = row['registration'] == null
        ? null
        : _EventSeatReceipt.parse(row['registration']);
    final beforeEvent = today.isBefore(event.startsOn);
    final activeSeat = seat?.state == EventSeatState.registered;
    if ((open == null) != (close == null) ||
        (open == null && (enabled || accepting || available || seat != null)) ||
        (open != null &&
            (close!.isBefore(open) ||
                close.difference(open).inDays > 89 ||
                !close.isBefore(event.startsOn))) ||
        (accepting &&
            (!enabled ||
                !beforeEvent ||
                today.isBefore(open!) ||
                today.isAfter(close!))) ||
        (available && !accepting) ||
        (register && (child != null || !available || activeSeat)) ||
        (cancel && (child != null || !activeSeat || !beforeEvent))) {
      throw _invalid;
    }
    return EventRegistrationSnapshot._(
      event,
      child,
      enabled,
      accepting,
      available,
      register,
      cancel,
      open,
      close,
      today,
      seat,
    );
  }

  bool _sameOffer(EventRegistrationSnapshot fresh) =>
      fresh._child == null &&
      fresh.canRegister &&
      schoolToday == fresh.schoolToday &&
      opensOn == fresh.opensOn &&
      closesOn == fresh.closesOn &&
      (_seat == null ? fresh._seat == null : _seat.matches(fresh._seat));
}

class ReviewedEventRegistration {
  ReviewedEventRegistration._(this.selection, this._operation);
  final EventRegistrationSnapshot selection;
  final String _operation;
  bool _attempted = false;
  bool _mayRecover = false;
  bool _retryUsed = false;

  static ReviewedEventRegistration? review(
    EventRegistrationSnapshot selection,
  ) {
    if (selection._child != null || !selection.canRegister) return null;
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    final op =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    return ReviewedEventRegistration._(selection, op);
  }
}

class EventRegistrationRetry {
  const EventRegistrationRetry._(this._review);
  final ReviewedEventRegistration _review;
}

class EventRegistrationCheck {
  const EventRegistrationCheck._(this.snapshot, this.retry);
  final EventRegistrationSnapshot snapshot;
  final EventRegistrationRetry? retry;
}

class ReviewedEventCancellation {
  ReviewedEventCancellation._(this.selection);
  final EventRegistrationSnapshot selection;
  bool _attempted = false;
  static ReviewedEventCancellation? review(
    EventRegistrationSnapshot snapshot,
  ) => snapshot._child == null && snapshot.canCancel && snapshot._seat != null
      ? ReviewedEventCancellation._(snapshot)
      : null;
}

enum EventRegistrationWriteIssue {
  denied,
  signedOut,
  stale,
  notSent,
  unconfirmed,
}

class EventRegistrationWriteFailure implements Exception {
  const EventRegistrationWriteFailure(this.issue);
  final EventRegistrationWriteIssue issue;
}

const _eventWriteDenied = EventRegistrationWriteFailure(
  EventRegistrationWriteIssue.denied,
);
const _eventWriteStale = EventRegistrationWriteFailure(
  EventRegistrationWriteIssue.stale,
);

extension EventRegistrationDirectory on SchoolDirectory {
  _CalendarEventProvenance _eventProof(
    SchoolMembership school,
    PublishedCalendarEvent event,
  ) {
    final proof = event._registration;
    if (event.kind != PublishedCalendarKind.event ||
        proof == null ||
        proof.scope != _calendarScope(school, proof.scope.$5)) {
      throw _forbidden;
    }
    return proof;
  }

  Future<PublishedCalendarEvent> _refreshEventProof(
    SchoolMembership school,
    PublishedCalendarEvent event,
    CancelToken? cancel,
  ) async {
    final proof = _eventProof(school, event);
    final page = await myCalendar(
      school,
      proof.scope.$5,
      after: proof.before,
      cancel: cancel,
    );
    final fresh = page.events
        .where((row) => row._eventId == event._eventId)
        .firstOrNull;
    if (fresh == null ||
        fresh.kind != PublishedCalendarKind.event ||
        fresh.title != event.title ||
        fresh.startsOn != event.startsOn ||
        fresh.endsOn != event.endsOn ||
        fresh.section != event.section ||
        fresh.classLabel != event.classLabel) {
      throw _forbidden;
    }
    _eventProof(school, event);
    return fresh;
  }

  Future<EventRegistrationAccess> eventRegistrationAccess(
    SchoolMembership school,
    PublishedCalendarEvent event, {
    CancelToken? cancel,
  }) async {
    _eventProof(school, event);
    final flags = await _read<EventRegistrationAccess>(
      '/api/v1/schools/${school.id}/calendar-event-registration/capabilities',
      cancel: cancel,
      onNotFound: () => const EventRegistrationAccess._(false, false),
      parse: (value) {
        if (value is! Map<String, Object?> ||
            value.length != 5 ||
            value['canReadCapacity'] is! bool ||
            value['canManageCapacity'] is! bool ||
            value['canRegisterSelf'] is! bool ||
            value['canReadLinkedChildren'] is! bool) {
          throw _invalid;
        }
        _date(value, 'schoolToday');
        return EventRegistrationAccess._(
          value['canRegisterSelf'] as bool,
          value['canReadLinkedChildren'] as bool,
        );
      },
    );
    _eventProof(school, event);
    return flags;
  }

  Future<EventRegistrationChildrenPage> eventRegistrationChildren(
    SchoolMembership school,
    PublishedCalendarEvent event, {
    EventRegistrationChildCursor? after,
    CancelToken? cancel,
  }) async {
    final proof = _eventProof(school, event);
    if (after != null &&
        (after._scope != proof.scope || after._event != event._eventId)) {
      throw _forbidden;
    }
    final roles = await eventRegistrationAccess(school, event, cancel: cancel);
    if (!roles.linked) throw _forbidden;
    await _refreshEventProof(school, event, cancel);
    final linked = await myChildren(
      school,
      after: after?._next,
      cancel: cancel,
    );
    _eventProof(school, event);
    return EventRegistrationChildrenPage._(
      List.unmodifiable(
        linked.children.map(
          (row) => EventRegistrationChild._(
            proof.scope,
            event._eventId,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      linked.next == null
          ? null
          : EventRegistrationChildCursor._(
              proof.scope,
              event._eventId,
              linked.next!,
            ),
    );
  }

  String _memberRegistrationPath(
    SchoolMembership school,
    PublishedCalendarEvent event,
  ) =>
      '/api/v1/schools/${school.id}/my-calendar/events/${event._eventId}/registration';

  Future<EventRegistrationSnapshot> eventRegistration(
    SchoolMembership school,
    PublishedCalendarEvent event, {
    EventRegistrationChild? child,
    CancelToken? cancel,
  }) async {
    final proof = _eventProof(school, event);
    if (child != null &&
        (child._scope != proof.scope || child._event != event._eventId)) {
      throw _forbidden;
    }
    final roles = await eventRegistrationAccess(school, event, cancel: cancel);
    if (child == null ? !roles.own : !roles.linked) throw _forbidden;
    final freshEvent = await _refreshEventProof(school, event, cancel);
    if (child == null) {
      final learner = await myStudent(school, cancel: cancel);
      if (learner._scope != _studentHomeworkScope(school)) throw _forbidden;
    } else {
      final links = await myChildren(
        school,
        after: child._before,
        cancel: cancel,
      );
      if (links.familyAccess?._scope != _familyScope(school) ||
          !links.children.any((row) => row._studentId == child._student)) {
        throw _forbidden;
      }
    }
    _eventProof(school, event);
    final path = _memberRegistrationPath(school, event);
    final result = await _read<EventRegistrationSnapshot>(
      child == null ? path : '$path/children/${child._student}',
      cancel: cancel,
      requireCompleteResponse: child != null,
      onNotFound: child == null
          ? null
          : () => throw const LinkedEventRegistrationUnavailable(),
      parse: (value) {
        if (value is! Map<String, Object?>) throw _invalid;
        return EventRegistrationSnapshot._parse(freshEvent, child, value);
      },
    );
    _eventProof(school, event);
    if (child != null) {
      void current() {
        if (cancel?.isCancelled ?? false) throw _unavailable;
        if (_session.phase != SessionPhase.signedIn ||
            _session.protectedReadsSuspended) {
          throw _forbidden;
        }
        _eventProof(school, event);
      }

      // A sibling link does not keep this selected child's receipt visible.
      // Reuse the exact incoming roster cursor, including a null first page.
      current();
      final links = await _readLinkedChildren(
        school,
        after: child._before,
        cancel: cancel,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      current();
      if (links.familyAccess?._scope != _familyScope(school) ||
          !links.children.any((row) => row._studentId == child._student)) {
        throw const LinkedEventRegistrationUnavailable();
      }
    }
    return result;
  }

  Future<void> submitReviewedEventRegistration(
    SchoolMembership school,
    ReviewedEventRegistration review, {
    required CancelToken cancel,
  }) async {
    if (review._attempted || review.selection._child != null) {
      throw _eventWriteDenied;
    }
    review._attempted = true;
    try {
      await _postReviewedEventRegistration(school, review, cancel);
    } on EventRegistrationWriteFailure catch (error) {
      review._mayRecover =
          error.issue == EventRegistrationWriteIssue.unconfirmed;
      rethrow;
    }
  }

  Future<EventRegistrationCheck> checkEventRegistrationRetry(
    SchoolMembership school,
    ReviewedEventRegistration review, {
    CancelToken? cancel,
  }) async {
    final fresh = await eventRegistration(
      school,
      review.selection.event,
      cancel: cancel,
    );
    final eligible =
        review._attempted &&
        review._mayRecover &&
        !review._retryUsed &&
        review.selection._sameOffer(fresh);
    return EventRegistrationCheck._(
      fresh,
      eligible ? EventRegistrationRetry._(review) : null,
    );
  }

  Future<void> retryReviewedEventRegistration(
    SchoolMembership school,
    EventRegistrationRetry retry, {
    required CancelToken cancel,
  }) {
    final review = retry._review;
    if (!review._mayRecover || review._retryUsed) {
      return Future.error(_eventWriteDenied);
    }
    review._retryUsed = true;
    return _postReviewedEventRegistration(school, review, cancel);
  }

  Future<void> _postReviewedEventRegistration(
    SchoolMembership school,
    ReviewedEventRegistration review,
    CancelToken cancel,
  ) => _writeEventRegistration(
    school,
    review.selection.event,
    cancel,
    preflight: () async {
      final fresh = await eventRegistration(
        school,
        review.selection.event,
        cancel: cancel,
      );
      if (!review.selection._sameOffer(fresh)) throw _eventWriteStale;
    },
    path: _memberRegistrationPath(school, review.selection.event),
    method: 'POST',
    data: {'operationId': review._operation},
    receipt: (result) => result.state == EventSeatState.registered,
  );

  Future<void> cancelReviewedEventRegistration(
    SchoolMembership school,
    ReviewedEventCancellation review, {
    required CancelToken cancel,
  }) async {
    final approved = review.selection;
    final seat = approved._seat;
    if (review._attempted ||
        approved._child != null ||
        seat == null ||
        !approved.canCancel) {
      throw _eventWriteDenied;
    }
    review._attempted = true;
    await _writeEventRegistration(
      school,
      approved.event,
      cancel,
      preflight: () async {
        final fresh = await eventRegistration(
          school,
          approved.event,
          cancel: cancel,
        );
        if (!fresh.canCancel || !seat.matches(fresh._seat)) {
          throw _eventWriteStale;
        }
      },
      path:
          '${_memberRegistrationPath(school, approved.event)}/${seat.id}/cancellation',
      method: 'PUT',
      data: {'expectedRevision': seat.revision},
      receipt: (result) =>
          result.id == seat.id && result.state == EventSeatState.cancelled,
    );
  }

  Future<void> _writeEventRegistration(
    SchoolMembership school,
    PublishedCalendarEvent event,
    CancelToken cancel, {
    required Future<void> Function() preflight,
    required String path,
    required String method,
    required Map<String, Object?> data,
    required bool Function(_EventSeatReceipt) receipt,
  }) async {
    const signedOut = EventRegistrationWriteFailure(
      EventRegistrationWriteIssue.signedOut,
    );
    const notSent = EventRegistrationWriteFailure(
      EventRegistrationWriteIssue.notSent,
    );
    const unknown = EventRegistrationWriteFailure(
      EventRegistrationWriteIssue.unconfirmed,
    );
    final AccessLease lease;
    final _CalendarEventProvenance proof;
    try {
      proof = _eventProof(school, event);
      if (cancel.isCancelled) throw signedOut;
      await preflight();
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden => _eventWriteDenied,
        DirectoryFailureKind.signInRequired => signedOut,
        _ => notSent,
      };
    } on EventRegistrationWriteFailure {
      rethrow;
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        proof.scope == _calendarScope(school, proof.scope.$5);
    if (!current()) throw signedOut;
    try {
      final reply = await _dio.request<Object?>(
        path,
        data: data,
        cancelToken: cancel,
        options: Options(
          method: method,
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (code) =>
              code == 200 || (method == 'POST' && code == 201),
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      if (!receipt(_EventSeatReceipt.parse(reply.data))) throw unknown;
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        400 || 404 || 409 => _eventWriteStale,
        401 => signedOut,
        403 => _eventWriteDenied,
        _ => unknown,
      };
    } on EventRegistrationWriteFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unknown;
    }
  }
}
