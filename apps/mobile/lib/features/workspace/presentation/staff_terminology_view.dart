part of 'workspace_screen.dart';

class _AcademicTerminologyView extends StatefulWidget {
  const _AcademicTerminologyView({
    super.key,
    required this.school,
    required this.runtime,
    required this.content,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final Widget Function(StaffAcademicLabels) content;

  @override
  State<_AcademicTerminologyView> createState() =>
      _AcademicTerminologyViewState();
}

class _AcademicTerminologyViewState extends State<_AcademicTerminologyView> {
  late Future<StaffAcademicLabels> _labels;
  CancelToken? _request;
  late int _generation;
  late int _epoch;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(_AcademicTerminologyView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.runtime, oldWidget.runtime) ||
        !identical(widget.school, oldWidget.school) ||
        !_currentEpoch) {
      _open();
    }
  }

  bool get _currentEpoch =>
      _generation == widget.runtime.session.generation &&
      _epoch == widget.runtime.session.protectedReadEpoch;

  void _open() {
    _request?.cancel();
    final session = widget.runtime.session;
    _generation = session.generation;
    _epoch = session.protectedReadEpoch;
    final request = _request = CancelToken();
    _labels = widget.runtime.directory.staffAcademicLabels(
      widget.school,
      cancel: request,
    );
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _labels,
    builder: (_, snapshot) {
      final labels =
          _currentEpoch &&
              widget.school.canReadStaffTerminology &&
              snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      return widget.content(labels ?? StaffAcademicLabels.builtIn);
    },
  );
}
