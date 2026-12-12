part of 'workspace_screen.dart';

class _CanteenWorkspaceEntry extends StatefulWidget {
  const _CanteenWorkspaceEntry({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_CanteenWorkspaceEntry> createState() => _CanteenWorkspaceEntryState();
}

class _CanteenWorkspaceEntryState extends State<_CanteenWorkspaceEntry> {
  final _member = GlobalKey<_MemberCanteenViewState>();
  final _staff = GlobalKey<_StaffCanteenViewState>();
  bool _reviewStaff = false;

  bool _back() {
    if (!_reviewStaff) return _member.currentState?._back() ?? false;
    if (_staff.currentState?._back() ?? false) return true;
    setState(() => _reviewStaff = false);
    return true;
  }

  @override
  void didUpdateWidget(covariant _CanteenWorkspaceEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !widget.school.canReadStaffCanteen) {
      _reviewStaff = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    if (_reviewStaff && school.canReadStaffCanteen) {
      return _StaffCanteenView(key: _staff, school: school, runtime: runtime);
    }
    final member = _MemberCanteenView(
      key: _member,
      school: school,
      runtime: runtime,
    );
    if (!school.canReadStaffCanteen) return member;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: () => setState(() => _reviewStaff = true),
          child: const Text('Review staff meal schedules'),
        ),
        Expanded(child: member),
      ],
    );
  }
}

class _StaffCanteenView extends StatefulWidget {
  const _StaffCanteenView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffCanteenView> createState() => _StaffCanteenViewState();
}

class _StaffCanteenViewState extends State<_StaffCanteenView> {
  StaffCanteenCategory? _category;
  StaffCanteenMenu? _menu;
  StaffCanteenMenu? _archive;
  final _servingDateInput = TextEditingController();
  bool _lookupServingDate = false;
  String? _servingDate;
  ({StaffCanteenCursor after, int page})? _categoryPosition;
  ({StaffCanteenCursor after, int page})? _menuPosition;

  // Keep only an opaque navigation position, never a prior page's rows.
  Future<T> _readPage<T>(CancelToken cancel, Future<T> Function() read) async {
    try {
      return await read();
    } on DirectoryFailure catch (failure) {
      if (mounted &&
          !cancel.isCancelled &&
          (failure.kind == DirectoryFailureKind.forbidden ||
              failure.kind == DirectoryFailureKind.signInRequired)) {
        _categoryPosition = null;
        _menuPosition = null;
      }
      rethrow;
    }
  }


  @override
  void dispose() {
    _servingDateInput.dispose();
    super.dispose();
  }

  bool _back() {
    if (_archive != null) {
      setState(() => _archive = null);
    } else if (_servingDate != null) {
      setState(() => _servingDate = null);
    } else if (_lookupServingDate) {
      _servingDateInput.clear();
      setState(() => _lookupServingDate = false);
    } else if (_menu != null) {
      setState(() => _menu = null);
    } else if (_category != null) {
      setState(() {
        _category = null;
        _menuPosition = null;
      });
    } else {
      return false;
    }
    return true;
  }

  Widget _page(List<Widget> rows) =>
      _List(count: rows.length, item: (_, index) => rows[index]);

  Widget _schedule(StaffCanteenMenu menu) {
    final date = menu.servingOn.toIso8601String().split('T').first;
    return Text(
      '${menu.state.label} · $date · ${menu.startsAt}–${menu.endsAt} · ${menu.timezone}',
    );
  }

  Widget _servingDateLookup(StaffCanteenCategory category) {
    final date = _servingDate;
    if (date == null) {
      return _page([
        Text(category.label),
        const Text('Find a saved menu by school-local serving date.'),
        TextField(
          controller: _servingDateInput,
          decoration: const InputDecoration(
            labelText: 'School-local serving date',
            hintText: 'YYYY-MM-DD',
          ),
          onChanged: (_) => setState(() {}),
        ),
        OutlinedButton(
          onPressed: staffCanteenServingDateValid(_servingDateInput.text)
              ? () {
                  FocusScope.of(context).unfocus();
                  setState(() => _servingDate = _servingDateInput.text);
                }
              : null,
          child: const Text('Check serving date'),
        ),
      ]);
    }
    final runtime = widget.runtime;
    return _WorkspacePager<StaffCanteenServingDate, Never>(
      load: (_, cancel) => _readPage(
        cancel,
        () => runtime.directory.staffCanteenMenuOnDate(
          widget.school, category, date, cancel: cancel,
        ),
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Saved menu for this serving date could not be verified',
      content: (result, _, refresh, _) {
        final menu = result.menu;
        return _page([
          _Heading('Saved serving-date menu', date),
          if (menu == null)
            const Text('No current draft or published menu is recorded for this date.')
          else ...[
            Text(menu.categoryLabel),
            _schedule(menu),
            for (final food in result.foods) Text(food),
            const Text('Saved food names only. This does not verify service.'),
          ],
          OutlinedButton(
            onPressed: refresh,
            child: const Text('Check this serving date again'),
          ),
        ]);
      },
    );
  }

  Widget _archivedDisposition(
    StaffCanteenCategory category,
    StaffCanteenMenu menu,
  ) {
    final runtime = widget.runtime;
    final date = menu.servingOn.toIso8601String().split('T').first;
    return _WorkspacePager<StaffCanteenArchivedDisposition, Never>(
      key: ObjectKey(menu),
      load: (_, cancel) => _readPage(
        cancel,
        () => runtime.directory.staffCanteenArchivedDisposition(
          widget.school,
          category,
          menu,
          cancel: cancel,
        ),
      ),
      signOut: runtime.session.signOut,
      errorTitle:
          'The withdrawal disposition for this menu could not be verified',
      content: (disposition, _, refresh, _) => _page([
        _Heading('Recorded menu withdrawal', 'School-local date: $date'),
        Text(switch (disposition) {
          StaffCanteenArchivedDisposition.abandonedDraft => 'Draft abandoned',
          StaffCanteenArchivedDisposition.publishedThenWithdrawn =>
            'Published, then withdrawn',
        }),
        const Text(
          'This does not confirm whether meals were served or what members saw.',
        ),
        OutlinedButton(
          onPressed: refresh,
          child: const Text('Check this exact menu again'),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final category = _category;
    final selected = _menu;
    final Widget content;
    if (category == null) {
      content = _WorkspacePager<
        StaffCanteenPage<StaffCanteenCategory>,
        StaffCanteenCursor
      >(
        initialPosition: _categoryPosition,
        load: (after, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffCanteenCategories(
            school, after: after, cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Staff meal categories could not be verified',
        content: (page, number, first, next) => _page([
          const Text('Choose a meal category to review saved menus.'),
          for (final row in page.rows)
            ListTile(
              title: Text(row.label),
              subtitle: Text(row.enabled ? 'Enabled' : 'Disabled'),
              onTap: () => setState(() => _category = row),
            ),
          _WorkspacePageStart(
            page: number,
            first: () {
              _categoryPosition = null;
              first();
            },
            label: 'Refresh categories',
          ),
          _WorkspacePageEnd(
            page: number,
            empty: page.rows.isEmpty ? 'No categories on this page.' : null,
            onNext: page.next == null
                ? null
                : () {
                    final after = page.next!;
                    _categoryPosition = (after: after, page: number + 1);
                    next(after);
                  },
          ),
        ]),
      );
    } else if (_archive case final archived?) {
      content = _archivedDisposition(category, archived);
    } else if (_lookupServingDate) {
      content = _servingDateLookup(category);
    } else if (selected == null) {
      content = _WorkspacePager<
        StaffCanteenPage<StaffCanteenMenu>,
        StaffCanteenCursor
      >(
        initialPosition: _menuPosition,
        load: (after, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffCanteenMenus(
            school, category, after: after, cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Saved meal schedules could not be verified',
        content: (page, number, first, next) => _page([
          Text(category.label),
          OutlinedButton(
            onPressed: () => setState(() => _lookupServingDate = true),
            child: const Text('Find menu by serving date'),
          ),
          for (final row in page.rows)
            ListTile(
              title: Text(row.categoryLabel),
              subtitle: _schedule(row),
              onTap: () => setState(() => _menu = row),
            ),
          _WorkspacePageStart(
            page: number,
            first: () {
              _menuPosition = null;
              first();
            },
            label: 'Refresh menus',
          ),
          _WorkspacePageEnd(
            page: number,
            empty: page.rows.isEmpty ? 'No menus on this page.' : null,
            onNext: page.next == null
                ? null
                : () {
                    final after = page.next!;
                    _menuPosition = (after: after, page: number + 1);
                    next(after);
                  },
          ),
        ]),
      );
    } else {
      content = _WorkspacePager<StaffCanteenMenuDetail, Never>(
        load: (_, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffCanteenMenu(
            school, category, selected, cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'That exact saved menu could not be verified',
        content: (detail, _, _, _) {
          final menu = detail.menu;
          if ((!school.canPublishStaffCanteen &&
                  !school.canAbandonStaffCanteenDraft) ||
              menu.state != StaffCanteenMenuState.draft) {
            return _page([
              Text(menu.categoryLabel),
              _schedule(menu),
              if (menu.canCheckArchivedDisposition)
                OutlinedButton(
                  onPressed: () => setState(() => _archive = menu),
                  child: const Text('Check recorded withdrawal'),
                ),
              for (final food in detail.foods) Text(food),
              const Text('Saved food names only. No allergy or dietary advice.'),
            ]);
          }
          final date = menu.servingOn.toIso8601String().split('T').first;
          return _page([
            Text(menu.categoryLabel),
            ExpansionTile(
              title: const Text('Draft snapshot from when this page was opened'),
              children: [
                Text('$date · ${menu.startsAt}–${menu.endsAt} · ${menu.timezone}'),
                for (final food in detail.foods) Text(food),
                const Text('Saved food names only. No allergy or dietary advice.'),
              ],
            ),
            if (school.canPublishStaffCanteen)
              _StaffCanteenPublishAction(
                key: ValueKey((school, category, menu)),
                school: school,
                category: category,
                selected: menu,
                runtime: runtime,
              ),
            if (school.canAbandonStaffCanteenDraft)
              _StaffCanteenAbandonAction(
                key: ValueKey((school, category, menu, 'abandon')),
                school: school,
                category: category,
                selected: menu,
                runtime: runtime,
              ),
          ]);
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Staff meal schedules'),
        if ((!school.canPublishStaffCanteen &&
                !school.canAbandonStaffCanteenDraft) ||
            selected?.state != StaffCanteenMenuState.draft)
          const Text('Read-only saved menus. No changes are available here.'),
        if (category != null)
          OutlinedButton(
            onPressed: _back,
            child: Text(
              _archive != null
                  ? 'Back to this saved menu'
                  : _servingDate != null
                  ? 'Back to serving date entry'
                  : _lookupServingDate || selected != null
                  ? 'Back to saved menus'
                  : 'Back to meal categories',
            ),
          ),
        Expanded(child: content),
      ],
    );
  }
}
