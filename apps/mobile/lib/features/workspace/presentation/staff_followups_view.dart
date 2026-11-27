part of 'workspace_screen.dart';

class _OwnStaffFollowupsView extends StatefulWidget {
  const _OwnStaffFollowupsView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_OwnStaffFollowupsView> createState() => _OwnStaffFollowupsViewState();
}

class _OwnStaffFollowupsViewState extends State<_OwnStaffFollowupsView> {
  StaffFollowupState? _filter;
  StaffFollowupRecord? _selected;

  bool _back() {
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  @override
  void dispose() {
    _selected = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selected;
    if (selected != null) {
      return _WorkspacePager<StaffFollowupRecord, Never>(
        load: (_, cancel) => runtime.directory.readOwnStaffFollowup(
          school,
          selected,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact follow-up could not be verified',
        content: (record, _, refresh, _) => _List(
          count: 4,
          item: (context, index) => switch (index) {
            0 => _Heading('My follow-up details', school.displayName),
            1 => _FollowupCard(record),
            2 => const Text(
              'This is your private operational record. Its status is not evidence that a check was independently verified.',
            ),
            _ => Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: refresh,
                child: const Text('Refresh exact follow-up'),
              ),
            ),
          },
        ),
      );
    }
    final filter = _filter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Semantics(
            label: 'Filter my follow-ups by recorded state',
            child: Wrap(
              spacing: 8,
              children: [
                for (final choice in [null, ...StaffFollowupState.values])
                  ChoiceChip(
                    label: Text(choice?.label ?? 'All states'),
                    selected: filter == choice,
                    onSelected: (change) {
                      if (change) setState(() => _filter = choice);
                    },
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey(('own-followups', filter)),
            child: _WorkspacePager<StaffFollowupPage, StaffFollowupCursor>(
              load: (after, cancel) => runtime.directory.ownStaffFollowups(
                school,
                state: filter,
                after: after,
                cancel: cancel,
              ),
              signOut: runtime.session.signOut,
              errorTitle: 'My follow-ups could not be verified',
              content: (data, page, first, next) => _List(
                count: data.records.length + 3,
                item: (context, index) {
                  if (index == 0) {
                    return _Heading(
                      'My operational follow-ups',
                      school.displayName,
                    );
                  }
                  if (index == 1) {
                    return _WorkspacePageStart(
                      page: page,
                      first: first,
                      label: 'Refresh my follow-ups',
                    );
                  }
                  if (index == data.records.length + 2) {
                    return _WorkspacePageEnd(
                      page: page,
                      empty: data.records.isEmpty
                          ? (page == 1
                                ? 'No follow-ups match this view.'
                                : 'No more matching follow-ups.')
                          : null,
                      onNext: data.next == null ? null : () => next(data.next!),
                    );
                  }
                  final row = data.records[index - 2];
                  return _FollowupCard(
                    row,
                    open: () => setState(() => _selected = row),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FollowupCard extends StatelessWidget {
  const _FollowupCard(this.record, {this.open});

  final StaffFollowupRecord record;
  final VoidCallback? open;

  @override
  Widget build(BuildContext context) {
    final due = MaterialLocalizations.of(context).formatFullDate(record.dueOn);
    return Card(
      child: ListTile(
        title: Text(record.kind.label),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recorded state: ${record.state.label}'),
            Text('Priority: ${record.priority.label}'),
            Text('Due school date: $due'),
            Text('Recorded time zone: ${record.recordedZone}'),
          ],
        ),
        trailing: open == null ? null : const Icon(Icons.chevron_right),
        onTap: open,
      ),
    );
  }
}
