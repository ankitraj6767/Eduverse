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

/// Confirms this case has a recorded enrollment without returning identity.
/// This does not prove placement or attendance permission or create a student.
extension RecordedAdmissionEnrollmentDirectory on SchoolDirectory {
  Future<void> confirmExactAdmissionEnrollment(
    SchoolMembership school,
    AdmissionCaseLink selection, {
    required CancelToken cancel,
  }) async {
    final scope = _admissionScope(school);
    if (!school.canReadStudents || selection._scope != scope) throw _forbidden;
    final path = _admissionCasePath(school, selection);
    void ensureCurrent() {
      if (cancel.isCancelled) throw _unavailable;
      if (_session.protectedReadsSuspended ||
          scope != _admissionScope(school)) {
        throw _forbidden;
      }
    }

    Future<void> proveCase() async {
      ensureCurrent();
      final selectedCase = await _read(
        path,
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 4096,
        parse: (wire) => AdmissionCase._parse(
          scope,
          _exactEnrollmentProjection(wire, _enrollmentCaseKeys),
        ),
      );
      ensureCurrent();
      if (selectedCase.link._id != selection._id ||
          selectedCase.link._pipelineId != selection._pipelineId ||
          selectedCase.link._revision != selection._revision ||
          selectedCase.outcome != AdmissionOutcome.admitted) {
        throw _forbidden;
      }
    }

    await proveCase();
    await _read(
      '$path/enrollment',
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
        _id(row, 'studentId');
        _directoryInstant(row, 'enrolledAt');
      },
    );
    ensureCurrent();
    await proveCase();
    final membership = (await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    )).where((candidate) => candidate.id == school.id).firstOrNull;
    ensureCurrent();
    if (membership?.canReadAdmissions != true ||
        membership?.canReadStudents != true) {
      throw _forbidden;
    }
  }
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
