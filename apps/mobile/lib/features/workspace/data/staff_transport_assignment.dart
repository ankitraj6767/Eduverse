part of 'school_directory.dart';

/// An exact learner from this school's freshly authorized ordinary directory.
final class StaffTransportLearner {
  const StaffTransportLearner._(this._scope, this._student);
  final _TransportScope _scope;
  final String _student;
}

/// Read-only display projection. There is no write or route handle.
final class StaffTransportAssignment {
  const StaffTransportAssignment._(this._stop, this.assignedOn);

  final ScheduledTransportStop _stop;
  final DateTime assignedOn;
  String get routeLabel => _stop.routeLabel;
  String get stopLabel => _stop.stopLabel;
  String? get pickup => _stop.pickup;
  String? get dropOff => _stop.dropOff;
  String get timezone => _stop.timezone;

  static StaffTransportAssignment _parse(Object? wire) {
    if (wire is! Map<String, Object?> ||
        wire.length != 10 ||
        wire['active'] != true) {
      throw _invalid;
    }
    // Check the native response exactly, but retain no transport identifiers.
    _id(wire);
    _id(wire, 'routeId');
    _id(wire, 'stopId');
    return StaffTransportAssignment._(
      ScheduledTransportStop._parse(wire, null),
      _date(wire, 'assignedOn'),
    );
  }
}

extension StaffTransportAssignmentDirectory on SchoolDirectory {
  _TransportScope _staffTransportAssignmentScope(SchoolMembership school) => (
    _staffTransportAssignmentAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<StaffTransportAssignment> staffTransportAssignment(
    SchoolMembership school,
    StaffTransportLearner learner, {
    required CancelToken cancel,
  }) async {
    void requireCurrent() {
      if (cancel.isCancelled) throw _unavailable;
      if (_session.protectedReadsSuspended ||
          _session.phase != SessionPhase.signedIn ||
          !school.canReadStaffTransportAssignments ||
          learner._scope != _staffTransportAssignmentScope(school)) {
        throw _forbidden;
      }
    }

    final root = '/api/v1/schools/${school.id}/transport';
    Future<void> prove() async {
      requireCurrent();
      await _read<void>(
        '$root/assignment-capabilities',
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireJsonMediaType: true,
        parse: (wire) {
          if (wire is! Map<String, Object?> ||
              wire.length != 1 ||
              wire['canManage'] is! bool) {
            throw _invalid;
          }
          if (wire['canManage'] != true) throw _forbidden;
        },
      );
      requireCurrent();
    }

    await prove();
    final assignment = await _read(
      '$root/students/${learner._student}/assignment',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      // A 404 conflates no row and an unavailable exact resource.
      onNotFound: () => throw _unavailable,
      parse: StaffTransportAssignment._parse,
    );
    await prove();
    return assignment;
  }
}
