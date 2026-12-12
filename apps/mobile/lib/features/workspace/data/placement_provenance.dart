part of 'school_directory.dart';

class PlacementProvenance {
  const PlacementProvenance._(
    this.schoolToday,
    this.timezone,
    this.academicYearStart,
    this.academicYearEnd,
    this.placementTimestamp,
    this.outgoingPromotionTimestamp,
  );

  final DateTime schoolToday;
  final String timezone;
  final DateTime academicYearStart;
  final DateTime academicYearEnd;
  final String placementTimestamp;
  final String? outgoingPromotionTimestamp;

  static PlacementProvenance _parse(StudentPlacement selected, Object? raw) =>
      _parseForDates(selected.startsOn, selected.endsOn, raw);

  static PlacementProvenance _parseForDates(
    DateTime selectedStart,
    DateTime selectedEnd,
    Object? raw,
  ) {
    if (raw is! Map<String, Object?> ||
        raw.length != 6 ||
        !raw.containsKey('outgoingPromotionRecordedAt')) {
      throw _invalid;
    }
    final starts = _date(raw, 'academicYearStartsOn');
    final ends = _date(raw, 'academicYearEndsOn');
    if (starts != selectedStart || ends != selectedEnd) {
      throw _invalid;
    }

    String validatedTimestamp(String key) {
      _directoryInstant(raw, key);
      // Retain the wire text, including original supplied fractional
      // precision and numeric offset. Never use device or current school
      // time-zone rules to display an old instant.
      return _field(raw, key, 48);
    }

    return PlacementProvenance._(
      _date(raw, 'schoolToday'),
      _lessonPlanZone(raw, 'timezone'),
      starts,
      ends,
      validatedTimestamp('placementRecordedAt'),
      raw['outgoingPromotionRecordedAt'] == null
          ? null
          : validatedTimestamp('outgoingPromotionRecordedAt'),
    );
  }
}

extension PlacementProvenanceDirectory on SchoolDirectory {
  Future<PlacementProvenance> readPlacementProvenance(
    SchoolMembership school,
    StudentPlacementLink student,
    StudentPlacement selected, {
    CancelToken? cancel,
  }) async {
    bool hasExactScope() =>
        identical(selected._student, student) &&
        school.canReadPlacementProvenance &&
        student._scope == _placementScope(school);

    Future<void> reprove() async {
      if (!hasExactScope()) throw _forbidden;
      final member = (await memberships(
        cancel: cancel,
      )).where((entry) => entry.id == school.id).firstOrNull;
      if (!hasExactScope() || member?.canReadPlacementProvenance != true) {
        throw _forbidden;
      }
    }

    await reprove();
    final projection = await _read(
      '/api/v1/schools/${school.id}/academic-years/${selected._yearId}'
      '/classes/${selected._classId}/students/${student._studentId}'
      '/placement-provenance',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (data) => PlacementProvenance._parse(selected, data),
    );
    await reprove();
    return projection;
  }
}
