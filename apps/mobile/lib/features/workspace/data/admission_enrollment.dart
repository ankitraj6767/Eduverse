part of 'school_directory.dart';

final _exactUtf8JsonMedia = RegExp(
  r'^application/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:"utf-8"|utf-8))?$',
  caseSensitive: false,
);

const _recordedEnrollmentKeys = {
  'caseId',
  'studentId',
  'studentNumber',
  'enrolledAt',
};
const _enrollmentCaseKeys = {
  'id',
  'pipelineId',
  'reference',
  'applicantName',
  'stageKey',
  'stageLabel',
  'outcome',
  'revision',
};

/// Opaque relationship proved by an explicit check of the exact enrolled case.
/// It does not represent a current class or expose the enrolled learner ID.
final class ConfirmedAdmissionEnrollment {
  const ConfirmedAdmissionEnrollment._(
    this._selection,
    this._studentId,
    this._enrolledAt,
    this._canReadPlacements,
    this._canReadPlacementDetails,
    this._certificateGrants,
    this._canCheckIssuedInvoice,
  );
  final AdmissionCaseLink _selection;
  final String _studentId;
  final DateTime _enrolledAt;
  final bool _canReadPlacements;
  final bool _canReadPlacementDetails;
  final int _certificateGrants;
  final bool _canCheckIssuedInvoice;

  bool get canReadRecordedPlacements => _canReadPlacements;
  bool get canReadRecordedPlacementDetails => _canReadPlacementDetails;
  bool get canReviewBonafideRecords => _certificateGrants != 0;
  bool get canCheckIssuedInvoice => _canCheckIssuedInvoice;
}

final class AdmissionRecordedPlacement {
  const AdmissionRecordedPlacement._(
    this._enrollment,
    this._yearId,
    this._classId,
    this.yearLabel,
    this.classLabel,
    this.section,
    this.startsOn,
    this.endsOn,
  );
  final ConfirmedAdmissionEnrollment _enrollment;
  final String _yearId, _classId;
  final String yearLabel, classLabel, section;
  final DateTime startsOn, endsOn;
}

typedef _RecordedEnrollment = ({String studentId, DateTime enrolledAt});

extension RecordedAdmissionEnrollmentDirectory on SchoolDirectory {
  void _requireEnrollmentScope(
    SchoolMembership school,
    AdmissionCaseLink selection,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) throw _unavailable;
    if (_session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended ||
        !school.canReadStudents ||
        selection._scope != _admissionScope(school)) {
      throw _forbidden;
    }
  }

  Future<void> _proveAdmittedCase(
    SchoolMembership school,
    AdmissionCaseLink selection,
    CancelToken cancel,
  ) async {
    _requireEnrollmentScope(school, selection, cancel);
    final selectedCase = await _read(
      _admissionCasePath(school, selection),
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (wire) => AdmissionCase._parse(
        selection._scope,
        _exactEnrollmentProjection(wire, _enrollmentCaseKeys),
      ),
    );
    _requireEnrollmentScope(school, selection, cancel);
    if (selectedCase.link._id != selection._id ||
        selectedCase.link._pipelineId != selection._pipelineId ||
        selectedCase.link._revision != selection._revision ||
        selectedCase.outcome != AdmissionOutcome.admitted) {
      throw _forbidden;
    }
  }

  Future<_RecordedEnrollment> _readRecordedEnrollment(
    SchoolMembership school,
    AdmissionCaseLink selection,
    CancelToken cancel,
  ) async {
    _requireEnrollmentScope(school, selection, cancel);
    final enrollment = await _read(
      '${_admissionCasePath(school, selection)}/enrollment',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 2048,
      parse: (wire) {
        final row = _exactEnrollmentProjection(wire, _recordedEnrollmentKeys);
        final caseId = _id(row, 'caseId');
        final studentNumber = _field(row, 'studentNumber', 40);
        if (caseId != selection._id ||
            !_studentNumber.hasMatch(studentNumber)) {
          throw _invalid;
        }
        return (
          studentId: _id(row, 'studentId'),
          enrolledAt: _directoryInstant(row, 'enrolledAt'),
        );
      },
    );
    _requireEnrollmentScope(school, selection, cancel);
    return enrollment;
  }

  Future<SchoolMembership> _proveEnrollmentMembership(
    SchoolMembership school,
    AdmissionCaseLink selection,
    CancelToken cancel,
  ) async {
    _requireEnrollmentScope(school, selection, cancel);
    final membership = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((candidate) => candidate.id == school.id).firstOrNull;
    _requireEnrollmentScope(school, selection, cancel);
    if (membership == null ||
        !membership.canReadAdmissions ||
        !membership.canReadStudents) {
      throw _forbidden;
    }
    return membership;
  }

  /// Confirms this case has a recorded enrollment without exposing identity.
  /// This does not verify placement or attendance or create a student.
  Future<void> confirmExactAdmissionEnrollment(
    SchoolMembership school,
    AdmissionCaseLink selection, {
    required CancelToken cancel,
  }) async {
    await checkExactRecordedEnrollment(school, selection, cancel: cancel);
  }

  Future<ConfirmedAdmissionEnrollment> checkExactRecordedEnrollment(
    SchoolMembership school,
    AdmissionCaseLink selection, {
    required CancelToken cancel,
  }) async {
    await _proveAdmittedCase(school, selection, cancel);
    final proof = await _readRecordedEnrollment(school, selection, cancel);
    await _proveAdmittedCase(school, selection, cancel);
    final membership = await _proveEnrollmentMembership(
      school,
      selection,
      cancel,
    );
    return ConfirmedAdmissionEnrollment._(
      selection,
      proof.studentId,
      proof.enrolledAt,
      school.canReadPlacements && membership.canReadPlacements,
      school.canReadPlacementProvenance &&
          membership.canReadPlacementProvenance,
      _bonafideGrantMask(school) & _bonafideGrantMask(membership),
      school.canLookupIssuedInvoiceReference &&
          membership.canLookupIssuedInvoiceReference,
    );
  }

  Future<List<AdmissionRecordedPlacement>> admissionRecordedPlacements(
    SchoolMembership school,
    ConfirmedAdmissionEnrollment receipt, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final selection = receipt._selection;
    _requireEnrollmentScope(school, selection, request);
    if (!receipt.canReadRecordedPlacements || !school.canReadPlacements) {
      throw _forbidden;
    }

    Future<void> proveMembership() async {
      final membership = await _proveEnrollmentMembership(
        school,
        selection,
        request,
      );
      if (!membership.canReadPlacements) throw _forbidden;
    }

    await proveMembership();
    await _proveAdmittedCase(school, selection, request);
    await _proveSameAdmissionEnrollment(school, receipt, request);
    final rows = await _read(
      '/api/v1/schools/${school.id}/students/${receipt._studentId}/placements',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 224 * 1024,
      parse: (wire) => _parseAdmissionRecordedPlacements(wire, receipt),
    );
    _requireEnrollmentScope(school, selection, request);
    await _proveSameAdmissionEnrollment(school, receipt, request);
    await _proveAdmittedCase(school, selection, request);
    await proveMembership();
    _requireEnrollmentScope(school, selection, request);
    return rows;
  });
  Future<void> _proveSameAdmissionEnrollment(
    SchoolMembership school,
    ConfirmedAdmissionEnrollment receipt,
    CancelToken request,
  ) async {
    final current = await _readRecordedEnrollment(
      school,
      receipt._selection,
      request,
    );
    // Enrollment has no revision; bind the immutable learner and instant.
    // An alternate formatting offset does not change the recorded instant.
    if (current.studentId != receipt._studentId ||
        !current.enrolledAt.isAtSameMomentAs(receipt._enrolledAt)) {
      throw _forbidden;
    }
  }

  /// Opens only the native provenance of this exact recorded placement.
  /// Does not read the student directory, roster or report and cannot write.
  Future<PlacementProvenance> admissionRecordedPlacementDetails(
    SchoolMembership school,
    ConfirmedAdmissionEnrollment receipt,
    AdmissionRecordedPlacement selected, {
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final selection = receipt._selection;
    _requireEnrollmentScope(school, selection, request);
    if (!identical(selected._enrollment, receipt) ||
        !receipt.canReadRecordedPlacementDetails ||
        !school.canReadPlacementProvenance) {
      throw _forbidden;
    }
    Future<void> proveMembership() async {
      final member = await _proveEnrollmentMembership(
        school,
        selection,
        request,
      );
      if (!member.canReadPlacementProvenance) throw _forbidden;
    }

    await proveMembership();
    await _proveAdmittedCase(school, selection, request);
    await _proveSameAdmissionEnrollment(school, receipt, request);
    final proof = await _read(
      '/api/v1/schools/${school.id}/academic-years/${selected._yearId}'
      '/classes/${selected._classId}/students/${receipt._studentId}'
      '/placement-provenance',
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 2048,
      parse: (wire) => PlacementProvenance._parseForDates(
        selected.startsOn,
        selected.endsOn,
        _exactAdmissionPlacementDetails(wire),
      ),
    );
    await _proveSameAdmissionEnrollment(school, receipt, request);
    await _proveAdmittedCase(school, selection, request);
    await proveMembership();
    _requireEnrollmentScope(school, selection, request);
    return proof;
  });
}

List<AdmissionRecordedPlacement> _parseAdmissionRecordedPlacements(
  Object? wire,
  ConfirmedAdmissionEnrollment receipt,
) {
  if (wire is! String) throw _invalid;
  final reader = _StaffCategoryWire(wire);
  final rows = <AdmissionRecordedPlacement>[];
  final identity = <PlacementHistoryIdentity>[];
  reader._require(0x5b);
  if (!reader._take(0x5d)) {
    do {
      if (rows.length == 100) throw _invalid;
      final row = reader._object(
        7,
        (key) => switch (key) {
          'yearId' ||
          'yearLabel' ||
          'startsOn' ||
          'endsOn' ||
          'classId' ||
          'classLabel' ||
          'section' => reader._string(),
          _ => throw _invalid,
        },
      );
      final start = _date(row, 'startsOn');
      final end = _date(row, 'endsOn');
      if (end.isBefore(start)) throw _invalid;
      final year = _id(row, 'yearId');
      final course = _id(row, 'classId');
      identity.add((yearId: year, classId: course, startsOn: start));
      rows.add(
        AdmissionRecordedPlacement._(
          receipt,
          year,
          course,
          _field(row, 'yearLabel', 100),
          _field(row, 'classLabel', 100),
          _field(row, 'section', 80),
          start,
          end,
        ),
      );
    } while (reader._take(0x2c));
    reader._require(0x5d);
  }
  reader._end();
  if (!isConsistentPlacementHistory(identity)) throw _invalid;
  return List.unmodifiable(rows);
}

Map<String, Object?> _exactEnrollmentProjection(
  Object? wire,
  Set<String> expected,
) {
  if (wire is! String) throw _invalid;
  final row = jsonDecode(wire);
  if (row is! Map<String, Object?> ||
      row.length != expected.length ||
      !expected.every(row.containsKey) ||
      row.values.any((value) => value is! String && value is! int)) {
    throw _invalid;
  }
  // With only scalar fields permitted here, a well formed JSON object has
  // exactly four tokens per field plus a final brace. Generic JSON decoding
  // alone would keep the last duplicate, even when the key spelling differs.
  if (releasedResultJsonToken.allMatches(wire).length !=
      expected.length * 4 + 1) {
    throw _invalid;
  }
  return row;
}

Map<String, Object?> _exactAdmissionPlacementDetails(Object? wire) {
  if (wire is! String) throw _invalid;
  final row = jsonDecode(wire);
  const fields = {
    'schoolToday',
    'timezone',
    'academicYearStartsOn',
    'academicYearEndsOn',
    'placementRecordedAt',
    'outgoingPromotionRecordedAt',
  };
  if (row is! Map<String, Object?> ||
      row.length != fields.length ||
      !fields.every(row.containsKey) ||
      row.entries.any(
        (field) =>
            field.value is! String &&
            !(field.key == 'outgoingPromotionRecordedAt' &&
                field.value == null),
      ) ||
      releasedResultJsonToken.allMatches(wire).length !=
          fields.length * 4 + 1) {
    throw _invalid;
  }
  return row;
}
