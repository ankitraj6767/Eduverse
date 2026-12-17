part of 'school_directory.dart';

typedef _RoutineScope = (
  Object authority,
  String school,
  int account,
  int epoch,
);
const _routineRevisionMax = 9007199254740990;

enum RoutineKind {
  opening('OPENING', 'Opening routine'),
  closing('CLOSING', 'Closing routine'),
  facilityReadiness('FACILITY_READINESS', 'Facility readiness'),
  suppliesReview('SUPPLIES_REVIEW', 'Supplies review');

  const RoutineKind(this._wire, this.label);
  final String _wire;
  final String label;

  static RoutineKind _parse(Object? value) =>
      values.where((item) => item._wire == value).firstOrNull ??
      (throw _invalid);
}

enum RoutineCode {
  sharedAreas('SHARED_AREAS_READY', 'Shared areas ready'),
  layout('CLASSROOM_LAYOUT_READY', 'Classroom layout ready'),
  supplies('LEARNING_SUPPLIES_READY', 'Learning supplies ready'),
  equipment('EQUIPMENT_STORED', 'Equipment stored'),
  counted('SUPPLY_COUNT_REVIEWED', 'Supply count reviewed'),
  printing('PRINT_MATERIALS_READY', 'Print materials ready'),
  bookings('ROOM_BOOKINGS_REVIEWED', 'Room bookings reviewed'),
  returns('MATERIALS_RETURNED', 'Materials returned'),
  lostProperty('LOST_PROPERTY_STORED', 'Lost property stored'),
  tidied('WORKSPACE_TIDIED', 'Workspace tidied'),
  resources('SHARED_RESOURCES_RESET', 'Shared resources reset'),
  setup('NEXT_DAY_SETUP_READY', 'Next-day setup ready');

  const RoutineCode(this._wire, this.label);
  final String _wire;
  final String label;

  static RoutineCode _parse(Object? value) =>
      values.where((item) => item._wire == value).firstOrNull ??
      (throw _invalid);
}

int _routineRevision(Map<String, Object?> row, String key) {
  final value = row[key];
  if (value is! int || value < 1 || value > _routineRevisionMax) throw _invalid;
  return value;
}

bool _sameRoutineCodes(List<RoutineCode> a, List<RoutineCode> b) =>
    a.length == b.length &&
    Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

class RoutineTemplate {
  const RoutineTemplate._(
    this._scope,
    this._key,
    this.schoolDay,
    this.kind,
    this.active,
    this._revision,
    this._version,
    this._codes,
  );
  final _RoutineScope _scope;
  final String _key;
  final DateTime schoolDay;
  final RoutineKind kind;
  final bool active;
  final int _revision;
  final int _version;
  final List<RoutineCode> _codes;

  static RoutineTemplate _parse(
    _RoutineScope scope,
    DateTime day,
    Map<String, Object?> row,
  ) {
    if (row.length != 6) throw _invalid;
    final active = switch (row['state']) {
      'ACTIVE' => true,
      'RETIRED' => false,
      _ => throw _invalid,
    };
    final version = _routineRevision(row, 'version');
    final revision = _routineRevision(row, 'revision');
    final raw = row['itemCodes'];
    if (revision != (active ? version : version + 1) ||
        raw is! List ||
        raw.isEmpty ||
        raw.length > RoutineCode.values.length) {
      throw _invalid;
    }
    final codes = raw.map(RoutineCode._parse).toList(growable: false);
    if (codes.toSet().length != codes.length) throw _invalid;
    return RoutineTemplate._(
      scope,
      _id(row),
      day,
      RoutineKind._parse(row['kind']),
      active,
      revision,
      version,
      List.unmodifiable(codes),
    );
  }
}

class RoutineCatalogue {
  const RoutineCatalogue._(this.schoolDay, this.templates);
  final DateTime schoolDay;
  final List<RoutineTemplate> templates;
}

class RoutineItem {
  const RoutineItem._(this.code, this.checked);
  final RoutineCode code;
  final bool checked;
}

class RoutineDay {
  const RoutineDay._(
    this._key,
    this.templateVersion,
    this.closed,
    this._revision,
    this.items,
  );
  final String _key;
  final int templateVersion;
  final bool closed;
  final int _revision;
  final List<RoutineItem> items;

  static RoutineDay _parse(
    RoutineTemplate template,
    Map<String, Object?> row, {
    DateTime? exactDay,
  }) {
    if (row.length != 7 ||
        RoutineKind._parse(row['kind']) != template.kind ||
        _date(row, 'day') != (exactDay ?? template.schoolDay)) {
      throw _invalid;
    }
    final closed = switch (row['state']) {
      'OPEN' => false,
      'CLOSED' => true,
      _ => throw _invalid,
    };
    final version = _routineRevision(row, 'templateVersion');
    final revision = _routineRevision(row, 'revision');
    final raw = row['items'];
    if (version > template._version ||
        raw is! List ||
        raw.isEmpty ||
        raw.length > RoutineCode.values.length) {
      throw _invalid;
    }
    final items = raw
        .map((item) {
          if (item is! Map<String, Object?> ||
              item.length != 2 ||
              item['checked'] is! bool) {
            throw _invalid;
          }
          return RoutineItem._(
            RoutineCode._parse(item['code']),
            item['checked'] as bool,
          );
        })
        .toList(growable: false);
    final codes = items.map((item) => item.code).toList(growable: false);
    if (codes.toSet().length != codes.length ||
        (closed && items.any((item) => !item.checked)) ||
        (version == template._version &&
            !_sameRoutineCodes(codes, template._codes)) ||
        (revision == 1 && (closed || items.any((item) => item.checked)))) {
      throw _invalid;
    }
    return RoutineDay._(
      _id(row),
      version,
      closed,
      revision,
      List.unmodifiable(items),
    );
  }
}

class RoutineDayView {
  const RoutineDayView._(
    this.template,
    this.day,
    this._canComplete,
    this._recordedDate,
  );
  final DateTime _recordedDate;
  final RoutineTemplate template;
  final RoutineDay? day;
  final bool _canComplete;

  bool get canStart => _canComplete && template.active && day == null;
  bool get canEdit =>
      _canComplete &&
      day != null &&
      !day!.closed &&
      day!._revision < _routineRevisionMax;
}

class PastRoutineDay {
  const PastRoutineDay._(this._historyView);
  final RoutineDayView _historyView;
  RoutineDay get day => _historyView.day!;
  DateTime get schoolDay => _historyView._recordedDate;
}

class RoutineHistoryCursor {
  const RoutineHistoryCursor._(this._view, this._after, this._items);
  final RoutineDayView _view;
  final int _after;
  final Map<RoutineCode, bool> _items;
}

class RoutineHistoryChange {
  const RoutineHistoryChange._(this.revision, this.code, this.checked);
  final int revision;
  final RoutineCode code;
  final bool checked;
}

class RoutineHistoryPage {
  const RoutineHistoryPage._(this.changes, this.next);
  final List<RoutineHistoryChange> changes;
  final RoutineHistoryCursor? next;

  static RoutineHistoryPage _parse(
    RoutineDayView view,
    String raw,
    RoutineHistoryCursor? after,
  ) {
    const pageLimit = 12;
    final day = view.day!;
    final wire = _routineHistoryObject(raw);
    if (wire.length != 8 ||
        wire['id'] != day._key ||
        RoutineKind._parse(wire['kind']) != view.template.kind ||
        _date(wire, 'day') != view._recordedDate ||
        _routineRevision(wire, 'templateVersion') != day.templateVersion ||
        wire['state'] != (day.closed ? 'CLOSED' : 'OPEN') ||
        _routineRevision(wire, 'revision') != day._revision ||
        !wire.containsKey('nextAfter')) {
      throw _invalid;
    }
    final last = day.closed ? day._revision - 1 : day._revision;
    final start = after?._after ?? 1;
    final remaining = last - start;
    final rows = wire['changes'];
    final count = remaining > pageLimit ? pageLimit : remaining;
    final nextRevision = remaining > pageLimit ? start + pageLimit : null;
    final wireNext = wire['nextAfter'];
    if (remaining < 0 ||
        rows is! List ||
        rows.length != count ||
        (nextRevision == null
            ? wireNext != null
            : wireNext is! int || wireNext != nextRevision)) {
      throw _invalid;
    }
    final current = {
      if (after != null)
        ...after._items
      else
        for (final item in day.items) item.code: false,
    };
    final changes = <RoutineHistoryChange>[];
    for (final row in rows) {
      if (row is! Map<String, Object?> ||
          row.length != 3 ||
          _routineRevision(row, 'revision') != start + changes.length + 1 ||
          row['checked'] is! bool) {
        throw _invalid;
      }
      final code = RoutineCode._parse(row['code']);
      final checked = row['checked'] as bool;
      if (!current.containsKey(code) || current[code] == checked) {
        throw _invalid;
      }
      current[code] = checked;
      changes.add(
        RoutineHistoryChange._(start + changes.length + 1, code, checked),
      );
    }
    // Start is not an item transition. Carry only the bounded frozen template
    // item bits over each verified page, then match the actual day at the end.
    if (nextRevision == null &&
        day.items.any((item) => current[item.code] != item.checked)) {
      throw _invalid;
    }
    return RoutineHistoryPage._(
      List.unmodifiable(changes),
      nextRevision == null
          ? null
          : RoutineHistoryCursor._(
              view,
              nextRevision,
              Map.unmodifiable(current),
            ),
    );
  }
}

Map<String, Object?> _routineHistoryObject(String raw) {
  final data = jsonDecode(raw);
  if (data is! Map<String, Object?>) throw _invalid;
  // jsonDecode validates syntax but would silently keep the last duplicate.
  // Reuse the existing JSON lexical grammar for closed-envelope key checks.
  final tokens = releasedResultJsonToken.allMatches(raw).toList();
  final scopes = <Set<String>?>[];
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i][0]!;
    if (token == '{' || token == '[') {
      if (scopes.length == 3) throw _invalid;
      scopes.add(token == '{' ? <String>{} : null);
    } else if (token == '}' || token == ']') {
      scopes.removeLast();
    } else if (token.startsWith('"') &&
        i + 1 < tokens.length &&
        tokens[i + 1][0] == ':') {
      if (!scopes.last!.add(jsonDecode(token) as String)) throw _invalid;
    }
  }
  return data;
}

class ReviewedRoutineChange {
  ReviewedRoutineChange._(this.view, this.item);
  final RoutineDayView view;
  final RoutineItem? item;
  bool _claimed = false;
  bool get isStart => item == null;

  static ReviewedRoutineChange? start(RoutineDayView view) =>
      view.canStart ? ReviewedRoutineChange._(view, null) : null;

  static ReviewedRoutineChange? change(RoutineDayView view, RoutineItem item) =>
      view.canEdit && view.day!.items.contains(item)
      ? ReviewedRoutineChange._(view, item)
      : null;
}

class RoutineReceipt {
  const RoutineReceipt._(this._review, this._key, this._revision, this._closed);
  final ReviewedRoutineChange _review;
  final String _key;
  final int _revision;
  final bool _closed;
}

enum RoutineWriteIssue implements Exception {
  denied,
  stale,
  notSent,
  unconfirmed,
}

typedef _RoutineProof = ({DateTime day, bool complete});

extension StaffOperationalChecklists on SchoolDirectory {
  _RoutineScope _routineScope(SchoolMembership school) => (
    _routineAuthority,
    school.id,
    _session.generation,
    _session.protectedReadEpoch,
  );

  String _routineRoot(SchoolMembership school) =>
      '/api/v1/schools/${school.id}/operational-checklists';

  String _routinePath(
    SchoolMembership school,
    RoutineTemplate template, {
    DateTime? recordedDate,
  }) =>
      '${_routineRoot(school)}/templates/${template.kind._wire}'
      '/days/${_schoolDatePath(recordedDate ?? template.schoolDay)}';

  Future<_RoutineProof> _routineProof(
    SchoolMembership school,
    _RoutineScope scope,
    CancelToken? cancel, {
    DateTime? expectedDay,
    bool strict = false,
  }) async {
    if (!school.canReadOperationalChecklists ||
        scope != _routineScope(school)) {
      throw _forbidden;
    }
    final result = await _getObject(
      '${_routineRoot(school)}/capabilities',
      cancel: cancel,
      exactPrivateResponse: strict,
      parse: (row) {
        final canRead = row['canRead'];
        final canComplete = row['canComplete'];
        if (row.length != 5 ||
            canRead is! bool ||
            canComplete is! bool ||
            row['canConfigure'] is! bool ||
            row['canClose'] is! bool) {
          throw _invalid;
        }
        if (!canRead) throw _forbidden;
        return (
          day: _date(row, 'schoolToday'),
          complete: canComplete && school.canCompleteOperationalChecklists,
        );
      },
    );
    if (scope != _routineScope(school)) throw _forbidden;
    if (expectedDay != null && result.day != expectedDay) throw _invalidDate;
    return result;
  }

  Future<List<RoutineTemplate>> _routineTemplates(
    SchoolMembership school,
    _RoutineScope scope,
    DateTime day,
    CancelToken? cancel,
  ) async {
    final rows = await _get(
      '${_routineRoot(school)}/templates',
      cancel: cancel,
      parse: (row) => RoutineTemplate._parse(scope, day, row),
    );
    if (rows.length > RoutineKind.values.length ||
        rows.map((row) => row.kind).toSet().length != rows.length ||
        rows.map((row) => row._key).toSet().length != rows.length) {
      throw _invalid;
    }
    return rows;
  }

  Future<RoutineCatalogue> operationalRoutines(
    SchoolMembership school, {
    CancelToken? cancel,
  }) async {
    final scope = _routineScope(school);
    final current = await _routineProof(school, scope, cancel);
    final rows = await _routineTemplates(school, scope, current.day, cancel);
    await _routineProof(school, scope, cancel, expectedDay: current.day);
    return RoutineCatalogue._(current.day, rows);
  }

  Future<RoutineDayView> operationalRoutineDay(
    SchoolMembership school,
    RoutineTemplate selected, {
    RoutineReceipt? receipt,
    CancelToken? cancel,
  }) async {
    final scope = selected._scope;
    final day = selected.schoolDay;
    if (receipt != null &&
        !identical(receipt._review.view.template, selected)) {
      throw _forbidden;
    }
    await _routineProof(school, scope, cancel, expectedDay: day);
    final template = (await _routineTemplates(school, scope, day, cancel))
        .where((row) => row._key == selected._key && row.kind == selected.kind)
        .firstOrNull;
    if (template == null) throw _forbidden;
    final run = await _read<RoutineDay?>(
      _routinePath(school, template),
      cancel: cancel,
      onNotFound: () => null,
      parse: (data) {
        if (data is! Map<String, Object?>) throw _invalid;
        return RoutineDay._parse(template, data);
      },
    );
    final proof = await _routineProof(school, scope, cancel, expectedDay: day);
    if (receipt != null &&
        (run == null ||
            run._key != receipt._key ||
            run._revision < receipt._revision ||
            (receipt._closed && !run.closed) ||
            run.templateVersion !=
                (receipt._review.view.day?.templateVersion ??
                    receipt._review.view.template._version) ||
            (run._revision == receipt._revision &&
                receipt._review.item != null &&
                !run.items.any(
                  (item) =>
                      item.code == receipt._review.item!.code &&
                      item.checked != receipt._review.item!.checked,
                )))) {
      throw _invalid;
    }
    return RoutineDayView._(template, run, proof.complete, day);
  }

  /// Read a past exact day without exposing any start or edit selection.
  Future<PastRoutineDay?> pastOperationalRoutineDay(
    SchoolMembership school,
    RoutineTemplate selected,
    DateTime day, {
    required CancelToken cancel,
  }) async {
    final scope = selected._scope;
    bool current() =>
        !cancel.isCancelled &&
        _session.phase == SessionPhase.signedIn &&
        !_session.protectedReadsSuspended &&
        scope == _routineScope(school);
    if (!current()) throw _forbidden;
    if (day.year < 1 ||
        day != DateTime.utc(day.year, day.month, day.day) ||
        !day.isBefore(selected.schoolDay)) {
      throw _invalidDate;
    }
    Future<_RoutineProof> prove() => _routineProof(
      school,
      scope,
      cancel,
      expectedDay: selected.schoolDay,
      strict: true,
    );
    await prove();
    if (!current()) throw _forbidden;
    final result = await _read<RoutineDay?>(
      '${_routineRoot(school)}/templates/${selected.kind._wire}'
      '/days/${_schoolDatePath(day)}',
      cancel: cancel,
      retryUnauthorized: false,
      onNotFound: () => null,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: 4096,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return RoutineDay._parse(
          selected,
          _routineHistoryObject(raw),
          exactDay: day,
        );
      },
    );
    if (!current()) throw _forbidden;
    await prove();
    if (!current()) throw _forbidden;
    return result == null
        ? null
        : PastRoutineDay._(RoutineDayView._(selected, result, false, day));
  }

  Future<RoutineHistoryPage> pastOperationalRoutineHistory(
    SchoolMembership school,
    PastRoutineDay selected, {
    required CancelToken cancel,
    RoutineHistoryCursor? after,
  }) => operationalRoutineHistory(
    school,
    selected._historyView,
    cancel: cancel,
    after: after,
  );

  /// One deliberate frozen day, one bounded item-transition page. The cursor
  /// can only come from a verified read of this exact selection.
  Future<RoutineHistoryPage> operationalRoutineHistory(
    SchoolMembership school,
    RoutineDayView view, {
    required CancelToken cancel,
    RoutineHistoryCursor? after,
  }) async {
    final selected = view.template;
    final day = view.day;
    final scope = selected._scope;
    bool current() =>
        !cancel.isCancelled &&
        _session.phase == SessionPhase.signedIn &&
        !_session.protectedReadsSuspended &&
        scope == _routineScope(school);
    if (day == null ||
        !current() ||
        (after != null && !identical(after._view, view))) {
      throw _forbidden;
    }
    Future<_RoutineProof> reprove() => _routineProof(
      school,
      scope,
      cancel,
      expectedDay: selected.schoolDay,
      strict: true,
    );

    await reprove();
    if (!current()) throw _forbidden;
    final path = _routinePath(
      school,
      selected,
      recordedDate: view._recordedDate,
    );
    final history = await _read<RoutineHistoryPage>(
      '$path/history',
      query: {
        'run': day._key,
        'revision': day._revision,
        'after': ?after?._after,
      },
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: 12 * 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return RoutineHistoryPage._parse(view, raw, after);
      },
    );
    if (!current()) throw _forbidden;
    final fresh = view._recordedDate == selected.schoolDay
        ? await _getObject(
            path,
            cancel: cancel,
            exactPrivateResponse: true,
            parse: (row) => RoutineDay._parse(selected, row),
          )
        : await _read<RoutineDay>(
            path,
            cancel: cancel,
            retryUnauthorized: false,
            requireCompleteResponse: true,
            requirePrivateNoStore: true,
            requireJsonMediaType: true,
            rawJsonByteLimit: 4096,
            parse: (raw) {
              if (raw is! String) throw _invalid;
              return RoutineDay._parse(
                selected,
                _routineHistoryObject(raw),
                exactDay: view._recordedDate,
              );
            },
          );
    if (!current() ||
        fresh._key != day._key ||
        fresh.templateVersion != day.templateVersion ||
        fresh.closed != day.closed ||
        fresh._revision != day._revision ||
        fresh.items.length != day.items.length ||
        Iterable<int>.generate(day.items.length).any(
          (i) =>
              fresh.items[i].code != day.items[i].code ||
              fresh.items[i].checked != day.items[i].checked,
        )) {
      throw _forbidden;
    }
    await reprove();
    if (!current()) throw _forbidden;
    return history;
  }

  Future<RoutineReceipt> saveOperationalRoutineChange(
    SchoolMembership school,
    ReviewedRoutineChange review, {
    required CancelToken cancel,
  }) async {
    final previous = review.view;
    final template = previous.template;
    if (review._claimed || template._scope != _routineScope(school)) {
      throw RoutineWriteIssue.denied;
    }
    review._claimed = true;
    final RoutineDayView fresh;
    final AccessLease lease;
    try {
      fresh = await operationalRoutineDay(school, template, cancel: cancel);
      lease = await _session.access();
    } on DirectoryFailure catch (error) {
      throw switch (error.kind) {
        DirectoryFailureKind.forbidden ||
        DirectoryFailureKind.signInRequired => RoutineWriteIssue.denied,
        DirectoryFailureKind.invalidDate => RoutineWriteIssue.stale,
        _ => RoutineWriteIssue.notSent,
      };
    } on NoWorkspaceSession {
      throw RoutineWriteIssue.denied;
    } catch (_) {
      throw RoutineWriteIssue.notSent;
    }
    bool current() =>
        !cancel.isCancelled &&
        _session.isCurrent(lease) &&
        template._scope == _routineScope(school);
    if (!current() || !fresh._canComplete) throw RoutineWriteIssue.denied;

    final item = review.item;
    final path = _routinePath(school, template);
    final String endpoint;
    final int expected;
    if (item == null) {
      if (!fresh.canStart ||
          fresh.template._revision != template._revision ||
          fresh.template._version != template._version ||
          !_sameRoutineCodes(fresh.template._codes, template._codes)) {
        throw RoutineWriteIssue.stale;
      }
      endpoint = '$path/start';
      expected = template._revision;
    } else {
      final prior = previous.day!;
      final now = fresh.day;
      final actual = now?.items
          .where((row) => row.code == item.code)
          .firstOrNull;
      if (!fresh.canEdit ||
          now == null ||
          now._key != prior._key ||
          now._revision != prior._revision ||
          now.templateVersion != prior.templateVersion ||
          now.items.length != prior.items.length ||
          Iterable<int>.generate(now.items.length).any(
            (i) =>
                now.items[i].code != prior.items[i].code ||
                now.items[i].checked != prior.items[i].checked,
          ) ||
          actual?.checked != item.checked) {
        throw RoutineWriteIssue.stale;
      }
      endpoint = '$path/items/${item.code._wire}';
      expected = prior._revision;
    }

    try {
      final response = await _dio.put<Object?>(
        endpoint,
        data: {
          'expectedRevision': expected,
          if (item != null) 'state': item.checked ? 'UNCHECKED' : 'CHECKED',
        },
        cancelToken: cancel,
        options: Options(
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (code) => code == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      if (!current()) throw RoutineWriteIssue.unconfirmed;
      final row = response.data;
      if (row is! Map<String, Object?> || row.length != 3) throw _invalid;
      final id = _id(row);
      final revision = _routineRevision(row, 'revision');
      final closed = switch (row['state']) {
        'OPEN' => false,
        'CLOSED' => true,
        _ => throw _invalid,
      };
      if (item != null &&
          (id != previous.day!._key || closed || revision != expected + 1)) {
        throw _invalid;
      }
      return RoutineReceipt._(review, id, revision, closed);
    } on DioException catch (error) {
      if (!current()) throw RoutineWriteIssue.unconfirmed;
      throw switch (error.response?.statusCode) {
        401 || 403 || 404 => RoutineWriteIssue.denied,
        400 || 409 => RoutineWriteIssue.stale,
        _ => RoutineWriteIssue.unconfirmed,
      };
    } catch (_) {
      throw RoutineWriteIssue.unconfirmed;
    }
  }
}
