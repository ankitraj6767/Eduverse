part of 'workspace_screen.dart';

class _StudentRecognitionView extends StatefulWidget {
  const _StudentRecognitionView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StudentRecognitionView> createState() =>
      _StudentRecognitionViewState();
}

class _StudentRecognitionViewState extends State<_StudentRecognitionView> {
  ({MemberRecognitionAccess access, bool guardian})? _audience;
  RecognitionChild? _child;
  ReleasedHonour? _selected;

  bool _back() {
    if (_selected != null) {
      setState(() => _selected = null);
    } else if (_child != null) {
      setState(() => _child = null);
    } else if (_audience != null) {
      setState(() => _audience = null);
    } else {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final audience = _audience;
    final child = _child;
    final selected = _selected;
    if (audience == null) {
      return _WorkspacePager<MemberRecognitionAccess, Never>(
        load: (_, cancel) =>
            runtime.directory.recognitionAccess(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Recognition access could not be verified',
        content: (access, page, first, _) {
          final items = <Widget>[
            _Heading('Student recognition', '${school.displayName} · Private'),
            _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh recognition access',
            ),
            if (access.canReadSelf)
              Card(
                child: ListTile(
                  title: const Text('My recognition'),
                  subtitle: const Text(
                    'Read positive recognition released to your verified student account.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(
                    () => _audience = (access: access, guardian: false),
                  ),
                ),
              ),
            if (access.canReadLinkedChildren)
              Card(
                child: ListTile(
                  title: const Text('Linked child’s recognition'),
                  subtitle: const Text(
                    'Choose a child linked to your account.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(
                    () => _audience = (access: access, guardian: true),
                  ),
                ),
              ),
            if (!access.canReadSelf && !access.canReadLinkedChildren)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Recognition is not available to this account.'),
              ),
          ];
          return _List(count: items.length, item: (_, index) => items[index]);
        },
      );
    }
    if (audience.guardian && child == null) {
      return _RecognitionChildrenView(
        school: school,
        runtime: runtime,
        access: audience.access,
        select: (child) => setState(() => _child = child),
      );
    }
    if (selected != null) {
      return _RecognitionDetailView(
        school: school,
        runtime: runtime,
        access: audience.access,
        child: child,
        selected: selected,
      );
    }
    return _RecognitionListView(
      school: school,
      runtime: runtime,
      access: audience.access,
      child: child,
      select: (record) => setState(() => _selected = record),
    );
  }
}

class _RecognitionChildrenView extends StatelessWidget {
  const _RecognitionChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberRecognitionAccess access;
  final ValueChanged<RecognitionChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<RecognitionChildrenPage, RecognitionChildCursor>(
        load: (after, cancel) => runtime.directory.recognitionChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked recognition access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · Student recognition',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh linked children',
              );
            }
            if (index == data.children.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.children.isEmpty
                    ? (page == 1
                          ? 'No active children are linked to your account.'
                          : 'No more linked children were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final child = data.children[index - 2];
            return Card(
              child: ListTile(
                title: Text(child.displayName),
                subtitle: const Text('Read released recognition'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _RecognitionListView extends StatelessWidget {
  const _RecognitionListView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberRecognitionAccess access;
  final RecognitionChild? child;
  final ValueChanged<ReleasedHonour> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<MemberRecognitionPage, MemberRecognitionCursor>(
        load: (after, cancel) => runtime.directory.memberRecognition(
          school,
          access,
          child: child,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Released recognition could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.honours.length + 3,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                'Released recognition',
                child == null
                    ? school.displayName
                    : '${school.displayName} · Linked child',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh recognition',
              );
            }
            if (index == data.honours.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.honours.isEmpty
                    ? (page == 1
                          ? 'No released recognition is available.'
                          : 'No more released recognition was found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final item = data.honours[index - 2];
            final released = MaterialLocalizations.of(
              context,
            ).formatFullDate(item.releasedOn);
            return Card(
              child: ListTile(
                title: Text(item.title),
                subtitle: Text('${item.kind.label} · Released $released'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(item),
              ),
            );
          },
        ),
      );
}

class _RecognitionDetailView extends StatelessWidget {
  const _RecognitionDetailView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    required this.selected,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberRecognitionAccess access;
  final RecognitionChild? child;
  final ReleasedHonour selected;

  @override
  Widget build(BuildContext context) => _WorkspacePager<ReleasedHonour, Never>(
    load: (_, cancel) => runtime.directory.memberRecognitionDetail(
      school,
      access,
      selected,
      child: child,
      cancel: cancel,
    ),
    signOut: runtime.session.signOut,
    errorTitle: 'Recognition details could not be loaded',
    content: (record, page, first, _) => _List(
      count: 3,
      item: (context, index) {
        if (index == 0) {
          return _Heading('Recognition details', school.displayName);
        }
        if (index == 1) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh recognition details',
          );
        }
        final format = MaterialLocalizations.of(context).formatFullDate;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    record.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Text('Category: ${record.kind.label}'),
                Text('Recorded: ${format(record.recordedOn)} (school date)'),
                Text('Released: ${format(record.releasedOn)} (school date)'),
              ],
            ),
          ),
        );
      },
    ),
  );
}
