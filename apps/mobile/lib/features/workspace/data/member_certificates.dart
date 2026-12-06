part of 'school_directory.dart';

typedef _CertificateScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class MemberCertificateAccess {
  const MemberCertificateAccess._(this._scope);
  final _CertificateScope _scope;
}

class CertificateChild {
  const CertificateChild._(
    this._scope,
    this._student,
    this._before,
    this.displayName,
  );
  final _CertificateScope _scope;
  final String _student;
  final LinkedChildCursor? _before;
  final String displayName;
}

class CertificateChildCursor {
  const CertificateChildCursor._(this._scope, this._next);
  final _CertificateScope _scope;
  final LinkedChildCursor _next;
}

class CertificateChildrenPage {
  const CertificateChildrenPage._(this.children, this.next);
  final List<CertificateChild> children;
  final CertificateChildCursor? next;
}

class MemberCertificateCursor {
  const MemberCertificateCursor._(this._scope, this._student, this._last);

  final _CertificateScope _scope;
  final String? _student;
  final String _last;
}

final _bonafideReference = RegExp(r'^[A-Z0-9][A-Z0-9./_-]{0,39}$');
final _certificateControls = RegExp(r'[\u0000-\u001f\u007f-\u009f]');

class ReleasedBonafide {
  const ReleasedBonafide._(
    this._scope,
    this._student,
    this._certificateId,
    this.reference,
    this.schoolLabel,
    this.studentLabel,
    this.academicYearLabel,
    this.classLabel,
    this.section,
    this.capturedOn,
    this.issuedOn,
  );

  final _CertificateScope _scope;
  final String? _student;
  final String _certificateId;
  final String reference;
  final String schoolLabel;
  final String studentLabel;
  final String academicYearLabel;
  final String classLabel;
  final String section;
  final DateTime capturedOn;
  final DateTime issuedOn;

  static ReleasedBonafide _parse(
    _CertificateScope scope,
    String? student,
    Map<String, Object?> row,
  ) {
    final reference = _field(row, 'reference', 40);
    final captured = _date(row, 'capturedOn');
    final issued = _date(row, 'issuedOn');
    if (row['kind'] != 'BONAFIDE' ||
        (row.containsKey('state') && row['state'] != 'RELEASED') ||
        _bonafideReference.stringMatch(reference) != reference) {
      throw _invalid;
    }
    String label(String key, int bound) {
      final value = _field(row, key, bound);
      if (_certificateControls.hasMatch(value)) throw _invalid;
      return value;
    }

    return ReleasedBonafide._(
      scope,
      student,
      _id(row),
      reference,
      label('schoolLabel', 160),
      label('studentLabel', 160),
      label('academicYearLabel', 100),
      label('classLabel', 100),
      label('section', 80),
      captured,
      issued,
    );
  }

  bool _sameRelease(ReleasedBonafide reviewed) =>
      _certificateId == reviewed._certificateId &&
      reference == reviewed.reference &&
      schoolLabel == reviewed.schoolLabel &&
      studentLabel == reviewed.studentLabel &&
      academicYearLabel == reviewed.academicYearLabel &&
      classLabel == reviewed.classLabel &&
      section == reviewed.section &&
      capturedOn == reviewed.capturedOn &&
      issuedOn == reviewed.issuedOn;
}

class MemberCertificatesPage {
  const MemberCertificatesPage._(
    this.verifiedChildName,
    this.certificates,
    this.next,
    this.sourcePageCursor,
  );
  final String? verifiedChildName;
  final List<ReleasedBonafide> certificates;
  final MemberCertificateCursor? next;
  // Navigation only. The full audience is checked again before reading it.
  final MemberCertificateCursor? sourcePageCursor;
}

extension MemberCertificatesDirectory on SchoolDirectory {
  String _certificatesRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-certificates';

  _CertificateScope _certificateScope(SchoolMembership school) => (
    _certificateAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<MemberCertificateAccess> certificateAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _certificateScope(school);
    final enabled = await _getObject(
      '${_certificatesRoot(school)}/capabilities',
      cancel: cancel,
      exactPrivateResponse: true,
      parse: (row) {
        final module = row['enabled'];
        final pdf = row['pdfAvailable'];
        if (module is! bool || pdf is! bool || (!module && pdf)) throw _invalid;
        return module;
      },
    );
    if (!enabled || scope != _certificateScope(school)) throw _forbidden;
    return MemberCertificateAccess._(scope);
  }

  Future<void> _recheckCertificateAccess(
    SchoolMembership school,
    _CertificateScope scope,
    CancelToken? cancel,
  ) async {
    final fresh = await certificateAccess(school, cancel: cancel);
    if (fresh._scope != scope || scope != _certificateScope(school)) {
      throw _forbidden;
    }
  }

  Future<CertificateChildrenPage> certificateChildren(
    SchoolMembership school,
    MemberCertificateAccess access, {
    CertificateChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _certificateScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _recheckCertificateAccess(school, scope, cancel);
    final current = await myChildren(
      school,
      after: after?._next,
      cancel: cancel,
    );
    if (scope != _certificateScope(school)) throw _forbidden;
    return CertificateChildrenPage._(
      List.unmodifiable(
        current.children.map(
          (row) => CertificateChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      current.next == null
          ? null
          : CertificateChildCursor._(scope, current.next!),
    );
  }

  Future<String?> _verifyCertificateAudience(
    SchoolMembership school,
    _CertificateScope scope,
    CertificateChild? child,
    CancelToken? cancel,
  ) async {
    await _recheckCertificateAccess(school, scope, cancel);
    if (child == null) {
      final learner = await _readMyStudent(
        school,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      if (scope != _certificateScope(school) ||
          learner?._scope != _studentHomeworkScope(school)) {
        throw _forbidden;
      }
      return null;
    }
    final links = await _readLinkedChildren(
      school,
      after: child._before,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    final exact = links.children
        .where((row) => row._studentId == child._student)
        .firstOrNull;
    if (scope != _certificateScope(school) ||
        links.familyAccess?._scope != _familyScope(school) ||
        exact == null) {
      throw _forbidden;
    }
    return exact.displayName;
  }

  String _memberCertificatePath(
    SchoolMembership school,
    CertificateChild? child,
  ) {
    final root = _certificatesRoot(school);
    return child == null ? root : '$root/children/${child._student}';
  }

  Future<MemberCertificatesPage> memberCertificates(
    SchoolMembership school,
    MemberCertificateAccess access, {
    CertificateChild? child,
    MemberCertificateCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _certificateScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        (after != null &&
            (after._scope != scope || after._student != child?._student))) {
      throw _forbidden;
    }
    var name = await _verifyCertificateAudience(school, scope, child, cancel);
    final rows = await _get(
      _memberCertificatePath(school, child),
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      requireCompleteResponse: true,
      parse: (row) => ReleasedBonafide._parse(scope, child?._student, row),
    );
    if (scope != _certificateScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize ||
        !releasedCertificatePageHasCoherentIdentity(
          rows.map((row) => (id: row._certificateId, reference: row.reference)),
          afterId: after?._last,
        )) {
      throw _invalid;
    }
    if (child != null) {
      // A returned guardian page is not a fresh relationship assertion.
      name = await _verifyCertificateAudience(school, scope, child, cancel);
    }
    return MemberCertificatesPage._(
      name,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? MemberCertificateCursor._(
              scope,
              child?._student,
              rows.last._certificateId,
            )
          : null,
      after,
    );
  }

  Future<ReleasedBonafide> memberCertificateDetail(
    SchoolMembership school,
    MemberCertificateAccess access,
    ReleasedBonafide selected, {
    CertificateChild? child,
    CancelToken? cancel,
  }) async {
    final scope = _certificateScope(school);
    if (access._scope != scope ||
        (child != null && child._scope != scope) ||
        selected._scope != scope ||
        selected._student != child?._student) {
      throw _forbidden;
    }
    await _verifyCertificateAudience(school, scope, child, cancel);
    final record = await _read<ReleasedBonafide>(
      '${_memberCertificatePath(school, child)}/${selected._certificateId}',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: 24 * 1024,
      parse: (wire) {
        if (wire is! String) throw _invalid;
        final row = jsonDecode(wire);
        if (row is! Map<String, Object?>) throw _invalid;
        return ReleasedBonafide._parse(scope, child?._student, row);
      },
    );
    if (scope != _certificateScope(school) || !record._sameRelease(selected)) {
      throw _forbidden;
    }
    await _verifyCertificateAudience(school, scope, child, cancel);
    return record;
  }
}
