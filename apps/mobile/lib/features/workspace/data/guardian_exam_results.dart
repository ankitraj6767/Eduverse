part of 'school_directory.dart';

class GuardianExamSelection {
  const GuardianExamSelection._(
    this._scope,
    this._examId,
    this.title,
    this._after,
  );

  final _PersonalExamScope _scope;
  final String _examId;
  final String title;
  final PersonalExamCursor? _after;
}

class GuardianExamChildCursor {
  const GuardianExamChildCursor._(this._scope, this._examId, this._childCursor);

  final _PersonalExamScope _scope;
  final String _examId;
  final LinkedChildCursor _childCursor;
}

class GuardianExamChildSelection {
  const GuardianExamChildSelection._(
    this._scope,
    this._examId,
    this._studentId,
    this._after,
    this.displayName,
  );

  final _PersonalExamScope _scope;
  final String _examId;
  final String _studentId;
  final LinkedChildCursor? _after;
  final String displayName;
}

class GuardianExamChildrenPage {
  const GuardianExamChildrenPage._(
    this.children,
    this.next,
    this.sourcePageCursor,
  );

  final List<GuardianExamChildSelection> children;
  final GuardianExamChildCursor? next;
  // Navigation only: the linked page will be fetched and verified again.
  final GuardianExamChildCursor? sourcePageCursor;
}

class GuardianExamResult {
  const GuardianExamResult._released(
    String this.examTitle,
    String this.childName,
    ReleasedExamResult this.result,
  );
  const GuardianExamResult._unavailable()
    : examTitle = null,
      childName = null,
      result = null;

  final String? examTitle;
  final String? childName;
  final ReleasedExamResult? result;
}

extension GuardianExamResultsDirectory on SchoolDirectory {
  Future<GuardianExamChildrenPage> guardianExamChildren(
    SchoolMembership school,
    GuardianExamSelection exam, {
    GuardianExamChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _personalExamScope(school);
    if (exam._scope != scope ||
        (after != null &&
            (after._scope != scope || after._examId != exam._examId))) {
      throw _forbidden;
    }
    final childPage = await _readLinkedChildren(
      school,
      after: after?._childCursor,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    if (scope != _personalExamScope(school)) throw _forbidden;
    final childCursor = childPage.next;
    return GuardianExamChildrenPage._(
      List.unmodifiable(
        childPage.children.map(
          (child) => GuardianExamChildSelection._(
            scope,
            exam._examId,
            child._studentId,
            after?._childCursor,
            child.displayName,
          ),
        ),
      ),
      childCursor == null
          ? null
          : GuardianExamChildCursor._(scope, exam._examId, childCursor),
      after,
    );
  }

  Future<GuardianExamResult> guardianExamResult(
    SchoolMembership school,
    GuardianExamSelection exam,
    GuardianExamChildSelection child, {
    CancelToken? cancel,
  }) async {
    final scope = _personalExamScope(school);
    if (exam._scope != scope ||
        child._scope != scope ||
        child._examId != exam._examId) {
      throw _forbidden;
    }

    // Revalidate the exact student in the same bounded, authorized page used
    // to offer the choice. Another active link is never enough.
    final children = await _readLinkedChildren(
      school,
      after: child._after,
      cancel: cancel,
      requireCompleteResponse: true,
    );
    final currentChild = children.children
        .where((item) => item._studentId == child._studentId)
        .firstOrNull;
    if (scope != _personalExamScope(school) ||
        currentChild == null ||
        children.familyAccess?._scope != _familyScope(school)) {
      throw _forbidden;
    }

    // Also require the exact exam to still be in the current portal's
    // published schedule. Do not guess another exam or use a staff endpoint.
    final exams = await _readPersonalExamPage(
      school,
      scope,
      _ExamAudience.guardian,
      after: exam._after,
      cancel: cancel,
    );
    final currentExam = exams.exams
        .where((item) => item._examId == exam._examId)
        .firstOrNull;
    if (scope != _personalExamScope(school) || currentExam == null) {
      throw _forbidden;
    }

    final result = await _read<ReleasedExamResult?>(
      '/api/v1/schools/${school.id}/my-exams/${currentExam._examId}'
      '/children/${currentChild._studentId}/result',
      cancel: cancel,
      rawJsonByteLimit: maxReleasedExamResultBytes,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      retryUnauthorized: false,
      onNotFound: () => null,
      parse: _parseReleasedExamResult,
    );
    // Exact 404 also covers authority revoked since the two preflight reads.
    // Do not carry their labels into an unavailable result.
    if (result == null) return const GuardianExamResult._unavailable();
    // A valid 200 can arrive after the guardian loses the selected link.
    // Reprove the same original child page before revealing the result,
    // without rereading it or trying a sibling, staff, or own route.
    void ensureCurrentDelivery() {
      if (cancel?.isCancelled ?? false) throw _unavailable;
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          scope != _personalExamScope(school)) {
        throw _forbidden;
      }
    }

    ensureCurrentDelivery();
    final currentChildren = await _readLinkedChildren(
      school,
      after: child._after,
      cancel: cancel,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    final verifiedChild = currentChildren.children
        .where((item) => item._studentId == child._studentId)
        .firstOrNull;
    ensureCurrentDelivery();
    if (currentChildren.familyAccess?._scope != _familyScope(school) ||
        verifiedChild == null) {
      throw _forbidden;
    }
    return GuardianExamResult._released(
      currentExam.title,
      verifiedChild.displayName,
      result,
    );
  }
}
