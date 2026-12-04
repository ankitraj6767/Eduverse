part of 'school_directory.dart';

typedef _TransportScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class MemberTransportAccess {
  const MemberTransportAccess._(this._scope);
  final _TransportScope _scope;
}

class TransportChild {
  const TransportChild._(
    this._scope,
    this._student,
    this._previousPage,
    this.displayName,
  );
  final _TransportScope _scope;
  final String _student;
  final LinkedChildCursor? _previousPage;
  final String displayName;
}

class TransportChildCursor {
  const TransportChildCursor._(this._scope, this._next);
  final _TransportScope _scope;
  final LinkedChildCursor _next;
}

class TransportChildrenPage {
  const TransportChildrenPage._(this.children, this.next);
  final List<TransportChild> children;
  final TransportChildCursor? next;
}

final _transportClock = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');
final _transportZoneLabel = RegExp(
  r'^[A-Za-z][A-Za-z0-9_+-]*(?:/[A-Za-z][A-Za-z0-9_+-]*)*$',
);
final _transportLabelControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}]',
  unicode: true,
);

class ScheduledTransportStop {
  const ScheduledTransportStop._(
    this.routeLabel,
    this.stopLabel,
    this.pickup,
    this.dropOff,
    this.timezone,
    this.verifiedChildName,
  );

  final String routeLabel;
  final String stopLabel;
  final String? pickup;
  final String? dropOff;
  final String timezone;
  final String? verifiedChildName;

  static ScheduledTransportStop _parse(Object? wire, String? name) {
    if (wire is! Map<String, Object?>) throw _invalid;
    final route = _field(wire, 'routeLabel', 120);
    final stop = _field(wire, 'stopLabel', 120);
    final zone = _field(wire, 'timezone', 64);
    String? clock(String key) {
      if (!wire.containsKey(key)) throw _invalid;
      final value = wire[key];
      if (value == null) return null;
      if (value is! String || _transportClock.stringMatch(value) != value) {
        throw _invalid;
      }
      return value;
    }

    final pickup = clock('pickup');
    final dropOff = clock('dropOff');
    if (_transportLabelControls.hasMatch(route) ||
        _transportLabelControls.hasMatch(stop) ||
        _transportZoneLabel.stringMatch(zone) != zone ||
        (pickup == null && dropOff == null)) {
      throw _invalid;
    }
    return ScheduledTransportStop._(route, stop, pickup, dropOff, zone, name);
  }
}

extension MemberTransportDirectory on SchoolDirectory {
  _TransportScope _transportScope(SchoolMembership school) => (
    _transportAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<MemberTransportAccess> transportAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) => _readTransportAccess(school, cancel: cancel);

  Future<MemberTransportAccess> _readTransportAccess(
    SchoolMembership school, {
    CancelToken? cancel,
    bool requireCompleteResponse = false,
  }) async {
    final scope = _transportScope(school);
    final enabled = await _read<bool>(
      '/api/v1/schools/${school.id}/my-transport/capabilities',
      cancel: cancel,
      requireCompleteResponse: requireCompleteResponse,
      parse: (row) {
        if (row is! Map<String, Object?>) throw _invalid;
        final value = row['enabled'];
        if (value is! bool) throw _invalid;
        return value;
      },
    );
    if (!enabled || scope != _transportScope(school)) throw _forbidden;
    return MemberTransportAccess._(scope);
  }

  Future<TransportChildrenPage> transportChildren(
    SchoolMembership school,
    MemberTransportAccess access, {
    TransportChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _transportScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    final current = await transportAccess(school, cancel: cancel);
    if (scope != current._scope || scope != _transportScope(school)) {
      throw _forbidden;
    }
    final page = await myChildren(school, after: after?._next, cancel: cancel);
    if (scope != _transportScope(school)) throw _forbidden;
    return TransportChildrenPage._(
      List.unmodifiable(
        page.children.map(
          (child) => TransportChild._(
            scope,
            child._studentId,
            after?._next,
            child.displayName,
          ),
        ),
      ),
      page.next == null ? null : TransportChildCursor._(scope, page.next!),
    );
  }

  Future<String?> _verifyTransportAudience(
    SchoolMembership school,
    _TransportScope scope,
    TransportChild? child,
    CancelToken? cancel, {
    bool requireCompleteResponse = false,
  }) async {
    final current = await _readTransportAccess(
      school,
      cancel: cancel,
      requireCompleteResponse: requireCompleteResponse,
    );
    if (scope != current._scope || scope != _transportScope(school)) {
      throw _forbidden;
    }
    String? name;
    if (child == null) {
      final student = await _readMyStudent(
        school,
        cancel: cancel,
        requireCompleteResponse: requireCompleteResponse,
      );
      if (student == null || student._scope != _studentHomeworkScope(school)) {
        throw _forbidden;
      }
    } else {
      final page = await _readLinkedChildren(
        school,
        after: child._previousPage,
        cancel: cancel,
        requireCompleteResponse: requireCompleteResponse,
      );
      final exact = page.children
          .where((row) => row._studentId == child._student)
          .firstOrNull;
      if (exact == null || page.familyAccess?._scope != _familyScope(school)) {
        throw _forbidden;
      }
      name = exact.displayName;
    }
    if (scope != _transportScope(school)) throw _forbidden;
    return name;
  }

  String _memberTransportPath(SchoolMembership school, TransportChild? child) {
    final root = '/api/v1/schools/${school.id}/my-transport';
    return child == null ? root : '$root/children/${child._student}';
  }

  Future<ScheduledTransportStop?> transportAssignment(
    SchoolMembership school,
    MemberTransportAccess access, {
    TransportChild? child,
    CancelToken? cancel,
  }) async {
    final scope = _transportScope(school);
    if (access._scope != scope || (child != null && child._scope != scope)) {
      throw _forbidden;
    }
    await _verifyTransportAudience(
      school,
      scope,
      child,
      cancel,
      requireCompleteResponse: child != null,
    );
    final stop = await _read<ScheduledTransportStop?>(
      '${_memberTransportPath(school, child)}/assignment',
      cancel: cancel,
      onNotFound: () => null,
      requireCompleteResponse: true,
      parse: (wire) => ScheduledTransportStop._parse(wire, null),
    );
    if (scope != _transportScope(school)) throw _forbidden;
    if (cancel?.isCancelled ?? false) throw _unavailable;
    if (child == null) return stop;

    // This known child must still be linked when showing either a schedule
    // or ordinary unavailability. The native read already checks its scope.
    final name = await _verifyTransportAudience(
      school,
      scope,
      child,
      cancel,
      requireCompleteResponse: true,
    );
    if (scope != _transportScope(school)) throw _forbidden;
    if (cancel?.isCancelled ?? false) throw _unavailable;
    if (stop == null) return null;
    return ScheduledTransportStop._(
      stop.routeLabel,
      stop.stopLabel,
      stop.pickup,
      stop.dropOff,
      stop.timezone,
      name,
    );
  }
}
