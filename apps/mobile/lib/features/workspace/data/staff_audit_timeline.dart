part of 'school_directory.dart';

const _auditFieldName = 'audit.events.read';
const staffAuditPageLimit = 24;

enum StaffAuditWindow {
  day(1, 'Last 24 hours'),
  week(7, 'Last 7 days'),
  month(31, 'Last 31 days');

  const StaffAuditWindow(this.days, this.label);
  final int days;
  final String label;
}

enum StaffAuditCategory {
  all(null, 'All action categories'),
  academics('academic.', 'Academics and classroom activity'),
  admissions('admissions.', 'Admissions'),
  calendar('calendar.', 'Calendar'),
  exams('exams.', 'Exams'),
  fees('fees.', 'Fees'),
  reports('reports.cards.', 'Report cards'),
  school('school.', 'School access and configuration'),
  modules('school.module.', 'School module setting changes');

  const StaffAuditCategory(this.prefix, this.label);
  final String? prefix;
  final String label;
}

typedef StaffAuditEvent = ({String action, DateTime occurredAt});

extension StaffAuditAccess on SchoolMembership {
  bool get canReadSchoolAudit => permissions.contains(_auditFieldName);
}

extension StaffAuditTimelineDirectory on SchoolDirectory {
  Future<List<StaffAuditEvent>> recentSchoolAudit(
    SchoolMembership school, {
    required DateTime now,
    required CancelToken cancel,
    StaffAuditWindow window = StaffAuditWindow.week,
    StaffAuditCategory category = StaffAuditCategory.all,
  }) async {
    if (!school.canReadSchoolAudit) throw _forbidden;
    final account = _session.generation;
    final epoch = _session.protectedReadEpoch;
    void requireCurrent() {
      if (_session.phase != SessionPhase.signedIn ||
          _session.generation != account ||
          _session.protectedReadEpoch != epoch ||
          _session.protectedReadsSuspended ||
          cancel.isCancelled) {
        throw _signedOut;
      }
    }

    Future<void> requireMembership() async {
      requireCurrent();
      final members = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      requireCurrent();
      final permitted = members.any(
        (row) => row.id == school.id && row.canReadSchoolAudit,
      );
      if (!permitted) {
        throw _forbidden;
      }
    }

    final until = now.toUtc();
    final from = until.subtract(Duration(days: window.days));
    final prefix = category.prefix;
    await requireMembership();
    final result = await _read<List<StaffAuditEvent>>(
      '/api/v1/schools/${school.id}/audit-events',
      query: {
        'from': from.toIso8601String(),
        'to': until.toIso8601String(),
        'limit': staffAuditPageLimit,
        'prefix': ?prefix,
      },
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 16 * 1024,
      parse: (wire) {
        requireCurrent();
        if (wire is! String) throw _invalid;
        return _StaffAuditRows(wire).parse(from, until, prefix);
      },
    );
    // Discard the entire snapshot if the current exact membership no longer
    // permits it. The server independently checks permission on every read.
    await requireMembership();
    return result;
  }
}

// Native audit JSON is a flat array of three-field objects. No arbitrary JSON
// keys, value escaping or duplicate fields are accepted for this closed schema.
final class _StaffAuditRows {
  _StaffAuditRows(this._source);

  final String _source;
  int _offset = 0;

  static final _space = RegExp(r'[ \t\r\n]*');
  static final _entry = RegExp(
    r'"(cursor|action|occurredAt)"[ \t\r\n]*:[ \t\r\n]*'
    r'"([A-Za-z0-9_.:-]{1,128})"',
  );
  static final _cursor = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _action = RegExp(
    r'^[a-z][a-z0-9_-]*(?:\.[a-z][a-z0-9_-]*){1,8}$',
  );
  static final _moduleAction = RegExp(
    r'^school\.module\.[a-z][a-z0-9_]{0,63}\.(?:enabled|disabled)$',
  );
  static final _instant = RegExp(
    r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T(?:[01][0-9]|2[0-3]):'
    r'[0-5][0-9]:[0-5][0-9](?:\.[0-9]{1,6})?Z$',
  );

  void _skipSpace() {
    _offset = _space.matchAsPrefix(_source, _offset)!.end;
  }

  bool _take(String token) {
    _skipSpace();
    if (!_source.startsWith(token, _offset)) return false;
    _offset += token.length;
    return true;
  }

  void _expect(String token) {
    if (!_take(token)) throw _invalid;
  }

  List<StaffAuditEvent> parse(DateTime from, DateTime until, String? prefix) {
    _expect('[');
    final rows = <StaffAuditEvent>[];
    final seenCursors = <String>{};
    if (!_take(']')) {
      do {
        if (rows.length == staffAuditPageLimit) throw _invalid;
        _expect('{');
        final fields = <String, String>{};
        for (var index = 0; index < 3; index++) {
          if (index != 0) _expect(',');
          _skipSpace();
          final entry = _entry.matchAsPrefix(_source, _offset);
          if (entry == null || fields.containsKey(entry.group(1))) {
            throw _invalid;
          }
          fields[entry.group(1)!] = entry.group(2)!;
          _offset = entry.end;
        }
        _expect('}');
        final cursor = fields['cursor']!;
        final action = fields['action']!;
        final stamp = fields['occurredAt']!;
        final instant = _instant.hasMatch(stamp)
            ? DateTime.tryParse(stamp)
            : null;
        final validAction = action.startsWith('school.module.')
            ? _moduleAction.hasMatch(action)
            : _action.hasMatch(action);
        final date = instant?.toIso8601String().substring(0, 10);
        if (!_cursor.hasMatch(cursor) ||
            !seenCursors.add(cursor) ||
            !validAction ||
            (prefix != null && !action.startsWith(prefix)) ||
            instant == null ||
            date != stamp.substring(0, 10) ||
            instant.isBefore(from) ||
            !instant.isBefore(until) ||
            (rows.isNotEmpty && instant.isAfter(rows.last.occurredAt))) {
          throw _invalid;
        }
        // The cursor is checked and discarded, not returned or displayed.
        rows.add((action: action, occurredAt: instant));
      } while (_take(','));
      _expect(']');
    }
    _skipSpace();
    if (_offset != _source.length) throw _invalid;
    return List.unmodifiable(rows);
  }
}
