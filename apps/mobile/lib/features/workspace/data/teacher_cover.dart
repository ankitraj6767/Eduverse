part of 'school_directory.dart';

typedef _CoverScope = (Object authority, String school, int account, int epoch);
typedef _CoverSlot = (String year, String classId, String term, String period);

final _coverTime = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');
final _coverControls = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);

String _coverLabel(Map<String, Object?> row, String field) {
  final label = _field(row, field, 100);
  if (_coverControls.hasMatch(label)) throw _invalid;
  return label;
}

class TeacherCoverWindow {
  const TeacherCoverWindow._(
    this._scope,
    this.schoolToday,
    this.currentTimezone,
    this._enabledProfile,
  );

  final _CoverScope _scope;
  final DateTime schoolToday;
  final String currentTimezone;
  final String? _enabledProfile;
  bool get profileEnabled => _enabledProfile != null;
  String get schoolTodayInput => _schoolDatePath(schoolToday);
  DateTime get earliest => schoolToday.subtract(const Duration(days: 30));
  DateTime get latest => schoolToday.add(const Duration(days: 30));

  bool _includes(DateTime from, DateTime to) =>
      !from.isBefore(earliest) &&
      !to.isAfter(latest) &&
      !to.isBefore(from) &&
      to.difference(from).inDays <= 30;
}

class TeacherCoverDates {
  const TeacherCoverDates._(this._window, this.from, this.to);
  final TeacherCoverWindow _window;
  final DateTime from;
  final DateTime to;

  static TeacherCoverDates? review(
    TeacherCoverWindow window,
    String fromText,
    String toText,
  ) {
    if (!window.profileEnabled) return null;
    try {
      final from = _date({'input': fromText.trim()}, 'input');
      final to = _date({'input': toText.trim()}, 'input');
      return window._includes(from, to)
          ? TeacherCoverDates._(window, from, to)
          : null;
    } on DirectoryFailure {
      return null;
    }
  }

  bool _sameQuery(TeacherCoverDates other) =>
      _window._scope == other._window._scope &&
      _window._enabledProfile == other._window._enabledProfile &&
      _window.schoolToday == other._window.schoolToday &&
      _window.currentTimezone == other._window.currentTimezone &&
      from == other.from &&
      to == other.to;
}

class OwnTeacherCover {
  const OwnTeacherCover._(
    this._dates,
    this._cursor,
    this._slot,
    this.coverOn,
    this.startsAt,
    this.endsAt,
    this.timezone,
    this.subject,
    this.classLabel,
  );

  final TeacherCoverDates _dates;
  final String _cursor;
  final _CoverSlot _slot;
  final DateTime coverOn;
  final String startsAt;
  final String endsAt;
  final String timezone;
  final String subject;
  final String classLabel;

  static OwnTeacherCover _parse(
    TeacherCoverDates dates,
    Map<String, Object?> row,
  ) {
    // These are server-owned scheduling keys, never rendered or used for
    // unrelated class, attendance or exam navigation.
    if (row.length != 11) throw _invalid;
    final slot = (
      _id(row, 'yearId'),
      _id(row, 'classId'),
      _id(row, 'termId'),
      _id(row, 'periodId'),
    );
    final coverOn = _date(row, 'coverOn');
    final starts = _field(row, 'startsAt', 5);
    final ends = _field(row, 'endsAt', 5);
    final zone = _field(row, 'timezone', 64);
    if (coverOn.isBefore(dates.from) ||
        coverOn.isAfter(dates.to) ||
        _coverTime.stringMatch(starts) != starts ||
        _coverTime.stringMatch(ends) != ends ||
        starts.compareTo(ends) >= 0 ||
        _transportZoneLabel.stringMatch(zone) != zone) {
      throw _invalid;
    }
    return OwnTeacherCover._(
      dates,
      _id(row),
      slot,
      coverOn,
      starts,
      ends,
      zone,
      _coverLabel(row, 'subjectLabel'),
      _coverLabel(row, 'classLabel'),
    );
  }
}

class TeacherCoverCursor {
  const TeacherCoverCursor._(this._dates, this._last);
  final TeacherCoverDates _dates;
  final String _last;
}

class TeacherCoverPage {
  const TeacherCoverPage._(this.occurrences, this.next);
  final List<OwnTeacherCover> occurrences;
  final TeacherCoverCursor? next;
}

extension TeacherCoverDirectory on SchoolDirectory {
  _CoverScope _coverScope(SchoolMembership school) => (
    _teacherCoverAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _ownCoverPath(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/my-timetable-substitutions';

  Future<TeacherCoverWindow> teacherCoverWindow(
    SchoolMembership school, {
    CancelToken? cancel,
  }) => _teacherCoverWindow(school, cancel);

  Future<TeacherCoverWindow> _teacherCoverWindow(
    SchoolMembership school,
    CancelToken? cancel, {
    bool exactPrivateResponse = false,
  }) async {
    if (!school.canReadOwnTeacherCover) throw _forbidden;
    final scope = _coverScope(school);
    final (day, zone) = await _getObject(
      '/api/v1/schools/${school.id}/timetable-substitutions/capabilities',
      cancel: cancel,
      exactPrivateResponse: exactPrivateResponse,
      parse: (row) {
        final canCover = row['canCover'];
        if (row.length != 6 ||
            canCover is! bool ||
            row['canRead'] is! bool ||
            row['canDraft'] is! bool ||
            row['canPublish'] is! bool) {
          throw _invalid;
        }
        if (!canCover) throw _forbidden;
        final zone = _field(row, 'timezone', 64);
        if (_transportZoneLabel.stringMatch(zone) != zone) throw _invalid;
        return (_date(row, 'schoolToday'), zone);
      },
    );
    if (scope != _coverScope(school)) throw _forbidden;
    final profile = await _getObject(
      '${_ownCoverPath(school)}/profile',
      cancel: cancel,
      exactPrivateResponse: exactPrivateResponse,
      parse: (row) {
        final enabled = row['enabled'];
        if (row.length != 3 ||
            enabled is! bool ||
            !row.containsKey('id') ||
            !row.containsKey('label')) {
          throw _invalid;
        }
        if (row['id'] == null) {
          if (enabled || row['label'] != null) throw _invalid;
          return null;
        }
        final id = _id(row);
        _coverLabel(row, 'label');
        return enabled ? id : null;
      },
    );
    if (scope != _coverScope(school)) throw _forbidden;
    return TeacherCoverWindow._(scope, day, zone, profile);
  }

  Future<void> _proveTeacherCover(
    SchoolMembership school,
    TeacherCoverDates dates,
    CancelToken? cancel, {
    bool exactPrivateResponse = false,
  }) async {
    final old = dates._window;
    if (old._scope != _coverScope(school) || !old.profileEnabled) {
      throw _forbidden;
    }
    final now = await _teacherCoverWindow(
      school,
      cancel,
      exactPrivateResponse: exactPrivateResponse,
    );
    if (now._scope != old._scope ||
        now._enabledProfile != old._enabledProfile) {
      throw _forbidden;
    }
    if (now.schoolToday != old.schoolToday ||
        now.currentTimezone != old.currentTimezone ||
        !now._includes(dates.from, dates.to)) {
      throw _invalidDate;
    }
  }

  Future<TeacherCoverPage> myTeacherCover(
    SchoolMembership school,
    TeacherCoverDates dates, {
    TeacherCoverCursor? after,
    CancelToken? cancel,
  }) async {
    if (after != null && !dates._sameQuery(after._dates)) throw _forbidden;
    await _proveTeacherCover(school, dates, cancel);
    // Reject incomplete headers before consuming a bounded cover response.
    // A partial list can never establish that no cover was assigned.
    final occurrences = await _withStaffFollowupTransport(
      cancel ?? CancelToken(),
      (request) =>
          _read<List<OwnTeacherCover>>(
            _ownCoverPath(school),
            query: {
              'from': _schoolDatePath(dates.from),
              'to': _schoolDatePath(dates.to),
              'limit': SchoolDirectory.pageSize,
              'after': ?after?._last,
            },
            cancel: request,
            badRequest: _invalidDate,
            requireCompleteResponse: true,
            requireExactUtf8JsonMediaType: true,
            rawJsonByteLimit: 64 * 1024,
            parse: (raw) {
              if (raw is! String) throw _invalid;
              final decoded = jsonDecode(raw);
              if (decoded is! List ||
                  decoded.length > SchoolDirectory.pageSize) {
                throw _invalid;
              }
              return List<OwnTeacherCover>.unmodifiable(
                decoded.map((row) {
                  if (row is! Map<String, Object?>) throw _invalid;
                  return OwnTeacherCover._parse(dates, row);
                }),
              );
            },
          ).timeout(
            const Duration(seconds: 15),
            onTimeout: () {
              request.cancel();
              throw _unavailable;
            },
          ),
    );
    if (occurrences.length > SchoolDirectory.pageSize) throw _invalid;
    var last = after?._last;
    for (final item in occurrences) {
      if (last != null && item._cursor.compareTo(last) <= 0) throw _invalid;
      last = item._cursor;
    }
    await _proveTeacherCover(school, dates, cancel);
    return TeacherCoverPage._(
      occurrences,
      occurrences.length == SchoolDirectory.pageSize
          ? TeacherCoverCursor._(dates, occurrences.last._cursor)
          : null,
    );
  }

  Future<OwnTeacherCover?> recheckOwnTeacherCover(
    SchoolMembership school,
    TeacherCoverDates dates,
    OwnTeacherCover selected, {
    CancelToken? cancel,
  }) async {
    if (!dates._sameQuery(selected._dates)) throw _forbidden;
    final point = TeacherCoverDates._(
      dates._window,
      selected.coverOn,
      selected.coverOn,
    );
    await _proveTeacherCover(school, point, cancel, exactPrivateResponse: true);
    final (year, classId, term, period) = selected._slot;
    final day = _schoolDatePath(selected.coverOn);
    final fresh = await _read<OwnTeacherCover?>(
      '${_ownCoverPath(school)}/occurrences/'
      '$year/$classId/$term/$period/$day/${selected._cursor}',
      cancel: cancel,
      badRequest: _invalidDate,
      onNotFound: () => null,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        final row = OwnTeacherCover._parse(point, data);
        if (row._cursor != selected._cursor ||
            row._slot != selected._slot ||
            row.coverOn != selected.coverOn ||
            row.startsAt != selected.startsAt ||
            row.endsAt != selected.endsAt ||
            row.timezone != selected.timezone) {
          throw _invalid;
        }
        return row;
      },
    );
    await _proveTeacherCover(school, point, cancel, exactPrivateResponse: true);
    return fresh;
  }
}

enum CoverPreferenceOutcome { recorded, uncertain, notSent }

typedef _CoverPreferenceProfile = (String?, String?, bool);

final class CoverPreferenceReview {
  CoverPreferenceReview._(this._scope, this._profile, this.enabled);
  final _CoverScope _scope;
  final _CoverPreferenceProfile _profile;
  final bool enabled;
  bool _started = false;
  bool _sent = false;
}

final _coverPreferenceAttempts = Expando<(int, Set<String>)>();
final _coverPreferenceNull = Object();

_CoverPreferenceProfile _coverPreferenceWire(String raw) {
  final wire = _StaffCategoryWire(raw);
  Object nullable() {
    wire._space();
    if (raw.startsWith('null', wire._at)) {
      wire._at += 4;
      return _coverPreferenceNull;
    }
    return wire._string();
  }
  final row = wire._object(3, (name) => switch (name) {
    'id' || 'label' => nullable(),
    'enabled' => wire._boolean(),
    _ => throw _invalid,
  });
  wire._end();
  final enabled = row['enabled']! as bool;
  if (identical(row['id'], _coverPreferenceNull)) {
    if (enabled || !identical(row['label'], _coverPreferenceNull)) throw _invalid;
    return (null, null, false);
  }
  return (_id(row), _coverLabel(row, 'label'), enabled);
}

extension CoverPreferenceDirectory on SchoolDirectory {
  void _requireCoverPreference(SchoolMembership school, _CoverScope scope,
      CancelToken request) {
    if (!school.canReadOwnTeacherCover || scope != _coverScope(school) ||
        request.isCancelled || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended) {
      throw _forbidden;
    }
  }

  Future<void> _proveCoverPreference(SchoolMembership school, _CoverScope scope,
      CancelToken request) async {
    _requireCoverPreference(school, scope, request);
    final rows = await _readMemberships(cancel: request, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    _requireCoverPreference(school, scope, request);
    final exact = rows.where((row) => row.id == school.id).toList();
    if (exact.length != 1 || exact.single.slug != school.slug ||
        !exact.single.canReadOwnTeacherCover) {
      throw _forbidden;
    }
    final allowed = await _read<bool>(
      '/api/v1/schools/${school.id}/timetable-substitutions/capabilities',
      cancel: request, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096, parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        final row = wire._object(6, (name) => switch (name) {
          'canRead' || 'canDraft' || 'canPublish' || 'canCover' => wire._boolean(),
          'schoolToday' || 'timezone' => wire._string(),
          _ => throw _invalid,
        });
        wire._end();
        _date(row, 'schoolToday');
        final zone = _field(row, 'timezone', 64);
        if (_transportZoneLabel.stringMatch(zone) != zone) throw _invalid;
        return row['canCover'] == true;
      });
    _requireCoverPreference(school, scope, request);
    if (!allowed) throw _forbidden;
  }

  Future<_CoverPreferenceProfile> _coverPreferenceProfile(SchoolMembership school,
      _CoverScope scope, CancelToken request) async {
    await _proveCoverPreference(school, scope, request);
    final profile = await _read<_CoverPreferenceProfile>(
      '${_ownCoverPath(school)}/profile',
      cancel: request, retryUnauthorized: false, requireCompleteResponse: true,
      requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 4096, parse: (raw) {
        if (raw is! String) throw _invalid;
        return _coverPreferenceWire(raw);
      });
    await _proveCoverPreference(school, scope, request);
    return profile;
  }

  Future<CoverPreferenceReview> reviewCoverPreference(SchoolMembership school,
      TeacherCoverWindow window, {required bool enabled, required CancelToken cancel}) async {
    final scope = window._scope;
    final profile = await _withStaffFollowupTransport(cancel,
      (request) => _coverPreferenceProfile(school, scope, request));
    if (profile.$3 != window.profileEnabled || profile.$3 == enabled) throw _invalid;
    if (window.profileEnabled && profile.$1 != window._enabledProfile) throw _invalid;
    return CoverPreferenceReview._(scope, profile, enabled);
  }

  Future<CoverPreferenceOutcome> confirmCoverPreference(SchoolMembership school,
      CoverPreferenceReview review, {required CancelToken cancel}) async {
    if (review._started) return CoverPreferenceOutcome.notSent;
    review._started = true;
    final scope = review._scope;
    try {
      return await _withStaffFollowupTransport(cancel, (request) async {
        final prior = await _coverPreferenceProfile(school, scope, request);
        if (prior != review._profile) return CoverPreferenceOutcome.notSent;
        final lease = await _session.access();
        void current() {
          _requireCoverPreference(school, scope, request);
          if (!_session.isCurrentBearer(lease)) throw _signedOut;
        }
        current();
        var attempts = _coverPreferenceAttempts[this];
        if (attempts == null || attempts.$1 != _session.generation) {
          attempts = (_session.generation, <String>{});
          _coverPreferenceAttempts[this] = attempts;
        }
        if (!attempts.$2.add(school.id)) return CoverPreferenceOutcome.notSent;
        review._sent = true;
        final response = await _dio.put<ResponseBody>(
          '${_ownCoverPath(school)}/profile',
          data: {'enabled': review.enabled},
          cancelToken: request,
          options: Options(
            contentType: Headers.jsonContentType,
            responseType: ResponseType.stream, validateStatus: (status) => status == 200,
            receiveDataWhenStatusError: false, followRedirects: false,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json',
              'Cache-Control': 'no-store'},
          ),
        );
        current();
        final body = response.data;
        if (body == null || response.statusCode != 200 ||
            !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          return CoverPreferenceOutcome.uncertain;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 4096,
            ensureCurrent: current, abort: request.cancel);
        final receipt = _coverPreferenceWire(raw);
        if (receipt.$1 == null || receipt.$3 != review.enabled ||
            (prior.$1 != null && receipt.$1 != prior.$1)) {
          throw _invalid;
        }
        current();
        final fresh = await _coverPreferenceProfile(school, scope, request);
        current();
        if (fresh != receipt) throw _invalid;
        attempts.$2.remove(school.id);
        return CoverPreferenceOutcome.recorded;
      });
    } catch (_) {
      return review._sent ? CoverPreferenceOutcome.uncertain : CoverPreferenceOutcome.notSent;
    }
  }
}
