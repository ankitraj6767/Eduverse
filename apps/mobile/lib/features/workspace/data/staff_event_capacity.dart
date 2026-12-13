part of 'school_directory.dart';

extension StaffEventCapacityGrants on SchoolMembership {
  bool get canReadStaffEventCapacity =>
      permissions.contains('event_registration.capacity.read');

  bool get canConfigureStaffEventCapacity =>
      canReadStaffEventCapacity &&
      permissions.contains('event_registration.capacity.manage');
}

typedef PublishedEventCapacitySummary = ({
  int? seats,
  int? reserved,
  bool enabled,
  DateTime? opensOn,
  DateTime? closesOn,
  DateTime checkedSchoolDay,
});

typedef _StaffEventCapacityScope = (
  Object authority,
  String school,
  int generation,
  int epoch,
);
typedef _StaffSeatSettings = (
  int seats,
  DateTime opens,
  DateTime closes,
  bool enabled,
);

final class StaffEventCapacity {
  const StaffEventCapacity._(
    this._scope,
    this._event,
    this.title,
    this.eventDay,
    this.schoolDay,
    this.revision,
    this.reserved,
    this._settings,
  );
  final _StaffEventCapacityScope _scope;
  final String _event;
  final String title;
  final DateTime eventDay, schoolDay;
  final int revision, reserved;
  final _StaffSeatSettings? _settings;
  int? get seats => _settings?.$1;
  DateTime? get opensOn => _settings?.$2;
  DateTime? get closesOn => _settings?.$3;
  bool get enabled => _settings?.$4 ?? false;
  bool get canEdit =>
      schoolDay.isBefore(eventDay) && revision < 9007199254740991;
}

final class ReviewedStaffEventCapacity {
  ReviewedStaffEventCapacity._(this.before, this._settings);
  final StaffEventCapacity before;
  final _StaffSeatSettings _settings;
  int get seats => _settings.$1;
  DateTime get opensOn => _settings.$2;
  DateTime get closesOn => _settings.$3;
  bool get enabled => _settings.$4;
  bool _used = false;
  bool _sent = false;
}

enum StaffEventCapacityResult { notSent, unconfirmed, recorded, observed }

final class _StaffCapacityAttempts {
  _StaffCapacityAttempts(this.generation);
  final int generation;
  final dispatched = <(String, String, int)>{};
}

final _staffCapacityAttempts = Expando<_StaffCapacityAttempts>();
final _staffCapacityTitleControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);

_StaffCategoryWire _staffCapacityWire(Object? raw) {
  if (raw is! String) throw _invalid;
  return _StaffCategoryWire(raw);
}

extension _StaffCapacityFields on _StaffCategoryWire {
  // _object requires a non-null field reader; preserve a typed wire-null marker.
  Object _capacityNullable(Object Function() parse) {
    _space();
    if (_wire.startsWith('null', _at)) {
      _at += 4;
      return _staffCapacityNull;
    }
    return parse();
  }
}

final class _StaffCapacityNull {
  const _StaffCapacityNull();
}

const _staffCapacityNull = _StaffCapacityNull();

DateTime? _staffCapacityDay(Map<String, Object?> row, String key) =>
    row[key] == _staffCapacityNull ? null : _date(row, key);

String _staffCapacityDateText(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

bool _staffCapacityWindow(DateTime opens, DateTime closes) =>
    !opens.isAfter(closes) && closes.difference(opens).inDays < 90;

bool _sameStaffCapacityEvent(StaffEventCapacity a, StaffEventCapacity b) =>
    a._scope == b._scope &&
    a._event == b._event &&
    a.title == b.title &&
    a.eventDay == b.eventDay;

extension StaffEventCapacityDirectory on SchoolDirectory {
  _StaffEventCapacityScope _staffCapacityScope(SchoolMembership school) =>
      (this, school.id, _session.generation, _session.protectedReadEpoch);

  String _staffCapacityRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}';

  String _staffCapacityPath(SchoolMembership school, String event) =>
      '${_staffCapacityRoot(school)}/calendar-events/$event/registration-capacity';

  void _requireStaffCapacity(
    SchoolMembership school,
    _StaffEventCapacityScope scope,
    CancelToken cancel, {
    bool readOnly = false,
  }) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !(readOnly
            ? school.canReadStaffEventCapacity
            : school.canConfigureStaffEventCapacity) ||
        scope != _staffCapacityScope(school)) {
      throw _forbidden;
    }
  }

  Future<T> _readStaffCapacity<T>(
    String path,
    CancelToken cancel,
    T Function(_StaffCategoryWire) parse,
  ) => _read(
    path,
    cancel: cancel,
    retryUnauthorized: false,
    requireCompleteResponse: true,
    requirePrivateNoStore: true,
    requireExactUtf8JsonMediaType: true,
    rawJsonByteLimit: 4096,
    parse: (raw) {
      final wire = _staffCapacityWire(raw);
      final value = parse(wire);
      wire._end();
      return value;
    },
  );

  Future<DateTime> _staffCapacityAuthority(
    SchoolMembership school,
    _StaffEventCapacityScope scope,
    CancelToken cancel, {
    bool readOnly = false,
  }) async {
    _requireStaffCapacity(school, scope, cancel, readOnly: readOnly);
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    final matches = memberships.where((entry) => entry.id == school.id);
    if (matches.length != 1 ||
        !(readOnly
            ? matches.single.canReadStaffEventCapacity
            : matches.single.canConfigureStaffEventCapacity)) {
      throw _forbidden;
    }
    _requireStaffCapacity(school, scope, cancel, readOnly: readOnly);
    final day = await _readStaffCapacity(
      '${_staffCapacityRoot(school)}/calendar-event-registration/capabilities',
      cancel,
      (wire) {
        final fields = wire._object(
          5,
          (field) => switch (field) {
            'canReadCapacity' ||
            'canManageCapacity' ||
            'canRegisterSelf' ||
            'canReadLinkedChildren' => wire._boolean(),
            'schoolToday' => wire._string(),
            _ => throw _invalid,
          },
        );
        if (fields['canReadCapacity'] != true ||
            (!readOnly && fields['canManageCapacity'] != true)) {
          throw _forbidden;
        }
        return _date(fields, 'schoolToday');
      },
    );
    _requireStaffCapacity(school, scope, cancel, readOnly: readOnly);
    return day;
  }

  Future<({String title, DateTime day})> _staffCapacityContext(
    SchoolMembership school,
    String event,
    CancelToken cancel,
  ) async {
    final context = await _readStaffCapacity(
      '${_staffCapacityPath(school, event)}/context',
      cancel,
      (wire) => wire._object(
        3,
        (field) => switch (field) {
          'eventId' || 'title' || 'startsOn' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
    if (_id(context, 'eventId') != event) throw _invalid;
    final title = _field(context, 'title', 120);
    if (title.trim().isEmpty || _staffCapacityTitleControls.hasMatch(title)) {
      throw _invalid;
    }
    return (title: title, day: _date(context, 'startsOn'));
  }

  Future<StaffEventCapacity> _exactStaffCapacity(
    SchoolMembership school,
    _StaffEventCapacityScope scope,
    String event,
    CancelToken cancel, {
    PublishedCalendarEvent? publishedSelection,
  }) async {
    final readOnly = publishedSelection != null;
    final firstDay = await _staffCapacityAuthority(
      school,
      scope,
      cancel,
      readOnly: readOnly,
    );
    final context = await _staffCapacityContext(school, event, cancel);
    final title = context.title;
    final eventDay = context.day;
    if (publishedSelection != null &&
        (publishedSelection.title != title ||
            publishedSelection.startsOn != eventDay)) {
      throw _forbidden;
    }
    final row = await _readStaffCapacity(
      _staffCapacityPath(school, event),
      cancel,
      (wire) => wire._object(
        7,
        (field) => switch (field) {
          'enabled' => wire._boolean(),
          'revision' || 'reserved' => wire._revision(),
          'capacity' => wire._capacityNullable(wire._revision),
          'opensOn' || 'closesOn' => wire._capacityNullable(wire._string),
          'schoolToday' => wire._string(),
          _ => throw _invalid,
        },
      ),
    );
    final day = _date(row, 'schoolToday');
    final revision = row['revision']! as int;
    final reserved = row['reserved']! as int;
    final enabled = row['enabled']! as bool;
    final seats = row['capacity'];
    final first = _staffCapacityDay(row, 'opensOn');
    final last = _staffCapacityDay(row, 'closesOn');
    final _StaffSeatSettings? settings;
    if (seats == _staffCapacityNull) {
      if (revision != 0 ||
          reserved != 0 ||
          enabled ||
          first != null ||
          last != null) {
        throw _invalid;
      }
      settings = null;
    } else if (seats is int &&
        seats >= 1 &&
        seats <= 1000 &&
        reserved <= seats &&
        revision > 0 &&
        first != null &&
        last != null &&
        _staffCapacityWindow(first, last) &&
        last.isBefore(eventDay)) {
      settings = (seats, first, last, enabled);
    } else {
      throw _invalid;
    }
    if (readOnly &&
        await _staffCapacityContext(school, event, cancel) != context) {
      throw _forbidden;
    }
    final finalDay = await _staffCapacityAuthority(
      school,
      scope,
      cancel,
      readOnly: readOnly,
    );
    if (firstDay != day || finalDay != day) throw _invalid;
    return StaffEventCapacity._(
      scope,
      event,
      title,
      eventDay,
      day,
      revision,
      reserved,
      settings,
    );
  }

  Future<PublishedEventCapacitySummary> publishedEventCapacity(
    SchoolMembership school,
    PublishedCalendarEvent selection, {
    required CancelToken cancel,
  }) {
    final scope = _staffCapacityScope(school);
    EventRegistrationDirectory(this)._eventProof(school, selection);
    _requireStaffCapacity(school, scope, cancel, readOnly: true);
    return _withStaffFollowupTransport(cancel, (request) async {
      final exact = await _exactStaffCapacity(
        school,
        scope,
        selection._eventId,
        request,
        publishedSelection: selection,
      );
      EventRegistrationDirectory(this)._eventProof(school, selection);
      _requireStaffCapacity(school, scope, request, readOnly: true);
      return (
        seats: exact.seats,
        reserved: exact.seats == null ? null : exact.reserved,
        enabled: exact.enabled,
        opensOn: exact.opensOn,
        closesOn: exact.closesOn,
        checkedSchoolDay: exact.schoolDay,
      );
    });
  }

  Future<StaffEventCapacity> checkStaffEventCapacity(
    SchoolMembership school,
    String reference, {
    required CancelToken cancel,
  }) {
    final scope = _staffCapacityScope(school);
    final event = _id({'id': reference.trim().toLowerCase()});
    return _withStaffFollowupTransport(
      cancel,
      (request) => _exactStaffCapacity(school, scope, event, request),
    );
  }

  ReviewedStaffEventCapacity reviewStaffEventCapacity(
    SchoolMembership school,
    StaffEventCapacity before, {
    required String seats,
    required String opensOn,
    required String closesOn,
    required bool enabled,
  }) {
    _requireStaffCapacity(school, before._scope, CancelToken());
    final count = int.tryParse(seats);
    if (count == null || seats != count.toString()) throw _invalid;
    final settings = (
      count,
      _date({'date': opensOn}, 'date'),
      _date({'date': closesOn}, 'date'),
      enabled,
    );
    if (settings == before._settings ||
        !_capacitySettingsAllowed(settings, before)) {
      throw _invalid;
    }
    return ReviewedStaffEventCapacity._(before, settings);
  }

  bool _capacitySettingsAllowed(
    _StaffSeatSettings settings,
    StaffEventCapacity now,
  ) =>
      now.canEdit &&
      settings.$1 >= 1 &&
      settings.$1 <= 1000 &&
      settings.$1 >= now.reserved &&
      _staffCapacityWindow(settings.$2, settings.$3) &&
      settings.$3.isBefore(now.eventDay) &&
      (!settings.$4 || !settings.$3.isBefore(now.schoolDay));

  Future<bool> _observeReviewedCapacity(
    SchoolMembership school,
    ReviewedStaffEventCapacity review,
    CancelToken cancel,
  ) async {
    final before = review.before;
    final exact = await _exactStaffCapacity(
      school,
      before._scope,
      before._event,
      cancel,
    );
    return _sameStaffCapacityEvent(exact, before) &&
        exact.revision == before.revision + 1 &&
        exact._settings == review._settings;
  }

  Future<StaffEventCapacityResult> saveReviewedStaffEventCapacity(
    SchoolMembership school,
    ReviewedStaffEventCapacity review, {
    required CancelToken cancel,
  }) async {
    if (review._used) {
      return review._sent
          ? StaffEventCapacityResult.unconfirmed
          : StaffEventCapacityResult.notSent;
    }
    review._used = true;
    final before = review.before;
    try {
      await _withStaffFollowupTransport(cancel, (request) async {
        final exact = await _exactStaffCapacity(
          school,
          before._scope,
          before._event,
          request,
        );
        if (!_sameStaffCapacityEvent(exact, before) ||
            exact.schoolDay != before.schoolDay ||
            exact.revision != before.revision ||
            exact.reserved != before.reserved ||
            exact._settings != before._settings ||
            !_capacitySettingsAllowed(review._settings, exact)) {
          throw _invalid;
        }
        final lease = await _session.access();
        void live() {
          _requireStaffCapacity(school, before._scope, cancel);
          _requireStaffCapacity(school, before._scope, request);
          if (!_session.isCurrent(lease)) throw _signedOut;
        }

        live();
        var attempts = _staffCapacityAttempts[this];
        if (attempts == null || attempts.generation != _session.generation) {
          attempts = _StaffCapacityAttempts(_session.generation);
          _staffCapacityAttempts[this] = attempts;
        }
        if (!attempts.dispatched.add((
          school.id,
          before._event,
          before.revision,
        ))) {
          throw _invalid;
        }
        review._sent = true;
        final reply = await _dio.put<ResponseBody>(
          _staffCapacityPath(school, before._event),
          data: {
            'capacity': review.seats,
            'opensOn': _staffCapacityDateText(review.opensOn),
            'closesOn': _staffCapacityDateText(review.closesOn),
            'enabled': review.enabled,
            'expectedRevision': before.revision,
          },
          cancelToken: request,
          options: Options(
            followRedirects: false,
            responseType: ResponseType.stream,
            receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200,
            contentType: Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${lease.token}',
              'Accept': 'application/json',
              'Cache-Control': 'no-store',
            },
          ),
        );
        live();
        final body = reply.data;
        if (body == null || !_staffFollowupPrivateReceipt(reply.headers)) {
          if (body != null) await body.stream.listen((_) {}).cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(
          body.stream,
          maxBytes: 1024,
          ensureCurrent: live,
          abort: () => request.cancel(),
        );
        final wire = _staffCapacityWire(raw);
        final receipt = wire._object(
          2,
          (field) => switch (field) {
            'eventId' => wire._string(),
            'revision' => wire._revision(),
            _ => throw _invalid,
          },
        );
        wire._end();
        if (_id(receipt, 'eventId') != before._event ||
            receipt['revision'] != before.revision + 1 ||
            !await _observeReviewedCapacity(school, review, request)) {
          throw _invalid;
        }
      });
      _requireStaffCapacity(school, before._scope, cancel);
      return StaffEventCapacityResult.recorded;
    } catch (_) {
      return review._sent
          ? StaffEventCapacityResult.unconfirmed
          : StaffEventCapacityResult.notSent;
    }
  }

  Future<StaffEventCapacityResult> observeReviewedStaffEventCapacity(
    SchoolMembership school,
    ReviewedStaffEventCapacity review, {
    required CancelToken cancel,
  }) async {
    if (!review._sent) return StaffEventCapacityResult.notSent;
    try {
      final match = await _withStaffFollowupTransport(
        cancel,
        (request) => _observeReviewedCapacity(school, review, request),
      );
      _requireStaffCapacity(school, review.before._scope, cancel);
      return match
          ? StaffEventCapacityResult.observed
          : StaffEventCapacityResult.unconfirmed;
    } catch (_) {
      return StaffEventCapacityResult.unconfirmed;
    }
  }
}
