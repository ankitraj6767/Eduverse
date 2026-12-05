part of 'school_directory.dart';

typedef _ConferenceScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);

class GuardianConferenceAccess {
  const GuardianConferenceAccess._(this._scope);
  final _ConferenceScope _scope;
}

class ConferenceChild {
  const ConferenceChild._(
    this._scope,
    this._student,
    this._previous,
    this.displayName,
  );
  final _ConferenceScope _scope;
  final String _student;
  final LinkedChildCursor? _previous;
  final String displayName;
}

class ConferenceChildCursor {
  const ConferenceChildCursor._(this._scope, this._next);
  final _ConferenceScope _scope;
  final LinkedChildCursor _next;
}

class ConferenceChildPage {
  const ConferenceChildPage._(this.children, this.next);
  final List<ConferenceChild> children;
  final ConferenceChildCursor? next;
}

enum ConferenceLane {
  slots('slots'),
  reservations('reservations');

  const ConferenceLane(this._segment);
  final String _segment;
}

class ConferenceCursor {
  const ConferenceCursor._(this._scope, this._child, this._lane, this._last);
  final _ConferenceScope _scope;
  final String _child;
  final ConferenceLane _lane;
  final String _last;
}

final _conferenceLabelControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}]',
  unicode: true,
);

class ConferenceSchedule {
  const ConferenceSchedule._(
    this.label,
    this.facilitator,
    this.serviceOn,
    this.localStart,
    this.localEnd,
    this.timezone,
    this.utcOffsetLabel,
    this._starts,
    this._ends,
  );

  final String label;
  final String facilitator;
  final DateTime serviceOn;
  final String localStart;
  final String localEnd;
  final String timezone;
  final String utcOffsetLabel;
  final DateTime _starts;
  final DateTime _ends;

  static ConferenceSchedule _parse(Map<String, Object?> row) {
    final label = _field(row, 'label', 120);
    final facilitator = _field(row, 'facilitatorLabel', 120);
    final zone = _field(row, 'timezone', 64);
    final from = _field(row, 'localStart', 5);
    final to = _field(row, 'localEnd', 5);
    final start = _directoryInstant(row, 'startsAt');
    final end = _directoryInstant(row, 'endsAt');
    final day = _date(row, 'serviceOn');
    final startOffset = conferenceUtcOffsetMinutes(day, from, start);
    final endOffset = conferenceUtcOffsetMinutes(day, to, end);
    final duration = end.difference(start);
    if (_conferenceLabelControls.hasMatch(label) ||
        _conferenceLabelControls.hasMatch(facilitator) ||
        _transportZoneLabel.stringMatch(zone) != zone ||
        startOffset == null ||
        endOffset == null ||
        duration < const Duration(minutes: 10) ||
        duration > const Duration(minutes: 60)) {
      throw _invalid;
    }
    return ConferenceSchedule._(
      label,
      facilitator,
      day,
      from,
      to,
      zone,
      conferenceUtcOffsetLabel(startOffset, endOffset),
      start,
      end,
    );
  }

  bool _sameAs(ConferenceSchedule other) =>
      label == other.label &&
      facilitator == other.facilitator &&
      serviceOn == other.serviceOn &&
      localStart == other.localStart &&
      localEnd == other.localEnd &&
      timezone == other.timezone &&
      _starts.isAtSameMomentAs(other._starts) &&
      _ends.isAtSameMomentAs(other._ends);
}

class ConferenceChoice {
  const ConferenceChoice._(
    this._scope,
    this._child,
    this._lane,
    this._before,
    this._id,
    this.schedule,
    this.canCancel,
  );

  final _ConferenceScope _scope;
  final String _child;
  final ConferenceLane _lane;
  final ConferenceCursor? _before;
  final String _id;
  final ConferenceSchedule schedule;
  final bool canCancel;

  /// Return navigation is opaque and still reauthorizes the original lane.
  ConferenceCursor? get previousPage => _before;
}

class ConferencePage {
  const ConferencePage._(this.verifiedChildName, this.choices, this.next);
  final String verifiedChildName;
  final List<ConferenceChoice> choices;
  final ConferenceCursor? next;
}

typedef GuardianConferenceReservationStatus = ({
  String verifiedChildName,
  ConferenceSchedule? schedule,
  bool canCancel,
});

enum ConferenceActionIssue { denied, signedOut, stale, notSent, unconfirmed }

class ConferenceActionFailure implements Exception {
  const ConferenceActionFailure(this.issue);
  final ConferenceActionIssue issue;
}

extension GuardianConferenceDirectory on SchoolDirectory {
  _ConferenceScope _conferenceScope(SchoolMembership school) => (
    _conferenceAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _conferenceRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-conferences';

  Future<GuardianConferenceAccess> conferenceAccess(
    SchoolMembership school, {
    CancelToken? cancel,
    bool exactPrivateResponse = false,
  }) async {
    final scope = _conferenceScope(school);
    final enabled = await _getObject(
      '${_conferenceRoot(school)}/capabilities',
      cancel: cancel,
      exactPrivateResponse: exactPrivateResponse,
      parse: (body) {
        final flag = body['enabled'];
        if (flag is! bool) throw _invalid;
        return flag;
      },
    );
    if (!enabled || scope != _conferenceScope(school)) throw _forbidden;
    return GuardianConferenceAccess._(scope);
  }

  Future<void> _recheckConferences(
    SchoolMembership school,
    _ConferenceScope scope,
    CancelToken? cancel,
  ) async {
    final feature = await conferenceAccess(school, cancel: cancel);
    if (feature._scope != scope || scope != _conferenceScope(school)) {
      throw _forbidden;
    }
  }

  Future<ConferenceChildPage> conferenceChildren(
    SchoolMembership school,
    GuardianConferenceAccess access, {
    ConferenceChildCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _conferenceScope(school);
    if (access._scope != scope || (after != null && after._scope != scope)) {
      throw _forbidden;
    }
    await _recheckConferences(school, scope, cancel);
    final links = await myChildren(school, after: after?._next, cancel: cancel);
    if (scope != _conferenceScope(school)) throw _forbidden;
    return ConferenceChildPage._(
      List.unmodifiable(
        links.children.map(
          (row) => ConferenceChild._(
            scope,
            row._studentId,
            after?._next,
            row.displayName,
          ),
        ),
      ),
      links.next == null ? null : ConferenceChildCursor._(scope, links.next!),
    );
  }

  Future<ConferencePage> guardianConferencePage(
    SchoolMembership school,
    GuardianConferenceAccess access,
    ConferenceChild child,
    ConferenceLane lane, {
    ConferenceCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _conferenceScope(school);
    if (access._scope != scope ||
        child._scope != scope ||
        (after != null &&
            (after._scope != scope ||
                after._child != child._student ||
                after._lane != lane))) {
      throw _forbidden;
    }
    await _recheckConferences(school, scope, cancel);
    final links = await myChildren(
      school,
      after: child._previous,
      cancel: cancel,
    );
    final exact = links.children
        .where((row) => row._studentId == child._student)
        .firstOrNull;
    if (scope != _conferenceScope(school) ||
        links.familyAccess?._scope != _familyScope(school) ||
        exact == null) {
      throw _forbidden;
    }
    final path =
        '${_conferenceRoot(school)}/children/${child._student}/${lane._segment}';
    final rows = await _get(
      path,
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._last},
      cancel: cancel,
      parse: (row) {
        final cancelable = row['canCancel'];
        if (lane == ConferenceLane.reservations &&
            (row['active'] != true || cancelable is! bool)) {
          throw _invalid;
        }
        return ConferenceChoice._(
          scope,
          child._student,
          lane,
          after,
          _id(row),
          ConferenceSchedule._parse(row),
          lane == ConferenceLane.reservations && cancelable == true,
        );
      },
    );
    if (scope != _conferenceScope(school)) throw _forbidden;
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final row in rows) {
      if (last != null && row._id.compareTo(last) <= 0) throw _invalid;
      last = row._id;
    }
    return ConferencePage._(
      exact.displayName,
      List.unmodifiable(rows),
      rows.length == SchoolDirectory.pageSize
          ? ConferenceCursor._(scope, child._student, lane, rows.last._id)
          : null,
    );
  }

  Future<GuardianConferenceReservationStatus> checkGuardianConferenceReservation(
    SchoolMembership school,
    GuardianConferenceAccess access,
    ConferenceChild child,
    ConferenceChoice selected, {
    required CancelToken cancel,
  }) async {
    final scope = _conferenceScope(school);
    if (access._scope != scope ||
        child._scope != scope ||
        selected._scope != scope ||
        selected._child != child._student ||
        selected._lane != ConferenceLane.reservations) {
      throw _forbidden;
    }

    void current() {
      if (cancel.isCancelled || scope != _conferenceScope(school)) {
        throw _forbidden;
      }
    }

    Future<LinkedChild> prove() async {
      current();
      final fresh = await conferenceAccess(
        school,
        cancel: cancel,
        exactPrivateResponse: true,
      );
      if (fresh._scope != scope) throw _forbidden;
      final links = await _readLinkedChildren(
        school,
        after: child._previous,
        cancel: cancel,
        requireCompleteResponse: true,
      );
      current();
      final linked = links.children
          .where((row) => row._studentId == child._student)
          .firstOrNull;
      if (links.familyAccess?._scope != _familyScope(school) ||
          linked == null) {
        throw _forbidden;
      }
      return linked;
    }

    await prove();
    final after = _guardianConferencePredecessor(selected._id);
    final detail = await _read<({ConferenceSchedule schedule, bool canCancel})?>(
      '${_conferenceRoot(school)}/children/${child._student}/reservations',
      query: {'limit': 1, 'after': ?after},
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      parse: (body) {
        if (body is! List || body.length > 1) throw _invalid;
        if (body.isEmpty) return null;
        final row = body.single;
        if (row is! Map<String, Object?>) throw _invalid;
        // A later UUID can occupy the bounded slot after a removal. Never
        // display it or interpret a missing match as cancellation.
        if (_id(row) != selected._id) return null;
        final canCancel = row['canCancel'];
        if (row['active'] != true || canCancel is! bool) throw _invalid;
        return (schedule: ConferenceSchedule._parse(row), canCancel: canCancel);
      },
    );
    final linked = await prove();
    return (
      verifiedChildName: linked.displayName,
      schedule: detail?.schedule,
      canCancel: detail?.canCancel ?? false,
    );
  }

  Future<void> applyGuardianConferenceAction(
    SchoolMembership school,
    GuardianConferenceAccess access,
    ConferenceChild child,
    ConferenceChoice reviewed, {
    required CancelToken cancel,
  }) async {
    final scope = _conferenceScope(school);
    final booking = reviewed._lane == ConferenceLane.slots;
    const denied = ConferenceActionFailure(ConferenceActionIssue.denied);
    const signedOut = ConferenceActionFailure(ConferenceActionIssue.signedOut);
    const stale = ConferenceActionFailure(ConferenceActionIssue.stale);
    const notSent = ConferenceActionFailure(ConferenceActionIssue.notSent);
    const unconfirmed = ConferenceActionFailure(
      ConferenceActionIssue.unconfirmed,
    );
    if (access._scope != scope ||
        child._scope != scope ||
        reviewed._scope != scope ||
        child._student != reviewed._child ||
        (!booking && !reviewed.canCancel)) {
      throw denied;
    }

    final ConferencePage page;
    final AccessLease lease;
    try {
      page = await guardianConferencePage(
        school,
        access,
        child,
        reviewed._lane,
        after: reviewed._before,
        cancel: cancel,
      );
      lease = await _session.access();
    } on NoWorkspaceSession {
      throw signedOut;
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.signInRequired => signedOut,
        DirectoryFailureKind.forbidden => denied,
        _ => notSent,
      };
    } catch (_) {
      throw notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        scope == _conferenceScope(school);
    if (!current()) throw signedOut;

    final next = page.choices
        .where((row) => row._id == reviewed._id)
        .firstOrNull;
    if (next == null ||
        !next.schedule._sameAs(reviewed.schedule) ||
        (!booking && !next.canCancel)) {
      throw stale;
    }
    final path = '${_conferenceRoot(school)}/children/${child._student}';
    try {
      final response = await _dio.request<Object?>(
        booking
            ? '$path/slots/${reviewed._id}/reservation'
            : '$path/reservations/${reviewed._id}/cancel',
        cancelToken: cancel,
        options: Options(
          method: booking ? 'POST' : 'PUT',
          followRedirects: false,
          validateStatus: (status) =>
              status == 200 || (booking && status == 201),
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw signedOut;
      final row = response.data;
      if (row is! Map<String, Object?> ||
          row['active'] != booking ||
          row['canCancel'] is! bool ||
          (!booking && row['canCancel'] != false) ||
          (!booking && _id(row) != reviewed._id) ||
          !ConferenceSchedule._parse(row)._sameAs(reviewed.schedule)) {
        throw unconfirmed;
      }
      _id(row);
    } on DioException catch (error) {
      if (!current()) throw signedOut;
      throw switch (error.response?.statusCode) {
        401 => signedOut,
        403 => denied,
        400 || 404 || 409 => stale,
        _ => unconfirmed,
      };
    } on ConferenceActionFailure {
      rethrow;
    } catch (_) {
      if (!current()) throw signedOut;
      throw unconfirmed;
    }
  }
}

String? _guardianConferencePredecessor(String id) {
  // PostgreSQL compares UUIDs by unsigned bytes. A nil ID sorts first.
  final value = BigInt.parse(id.replaceAll('-', ''), radix: 16);
  if (value == BigInt.zero) return null;
  final hex = (value - BigInt.one).toRadixString(16).padLeft(32, '0');
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}
