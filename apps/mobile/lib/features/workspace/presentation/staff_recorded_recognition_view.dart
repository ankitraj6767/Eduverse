part of 'workspace_screen.dart';

class _StaffRecordedRecognitionView extends StatefulWidget {
  const _StaffRecordedRecognitionView({
    super.key,
    required this.school,
    required this.student,
    required this.runtime,
  });
  final SchoolMembership school;
  final StaffRecognitionStudent student;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffRecordedRecognitionView> createState() =>
      _StaffRecordedRecognitionViewState();
}

class _StaffRecordedRecognitionViewState
    extends State<_StaffRecordedRecognitionView> {
  StaffRecognitionRecord? _selected;
  ({StaffRecognitionCursor after, int page})? _returnPage;

  bool _back() {
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  String _recognitionDate(DateTime value) =>
      value.toIso8601String().split('T').first;

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final runtime = widget.runtime;
    final school = widget.school;
    final student = widget.student;
    if (!school.canReadStaffRecognition) return const SizedBox.shrink();
    if (selected != null) {
      return _WorkspacePager<StaffRecognitionRecord, Never>(
        key: ObjectKey(selected),
        load: (_, cancel) => runtime.directory.staffRecognitionRecord(
          school,
          selected,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact recognition record could not be verified',
        content: (record, _, refresh, _) {
          final firstReleased = record.firstReleasedOn;
          final items = [
            _Heading(
              record.title,
              '${record.kind.label} · ${record.state.label}',
            ),
            Text('Recorded on: ${_recognitionDate(record.recordedOn)}'),
            Text(
              'Recorded placement: ${record.year} · ${record.classLabel}'
              '${record.section.isEmpty ? '' : ' · Section ${record.section}'}',
            ),
            if (firstReleased != null)
              Text('First released on: ${_recognitionDate(firstReleased)}'),
            const Text('Private staff record. No changes can be made here.'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: refresh,
                child: const Text('Check this exact recognition again'),
              ),
            ),
          ];
          return _List(count: items.length, item: (_, i) => items[i]);
        },
      );
    }
    return _WorkspacePager<StaffRecognitionPage, StaffRecognitionCursor>(
      initialPosition: _returnPage,
      load: (after, cancel) => runtime.directory.staffRecognitionPage(
        school,
        student,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Recorded recognition could not be verified',
      content: (data, page, first, next) => _List(
        count: data.records.length + 3,
        item: (_, i) {
          if (i == 0) {
            return _Heading(
              'Recorded student recognition',
              'Private · Staff only',
            );
          }
          if (i == 1) {
            return _WorkspacePageStart(
              page: page,
              first: () {
                _returnPage = null;
                first();
              },
              label: 'Refresh recorded recognition',
            );
          }
          if (i == data.records.length + 2) {
            final cursor = data.next;
            return _WorkspacePageEnd(
              page: page,
              empty: data.records.isEmpty
                  ? 'No recognition is listed for this student on this page.'
                  : null,
              onNext: cursor == null
                  ? null
                  : () {
                      _returnPage = (after: cursor, page: page + 1);
                      next(cursor);
                    },
            );
          }
          final record = data.records[i - 2];
          return Card(
            child: ListTile(
              title: Text(record.title),
              subtitle: Text('${record.kind.label} · ${record.state.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _selected = record;
              }),
            ),
          );
        },
      ),
    );
  }
}
