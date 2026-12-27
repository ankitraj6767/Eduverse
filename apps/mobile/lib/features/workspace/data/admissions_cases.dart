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

extension AdmissionMoveGrant on SchoolMembership {
  bool get canReviewAdmissionMove => canReadAdmissions && permissions.contains('admissions.transition');
  bool get canReviewAdmissionDecision => canReviewAdmissionMove && permissions.contains('admissions.decide');
}

enum AdmissionMoveOutcome { notSent, uncertain, recorded, observed }

final class AdmissionMoveOptions {
  const AdmissionMoveOptions._(this._basis, this._pipeline, this.targets, this._epoch);
  final AdmissionCase _basis;
  final StaffAdmissionPipeline _pipeline;
  final List<StaffAdmissionStage> targets;
  final Object _epoch;
  String get sourceLabel => _basis.stageLabel;
  int get sourceRevision => _basis.link._revision;
  String get reference => _basis.reference;
  String labelFor(StaffAdmissionStage stage) => _pipeline.stageLabel(stage);
}

final class ReviewedAdmissionMove {
  ReviewedAdmissionMove._(this._options, this.target);
  AdmissionMoveOptions? _options;
  final StaffAdmissionStage target;
  bool _used = false;
  Object? _owner;
  void forget() { _options = null; }
}

final class _AdmissionMoveActions {
  _AdmissionMoveActions(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(AdmissionCaseLink link) => Object.hash(salt, link._scope.$2, link._id);
  Object? epoch(int key) {
    if (epochs.containsKey(key)) return epochs[key];
    if (epochs.length >= 2048) return null;
    return epochs[key] = Object();
  }
  Object? claim(int key, Object prior) {
    if (!identical(epochs[key], prior) || pending.containsKey(key)) return null;
    final owner = Object();
    pending[key] = owner;
    epochs[key] = Object();
    return owner;
  }
  void finish(int key, Object owner) {
    if (identical(pending[key], owner)) pending.remove(key);
  }
}
final _admissionMoveActions = Expando<_AdmissionMoveActions>();

AdmissionCase _readAdmissionMoveCase(String raw, AdmissionCaseLink selection) {
  final wire = _StaffCategoryWire(raw);
  final row = wire._object(8, (key) => switch (key) {
    'id' || 'pipelineId' || 'reference' || 'applicantName' || 'stageKey' || 'stageLabel' || 'outcome' => wire._string(),
    'revision' => wire._revision(),
    _ => throw _invalid,
  });
  wire._end();
  final result = AdmissionCase._parse(selection._scope, row);
  if (result.link._id != selection._id || result.link._pipelineId != selection._pipelineId ||
      result.link._revision < selection._revision) {
    throw _invalid;
  }
  return result;
}
bool _sameAdmissionMoveIdentity(AdmissionCase a, AdmissionCase b) =>
    a.link._scope == b.link._scope && a.link._id == b.link._id && a.link._pipelineId == b.link._pipelineId &&
    a.reference == b.reference && a.applicantName == b.applicantName;
bool _sameAdmissionMoveBasis(AdmissionCase a, AdmissionCase b) =>
    _sameAdmissionMoveIdentity(a, b) && a.link._revision == b.link._revision &&
    a._currentStage == b._currentStage && a.stageLabel == b.stageLabel && a.outcome == b.outcome;
bool _sameAdmissionMovePipeline(StaffAdmissionPipeline a, StaffAdmissionPipeline b) {
  if (a.label != b.label || a.stages.length != b.stages.length || a.transitions.length != b.transitions.length) {
    return false;
  }
  for (var i = 0; i < a.stages.length; i++) {
    final left = a.stages[i], right = b.stages[i];
    if (left._key != right._key || left.label != right.label || left.entry != right.entry || left.outcome != right.outcome) {
      return false;
    }
  }
  for (var i = 0; i < a.transitions.length; i++) {
    final left = a.transitions[i], right = b.transitions[i];
    if (left.$1._key != right.$1._key || left.$2._key != right.$2._key) return false;
  }
  return true;
}

bool _admissionMovePrivateReceipt(Headers headers) {
  if (!_staffFollowupPrivateReceipt(headers)) return false;
  List<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value).toList(growable: false);
  final directives = values('cache-control').expand((value) => value.split(','))
      .map((value) => value.trim().toLowerCase()).toList(growable: false);
  final age = values('age'), encoding = values('content-encoding'), length = values('content-length');
  return values('cache-control').length == 1 &&
      directives.toSet().length == directives.length &&
      (age.isEmpty || (age.length == 1 && age.single.trim() == '0')) &&
      (encoding.isEmpty || (encoding.length == 1 &&
          const {'identity', 'gzip'}.contains(encoding.single.trim().toLowerCase()))) &&
      (length.isEmpty || (length.length == 1 &&
          RegExp(r'^(0|[1-9][0-9]{0,15})$').hasMatch(length.single.trim())));
}

extension ReviewedAdmissionMoveDirectory on SchoolDirectory {
  _AdmissionMoveActions _caseActions() {
    var fence = _admissionMoveActions[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _AdmissionMoveActions(_session.generation);
      _admissionMoveActions[this] = fence;
    }
    return fence;
  }
  void _requireAdmissionMoveScope(SchoolMembership school, AdmissionCaseLink link, CancelToken cancel, {required bool terminal}) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReviewAdmissionMove || (terminal && !school.canReviewAdmissionDecision) ||
        _session.phase != SessionPhase.signedIn || _session.protectedReadsSuspended ||
        link._scope != _admissionScope(school)) {
      throw _forbidden;
    }
  }
  Future<bool> _proveAdmissionMove(SchoolMembership school, AdmissionCaseLink link, CancelToken cancel,
      {required bool terminal}) async {
    _requireAdmissionMoveScope(school, link, cancel, terminal: terminal);
    final rows = await _readMemberships(cancel: cancel, retryUnauthorized: false,
        requireCompleteResponse: true, exactPrivateJson: true);
    _requireAdmissionMoveScope(school, link, cancel, terminal: terminal);
    final exact = rows.where((row) => row.id == school.id);
    if (exact.length != 1 || !exact.single.canReviewAdmissionMove ||
        (terminal && !exact.single.canReviewAdmissionDecision)) {
      throw _forbidden;
    }
    return school.canReviewAdmissionDecision && exact.single.canReviewAdmissionDecision;
  }
  bool canPrepareAdmissionMove(SchoolMembership school, AdmissionCase basis) {
    if (!school.canReviewAdmissionMove || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || basis.link._scope != _admissionScope(school) ||
        basis.outcome != AdmissionOutcome.open || basis.link._revision >= _maxRevision) {
      return false;
    }
    final fence = _caseActions();
    return !fence.pending.containsKey(fence.key(basis.link));
  }

  Future<AdmissionCase> _exactAdmissionMoveRead(SchoolMembership school, AdmissionCaseLink link, CancelToken cancel) =>
    _read<AdmissionCase>(_admissionCasePath(school, link), cancel: cancel, retryUnauthorized: false,
      requireCompleteResponse: true, requirePrivateNoStore: true, requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 8192, parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readAdmissionMoveCase(raw, link);
      });
  Future<StaffAdmissionPipeline> _exactAdmissionMovePipeline(SchoolMembership school, AdmissionCaseLink link, CancelToken cancel) =>
    _read<StaffAdmissionPipeline>('/api/v1/schools/${school.id}/admission-pipelines/${link._pipelineId}',
      cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: _pipelineWireLimit,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _PipelineWire(raw).detailForKnownCase(link._pipelineId);
      });
  Future<({AdmissionCase basis, StaffAdmissionPipeline pipeline, bool decide})> _readAdmissionMoveReview(
      SchoolMembership school, AdmissionCase expected, CancelToken cancel, {required bool terminal}) async {
    final link = expected.link;
    final before = await _proveAdmissionMove(school, link, cancel, terminal: terminal);
    final basis = await _exactAdmissionMoveRead(school, link, cancel);
    if (!_sameAdmissionMoveBasis(expected, basis)) throw _forbidden;
    final pipeline = await _exactAdmissionMovePipeline(school, link, cancel);
    final origins = pipeline.stages.where((row) => row._key == basis._currentStage);
    if (origins.length != 1 || origins.single.label != basis.stageLabel || origins.single.outcome != basis.outcome) {
      throw _invalid;
    }
    if (!_sameAdmissionMoveBasis(basis, await _exactAdmissionMoveRead(school, link, cancel))) throw _forbidden;
    final after = await _proveAdmissionMove(school, link, cancel, terminal: terminal);
    _requireAdmissionMoveScope(school, link, cancel, terminal: terminal);
    return (basis: basis, pipeline: pipeline, decide: before && after);
  }
  Future<AdmissionMoveOptions> openAdmissionMove(SchoolMembership school, AdmissionCase selected, {required CancelToken cancel}) async {
    if (!canPrepareAdmissionMove(school, selected)) throw _forbidden;
    final fence = _caseActions(), key = fence.key(selected.link), epoch = fence.epoch(key);
    if (epoch == null) throw _forbidden;
    final reviewed = await _readAdmissionMoveReview(school, selected, cancel, terminal: false);
    _requireAdmissionMoveScope(school, selected.link, cancel, terminal: false);
    if (!identical(fence.epoch(key), epoch) || fence.pending.containsKey(key)) throw _forbidden;
    final origin = reviewed.pipeline.stages.singleWhere((row) => row._key == reviewed.basis._currentStage);
    final targets = reviewed.pipeline.configuredNextStages(origin).where((target) =>
        target.outcome == AdmissionOutcome.open || reviewed.decide).toList(growable: false);
    return AdmissionMoveOptions._(reviewed.basis, reviewed.pipeline, List.unmodifiable(targets), epoch);
  }
  bool _sameAdmissionMoveTarget(StaffAdmissionStage a, StaffAdmissionStage b) =>
      a._key == b._key && a.label == b.label && a.entry == b.entry && a.outcome == b.outcome;
  Future<void> _reproveAdmissionMoveTarget(SchoolMembership school, AdmissionMoveOptions options,
      StaffAdmissionStage target, CancelToken cancel) async {
    if (!options.targets.contains(target)) throw _forbidden;
    final terminal = target.outcome != AdmissionOutcome.open;
    final current = await _readAdmissionMoveReview(school, options._basis, cancel, terminal: terminal);
    _requireAdmissionMoveScope(school, options._basis.link, cancel, terminal: terminal);
    if (!_sameAdmissionMovePipeline(options._pipeline, current.pipeline)) throw _forbidden;
    final origin = current.pipeline.stages.singleWhere((row) => row._key == current.basis._currentStage);
    if (!current.pipeline.configuredNextStages(origin).any((row) => _sameAdmissionMoveTarget(row, target))) throw _forbidden;
  }
  Future<ReviewedAdmissionMove> prepareAdmissionMove(SchoolMembership school, AdmissionMoveOptions options,
      StaffAdmissionStage target, {required CancelToken cancel}) async {
    final basis = options._basis, fence = _caseActions(), key = fence.key(options._basis.link);
    if (!canPrepareAdmissionMove(school, basis) || !identical(fence.epoch(key), options._epoch)) throw _forbidden;
    await _reproveAdmissionMoveTarget(school, options, target, cancel);
    _requireAdmissionMoveScope(school, basis.link, cancel, terminal: target.outcome != AdmissionOutcome.open);
    if (!identical(fence.epoch(key), options._epoch) || fence.pending.containsKey(key)) throw _forbidden;
    return ReviewedAdmissionMove._(options, target);
  }
  bool _matchesAdmissionMove(AdmissionCase before, StaffAdmissionStage target, AdmissionCase result) =>
      _sameAdmissionMoveIdentity(before, result) && result.link._revision == before.link._revision + 1 &&
      result._currentStage == target._key && result.stageLabel == target.label && result.outcome == target.outcome;
  Future<void> _readAdmissionMoveEvidence(SchoolMembership school, AdmissionMoveOptions options,
      StaffAdmissionStage target, CancelToken cancel) async {
    final basis = options._basis, link = basis.link, terminal = target.outcome != AdmissionOutcome.open;
    await _proveAdmissionMove(school, link, cancel, terminal: terminal);
    final current = await _exactAdmissionMoveRead(school, link, cancel);
    if (!_sameAdmissionMoveIdentity(basis, current) || current.link._revision < link._revision + 1 ||
        (current.link._revision == link._revision + 1 && !_matchesAdmissionMove(basis, target, current))) {
      throw _invalid;
    }
    // Only the next immutable transition, never a paginated history search.
    await _read<bool>('${_admissionCasePath(school, link)}/history', query: {'limit': 1, 'after': link._revision},
      cancel: cancel, retryUnauthorized: false, requireCompleteResponse: true, requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true, rawJsonByteLimit: 2048, parse: (raw) {
        if (raw is! String) throw _invalid;
        final wire = _StaffCategoryWire(raw);
        wire._require(0x5b);
        final event = wire._object(4, (key) => switch (key) {
          'revision' => wire._revision(),
          'previousStage' || 'nextStage' || 'occurredAt' => wire._string(),
          _ => throw _invalid,
        });
        wire._require(0x5d);
        wire._end();
        final parsed = AdmissionHistoryRecord._parse(event);
        if (parsed._revision != link._revision + 1 || parsed.previousStage != basis._currentStage ||
            parsed.nextStage != target._key) {
          throw _invalid;
        }
        return true;
      });
    await _proveAdmissionMove(school, link, cancel, terminal: terminal);
    _requireAdmissionMoveScope(school, link, cancel, terminal: terminal);
  }
  Future<AdmissionMoveOutcome> confirmAdmissionMove(SchoolMembership school, ReviewedAdmissionMove review,
      {required CancelToken cancel}) async {
    final options = review._options, target = review.target;
    if (options == null || review._used) return AdmissionMoveOutcome.notSent;
    var sent = false;
    try {
      final basis = options._basis, link = basis.link;
      if (!canPrepareAdmissionMove(school, basis)) return AdmissionMoveOutcome.notSent;
      final fence = _caseActions(), key = fence.key(link), terminal = target.outcome != AdmissionOutcome.open;
      return await _withStaffFollowupTransport(cancel, (request) async {
        await _reproveAdmissionMoveTarget(school, options, target, request);
        final lease = await _session.access();
        void live() {
          _requireAdmissionMoveScope(school, link, request, terminal: terminal);
          _requireAdmissionMoveScope(school, link, cancel, terminal: terminal);
          if (!_session.isCurrent(lease) || !identical(review._options, options)) throw _signedOut;
        }
        live();
        if (review._used) return AdmissionMoveOutcome.notSent;
        final owner = fence.claim(key, options._epoch);
        if (owner == null) return AdmissionMoveOutcome.notSent;
        review._owner = owner;
        review._used = true;
        sent = true;
        final response = await _dio.post<ResponseBody>('${_admissionCasePath(school, link)}/moves',
          data: {'targetStage': target._key, 'expectedRevision': link._revision}, cancelToken: request,
          options: Options(followRedirects: false, responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}));
        live();
        final body = response.data;
        if (response.statusCode != 200 || body == null || !_admissionMovePrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 8192, ensureCurrent: live, abort: request.cancel);
        final length = response.headers.value('content-length');
        if (length != null && response.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        final receipt = _readAdmissionMoveCase(raw, link);
        if (!_matchesAdmissionMove(basis, target, receipt)) throw _invalid;
        await _readAdmissionMoveEvidence(school, options, target, request);
        live();
        fence.finish(key, owner);
        return AdmissionMoveOutcome.recorded;
      });
    } catch (_) {
      return sent ? AdmissionMoveOutcome.uncertain : AdmissionMoveOutcome.notSent;
    }
  }
  Future<AdmissionMoveOutcome> checkAdmissionMove(SchoolMembership school, ReviewedAdmissionMove review,
      {required CancelToken cancel}) async {
    final options = review._options, owner = review._owner;
    if (options == null || owner == null) return AdmissionMoveOutcome.uncertain;
    try {
      await _readAdmissionMoveEvidence(school, options, review.target, cancel);
      _requireAdmissionMoveScope(school, options._basis.link, cancel, terminal: review.target.outcome != AdmissionOutcome.open);
      if (!identical(review._options, options)) return AdmissionMoveOutcome.uncertain;
      final fence = _caseActions();
      fence.finish(fence.key(options._basis.link), owner);
      return AdmissionMoveOutcome.observed;
    } catch (_) {
      return AdmissionMoveOutcome.uncertain;
    }
  }
}


/// One already submitted option, in the original form's question order.
/// Repeated labels are retained; no applicant account or form identifier.
typedef AdmissionSubmittedChoice = ({String label, String selected});

extension AdmissionSubmittedChoicesDirectory on SchoolDirectory {
  Future<List<AdmissionSubmittedChoice>> readAdmissionSubmittedChoices(
    SchoolMembership school,
    AdmissionCase selected,
    AccessLease lease, {
    required CancelToken cancel,
  }) async {
    if (cancel.isCancelled || !_session.isCurrentBearer(lease)) throw _signedOut;
    if (selected.link._scope != _admissionScope(school)) throw _forbidden;
    return _withStaffFollowupTransport(cancel, (request) async {
      final reader = _AdmissionSubmittedChoicesReader(
        this, school, selected, lease, request,
      );
      void Function()? unregister;
      Future<List<AdmissionSubmittedChoice>> observe() async {
        await reader.membership();
        await reader.exactCase();
        final result = await reader.choices();
        await reader.exactCase();
        await reader.membership();
        reader.current();
        return result;
      }
      try {
        unregister = _session.registerAccessCleanup(lease, request.cancel);
        final result = await Future.any<List<AdmissionSubmittedChoice>>([
          observe(),
          request.whenCancel.then<List<AdmissionSubmittedChoice>>(
            (_) => throw (_session.isCurrentBearer(lease) ? _unavailable : _signedOut),
          ),
        ]).timeout(const Duration(seconds: 30), onTimeout: () {
          request.cancel();
          throw _unavailable;
        });
        reader.current();
        return result;
      } on FormatException {
        // Bounded UTF-8 and strict JSON parsing can reject malformed input.
        throw _invalid;
      } on NoWorkspaceSession {
        throw _signedOut;
      } finally {
        unregister?.call();
        if (!request.isCancelled) request.cancel();
      }
    });
  }
}

class _AdmissionSubmittedChoicesReader {
  _AdmissionSubmittedChoicesReader(
    this.directory, this.school, this.selected, this.lease, this.request,
  );
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AdmissionCase selected;
  final AccessLease lease;
  final CancelToken request;

  void current() {
    if (request.isCancelled || !directory._session.isCurrentBearer(lease)) {
      throw _signedOut;
    }
    if (selected.link._scope != directory._admissionScope(school) ||
        directory._session.phase != SessionPhase.signedIn ||
        directory._session.protectedReadsSuspended) {
      throw _forbidden;
    }
  }

  // All reads use the same bearer, no automatic replay or route fallback.
  Future<String> read(String path, int bound, {bool bareNoStore = false}) async {
    ResponseBody? remaining;
    try {
      current();
      final reply = await directory._dio.get<ResponseBody>(
        path,
        cancelToken: request,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Authorization': 'Bearer ${lease.token}',
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
          },
        ),
      );
      remaining = reply.data;
      current();
      final envelope = _classCreationEnvelope(reply.headers, bound);
      if (bareNoStore) {
        final cache = reply.headers.map.entries
            .where((entry) => entry.key.toLowerCase() == 'cache-control')
            .expand((entry) => entry.value)
            .toList(growable: false);
        if (cache.length != 1 || cache.single.trim().toLowerCase() != 'no-store') {
          throw _invalid;
        }
      }
      final body = remaining;
      if (body == null || reply.statusCode != 200) throw _invalid;
      remaining = null;
      final raw = await readBoundedUtf8Body(
        body.stream, maxBytes: bound, ensureCurrent: current,
        abort: request.cancel, cancellation: request.whenCancel,
      );
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return raw;
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {
        401 => _signedOut,
        403 || 404 => _forbidden,
        _ => _unavailable,
      };
    } finally {
      if (remaining case final body?) {
        if (!request.isCancelled) request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }

  Future<void> membership() async {
    final wire = _StaffCategoryWire(await read('/api/v1/me/schools', 1024 * 1024));
    final members = <SchoolMembership>[];
    wire._require(0x5b);
    if (!wire._take(0x5d)) {
      do {
        if (members.length >= 400) throw _invalid;
        final row = wire._object(4, (key) => switch (key) {
          'id' || 'slug' || 'displayName' => wire._string(),
          'permissions' => (() {
            final grants = <String>{};
            wire._require(0x5b);
            if (!wire._take(0x5d)) {
              do {
                if (grants.length >= 512 || !grants.add(wire._string())) throw _invalid;
              } while (wire._take(0x2c));
              wire._require(0x5d);
            }
            return grants.toList();
          })(),
          _ => throw _invalid,
        });
        members.add(SchoolMembership.fromJson(row));
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    final exact = members.where((row) => row.id == school.id);
    if (members.map((row) => _comparisonId(row.id)).toSet().length != members.length ||
        exact.length != 1 || !exact.single.canReadAdmissions ||
        exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName) {
      throw _forbidden;
    }
    current();
  }

  Future<void> exactCase() async {
    final currentCase = _readAdmissionMoveCase(
      await read(directory._admissionCasePath(school, selected.link), 8192),
      selected.link,
    );
    if (!_sameAdmissionMoveBasis(selected, currentCase)) throw _forbidden;
    current();
  }

  Future<List<AdmissionSubmittedChoice>> choices() async {
    final wire = _StaffCategoryWire(await read(
      '${directory._admissionCasePath(school, selected.link)}/form-answers',
      16 * 1024,
      bareNoStore: true,
    ));
    final rows = <AdmissionSubmittedChoice>[];
    wire._require(0x5b);
    if (!wire._take(0x5d)) {
      do {
        if (rows.length >= 8) throw _invalid;
        final row = wire._object(2, (key) => switch (key) {
          'label' || 'selected' => wire._string(),
          _ => throw _invalid,
        });
        rows.add((label: _field(row, 'label', 100), selected: _field(row, 'selected', 60)));
      } while (wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    current();
    return List.unmodifiable(rows);
  }
}
