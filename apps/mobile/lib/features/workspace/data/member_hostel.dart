part of 'school_directory.dart';

typedef _HostelScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class MemberHostelAccess {
  const MemberHostelAccess._(this._scope);
  final _HostelScope _scope;
}

class HostelChild {
  const HostelChild._(
    this._scope,
    this._student,
    this._previous,
    this.displayName,
  );
  final _HostelScope _scope;
  final String _student;
  final LinkedChildCursor? _previous;
  final String displayName;
}

class HostelChildCursor {
  const HostelChildCursor._(this._scope, this._next);
  final _HostelScope _scope;
  final LinkedChildCursor _next;
}

class HostelChildrenPage {
  const HostelChildrenPage._(this.children, this.next);
  final List<HostelChild> children;
  final HostelChildCursor? next;
}

final _hostelLabelControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}]',
  unicode: true,
);
final _hostelBedCode = RegExp(r'^[A-Z0-9][A-Z0-9_-]{0,31}$');

class MemberHostelAllocation {
  const MemberHostelAllocation._(
    this.buildingLabel,
    this.roomLabel,
    this.bedCode,
    this.allocatedOn,
  );

  final String buildingLabel;
  final String roomLabel;
  final String bedCode;
  final DateTime allocatedOn;

  static MemberHostelAllocation _parse(Object? wire) {
    if (wire is! Map<String, Object?>) throw _invalid;
    final building = _field(wire, 'buildingLabel', 120);
    final room = _field(wire, 'roomLabel', 120);
    final bed = _field(wire, 'bedCode', 32);
    if (_hostelLabelControls.hasMatch(building) ||
        _hostelLabelControls.hasMatch(room) ||
        _hostelBedCode.stringMatch(bed) != bed) {
      throw _invalid;
    }
    return MemberHostelAllocation._(
      building,
      room,
      bed,
      _date(wire, 'allocatedOn'),
    );
  }
}

extension MemberHostelDirectory on SchoolDirectory {
  _HostelScope _hostelScope(SchoolMembership school) => (
    _hostelAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  Future<MemberHostelAccess> hostelAccess(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _hostelScope(school);
    final enabled = await _getObject(
      '/api/v1/schools/${school.id}/my-hostel/capabilities',
      cancel: cancel,
      parse: (row) {
        final flag = row['enabled'];
        if (flag is! bool) throw _invalid;
        return flag;
      },
    );
    if (!enabled || scope != _hostelScope(school)) throw _forbidden;
    return MemberHostelAccess._(scope);
  }

  Future<void> _recheckHostel(
    SchoolMembership school,
    _HostelScope scope,
    CancelToken? cancel,
  ) async {
    final current = await hostelAccess(school, cancel: cancel);
    if (current._scope != scope || scope != _hostelScope(school)) {
      throw _forbidden;
    }
  }

  Future<HostelChildrenPage> hostelChildren(
    SchoolMembership school,
    MemberHostelAccess access, {
    HostelChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _hostelScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _recheckHostel(school, scope, cancel);
    final page = await myChildren(school, after: after?._next, cancel: cancel);
    if (scope != _hostelScope(school)) throw _forbidden;
    return HostelChildrenPage._(
      List.unmodifiable(
        page.children.map(
          (row) => HostelChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      page.next == null ? null : HostelChildCursor._(scope, page.next!),
    );
  }

  Future<void> _verifyHostelChild(
    SchoolMembership school,
    _HostelScope scope,
    HostelChild child,
    CancelToken? cancel,
  ) async {
    final links = await myChildren(
      school,
      after: child._previous,
      cancel: cancel,
    );
    if (scope != _hostelScope(school) ||
        links.familyAccess?._scope != _familyScope(school) ||
        !links.children.any((row) => row._studentId == child._student)) {
      throw _forbidden;
    }
  }

  Future<void> _proveOwnHostelDelivery(
    SchoolMembership school,
    _HostelScope scope,
    String root,
    CancelToken? cancel,
  ) async {
    void current() {
      if (cancel?.isCancelled ?? false) throw _unavailable;
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          scope != _hostelScope(school)) {
        throw _forbidden;
      }
    }

    current();
    await _read<void>(
      '$root/capabilities',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 256,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final fields = wire._object(
          1,
          (key) => key == 'enabled' ? wire._boolean() : throw _invalid,
        );
        wire._end();
        if (fields['enabled'] != true) throw _forbidden;
      },
    );

    current();
    // This native witness proves there is a current own link for the same
    // school and actor. It deliberately returns no stable student identity.
    await _read<void>(
      '/api/v1/schools/${school.id}/my-student',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final fields = wire._object(
          1,
          (key) => key == 'displayName' ? wire._string() : throw _invalid,
        );
        wire._end();
        _field(fields, 'displayName', 160);
      },
    );
    current();
  }

  Future<MemberHostelAllocation?> memberHostelAllocation(
    SchoolMembership school,
    MemberHostelAccess access, {
    HostelChild? child,
    CancelToken? cancel,
  }) async {
    final scope = _hostelScope(school);
    if (access._scope != scope || (child != null && child._scope != scope)) {
      throw _forbidden;
    }
    await _recheckHostel(school, scope, cancel);
    final root = '/api/v1/schools/${school.id}/my-hostel';
    final String path;
    if (child == null) {
      final own = await myStudent(school, cancel: cancel);
      if (own._scope != _studentHomeworkScope(school)) throw _forbidden;
      path = '$root/allocation';
    } else {
      await _verifyHostelChild(school, scope, child, cancel);
      path = '$root/children/${child._student}/allocation';
    }
    if (scope != _hostelScope(school)) throw _forbidden;
    final result = await _read<MemberHostelAllocation?>(
      path,
      cancel: cancel,
      requireCompleteResponse: child != null,
      // Intentionally don't distinguish unassigned, released or unavailable.
      onNotFound: () => null,
      parse: MemberHostelAllocation._parse,
    );
    if (result != null) {
      if (child == null) {
        await _proveOwnHostelDelivery(school, scope, root, cancel);
      } else {
        // A dated bed is private. Keep the exact response hidden until the
        // same still-linked child and enabled module are proved again.
        await _recheckHostel(school, scope, cancel);
        await _verifyHostelChild(school, scope, child, cancel);
      }
    }
    if (scope != _hostelScope(school)) throw _forbidden;
    return result;
  }
}
