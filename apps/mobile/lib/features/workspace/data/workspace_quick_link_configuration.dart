part of 'school_directory.dart';

extension WorkspaceQuickLinkConfigurationGrant on SchoolMembership {
  bool get canReadWorkspaceQuickLinkConfiguration =>
      permissions.contains('workspace_quick_links.configure');
}

enum ConfiguredWorkspaceTool {
  academicSetup('Academic setup'),
  curriculum('Curriculum'),
  examCalendar('School exam calendar'),
  schoolCalendar('School calendar events');

  const ConfiguredWorkspaceTool(this.label);
  final String label;
}

typedef WorkspaceQuickLinkConfiguration = ({
  int revision,
  List<ConfiguredWorkspaceTool> links,
});

List<ConfiguredWorkspaceTool> _readConfiguredTools(_StaffCategoryWire wire) {
  wire._require(0x5b);
  final selected = <ConfiguredWorkspaceTool>{};
  if (!wire._take(0x5d)) {
    do {
      final tool = switch (wire._string()) {
        'ACADEMIC_SETUP' => ConfiguredWorkspaceTool.academicSetup,
        'CURRICULUM' => ConfiguredWorkspaceTool.curriculum,
        'EXAM_CALENDAR' => ConfiguredWorkspaceTool.examCalendar,
        'SCHOOL_CALENDAR' => ConfiguredWorkspaceTool.schoolCalendar,
        _ => throw _invalid,
      };
      if (!selected.add(tool)) throw _invalid;
    } while (wire._take(0x2c));
    wire._require(0x5d);
  }
  return List.unmodifiable(selected);
}

WorkspaceQuickLinkConfiguration _readQuickLinkConfiguration(String raw) {
  final wire = _StaffCategoryWire(raw);
  final fields = wire._object(
    2,
    (key) => switch (key) {
      'revision' => wire._revision(),
      'links' => _readConfiguredTools(wire),
      _ => throw _invalid,
    },
  );
  wire._end();
  final revision = fields['revision']! as int;
  final links = fields['links']! as List<ConfiguredWorkspaceTool>;
  if (revision == 0 && links.isNotEmpty) throw _invalid;
  return (revision: revision, links: links);
}

extension WorkspaceQuickLinkConfigurationDirectory on SchoolDirectory {
  Future<WorkspaceQuickLinkConfiguration> readWorkspaceQuickLinkConfiguration(
    SchoolMembership school, {
    required CancelToken cancel,
  }) async {
    final account = _session.generation;
    final foreground = _session.protectedReadEpoch;
    void ensureCurrent() {
      if (cancel.isCancelled) throw _unavailable;
      if (!school.canReadWorkspaceQuickLinkConfiguration ||
          _session.phase != SessionPhase.signedIn ||
          _session.protectedReadsSuspended ||
          _session.generation != account ||
          _session.protectedReadEpoch != foreground) {
        throw _forbidden;
      }
    }

    Future<void> prove() async {
      ensureCurrent();
      final members = await _readMemberships(
        cancel: cancel,
        retryUnauthorized: false,
        requireCompleteResponse: true,
        exactPrivateJson: true,
      );
      ensureCurrent();
      final exact = members.where((member) => member.id == school.id);
      if (exact.length != 1 ||
          !exact.single.canReadWorkspaceQuickLinkConfiguration) {
        throw _forbidden;
      }
    }

    await prove();
    final result = await _read(
      '/api/v1/schools/${school.id}/workspace-quick-links/configuration',
      cancel: cancel,
      retryUnauthorized: false,
      requireCompleteResponse: true,
      requirePrivateNoStore: true,
      requireExactUtf8JsonMediaType: true,
      rawJsonByteLimit: 1024,
      parse: (raw) {
        if (raw is! String) throw _invalid;
        return _readQuickLinkConfiguration(raw);
      },
    );
    await prove();
    return result;
  }
}

enum WorkspaceQuickLinkWriteOutcome { notSent, uncertain, recorded, observed }

typedef _QuickLinkScope = (SchoolMembership, int, int);

final class ReviewedWorkspaceQuickLinks {
  ReviewedWorkspaceQuickLinks._(this._scope, this._base, this._desired, this._epoch);
  final _QuickLinkScope _scope;
  WorkspaceQuickLinkConfiguration? _base;
  List<ConfiguredWorkspaceTool>? _desired;
  final Object _epoch;
  Object? _owner;
  bool _used = false;
  void forget() { _base = null; _desired = null; }
}

final class _QuickLinkActions {
  _QuickLinkActions(this.generation);
  final int generation;
  final salt = (Random.secure().nextInt(1 << 30), Random.secure().nextInt(1 << 30));
  final epochs = <int, Object>{};
  final pending = <int, Object>{};
  int key(SchoolMembership school) => Object.hash(salt, school.id);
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
final _quickLinkActions = Expando<_QuickLinkActions>();

bool _sameQuickLinks(List<ConfiguredWorkspaceTool> a, List<ConfiguredWorkspaceTool> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
String _quickLinkCode(ConfiguredWorkspaceTool tool) => switch (tool) {
  ConfiguredWorkspaceTool.academicSetup => 'ACADEMIC_SETUP',
  ConfiguredWorkspaceTool.curriculum => 'CURRICULUM',
  ConfiguredWorkspaceTool.examCalendar => 'EXAM_CALENDAR',
  ConfiguredWorkspaceTool.schoolCalendar => 'SCHOOL_CALENDAR',
};

extension ReviewedWorkspaceQuickLinkDirectory on SchoolDirectory {
  _QuickLinkScope _quickLinkScope(SchoolMembership school) =>
      (school, _session.generation, _session.protectedReadEpoch);
  _QuickLinkActions _quickActions() {
    var fence = _quickLinkActions[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _QuickLinkActions(_session.generation);
      _quickLinkActions[this] = fence;
    }
    return fence;
  }
  void _requireQuickLinkWriteScope(SchoolMembership school, _QuickLinkScope scope, CancelToken cancel) {
    if (cancel.isCancelled) throw _unavailable;
    if (!school.canReadWorkspaceQuickLinkConfiguration || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || scope != _quickLinkScope(school)) {
      throw _forbidden;
    }
  }
  bool canReviewWorkspaceQuickLinks(SchoolMembership school, WorkspaceQuickLinkConfiguration base) {
    if (!school.canReadWorkspaceQuickLinkConfiguration || _session.phase != SessionPhase.signedIn ||
        _session.protectedReadsSuspended || base.revision < 0 || base.revision >= 9007199254740991 ||
        (base.revision == 0 && base.links.isNotEmpty) ||
        base.links.length > 4 || base.links.toSet().length != base.links.length) {
      return false;
    }
    final fence = _quickActions();
    return !fence.pending.containsKey(fence.key(school));
  }
  Future<WorkspaceQuickLinkConfiguration> _exactQuickLinkWriteRead(
      SchoolMembership school, _QuickLinkScope scope, CancelToken cancel) async {
    _requireQuickLinkWriteScope(school, scope, cancel);
    final row = await readWorkspaceQuickLinkConfiguration(school, cancel: cancel);
    _requireQuickLinkWriteScope(school, scope, cancel);
    return row;
  }
  bool _sameQuickLinkBasis(WorkspaceQuickLinkConfiguration a, WorkspaceQuickLinkConfiguration b) =>
      a.revision == b.revision && _sameQuickLinks(a.links, b.links);
  bool _matchesQuickLinkWrite(WorkspaceQuickLinkConfiguration base, List<ConfiguredWorkspaceTool> desired,
      WorkspaceQuickLinkConfiguration actual) =>
      actual.revision == base.revision + 1 && _sameQuickLinks(desired, actual.links);
  Future<ReviewedWorkspaceQuickLinks> reviewWorkspaceQuickLinks(SchoolMembership school,
      WorkspaceQuickLinkConfiguration base, List<ConfiguredWorkspaceTool> proposed,
      {required CancelToken cancel}) async {
    if (!canReviewWorkspaceQuickLinks(school, base) || proposed.length > 4 ||
        proposed.toSet().length != proposed.length || _sameQuickLinks(base.links, proposed)) {
      throw _forbidden;
    }
    final desired = List<ConfiguredWorkspaceTool>.unmodifiable(proposed);
    final previous = (revision: base.revision, links: List<ConfiguredWorkspaceTool>.unmodifiable(base.links));
    final scope = _quickLinkScope(school), fence = _quickActions(), key = fence.key(school), epoch = fence.epoch(key);
    if (epoch == null) throw _forbidden;
    final current = await _exactQuickLinkWriteRead(school, scope, cancel);
    if (!_sameQuickLinkBasis(previous, current) || !identical(fence.epoch(key), epoch) ||
        fence.pending.containsKey(key)) {
      throw _forbidden;
    }
    return ReviewedWorkspaceQuickLinks._(scope, previous, desired, epoch);
  }
  Future<WorkspaceQuickLinkWriteOutcome> saveReviewedWorkspaceQuickLinks(SchoolMembership school,
      ReviewedWorkspaceQuickLinks review, {required CancelToken cancel}) async {
    final base = review._base, desired = review._desired;
    if (base == null || desired == null || review._used) return WorkspaceQuickLinkWriteOutcome.notSent;
    var sent = false;
    try {
      if (!canReviewWorkspaceQuickLinks(school, base)) return WorkspaceQuickLinkWriteOutcome.notSent;
      final fence = _quickActions(), key = fence.key(school);
      return await _withStaffFollowupTransport(cancel, (request) async {
        if (!_sameQuickLinkBasis(base, await _exactQuickLinkWriteRead(school, review._scope, request))) {
          return WorkspaceQuickLinkWriteOutcome.notSent;
        }
        final lease = await _session.access();
        void live() {
          _requireQuickLinkWriteScope(school, review._scope, request);
          _requireQuickLinkWriteScope(school, review._scope, cancel);
          if (!_session.isCurrent(lease) || review._base == null || review._desired == null) throw _signedOut;
        }
        live();
        if (review._used) return WorkspaceQuickLinkWriteOutcome.notSent;
        final owner = fence.claim(key, review._epoch);
        if (owner == null) return WorkspaceQuickLinkWriteOutcome.notSent;
        review._owner = owner;
        review._used = true;
        sent = true;
        final response = await _dio.put<ResponseBody>(
          '/api/v1/schools/${school.id}/workspace-quick-links/configuration',
          data: {'expectedRevision': base.revision, 'links': desired.map(_quickLinkCode).toList()},
          cancelToken: request, options: Options(followRedirects: false,
            responseType: ResponseType.stream, receiveDataWhenStatusError: false,
            validateStatus: (status) => status == 200, contentType: Headers.jsonContentType,
            headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'}),
        );
        live();
        final body = response.data;
        if (response.statusCode != 200 || body == null || !_staffFollowupPrivateReceipt(response.headers)) {
          request.cancel();
          throw _invalid;
        }
        final raw = await readBoundedUtf8Body(body.stream, maxBytes: 1024, ensureCurrent: live, abort: request.cancel);
        final length = response.headers.value('content-length');
        if (length != null && response.headers.value('content-encoding') == null &&
            int.tryParse(length) != utf8.encode(raw).length) {
          throw _invalid;
        }
        if (!_matchesQuickLinkWrite(base, desired, _readQuickLinkConfiguration(raw)) ||
            !_matchesQuickLinkWrite(base, desired, await _exactQuickLinkWriteRead(school, review._scope, request))) {
          throw _invalid;
        }
        live();
        fence.finish(key, owner);
        return WorkspaceQuickLinkWriteOutcome.recorded;
      });
    } catch (_) {
      return sent ? WorkspaceQuickLinkWriteOutcome.uncertain : WorkspaceQuickLinkWriteOutcome.notSent;
    }
  }
  Future<WorkspaceQuickLinkWriteOutcome> checkWorkspaceQuickLinkReview(SchoolMembership school,
      ReviewedWorkspaceQuickLinks review, {required CancelToken cancel}) async {
    final base = review._base, desired = review._desired, owner = review._owner;
    if (base == null || desired == null || owner == null) return WorkspaceQuickLinkWriteOutcome.uncertain;
    try {
      final current = await _exactQuickLinkWriteRead(school, review._scope, cancel);
      if (review._base == null || review._desired == null || !_matchesQuickLinkWrite(base, desired, current)) {
        return WorkspaceQuickLinkWriteOutcome.uncertain;
      }
      final fence = _quickActions();
      fence.finish(fence.key(school), owner);
      return WorkspaceQuickLinkWriteOutcome.observed;
    } catch (_) {
      return WorkspaceQuickLinkWriteOutcome.uncertain;
    }
  }
}
