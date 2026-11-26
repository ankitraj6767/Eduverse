part of 'workspace_screen.dart';

class _SchoolInviteForm extends StatefulWidget {
  const _SchoolInviteForm({
    required this.runtime,
    required this.onRedeemed,
    super.key,
  });

  final WorkspaceRuntime runtime;
  final VoidCallback onRedeemed;

  @override
  State<_SchoolInviteForm> createState() => _SchoolInviteFormState();
}

class _SchoolInviteFormState extends State<_SchoolInviteForm> {
  final _school = TextEditingController();
  final _code = TextEditingController();
  final _form = GlobalKey<FormState>();
  late final AppLifecycleListener _lifecycle;
  late final int _generation;
  CancelToken? _request;
  InvitationFailureKind? _failure;

  WorkspaceSession get _session => widget.runtime.session;

  @override
  void initState() {
    super.initState();
    _generation = _session.generation;
    _session.addListener(_onSession);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _forget();
      },
    );
  }

  void _onSession() {
    if (_session.generation != _generation ||
        _session.phase != SessionPhase.signedIn) {
      _forget();
    }
  }

  void _forget() {
    _request?.cancel();
    _request = null;
    _school.clear();
    _code.clear();
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _lifecycle.dispose();
    _request?.cancel();
    _school.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_request != null || !(_form.currentState?.validate() ?? false)) return;
    final school = _school.text.trim().toLowerCase();
    final code = _code.text.trim();
    final request = CancelToken();
    bool current() =>
        mounted &&
        identical(request, _request) &&
        !request.isCancelled &&
        _session.generation == _generation &&
        _session.phase == SessionPhase.signedIn &&
        !_session.protectedReadsSuspended;
    FocusScope.of(context).unfocus();
    _code.clear(); // Do not keep a copy in the editor after an attempt.
    setState(() {
      _failure = null;
      _request = request;
    });
    try {
      await widget.runtime.directory.redeemInvitation(
        school,
        code,
        cancel: request,
      );
      if (!current()) return;
      _forget();
      widget.onRedeemed();
    } on InvitationFailure catch (error) {
      if (!current()) return;
      setState(() {
        _failure = error.kind;
        _request = null;
      });
    }
  }

  String? _message(InvitationFailureKind? failure) => switch (failure) {
    null => null,
    InvitationFailureKind.invalidInput =>
      'Check the school ID and invitation code.',
    InvitationFailureKind.signInRequired =>
      'Sign out and sign in again with the invited account.',
    InvitationFailureKind.denied =>
      'Use the invited account with a verified email. If the school has disabled your membership, contact its administrator.',
    InvitationFailureKind.unavailable =>
      'This invitation is unavailable. It may have expired, already been used, or be for a different school or account.',
    InvitationFailureKind.unconfirmed =>
      'The result could not be confirmed. Go back to check your schools before trying again.',
  };

  @override
  Widget build(BuildContext context) {
    final error = _message(_failure);
    final busy = _request != null;
    return _List(
      count: 2,
      item: (_, index) {
        if (index == 0) {
          return const _Heading(
            'Use school invitation',
            'Enter the school ID and code from your administrator. Use the signed-in account with the invited, verified email.',
          );
        }
        return Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _school,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'School ID'),
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                autofillHints: null,
                textInputAction: TextInputAction.next,
                validator: (value) =>
                    isInvitationSchoolId(value?.trim().toLowerCase() ?? '')
                    ? null
                    : 'Enter the school ID from your invitation.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _code,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Invitation code'),
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                autofillHints: null,
                keyboardType: TextInputType.visiblePassword,
                validator: (value) =>
                    isSchoolInvitationCode(value?.trim() ?? '')
                    ? null
                    : 'Enter the 43-character invitation code.',
              ),
              const SizedBox(height: 12),
              if (error != null) ...[
                Semantics(liveRegion: true, child: Text(error)),
                const SizedBox(height: 12),
              ],
              if (busy)
                const _Busy()
              else
                FilledButton(
                  onPressed: _submit,
                  child: const Text('Join school'),
                ),
            ],
          ),
        );
      },
    );
  }
}
