part of 'workspace_screen.dart';

class _OwnAssignedConferenceScheduleView extends StatefulWidget {
  const _OwnAssignedConferenceScheduleView({
    required super.key, required this.school, required this.assigned,
    required this.runtime, required this.onScopeLost,
  });
  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;
  final VoidCallback onScopeLost;

  @override
  State<_OwnAssignedConferenceScheduleView> createState() =>
      _OwnAssignedConferenceScheduleViewState();
}

class _OwnAssignedConferenceScheduleViewState extends State<_OwnAssignedConferenceScheduleView> {
  late final _school = widget.school;
  late final _assigned = widget.assigned;
  late final _runtime = widget.runtime;
  WorkspaceSession get _session => _runtime.session;
  OwnConferenceScheduleAccess? _access;
  CancelToken? _pending;
  OwnConferenceSchedulePage? _page;
  VoidCallback? _unregister;
  Timer? _expiry;
  bool _closed = false, _failed = false;
  int _number = 1;
  late final int _epoch = _session.protectedReadEpoch;
  late final int _account = _session.generation;

  bool get _scope => mounted && !_closed && identical(widget.school, _school) &&
      identical(widget.assigned, _assigned) && identical(widget.runtime, _runtime) &&
      _session.protectedReadEpoch == _epoch && _session.generation == _account &&
      _runtime.directory.canReadOwnConferenceSchedule(_school, _assigned);

  @override
  void initState() {
    super.initState();
    _session.addListener(_sessionChanged);
    _expiry = Timer.periodic(const Duration(seconds: 1), (_) => _sessionChanged());
  }

  void _sessionChanged() {
    if (!_scope || (_access != null && !_access!.isCurrent)) {
      _invalidate();
    }
  }

  // Retire private rows and cursor synchronously before this child is detached.
  void _retire() {
    _closed = true;
    _pending?.cancel();
    _pending = null;
    _page = null;
    _access?.dispose();
    _access = null;
    _unregister?.call();
    _unregister = null;
    _expiry?.cancel();
    _expiry = null;
  }

  void _invalidate() {
    if (_closed) {
      return;
    }
    _retire();
    if (mounted) {
      widget.onScopeLost();
    }
  }

  @override
  void dispose() {
    _retire();
    _session.removeListener(_sessionChanged);
    super.dispose();
  }

  Future<void> _load({OwnConferenceScheduleCursor? after}) async {
    if (!_scope || _pending != null || (_access != null && !_access!.isCurrent)) {
      return;
    }
    final cancel = CancelToken();
    setState(() {
      _page = null;
      _failed = false;
      _pending = cancel;
    });
    try {
      var access = _access;
      if (access == null) {
        final lease = await _session.access();
        if (!_scope || cancel.isCancelled || !identical(_pending, cancel) ||
            !_session.isCurrentBearer(lease)) {
          return;
        }
        access = _runtime.directory.openOwnConferenceSchedule(_school, _assigned, lease);
        _access = access;
        _unregister = _session.registerAccessCleanup(lease, _invalidate);
      }
      final page = await _runtime.directory.readOwnConferenceSchedule(access,
        after: after, cancel: cancel);
      if (!_scope || !access.isCurrent || cancel.isCancelled || !identical(_pending, cancel)) {
        return;
      }
      setState(() {
        _page = page;
        _number = after == null ? 1 : _number + 1;
      });
    } catch (_) {
      if (_scope && identical(_pending, cancel) && !cancel.isCancelled) {
        setState(() => _failed = true);
      }
    } finally {
      if (_scope && identical(_pending, cancel)) {
        setState(() => _pending = null);
      }
    }
  }

  String _utc(DateTime value) =>
      '${value.toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC';

  @override
  Widget build(BuildContext context) {
    if (!_scope || (_access != null && !_access!.isCurrent)) {
      return const _Notice('Conference review closed',
        'Choose your assigned class again to check current access.');
    }
    final page = _page;
    return _List(count: (page?.slots.length ?? 0) + 4, item: (_, i) {
      if (i == 0) {
        return _Heading('My recorded conference slots',
          '${_assigned.label} · Section: ${_assigned.section} · ${_assigned.yearLabel}');
      }
      if (i == 1) {
        return const Text('Only your recorded slots for this assigned class. '
          'Times are shown in UTC. A recorded state does not confirm a current '
          'booking opportunity or that a meeting took place.');
      }
      if (i == 2) {
        if (_pending != null) {
          return const Text('Checking current conference records…');
        }
        return OutlinedButton(onPressed: _load,
          child: Text(_failed ? 'Try again' : page == null ? 'Load my recorded slots' : 'Refresh my recorded slots'));
      }
      if (i == (page?.slots.length ?? 0) + 3) {
        if (_failed) {
          return const Text('Your selected class conference records could not be verified.');
        }
        if (page == null) {
          return const SizedBox.shrink();
        }
        final cursor = page.next;
        return Column(children: [
          Text('Page $_number'),
          if (page.slots.isEmpty) const Text('No own conference records were returned on this page.'),
          if (cursor != null) OutlinedButton(onPressed: () => _load(after: cursor), child: const Text('Next page')),
        ]);
      }
      final row = page!.slots[i - 3];
      final status = switch (row.state) {
        ManagedConferenceSlotState.recordedOpen => 'Recorded open',
        ManagedConferenceSlotState.recordedReserved => 'Recorded reserved',
        ManagedConferenceSlotState.cancelled => 'Recorded cancelled',
      };
      return Card(child: ListTile(
        title: Text('${_utc(row.startsAtUtc)} to ${_utc(row.endsAtUtc)}'),
        subtitle: Text('$status · Recorded zone: ${row.recordedZone}'),
      ));
    });
  }
}
