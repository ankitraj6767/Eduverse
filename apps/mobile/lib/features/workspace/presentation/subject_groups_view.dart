part of 'workspace_screen.dart';

class _SubjectGroupsView extends StatefulWidget {
  const _SubjectGroupsView({
    super.key,
    required this.school,
    required this.year,
    required this.runtime,
  });
  final SchoolMembership school;
  final SubjectGroupYear year;
  final WorkspaceRuntime runtime;

  @override
  State<_SubjectGroupsView> createState() => _SubjectGroupsViewState();
}

class _SubjectGroupsViewState extends State<_SubjectGroupsView> {
  SubjectGroupHeader? _selected;
  SubjectGroupDetail? _ordering, _retiring, _membership;
  bool _creating = false;
  final _order = GlobalKey<_PreparedSubjectGroupOrderState>();

  static const _qualification =
      'Configured grouping only. It does not record learner choices, enrollment, teacher assignments or teaching.';

  void _closeOrder() {
    if (mounted && _ordering != null) setState(() => _ordering = null);
  }

  void _clearCreation() {
    _creating = false;
    _selected = null;
    _ordering = null;
    _retiring = null;
  }

  void _clearMembership() {
    _membership = null;
    _clearCreation();
  }

  bool _back() {
    if (_membership != null) {
      setState(_clearMembership);
      return true;
    }
    if (_creating) {
      setState(_clearCreation);
      return true;
    }
    if (_retiring != null) {
      setState(() => _retiring = null);
      return true;
    }
    if (_ordering != null) {
      final order = _order.currentState;
      if (order == null) {
        _closeOrder();
      } else {
        order._back();
      }
      return true;
    }
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  @override
  void didUpdateWidget(covariant _SubjectGroupsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((_creating || _membership != null) && (!identical(widget.school, oldWidget.school) ||
        !identical(widget.year, oldWidget.year) ||
        !identical(widget.runtime, oldWidget.runtime))) {
      _clearMembership();
    }
  }

  @override
  void dispose() {
    _creating = false;
    _membership = null;
    _selected = null;
    _ordering = null;
    _retiring = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final year = widget.year;
    final runtime = widget.runtime;
    final selected = _selected;
    final ordering = _ordering;
    final retiring = _retiring;
    final membership = _membership;
    if (membership != null) {
      return _ReviewedSubjectGroupMembershipView(
        key: ObjectKey(membership),
        school: school,
        year: year,
        group: membership,
        runtime: runtime,
        close: () {
          if (mounted && identical(_membership, membership)) setState(_clearMembership);
        },
      );
    }
    if (_creating) {
      return _ReviewedSubjectGroupCreationView(
        key: ValueKey(('subject-group-creation', school, year, runtime)),
        school: school,
        year: year,
        runtime: runtime,
        close: () {
          if (mounted) setState(_clearCreation);
        },
      );
    }
    if (retiring != null) {
      return _PreparedGroupRetirement(key: ObjectKey(retiring), school: school,
          runtime: runtime, base: retiring, close: () => setState(() => _retiring = null));
    }
    if (ordering != null) {
      return _WorkspacePager<SubjectGroupDetail, Never>(
        key: ValueKey(ordering),
        load: (_, cancel) => runtime.directory.openSubjectGroupOrder(
          school,
          ordering,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact subject order could not be verified',
        content: (fresh, _, _, _) => _PreparedSubjectGroupOrder(
          key: _order,
          school: school,
          runtime: runtime,
          base: fresh,
          close: _closeOrder,
        ),
      );
    }
    if (selected != null) {
      return _WorkspacePager<SubjectGroupDetail, Never>(
        load: (_, cancel) => runtime.directory.subjectGroupDetail(
          school,
          year,
          selected,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact subject group could not be verified',
        content: (result, _, first, _) {
          final canReview =
              school.canConfigureSubjectGroupOrder &&
              !result.header.retired &&
              result.subjects.length > 1;
          final canRetire = runtime.directory.canReviewSubjectGroupRetirement(school, result);
          final canMembership = runtime.directory.canReviewSubjectGroupMembership(school, result);
          final membershipIndex = 5 + (canReview ? 1 : 0) + (canRetire ? 1 : 0);
          final start = membershipIndex + (canMembership ? 1 : 0);
          return _List(
            count: result.subjects.length + start,
            item: (context, index) {
              if (index == 0) return _Heading(result.header.label, year.label);
              if (index == 1) {
                return Text(
                  '${result.header.code} · '
                  '${result.header.retired ? 'Retired' : 'Active'}',
                );
              }
              if (index == 2) return const Text(_qualification);
              if (index == 3) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    onPressed: first,
                    child: const Text('Refresh exact subject group'),
                  ),
                );
              }
              if (index == 4) {
                return Semantics(
                  header: true,
                  child: const Text('Subjects in configured order'),
                );
              }
              if (canReview && index == 5) {
                return OutlinedButton(
                  onPressed: () => setState(() => _ordering = result),
                  child: const Text('Review subject order'),
                );
              }
              if (canRetire && index == (canReview ? 6 : 5)) {
                return OutlinedButton(onPressed: () => setState(() => _retiring = result),
                    child: const Text('Review subject group retirement'));
              }
              if (canMembership && index == membershipIndex) {
                return OutlinedButton(
                  onPressed: () {
                    if (mounted && identical(widget.school, school) &&
                        identical(widget.year, year) && identical(widget.runtime, runtime) &&
                        identical(_selected, selected) && _ordering == null &&
                        _retiring == null && _membership == null && !_creating &&
                        runtime.directory.canReviewSubjectGroupMembership(school, result)) {
                      setState(() => _membership = result);
                    }
                  },
                  child: const Text('Review subject membership change'),
                );
              }
              final item = result.subjects[index - start];
              return Card(
                child: ListTile(
                  title: Text('${index - start + 1}. ${item.label}'),
                  subtitle: Text(item.code),
                ),
              );
            },
          );
        },
      );
    }
    final canCreate = runtime.directory.canCreateSubjectGroup(school, year);
    final firstGroup = canCreate ? 4 : 3;
    return _WorkspacePager<SubjectGroupPage, SubjectGroupCursor>(
      load: (after, cancel) => runtime.directory.subjectGroups(
        school,
        year,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Subject groups could not be verified',
      content: (data, page, first, next) => _List(
        count: data.groups.length + firstGroup + 1,
        item: (context, index) {
          if (index == 0) return _Heading('Subject groups', year.label);
          if (index == 1) return const Text(_qualification);
          if (index == 2) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh subject groups',
            );
          }
          if (canCreate && index == 3) {
            return OutlinedButton(onPressed: () {
              if (mounted && identical(widget.school, school) &&
                  identical(widget.year, year) && identical(widget.runtime, runtime) &&
                  runtime.directory.canCreateSubjectGroup(school, year)) {
                setState(() {
                  _clearCreation();
                  _creating = true;
                });
              }
            }, child: const Text('Review creation of a new subject group'));
          }
          if (index == data.groups.length + firstGroup) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.groups.isEmpty
                  ? (page == 1
                        ? 'No configured subject groups are listed for this academic year.'
                        : 'No more subject groups are listed.')
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final group = data.groups[index - firstGroup];
          return Card(
            child: ListTile(
              title: Text(group.label),
              subtitle: Text(
                '${group.code} · ${group.retired ? 'Retired' : 'Active'}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() => _selected = group),
            ),
          );
        },
      ),
    );
  }
}

class _PreparedGroupRetirement extends StatefulWidget {
  const _PreparedGroupRetirement({super.key, required this.school, required this.runtime,
      required this.base, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SubjectGroupDetail base;
  final VoidCallback close;
  @override
  State<_PreparedGroupRetirement> createState() => _PreparedGroupRetirementState();
}

class _PreparedGroupRetirementState extends State<_PreparedGroupRetirement> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  ReviewedSubjectGroupRetirement? _review;
  SubjectGroupRetirementOutcome? _outcome;
  CancelToken? _pending;
  bool _failed = false;

  bool get _current => mounted && identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) && _school.canConfigureSubjectGroupOrder &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
    unawaited(_prepare());
  }
  void _forget() {
    _pending?.cancel();
    _pending = null;
    _review?.forget();
    _review = null;
    _outcome = null;
    _failed = false;
  }
  void _privacyChanged() {
    if (mounted && !_current) setState(_forget);
  }
  @override
  void didUpdateWidget(covariant _PreparedGroupRetirement oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current || !identical(widget.base, oldWidget.base)) _forget();
  }
  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _forget();
    super.dispose();
  }

  Future<void> _prepare() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() => _pending = request);
    ReviewedSubjectGroupRetirement? review;
    try {
      review = await _runtime.directory.reviewSubjectGroupRetirement(_school, widget.base, cancel: request);
    } catch (_) {
      // Stale or denied group review provides no action.
    }
    if (!_current || !identical(_pending, request)) {
      review?.forget();
      return;
    }
    setState(() {
      _pending = null;
      _review = review;
      _failed = review == null;
    });
  }

  Future<void> _confirm({bool checkOnly = false}) async {
    final review = _review;
    if (!_current || _pending != null || review == null ||
        (checkOnly ? _outcome != SubjectGroupRetirementOutcome.uncertain : _outcome != null)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    final outcome = checkOnly
        ? await _runtime.directory.checkSubjectGroupRetirement(_school, review, cancel: request)
        : await _runtime.directory.retireReviewedSubjectGroup(_school, review, cancel: request);
    if (!_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _outcome = outcome;
      if (outcome != SubjectGroupRetirementOutcome.uncertain) {
        review.forget();
        _review = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final base = widget.base, outcome = _outcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Terminal subject group retirement'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking exact group')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          SubjectGroupRetirementOutcome.recorded => 'The exact group retirement and frozen order are recorded and verified.',
          SubjectGroupRetirementOutcome.observed => 'The exact retired group and frozen order were observed. This check does not prove which attempt recorded it.',
          SubjectGroupRetirementOutcome.notSent => 'The current reviewed group could not be verified. No retirement was sent.',
          SubjectGroupRetirementOutcome.uncertain => 'The retirement could not be confirmed. It may already be recorded. Check exact recorded retirement only; do not resend.',
        })),
        if (outcome == SubjectGroupRetirementOutcome.uncertain)
          OutlinedButton(onPressed: () => _confirm(checkOnly: true),
              child: const Text('Check exact recorded retirement')),
      ] else if (_review != null) ...[
        _Heading(base.header.label, '${base.header.code} · Revision ${base.header.revision}'),
        const Text('Retirement is terminal. This code cannot be reused. The last configured subject order remains frozen. '
            'No learner choices, enrollment, timetable or teaching records are changed.'),
        for (var i = 0; i < base.subjects.length; i++)
          Text('${i + 1}. ${base.subjects[i].label} · ${base.subjects[i].code}'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm exact subject group retirement')),
      ] else if (_failed)
        const Text('The exact current group review could not be verified. No retirement was sent.'),
      OutlinedButton(onPressed: widget.close, child: const Text('Back to subject group')),
    ]);
  }
}
