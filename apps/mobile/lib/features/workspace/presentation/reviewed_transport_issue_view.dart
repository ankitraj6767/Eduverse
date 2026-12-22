part of 'workspace_screen.dart';

class _ReviewedTransportIssueView extends StatefulWidget {
  const _ReviewedTransportIssueView({required this.school, required this.runtime, super.key});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_ReviewedTransportIssueView> createState() => _ReviewedTransportIssueViewState();
}

class _ReviewedTransportIssueViewState extends State<_ReviewedTransportIssueView> {
  final _route = TextEditingController();
  final _subject = TextEditingController();
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  ReviewedTransportIssue? _review;
  ReviewedTransportIssueOutcome? _outcome;
  String? _message;

  bool get _current => mounted && identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) && _school.canReviewTransportIssue &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }

  @override
  void didUpdateWidget(covariant _ReviewedTransportIssueView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _pending?.cancel();
    _review?.forget();
    _route.dispose();
    _subject.dispose();
    super.dispose();
  }

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _message = null;
    _route.clear();
    _subject.clear();
  }

  void _privacyChanged() {
    if (mounted && !_current) setState(_clear);
  }

  Future<void> _prepare() async {
    if (!_current || _pending != null || _review != null || _outcome != null) return;
    final route = _route.text, subject = _subject.text;
    if (!validReviewedTransportIssueSubject(subject)) {
      setState(() => _message = 'Enter the exact known account identifier and route reference.');
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _pending = request;
      _message = null;
      _route.clear();
      _subject.clear();
    });
    ReviewedTransportIssue? review;
    try {
      review = await _runtime.directory.reviewKnownTransportIssue(
        _school, route, subject, cancel:request,
      );
    } catch (_) {
      // No identity or authority inferred. A previously interrupted route
      // may be held; use its separately known operation receipt to inspect.
    }
    if (!_current || !identical(request, _pending) || request.isCancelled) {
      review?.forget();
      return;
    }
    setState(() {
      _pending = null;
      _review = review;
      _message = review == null
          ? 'The exact published route or review authority could not be verified. '
            'For an earlier interrupted issuance, check the known operation receipt without resending.'
          : null;
    });
  }

  Future<void> _confirm() async {
    final review = _review;
    if (!_current || _pending != null || review == null || _outcome != null ||
        review.reviewedSubject == null) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = await _runtime.directory.issueReviewedTransportSupervisor(
      _school, review, cancel:request,
    );
    if (!_current || !identical(request, _pending) || request.isCancelled) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
    });
  }

  Widget _field(TextEditingController controller, String label) => TextField(
    controller:controller, enabled:_pending == null, autocorrect:false,
    enableSuggestions:false, enableIMEPersonalizedLearning:false,
    autofillHints:null, decoration:InputDecoration(labelText:label),
  );

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome;
    if (review == null) {
      return _List(count:2, item:(_, index) => index == 0
          ? _Heading('Review route supervisor issuance', _school.displayName)
          : Column(crossAxisAlignment:CrossAxisAlignment.stretch, spacing:8, children:[
            const Text('Use an exact route reference and a known account identifier supplied '
                'by your school. Do not guess a name or email. The server checks target eligibility '
                'only when you confirm. No members or other routes are searched.'),
            _field(_route,'Known route reference'),
            _field(_subject,'Exact account identifier'),
            if (_message case final message?) Semantics(liveRegion:true, child:Text(message)),
            if (_pending != null)
              const LinearProgressIndicator(semanticsLabel:'Reviewing exact route')
            else
              FilledButton(onPressed:_prepare, child:const Text('Review known supervisor grant')),
          ]));
    }
    final status = outcome == null ? null : switch (outcome) {
      ReviewedTransportIssueOutcome.notSent =>
        'No issuance request was sent. The reviewed route or current authority could not be verified.',
      ReviewedTransportIssueOutcome.uncertain =>
        'The recorded operation could not be confirmed. Keep the references below and use '
        'Check known supervisor operation. An unverified response does not prove it never committed. '
        'No issuance request will be resent.',
      ReviewedTransportIssueOutcome.recorded =>
        'Exact operation recorded. No revocation was recorded at the current receipt read.',
      ReviewedTransportIssueOutcome.recordedRevoked =>
        'Exact operation recorded; revocation is now recorded.',
    };
    final stops = review.stops;
    return _List(
      count: outcome == null && _pending == null ? 3 + stops.length : 2,
      item: (_, index) {
        if (index == 0) return _Heading('Exact route supervisor review', review.routeLabel);
        if (index == 1) {
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch, spacing:8, children:[
            Text('Route code: ${review.routeCode} · Stored revision ${review.routeRevision}'),
            Text('Route reference: ${review.routeReference}'),
            SelectableText('Operation ID: ${review.operationId}'),
            const Text('Keep the route and operation references before confirming. '
                'A grant applies to this whole exact published route, not a single stop.'),
            if (review.reviewedSubject case final subject?) Text('Account identifier: $subject'),
            if (_pending != null)
              const LinearProgressIndicator(semanticsLabel:'Checking recorded operation')
            else if (status != null) ...[
              Semantics(liveRegion:true, child:Text(status)),
              const Text('A recorded receipt is not proof of continuing route permission. '
                  'No role, member or other route was changed.'),
            ] else
              Text('Review the ${review.stopCount} configured stops before confirming.'),
          ]);
        }
        if (index == 2 + stops.length) {
          return Column(crossAxisAlignment:CrossAxisAlignment.stretch, spacing:8, children:[
            const Text('Explicit confirmation requests access for this account to the whole published route. '
                'The account must separately hold the assigned-route permission.'),
            FilledButton(onPressed:_confirm, child:const Text('Confirm exact supervisor grant')),
            OutlinedButton(onPressed:() => setState(_clear), child:const Text('Cancel review')),
          ]);
        }
        final stop = stops[index-2];
        return Card(child:ListTile(title:Text(stop.label),
            subtitle:Text('Pickup: ${stop.pickup ?? 'Not configured'} · Drop-off: ${stop.dropOff ?? 'Not configured'}')));
      },
    );
  }
}
