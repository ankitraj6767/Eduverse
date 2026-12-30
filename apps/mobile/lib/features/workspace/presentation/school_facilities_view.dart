part of 'workspace_screen.dart';

enum _FacilityScreen {
  categories,
  catalogue,
  createRoom,
  detail,
  dates,
  schedule,
  ownUpcoming,
  reschedule,
  maintenance,
  staffTriage,
  unavailable,
  capacity,
}

class _SchoolFacilitiesView extends StatefulWidget {
  const _SchoolFacilitiesView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolFacilitiesView> createState() => _SchoolFacilitiesViewState();
}

class _SchoolFacilitiesViewState extends State<_SchoolFacilitiesView> {
  final _start = TextEditingController();
  final _end = TextEditingController();
  _FacilityScreen _screen = _FacilityScreen.categories;
  FacilityCategory? _category;
  PrivateFacility? _selected;
  FacilityScheduleSelection? _range;
  OwnUpcomingFacilities? _movePage;
  FacilityReservation? _moveRow;
  bool _invalidRange = false;
  final _maintenance = GlobalKey<_FacilityMaintenanceViewState>();
  final _triage = GlobalKey<_StaffFacilityTriageViewState>();
  final _unavailable = GlobalKey<_FacilityUnavailableConfirmState>();

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _selected = null;
    _range = null;
    _movePage = null;
    _moveRow = null;
    super.dispose();
  }

  bool _back() {
    if (_screen == _FacilityScreen.categories) return false;
    if (_screen == _FacilityScreen.unavailable &&
        (_unavailable.currentState?._warnBeforeLeaving() ?? false)) {
      return true;
    }
    if (_screen == _FacilityScreen.maintenance &&
        (_maintenance.currentState?._back() ?? false)) {
      return true;
    }
    if (_screen == _FacilityScreen.staffTriage &&
        (_triage.currentState?._back() ?? false)) {
      return true;
    }
    setState(() {
      switch (_screen) {
        case _FacilityScreen.categories:
          break;
        case _FacilityScreen.catalogue:
          _category = null;
          _screen = _FacilityScreen.categories;
        case _FacilityScreen.createRoom:
          _screen = _FacilityScreen.catalogue;
        case _FacilityScreen.detail:
          _selected = null;
          _screen = _FacilityScreen.catalogue;
        case _FacilityScreen.dates:
          _clearDates();
          _screen = _FacilityScreen.detail;
        case _FacilityScreen.schedule:
          _clearDates();
          _screen = _FacilityScreen.dates;
        case _FacilityScreen.reschedule:
          _movePage = null;
          _moveRow = null;
          _screen = _FacilityScreen.ownUpcoming;
        case _FacilityScreen.ownUpcoming:
        case _FacilityScreen.unavailable:
        case _FacilityScreen.capacity:
        case _FacilityScreen.maintenance:
        case _FacilityScreen.staffTriage:
          _screen = _FacilityScreen.detail;
      }
    });
    return true;
  }

  void _clearDates() {
    _start.clear();
    _end.clear();
    _range = null;
    _invalidRange = false;
  }

  void _readSchedule(FacilityScheduleProof proof) {
    final range = FacilityScheduleSelection.review(
      proof,
      _start.text,
      _end.text,
    );
    if (range == null) {
      setState(() => _invalidRange = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _clearDates();
      _range = range;
      _screen = _FacilityScreen.schedule;
    });
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey(_screen),
    child: switch (_screen) {
      _FacilityScreen.categories => _categories(),
      _FacilityScreen.catalogue => _catalogue(_category!),
      _FacilityScreen.createRoom => _FacilityRoomCreatePane(school: widget.school,
        runtime: widget.runtime, category: _category!, close: _back),
      _FacilityScreen.detail => _record(_selected!, dateForm: false),
      _FacilityScreen.dates => _record(_selected!, dateForm: true),
      _FacilityScreen.schedule => _schedule(_range!),
      _FacilityScreen.ownUpcoming => _ownUpcoming(_selected!),
      _FacilityScreen.reschedule => _OwnFacilityMovePane(school: widget.school, runtime: widget.runtime,
        page: _movePage!, row: _moveRow!, close: _back),
      _FacilityScreen.unavailable => _reviewUnavailable(_selected!),
      _FacilityScreen.capacity => _FacilityCapacityView(
        school: widget.school,
        runtime: widget.runtime,
        room: _selected!,
        leave: () => setState(() => _screen = _FacilityScreen.detail),
      ),
      _FacilityScreen.staffTriage => _StaffFacilityTriageView(
        key: _triage,
        school: widget.school,
        runtime: widget.runtime,
        room: _selected!,
      ),
      _FacilityScreen.maintenance => _FacilityMaintenanceView(
        key: _maintenance,
        school: widget.school,
        runtime: widget.runtime,
        room: _selected!,
      ),
    },
  );

  Widget _categories() =>
      _WorkspacePager<
        FacilityCataloguePage<FacilityCategory>,
        FacilityCatalogueCursor
      >(
        load: (after, cancel) => widget.runtime.directory.facilityCategories(
          widget.school,
          after: after,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Facility categories could not be loaded',
        content: (data, page, first, next) => _browse(
          title: 'School facilities',
          subtitle: widget.school.displayName,
          refresh: 'Refresh facility categories',
          empty: page == 1
              ? 'No facility categories are recorded.'
              : 'No further categories were found.',
          data: data,
          page: page,
          first: first,
          next: next,
          tile: (category) => Card(
            child: ListTile(
              title: Text(category.label),
              subtitle: Text(
                '${category.code} · ${category.enabled ? 'Registration enabled' : 'Registration disabled'}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _category = category;
                _screen = _FacilityScreen.catalogue;
              }),
            ),
          ),
        ),
      );

  Widget _catalogue(FacilityCategory category) =>
      _WorkspacePager<
        FacilityCataloguePage<PrivateFacility>,
        FacilityCatalogueCursor
      >(
        load: (after, cancel) => widget.runtime.directory.categoryFacilities(
          widget.school,
          category,
          after: after,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Facilities could not be loaded',
        content: (data, page, first, next) => _browse(
          title: 'Facilities in category',
          subtitle: category.label,
          extra: widget.runtime.directory.canCreateFacilityRoom(widget.school, category)
            ? OutlinedButton(onPressed: () => setState(() => _screen = _FacilityScreen.createRoom),
                child: const Text('Review creation of one facility room')) : null,
          refresh: 'Refresh facilities',
          empty: page == 1
              ? 'No facilities are recorded in this category.'
              : 'No further facilities were found.',
          data: data,
          page: page,
          first: first,
          next: next,
          tile: (facility) => Card(
            child: ListTile(
              title: Text(facility.label),
              subtitle: Text('${facility.code} · ${facility.state.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _selected = facility;
                _screen = _FacilityScreen.detail;
              }),
            ),
          ),
        ),
      );

  Widget _browse<T>({
    required String title,
    required String subtitle,
    required String refresh,
    required String empty,
    required FacilityCataloguePage<T> data,
    required int page,
    required VoidCallback first,
    required ValueChanged<FacilityCatalogueCursor> next,
    required Widget Function(T) tile,
    Widget? extra,
  }) => _List(
    count: data.rows.length + 3 + (extra == null ? 0 : 1),
    item: (_, index) {
      if (index == 0) return _Heading(title, subtitle);
      if (index == 1) {
        return _WorkspacePageStart(page: page, first: first, label: refresh);
      }
      if (extra != null && index == 2) return extra;
      final rowOffset = extra == null ? 2 : 3;
      if (index == data.rows.length + rowOffset) {
        return _WorkspacePageEnd(
          page: page,
          empty: data.rows.isEmpty ? empty : null,
          onNext: data.next == null ? null : () => next(data.next!),
        );
      }
      return tile(data.rows[index - rowOffset]);
    },
  );

  Widget _reviewUnavailable(PrivateFacility selected) =>
      _WorkspacePager<FacilityUnavailableReview, Never>(
        load: (_, cancel) => widget.runtime.directory.reviewFacilityUnavailable(
          widget.school,
          selected,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle:
            'The exact room could not be verified for an availability review',
        content: (review, _, _, _) => _FacilityUnavailableConfirm(
          key: _unavailable,
          school: widget.school,
          runtime: widget.runtime,
          review: review,
          leave: () => setState(() => _screen = _FacilityScreen.detail),
        ),
      );

  Widget _record(
    PrivateFacility selected, {
    required bool dateForm,
  }) => _WorkspacePager<FacilityDetail, Never>(
    load: (_, cancel) => widget.runtime.directory.facilityDetail(
      widget.school,
      selected,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Facility details could not be verified',
    content: (data, page, first, _) {
      if (dateForm) {
        final proof = data.schedule;
        return proof == null
            ? _Notice(
                'Reservation schedule is not available',
                'The school does not grant schedule read access here.',
                actions: [('Return to facility', _back)],
              )
            : _dates(proof);
      }
      final record = data.record;
      final ordinary =
          4 +
          (widget.school.canReportFacilityMaintenance ? 1 : 0) +
          (widget.school.canReadStaffFacilityTriage ? 1 : 0);
      final canReviewUnavailable =
          record.state == FacilityState.available &&
          widget.school.canReviewFacilityUnavailable;
      final canReviewCapacity =
          record.state != FacilityState.retired &&
          widget.school.canReviewFacilityUnavailable;
      final capacityIndex = ordinary + (canReviewUnavailable ? 1 : 0);
      final upcomingIndex = capacityIndex + (canReviewCapacity ? 1 : 0);
      final canOpenOwn = data.canReviewOwnUpcoming;
      final school = widget.school;
      final runtime = widget.runtime;
      final session = runtime.session;
      final generation = session.generation;
      final epoch = session.protectedReadEpoch;
      return _List(
        count: upcomingIndex + (canOpenOwn ? 1 : 0),
        item: (context, index) => switch (index) {
          0 => _Heading(record.label, widget.school.displayName),
          1 => Text(
            'Facility code: ${record.code}\n'
            'Catalogue state: ${record.state.label}\n'
            'Capacity: ${MaterialLocalizations.of(context).formatDecimal(record.capacity)}',
          ),
          2 => _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh facility',
          ),
          3 =>
            data.schedule == null
                ? const Text(
                    'Reservation schedules require separate read access.',
                  )
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: () => setState(() {
                        _selected = record;
                        _screen = _FacilityScreen.dates;
                      }),
                      child: const Text('Choose reservation dates'),
                    ),
                  ),
          _ when canReviewUnavailable && index == ordinary => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _selected = record;
                _screen = _FacilityScreen.unavailable;
              }),
              child: const Text('Review making room unavailable'),
            ),
          ),
          _ when canReviewCapacity && index == capacityIndex => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _selected = record;
                _screen = _FacilityScreen.capacity;
              }),
              child: const Text('Change configured capacity'),
            ),
          ),
          _ when canOpenOwn && index == upcomingIndex => OutlinedButton(
            onPressed: () {
              if (!mounted ||
                  _screen != _FacilityScreen.detail ||
                  !identical(_selected, selected) ||
                  !identical(widget.school, school) ||
                  !identical(widget.runtime, runtime) ||
                  session.phase != SessionPhase.signedIn ||
                  session.protectedReadsSuspended ||
                  session.generation != generation ||
                  session.protectedReadEpoch != epoch) {
                return;
              }
              setState(() {
                _selected = record;
                _screen = _FacilityScreen.ownUpcoming;
              });
            },
            child: const Text('View my upcoming reservations'),
          ),
          _ => _maintenanceEntry(
            record,
            own: index == 4 && widget.school.canReportFacilityMaintenance,
          ),
        },
      );
    },
  );

  Widget _ownUpcoming(PrivateFacility room) =>
      _WorkspacePager<OwnUpcomingFacilities, Never>(
        load: (_, cancel) =>
            widget.runtime.directory.ownUpcomingFacilityReservations(
              widget.school, room, cancel: cancel,
            ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Your upcoming reservations could not be verified',
        content: (data, page, refresh, _) => _List(
          count: data.reservations.isEmpty ? 4 : 3 + data.reservations.length,
          item: (context, index) => switch (index) {
            0 => _Heading('My upcoming reservations', room.label),
            1 => Text(
              '${_labelDateRange(context, data.from, data.to)} · School calendar dates\n'
              'Search time zone: ${data.windowTimezone}. Only your upcoming bookings are shown.',
            ),
            2 => _WorkspacePageStart(
              page: page, first: refresh, label: 'Refresh my upcoming reservations',
            ),
            _ when data.reservations.isEmpty => const Text(
              'You have no upcoming reservations in this window.',
            ),
            _ => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _FacilityReservationCard(data.reservations[index - 3]),
              if (widget.runtime.directory.canReviewOwnFacilityMove(widget.school, data, data.reservations[index - 3]))
                OutlinedButton(onPressed: () => setState(() {
                  _movePage = data;
                  _moveRow = data.reservations[index - 3];
                  _screen = _FacilityScreen.reschedule;
                }), child: const Text('Review same-room reschedule')),
            ]),
          },
        ),
      );

  Widget _maintenanceEntry(PrivateFacility record, {required bool own}) =>
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: () => setState(() {
            _selected = record;
            _screen = own
                ? _FacilityScreen.maintenance
                : _FacilityScreen.staffTriage;
          }),
          child: Text(
            own ? 'My maintenance requests' : 'Staff maintenance queue',
          ),
        ),
      );

  Widget _dates(FacilityScheduleProof proof) => _List(
    count: 2,
    item: (context, index) {
      if (index == 0) {
        return _Heading('Choose reservation dates', proof.record.label);
      }
      final format = MaterialLocalizations.of(context).formatMediumDate;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            'Enter up to 31 school calendar days, inclusive, between '
            '${format(proof.earliest)} and ${format(proof.latest)}.\n'
            'School time zone: ${proof.timezone}',
          ),
          _dateField(_start, 'First school date'),
          _dateField(_end, 'Last school date', last: true),
          if (_invalidRange)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Enter valid YYYY-MM-DD dates in the school’s range, in order and no more than 31 days inclusive.',
              ),
            ),
          FilledButton(
            onPressed: () => _readSchedule(proof),
            child: const Text('Show recorded reservations'),
          ),
        ],
      );
    },
  );

  Widget _dateField(
    TextEditingController controller,
    String label, {
    bool last = false,
  }) => TextField(
    controller: controller,
    maxLength: 10,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
    keyboardType: TextInputType.datetime,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: null,
  );

  Widget _schedule(
    FacilityScheduleSelection selection,
  ) => _WorkspacePager<({FacilitySchedulePage? page}), FacilityScheduleCursor>(
    load: (after, cancel) async {
      try {
        final data = await widget.runtime.directory.facilitySchedule(
          widget.school,
          selection,
          after: after,
          cancel: cancel,
        );
        return (page: data);
      } on DirectoryFailure catch (error) {
        if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
        return (page: null);
      }
    },
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Facility reservations could not be loaded',
    content: (result, page, first, next) {
      final data = result.page;
      if (data == null) {
        return Semantics(
          liveRegion: true,
          child: _Notice(
            'Reservation dates need a fresh check',
            'The school’s date or time zone may have changed. Review a new date range.',
            actions: [('Review dates again', _back)],
          ),
        );
      }
      return _List(
        count: data.reservations.length + 4,
        item: (context, index) {
          if (index == 0) {
            return _Heading('Recorded reservations', data.record.label);
          }
          if (index == 1) {
            return Text(
              '${_labelDateRange(context, selection.from, selection.to)}\n'
              'Date filter time zone: ${selection.timezone}\n'
              'Times below retain the offset and time zone recorded when booked.',
            );
          }
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh reservations',
            );
          }
          if (index == data.reservations.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.reservations.isEmpty
                  ? (page == 1
                        ? 'No reservations are recorded in this school date range.'
                        : 'No further reservations were found.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final row = data.reservations[index - 3];
          return _FacilityReservationCard(
            row,
            ownCancellation:
                row.state == FacilityReservationState.cancelled &&
                    widget.school.canCheckOwnFacilityCancellation
                ? _FacilityOwnCancellationCheck(
                    key: ObjectKey(row),
                    school: widget.school,
                    runtime: widget.runtime,
                    page: data,
                    row: row,
                  )
                : null,
          );
        },
      );
    },
  );
}

class _FacilityReservationCard extends StatelessWidget {
  const _FacilityReservationCard(this.reservation, {this.ownCancellation});
  final FacilityReservation reservation;
  final Widget? ownCancellation;

  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    String describe(FacilityBookingTime time) =>
        '${locale.formatMediumDate(time.schoolDay)}, '
        '${locale.formatTimeOfDay(TimeOfDay(hour: time.hour, minute: time.minute))} '
        '(${time.offset})';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Semantics(
              header: true,
              child: Text(
                reservation.state.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text('Starts: ${describe(reservation.starts)}'),
            Text('Ends: ${describe(reservation.ends)}'),
            Text('Booking time zone: ${reservation.bookingTimezone}'),
            ?ownCancellation,
          ],
        ),
      ),
    );
  }
}

class _FacilityOwnCancellationCheck extends StatefulWidget {
  const _FacilityOwnCancellationCheck({
    super.key,
    required this.school,
    required this.runtime,
    required this.page,
    required this.row,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FacilitySchedulePage page;
  final FacilityReservation row;

  @override
  State<_FacilityOwnCancellationCheck> createState() =>
      _FacilityOwnCancellationCheckState();
}

class _FacilityOwnCancellationCheckState
    extends State<_FacilityOwnCancellationCheck> {
  late final _session = widget.runtime.session;
  late final _account = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _request;
  String? _status;

  bool get _current =>
      mounted &&
      identical(_session, widget.runtime.session) &&
      _account == _session.generation &&
      _epoch == _session.protectedReadEpoch &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      widget.school.canCheckOwnFacilityCancellation;

  @override
  void initState() {
    super.initState();
    _session.addListener(_discardExpired);
  }

  void _discardExpired() {
    if (_current) return;
    _request?.cancel();
    _request = null;
    _status = null;
  }

  @override
  void didUpdateWidget(covariant _FacilityOwnCancellationCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.school, oldWidget.school) ||
        !identical(widget.runtime, oldWidget.runtime) ||
        !identical(widget.page, oldWidget.page) ||
        !identical(widget.row, oldWidget.row)) {
      _request?.cancel();
      _request = null;
      _status = null;
    }
  }

  @override
  void dispose() {
    _session.removeListener(_discardExpired);
    _request?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _request != null) return;
    final cancel = CancelToken();
    setState(() {
      _request = cancel;
      _status = null;
    });
    var matched = false;
    try {
      matched = await widget.runtime.directory.checkOwnFacilityCancellation(
        widget.school,
        widget.page,
        widget.row,
        cancel: cancel,
      );
    } catch (_) {
      // A denied or incomplete record has the same private neutral outcome.
    } finally {
      if (!cancel.isCancelled) cancel.cancel();
    }
    if (!_current || !identical(_request, cancel)) return;
    setState(() {
      _request = null;
      _status = matched
          ? 'A cancellation is recorded for your reservation.'
          : 'A cancellation for your reservation could not be verified.';
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) => !_current
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              OutlinedButton(
                onPressed: _request == null ? _check : null,
                child: const Text('Check if this was my reservation'),
              ),
              if (_request != null) const Text('Checking this reservation…'),
              if (_status case final text?)
                Semantics(liveRegion: true, child: Text(text)),
            ],
          ),
  );
}

class _FacilityCapacityView extends StatefulWidget {
  const _FacilityCapacityView({
    required this.school,
    required this.runtime,
    required this.room,
    required this.leave,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final PrivateFacility room;
  final VoidCallback leave;

  @override
  State<_FacilityCapacityView> createState() => _FacilityCapacityViewState();
}

class _FacilityCapacityViewState extends State<_FacilityCapacityView> {
  late final WorkspaceSession _session;
  late final WorkspaceRuntime _runtime;
  late final SchoolMembership _school;
  late final PrivateFacility _room;
  late final int _account;
  late final int _epoch;
  final _capacity = TextEditingController();
  CancelToken? _pending;
  FacilityCapacityReview? _review;
  FacilityCapacityOutcome? _outcome;
  String? _inputMessage;

  bool get _current =>
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.room, _room) &&
      _school.canReviewFacilityUnavailable &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _room = widget.room;
    _session = _runtime.session;
    _account = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_onSession);
  }

  void _onSession() {
    if (!mounted || _current) return;
    _pending?.cancel();
    setState(() {
      _pending = null;
      _review = null;
      _outcome = null;
      _capacity.clear();
    });
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _pending?.cancel();
    _capacity.dispose();
    super.dispose();
  }

  void _prepare() {
    if (!_current || _pending != null || _outcome != null) return;
    final raw = _capacity.text.trim();
    final value = RegExp(r'^[0-9]{1,5}$').stringMatch(raw) == raw
        ? int.tryParse(raw)
        : null;
    if (value == null || value < 1 || value > 10000) {
      setState(() => _inputMessage = 'Enter a whole number from 1 to 10,000.');
      return;
    }
    if (value == _room.capacity) {
      setState(
        () => _inputMessage =
            'That is the selected capacity. No change was sent.',
      );
      return;
    }
    final review = _runtime.directory.prepareFacilityCapacity(
      _school,
      _room,
      value,
    );
    FocusScope.of(context).unfocus();
    setState(() {
      _review = review;
      _inputMessage = review == null
          ? 'This room could not be reviewed.'
          : null;
    });
  }

  Future<void> _finish({required bool observe}) async {
    final review = _review;
    if (!_current ||
        review == null ||
        _pending != null ||
        (observe
            ? _outcome != FacilityCapacityOutcome.uncertain
            : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = await _runtime.directory.settleFacilityCapacity(
      _school,
      review,
      cancel: request,
      observe: observe,
    );
    if (!mounted || !_current || !identical(request, _pending)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    final permitted = _current && _outcome != FacilityCapacityOutcome.denied;
    final review = _review;
    final local = MaterialLocalizations.of(context);
    final message = !permitted
        ? 'The exact room capacity could not be verified.'
        : switch (_outcome) {
            FacilityCapacityOutcome.recorded =>
              'The exact catalogue record confirmed the configured capacity change.',
            FacilityCapacityOutcome.observed =>
              'The exact room currently records the reviewed capacity. This check does not establish who changed it.',
            FacilityCapacityOutcome.uncertain =>
              'The configured capacity change could not be confirmed.',
            FacilityCapacityOutcome.conflict ||
            FacilityCapacityOutcome.notSent =>
              'The reviewed capacity was not confirmed. Return to the exact room before making another review.',
            FacilityCapacityOutcome.denied || null => null,
          };
    return ListView(
      children: [
        if (permitted) ...[
          _Heading('Change configured room capacity', _room.label),
          Text(
            'Current configured capacity: ${local.formatDecimal(_room.capacity)}',
          ),
          const Text(
            'This changes the catalogue number only. It does not measure occupancy, '
            'certify safety or change bookings or room availability.',
          ),
          if (review == null && _outcome == null) ...[
            TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'New configured capacity',
              ),
            ),
            OutlinedButton(
              onPressed: _prepare,
              child: const Text('Review configured capacity'),
            ),
          ],
          if (review != null) ...[
            Text(
              'Reviewed configured capacity: ${local.formatDecimal(review.capacity)}',
            ),
            if (_pending == null && _outcome == null)
              FilledButton(
                onPressed: () => _finish(observe: false),
                child: const Text('Confirm configured capacity change'),
              ),
          ],
          if (_pending == null &&
              _outcome == FacilityCapacityOutcome.uncertain &&
              (review?.mayHaveSent ?? false))
            OutlinedButton(
              onPressed: () => _finish(observe: true),
              child: const Text('Check current room capacity'),
            ),
          if (_pending != null) const LinearProgressIndicator(),
        ],
        if (_inputMessage case final error?) Text(error),
        if (message != null) Semantics(liveRegion: true, child: Text(message)),
        OutlinedButton(
          onPressed: widget.leave,
          child: const Text('Back to facility details'),
        ),
      ],
    );
  }
}

class _OwnFacilityMovePane extends StatefulWidget {
  const _OwnFacilityMovePane({required this.school, required this.runtime, required this.page, required this.row, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final OwnUpcomingFacilities page;
  final FacilityReservation row;
  final VoidCallback close;
  @override
  State<_OwnFacilityMovePane> createState() => _OwnFacilityMovePaneState();
}
class _OwnFacilityMovePaneState extends State<_OwnFacilityMovePane> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _page = widget.page;
  late final _row = widget.row;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  final _start = TextEditingController(), _end = TextEditingController();
  CancelToken? _pending;
  ReviewedOwnFacilityMove? _review;
  FacilityMoveOutcome? _outcome;
  bool _unavailable = false;
  bool get _current => mounted && identical(_school, widget.school) && identical(_runtime, widget.runtime) &&
      identical(_row, widget.row) && _school.canReadOwnUpcomingFacilities &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;
  @override
  void initState() {
    super.initState();
    _session.addListener(_privacy);
  }
  void _forget() {
    _pending?.cancel();
    _pending = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _start.clear();
    _end.clear();
    _unavailable = false;
  }
  void _privacy() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _OwnFacilityMovePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _forget();
  }
  @override
  void dispose() {
    _session.removeListener(_privacy);
    _forget();
    _start.dispose();
    _end.dispose();
    super.dispose();
  }
  Future<void> _prepare() async {
    if (!_current || _pending != null || _review != null || _outcome != null) return;
    final request = CancelToken(), start = _start.text, end = _end.text;
    setState(() { _pending = request; _unavailable = false; _start.clear(); _end.clear(); });
    ReviewedOwnFacilityMove? review;
    try {
      review = await _runtime.directory.prepareOwnFacilityMove(_school, _page, _row, start, end, cancel: request);
    } catch (_) {
      // The exact native same-room review is mandatory.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() { _pending = null; _review = review; _unavailable = review == null; });
  }
  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != FacilityMoveOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly ? await _runtime.directory.checkOwnFacilityMove(_school, review, cancel: request)
      : await _runtime.directory.confirmOwnFacilityMove(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      if (outcome != FacilityMoveOutcome.uncertain) { review.forget(); _review = null; }
    });
  }
  Widget _dateTime(TextEditingController input, String label) => TextField(
    controller: input, maxLength: 25, autocorrect: false, enableSuggestions: false,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DDTHH:mm:00+HH:mm'));
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Reviewed own same-room reservation reschedule'),
      Text(_page.record.label),
      const Text('Review a destination in the same exact room. Native review is not a hold or availability guarantee and does not send a notification.'),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking exact room reservation')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          FacilityMoveOutcome.recorded => 'The exact historical reservation replacement receipt and read-back were verified.',
          FacilityMoveOutcome.observed => 'The exact recorded replacement was observed. This does not identify which request recorded it.',
          FacilityMoveOutcome.notSent => 'No replacement request was sent from this review.',
          FacilityMoveOutcome.uncertain => 'The replacement could not be confirmed. It may already be recorded. Check the original reviewed receipt only; do not resend.',
        })),
        if (outcome == FacilityMoveOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true), child: const Text('Check exact recorded room replacement only'))
        else if (outcome != FacilityMoveOutcome.notSent)
          const Text('Historical replacement does not prove current occupancy, availability or an active upcoming booking.'),
      ] else if (review != null) ...[
        Text('Original: ${review.sourceStart} → ${review.sourceEnd}'),
        Text('Original booking zone: ${review.sourceZone}'),
        Text('Reviewed destination: ${review.targetStart} → ${review.targetEnd}'),
        Text('Destination school zone: ${review.targetZone}'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact same-room reschedule')),
        OutlinedButton(onPressed: () => setState(() { review.forget(); _review = null; }), child: const Text('Cancel reschedule review')),
      ] else ...[
        _FacilityReservationCard(_row),
        Text('Current school time zone: ${_page.windowTimezone}. Enter each local timestamp with its explicit UTC offset; do not use the device time zone.'),
        _dateTime(_start, 'Destination start with offset'),
        _dateTime(_end, 'Destination end with offset'),
        FilledButton(onPressed: _prepare, child: const Text('Review exact destination interval')),
        if (_unavailable) const Text('The exact original or destination could not be verified. No replacement request was sent.'),
      ],
      OutlinedButton(onPressed: widget.close, child: const Text('Back to refreshed upcoming reservations')),
    ]);
  }
}


class _FacilityRoomCreatePane extends StatefulWidget {
  const _FacilityRoomCreatePane({required this.school, required this.runtime,
    required this.category, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final FacilityCategory category;
  final VoidCallback close;
  @override
  State<_FacilityRoomCreatePane> createState() => _FacilityRoomCreatePaneState();
}

class _FacilityRoomCreatePaneState extends State<_FacilityRoomCreatePane> {
  final _code = TextEditingController();
  final _label = TextEditingController();
  final _capacity = TextEditingController();
  final _life = CancelToken();
  FacilityRoomCreationReview? _review;
  FacilityRoomCreationOutcome? _outcome;
  bool _busy = false, _failed = false;
  bool get _live => mounted && !_life.isCancelled &&
      widget.runtime.directory.canCreateFacilityRoom(widget.school, widget.category);

  @override
  void dispose() {
    _life.cancel();
    _review = null;
    _code.dispose();
    _label.dispose();
    _capacity.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    if (!_live || _busy || _review != null || _outcome != null) return;
    final capacity = int.tryParse(_capacity.text);
    if (capacity == null || capacity.toString() != _capacity.text) {
      setState(() => _failed = true);
      return;
    }
    setState(() { _busy = true; _failed = false; });
    FacilityRoomCreationReview? review;
    try {
      review = await widget.runtime.directory.reviewFacilityRoomCreation(
        widget.school, widget.category, _code.text, _label.text, capacity, cancel: _life);
    } catch (_) {
      // A failed review must not send a mutation.
    }
    if (!_live) return;
    setState(() { _busy = false; _review = review; _failed = review == null; });
  }

  Future<void> _confirm() async {
    final review = _review;
    if (!_live || _busy || review == null || _outcome != null) return;
    setState(() => _busy = true);
    final outcome = await widget.runtime.directory.confirmFacilityRoomCreation(
      widget.school, review, cancel: _life);
    if (!_live) return;
    setState(() {
      _busy = false; _review = null; _outcome = outcome;
      _code.clear(); _label.clear(); _capacity.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_live) return const SizedBox.shrink();
    final review = _review;
    final outcome = _outcome;
    return _List(count: 1, item: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading('Review one facility room', widget.category.label),
        const Text('Catalogue metadata only. This does not establish physical occupancy or reserve a room.'),
        if (_busy) const LinearProgressIndicator(),
        if (_failed) const Text('Room details or current access could not be verified. No room was submitted.'),
        if (outcome != null)
          Text(switch (outcome) {
            FacilityRoomCreationOutcome.recorded => 'Exact room catalogue record verified.',
            FacilityRoomCreationOutcome.uncertain => 'Creation could not be confirmed. Do not resend this request.',
            FacilityRoomCreationOutcome.notSent => 'No new creation was sent.',
          })
        else if (review != null) ...[
          Text('Review ${review.code} · ${review.label} · configured capacity ${review.capacity}.'),
          FilledButton(onPressed: _busy ? null : _confirm,
            child: const Text('Confirm creation of this exact room')),
          TextButton(onPressed: _busy ? null : () => setState(() => _review = null),
            child: const Text('Edit reviewed room')),
        ] else ...[
          TextField(controller: _code, enabled: !_busy, decoration: const InputDecoration(labelText: 'Room code (uppercase)')),
          TextField(controller: _label, enabled: !_busy, decoration: const InputDecoration(labelText: 'Room label')),
          TextField(controller: _capacity, enabled: !_busy, decoration: const InputDecoration(labelText: 'Configured capacity')),
          FilledButton(onPressed: _busy ? null : _prepare, child: const Text('Review room details')),
        ],
        OutlinedButton(onPressed: widget.close, child: const Text('Back to facility catalogue')),
      ],
    ));
  }
}
