part of 'workspace_screen.dart';

class _StaffHelpdeskFollowthroughView extends StatefulWidget {
  const _StaffHelpdeskFollowthroughView({
    super.key,
    required this.school,
    required this.runtime,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffHelpdeskFollowthroughView> createState() =>
      _StaffHelpdeskFollowthroughViewState();
}

class _StaffHelpdeskFollowthroughViewState
    extends State<_StaffHelpdeskFollowthroughView> {
  StaffHelpdeskFollowthroughState? _filter;
  StaffHelpdeskFollowthroughState? _selectedFilter;
  StaffHelpdeskFollowthroughRecord? _selected;
  ({StaffHelpdeskFollowthroughCursor after, int page})? _returnPosition;

  bool _back() {
    if (_selected != null) {
      setState(() => _selected = null);
      return true;
    }
    if (_filter == null) return false;
    setState(() {
      _filter = null;
      _returnPosition = null;
    });
    return true;
  }

  String _date(DateTime value) =>
      '${value.toIso8601String().split('.').first.replaceFirst('T', ' ')} UTC';

  Widget _metadata(
    StaffHelpdeskFollowthroughRecord row, {
    VoidCallback? open,
  }) => Card(
    child: ListTile(
      title: Text('${row.category} · ${row.state.label}'),
      subtitle: Text('First recorded: ${_date(row.created)}'),
      trailing: open == null ? null : const Icon(Icons.chevron_right),
      onTap: open,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final filter = _filter;
    final school = widget.school;
    final runtime = widget.runtime;
    if (filter == null) {
      return _List(
        count: 2,
        item: (_, index) => index == 0
            ? _Heading('Helpdesk follow-through', school.displayName)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  const Text(
                    'Review recorded status only. Request text, people and '
                    'resolution notes are not shown.',
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final state in StaffHelpdeskFollowthroughState.values)
                        if (state != StaffHelpdeskFollowthroughState.open)
                          ChoiceChip(
                            label: Text(state.label),
                            selected: _selectedFilter == state,
                            onSelected: (_) => setState(() {
                              _selectedFilter = state;
                            }),
                          ),
                    ],
                  ),
                  FilledButton(
                    onPressed: _selectedFilter == null
                        ? null
                        : () => setState(() => _filter = _selectedFilter),
                    child: const Text('Open status queue'),
                  ),
                ],
              ),
      );
    }
    if (_selected case final selected?) {
      return _AcademicBrowse<StaffHelpdeskFollowthroughRecord>(
        key: ObjectKey(selected),
        title: 'Recorded helpdesk status',
        subtitle: school.displayName,
        empty: 'No status could be verified for this ticket.',
        load: (cancel) async => [
          await runtime.directory.exactStaffHelpdeskFollowthrough(
            school,
            selected,
            cancel: cancel,
          ),
        ],
        signOut: runtime.session.signOut,
        refreshLabel: 'Recheck recorded status',
        headerAction: OutlinedButton(
          onPressed: _back,
          child: const Text('Back to status queue'),
        ),
        row: (_, row) => _metadata(row),
      );
    }
    return _WorkspacePager<
      ({
        StaffHelpdeskFollowthroughPage page,
        StaffHelpdeskFollowthroughCursor? after,
      }),
      StaffHelpdeskFollowthroughCursor
    >(
      initialPosition: _returnPosition,
      load: (after, cancel) async => (
        page: await runtime.directory.staffHelpdeskFollowthrough(
          school,
          filter,
          after: after,
          cancel: cancel,
        ),
        after: after,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Helpdesk status queue could not be verified',
      content: (result, page, first, next) => _List(
        count: result.page.rows.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              '${filter.label} helpdesk requests',
              school.displayName,
            );
          }
          if (index == 1) {
            return OutlinedButton(
              onPressed: _back,
              child: const Text('Choose another status'),
            );
          }
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh status queue',
            );
          }
          if (index == result.page.rows.length + 3) {
            final onward = result.page.next;
            return _WorkspacePageEnd(
              page: page,
              empty: result.page.rows.isEmpty
                  ? 'No requests with this status were returned on this page.'
                  : null,
              onNext: onward == null ? null : () => next(onward),
            );
          }
          final row = result.page.rows[index - 3];
          return _metadata(
            row,
            open: () {
              if (!mounted || _filter != filter || _selected != null) return;
              final after = result.after;
              setState(() {
                _returnPosition = after == null
                    ? null
                    : (after: after, page: page);
                _selected = row;
              });
            },
          );
        },
      ),
    );
  }
}
