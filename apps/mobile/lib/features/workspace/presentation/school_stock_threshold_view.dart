part of 'workspace_screen.dart';

class _StockThresholdEditor extends StatefulWidget {
  const _StockThresholdEditor({
    required this.school,
    required this.runtime,
    required this.review,
    required this.leave,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StockThresholdReview review;
  final VoidCallback leave;

  @override
  State<_StockThresholdEditor> createState() => _StockThresholdEditorState();
}

class _StockThresholdEditorState extends State<_StockThresholdEditor> {
  final _input = TextEditingController();
  final _lifetime = CancelToken();
  late final _generation = widget.runtime.session.generation;
  late final _epoch = widget.runtime.session.protectedReadEpoch;
  late final _review = widget.review;
  StockThresholdChange? _change;
  StockThresholdOutcome? _outcome;
  int? _proposed;
  bool _editing = false, _busy = false, _warning = false;
  String? _inputError;

  bool get _current {
    final session = widget.runtime.session;
    return mounted &&
        !_lifetime.isCancelled &&
        identical(widget.review, _review) &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == _generation &&
        session.protectedReadEpoch == _epoch &&
        widget.school.canReviewStockThreshold;
  }

  bool get _settled =>
      _outcome == StockThresholdOutcome.recorded ||
      _outcome == StockThresholdOutcome.observed;

  @override
  void dispose() {
    _lifetime.cancel();
    _input.dispose();
    super.dispose();
  }

  bool _warnBeforeLeaving() {
    if (!_current || _settled || (!_busy && _change?.mayHaveSent != true)) {
      return false;
    }
    setState(() => _warning = true);
    return true;
  }

  String _caption(int? quantity) =>
      quantity == null ? 'Disabled' : '$quantity ${_review.item.unitLabel}';

  void _reviewTarget(int? cutoff) {
    if (!_current || _change != null || !_review.canChange) return;
    if (cutoff == _review.cutoff) {
      setState(() => _inputError = 'That is already the recorded cutoff.');
      return;
    }
    setState(() {
      _inputError = null;
      _proposed = cutoff;
      _change = StockThresholdChange(_review, cutoff);
    });
  }

  Future<void> _submit({bool observe = false}) async {
    final change = _change;
    if (!_current ||
        change == null ||
        _busy ||
        (observe
            ? _outcome != StockThresholdOutcome.uncertain || !change.mayHaveSent
            : _outcome != null)) {
      return;
    }
    setState(() => _busy = true);
    final result = await widget.runtime.directory.settleStockThreshold(
      widget.school,
      change,
      cancel: _lifetime,
      observe: observe,
    );
    if (!_current) return;
    setState(() {
      _busy = false;
      _outcome = result;
      if (_settled || !change.mayHaveSent) _warning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (_warning) {
      return _Notice(
        'Leave this threshold review?',
        'The cutoff may have been recorded. Leaving does not undo or repeat the request.',
        actions: [
          ('Stay here', () => setState(() => _warning = false)),
          (
            'Leave review',
            () {
              if (_current && _warning) widget.leave();
            },
          ),
        ],
      );
    }
    if (_busy) return const _Busy();
    final outcome = _outcome;
    if (outcome != null) {
      return switch (outcome) {
        StockThresholdOutcome.recorded => _Notice(
          'Threshold recorded',
          'The exact reviewed cutoff was verified. No stock quantity changed and no notification was sent.',
          actions: [('Back to stock item', widget.leave)],
        ),
        StockThresholdOutcome.observed => _Notice(
          'Matching current cutoff found',
          'The current configuration matched the review. This does not establish which request recorded it.',
          actions: [('Back to stock item', widget.leave)],
        ),
        StockThresholdOutcome.denied => _Notice(
          'Access could not be verified',
          _change?.mayHaveSent == true
              ? 'The cutoff may have been recorded. No configuration is shown.'
              : 'No cutoff change was sent.',
          actions: [('Back to stock item', widget.leave)],
        ),
        StockThresholdOutcome.notSent => _Notice(
          'No cutoff change was sent',
          'The exact current review could not be verified.',
          actions: [('Back to stock item', widget.leave)],
        ),
        StockThresholdOutcome.uncertain => _Notice(
          'Could not confirm the cutoff change',
          'It may already have been recorded. Do not submit it again.',
          actions: [
            ('Check exact current cutoff', () => _submit(observe: true)),
            ('Back to stock item', widget.leave),
          ],
        ),
      };
    }
    final pending = _change;
    final rows = <Widget>[
      _Heading('Low-stock threshold', _review.item.label),
      Text('Item code: ${_review.item.code}'),
      Text('Recorded cutoff: ${_caption(_review.cutoff)}'),
      const Text(
        'This only configures the internal low-stock queue. It does not change stock, place an order or send a notification.',
      ),
      if (pending != null) ...[
        Text('Reviewed cutoff: ${_caption(_proposed)}'),
        FilledButton(
          onPressed: () => _submit(),
          child: const Text('Confirm reviewed threshold'),
        ),
        OutlinedButton(
          onPressed: () => setState(() => _change = null),
          child: const Text('Return without saving'),
        ),
      ] else if (_review.canChange) ...[
        if (_editing)
          TextField(
            controller: _input,
            keyboardType: TextInputType.number,
            maxLength: 10,
            decoration: const InputDecoration(
              labelText: 'Whole-number low-stock cutoff',
            ),
            onChanged: (_) {
              if (_inputError != null) setState(() => _inputError = null);
            },
          ),
        if (_inputError case final error?) Text(error),
        OutlinedButton(
          onPressed: () {
            if (!_editing) {
              setState(() => _editing = true);
              return;
            }
            final value = _input.text;
            final parsed =
                RegExp(r'^(0|[1-9][0-9]{0,9})$').stringMatch(value) == value
                ? int.tryParse(value)
                : null;
            if (parsed == null || parsed > 1000000000) {
              setState(
                () => _inputError =
                    'Enter a whole number from 0 to 1,000,000,000.',
              );
              return;
            }
            _reviewTarget(parsed);
          },
          child: Text(_editing ? 'Review entered cutoff' : 'Enter a cutoff'),
        ),
        if (_review.cutoff != null)
          OutlinedButton(
            onPressed: () => _reviewTarget(null),
            child: const Text('Review disabling the cutoff'),
          ),
      ],
    ];
    return _List(count: rows.length, item: (_, index) => rows[index]);
  }
}
