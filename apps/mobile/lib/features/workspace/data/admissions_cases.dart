part of 'school_directory.dart';

enum AdmissionOutcome {
  open('Not decided'),
  admitted('Admitted'),
  rejected('Rejected'),
  withdrawn('Withdrawn');

  const AdmissionOutcome(this.label);
  final String label;
}

typedef _AdmissionsScope = (
  Object authority,
  String school,
  int account,
  int foreground,
);
final _admissionStageKey = RegExp(r'^[a-z][a-z0-9-]{0,23}$');
final _admissionReference = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$');
const _maxRevision = 9007199254740991;

int _admissionsRevision(Map<String, Object?> json) {
  final value = json['revision'];
  if (value is! int || value < 0 || value > _maxRevision) throw _invalid;
  return value;
}

String _stageKey(Map<String, Object?> json, String field) {
  final key = _field(json, field, 24);
  if (!_admissionStageKey.hasMatch(key)) throw _invalid;
  return key;
}

class AdmissionCaseLink {
  const AdmissionCaseLink._(
    this._scope,
    this._id,
    this._pipelineId,
    this._revision,
  );

  final _AdmissionsScope _scope;
  final String _id;
  final String _pipelineId;
  final int _revision;
}

class AdmissionCase {
  const AdmissionCase._(
    this.link,
    this.reference,
    this.applicantName,
    this.stageLabel,
    this._currentStage,
    this.outcome,
  );

  final AdmissionCaseLink link;
  final String reference;
  final String applicantName;
  final String stageLabel;
  final String _currentStage;
  final AdmissionOutcome outcome;

  static AdmissionCase _parse(
    _AdmissionsScope scope,
    Map<String, Object?> json,
  ) {
    final reference = _field(json, 'reference', 40);
    if (!_admissionReference.hasMatch(reference)) throw _invalid;
    final stage = _stageKey(json, 'stageKey');
    final outcome = switch (json['outcome']) {
      'OPEN' => AdmissionOutcome.open,
      'ADMITTED' => AdmissionOutcome.admitted,
      'REJECTED' => AdmissionOutcome.rejected,
      'WITHDRAWN' => AdmissionOutcome.withdrawn,
      _ => throw _invalid,
    };
    return AdmissionCase._(
      AdmissionCaseLink._(
        scope,
        _id(json),
        _id(json, 'pipelineId'),
        _admissionsRevision(json),
      ),
      reference,
      _field(json, 'applicantName', 160),
      _field(json, 'stageLabel', 100),
      stage,
      outcome,
    );
  }
}

class AdmissionCaseCursor {
  const AdmissionCaseCursor._(this._scope, this._lastId);
  final _AdmissionsScope _scope;
  final String _lastId;
}

class AdmissionCasesPage {
  const AdmissionCasesPage(this.cases, this.next);
  final List<AdmissionCase> cases;
  final AdmissionCaseCursor? next;
}

class AdmissionHistoryRecord {
  const AdmissionHistoryRecord._(
    this._revision,
    this.previousStage,
    this.nextStage,
    this.occurredAt,
  );
  final int _revision;
  final String? previousStage;
  final String nextStage;
  final DateTime occurredAt;

  static AdmissionHistoryRecord _parse(Map<String, Object?> json) {
    final revision = _admissionsRevision(json);
    if (!json.containsKey('previousStage')) throw _invalid;
    final previous = json['previousStage'] == null
        ? null
        : _stageKey(json, 'previousStage');
    if ((revision == 0) != (previous == null)) throw _invalid;
    return AdmissionHistoryRecord._(
      revision,
      previous,
      _stageKey(json, 'nextStage'),
      _directoryInstant(json, 'occurredAt'),
    );
  }
}

class AdmissionHistoryCursor {
  const AdmissionHistoryCursor._(this._scope, this._id, this._revision);
  final _AdmissionsScope _scope;
  final String _id;
  final int _revision;
}

class AdmissionHistoryPage {
  const AdmissionHistoryPage(this.records, this.next);
  final List<AdmissionHistoryRecord> records;
  final AdmissionHistoryCursor? next;
}

typedef AdmissionProgressPage = (
  AdmissionCase,
  Map<String, String>,
  AdmissionHistoryPage,
);

extension AdmissionsDirectory on SchoolDirectory {
  _AdmissionsScope _admissionScope(SchoolMembership school) {
    if (!school.canReadAdmissions) throw _forbidden;
    return (
      _admissionsAuthority,
      school.id,
      _session.generation,
      _session.protectedReadEpoch,
    );
  }

  String _admissionCasePath(SchoolMembership school, AdmissionCaseLink link) {
    if (link._scope != _admissionScope(school)) throw _forbidden;
    return '/api/v1/schools/${school.id}/admission-cases/${link._id}';
  }

  Future<AdmissionCasesPage> admissionCases(
    SchoolMembership school, {
    AdmissionCaseCursor? after,
    CancelToken? cancel,
  }) async {
    final scope = _admissionScope(school);
    if (after != null && after._scope != scope) throw _forbidden;
    final rows = await _get(
      '/api/v1/schools/${school.id}/admission-cases',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._lastId},
      cancel: cancel,
      parse: (json) => AdmissionCase._parse(scope, json),
    );
    if (rows.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._lastId;
    for (final row in rows) {
      final id = row.link._id;
      if (previous != null && id.compareTo(previous) <= 0) throw _invalid;
      previous = id;
    }
    return AdmissionCasesPage(
      rows,
      rows.length == SchoolDirectory.pageSize
          ? AdmissionCaseCursor._(scope, rows.last.link._id)
          : null,
    );
  }

  Future<AdmissionCase> readAdmissionCase(
    SchoolMembership school,
    AdmissionCaseLink link, {
    CancelToken? cancel,
  }) async {
    return _getObject(
      _admissionCasePath(school, link),
      cancel: cancel,
      parse: (json) {
        final result = AdmissionCase._parse(link._scope, json);
        if (result.link._id != link._id ||
            result.link._pipelineId != link._pipelineId ||
            result.link._revision < link._revision) {
          throw _invalid;
        }
        return result;
      },
    );
  }

  Future<AdmissionHistoryPage> admissionHistory(
    SchoolMembership school,
    AdmissionCaseLink link, {
    AdmissionHistoryCursor? after,
    CancelToken? cancel,
  }) async {
    final path = _admissionCasePath(school, link);
    if (after != null &&
        (after._scope != link._scope || after._id != link._id)) {
      throw _forbidden;
    }
    final records = await _get(
      '$path/history',
      query: {'limit': SchoolDirectory.pageSize, 'after': ?after?._revision},
      cancel: cancel,
      parse: AdmissionHistoryRecord._parse,
    );
    if (records.length > SchoolDirectory.pageSize) throw _invalid;
    var previous = after?._revision ?? -1;
    for (final record in records) {
      if (record._revision <= previous) throw _invalid;
      previous = record._revision;
    }
    return AdmissionHistoryPage(
      records,
      records.length == SchoolDirectory.pageSize
          ? AdmissionHistoryCursor._(
              link._scope,
              link._id,
              records.last._revision,
            )
          : null,
    );
  }

  Future<AdmissionProgressPage> admissionProgress(
    SchoolMembership school,
    AdmissionCaseLink selection, {
    AdmissionHistoryCursor? after,
    required CancelToken cancel,
  }) async {
    final detail = await readAdmissionCase(school, selection, cancel: cancel);
    final labels = await admissionStageLabels(
      school,
      selection,
      cancel: cancel,
    );
    final history = await admissionHistory(
      school,
      selection,
      after: after,
      cancel: cancel,
    );
    void requireCurrentProgress() {
      if (cancel.isCancelled) throw _unavailable;
      if (_session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          detail.link._scope != _admissionScope(school)) {
        throw _forbidden;
      }
    }

    requireCurrentProgress();
    if (!admissionProgressIsCoherent(
      revision: detail.link._revision,
      currentStage: detail._currentStage,
      currentLabel: detail.stageLabel,
      stageLabels: labels,
      page: history.records.map(
        (record) => (
          revision: record._revision,
          from: record.previousStage,
          to: record.nextStage,
        ),
      ),
      priorCursorRevision: after?._revision,
    )) {
      throw _invalid;
    }
    // The received case and timeline can still be valid after the staff
    // member loses the current role. Recheck this school before displaying
    // the composed progress, without rereading the case or history.
    final memberships = await _readMemberships(
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      exactPrivateJson: true,
    );
    requireCurrentProgress();
    if (!memberships.any(
      (row) => row.id == school.id && row.canReadAdmissions,
    )) {
      throw _forbidden;
    }
    return (detail, labels, history);
  }

  Future<Map<String, String>> admissionStageLabels(
    SchoolMembership school,
    AdmissionCaseLink link, {
    CancelToken? cancel,
  }) async {
    _admissionCasePath(school, link);
    return _getObject(
      '/api/v1/schools/${school.id}/admission-pipelines/${link._pipelineId}',
      cancel: cancel,
      parse: (json) {
        final stages = json['stages'];
        if (_id(json) != link._pipelineId ||
            stages is! List ||
            stages.length < 2 ||
            stages.length > 24) {
          throw _invalid;
        }
        final labels = <String, String>{};
        for (final stage in stages) {
          if (stage is! Map<String, Object?>) throw _invalid;
          final key = _stageKey(stage, 'key');
          if (labels.containsKey(key)) throw _invalid;
          labels[key] = _field(stage, 'label', 100);
        }
        return Map<String, String>.unmodifiable(labels);
      },
    );
  }
}

extension AdmissionDocumentStatusGrant on SchoolMembership {
  bool get canReadAdmissionDocumentStatus =>
      canReadAdmissions && permissions.contains('admissions.documents.manage');
}

enum AdmissionDocumentScanState {
  pending('Awaiting object'),
  scanning('Scanning'),
  clean('Clean scan recorded'),
  quarantined('Quarantined');

  const AdmissionDocumentScanState(this.label);
  final String label;
}

class AdmissionDocumentStatusCursor {
  const AdmissionDocumentStatusCursor._(this._case, this._last);
  final AdmissionCaseLink _case;
  final String _last;
}

typedef AdmissionDocumentStatusPage = ({
  Map<AdmissionDocumentScanState, int> counts,
  AdmissionDocumentStatusCursor? next,
});

extension AdmissionDocumentStatusDirectory on SchoolDirectory {
  Future<AdmissionDocumentStatusPage> admissionDocumentStatus(
    SchoolMembership school,
    AdmissionCaseLink selection, {
    AdmissionDocumentStatusCursor? after,
    required CancelToken cancel,
  }) => _withStaffFollowupTransport(cancel, (request) async {
    void local() {
      if (request.isCancelled) throw _unavailable;
      if (!school.canReadAdmissionDocumentStatus ||
          selection._scope != _admissionScope(school) ||
          (after != null && !identical(after._case, selection)) ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended) {
        throw _forbidden;
      }
    }

    Future<void> authorize() async {
      local();
      final memberships = await _readMemberships(
        cancel: request,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      local();
      if (!memberships.any(
        (row) => row.id == school.id && row.canReadAdmissionDocumentStatus,
      )) {
        throw _forbidden;
      }
    }

    await authorize();
    const limit = 20;
    final page = await _read<AdmissionDocumentStatusPage>(
      '${_admissionCasePath(school, selection)}/documents',
      query: {'limit': limit, 'after': ?after?._last},
      cancel: request,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireJsonMediaType: true,
      rawJsonByteLimit: 24 * 1024,
      parse: (wire) {
        if (wire is! String) throw _invalid;
        final list = jsonDecode(wire);
        if (list is! List<Object?> || list.length > limit) throw _invalid;
        final counts = <AdmissionDocumentScanState, int>{
          for (final value in AdmissionDocumentScanState.values) value: 0,
        };
        var last = after?._last;
        for (final item in list) {
          if (item is! Map<String, Object?> || item.length != 3) {
            throw _invalid;
          }
          final key = _id(item);
          if (last != null && key.compareTo(last) <= 0) throw _invalid;
          // The existing native metadata projection includes a label. Do not
          // retain it or expose it, a document identifier or a file handle.
          _field(item, 'label', 100);
          final state = switch (item['state']) {
            'PENDING' => AdmissionDocumentScanState.pending,
            'SCANNING' => AdmissionDocumentScanState.scanning,
            'CLEAN' => AdmissionDocumentScanState.clean,
            'QUARANTINED' => AdmissionDocumentScanState.quarantined,
            _ => throw _invalid,
          };
          counts[state] = counts[state]! + 1;
          last = key;
        }
        return (
          counts: Map<AdmissionDocumentScanState, int>.unmodifiable(counts),
          next: list.length == limit
              ? AdmissionDocumentStatusCursor._(selection, last!)
              : null,
        );
      },
    );
    await authorize();
    return page;
  });
}
