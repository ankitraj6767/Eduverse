part of 'workspace_screen.dart';

class _SchoolAssetTagLookupView extends StatefulWidget {
  const _SchoolAssetTagLookupView({
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolAssetTagLookupView> createState() =>
      _SchoolAssetTagLookupViewState();
}

class _SchoolAssetTagLookupViewState
    extends State<_SchoolAssetTagLookupView> {
  final _tag = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  SchoolAssetRecord? _found;
  bool _invalid = false;
  bool _unavailable = false;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canReadAssets &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
  }

  void _forget() {
    _pending?.cancel();
    _pending = null;
    _tag.clear();
    _found = null;
    _invalid = false;
    _unavailable = false;
  }

  void _sessionChanged() {
    if (!_current && mounted) setState(_forget);
  }

  @override
  void didUpdateWidget(covariant _SchoolAssetTagLookupView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _forget();
    _tag.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null) return;
    final tag = normalizeKnownAssetTag(_tag.text);
    if (tag == null) {
      setState(() {
        _found = null;
        _invalid = true;
        _unavailable = false;
      });
      return;
    }

    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _forget();
      _pending = request;
    });
    SchoolAssetRecord? match;
    try {
      match = await _runtime.directory.findAssetByTag(
        _school,
        tag,
        cancel: request,
      );
    } on DirectoryFailure {
      // Do not echo the input or distinguish absent and unauthorized records.
    }
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _found = match;
      _unavailable = match == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final match = _found;
    return _List(
      count: match == null ? 5 : 6,
      item: (_, index) => switch (index) {
        0 => _Heading('Find an asset by tag', _school.displayName),
        1 => const Text(
          'Enter the exact tag on one school asset. This does not change the register.',
        ),
        2 => TextField(
          controller: _tag,
          enabled: _pending == null,
          decoration: const InputDecoration(labelText: 'Physical asset tag'),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          autofillHints: null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _check(),
          onChanged: (_) => setState(() {
            _found = null;
            _invalid = false;
            _unavailable = false;
          }),
        ),
        3 => Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            onPressed: _pending == null ? _check : null,
            child: const Text('Check exact asset tag'),
          ),
        ),
        4 => Semantics(
          liveRegion: true,
          child: Text(switch ((
            _pending != null,
            _invalid,
            _unavailable,
            match,
          )) {
            (true, _, _, _) => 'Checking the exact asset tag…',
            (_, true, _, _) =>
              'Enter one complete asset tag, up to 40 characters.',
            (_, _, true, _) => 'No asset could be verified for this tag.',
            (_, _, _, SchoolAssetRecord()) => 'Verified matching asset.',
            _ => '',
          }),
        ),
        _ => Card(
          child: ListTile(
            title: Text(match!.label),
            subtitle: Text('State at last check: ${match.state.label}'),
          ),
        ),
      },
    );
  }
}
