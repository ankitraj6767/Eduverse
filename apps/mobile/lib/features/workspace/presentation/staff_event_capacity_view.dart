part of 'workspace_screen.dart';

class _StaffEventCapacityView extends StatefulWidget {
  const _StaffEventCapacityView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffEventCapacityView> createState() =>
      _StaffEventCapacityViewState();
}

class _StaffEventCapacityViewState extends State<_StaffEventCapacityView> {
  final _reference = TextEditingController(),
      _seats = TextEditingController(),
      _opens = TextEditingController(),
      _closes = TextEditingController();
  late final _session = widget.runtime.session;
  late final _generation = _session.generation,
      _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  StaffEventCapacity? _capacity;
  ReviewedStaffEventCapacity? _review, _observation;
  bool _enabled = false;
  String? _status;

  bool get _current =>
      mounted &&
      identical(_session, widget.runtime.session) &&
      widget.school.canConfigureStaffEventCapacity &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  bool _accept(CancelToken request) => _current && identical(_pending, request);
  String _day(DateTime value) => value.toIso8601String().substring(0, 10);

  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }

  void _eraseFields() {
    _seats.clear();
    _opens.clear();
    _closes.clear();
    _enabled = false;
    _capacity = null;
    _review = null;
  }

  void _reset() {
    _pending?.cancel();
    _pending = null;
    _reference.clear();
    _eraseFields();
    _observation = null;
    _status = null;
  }

  void _scopeChanged() {
    if (mounted && !_current) setState(_reset);
  }

  @override
  void didUpdateWidget(covariant _StaffEventCapacityView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current ||
        !identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      _reset();
    }
  }

  @override
  void dispose() {
    _session.removeListener(_scopeChanged);
    _pending?.cancel();
    for (final field in [_reference, _seats, _opens, _closes]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current || _pending != null || _observation != null) return;
    final requested = _reference.text;
    final request = CancelToken();
    setState(() {
      _reset();
      _pending = request;
    });
    StaffEventCapacity? capacity;
    try {
      capacity = await widget.runtime.directory.checkStaffEventCapacity(
        widget.school,
        requested,
        cancel: request,
      );
    } catch (_) {
      // Unknown or no longer authorized events have the same neutral state.
    }
    if (!_accept(request)) return;
    setState(() {
      _pending = null;
      _capacity = capacity;
      if (capacity == null) {
        _status =
            'The exact published event and its capacity could not be verified.';
      } else {
        _seats.text = capacity.seats?.toString() ?? '';
        _opens.text = capacity.opensOn == null ? '' : _day(capacity.opensOn!);
        _closes.text = capacity.closesOn == null
            ? ''
            : _day(capacity.closesOn!);
        _enabled = capacity.enabled;
      }
    });
  }

  void _prepare() {
    final capacity = _capacity;
    if (!_current || _pending != null || capacity == null || _review != null) {
      return;
    }
    try {
      final review = widget.runtime.directory.reviewStaffEventCapacity(
        widget.school,
        capacity,
        seats: _seats.text.trim(),
        opensOn: _opens.text.trim(),
        closesOn: _closes.text.trim(),
        enabled: _enabled,
      );
      setState(() {
        _review = review;
        _status = null;
      });
    } catch (_) {
      setState(
        () => _status =
            'Enter a changed capacity from 1 to 1,000, at least the occupied seats, and a valid window of up to 90 days ending before the event.',
      );
    }
  }

  Future<void> _submit({required bool readOnly}) async {
    final review = readOnly ? _observation : _review;
    if (!_current || _pending != null || review == null) return;
    final request = CancelToken();
    setState(() {
      _pending = request;
      _eraseFields();
      _status = null;
    });
    final directory = widget.runtime.directory;
    final result = readOnly
        ? await directory.observeReviewedStaffEventCapacity(
            widget.school,
            review,
            cancel: request,
          )
        : await directory.saveReviewedStaffEventCapacity(
            widget.school,
            review,
            cancel: request,
          );
    if (!_accept(request)) return;
    setState(() {
      _pending = null;
      _observation = result == StaffEventCapacityResult.unconfirmed
          ? review
          : null;
      _status = switch (result) {
        StaffEventCapacityResult.notSent =>
          'Nothing was submitted. Check the exact event and review its current settings again.',
        StaffEventCapacityResult.unconfirmed =>
          'The change was not confirmed. You can check the exact current settings without resubmitting.',
        StaffEventCapacityResult.recorded =>
          'Registration settings saved and verified. This update did not change the event, book seats, or send notices.',
        StaffEventCapacityResult.observed =>
          'The reviewed settings are now recorded. This check did not send another update.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final capacity = _capacity;
    final review = _review;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Configure event seats',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        const Text(
          'Change the intake settings for one published event. This does not publish or change the event, reserve seats, or contact attendees.',
        ),
        if (_pending != null) const LinearProgressIndicator(),
        if (_status != null) Semantics(liveRegion: true, child: Text(_status!)),
        if (_observation != null && _pending == null) ...[
          OutlinedButton(
            onPressed: () => _submit(readOnly: true),
            child: const Text('Check current settings without resubmitting'),
          ),
          TextButton(
            onPressed: () => setState(_reset),
            child: const Text('Close this check'),
          ),
        ],
        if (capacity == null && _observation == null && _pending == null) ...[
          TextField(
            controller: _reference,
            maxLength: 36,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Known event reference',
            ),
          ),
          OutlinedButton(
            onPressed: _load,
            child: const Text('Open this event'),
          ),
        ],
        if (capacity != null) ...[
          Text(capacity.title, style: Theme.of(context).textTheme.titleLarge),
          Text('Event date: ${_day(capacity.eventDay)}'),
          Text('School date checked: ${_day(capacity.schoolDay)}'),
          Text('Current settings revision: ${capacity.revision}'),
          Text(
            capacity.seats == null
                ? 'No registration settings recorded.'
                : 'Occupied seats: ${capacity.reserved} of ${capacity.seats}',
          ),
          if (!capacity.canEdit)
            const Text(
              'This event has started or its revision cannot be updated.',
            )
          else if (review == null) ...[
            TextField(
              controller: _seats,
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: const InputDecoration(labelText: 'Seat capacity'),
            ),
            TextField(
              controller: _opens,
              maxLength: 10,
              decoration: const InputDecoration(
                labelText: 'Opens on (YYYY-MM-DD)',
              ),
            ),
            TextField(
              controller: _closes,
              maxLength: 10,
              decoration: const InputDecoration(
                labelText: 'Closes on (YYYY-MM-DD)',
              ),
            ),
            SwitchListTile(
              value: _enabled,
              title: const Text('Enable registrations during this window'),
              onChanged: (value) => setState(() => _enabled = value),
            ),
            FilledButton(
              onPressed: _prepare,
              child: const Text('Review registration settings'),
            ),
          ] else ...[
            Text(
              'Reviewed: ${review.seats} seats · ${_day(review.opensOn)} through ${_day(review.closesOn)} inclusive.',
            ),
            Text(
              review.enabled
                  ? 'New registrations enabled during this window.'
                  : 'New registrations disabled.',
            ),
            FilledButton(
              onPressed: () => _submit(readOnly: false),
              child: const Text('Save these registration settings'),
            ),
            TextButton(
              onPressed: () => setState(() => _review = null),
              child: const Text('Back to editing'),
            ),
          ],
          TextButton(
            onPressed: () => setState(_reset),
            child: const Text('Check another event'),
          ),
        ],
      ],
    );
  }
}
