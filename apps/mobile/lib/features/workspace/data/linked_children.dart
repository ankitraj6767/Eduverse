part of 'school_directory.dart';

typedef _FamilyScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);

/// Authorizes navigation from an in-session, server-returned linked child list.
/// The server rechecks the guardian relationship for each feature read.
class FamilyAccess {
  const FamilyAccess._(this._scope);
  final _FamilyScope _scope;
}

class LinkedChild {
  const LinkedChild._(this._studentId, this.displayName);

  final String _studentId;
  final String displayName;

  static LinkedChild _parse(Map<String, Object?> json) =>
      LinkedChild._(_id(json, 'studentId'), _field(json, 'displayName', 160));
}

/// An opaque cursor issued by this directory for one school and session.
class LinkedChildCursor {
  const LinkedChildCursor._(
    this._authority,
    this._schoolId,
    this._generation,
    this._readEpoch,
    this._studentId,
  );

  final Object _authority;
  final String _schoolId;
  final int _generation;
  final int _readEpoch;
  final String _studentId;
}

class LinkedChildPage {
  const LinkedChildPage._(
    this.children,
    this.next,
    this.familyAccess,
    this._after,
  );

  final List<LinkedChild> children;
  final LinkedChildCursor? next;
  final FamilyAccess? familyAccess;
  final LinkedChildCursor? _after;
}

extension LinkedChildrenDirectory on SchoolDirectory {
  _FamilyScope _familyScope(SchoolMembership school) => (
    _familyAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<LinkedChildPage> myChildren(
    SchoolMembership school, {
    LinkedChildCursor? after,
    CancelToken? cancel,
  }) => _readLinkedChildren(school, after: after, cancel: cancel);

  Future<LinkedChildPage> _readLinkedChildren(
    SchoolMembership school, {
    LinkedChildCursor? after,
    CancelToken? cancel,
    bool requireCompleteResponse = false,
    bool exactPrivateJson = false,
  }) async {
    final generation = _session.generation;
    final readEpoch = _session.protectedReadEpoch;
    final familyScope = _familyScope(school);
    if (after != null &&
        (!identical(after._authority, _childrenAuthority) ||
            after._schoolId != school.id ||
            after._generation != generation ||
            after._readEpoch != readEpoch)) {
      throw _forbidden;
    }
    final cursor = after?._studentId;
    final children = await _get(
      '/api/v1/schools/${school.id}/my-children',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?cursor},
      cancel: cancel,
      retryUnauthorized: !exactPrivateJson,
      requireCompleteResponse: requireCompleteResponse,
      exactPrivateJson: exactPrivateJson,
      parse: LinkedChild._parse,
    );
    String? previous = cursor;
    for (final child in children) {
      // PostgreSQL sorts UUIDs by unsigned byte order, equivalent to lexical
      // ordering for their fixed-width canonical lowercase representation.
      if (previous != null && child._studentId.compareTo(previous) <= 0) {
        throw _invalid;
      }
      previous = child._studentId;
    }
    if (children.length > SchoolDirectory.pageSize) throw _invalid;
    return LinkedChildPage._(
      children,
      children.length == SchoolDirectory.pageSize
          ? LinkedChildCursor._(
              _childrenAuthority,
              school.id,
              generation,
              readEpoch,
              children.last._studentId,
            )
          : null,
      children.isEmpty ? null : FamilyAccess._(familyScope),
      after,
    );
  }
}
