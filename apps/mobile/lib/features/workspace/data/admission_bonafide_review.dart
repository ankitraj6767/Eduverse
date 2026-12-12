part of 'school_directory.dart';

const _admissionBonafidePageSize = 20;
const _bonafideNoIssuedDate = Object();

int _bonafideGrantMask(SchoolMembership school) =>
    (school.permissions.contains('certificates.draft') ? 1 : 0) |
    (school.permissions.contains('certificates.review') ? 2 : 0) |
    (school.permissions.contains('certificates.publish') ? 4 : 0);

enum AdmissionBonafideState { draft, approved, released, withdrawn }

final class AdmissionBonafideSummary {
  const AdmissionBonafideSummary._(this._id, this.reference, this.state);
  final String _id;
  final String reference;
  final AdmissionBonafideState state;
}

final class AdmissionBonafideCursor {
  const AdmissionBonafideCursor._(this._receipt, this._last);
  final ConfirmedAdmissionEnrollment _receipt;
  final String _last;
}

final class AdmissionBonafidePage {
  const AdmissionBonafidePage._(this.records, this.next);
  final List<AdmissionBonafideSummary> records;
  final AdmissionBonafideCursor? next;
}

extension AdmissionBonafideReviewDirectory on SchoolDirectory {
  /// The exact learner stays bound to the reviewed admission, never the UI.
  Future<AdmissionBonafidePage> admissionBonafideRecords(
    SchoolMembership school,
    ConfirmedAdmissionEnrollment receipt, {
    AdmissionBonafideCursor? after,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    final selection = receipt._selection;
    _requireEnrollmentScope(school, selection, request);
    final originalGrants =
        receipt._certificateGrants & _bonafideGrantMask(school);
    if (originalGrants == 0 ||
        (after != null && !identical(after._receipt, receipt))) {
      throw _forbidden;
    }
    final path =
        '/api/v1/schools/${school.id}/students/${receipt._studentId}/certificates';
    Future<int> proveMembership() async {
      final current = await _proveEnrollmentMembership(
        school,
        selection,
        request,
      );
      final grants = _bonafideGrantMask(current) & originalGrants;
      if (grants == 0) throw _forbidden;
      return grants;
    }

    Future<void> proveEnrollment() async {
      final exact = await _readRecordedEnrollment(school, selection, request);
      if (exact.studentId != receipt._studentId ||
          !exact.enrolledAt.isAtSameMomentAs(receipt._enrolledAt)) {
        throw _forbidden;
      }
    }

    Future<int> proveCertificateScope() async {
      final grants = await _read<int>(
        '$path/capabilities',
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        requirePrivateNoStore: true,
        requireExactUtf8JsonMediaType: true,
        rawJsonByteLimit: 48 * 1024,
        onNotFound: () => throw _forbidden,
        parse: _parseAdmissionBonafideGrantMask,
      );
      _requireEnrollmentScope(school, selection, request);
      return grants;
    }

    final memberGrants = await proveMembership();
    await _proveAdmittedCase(school, selection, request);
    await proveEnrollment();
    final beforeCapabilities = await proveCertificateScope();
    final grants = memberGrants & beforeCapabilities;
    if (grants == 0) throw _forbidden;
    final page = await _read<List<AdmissionBonafideSummary>>(
      path,
      query: {'limit': _admissionBonafidePageSize + 1, 'after': ?after?._last},
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 64 * 1024,
      onNotFound: () => throw _forbidden,
      parse: (wire) => _parseAdmissionBonafidePage(wire, after?._last),
    );
    _requireEnrollmentScope(school, selection, request);
    await proveEnrollment();
    await _proveAdmittedCase(school, selection, request);
    final latestMembership = await proveMembership();
    final latestGrants = grants & latestMembership;
    if (latestGrants == 0) throw _forbidden;
    final latestCapabilities = await proveCertificateScope();
    if ((latestGrants & latestCapabilities) == 0) throw _forbidden;
    _requireEnrollmentScope(school, selection, request);
    final visible = List<AdmissionBonafideSummary>.unmodifiable(
      page.take(_admissionBonafidePageSize),
    );
    return AdmissionBonafidePage._(
      visible,
      page.length > _admissionBonafidePageSize
          ? AdmissionBonafideCursor._(receipt, visible.last._id)
          : null,
    );
  });
}

void _validateBonafideLabel(Map<String, Object?> fields, String key, int max) {
  if (_certificateControls.hasMatch(_field(fields, key, max))) throw _invalid;
}

int _parseAdmissionBonafideGrantMask(Object? wire) {
  if (wire is! String) throw _invalid;
  final reader = _StaffCategoryWire(wire);
  int parseYears() {
    final years = <String>{};
    reader._require(0x5b);
    if (!reader._take(0x5d)) {
      do {
        if (years.length >= 30) throw _invalid;
        final row = reader._object(
          4,
          (name) => switch (name) {
            'academicYearId' ||
            'academicYearLabel' ||
            'classLabel' ||
            'section' => reader._string(),
            _ => throw _invalid,
          },
        );
        if (!years.add(_id(row, 'academicYearId'))) throw _invalid;
        _validateBonafideLabel(row, 'academicYearLabel', 100);
        _validateBonafideLabel(row, 'classLabel', 100);
        _validateBonafideLabel(row, 'section', 80);
      } while (reader._take(0x2c));
      reader._require(0x5d);
    }
    return years.length;
  }

  final fields = reader._object(
    7,
    (name) => switch (name) {
      'canDraft' || 'canReview' || 'canPublish' => reader._boolean(),
      'schoolToday' || 'schoolLabel' || 'studentLabel' => reader._string(),
      'eligibleYears' => parseYears(),
      _ => throw _invalid,
    },
  );
  reader._end();
  _date(fields, 'schoolToday');
  _validateBonafideLabel(fields, 'schoolLabel', 160);
  _validateBonafideLabel(fields, 'studentLabel', 160);
  final draft = fields['canDraft'] == true;
  if (!draft && fields['eligibleYears'] != 0) throw _invalid;
  return (draft ? 1 : 0) |
      (fields['canReview'] == true ? 2 : 0) |
      (fields['canPublish'] == true ? 4 : 0);
}

List<AdmissionBonafideSummary> _parseAdmissionBonafidePage(
  Object? wire,
  String? after,
) {
  if (wire is! String) throw _invalid;
  final reader = _StaffCategoryWire(wire);
  Object parseIssueDate() {
    reader._space();
    if (reader._wire.startsWith('null', reader._at)) {
      reader._at += 4;
      return _bonafideNoIssuedDate;
    }
    return reader._string();
  }

  reader._require(0x5b);
  final rows = <AdmissionBonafideSummary>[];
  var last = after;
  if (!reader._take(0x5d)) {
    do {
      if (rows.length >= _admissionBonafidePageSize + 1) throw _invalid;
      final row = reader._object(
        12,
        (name) => switch (name) {
          'id' ||
          'reference' ||
          'kind' ||
          'schoolLabel' ||
          'studentLabel' ||
          'academicYearLabel' ||
          'classLabel' ||
          'section' ||
          'capturedOn' ||
          'state' => reader._string(),
          'issuedOn' => parseIssueDate(),
          'revision' => reader._revision(),
          _ => throw _invalid,
        },
      );
      final id = _id(row);
      final reference = _field(row, 'reference', 40);
      if ((last != null && id.compareTo(last) <= 0) ||
          _bonafideReference.stringMatch(reference) != reference ||
          row['kind'] != 'BONAFIDE') {
        throw _invalid;
      }
      last = id;
      _validateBonafideLabel(row, 'schoolLabel', 160);
      _validateBonafideLabel(row, 'studentLabel', 160);
      _validateBonafideLabel(row, 'academicYearLabel', 100);
      _validateBonafideLabel(row, 'classLabel', 100);
      _validateBonafideLabel(row, 'section', 80);
      _date(row, 'capturedOn');
      final state = switch (row['state']) {
        'DRAFT' => AdmissionBonafideState.draft,
        'APPROVED' => AdmissionBonafideState.approved,
        'RELEASED' => AdmissionBonafideState.released,
        'WITHDRAWN' => AdmissionBonafideState.withdrawn,
        _ => throw _invalid,
      };
      if (state == AdmissionBonafideState.draft ||
          state == AdmissionBonafideState.approved) {
        if (!identical(row['issuedOn'], _bonafideNoIssuedDate)) throw _invalid;
      } else {
        _date(row, 'issuedOn');
      }
      rows.add(AdmissionBonafideSummary._(id, reference, state));
    } while (reader._take(0x2c));
    reader._require(0x5d);
  }
  reader._end();
  return rows;
}
