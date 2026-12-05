part of 'workspace_screen.dart';

typedef _GuardianExamChooserReturn = ({GuardianExamChildCursor? after, int page});

class _GuardianExamChildrenView extends StatelessWidget {
  const _GuardianExamChildrenView({
    required this.school,
    required this.runtime,
    required this.exam,
    required this.select,
    this.returnFromResult,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final GuardianExamSelection exam;
  final void Function(GuardianExamChildSelection, _GuardianExamChooserReturn)
      select;
  final _GuardianExamChooserReturn? returnFromResult;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<GuardianExamChildrenPage, GuardianExamChildCursor>(
        load: (after, cancel) => runtime.directory.guardianExamChildren(
          school,
          exam,
          after: after,
          cancel: cancel,
        ),
        initialPosition: switch (returnFromResult) {
          (after: final after?, page: final page) => (after: after, page: page),
          _ => null,
        },
        signOut: runtime.session.signOut,
        errorTitle: 'Linked children could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                returnFromResult == null
                    ? '${exam.title} · ${school.displayName}'
                    : school.displayName,
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh linked children',
              );
            }
            if (index < data.children.length + 2) {
              final child = data.children[index - 2];
              return Card(
                child: ListTile(
                  title: Text(child.displayName),
                  subtitle: const Text('View released result'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => select(
                    child,
                    (after: data.sourcePageCursor, page: page),
                  ),
                ),
              );
            }
            return _WorkspacePageEnd(
              page: page,
              empty: data.children.isEmpty
                  ? (page == 1
                        ? 'No active children are linked to your account.'
                        : 'No more linked children were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          },
        ),
      );
}

class _GuardianExamResultView extends StatelessWidget {
  const _GuardianExamResultView({
    required this.school,
    required this.runtime,
    required this.exam,
    required this.child,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final GuardianExamSelection exam;
  final GuardianExamChildSelection child;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<GuardianExamResult, Never>(
        load: (_, cancel) => runtime.directory.guardianExamResult(
          school,
          exam,
          child,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked result could not be verified',
        content: (data, page, first, _) => _List(
          count: 3,
          item: (_, index) => switch (index) {
            0 => _Heading(
              data.examTitle ?? 'Linked examination result',
              switch (data.childName) {
                final name? => '$name · ${school.displayName}',
                null => school.displayName,
              },
            ),
            1 => _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh result',
            ),
            _ => _ReleasedExamDetails(data.result),
          },
        ),
      );
}
