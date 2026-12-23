part of 'school_directory.dart';

typedef RecordedAdmissionStage = ({
  String label, AdmissionOutcome outcome, int recordedCaseCount,
});

typedef RecordedAdmissionStageSummary = ({
  int recordedCaseCount, List<RecordedAdmissionStage> stages,
});

const _recordedAdmissionSummaryBytes = 32768;
const _recordedAdmissionCaseCap = 10000;

extension RecordedAdmissionStageSummaryDirectory on SchoolDirectory {
  Future<RecordedAdmissionStageSummary> recordedAdmissionStageSummary(
      SchoolMembership school, StaffAdmissionPipelineLink selected,
      {required CancelToken cancel}) async {
    final scope = _pipelineScope(school);
    if (!school.canReadAdmissions || selected._scope != scope) throw _forbidden;
    _comparisonId(school.id);
    _comparisonId(selected._id);
    final path = '/api/v1/schools/${school.id}/admission-pipelines/${selected._id}';
    return _boundedStaffQuizStatus(cancel, (request) async {
      final AccessLease lease;
      try {
        lease = await _session.access();
      } on NoWorkspaceSession {
        throw _signedOut;
      }
      void current() {
        if (request.isCancelled || cancel.isCancelled || !_session.isCurrent(lease)) {
          throw _signedOut;
        }
        if (!school.canReadAdmissions || scope != _pipelineScope(school) ||
            selected._scope != scope) {
          throw _forbidden;
        }
      }
      Future<void> live() async {
        current();
        try {
          if ((await _session.access()).token != lease.token) throw _signedOut;
        } on NoWorkspaceSession {
          throw _signedOut;
        }
        current();
      }
      Future<void> prove() async {
        await live();
        final memberships = await _readMemberships(cancel: request,
          retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
        await live();
        final exact = memberships.where((row) => row.id == school.id);
        if (memberships.map((row) => row.id).toSet().length != memberships.length ||
            exact.length != 1 || exact.single.displayName != school.displayName ||
            !exact.single.canReadAdmissions) {
          throw _forbidden;
        }
      }
      Future<String> read(String exactPath, int bound) async {
        ResponseBody? unconsumed;
        try {
          await live();
          final reply = await _dio.get<ResponseBody>(exactPath,
            cancelToken: request,
            options: Options(responseType: ResponseType.stream,
              followRedirects: false, receiveDataWhenStatusError: false,
              validateStatus: (code) => code == 200,
              headers: {'Authorization': 'Bearer ${lease.token}',
                'Accept': 'application/json', 'Cache-Control': 'no-store'}));
          unconsumed = reply.data;
          await live();
          final body = unconsumed, envelope = _recordedAdmissionSummaryEnvelope(reply.headers,bound);
          if (body == null) throw _invalid;
          unconsumed = null;
          final raw = await readBoundedUtf8Body(body.stream, maxBytes: bound,
            ensureCurrent: current, abort: request.cancel);
          if (envelope.identity && envelope.length != null &&
              utf8.encode(raw).length != envelope.length) {
            throw _invalid;
          }
          await live();
          return raw;
        } on DioException catch (error) {
          await live();
          throw switch (error.response?.statusCode) {
            401 => _signedOut,
            403 || 404 => _forbidden,
            _ => _unavailable,
          };
        } on FormatException {
          throw _invalid;
        } finally {
          final remaining = unconsumed;
          if (remaining != null) await remaining.stream.listen((_) {}).cancel();
        }
      }
      await prove();
      // Re-read only the exact known immutable pipeline catalogue, not a case
      // queue, to check every returned stage's key/label/outcome and ordering.
      final catalogueWire = await read(path, _pipelineWireLimit);
      final StaffAdmissionPipeline catalogue;
      try {
        catalogue = _PipelineWire(catalogueWire).detail(selected);
      } on FormatException {
        throw _invalid;
      }
      await prove();
      final raw = await read('$path/recorded-stage-summary', _recordedAdmissionSummaryBytes);
      final wire = _StaffCategoryWire(raw);
      final Map<String,Object?> row;
      try {
        row = wire._object(4, (key) => switch(key) {
          'schoolId' || 'pipelineId' => wire._string(),
          'recordedCaseCount' => wire._revision(),
          'stages' => wire._comparisonArray(24, wire._recordedAdmissionStage),
          _ => throw _invalid,
        });
        wire._end();
      } on FormatException {
        throw _invalid;
      }
      final total = row['recordedCaseCount'] as int;
      final stages = row['stages'] as List<(String, RecordedAdmissionStage)>;
      if (row['schoolId'] != school.id || row['pipelineId'] != selected._id ||
          total > _recordedAdmissionCaseCap || stages.length < 2 ||
          stages.length != catalogue.stages.length) {
        throw _invalid;
      }
      final counts = <RecordedAdmissionStage>[];
      var sum = 0;
      for (var i = 0; i < stages.length; i++) {
        final (key, actual) = stages[i];
        final expected = catalogue.stages[i];
        if (key != expected._key || actual.label != expected.label ||
            actual.outcome != expected.outcome || actual.recordedCaseCount > total) {
          throw _invalid;
        }
        sum += actual.recordedCaseCount;
        if (sum > total) throw _invalid;
        // Disambiguate identical configured labels, not applicant identities.
        counts.add((label: catalogue.stageLabel(expected), outcome:actual.outcome,
          recordedCaseCount:actual.recordedCaseCount));
      }
      if (sum != total) throw _invalid;
      await prove();
      await live();
      return (recordedCaseCount: total,
        stages: List<RecordedAdmissionStage>.unmodifiable(counts));
    });
  }
}

({bool identity, int? length}) _recordedAdmissionSummaryEnvelope(Headers headers,int bound) {
  List<String> values(String name) => headers.map.entries
      .where((entry) => entry.key.toLowerCase() == name)
      .expand((entry) => entry.value).toList();
  final directives = values('cache-control').expand((v) => v.split(','))
      .map((v) => v.trim().toLowerCase()).toList();
  final ages = values('age'), lengths = values('content-length'),
      encodings = values('content-encoding');
  final length = lengths.length == 1 ? lengths.single.trim() : null;
  final encoding = encodings.length == 1 ? encodings.single.trim().toLowerCase() : null;
  if (!_staffFollowupPrivateReceipt(headers) ||
      directives.toSet().length != directives.length ||
      ages.length > 1 || (ages.isNotEmpty && ages.single.trim() != '0') ||
      encodings.length > 1 || (encoding != null && !['identity','gzip'].contains(encoding)) ||
      lengths.length > 1 || (length != null &&
        (RegExp(r'^(0|[1-9][0-9]{0,5})$').stringMatch(length) != length ||
          int.parse(length) > bound))) {
    throw _invalid;
  }
  return (identity: encoding == null || encoding == 'identity',
    length: length == null ? null : int.parse(length));
}

extension _RecordedAdmissionStageSummaryWire on _StaffCategoryWire {
  (String,RecordedAdmissionStage) _recordedAdmissionStage() {
    final row = _object(4, (key) => switch(key) {
      'stageKey' || 'stageLabel' || 'outcome' => _string(),
      'recordedCaseCount' => _revision(),
      _ => throw _invalid,
    });
    final key = _field(row,'stageKey',24);
    if (_admissionStageKey.stringMatch(key) != key) throw _invalid;
    final label = _field(row,'stageLabel',100);
    final count = row['recordedCaseCount'] as int;
    if (count > _recordedAdmissionCaseCap) throw _invalid;
    final outcome = switch(row['outcome']) {
      'OPEN' => AdmissionOutcome.open,
      'ADMITTED' => AdmissionOutcome.admitted,
      'REJECTED' => AdmissionOutcome.rejected,
      'WITHDRAWN' => AdmissionOutcome.withdrawn,
      _ => throw _invalid,
    };
    return (key,(label:label,outcome:outcome,recordedCaseCount:count));
  }
}
