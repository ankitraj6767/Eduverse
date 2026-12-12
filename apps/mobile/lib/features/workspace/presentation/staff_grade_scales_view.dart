part of 'workspace_screen.dart';

class _StaffGradeScalesView extends StatefulWidget {
  const _StaffGradeScalesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffGradeScalesView> createState() => _StaffGradeScalesViewState();
}

class _StaffGradeScalesViewState extends State<_StaffGradeScalesView> {
  StaffGradeScale? _selection;

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selection;
    if (selected == null) {
      return _WorkspacePager<StaffGradeScalesPage, StaffGradeScalesCursor>(
        load: (after, cancel) => runtime.directory.staffGradeScales(
          school,
          after: after,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Exam grading scales could not be loaded',
        content: (data, page, first, next) => _List(
          count: data.rows.length + 3,
          item: (_, index) {
            if (index == 0) {
              return _Heading(
                'Exam grading scales',
                '${school.displayName} · Latest configured versions · Read only',
              );
            }
            if (index == 1) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh grading scales',
              );
            }
            if (index == data.rows.length + 2) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.rows.isEmpty
                    ? (page == 1
                          ? 'No grading scales were found.'
                          : 'No more grading scales were found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final row = data.rows[index - 2];
            return Card(
              child: ListTile(
                title: Text(row.label),
                subtitle: Text('Version ${row.version}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _selection = row),
              ),
            );
          },
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: () => setState(() => _selection = null),
            child: const Text('Back to grading scales'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<List<StaffGradeBand>, Never>(
            load: (_, cancel) => runtime.directory.staffGradeScaleBands(
              school,
              selected,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Grading thresholds could not be loaded',
            content: (bands, page, first, _) => _List(
              count: bands.length + 3,
              item: (_, index) {
                if (index == 0) {
                  return _Heading(
                    selected.label,
                    'Version ${selected.version} · Read only\n'
                    'These are grading thresholds, not student results.',
                  );
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh thresholds',
                  );
                }
                if (index == 2) {
                  return _StaffGradeExample(
                    // Any refreshed list has a new proof identity, even if its
                    // values are unchanged or its load finishes in one frame.
                    key: ObjectKey(bands),
                    bands: bands,
                  );
                }
                final band = bands[index - 3];
                return Card(
                  child: ListTile(
                    title: Text(band.label),
                    subtitle: Text('Minimum: ${band.minimumPercent}'),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _StaffGradeExample extends StatefulWidget {
  const _StaffGradeExample({required this.bands, super.key});

  final List<StaffGradeBand> bands;

  @override
  State<_StaffGradeExample> createState() => _StaffGradeExampleState();
}

class _StaffGradeExampleState extends State<_StaffGradeExample> {
  final _earned = TextEditingController();
  final _maximum = TextEditingController();
  bool _open = false;
  bool _invalid = false;
  StaffGradeBand? _matched;

  @override
  void dispose() {
    _earned.dispose();
    _maximum.dispose();
    super.dispose();
  }

  void _clear() {
    if (_matched == null && !_invalid) return;
    setState(() {
      _matched = null;
      _invalid = false;
    });
  }

  void _check() {
    final matched = previewStaffGradeBand(
      widget.bands,
      _earned.text,
      _maximum.text,
    );
    setState(() {
      _invalid = matched == null;
      _matched = matched;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: () => setState(() => _open = true),
          child: const Text('Preview an example grade'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            const Text(
              'Example only for this scale version. Not an official result or '
              'a student record. Nothing is saved or sent.',
            ),
            TextField(
              controller: _earned,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Example points earned',
              ),
              onChanged: (_) => _clear(),
            ),
            TextField(
              controller: _maximum,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Example maximum points',
              ),
              onChanged: (_) => _clear(),
            ),
            FilledButton(
              onPressed: _check,
              child: const Text('Check example grade'),
            ),
            if (_invalid)
              Semantics(
                liveRegion: true,
                child: const Text(
                  'Enter 0 to 999999.99 with up to two decimal places. '
                  'Maximum points must be positive and at least the points earned.',
                ),
              ),
            if (_matched case final matched?)
              Semantics(
                liveRegion: true,
                child: Text('Example grade: ${matched.label}'),
              ),
          ],
        ),
      ),
    );
  }
}
