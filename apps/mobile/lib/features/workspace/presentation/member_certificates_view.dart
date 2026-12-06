part of 'workspace_screen.dart';

typedef _CertificateReturn = ({MemberCertificateCursor? after, int page});

class _CertificateEntryView extends StatelessWidget {
  const _CertificateEntryView({
    required this.school,
    required this.runtime,
    required this.open,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(MemberCertificateAccess, {required bool guardian}) open;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<MemberCertificateAccess, Never>(
    load: (_, cancel) =>
        runtime.directory.certificateAccess(school, cancel: cancel),
    signOut: runtime.session.signOut,
    errorTitle: 'Certificate access could not be verified',
    content: (access, _, _, _) => _List(
      count: 3,
      item: (_, index) => switch (index) {
        0 => _Heading(
          'School certificates',
          '${school.displayName} · Released records',
        ),
        1 => Card(
          child: ListTile(
            title: const Text('My certificates'),
            subtitle: const Text(
              'See Bonafide records shared with your verified student account.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(access, guardian: false),
          ),
        ),
        _ => Card(
          child: ListTile(
            title: const Text('Linked child’s certificates'),
            subtitle: const Text('Choose a child linked to your account.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(access, guardian: true),
          ),
        ),
      },
    ),
  );
}

class _CertificateChildrenView extends StatelessWidget {
  const _CertificateChildrenView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.select,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberCertificateAccess access;
  final ValueChanged<CertificateChild> select;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<CertificateChildrenPage, CertificateChildCursor>(
        load: (after, cancel) => runtime.directory.certificateChildren(
          school,
          access,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Linked certificate access could not be verified',
        content: (data, page, first, next) => _List(
          count: data.children.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Choose a linked child',
                '${school.displayName} · School certificates',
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
                subtitle: const Text('View released certificate records'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => select(child),
              ),
            );
          },
        ),
      );
}

class _MemberCertificatesView extends StatelessWidget {
  const _MemberCertificatesView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    required this.select,
    this.returnPage,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberCertificateAccess access;
  final CertificateChild? child;
  final void Function(ReleasedBonafide, _CertificateReturn) select;
  final _CertificateReturn? returnPage;

  @override
  Widget build(BuildContext context) =>
      _WorkspacePager<MemberCertificatesPage, MemberCertificateCursor>(
        load: (after, cancel) => runtime.directory.memberCertificates(
          school,
          access,
          child: child,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'School certificates could not be loaded',
        initialPosition: switch (returnPage) {
          (after: final after?, page: final page) => (after: after, page: page),
          _ => null,
        },
        content: (data, page, first, next) => _List(
          count: data.certificates.length + 3,
          item: (context, index) {
            if (index == 0) {
              final name = data.verifiedChildName;
              return _Heading(
                'Released certificates',
                name == null
                    ? school.displayName
                    : '${school.displayName} · $name',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh certificates',
              );
            }
            if (index == data.certificates.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.certificates.isEmpty
                    ? (page == 1
                          ? 'No released certificates are available.'
                          : 'No more released certificates were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final item = data.certificates[index - 2];
            final issued = MaterialLocalizations.of(
              context,
            ).formatFullDate(item.issuedOn);
            return Card(
              child: ListTile(
                title: Text('Bonafide · ${item.reference}'),
                subtitle: Text('Issued: $issued (school date)'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    select(item, (after: data.sourcePageCursor, page: page)),
              ),
            );
          },
        ),
      );
}

class _MemberCertificateDetailView extends StatelessWidget {
  const _MemberCertificateDetailView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    required this.selected,
    required this.backToList,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberCertificateAccess access;
  final CertificateChild? child;
  final ReleasedBonafide selected;
  final VoidCallback backToList;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<({ReleasedBonafide? record}), Never>(
    load: (_, cancel) async {
      try {
        final record = await runtime.directory.memberCertificateDetail(
          school,
          access,
          selected,
          child: child,
          cancel: cancel,
        );
        return (record: record);
      } on DirectoryFailure catch (error) {
        if (error.kind == DirectoryFailureKind.signInRequired) rethrow;
        return (record: null);
      }
    },
    signOut: runtime.session.signOut,
    errorTitle: 'Certificate details could not be loaded',
    content: (result, page, first, _) {
      final record = result.record;
      if (record == null) {
        return Semantics(
          liveRegion: true,
          child: _Notice(
            'Certificate details could not be verified',
            'Retry the same record or return to the released certificates.',
            actions: [
              ('Retry this certificate', first),
              ('Back to released certificates', backToList),
            ],
          ),
        );
      }
      return _List(
        count: 4,
        item: (context, index) {
          if (index == 0) {
            return _Heading('Bonafide certificate details', record.schoolLabel);
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh certificate details',
            );
          }
          if (index == 2) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: backToList,
                child: const Text('Back to released certificates'),
              ),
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
                  Text('Reference: ${record.reference}'),
                  Text('Student: ${record.studentLabel}'),
                  Text('Academic year: ${record.academicYearLabel}'),
                  Text(
                    'Class: ${record.classLabel} · Section ${record.section}',
                  ),
                  Text(
                    'Placement captured: ${format(record.capturedOn)} (school date)',
                  ),
                  Text('Issued: ${format(record.issuedOn)} (school date)'),
                  const Text(
                    'Read-only record. This screen is not a signed certificate.',
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
