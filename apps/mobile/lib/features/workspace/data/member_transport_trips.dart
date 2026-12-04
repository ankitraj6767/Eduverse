part of 'school_directory.dart';

/// The school’s verified calendar window; never infer it from phone time or a
/// presently assigned route. Dates are plain local calendar days.
class TransportTripWindow {
  const TransportTripWindow._(
    this._scope,
    this.schoolToday,
    this.earliestDay,
    this.timezone,
  );

  final _TransportScope _scope;
  final DateTime schoolToday;
  final DateTime earliestDay;
  final String timezone;

  bool _contains(DateTime day) =>
      !day.isBefore(earliestDay) && !day.isAfter(schoolToday);

  DateTime? parseServiceDay(String input) {
    try {
      final day = _date({'date': input.trim()}, 'date');
      return _contains(day) ? day : null;
    } on DirectoryFailure {
      return null;
    }
  }
}

enum RecordedTransportDirection {
  pickup('Pickup'),
  dropOff('Drop-off');

  const RecordedTransportDirection(this.label);
  final String label;
}

enum RecordedTransportState {
  started('Started'),
  ended('Ended'),
  cancelled('Cancelled');

  const RecordedTransportState(this.label);
  final String label;
}

enum RecordedRiderStatus {
  unmarked('Not marked'),
  boarded('Boarded'),
  absent('Absent'),
  droppedOff('Dropped off');

  const RecordedRiderStatus(this.label);
  final String label;
}

class RecordedTransportTrip {
  const RecordedTransportTrip._(
    this.routeLabel,
    this.stopLabel,
    this.direction,
    this.state,
    this.attendance,
    this.scheduledTime,
  );

  final String routeLabel;
  final String stopLabel;
  final RecordedTransportDirection direction;
  final RecordedTransportState state;
  final RecordedRiderStatus attendance;
  final String scheduledTime;

  static RecordedTransportTrip _parse(
    Map<String, Object?> row,
    DateTime day,
    String zone,
  ) {
    final route = _field(row, 'routeLabel', 120);
    final stop = _field(row, 'stopLabel', 120);
    final clock = _field(row, 'scheduledTime', 5);
    if (_date(row, 'serviceOn') != day ||
        _field(row, 'timezone', 64) != zone ||
        _transportLabelControls.hasMatch(route) ||
        _transportLabelControls.hasMatch(stop) ||
        _transportClock.stringMatch(clock) != clock) {
      throw _invalid;
    }
    final direction = switch (row['direction']) {
      'PICKUP' => RecordedTransportDirection.pickup,
      'DROP_OFF' => RecordedTransportDirection.dropOff,
      _ => throw _invalid,
    };
    final state = switch (row['state']) {
      'STARTED' => RecordedTransportState.started,
      'ENDED' => RecordedTransportState.ended,
      'CANCELLED' => RecordedTransportState.cancelled,
      _ => throw _invalid,
    };
    final attendance = switch (row['attendance']) {
      'UNMARKED' => RecordedRiderStatus.unmarked,
      'BOARDED' when direction == RecordedTransportDirection.pickup =>
        RecordedRiderStatus.boarded,
      'ABSENT' => RecordedRiderStatus.absent,
      'DROPPED_OFF' when direction == RecordedTransportDirection.dropOff =>
        RecordedRiderStatus.droppedOff,
      _ => throw _invalid,
    };
    return RecordedTransportTrip._(
      route,
      stop,
      direction,
      state,
      attendance,
      clock,
    );
  }
}

class MemberRecordedTrips {
  const MemberRecordedTrips._(this.verifiedChildName, this.trips);

  final String? verifiedChildName;
  final List<RecordedTransportTrip> trips;
}

typedef LinkedChildSchoolTodayTrips = ({
  TransportTripWindow window,
  MemberRecordedTrips data,
});

extension MemberTransportTripsDirectory on SchoolDirectory {
  Future<TransportTripWindow> transportTripWindow(
    SchoolMembership school,
    MemberTransportAccess access, {
    CancelToken? cancel,
  }) => _transportTripWindow(school, access, cancel: cancel);

  Future<TransportTripWindow> _transportTripWindow(
    SchoolMembership school,
    MemberTransportAccess access, {
    CancelToken? cancel,
    bool requireCompleteResponse = false,
  }) async {
    final scope = _transportScope(school);
    if (access._scope != scope) throw _forbidden;
    final window = await _read(
      '${_memberTransportPath(school, null)}/trip-window',
      cancel: cancel,
      requireCompleteResponse: requireCompleteResponse,
      parse: (row) {
        if (row is! Map<String, Object?>) throw _invalid;
        final today = _date(row, 'schoolToday');
        final first = _date(row, 'earliestDay');
        final zone = _field(row, 'timezone', 64);
        if (first.isAfter(today) ||
            today.difference(first).inDays > 31 ||
            _transportZoneLabel.stringMatch(zone) != zone) {
          throw _invalid;
        }
        return TransportTripWindow._(scope, today, first, zone);
      },
    );
    if (scope != _transportScope(school)) throw _forbidden;
    return window;
  }

  Future<({TransportTripWindow window, MemberRecordedTrips data})>
  ownRecordedTripsToday(
    SchoolMembership school,
    MemberTransportAccess access, {
    required CancelToken cancel,
  }) async {
    final window = await _transportTripWindow(
      school,
      access,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    final data = await _memberTransportTrips(
      school,
      access,
      window,
      window.schoolToday,
      cancel: cancel,
      revalidateExactAudience: true,
      requireCompleteAudience: true,
    );
    return (window: window, data: data);
  }

  Future<LinkedChildSchoolTodayTrips> linkedChildRecordedTripsToday(
    SchoolMembership school,
    MemberTransportAccess access,
    TransportChild child, {
    required CancelToken cancel,
  }) async {
    final scope = _transportScope(school);
    if (access._scope != scope || child._scope != scope) throw _forbidden;
    final window = await _transportTripWindow(
      school,
      access,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    final data = await _memberTransportTrips(
      school,
      access,
      window,
      window.schoolToday,
      child: child,
      cancel: cancel,
      revalidateExactAudience: true,
      requireCompleteAudience: true,
    );
    return (window: window, data: data);
  }

  Future<MemberRecordedTrips> memberTransportTrips(
    SchoolMembership school,
    MemberTransportAccess access,
    TransportTripWindow window,
    DateTime day, {
    TransportChild? child,
    CancelToken? cancel,
  }) => _memberTransportTrips(
    school,
    access,
    window,
    day,
    child: child,
    cancel: cancel,
    revalidateExactAudience: child != null,
    requireCompleteAudience: child != null,
  );

  Future<MemberRecordedTrips> _memberTransportTrips(
    SchoolMembership school,
    MemberTransportAccess access,
    TransportTripWindow window,
    DateTime day, {
    TransportChild? child,
    CancelToken? cancel,
    bool revalidateExactAudience = false,
    bool requireCompleteAudience = false,
  }) async {
    final scope = _transportScope(school);
    if (access._scope != scope ||
        window._scope != scope ||
        (child != null && child._scope != scope)) {
      throw _forbidden;
    }
    final chosen = DateTime.utc(day.year, day.month, day.day);
    if (chosen != day || !window._contains(chosen)) throw _invalidDate;
    final name = await _verifyTransportAudience(
      school,
      scope,
      child,
      cancel,
      requireCompleteResponse: requireCompleteAudience,
    );
    final rows = await _get(
      '${_memberTransportPath(school, child)}/trips',
      query: {'day': _schoolDatePath(chosen)},
      cancel: cancel,
      badRequest: _invalidDate,
      requireCompleteResponse: revalidateExactAudience,
      parse: (row) =>
          RecordedTransportTrip._parse(row, chosen, window.timezone),
    );
    if (scope != _transportScope(school)) throw _forbidden;
    if (rows.length > 100) throw _invalid;
    // Keep recorded history hidden if the audience changes during the read.
    // The school API already checks the exact learner or linked child and day.
    final verifiedName = revalidateExactAudience
        ? await _verifyTransportAudience(
            school,
            scope,
            child,
            cancel,
            requireCompleteResponse: requireCompleteAudience,
          )
        : name;
    return MemberRecordedTrips._(verifiedName, List.unmodifiable(rows));
  }
}
