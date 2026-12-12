part of 'workspace_screen.dart';

class _PrivateAcademicProgramsDraftView extends StatefulWidget {
  const _PrivateAcademicProgramsDraftView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_PrivateAcademicProgramsDraftView> createState() =>
      _PrivateAcademicProgramsDraftViewState();
}

class _PrivateAcademicProgramsDraftViewState
    extends State<_PrivateAcademicProgramsDraftView> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  PrivateAcademicProgramsDraft? _draft;
  String? _error;

  bool get _current =>
      mounted &&
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      _school.canReadPrivateAcademicProgramsDraft &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }

  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _draft = null;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant _PrivateAcademicProgramsDraftView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current || _pending != null) return;
    final token = CancelToken();
    setState(() {
      _forget();
      _pending = token;
    });
    bool stillCurrent() =>
        _current && identical(_pending, token) && !token.isCancelled;
    try {
      final draft = await _runtime.directory.readPrivateAcademicProgramsDraft(
        _school,
        cancel: token,
      );
      if (!stillCurrent()) return;
      setState(() {
        _pending = null;
        _draft = draft;
      });
    } catch (_) {
      if (!stillCurrent()) return;
      setState(() {
        _pending = null;
        _error =
            'The saved Academic Programs draft could not be verified. '
            'No draft content is shown.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final draft = _draft;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Heading('Private Academic Programs draft', _school.displayName),
        const Text(
          'Read the current saved draft. This is not a public preview and '
          'does not edit or publish anything.',
        ),
        if (_pending != null)
          const LinearProgressIndicator(semanticsLabel: 'Checking saved draft')
        else ...[
          if (_error case final message?)
            Semantics(liveRegion: true, child: Text(message)),
          OutlinedButton(
            onPressed: _load,
            child: Text(
              _error != null
                  ? 'Check this same draft again'
                  : draft == null
                  ? 'Load saved draft'
                  : 'Recheck saved draft',
            ),
          ),
          if (draft != null)
            if (draft.title case final title?) ...[
              Text('Saved draft revision ${draft.revision}'),
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              for (final block in draft.blocks) ...[
                Text(
                  block.heading,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (block.body case final body?) Text(body),
                for (final item in block.items) ...[
                  Text(item.title),
                  Text(item.summary),
                ],
              ],
            ] else
              const Text('There is no saved Academic Programs draft.'),
        ],
      ],
    );
  }
}
