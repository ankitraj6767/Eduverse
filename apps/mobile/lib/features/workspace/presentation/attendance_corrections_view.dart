part of 'workspace_screen.dart';

typedef _AssignedCorrectionTools = ({
  Future<AttendanceCorrectionsPage> Function(
    AttendanceCorrectionDay,
    AttendanceCorrectionCursor?,
    CancelToken,
  )
  list,
  Future<void> Function(
    AttendanceCorrectionMark,
    AttendanceStatus,
    String,
    CancelToken,
  )
  send,
});

class _AttendanceCorrectionsView extends StatelessWidget {
  const _AttendanceCorrectionsView({
    required this.title,
    required this.day,
    required this.tools,
    required this.rosterNames,
    required this.signOut,
    required this.justSent,
  });

  final String title;
  final AttendanceCorrectionDay day;
  final _AssignedCorrectionTools tools;
  final Map<String, String> rosterNames;
  final VoidCallback signOut;
  final bool justSent;

  @override
  Widget build(
    BuildContext context,
  ) => _WorkspacePager<AttendanceCorrectionsPage, AttendanceCorrectionCursor>(
    load: (after, cancel) => tools.list(day, after, cancel),
    signOut: signOut,
    errorTitle: 'Correction requests could not be verified',
    content: (data, page, first, next) => _List(
      count: data.requests.length + 4,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'Attendance correction requests',
            '$title · ${MaterialLocalizations.of(context).formatFullDate(day.date)}',
          );
        }
        if (index == 1) {
          return Semantics(
            liveRegion: justSent,
            child: Text(
              justSent
                  ? 'Request submitted for review. The official attendance mark did not change.'
                  : 'A request changes official attendance only if an authorized reviewer approves it.',
            ),
          );
        }
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh requests',
          );
        }
        if (index == data.requests.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.requests.isEmpty
                ? (page == 1
                      ? 'No correction requests are available for this class and date.'
                      : 'No more correction requests were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final row = data.requests[index - 3];
        final name = row.studentName ?? rosterNames[row.studentId];
        final decision = row.decisionReason;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              spacing: 6,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    name ?? 'Student not in the loaded roster',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text('Status: ${row.state.label}'),
                Text('Recorded when requested: ${row.original.label}'),
                Text('Requested: ${row.requested.label}'),
                Text('Reason: ${row.reason}'),
                if (decision != null) Text('Decision reason: $decision'),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _AttendanceCorrectionForm extends StatefulWidget {
  const _AttendanceCorrectionForm({
    required this.student,
    required this.title,
    required this.day,
    required this.mark,
    required this.session,
    required this.tools,
    required this.onSent,
    required this.onRefresh,
    required this.onReviewRequests,
    super.key,
  });

  final String student;
  final String title;
  final AttendanceCorrectionDay day;
  final AttendanceCorrectionMark mark;
  final WorkspaceSession session;
  final _AssignedCorrectionTools tools;
  final VoidCallback onSent;
  final VoidCallback onRefresh;
  final VoidCallback onReviewRequests;

  @override
  State<_AttendanceCorrectionForm> createState() =>
      _AttendanceCorrectionFormState();
}

class _AttendanceCorrectionFormState extends State<_AttendanceCorrectionForm> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  late final int _generation;
  late final int _epoch;
  AttendanceStatus? _requested;
  AttendanceCorrectionFailureKind? _failure;
  CancelToken? _request;
  bool _locked = false;

  bool get _sameSession =>
      widget.session.phase == SessionPhase.signedIn &&
      widget.session.generation == _generation &&
      widget.session.protectedReadEpoch == _epoch &&
      !widget.session.protectedReadsSuspended;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    _epoch = widget.session.protectedReadEpoch;
    widget.session.addListener(_sessionChanged);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _forget();
      },
    );
  }

  void _sessionChanged() {
    if (!_sameSession) _forget();
  }

  void _forget() {
    _locked = true;
    _request?.cancel();
    _request = null;
    _requested = null;
    _reason.clear();
  }

  @override
  void dispose() {
    _request?.cancel();
    widget.session.removeListener(_sessionChanged);
    _lifecycle.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final requested = _requested;
    if (_locked ||
        !_sameSession ||
        _request != null ||
        requested == null ||
        !(_form.currentState?.validate() ?? false)) {
      return;
    }
    final reason = _reason.text;
    final request = CancelToken();
    bool current() =>
        mounted &&
        !_locked &&
        _sameSession &&
        identical(_request, request) &&
        !request.isCancelled;
    FocusScope.of(context).unfocus();
    _reason.clear();
    setState(() {
      _request = request;
      _failure = null;
    });
    try {
      await widget.tools.send(widget.mark, requested, reason, request);
      if (!current()) return;
      widget.onSent();
    } on AttendanceCorrectionFailure catch (error) {
      if (!current()) return;
      setState(() {
        _request = null;
        _failure = error.kind;
        if (error.kind != AttendanceCorrectionFailureKind.invalidInput) {
          _requested = null;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_locked || _request != null) return const _Busy();
    final failure = _failure;
    if (failure == AttendanceCorrectionFailureKind.forbidden ||
        failure == AttendanceCorrectionFailureKind.signInRequired) {
      final error = DirectoryFailure(
        failure == AttendanceCorrectionFailureKind.forbidden
            ? DirectoryFailureKind.forbidden
            : DirectoryFailureKind.signInRequired,
      );
      return _ErrorNotice(
        error,
        retry: widget.onRefresh,
        signOut: widget.session.signOut,
      );
    }
    if (failure == AttendanceCorrectionFailureKind.stale) {
      return _Notice(
        'Correction not submitted',
        'The recorded mark changed, or a correction is already pending. Refresh official marks before trying again.',
        actions: [('Refresh official marks', widget.onRefresh)],
      );
    }
    if (failure == AttendanceCorrectionFailureKind.unconfirmed) {
      return _Notice(
        'Request could not be confirmed',
        'Check correction requests before submitting again. Nothing will be sent automatically.',
        actions: [('Review correction requests', widget.onReviewRequests)],
      );
    }
    final date = MaterialLocalizations.of(
      context,
    ).formatFullDate(widget.day.date);
    return _List(
      count: 2,
      item: (_, index) => index == 0
          ? _Heading('Request attendance correction', '${widget.title} · $date')
          : Form(
              key: _form,
              child: Column(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.student),
                  Text('Official attendance: ${widget.mark.status.label}'),
                  const Text(
                    'This request leaves official attendance unchanged unless an authorized reviewer approves it.',
                  ),
                  DropdownButtonFormField<AttendanceStatus>(
                    initialValue: _requested,
                    decoration: const InputDecoration(
                      labelText: 'Requested attendance',
                    ),
                    items: [
                      for (final status in AttendanceStatus.values)
                        if (status != widget.mark.status)
                          DropdownMenuItem(
                            value: status,
                            child: Text(status.label),
                          ),
                    ],
                    onChanged: (status) => setState(() => _requested = status),
                  ),
                  TextFormField(
                    controller: _reason,
                    maxLength: 400,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    autofillHints: null,
                    decoration: const InputDecoration(
                      labelText: 'Reason for the request',
                      helperText:
                          'Use plain text and include only what the reviewer needs.',
                    ),
                    validator: (text) =>
                        validAttendanceCorrectionReason(text ?? '')
                        ? null
                        : 'Enter a single-line reason of up to 400 characters.',
                  ),
                  if (failure == AttendanceCorrectionFailureKind.invalidInput)
                    Semantics(
                      liveRegion: true,
                      child: const Text(
                        'The school did not accept the reason. Check the text and try again.',
                      ),
                    ),
                  FilledButton(
                    onPressed: _requested == null ? null : _submit,
                    child: const Text('Submit correction request'),
                  ),
                ],
              ),
            ),
    );
  }
}
