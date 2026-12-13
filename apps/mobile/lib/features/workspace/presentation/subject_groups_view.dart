part of 'workspace_screen.dart';

class _SubjectGroupsView extends StatefulWidget {
  const _SubjectGroupsView({
    super.key,
    required this.school,
    required this.year,
    required this.runtime,
  });
  final SchoolMembership school;
  final SubjectGroupYear year;
  final WorkspaceRuntime runtime;

  @override
  State<_SubjectGroupsView> createState() => _SubjectGroupsViewState();
}

class _SubjectGroupsViewState extends State<_SubjectGroupsView> {
  SubjectGroupHeader? _selected;
  SubjectGroupDetail? _ordering;
  final _order = GlobalKey<_PreparedSubjectGroupOrderState>();

  static const _qualification =
      'Configured grouping only. It does not record learner choices, enrollment, teacher assignments or teaching.';

  void _closeOrder() {
    if (mounted && _ordering != null) setState(() => _ordering = null);
  }

  bool _back() {
    if (_ordering != null) {
      final order = _order.currentState;
      if (order == null) {
        _closeOrder();
      } else {
        order._back();
      }
      return true;
    }
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  @override
  void dispose() {
    _selected = null;
    _ordering = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final year = widget.year;
    final runtime = widget.runtime;
    final selected = _selected;
    final ordering = _ordering;
    if (ordering != null) {
      return _WorkspacePager<SubjectGroupDetail, Never>(
        key: ValueKey(ordering),
        load: (_, cancel) => runtime.directory.openSubjectGroupOrder(
          school,
          ordering,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact subject order could not be verified',
        content: (fresh, _, _, _) => _PreparedSubjectGroupOrder(
          key: _order,
          school: school,
          runtime: runtime,
          base: fresh,
          close: _closeOrder,
        ),
      );
    }
    if (selected != null) {
      return _WorkspacePager<SubjectGroupDetail, Never>(
        load: (_, cancel) => runtime.directory.subjectGroupDetail(
          school,
          year,
          selected,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact subject group could not be verified',
        content: (result, _, first, _) {
          final canReview =
              school.canConfigureSubjectGroupOrder &&
              !result.header.retired &&
              result.subjects.length > 1;
          final start = canReview ? 6 : 5;
          return _List(
            count: result.subjects.length + start,
            item: (context, index) {
              if (index == 0) return _Heading(result.header.label, year.label);
              if (index == 1) {
                return Text(
                  '${result.header.code} · '
                  '${result.header.retired ? 'Retired' : 'Active'}',
                );
              }
              if (index == 2) return const Text(_qualification);
              if (index == 3) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: first,
                    child: const Text('Refresh exact subject group'),
                  ),
                );
              }
              if (index == 4) {
                return Semantics(
                  header: true,
                  child: const Text('Subjects in configured order'),
                );
              }
              if (canReview && index == 5) {
                return OutlinedButton(
                  onPressed: () => setState(() => _ordering = result),
                  child: const Text('Review subject order'),
                );
              }
              final item = result.subjects[index - start];
              return Card(
                child: ListTile(
                  title: Text('${index - start + 1}. ${item.label}'),
                  subtitle: Text(item.code),
                ),
              );
            },
          );
        },
      );
    }
    return _WorkspacePager<SubjectGroupPage, SubjectGroupCursor>(
      load: (after, cancel) => runtime.directory.subjectGroups(
        school,
        year,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Subject groups could not be verified',
      content: (data, page, first, next) => _List(
        count: data.groups.length + 4,
        item: (context, index) {
          if (index == 0) return _Heading('Subject groups', year.label);
          if (index == 1) return const Text(_qualification);
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh subject groups',
            );
          }
          if (index == data.groups.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.groups.isEmpty
                  ? (page == 1
                        ? 'No configured subject groups are listed for this academic year.'
                        : 'No more subject groups are listed.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final group = data.groups[index - 3];
          return Card(
            child: ListTile(
              title: Text(group.label),
              subtitle: Text(
                '${group.code} · ${group.retired ? 'Retired' : 'Active'}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => _selected = group),
            ),
          );
        },
      ),
    );
  }
}
