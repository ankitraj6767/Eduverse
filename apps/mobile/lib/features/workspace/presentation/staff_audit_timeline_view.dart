part of 'workspace_screen.dart';

class _StaffAuditTimeline extends StatefulWidget {
  const _StaffAuditTimeline({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffAuditTimeline> createState() => _StaffAuditTimelineState();
}

class _StaffAuditTimelineState extends State<_StaffAuditTimeline> {
  CancelToken? _request;
  Future<List<StaffAuditEvent>>? _events;
  StaffAuditWindow _window = StaffAuditWindow.week;
  StaffAuditCategory _category = StaffAuditCategory.all;
  bool _showFilters = false;

  void _forget() {
    _request?.cancel();
    _request = null;
    _events = null;
  }

  void _select(StaffAuditWindow window, StaffAuditCategory category) {
    if (_window == window && _category == category) return;
    setState(() {
      _forget();
      _window = window;
      _category = category;
    });
  }

  void _load() {
    final session = widget.runtime.session;
    if (session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended ||
        !widget.school.canReadSchoolAudit) {
      return;
    }
    _forget();
    final request = CancelToken();
    final read = widget.runtime.directory.recentSchoolAudit(
      widget.school,
      now: DateTime.now(),
      cancel: request,
      window: _window,
      category: _category,
    );
    setState(() {
      _request = request;
      _events = read;
      _showFilters = false;
    });
  }

  @override
  void didUpdateWidget(covariant _StaffAuditTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime != widget.runtime ||
        oldWidget.school.id != widget.school.id ||
        oldWidget.school.canReadSchoolAudit != widget.school.canReadSchoolAudit) {
      _forget();
      _window = StaffAuditWindow.week;
      _category = StaffAuditCategory.all;
      _showFilters = false;
    }
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  Widget _filters() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton(
        onPressed: () => setState(() => _showFilters = !_showFilters),
        child: Text(_showFilters ? 'Hide audit filters' : 'Choose audit filters'),
      ),
      if (_showFilters) ...[
        const Text('Time window (UTC)'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final window in StaffAuditWindow.values)
              ChoiceChip(
                label: Text(window.label),
                selected: _window == window,
                onSelected: (_) => _select(window, _category),
              ),
          ],
        ),
        const Text('Action category'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final category in StaffAuditCategory.values)
              ChoiceChip(
                label: Text(category.label),
                selected: _category == category,
                onSelected: (_) => _select(_window, category),
              ),
          ],
        ),
      ],
    ],
  );

  Widget _page({
    List<StaffAuditEvent>? rows,
    bool loading = false,
  }) {
    final isDefault =
        _window == StaffAuditWindow.week && _category == StaffAuditCategory.all;
    final subtitle = rows == null
        ? 'View up to 24 recorded actions. This read-only view does not show people or records.'
        : rows.isEmpty
        ? 'No recorded actions match the selected time window and category.'
        : 'Up to 24 recent recorded actions · UTC · Read only';
    return _List(
      count: (rows?.length ?? 0) + 2,
      item: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Heading('School audit timeline', subtitle),
              Text('Selected: ${_window.label} · ${_category.label}'),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: loading ? null : _load,
                  child: Text(rows != null
                      ? (isDefault ? 'Refresh recent actions' : 'Refresh selected actions')
                      : (isDefault ? 'Load recent actions' : 'Load selected actions')),
                ),
              ),
              _filters(),
            ],
          );
        }
        if (index == 1) {
          return loading
              ? const Center(
                  child: CircularProgressIndicator(semanticsLabel: 'Working'),
                )
              : const SizedBox.shrink();
        }
        final row = rows![index - 2];
        final when = row.occurredAt.toIso8601String();
        final utc = when
            .substring(0, when.length - 1)
            .replaceFirst('T', ' ');
        return Card(
          child: ListTile(
            title: Text(row.action),
            subtitle: Text('$utc UTC'),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.runtime.session;
    if (session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended ||
        !widget.school.canReadSchoolAudit) {
      _forget();
      return const _Notice(
        'School audit unavailable',
        'No audit events are shown. Open this tool again from your school.',
      );
    }
    final events = _events;
    if (events == null) return _page();
    return FutureBuilder<List<StaffAuditEvent>>(
      key: ObjectKey(events),
      future: events,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _page(loading: true);
        }
        final rows = snapshot.data;
        if (snapshot.hasError || rows == null) {
          return _ErrorNotice(
            snapshot.error ??
                const DirectoryFailure(DirectoryFailureKind.invalidResponse),
            retry: _load,
            signOut: widget.runtime.session.signOut,
            unavailableTitle: 'School audit could not be loaded',
          );
        }
        return _page(rows: rows);
      },
    );
  }
}
