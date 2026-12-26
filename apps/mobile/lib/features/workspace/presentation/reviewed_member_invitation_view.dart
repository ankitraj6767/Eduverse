part of 'workspace_screen.dart';

class _ReviewedMemberInvitationView extends StatefulWidget {
  const _ReviewedMemberInvitationView({required super.key, required this.school,
    required this.runtime, required this.onClose});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback onClose;
  @override
  State<_ReviewedMemberInvitationView> createState() => _ReviewedMemberInvitationViewState();
}

class _ReviewedMemberInvitationViewState extends State<_ReviewedMemberInvitationView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  WorkspaceSession get _session => _runtime.session;
  late final _generation = _session.generation, _epoch = _session.protectedReadEpoch;
  final _input = TextEditingController();
  final _lifetime = CancelToken();
  AccessLease? _lease;
  VoidCallback? _unregister;
  ReviewedMemberInvitation? _review;
  CancelToken? _confirm;
  Timer? _expiry;
  MemberInvitationOutcome? _outcome;
  bool _closed = false, _possible = false, _invalid = false, _ack = false;
  bool get _scope => mounted && !_closed && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch &&
      _runtime.directory.canIssueOrdinaryMemberInvitation(_school) &&
      (_lease == null || _session.isCurrentBearer(_lease!)) &&
      (_review == null || _review!.isCurrent);

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    _expiry = Timer.periodic(const Duration(seconds: 1), (_) => _changed());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closed) {
        unawaited(_open());
      }
    });
  }

  void _retire() {
    if (_closed) {
      return;
    }
    _possible = _review?.mayHaveSent == true && _outcome != MemberInvitationOutcome.issued;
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
  void didUpdateWidget(covariant _ReviewedMemberInvitationView oldWidget) {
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
    try {
      final lease = await _session.access();
      if (!_scope || !_session.isCurrentBearer(lease)) {
        throw StateError('Unavailable');
      }
      _lease = lease;
      _unregister = _session.registerAccessCleanup(lease, () {
        if (!_closed && mounted) {
          setState(_retire);
        }
      });
      final review = await _runtime.directory.openMemberInvitation(_school, lease, lifetime: _lifetime);
      if (!_scope) {
        review.forget();
        return;
      }
      setState(() => _review = review);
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
    final outcome = await _runtime.directory.confirmMemberInvitation(
      _school, review, confirmed: true, cancel: request);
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
    final code = review?.invitationCode;
    final expiry = review?.codeExpiresAt;
    final email = review?.reviewedEmail;
    final busy = _confirm != null;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('New ordinary member invitation'),
      if (_closed) ...[
        Text(_possible
          ? 'Invitation could not be confirmed. Do not resend. The code cannot be recovered here.'
          : 'Invitation view closed. Open a fresh view to check authority.'),
      ] else if (review == null) ...[
        const Text('Checking current invitation authority…'),
      ] else ...[
        const Text('Enter the recipient’s verified-account email. This app does not verify their email. No email is sent or role assigned.'),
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
            title: const Text('I checked the exact email and understand that this creates one invitation'),
            onChanged: (value) => setState(() => _ack = value ?? false)),
          OutlinedButton(onPressed: () => setState(() {
            review.discardEmail();
            _ack = false;
          }), child: const Text('Discard recipient review')),
          FilledButton(onPressed: _ack ? _send : null, child: const Text('Confirm one invitation')),
        ],
        if (busy) const Text('Checking and issuing the reviewed invitation…'),
        if (_outcome == MemberInvitationOutcome.issued && code != null && expiry != null) ...[
          const Text('One-time invitation code. It is shown only in this current view. It cannot be recovered here after leaving.'),
          Text(code),
          Text('Expires: ${expiry.toUtc().toIso8601String()}'),
          const Text('No email was sent. Give this code privately only to the reviewed recipient.'),
        ],
        if (_outcome == MemberInvitationOutcome.notSent)
          const Text('The invitation was not sent. No code is available.'),
        if (_outcome == MemberInvitationOutcome.uncertain)
          const Text('Invitation could not be confirmed. Do not resend. The code cannot be recovered here.'),
      ],
      OutlinedButton(onPressed: () {
        _retire();
        widget.onClose();
      }, child: const Text('Return to school permissions')),
    ]);
  }
}
