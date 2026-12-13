part of 'workspace_screen.dart';

typedef _TransportHistoryDay = ({
  TransportTripWindow window,
  DateTime day,
  MemberRecordedTrips data,
});

class _MemberTransportTripsView extends StatefulWidget {
  const _MemberTransportTripsView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.child,
    this.returnToAssignedStop,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberTransportAccess access;
  final TransportChild? child;
  final VoidCallback? returnToAssignedStop;

  @override
  State<_MemberTransportTripsView> createState() =>
      _MemberTransportTripsViewState();
}

class _MemberTransportTripsViewState extends State<_MemberTransportTripsView> {
  final _date = TextEditingController();
  ({TransportTripWindow window, DateTime day})? _selected;
  bool _invalidInput = false;
  bool _schoolToday = false;

  @override
  void didUpdateWidget(covariant _MemberTransportTripsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.school.id != widget.school.id ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !identical(oldWidget.access, widget.access) ||
        !identical(oldWidget.child, widget.child)) {
      _selected = null;
      _schoolToday = false;
      _invalidInput = false;
    }
  }

  bool _returnToDay() {
    if (_selected == null && !_schoolToday) return false;
    setState(() {
      _selected = null;
      _schoolToday = false;
      _invalidInput = false;
    });
    return true;
  }

  void _open(TransportTripWindow window) {
    final day = window.parseServiceDay(_date.text);
    if (day == null) {
      setState(() => _invalidInput = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidInput = false;
      _selected = (window: window, day: day);
    });
  }

  void _openSchoolToday() {
    FocusScope.of(context).unfocus();
    setState(() {
      _invalidInput = false;
      _schoolToday = true;
    });
  }

  @override
  void dispose() {
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    final school = widget.school;
    final access = widget.access;
    final child = widget.child;
    final selected = _selected;
    final returnToStop = widget.returnToAssignedStop;
    final today = _schoolToday || returnToStop != null;
    if (selected == null && !today) {
      return _WorkspacePager<TransportTripWindow, Never>(
        load: (_, cancel) => runtime.directory.transportTripWindow(
          school,
          access,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'School transport date window could not be loaded',
        content: (window, _, _, _) => _List(
          count: 2,
          item: (context, index) {
            if (index == 0) {
              return _Heading('Recorded transport trips', school.displayName);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  '${_labelDateRange(context, window.earliestDay, window.schoolToday)}\nSchool time zone: ${window.timezone}',
                ),
                const Text(
                  'Choose the school-local service date. This is a record of school transport, not live tracking.',
                ),
                TextField(
                  controller: _date,
                  maxLength: 10,
                  keyboardType: TextInputType.datetime,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: null,
                  decoration: const InputDecoration(
                    labelText: 'Service date',
                    hintText: 'YYYY-MM-DD',
                  ),
                  onSubmitted: (_) => _open(window),
                ),
                if (_invalidInput)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Enter a school date within the displayed range in YYYY-MM-DD format.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed: () => _open(window),
                  child: const Text('Show recorded trips'),
                ),
                OutlinedButton(
                  onPressed: _openSchoolToday,
                  child: const Text('Check today’s recorded trips'),
                ),
              ],
            );
          },
        ),
      );
    }
    return _WorkspacePager<({_TransportHistoryDay? history}), Never>(
      load: (_, cancel) async {
        try {
          if (today) {
            final fresh = child == null
                ? await runtime.directory.ownRecordedTripsToday(
                    school,
                    access,
                    cancel: cancel,
                  )
                : await runtime.directory.linkedChildRecordedTripsToday(
                    school,
                    access,
                    child,
                    cancel: cancel,
                  );
            return (
              history: (
                window: fresh.window,
                day: fresh.window.schoolToday,
                data: fresh.data,
              ),
            );
          }
          final chosen = selected!;
          return (
            history: (
              window: chosen.window,
              day: chosen.day,
              data: await runtime.directory.memberTransportTrips(
                school,
                access,
                chosen.window,
                chosen.day,
                child: child,
                cancel: cancel,
              ),
            ),
          );
        } on DirectoryFailure catch (error) {
          if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
          return (history: null);
        }
      },
      signOut: runtime.session.signOut,
      errorTitle: 'Recorded trips could not be loaded',
      content: (result, page, first, _) {
        final history = result.history;
        if (history == null) {
          return Semantics(
            liveRegion: true,
            child: _Notice(
              'Service date is no longer available',
              returnToStop == null
                  ? 'Choose another date from the school’s current history window.'
                  : 'Return to the assigned stop to check again.',
              actions: returnToStop == null
                  ? [('Change service date', _returnToDay)]
                  : [('Back to assigned stop', returnToStop)],
            ),
          );
        }
        return _List(
          count: history.data.trips.length + 5,
          item: (context, index) {
            if (index == 0) {
              final name = history.data.verifiedChildName;
              return _Heading(
                'Recorded transport trips',
                name == null
                    ? school.displayName
                    : '${school.displayName} · $name',
              );
            }
            if (index == 1) {
              final localDate = MaterialLocalizations.of(
                context,
              ).formatFullDate(history.day);
              return Text(
                '$localDate\nSchool time zone: ${history.window.timezone}\nSchool records only. These entries are not live updates.',
              );
            }
            if (index == 2) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: returnToStop ?? () => _returnToDay(),
                  child: Text(
                    returnToStop == null
                        ? 'Change service date'
                        : 'Back to assigned stop',
                  ),
                ),
              );
            }
            if (index == 3) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: today
                    ? 'Refresh today’s recorded trips'
                    : 'Refresh recorded trips',
              );
            }
            if (index == history.data.trips.length + 4) {
              return _WorkspacePageEnd(
                page: page,
                empty: history.data.trips.isEmpty
                    ? (child != null
                          ? 'No recorded trips are available for this child on this school date.'
                          : today
                          ? 'No recorded trips are available for this school date.'
                          : 'No trips were recorded for this service date.')
                    : null,
                onNext: null,
              );
            }
            final trip = history.data.trips[index - 4];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        '${trip.direction.label} · ${trip.routeLabel}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text('Stop: ${trip.stopLabel}'),
                    Text('Scheduled time: ${trip.scheduledTime}'),
                    Text('Recorded trip state: ${trip.state.label}'),
                    Text('Recorded attendance: ${trip.attendance.label}'),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
