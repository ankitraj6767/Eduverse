part of 'school_directory.dart';

extension OwnConferenceSchedulePermission on SchoolMembership {
  bool get canReadOwnAssignedConferenceSchedule =>
      permissions.contains('conferences.slots.assigned');
}

class OwnConferenceScheduleAccess {
  OwnConferenceScheduleAccess._(this._directory, this._school, this._assigned, this._lease);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AssignedClass? _assigned;
  AccessLease? _lease;
  void Function()? _unregister;
  CancelToken? _operation;

  bool get isCurrent {
    final lease = _lease;
    return lease != null && _directory._session.isCurrentBearer(lease) &&
        _school != null && _assigned != null;
  }

  void dispose() {
    _lease = null;
    _school = null;
    _assigned = null;
    _operation?.cancel();
    _operation = null;
    _unregister?.call();
    _unregister = null;
  }
}

class OwnConferenceScheduleCursor {
  const OwnConferenceScheduleCursor._(this._access, this._id);
  final OwnConferenceScheduleAccess _access;
  final String _id;
}

typedef OwnConferenceSchedulePage = ({
  List<ManagedConferenceScheduleSlot> slots,
  OwnConferenceScheduleCursor? next,
});

extension OwnConferenceScheduleDirectory on SchoolDirectory {
  bool canReadOwnConferenceSchedule(SchoolMembership school, AssignedClass assigned) =>
      school.canReadOwnAssignedConferenceSchedule &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      identical(assigned._authority, _assignmentAuthority) &&
      assigned._schoolId == school.id && assigned._sessionGeneration == _session.generation &&
      assigned._privacyEpoch == _session.protectedReadEpoch;

  OwnConferenceScheduleAccess openOwnConferenceSchedule(
      SchoolMembership school, AssignedClass assigned, AccessLease lease) {
    if (!canReadOwnConferenceSchedule(school, assigned) || !_session.isCurrentBearer(lease)) {
      throw _forbidden;
    }
    final access = OwnConferenceScheduleAccess._(this, school, assigned, lease);
    try {
      access._unregister = _session.registerAccessCleanup(lease, access.dispose);
      return access;
    } catch (_) {
      access.dispose();
      throw _forbidden;
    }
  }

  Future<T> _readOwnConference<T>(String path, AccessLease lease, CancelToken operation,
      T Function(String) parse, {required int maxBytes, Map<String, Object>? query}) async {
    void current() {
      if (operation.isCancelled || !_session.isCurrentBearer(lease)) {
        throw _forbidden;
      }
    }
    current();
    ResponseBody? remaining;
    try {
      final reply = await _dio.get<ResponseBody>(path, queryParameters: query,
        cancelToken: operation, options: Options(responseType: ResponseType.stream,
          followRedirects: false, receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200, headers: {
            'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
            'Cache-Control': 'no-store',
          }));
      remaining = reply.data;
      current();
      final body = remaining, envelope = _classCreationEnvelope(reply.headers, maxBytes);
      if (reply.statusCode != 200 || body == null) {
        throw _invalid;
      }
      remaining = null;
      final raw = await readBoundedUtf8Body(body.stream, maxBytes: maxBytes,
        ensureCurrent: current, abort: operation.cancel, cancellation: operation.whenCancel);
      current();
      if (envelope.identity && envelope.length != null && utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      final value = parse(raw);
      current();
      return value;
    } finally {
      if (remaining case final body?) {
        if (!operation.isCancelled) {
          operation.cancel();
        }
        unawaited(_detachQuizCreationBody(body));
      }
    }
  }

  Future<void> _proveOwnConference(SchoolMembership school, AssignedClass assigned,
      AccessLease lease, CancelToken operation) async {
    Future<void> proveLiteralMembership() async {
      await _readOwnConference('/api/v1/me/schools', lease, operation, (raw) {
        final wire = _StaffCategoryWire(raw), members = <SchoolMembership>[];
        wire._require(0x5b);
        if (!wire._take(0x5d)) {
          do {
            if (members.length >= 400) {
              throw _invalid;
            }
            final row = wire._object(4, (key) => switch (key) {
              'id' || 'slug' || 'displayName' => wire._string(),
              'permissions' => (() {
                final permissions = <String>{};
                wire._require(0x5b);
                if (!wire._take(0x5d)) {
                  do {
                    if (permissions.length >= 512 || !permissions.add(wire._string())) {
                      throw _invalid;
                    }
                  } while (wire._take(0x2c));
                  wire._require(0x5d);
                }
                return permissions.toList();
              })(),
              _ => throw _invalid,
            });
            members.add(SchoolMembership.fromJson(row));
          } while (wire._take(0x2c));
          wire._require(0x5d);
        }
        wire._end();
        final exact = members.where((row) => row.id == school.id);
        if (members.map((row) => _comparisonId(row.id)).toSet().length != members.length ||
            exact.length != 1 || exact.single.slug.value != school.slug.value ||
            exact.single.displayName != school.displayName ||
            !exact.single.canReadOwnAssignedConferenceSchedule) {
          throw _forbidden;
        }
        return true;
      }, maxBytes: 1024 * 1024);
    }
    await proveLiteralMembership();
    await _readOwnConference('/api/v1/schools/${school.id}/my-classes', lease, operation, (raw) {
      final wire = _StaffCategoryWire(raw);
      final scope = <(String, String)>{};
      final years = <String, (String, DateTime, DateTime)>{};
      var matching = false, count = 0;
      wire._require(0x5b);
      if (!wire._take(0x5d)) {
        do {
          if (++count > 400) {
            throw _invalid;
          }
          final item = wire._object(9, (key) => switch (key) {
            'yearId' || 'classId' || 'yearLabel' || 'label' || 'section' || 'startsOn' ||
            'endsOn' => wire._string(),
            'attendanceAvailable' || 'canMarkAttendance' => wire._boolean(),
            _ => throw _invalid,
          });
          final row = AssignedClass._parse(_assignmentAuthority, school.id,
            _session.generation, _session.protectedReadEpoch, item);
          if (!scope.add((row.yearId, row.classId))) {
            throw _invalid;
          }
          final year = (row.yearLabel, row.startsOn, row.endsOn);
          if (years.putIfAbsent(row.yearId, () => year) != year) {
            throw _invalid;
          }
          matching = matching || (row.yearId == assigned.yearId && row.classId == assigned.classId &&
            row.yearLabel == assigned.yearLabel && row.label == assigned.label &&
            row.section == assigned.section && row.startsOn == assigned.startsOn &&
            row.endsOn == assigned.endsOn);
        } while (wire._take(0x2c));
        wire._require(0x5d);
      }
      wire._end();
      if (!matching) {
        throw _forbidden;
      }
      return true;
    }, maxBytes: 1024 * 1024);
    await _readOwnConference('/api/v1/schools/${school.id}/conference-capabilities', lease, operation, (raw) {
      // This capability confirms the existing module. A manager permission may
      // coexist, but never changes the selected own-only endpoint.
      _parseManagedConferenceCapability(raw);
      return true;
    }, maxBytes: 512);
    // Capability accepts either manager or assigned grant. Reprove the
    // literal assigned grant after all class/module awaits, including dual roles.
    await proveLiteralMembership();
  }

  Future<OwnConferenceSchedulePage> readOwnConferenceSchedule(
      OwnConferenceScheduleAccess access, {OwnConferenceScheduleCursor? after,
      required CancelToken cancel}) async {
    if (!identical(access._directory, this) || !access.isCurrent ||
        cancel.isCancelled || access._operation != null ||
        (after != null && !identical(after._access, access))) {
      throw _forbidden;
    }
    final school = access._school!, assigned = access._assigned!, lease = access._lease!;
    final path = _assignedPath(school, assigned);
    final operation = CancelToken();
    access._operation = operation;
    CancelToken? forward = operation;
    unawaited(cancel.whenCancel.then((_) => forward?.cancel()));
    void current() {
      if (!access.isCurrent || cancel.isCancelled || operation.isCancelled ||
          !canReadOwnConferenceSchedule(school, assigned)) {
        throw _forbidden;
      }
    }
    try {
      final read = (() async {
        current();
        await _proveOwnConference(school, assigned, lease, operation);
        current();
        final page = await _readOwnConference('$path/my-conference-slots', lease, operation,
          (raw) => _parseOwnConferencePage(raw, access, after), maxBytes: 16384,
          query: {'limit': _conferenceSchedulePageSize + 1, 'after': ?after?._id});
        current();
        await _proveOwnConference(school, assigned, lease, operation);
        current();
        return page;
      })().timeout(const Duration(seconds: 30), onTimeout: () {
        operation.cancel();
        throw _unavailable;
      });
      final result = await Future.any<OwnConferenceSchedulePage>([
        read,
        operation.whenCancel.then<OwnConferenceSchedulePage>((_) => throw _unavailable),
      ]);
      current();
      return result;
    } finally {
      forward = null;
      if (identical(access._operation, operation)) {
        access._operation = null;
      }
    }
  }
}

OwnConferenceSchedulePage _parseOwnConferencePage(String raw, OwnConferenceScheduleAccess access,
    OwnConferenceScheduleCursor? after) {
  final wire = _StaffCategoryWire(raw);
  final entries = <(String, ManagedConferenceScheduleSlot)>[];
  var previous = after?._id;
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (entries.length > _conferenceSchedulePageSize) {
        throw _invalid;
      }
      final row = wire._object(9, (key) => switch (key) {
        'id' || 'label' || 'facilitatorLabel' || 'startsAt' || 'endsAt' ||
        'timezone' || 'state' => wire._string(),
        'revision' => wire._revision(), 'reserved' => wire._boolean(),
        _ => throw _invalid,
      });
      final id = _id(row);
      if (previous != null && id.compareTo(previous) <= 0) {
        throw _invalid;
      }
      for (final field in ['startsAt', 'endsAt']) {
        if (!_managedConferenceMinute.hasMatch(_field(row, field, 48))) {
          throw _invalid;
        }
      }
      final start = _directoryInstant(row, 'startsAt').toUtc();
      final end = _directoryInstant(row, 'endsAt').toUtc();
      if (end.difference(start) < const Duration(minutes: 10) ||
          end.difference(start) > const Duration(minutes: 60)) {
        throw _invalid;
      }
      _field(row, 'label', 120);
      _field(row, 'facilitatorLabel', 120);
      final zone = _field(row, 'timezone', 64);
      if (_managedConferenceZone(row) != zone) {
        throw _invalid;
      }
      final state = switch ((row['state'], row['reserved'])) {
        ('OPEN', true) => ManagedConferenceSlotState.recordedReserved,
        ('OPEN', false) => ManagedConferenceSlotState.recordedOpen,
        ('CANCELLED', false) => ManagedConferenceSlotState.cancelled,
        _ => throw _invalid,
      };
      entries.add((id, (startsAtUtc: start, endsAtUtc: end, recordedZone: zone, state: state)));
      previous = id;
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  final visible = entries.take(_conferenceSchedulePageSize).toList();
  final next = entries.length > _conferenceSchedulePageSize
      ? OwnConferenceScheduleCursor._(access, visible.last.$1) : null;
  final slots = visible.map((row) => row.$2).toList()
    ..sort((a, b) => a.startsAtUtc.compareTo(b.startsAtUtc));
  return (slots: List.unmodifiable(slots), next: next);
}
