part of 'workspace_screen.dart';

class _ReviewedAdmissionGuardianInvitationView extends StatefulWidget {
  const _ReviewedAdmissionGuardianInvitationView({required super.key, required this.school,
    required this.runtime, required this.enrollment, required this.current});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ConfirmedAdmissionEnrollment enrollment;
  final bool Function() current;
  @override
  State<_ReviewedAdmissionGuardianInvitationView> createState() => _ReviewedAdmissionGuardianInvitationViewState();
}

class _ReviewedAdmissionGuardianInvitationViewState extends State<_ReviewedAdmissionGuardianInvitationView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _enrollment = widget.enrollment;
  WorkspaceSession get _session => _runtime.session;
  late final _generation = _session.generation, _epoch = _session.protectedReadEpoch;
  final _input = TextEditingController();
  final _lifetime = CancelToken();
  AccessLease? _lease;
  VoidCallback? _unregister;
  ReviewedAdmissionGuardianInvitation? _review;
  CancelToken? _confirm;
  Timer? _expiry;
  MemberInvitationOutcome? _outcome;
  bool _closed = false, _possible = false, _invalid = false, _ack = false, _opening = false;
  bool get _scope => mounted && !_closed && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && identical(widget.enrollment, _enrollment) && widget.current() && _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch &&
      _runtime.directory.canOpenAdmissionGuardianInvitation(_school, _enrollment) &&
      (_lease == null || _session.isCurrentBearer(_lease!)) &&
      (_review == null || _review!.isCurrent);

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
  }

  void _retire() {
    if (_closed) {
      return;
    }
    _possible = _review?.mayHaveSent == true;
    _closed = true;
    _review?.forget();
    _review = null;
    _lifetime.cancel();
    _confirm?.cancel();
    _confirm = null;
    _lease = null;
    _unregister?.call();
    _unregister = null;
    _expiry?.cancel();
    _expiry = null;
    _input.clear();
    _ack = false;
    _invalid = false;
    _outcome = null;
  }

  void _changed() {
    if (!_scope && !_closed) {
      setState(_retire);
    }
  }

  @override
  void didUpdateWidget(covariant _ReviewedAdmissionGuardianInvitationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_scope) {
      _retire();
    }
  }

  @override
  void dispose() {
    _retire();
    _session.removeListener(_changed);
    _input.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (!_scope || _opening || _review != null) {
      return;
    }
    setState(() => _opening = true);
    _expiry = Timer.periodic(const Duration(milliseconds: 250), (_) => _changed());
    try {
      final lease = await _session.access();
      if (!_scope || !_session.isCurrentBearer(lease)) {
        throw StateError('Unavailable');
      }
      _lease = lease;
      _unregister = _session.registerAccessCleanup(lease, () {
        if (!_closed && mounted) {
          _retire();
          unawaited(Future<void>.microtask(() {
            if (mounted && _closed) {
              setState(() {});
            }
          }));
        }
      });
      final review = await _runtime.directory.openAdmissionGuardianInvitation(_school, _enrollment, lease, lifetime: _lifetime);
      if (!_scope) {
        review.forget();
        return;
      }
      setState(() { _review = review; _opening = false; });
    } catch (_) {
      if (mounted && !_closed) {
        setState(_retire);
      }
    }
  }

  void _prepare() {
    if (!_scope || _review == null || _outcome != null || _confirm != null) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalid = !_review!.reviewEmail(_input.text);
      _ack = false;
      if (!_invalid) {
        _input.clear();
      }
    });
  }

  Future<void> _send() async {
    final review = _review;
    if (!_scope || review == null || !_ack || review.reviewedEmail == null ||
        _confirm != null || _outcome != null) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _ack = false;
      _confirm = request;
    });
    final outcome = await _runtime.directory.confirmAdmissionGuardianInvitation(
      _school, _enrollment, review, confirmed: true, cancel: request);
    if (!mounted || _closed || !identical(_confirm, request)) {
      return;
    }
    if (!_scope) {
      setState(_retire);
      return;
    }
    setState(() {
      _confirm = null;
      _outcome = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_scope) {
      _retire();
    }
    final review = _review;
    final snapshot = review?.snapshot;
    if (snapshot != null && !snapshot.current) {
      _retire();
    }
    final code = _closed ? null : snapshot?.code;
    final expiry = _closed ? null : snapshot?.expires;
    final email = _closed ? null : snapshot?.email;
    final busy = _confirm != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
      const Text('Guardian invitation for this recorded enrollment'),
      if (_closed) ...[
        Text(_possible
          ? 'An invitation was issued or may have been recorded. Do not resend. The code cannot be recovered here.'
          : 'Invitation view closed. No code is available here. Recheck enrollment for a fresh review.'),
      ] else if (review == null) ...[
        if (_opening) const Text('Checking exact recorded enrollment and current guardian invitation authority…')
        else FilledButton(onPressed: _open, child: const Text('Review guardian invitation for this enrolled learner')),
      ] else ...[
        const Text('Independently verify the intended guardian and exact account email before issuing an invitation. This operation does not establish custody or verify identity. No email is sent or relationship created here.'),
        if (email == null && !busy && _outcome == null) ...[
          TextField(controller: _input, maxLength: 254, keyboardType: TextInputType.emailAddress,
            autocorrect: false, enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Recipient verified-account email'),
            onChanged: (_) => setState(() => _invalid = false)),
          if (_invalid) const Text('Enter a valid email address.'),
          FilledButton(onPressed: _prepare, child: const Text('Review exact recipient')),
        ],
        if (email != null && !busy && _outcome == null) ...[
          Text('Reviewed recipient: $email'),
          CheckboxListTile(value: _ack,
            title: const Text('I independently checked the guardian and exact account email and understand that this creates one invitation'),
            onChanged: (value) => setState(() => _ack = value ?? false)),
          OutlinedButton(onPressed: () => setState(() {
            review.discardEmail();
            _ack = false;
          }), child: const Text('Discard recipient review')),
          FilledButton(onPressed: _ack ? _send : null, child: const Text('Confirm one guardian invitation')),
        ],
        if (busy) const Text('Checking and issuing the reviewed invitation…'),
        if (_outcome == MemberInvitationOutcome.issued && code != null && expiry != null) ...[
          const Text('One-time invitation code. It is shown only in this current view. It cannot be recovered here after leaving.'),
          Text(code),
          Text('Expires: ${expiry.toUtc().toIso8601String()}'),
          const Text('No email was sent. Share privately only with the reviewed recipient. The learner relationship is not established until verified redemption.'),
        ],
        if (_outcome == MemberInvitationOutcome.notSent)
          const Text('The invitation was not sent. No code is available.'),
        if (_outcome == MemberInvitationOutcome.uncertain)
          const Text('Invitation could not be confirmed. Do not resend. The code cannot be recovered here.'),
      ],
      if (!_closed && (_opening || review != null))
        OutlinedButton(onPressed: () => setState(_retire), child: const Text('Close guardian invitation review')),
    ]);
  }
}
