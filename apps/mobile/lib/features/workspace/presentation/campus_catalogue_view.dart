part of 'workspace_screen.dart';

class _CampusCatalogueView extends StatefulWidget {
  const _CampusCatalogueView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_CampusCatalogueView> createState() => _CampusCatalogueViewState();
}

class _CampusCatalogueViewState extends State<_CampusCatalogueView> {
  CampusCatalogueRecord? _selected;
  CampusCatalogueRecord? _verifiedDetail;

  static const _scopeNote =
      'These are catalogue records only. Viewing a record does not change the active school or grant access to a campus.';

  bool _back() {
    if (_selected == null) return false;
    setState(() {
      _selected = null;
      _verifiedDetail = null;
    });
    return true;
  }

  @override
  void dispose() {
    _selected = null;
    _verifiedDetail = null;
    super.dispose();
  }

  String _state(CampusCatalogueRecord record) =>
      record.retired ? 'Catalogue status: Retired' : 'Catalogue status: Active';

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selected;
    if (selected != null) {
      return _WorkspacePager<CampusCatalogueRecord, Never>(
        load: (_, cancel) async {
          final record = await runtime.directory.exactCampusCatalogueRecord(
            school,
            _verifiedDetail ?? selected,
            cancel: cancel,
          );
          // Keep the accepted baseline only on the current detail screen.
          // A failed refresh must not revive an older list revision.
          if (mounted &&
              !cancel.isCancelled &&
              identical(_selected, selected) &&
              identical(widget.school, school) &&
              identical(widget.runtime, runtime)) {
            _verifiedDetail = record;
          }
          return record;
        },
        signOut: runtime.session.signOut,
        errorTitle: 'The exact campus record could not be verified',
        content: (record, _, refresh, _) => _List(
          count: 5,
          item: (_, index) => switch (index) {
            0 => _Heading('Campus catalogue record', record.label),
            1 => Text('Catalogue code: ${record.code}'),
            2 => Text(_state(record)),
            3 => const Text(_scopeNote),
            _ => Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: refresh,
                child: const Text('Refresh exact campus record'),
              ),
            ),
          },
        ),
      );
    }
    return _WorkspacePager<CampusCataloguePage, CampusCatalogueCursor>(
      load: (after, cancel) => runtime.directory.campusCatalogue(
        school,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'The campus catalogue could not be verified',
      content: (data, page, first, next) => _List(
        count: data.records.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading('Campus catalogue', school.displayName);
          }
          if (index == 1) return const Text(_scopeNote);
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh campus catalogue',
            );
          }
          if (index == data.records.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.records.isEmpty
                  ? (page == 1
                        ? 'No campus records are listed.'
                        : 'No more campus records are listed.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final record = data.records[index - 3];
          return Card(
            child: ListTile(
              title: Text(record.label),
              subtitle: Text('${record.code} · ${_state(record)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _selected = record;
                _verifiedDetail = null;
              }),
            ),
          );
        },
      ),
    );
  }
}
