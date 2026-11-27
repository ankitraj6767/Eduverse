part of 'workspace_screen.dart';

class _KnownStudentGraduationView extends StatefulWidget {
  const _KnownStudentGraduationView({
    super.key,
    required this.school,
    required this.student,
    required this.runtime,
  });

  final SchoolMembership school;
  final StudentPlacementLink student;
  final WorkspaceRuntime runtime;

  @override
  State<_KnownStudentGraduationView> createState() =>
      _KnownStudentGraduationViewState();
}

class _KnownStudentGraduationViewState
    extends State<_KnownStudentGraduationView> {
  final _cancel = CancelToken();
  late final Future<(StudentGraduationRecord?, Object?)> _projection;

  @override
  void initState() {
    super.initState();
    _projection =
        Future<StudentGraduationRecord?>.sync(
          () => widget.runtime.directory.graduationForKnownStudent(
            widget.school,
            widget.student,
            cancel: _cancel,
          ),
        ).then<(StudentGraduationRecord?, Object?)>(
          (value) => (value, null),
          onError: (Object error, StackTrace _) => (null, error),
        );
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _projection,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const _Busy();
      }
      final (record, error) = snapshot.requireData;
      if (error != null) {
        final kind = error is DirectoryFailure ? error.kind : null;
        return Semantics(
          liveRegion: true,
          child: switch (kind) {
            DirectoryFailureKind.signInRequired => _Notice(
              'Your session is no longer accepted',
              'Sign out before reviewing any private school records.',
              actions: [('Sign out', widget.runtime.session.signOut)],
            ),
            DirectoryFailureKind.forbidden => const _Notice(
              'Graduation record access is unavailable',
              'Access could not be verified for this school and selection.',
            ),
            _ => const _Notice(
              'Graduation record could not be loaded',
              'Go back to the selected student to leave this view.',
            ),
          },
        );
      }
      final released = record?.releasedOn;
      final format = MaterialLocalizations.of(context).formatFullDate;
      return _List(
        count: record == null ? 3 : 7,
        item: (_, index) => switch (index) {
          0 => _Heading('Graduation record', widget.school.displayName),
          1 => const Text(
            'Historical record only. It does not change enrollment, placements or attendance and is not a credential.',
          ),
          2 => Semantics(
            liveRegion: true,
            child: Text(
              record == null
                  ? 'No current graduation record is available.'
                  : record.released
                  ? 'Released record'
                  : 'Draft record · Not released',
            ),
          ),
          3 => Text('Recorded academic year: ${record!.academicYearLabel}'),
          4 => Text(
            record!.section.trim().isEmpty
                ? 'Recorded class: ${record.classLabel}'
                : 'Recorded class: ${record.classLabel} · Section ${record.section}',
          ),
          5 => Text('Drafted on: ${format(record!.draftedOn)} (school date)'),
          _ =>
            released == null
                ? const SizedBox.shrink()
                : Text('Released on: ${format(released)} (school date)'),
        },
      );
    },
  );
}
