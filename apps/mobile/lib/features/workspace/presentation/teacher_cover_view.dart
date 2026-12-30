part of 'workspace_screen.dart';

class _OwnTeacherCoverView extends StatefulWidget {
  const _OwnTeacherCoverView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_OwnTeacherCoverView> createState() => _OwnTeacherCoverViewState();
}

class _OwnTeacherCoverViewState extends State<_OwnTeacherCoverView> {
  TeacherCoverDates? _dates;
  OwnTeacherCover? _selected;
  TeacherCoverWindow? _profileWindow;

  bool _back() {
    if (_profileWindow != null) {
      setState(() => _profileWindow = null);
      return true;
    }
    if (_selected != null) {
      _closeOccurrence();
      return true;
    }
    if (_dates == null) return false;
    _changeDates();
    return true;
  }

  void _changeDates() => setState(() => _dates = null);

  void _closeOccurrence() => setState(() => _selected = null);

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final dates = _dates;
    final profileWindow = _profileWindow;
    if (profileWindow != null) {
      return _CoverPreferencePanel(
        school: school, runtime: runtime, window: profileWindow,
        onBack: () => setState(() => _profileWindow = null),
      );
    }
    if (dates == null) {
      return _WorkspacePager<TeacherCoverWindow, Never>(
        load: (_, cancel) =>
            runtime.directory.teacherCoverWindow(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Teacher cover access could not be verified',
        content: (window, page, first, _) => window.profileEnabled
            ? _TeacherCoverDatePicker(
                school: school,
                window: window,
                onReview: (dates) => setState(() => _dates = dates),
                onPreference: () => setState(() => _profileWindow = window),
              )
            : _List(
                count: 4,
                item: (_, index) => switch (index) {
                  0 => _Heading('My teacher cover', school.displayName),
                  1 => const Text(
                    'Your cover profile is not enabled.',
                  ),
                  2 => OutlinedButton(
                    onPressed: () => setState(() => _profileWindow = window),
                    child: const Text('Review cover preference'),
                  ),
                  _ => _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh cover access',
                  ),
                },
              ),
      );
    }
    final selected = _selected;
    if (selected != null) {
      return _AcademicBrowse<OwnTeacherCover>(
        key: ObjectKey(selected),
        title: 'Cover occurrence',
        subtitle: school.displayName,
        empty: 'This occurrence could not be verified as your confirmed cover.',
        load: (cancel) async {
          final fresh = await runtime.directory.recheckOwnTeacherCover(
            school,
            dates,
            selected,
            cancel: cancel,
          );
          return [?fresh];
        },
        signOut: runtime.session.signOut,
        refreshLabel: 'Recheck this occurrence',
        headerAction: Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: _closeOccurrence,
            child: const Text('Back to cover list'),
          ),
        ),
        row: (_, fresh) => _OwnCoverCard(fresh),
      );
    }
    return _WorkspacePager<({TeacherCoverPage? data}), TeacherCoverCursor>(
      load: (after, cancel) async {
        try {
          final data = await runtime.directory.myTeacherCover(
            school,
            dates,
            after: after,
            cancel: cancel,
          );
          return (data: data);
        } on DirectoryFailure catch (error) {
          if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
          return (data: null);
        }
      },
      signOut: runtime.session.signOut,
      errorTitle: 'Confirmed teacher cover could not be loaded',
      content: (result, page, first, next) {
        final data = result.data;
        if (data == null) {
          return Semantics(
            liveRegion: true,
            child: _Notice(
              'Cover dates need to be refreshed',
              'Choose dates using the school’s current calendar.',
              actions: [('Change cover dates', _changeDates)],
            ),
          );
        }
        return _List(
          count: data.occurrences.length + 5,
          item: (context, index) {
            if (index == 0) {
              return _Heading('My confirmed cover', school.displayName);
            }
            if (index == 1) {
              return Text(
                '${_labelDateRange(context, dates.from, dates.to)} · School dates',
              );
            }
            if (index == 2) {
              return Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: _changeDates,
                  child: const Text('Change cover dates'),
                ),
              );
            }
            if (index == 3) {
              return _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh confirmed cover',
              );
            }
            if (index == data.occurrences.length + 4) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.occurrences.isEmpty
                    ? (page == 1
                          ? 'No confirmed cover is visible for these dates.'
                          : 'No more confirmed cover was found.')
                    : null,
                onNext: data.next == null ? null : () => next(data.next!),
              );
            }
            final occurrence = data.occurrences[index - 4];
            return _OwnCoverCard(
              occurrence,
              onCheck: () => setState(() => _selected = occurrence),
            );
          },
        );
      },
    );
  }
}

class _OwnCoverCard extends StatelessWidget {
  const _OwnCoverCard(this.occurrence, {this.onCheck});
  final OwnTeacherCover occurrence;
  final VoidCallback? onCheck;

  @override
  Widget build(BuildContext context) {
    final day = MaterialLocalizations.of(
      context,
    ).formatFullDate(occurrence.coverOn);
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
                occurrence.subject,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text('Class: ${occurrence.classLabel}'),
            Text('$day (school date)'),
            Text(
              '${occurrence.startsAt} to ${occurrence.endsAt} · ${occurrence.timezone}',
            ),
            if (onCheck != null)
              OutlinedButton(
                onPressed: onCheck,
                child: const Text('Check this occurrence'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TeacherCoverDatePicker extends StatefulWidget {
  const _TeacherCoverDatePicker({
    required this.school,
    required this.window,
    required this.onReview,
    required this.onPreference,
  });
  final SchoolMembership school;
  final TeacherCoverWindow window;
  final ValueChanged<TeacherCoverDates> onReview;
  final VoidCallback onPreference;

  @override
  State<_TeacherCoverDatePicker> createState() =>
      _TeacherCoverDatePickerState();
}

class _TeacherCoverDatePickerState extends State<_TeacherCoverDatePicker> {
  late final _start = TextEditingController(
    text: widget.window.schoolTodayInput,
  );
  late final _end = TextEditingController(text: widget.window.schoolTodayInput);
  bool _invalid = false;

  void _review() {
    final dates = TeacherCoverDates.review(
      widget.window,
      _start.text,
      _end.text,
    );
    if (dates == null) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    widget.onReview(dates);
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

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
    onSubmitted: last ? (_) => _review() : null,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: null,
  );

  @override
  Widget build(BuildContext context) {
    final window = widget.window;
    return _List(
      count: 8,
      item: (_, index) => switch (index) {
        0 => _Heading('My teacher cover', widget.school.displayName),
        1 => Text(
          'School today: ${MaterialLocalizations.of(context).formatFullDate(window.schoolToday)}.\n'
          'Choose up to 31 school dates from ${_labelDateRange(context, window.earliest, window.latest)}.',
        ),
        2 => Text('School calendar time zone: ${window.currentTimezone}'),
        3 => _dateField(_start, 'First cover date'),
        4 => _dateField(_end, 'Last cover date', last: true),
        5 =>
          _invalid
              ? Semantics(
                  liveRegion: true,
                  child: Text(
                    'Enter dates in YYYY-MM-DD order within the displayed school range (up to 31 days).',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        6 => FilledButton(
          onPressed: _review,
          child: const Text('Show my confirmed cover'),
        ),
        _ => OutlinedButton(
          onPressed: widget.onPreference,
          child: const Text('Review cover preference'),
        ),
      },
    );
  }
}

class _CoverPreferencePanel extends StatefulWidget {
  const _CoverPreferencePanel({required this.school, required this.runtime,
      required this.window, required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final TeacherCoverWindow window;
  final VoidCallback onBack;

  @override
  State<_CoverPreferencePanel> createState() => _CoverPreferencePanelState();
}

class _CoverPreferencePanelState extends State<_CoverPreferencePanel> {
  final _life = CancelToken();
  CoverPreferenceReview? _review;
  CoverPreferenceOutcome? _outcome;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final review = await widget.runtime.directory.reviewCoverPreference(
        widget.school, widget.window, enabled: !widget.window.profileEnabled, cancel: _life);
      if (!mounted || _life.isCancelled) return;
      setState(() { _review = review; _busy = false; });
    } catch (_) {
      if (!mounted || _life.isCancelled) return;
      setState(() { _busy = false; });
    }
  }

  Future<void> _confirm() async {
    final review = _review;
    if (review == null || _busy || _outcome != null) return;
    setState(() { _busy = true; _review = null; });
    final outcome = await widget.runtime.directory.confirmCoverPreference(
      widget.school, review, cancel: _life);
    if (!mounted || _life.isCancelled) return;
    setState(() { _busy = false; _outcome = outcome; });
  }

  @override
  void dispose() {
    _life.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final review = _review;
    final outcome = _outcome;
    return _List(count: 5, item: (_, index) => switch (index) {
      0 => _Heading('Review cover preference', widget.school.displayName),
      1 => const Text('Your preference does not assign or cancel cover. Existing assignments remain subject to school rules.'),
      2 => Text(_busy ? 'Checking your private cover preference…' :
        outcome != null ? switch (outcome) {
          CoverPreferenceOutcome.recorded => 'Exact cover preference verified.',
          CoverPreferenceOutcome.uncertain => 'Cover preference could not be verified. No automatic retry.',
          CoverPreferenceOutcome.notSent => 'Cover preference change was not sent.',
        } : review == null ? 'Cover preference review is unavailable.' :
          review.enabled ? 'Enable my cover profile' : 'Disable my cover profile'),
      3 => review != null && !_busy ? FilledButton(
        onPressed: _confirm,
        child: const Text('Confirm this cover preference'),
      ) : const SizedBox.shrink(),
      _ => OutlinedButton(onPressed: widget.onBack, child: const Text('Back to cover')),
    });
  }
}
