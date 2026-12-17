part of 'workspace_screen.dart';

class _MemberCanteenView extends StatefulWidget {
  const _MemberCanteenView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_MemberCanteenView> createState() => _MemberCanteenViewState();
}

class _MemberCanteenViewState extends State<_MemberCanteenView> {
  CanteenDates? _dates;
  PublishedCanteenMenu? _selected;
  ({CanteenMenuCursor after, int page})? _menuPosition;

  bool _back() {
    if (_selected != null) {
      setState(() => _selected = null);
    } else if (_dates != null) {
      _changeDates();
    } else {
      return false;
    }
    return true;
  }

  void _changeDates() => setState(() {
    _dates = null;
    _selected = null;
    _menuPosition = null;
  });

  void _reviewDates(CanteenDates dates) => setState(() {
    _dates = dates;
    _selected = null;
    _menuPosition = null;
  });

  void _moveDates(CanteenDates previous, CanteenDates target) {
    if (!identical(_dates, previous) || _selected != null) return;
    _reviewDates(target);
  }

  Future<T?> _loadCurrent<T>(Future<T> Function() load) async {
    try {
      return await load();
    } on DirectoryFailure catch (error) {
      if (error.kind != DirectoryFailureKind.invalidDate) rethrow;
      return null;
    }
  }

  Widget _expired() => Semantics(
    liveRegion: true,
    child: _Notice(
      'Menu dates need to be refreshed',
      'Choose dates using the school’s current calendar.',
      actions: [('Change menu dates', _changeDates)],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final dates = _dates;
    final school = widget.school;
    final runtime = widget.runtime;
    if (dates == null) {
      return _WorkspacePager<MemberCanteenWindow, Never>(
        load: (_, cancel) =>
            runtime.directory.canteenWindow(school, cancel: cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'Canteen access could not be verified',
        content: (window, _, _, _) => _CanteenDatePicker(
          school: school,
          window: window,
          onReview: _reviewDates,
        ),
      );
    }
    if (_selected case final selected?) {
      return _WorkspacePager<({PublishedCanteenMenu? menu}), Never>(
        key: ObjectKey(selected),
        load: (_, cancel) async => (
          menu: await _loadCurrent(
            () => runtime.directory.publishedCanteenMenu(
              school,
              dates,
              selected,
              cancel: cancel,
            ),
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Published menu details could not be loaded',
        content: (result, page, first, _) {
          final menu = result.menu;
          if (menu == null) return _expired();
          return _List(
            count: menu.foods.length + 6,
            item: (context, index) => switch (index) {
              0 => _Heading(
                menu.category,
                '${school.displayName} · Published menu',
              ),
              1 => _WorkspacePageStart(
                page: page,
                first: first,
                label: 'Refresh menu details',
              ),
              2 => _CanteenServingDetails(menu),
              3 => Text(dates.disclaimer),
              4 => Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: _back,
                  child: const Text('Back to the menu list'),
                ),
              ),
              5 => Semantics(header: true, child: const Text('Planned foods')),
              _ => Card(child: ListTile(title: Text(menu.foods[index - 6]))),
            },
          );
        },
      );
    }

    return _WorkspacePager<({CanteenMenusPage? data}), CanteenMenuCursor>(
      key: ObjectKey(dates),
      initialPosition: _menuPosition,
      load: (after, cancel) async => (
        data: await _loadCurrent(
          () => runtime.directory.publishedCanteenMenus(
            school,
            dates,
            after: after,
            cancel: cancel,
          ),
        ),
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Published canteen menus could not be loaded',
      content: (result, page, first, next) {
        final data = result.data;
        if (data == null) return _expired();
        final previous = dates.adjacent(next: false);
        final following = dates.adjacent(next: true);
        return _List(
          count: data.menus.length + 6,
          item: (context, index) {
            if (index == 0) {
              return _Heading(
                'Published canteen menus',
                '${school.displayName} · Published schedules',
              );
            }
            if (index == 1) {
              return Text(
                '${_labelDateRange(context, dates.from, dates.to)} · School dates',
              );
            }
            if (index == 2) return Text(dates.disclaimer);
            if (index == 3) {
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _changeDates,
                    child: const Text('Change menu dates'),
                  ),
                  if (previous != null)
                    OutlinedButton(
                      onPressed: () => _moveDates(dates, previous),
                      child: const Text('Previous menu dates'),
                    ),
                  if (following != null)
                    OutlinedButton(
                      onPressed: () => _moveDates(dates, following),
                      child: const Text('Next menu dates'),
                    ),
                ],
              );
            }
            if (index == 4) {
              return _WorkspacePageStart(
                page: page,
                first: () {
                  _menuPosition = null;
                  first();
                },
                label: 'Refresh menus',
              );
            }
            if (index == data.menus.length + 5) {
              return _WorkspacePageEnd(
                page: page,
                empty: data.menus.isEmpty
                    ? (page == 1
                          ? 'No published menus are available for these dates.'
                          : 'No more published menus were found.')
                    : null,
                onNext: data.next == null
                    ? null
                    : () {
                        _menuPosition = (after: data.next!, page: page + 1);
                        next(data.next!);
                      },
              );
            }
            final menu = data.menus[index - 5];
            return Card(
              child: ListTile(
                title: Text(menu.category),
                subtitle: _CanteenServingDetails(menu),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  if (identical(_dates, dates) && _selected == null) {
                    setState(() => _selected = menu);
                  }
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _CanteenServingDetails extends StatelessWidget {
  const _CanteenServingDetails(this.menu);
  final PublishedCanteenMenu menu;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(
      context,
    ).formatFullDate(menu.servingOn);
    return Text(
      '$date (school date)\nServing: ${menu.opens} to ${menu.closes} · ${menu.servingTimezone}',
    );
  }
}

class _CanteenDatePicker extends StatefulWidget {
  const _CanteenDatePicker({
    required this.school,
    required this.window,
    required this.onReview,
  });
  final SchoolMembership school;
  final MemberCanteenWindow window;
  final ValueChanged<CanteenDates> onReview;

  @override
  State<_CanteenDatePicker> createState() => _CanteenDatePickerState();
}

class _CanteenDatePickerState extends State<_CanteenDatePicker> {
  late final _start = TextEditingController(
    text: widget.window.schoolTodayInput,
  );
  late final _end = TextEditingController(text: widget.window.schoolTodayInput);
  bool _invalid = false;

  void _review() {
    final dates = CanteenDates.review(widget.window, _start.text, _end.text);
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
      count: 7,
      item: (_, index) => switch (index) {
        0 => _Heading('Canteen menus', widget.school.displayName),
        1 => Text(
          'School today: ${MaterialLocalizations.of(context).formatFullDate(window.schoolToday)}.\n'
          'Choose up to 31 school dates from ${_labelDateRange(context, window.earliest, window.latest)}.',
        ),
        2 => Text(window.disclaimer),
        3 => _dateField(_start, 'First menu date'),
        4 => _dateField(_end, 'Last menu date', last: true),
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
        _ => FilledButton(
          onPressed: _review,
          child: const Text('Show published menus'),
        ),
      },
    );
  }
}
