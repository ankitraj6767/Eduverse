part of 'workspace_screen.dart';

typedef _ReviewedAttendanceTools = ({
  Future<ReviewedAttendanceAccess?> Function(DateTime, CancelToken) discover,
  _ReviewedBatchActions Function(ReviewedAttendanceAccess) forAccess,
  Future<AttendancePage> Function(
    DateTime,
    ReviewedAttendanceReceipt,
    CancelToken,
  )
  official,
});

typedef _ReviewedBatchActions = ({
  Future<AttendanceBatchSheet> Function(
    DateTime,
    AttendanceBatchCursor?,
    CancelToken,
  )
  load,
  Future<ReviewedAttendanceReceipt> Function(
    AttendanceBatchSheet,
    Map<AttendanceBatchLearner, AttendanceStatus>,
    CancelToken,
    VoidCallback,
  )
  save,
  Future<ReviewedAttendanceReceipt?> Function(
    PendingReviewedAttendance,
    CancelToken,
  )
  verify,
});

/// Discovery occurs only on this deliberate action. The ordinary legacy
/// attendance option is a separate route, never a fallback for this flow.
class _ReviewedAttendanceEntry extends StatefulWidget {
  const _ReviewedAttendanceEntry({
    required this.session,
    required this.discover,
    required this.open,
    super.key,
  });

  final WorkspaceSession session;
  final Future<ReviewedAttendanceAccess?> Function(CancelToken) discover;
  final ValueChanged<ReviewedAttendanceAccess> open;

  @override
  State<_ReviewedAttendanceEntry> createState() =>
      _ReviewedAttendanceEntryState();
}

class _ReviewedAttendanceEntryState extends State<_ReviewedAttendanceEntry> {
  ReviewedAttendanceAccess? _allowed;
  CancelToken? _request;
  String? _message;

  Future<void> _check() async {
    if (_request != null) return;
    final request = CancelToken();
    final account = widget.session.generation;
    final epoch = widget.session.protectedReadEpoch;
    bool current() =>
        mounted &&
        identical(_request, request) &&
        !request.isCancelled &&
        widget.session.generation == account &&
        widget.session.protectedReadEpoch == epoch &&
        !widget.session.protectedReadsSuspended;
    setState(() {
      _request = request;
      _allowed = null;
      _message = null;
    });
    try {
      final access = await widget.discover(request);
      if (!current()) return;
      setState(() {
        _request = null;
        _allowed = access;
        if (access == null) {
          _message = 'Receipt mode is not available for this class and date.';
        }
      });
    } catch (_) {
      if (!current()) return;
      setState(() {
        _request = null;
        _message =
            'Receipt mode could not be verified for this class and date.';
      });
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    _allowed = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final access = _allowed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        if (access == null)
          OutlinedButton(
            onPressed: _request == null ? _check : null,
            child: Text(
              _request == null
                  ? 'Check receipt mode availability'
                  : 'Checking receipt mode',
            ),
          )
        else
          OutlinedButton(
            onPressed: () => widget.open(access),
            child: const Text('Mark attendance with receipt'),
          ),
        if (_message case final message?)
          Semantics(liveRegion: true, child: Text(message)),
      ],
    );
  }
}
