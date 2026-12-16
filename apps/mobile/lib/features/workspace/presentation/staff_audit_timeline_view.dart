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

  void _load() {
    final session = widget.runtime.session;
    if (session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended ||
        !widget.school.canReadSchoolAudit) {
      return;
    }
    _request?.cancel();
    final request = CancelToken();
    final read = widget.runtime.directory.recentSchoolAudit(
      widget.school,
      now: DateTime.now(),
      cancel: request,
    );
    setState(() {
      _request = request;
      _events = read;
    });
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.runtime.session.protectedReadsSuspended ||
        !widget.school.canReadSchoolAudit) {
      return const _Notice(
        'School audit unavailable',
        'No audit events are shown. Open this tool again from your school.',
      );
    }
    final events = _events;
    if (events == null) {
      return _Notice(
        'School audit timeline',
        'View up to 24 recorded actions from the last seven days. '
        'This read-only view does not show people or records.',
        actions: [('Load recent actions', _load)],
      );
    }
    return FutureBuilder<List<StaffAuditEvent>>(
      future: events,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _Busy();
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
        return _List(
          count: rows.length + 2,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                'School audit timeline',
                rows.isEmpty
                    ? 'No recorded actions in the last seven days.'
                    : 'Up to 24 recent recorded actions · UTC · Read only',
              );
            }
            if (index == 1) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _load,
                  child: const Text('Refresh recent actions'),
                ),
              );
            }
            final row = rows[index - 2];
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
      },
    );
  }
}
