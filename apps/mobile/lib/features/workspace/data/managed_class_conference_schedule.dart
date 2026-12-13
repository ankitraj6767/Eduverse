part of 'school_directory.dart';

extension StaffConferenceSchedulePermission on SchoolMembership {
  bool get canReadManagedClassConferenceSchedule =>
      canReadAcademics && permissions.contains('conferences.slots.manage');
}

const _conferenceSchedulePageSize = 20;
final _managedConferenceMinute = RegExp(
  r'T[0-9]{2}:[0-9]{2}(?::00(?:\.0{1,9})?)?(?:Z|[+-][0-9]{2}:[0-9]{2})$',
);
final _conferenceScheduleZone = RegExp(r'^[A-Za-z0-9_+./:\-]{1,80}$');

class ManagedClassConferenceScheduleAccess {
  const ManagedClassConferenceScheduleAccess._(
    this._scope,
    this._year,
    this._course,
  );
  final _AcademicDiscoveryScope _scope;
  final AcademicYear _year;
  final AcademicClass _course;

  String get label => _course.label;
  String get section => _course.section;
  String get yearLabel => _year.label;
}

class ManagedClassConferenceCursor {
  const ManagedClassConferenceCursor._(this._access, this._id);
  final ManagedClassConferenceScheduleAccess _access;
  final String _id;
}

enum ManagedConferenceSlotState { recordedOpen, recordedReserved, cancelled }

typedef ManagedConferenceScheduleSlot = ({
  DateTime startsAtUtc,
  DateTime endsAtUtc,
  String recordedZone,
  ManagedConferenceSlotState state,
});

typedef ManagedClassConferenceSchedulePage = ({
  List<ManagedConferenceScheduleSlot> slots,
  ManagedClassConferenceCursor? next,
});

String _managedConferenceZone(Map<String, Object?> row) {
  final zone = _field(row, 'timezone', 80);
  if (_conferenceScheduleZone.stringMatch(zone) != zone) throw _invalid;
  return zone;
}

bool _parseManagedConferenceCapability(Object? raw) {
  if (raw is! String) throw _invalid;
  final wire = _StaffCategoryWire(raw);
  final fields = wire._object(
    2,
    (key) => switch (key) {
      'canPlanForOthers' => wire._boolean(),
      'timezone' => wire._string(),
      _ => throw _invalid,
    },
  );
  wire._end();
  _managedConferenceZone(fields);
  return fields['canPlanForOthers'] == true;
}

ManagedClassConferenceSchedulePage _parseManagedConferencePage(
  Object? raw,
  ManagedClassConferenceScheduleAccess access,
  ManagedClassConferenceCursor? after,
) {
  if (raw is! String) throw _invalid;
  final wire = _StaffCategoryWire(raw);
  final entries = <(String, ManagedConferenceScheduleSlot)>[];
  var previous = after?._id;
  wire._require(0x5b);
  if (!wire._take(0x5d)) {
    do {
      if (entries.length > _conferenceSchedulePageSize) throw _invalid;
      final fields = wire._object(
        9,
        (key) => switch (key) {
          'id' ||
          'label' ||
          'facilitatorLabel' ||
          'startsAt' ||
          'endsAt' ||
          'timezone' ||
          'state' => wire._string(),
          'revision' => wire._revision(),
          'reserved' => wire._boolean(),
          _ => throw _invalid,
        },
      );
      final id = _id(fields);
      if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
      for (final field in ['startsAt', 'endsAt']) {
        if (!_managedConferenceMinute.hasMatch(_field(fields, field, 48))) {
          throw _invalid;
        }
      }
      final startsAt = _directoryInstant(fields, 'startsAt').toUtc();
      final endsAt = _directoryInstant(fields, 'endsAt').toUtc();
      final duration = endsAt.difference(startsAt);
      if (duration < const Duration(minutes: 10) ||
          duration > const Duration(minutes: 60)) {
        throw _invalid;
      }
      // These authored strings are not identity proofs and are not projected.
      _field(fields, 'label', 120);
      _field(fields, 'facilitatorLabel', 120);
      final state = switch ((fields['state'], fields['reserved'])) {
        ('OPEN', true) => ManagedConferenceSlotState.recordedReserved,
        ('OPEN', false) => ManagedConferenceSlotState.recordedOpen,
        ('CANCELLED', false) => ManagedConferenceSlotState.cancelled,
        _ => throw _invalid,
      };
      entries.add((
        id,
        (
          startsAtUtc: startsAt,
          endsAtUtc: endsAt,
          recordedZone: _managedConferenceZone(fields),
          state: state,
        ),
      ));
      previous = id;
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  wire._end();
  final visible = entries.take(_conferenceSchedulePageSize).toList();
  final next = entries.length > _conferenceSchedulePageSize
      ? ManagedClassConferenceCursor._(access, visible.last.$1)
      : null;
  final slots = visible.map((row) => row.$2).toList()
    ..sort((a, b) => a.startsAtUtc.compareTo(b.startsAtUtc));
  return (slots: List.unmodifiable(slots), next: next);
}

extension ManagedConferenceScheduleDirectory on SchoolDirectory {
  ManagedClassConferenceScheduleAccess? managedConferenceScheduleAccess(
    SchoolMembership school,
    AcademicYear year,
    AcademicClass course,
  ) {
    final scope = _academicDiscoveryScope(school);
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canReadManagedClassConferenceSchedule ||
        !_matchesClass(school, year, course) ||
        year._discoveryScope != scope ||
        !identical(course._selectedYear, year)) {
      return null;
    }
    return ManagedClassConferenceScheduleAccess._(scope, year, course);
  }

  Future<ManagedClassConferenceSchedulePage> readManagedConferenceSchedule(
    SchoolMembership school,
    ManagedClassConferenceScheduleAccess access, {
    ManagedClassConferenceCursor? after,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    void current() {
      if (cancel.isCancelled || request.isCancelled) throw _unavailable;
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          !school.canReadManagedClassConferenceSchedule ||
          access._scope != _academicDiscoveryScope(school) ||
          !_matchesClass(school, access._year, access._course) ||
          (after != null && !identical(after._access, access))) {
        throw _forbidden;
      }
    }

    Future<void> proveManager() async {
      current();
      final exact = (await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      )).where((row) => row.id == school.id);
      current();
      if (exact.length != 1 ||
          !exact.single.canReadManagedClassConferenceSchedule) {
        throw _forbidden;
      }
      final capable = await _read(
        '/api/v1/schools/${school.id}/conference-capabilities',
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 512,
        parse: _parseManagedConferenceCapability,
      );
      current();
      if (!capable) throw _forbidden;
    }

    await proveManager();
    final page = await _read(
      '/api/v1/schools/${school.id}/academic-years/${access._year.id}'
      '/classes/${access._course.id}/conference-slots',
      query: {'limit': _conferenceSchedulePageSize + 1, 'after': ?after?._id},
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 16384,
      parse: (raw) => _parseManagedConferencePage(raw, access, after),
    );
    await proveManager();
    return page;
  });
}
