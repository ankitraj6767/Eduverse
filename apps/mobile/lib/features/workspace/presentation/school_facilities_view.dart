part of 'workspace_screen.dart';

enum _FacilityScreen {
  categories,
  catalogue,
  detail,
  dates,
  schedule,
  maintenance,
  staffTriage,
  unavailable,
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
        case _FacilityScreen.detail:
          _selected = null;
          _screen = _FacilityScreen.catalogue;
        case _FacilityScreen.dates:
          _clearDates();
          _screen = _FacilityScreen.detail;
        case _FacilityScreen.schedule:
          _clearDates();
          _screen = _FacilityScreen.dates;
        case _FacilityScreen.unavailable:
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
      _FacilityScreen.detail => _record(_selected!, dateForm: false),
      _FacilityScreen.dates => _record(_selected!, dateForm: true),
      _FacilityScreen.schedule => _schedule(_range!),
      _FacilityScreen.unavailable => _reviewUnavailable(_selected!),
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
  }) => _List(
    count: data.rows.length + 3,
    item: (_, index) {
      if (index == 0) return _Heading(title, subtitle);
      if (index == 1) {
        return _WorkspacePageStart(page: page, first: first, label: refresh);
      }
      if (index == data.rows.length + 2) {
        return _WorkspacePageEnd(
          page: page,
          empty: data.rows.isEmpty ? empty : null,
          onNext: data.next == null ? null : () => next(data.next!),
        );
      }
      return tile(data.rows[index - 2]);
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
      return _List(
        count: ordinary + (canReviewUnavailable ? 1 : 0),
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
          _ when index == ordinary => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _selected = record;
                _screen = _FacilityScreen.unavailable;
              }),
              child: const Text('Review making room unavailable'),
            ),
          ),
          _ => _maintenanceEntry(
            record,
            own: index == 4 && widget.school.canReportFacilityMaintenance,
          ),
        },
      );
    },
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
