part of 'workspace_screen.dart';

class _SchoolModuleOverviewView extends StatefulWidget {
  const _SchoolModuleOverviewView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolModuleOverviewView> createState() =>
      _SchoolModuleOverviewViewState();
}

class _SchoolModuleOverviewViewState extends State<_SchoolModuleOverviewView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _foreground = _session.protectedReadEpoch;
  CancelToken? _pending;
  List<SchoolModuleSetting>? _settings;
  bool _failed = false;
  ReviewedSchoolModuleChange? _review;
  ReviewedModuleChangeOutcome? _outcome;
  bool _reviewFailed = false;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReadSchoolModuleOverview &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _foreground;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(covariant _SchoolModuleOverviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }

  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _settings = null;
    _failed = false;
    _review?.forget();
    _review = null;
    _outcome = null;
    _reviewFailed = false;
  }

  Future<void> _refresh() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() {
      _forget();
      _pending = request;
    });
    bool live() =>
        _current && identical(_pending, request) && !request.isCancelled;
    try {
      final settings = await _runtime.directory.readSchoolModuleOverview(
        _school,
        cancel: request,
      );
      if (!live()) return;
      setState(() {
        _pending = null;
        _settings = settings;
      });
    } catch (_) {
      // The bounded reader can cancel an oversized or incomplete response.
      // That still needs an error if this is the request shown on this screen.
      if (!_current || !identical(_pending, request)) return;
      setState(() {
        _pending = null;
        _failed = true;
      });
    }
  }

  Future<void> _prepare(SchoolModuleSetting setting) async {
    if (!_current || _pending != null || _review != null || _outcome != null ||
        !_runtime.directory.canReviewModuleChange(_school, setting)) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _settings = null;
      _pending = request;
      _reviewFailed = false;
    });
    ReviewedSchoolModuleChange? review;
    try {
      review = await _runtime.directory.reviewModuleChange(_school, setting, cancel: request);
    } catch (_) {
      // A stale or unavailable exact review never creates a confirmation.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() {
      _pending = null;
      _review = review;
      _reviewFailed = review == null;
    });
  }

  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != ReviewedModuleChangeOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly
        ? await _runtime.directory.checkModuleChange(_school, review, cancel: request)
        : await _runtime.directory.confirmModuleChange(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      if (outcome != ReviewedModuleChangeOutcome.uncertain) {
        review.forget();
        _review = null;
      }
    });
  }

  String _label(String key) => key
      .split(RegExp(r'[-_]+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return const _Notice(
        'School module settings unavailable',
        'Return to school tools and reopen this view to check current access.',
      );
    }
    final settings = _settings;
    final review = _review;
    final outcome = _outcome;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('School module settings', _school.displayName),
        const Text(
          'Read saved settings for this school. A module being enabled does '
          'not grant anyone access. Review and explicitly confirm one existing setting change.',
        ),
        if (_pending != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking settings')
        else if (outcome != null) ...[
          Semantics(liveRegion: true, child: Text(switch (outcome) {
            ReviewedModuleChangeOutcome.recorded => 'Exact setting change recorded and historical receipt verified.',
            ReviewedModuleChangeOutcome.observed => 'Matching historical setting receipt observed. This does not establish which submission created it.',
            ReviewedModuleChangeOutcome.notSent => 'The exact review changed or became unavailable. No change was sent.',
            ReviewedModuleChangeOutcome.uncertain => 'The reviewed setting change could not be confirmed. It may have committed. Check recorded evidence only; do not resend.',
          })),
          if (outcome == ReviewedModuleChangeOutcome.uncertain)
            OutlinedButton(onPressed: () => _confirm(checkOnly: true),
                child: const Text('Check recorded setting evidence only'))
          else ...[
            if (outcome != ReviewedModuleChangeOutcome.notSent)
              const Text('Historical evidence is not proof of a currently enabled module or anyone’s access.'),
            OutlinedButton(onPressed: _refresh, child: const Text('Refresh school module settings')),
          ],
        ] else if (review != null) ...[
          Text('Review ${_label(review.setting.key)} · Revision ${review.setting.revision}'),
          Text('Current reviewed state: ${review.setting.enabled ? 'Enabled' : 'Disabled'}'),
          Text('Requested state: ${review.desired ? 'Enabled' : 'Disabled'}'),
          const Text('Confirm only this exact setting change. Availability may change; no roles or access grants are assigned and no records are deleted.'),
          FilledButton(onPressed: _confirm, child: const Text('Confirm exact module change')),
          OutlinedButton(onPressed: _refresh, child: const Text('Cancel review and refresh')),
        ] else ...[
          if (_reviewFailed)
            const Text('The exact setting review could not be verified. No change was sent.'),
          if (_failed)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Could not verify school module settings. No settings are shown.',
              ),
            ),
          OutlinedButton(
            onPressed: _refresh,
            child: const Text('Refresh school module settings'),
          ),
          if (settings != null)
            if (settings.isEmpty)
              const Text(
                'No module settings were returned. This does not mean modules '
                'are disabled.',
              )
            else
              for (final setting in settings)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _label(setting.key),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Module key: ${setting.key}'),
                        Text(
                          '${setting.enabled ? 'Enabled' : 'Disabled'} · '
                          '${setting.revision == 0 ? 'Catalog default' : 'School setting'}',
                        ),
                        if (setting.revision > 0)
                          Text('Setting revision ${setting.revision}'),
                        if (_runtime.directory.canReviewModuleChange(_school, setting))
                          OutlinedButton(onPressed: () => _prepare(setting),
                              child: Text('Review ${_label(setting.key)} change')),
                      ],
                    ),
                  ),
                ),
        ],
      ],
    );
  }
}
