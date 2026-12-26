part of 'workspace_screen.dart';

class _CurriculumObjectivesView extends StatefulWidget {
  const _CurriculumObjectivesView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_CurriculumObjectivesView> createState() =>
      _CurriculumObjectivesViewState();
}

class _CurriculumObjectivesViewState extends State<_CurriculumObjectivesView> {
  CurriculumYear? _year;
  CurriculumClass? _course;
  CurriculumTerm? _term;
  CurriculumSubject? _subject;
  CurriculumSelection? _selection;
  bool _draft = false;
  bool _author = false;
  bool _withdraw=false,_withdrawClosed=false;
  final _withdrawKey=GlobalKey<_CurriculumWithdrawalViewState>();
  void _retireWithdrawal(){
    _withdrawKey.currentState?._retire();
    _selection=null;_year=null;_course=null;_term=null;_subject=null;
    _draft=false;_author=false;_withdraw=false;_withdrawClosed=true;
  }
  List<CurriculumSubject>? _summarySubjects;

  @override
  void didUpdateWidget(covariant _CurriculumObjectivesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(_withdraw&&(!identical(oldWidget.school,widget.school)||!identical(oldWidget.runtime,widget.runtime)||
      !widget.school.canReviewCurriculumWithdrawal)){_retireWithdrawal();}
    if (_summarySubjects != null && (!identical(oldWidget.school,widget.school) ||
        !identical(oldWidget.runtime,widget.runtime) || !widget.school.canReadCurriculumObjectives)) {
      _summarySubjects = null;
      _year = null;
      _course = null;
      _term = null;
      _subject = null;
      _selection = null;
      _draft = false;
      _author = false;
    }
  }

  bool _back() {
    if(_withdraw){setState(_retireWithdrawal);return true;}
    if(_withdrawClosed){setState(()=>_withdrawClosed=false);return true;}
    if (_summarySubjects != null) {
      setState(() => _summarySubjects = null);
    } else if (_selection != null) {
      setState(() {
        _selection = null;
        _draft = false;
        _author = false;
      });
    } else if (_subject != null) {
      setState(() => _subject = null);
    } else if (_term != null) {
      setState(() => _term = null);
    } else if (_course != null) {
      setState(() => _course = null);
    } else if (_year != null) {
      setState(() => _year = null);
    } else {
      return false;
    }
    return true;
  }

  String _classLabel(CurriculumClass course) => course.section.trim().isEmpty
      ? course.label
      : '${course.label} · Section ${course.section}';

  static const _notice =
      'Planning objectives only. This selection does not confirm subject allocation, delivery, attendance, or learner progress.';

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final directory = runtime.directory;
    final publicationOnly=!school.canReadCurriculumObjectives;
    if(_withdrawClosed){
      return _Notice('Fresh curriculum selection required','Load an exact scope again. A genuinely unconfirmed request remains locked in this account session.',
        actions:[('Return to fresh curriculum selection',_back)]);
    }
    if (!school.canReadCurriculumObjectives&&!school.canReviewCurriculumWithdrawal){
      return const _Notice('Curriculum unavailable','Current curriculum authority could not be verified.');
    }
    if (_selection case final selection?) {
      if(_withdraw){
        return _CurriculumWithdrawalView(key:_withdrawKey,school:school,runtime:runtime,selection:selection,
          onClose:(){
            if(mounted&&_withdraw&&identical(_selection,selection)&&identical(widget.school,school)&&
              identical(widget.runtime,runtime)){setState(_retireWithdrawal);}
          });
      }
      if(publicationOnly)return const _Notice('Curriculum unavailable','Select a fresh exact publication pointer.');
      if (_author) {
        return _CurriculumAuthorView(school: school, runtime: runtime,
            selection: selection, close: _back);
      }
      if (_draft) return _draftReview(selection);
      return _published(selection);
    }
    final year = _year;
    final course = _course;
    final term = _term;
    final subject = _subject;
    final summarySubjects = _summarySubjects;
    if (course != null && term != null && summarySubjects != null &&
        school.canReadCurriculumObjectives) {
      return _SelectedCurriculumPublicationSummaryView(
        school:school,runtime:runtime,course:course,term:term,subjects:summarySubjects,
        onBack:_back,
      );
    }
    if (course != null && term != null && subject != null) {
      final selected = CurriculumSelection.review(course, term, subject);
      final items=<Widget>[
        _Heading('Review curriculum selection',school.displayName),
        _contextCard(course,term,subject),
        const Text(_notice),
        if(!publicationOnly)
          FilledButton(onPressed:selected==null?null:()=>setState(()=>_selection=selected),
            child:const Text('View published objectives')),
        if(!publicationOnly&&school.canReviewCurriculumDraft)
          OutlinedButton(onPressed:selected==null?null:()=>setState((){_draft=true;_selection=selected;}),
            child:const Text('Review exact staff draft')),
        if(!publicationOnly&&school.canAuthorCurriculumDraft)
          OutlinedButton(onPressed:selected==null?null:()=>setState((){_author=true;_selection=selected;}),
            child:const Text('Author exact curriculum draft')),
        if(school.canReviewCurriculumWithdrawal)
          OutlinedButton(onPressed:selected==null?null:()=>setState((){_withdraw=true;_selection=selected;}),
            child:const Text('Review publication withdrawal (metadata only)')),
        OutlinedButton(onPressed:_back,child:const Text('Change subject')),
      ];
      return _List(count:items.length,item:(_,index)=>items[index]);
    }
    if (course != null && term != null) {
      return _CurriculumKnownSubjectPicker(
        key:ValueKey((school,runtime,course,term,publicationOnly)),
        publicationOnly:publicationOnly,
        school:school,runtime:runtime,course:course,term:term,
        openSubject:(item)=>setState(()=>_subject=item),
        openSummary:(rows) {
          if (mounted && identical(widget.school,school) && identical(widget.runtime,runtime) &&
              identical(_course,course) && identical(_term,term) && school.canReadCurriculumObjectives) {
            setState(()=>_summarySubjects=rows);
          }
        },
      );
    }
    if (course != null) {
      return _AcademicBrowse<CurriculumTerm>(
        title: 'Choose academic term',
        subtitle: '${course.year.label} · ${_classLabel(course)}',
        empty: 'No terms are configured for this academic year.',
        load: (cancel) =>
            directory.curriculumTerms(school, course, cancel: cancel,publicationOnly:publicationOnly),
        signOut: runtime.session.signOut,
        row: (context, item) => _pick(
          item.label,
          _labelDateRange(context, item.startsOn, item.endsOn),
          () => setState(() => _term = item),
        ),
      );
    }
    if (year != null) {
      return _AcademicBrowse<CurriculumClass>(
        title: 'Choose configured class',
        subtitle: '${school.displayName} · ${year.label}',
        empty: 'No classes are configured for this academic year.',
        load: (cancel) =>
            directory.curriculumClasses(school, year, cancel: cancel,publicationOnly:publicationOnly),
        signOut: runtime.session.signOut,
        row: (_, item) => _pick(
          _classLabel(item),
          null,
          () => setState(() => _course = item),
        ),
      );
    }
    return _AcademicBrowse<CurriculumYear>(
      title: 'Choose academic year',
      subtitle: '${school.displayName} · Published curriculum objectives',
      empty: 'No academic years are configured for this school.',
      load: (cancel) => directory.curriculumYears(school, cancel: cancel,publicationOnly:publicationOnly),
      signOut: runtime.session.signOut,
      row: (context, item) => _pick(
        item.label,
        _labelDateRange(context, item.startsOn, item.endsOn),
        () => setState(() => _year = item),
      ),
    );
  }

  Widget _pick(String label, String? subtitle, VoidCallback open) => Card(
    child: ListTile(
      title: Text(label),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: open,
    ),
  );

  Widget _contextCard(
    CurriculumClass course,
    CurriculumTerm term,
    CurriculumSubject subject,
  ) => Card(
    child: ListTile(
      title: Text('${subject.label} · ${subject.code}'),
      subtitle: Text(
        '${course.year.label} · ${term.label}\n${_classLabel(course)}',
      ),
    ),
  );

  Widget _published(
    CurriculumSelection selection,
  ) => _WorkspacePager<({PublishedCurriculumObjectives? snapshot}), Never>(
    load: (_, cancel) async => (
      snapshot: await widget.runtime.directory.publishedCurriculumObjectives(
        widget.school,
        selection,
        cancel: cancel,
      ),
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Published curriculum objectives could not be verified',
    content: (result, page, first, _) {
      final texts = result.snapshot?.text ?? const <String>[];
      return _List(
        count: texts.isEmpty ? 5 : 4 + texts.length,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Published curriculum objectives',
              widget.school.displayName,
            );
          }
          if (index == 1) {
            return _contextCard(
              selection.course,
              selection.term,
              selection.subject,
            );
          }
          if (index == 2) return const Text(_notice);
          if (index == 3) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh published objectives',
            );
          }
          if (texts.isEmpty) {
            return const Text(
              'No published objectives are available for this exact selection.',
            );
          }
          final number = index - 3;
          return Card(
            child: ListTile(title: Text('$number. ${texts[index - 4]}')),
          );
        },
      );
    },
  );

  Widget _draftReview(CurriculumSelection selection) =>
      _WorkspacePager<CurriculumDraftReview, Never>(
        load: (_, cancel) => widget.runtime.directory.reviewCurriculumDraft(
          widget.school,
          selection,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'A staff draft could not be verified',
        content: (draft, page, first, _) => _List(
          count: 4 + draft.objectives.length + (draft.canPublish || draft.publishAttempted ? 1 : 0),
          item: (_, index) => switch (index) {
            0 => _Heading('Staff curriculum draft', widget.school.displayName),
            1 => _contextCard(
              selection.course,
              selection.term,
              selection.subject,
            ),
            2 => Text(
              draft.matchesPublished
                  ? 'This draft matches the currently published snapshot.'
                  : draft.canPublish
                    ? 'At review, this draft was not the currently published snapshot.'
                    : 'This draft is not the currently published snapshot.',
            ),
            3 => _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh staff draft',
            ),
            _ when draft.publishAttempted && index == 4 + draft.objectives.length =>
              const Text('A publication request was already attempted in this account session. Inspect the reviewed pointer; no resend is offered.'),
            _ when draft.canPublish && index == 4 + draft.objectives.length =>
              _CurriculumPublishControl(key: ObjectKey(draft), school: widget.school,
                  runtime: widget.runtime, selection: selection, draft: draft),
            _ => Card(
              child: ListTile(
                title: Text('${index - 3}. ${draft.objectives[index - 4]}'),
              ),
            ),
          },
        ),
      );
}

class _CurriculumPublishControl extends StatefulWidget {
  const _CurriculumPublishControl({super.key, required this.school,
      required this.runtime, required this.selection, required this.draft});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final CurriculumSelection selection;
  final CurriculumDraftReview draft;

  @override
  State<_CurriculumPublishControl> createState() => _CurriculumPublishControlState();
}

class _CurriculumPublishControlState extends State<_CurriculumPublishControl> {
  late final _school = widget.school;
  late final _selection = widget.selection;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  ReviewedCurriculumPublishOutcome? _outcome;
  bool _confirmation = false;

  bool get _current => mounted && identical(widget.school, _school) &&
      identical(widget.selection, _selection) && identical(widget.runtime, _runtime) &&
      _school.canPublishCurriculumDraft &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _generation == _session.generation && _epoch == _session.protectedReadEpoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _outcome = null;
    _confirmation = false;
  }

  void _privacyChanged() {
    if (mounted && !_current) setState(_clear);
  }

  @override
  void didUpdateWidget(covariant _CurriculumPublishControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _clear();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (!_current || !_confirmation || _pending != null || _outcome != null) return;
    final request = CancelToken();
    setState(() => _pending = request);
    final result = await widget.runtime.directory.publishReviewedCurriculumDraft(
        widget.school, widget.selection, widget.draft, cancel: request);
    if (!_current || !identical(request, _pending) || request.isCancelled) return;
    setState(() {
      _pending = null;
      _outcome = result;
      _confirmation = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final outcome = _outcome;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking exact publication')
      else if (outcome != null)
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          ReviewedCurriculumPublishOutcome.recorded =>
            'Exact curriculum snapshot publication recorded and matching published pointer observed.',
          ReviewedCurriculumPublishOutcome.notSent =>
            'No publish request was sent. Refresh the exact draft before further review.',
          ReviewedCurriculumPublishOutcome.uncertain =>
            'Publication could not be confirmed. The request may have committed. '
            'Refresh the exact staff draft to inspect the recorded pointer. Do not resend.',
        }))
      else if (_confirmation) ...[
        const Text('Confirm publication of the exact objectives shown above for this selected '
            'school, academic year, term, class and subject. The server rechecks the reviewer '
            'and the draft revision. This does not establish delivery or learner progress.'),
        FilledButton(onPressed: _confirm, child: const Text('Confirm publish this exact draft')),
        OutlinedButton(onPressed: () => setState(() => _confirmation = false),
            child: const Text('Keep reviewing draft')),
      ] else
        OutlinedButton(onPressed: () => setState(() => _confirmation = true),
            child: const Text('Review exact curriculum publication')),
    ]);
  }
}

class _CurriculumAuthorView extends StatefulWidget {
  const _CurriculumAuthorView({required this.school, required this.runtime,
      required this.selection, required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final CurriculumSelection selection;
  final VoidCallback close;
  @override
  State<_CurriculumAuthorView> createState() => _CurriculumAuthorViewState();
}

class _CurriculumAuthorViewState extends State<_CurriculumAuthorView> {
  final _editor = TextEditingController();
  late final _school = widget.school;
  late final _selection = widget.selection;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _generation = _session.generation;
  late final _epoch = _session.protectedReadEpoch;
  CancelToken? _pending;
  ReviewedCurriculumAuthorDraft? _review;
  List<String>? _confirmed;
  ReviewedCurriculumAuthorOutcome? _outcome;
  bool _failed = false, _invalidText = false;

  bool get _current => mounted && identical(widget.school, _school) &&
      identical(widget.selection, _selection) && identical(widget.runtime, _runtime) &&
      _school.canAuthorCurriculumDraft &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation == _generation && _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _session.addListener(_privacyChanged);
  }
  void _clear() {
    _pending?.cancel();
    _pending = null;
    _review = null;
    _confirmed = null;
    _outcome = null;
    _failed = false;
    _invalidText = false;
    _editor.clear();
  }
  void _privacyChanged() {
    if (mounted && !_current) setState(_clear);
  }
  @override
  void didUpdateWidget(covariant _CurriculumAuthorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _clear();
  }

  @override
  void dispose() {
    _session.removeListener(_privacyChanged);
    _clear();
    _editor.dispose();
    super.dispose();
  }
  Future<void> _reviewDraft() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() {
      _clear();
      _pending = request;
    });
    ReviewedCurriculumAuthorDraft? review;
    try {
      review = await widget.runtime.directory.reviewCurriculumAuthorDraft(widget.school,
          widget.selection, cancel: request);
    } catch (_) {
      // Missing or malformed evidence never authorizes an edit.
    }
    if (!_current || !identical(request, _pending) || request.isCancelled) return;
    setState(() {
      _pending = null;
      _review = review;
      _failed = review == null;
      _editor.text = review?.objectives.join('\n') ?? '';
    });
  }
  void _reviewText() {
    if (!_current || _pending != null || _review?.canRevise != true) return;
    final input = reviewedCurriculumAuthorText(_editor.text.split('\n'));
    setState(() {
      _confirmed = input;
      _invalidText = input == null;
    });
  }
  Future<void> _save() async {
    final review = _review, confirmed = _confirmed;
    if (!_current || _pending != null || review == null || confirmed == null) return;
    final request = CancelToken();
    setState(() => _pending = request);
    final result = await widget.runtime.directory.saveReviewedCurriculumAuthorDraft(
        widget.school, widget.selection, review, confirmed, cancel: request);
    if (!_current || !identical(request, _pending) || request.isCancelled) return;
    setState(() {
      _clear();
      _outcome = result;
    });
  }
  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final review = _review, confirmed = _confirmed, outcome = _outcome;
    final selection = widget.selection;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _Heading('Author exact curriculum draft', widget.school.displayName),
      Text('${selection.year.label} · ${selection.term.label}'),
      Text('${selection.course.label} · ${selection.course.section} · ${selection.subject.label} · ${selection.subject.code}'),
      const Text('Neutral planning objectives only. Never include names or personal details. '
          'This writes a new immutable private draft, does not publish it, and does not establish allocation or progress. '
          'Publication requires a different authorized reviewer. The server applies NFC text normalization.'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking exact curriculum draft')
      else if (outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          ReviewedCurriculumAuthorOutcome.recorded =>
            'Exact draft revision recorded and matching current private draft observed. Published pointer unchanged.',
          ReviewedCurriculumAuthorOutcome.notSent => 'No draft request sent. Review the current exact draft again.',
          ReviewedCurriculumAuthorOutcome.uncertain =>
            'Draft save could not be confirmed. It may have committed. Inspect the exact private draft; do not resend.',
        })),
        OutlinedButton(onPressed: _reviewDraft, child: const Text('Check current exact draft')),
      ] else if (review == null) ...[
        if (_failed)
          const Text('The current exact draft could not be verified. No author action is offered.'),
        OutlinedButton(onPressed: _reviewDraft, child: const Text('Check current exact draft')),
      ] else if (!review.canRevise) ...[
        Text(review.attempted
            ? 'A draft or publication request was already attempted for this exact selection. Inspect the recorded draft; no resend is offered.'
            : 'This draft revision cannot be advanced.'),
        for (final objective in review.objectives) Text(objective),
      ] else if (confirmed != null) ...[
        Text(review.firstDraft ? 'Confirm first draft for this exact selection.' :
            'Confirm replacement draft snapshot. Existing published pointer remains unchanged.'),
        for (final objective in confirmed) Text(objective),
        const Text('Only the exact confirmed ordered objectives are submitted. If canonical server readback differs, save will not be claimed as verified.'),
        FilledButton(onPressed: _save, child: const Text('Confirm save exact private draft')),
        OutlinedButton(onPressed: () => setState(() => _confirmed = null),
            child: const Text('Keep editing')),
      ] else ...[
        Text(review.firstDraft ? 'No draft returned for this exact authorized selection. The server checks revision zero before creation.' :
            'Existing exact draft reviewed. A new immutable draft revision replaces the draft pointer only.'),
        TextField(controller: _editor, minLines: 4, maxLines: 12, maxLength: 5771,
            decoration: const InputDecoration(labelText: 'One objective per line (1–12)')),
        if (_invalidText)
          const Text('Use 1–12 distinct plain objectives, up to 240 characters each, with no links, markup, controls or surrounding whitespace.'),
        OutlinedButton(onPressed: _reviewText, child: const Text('Review exact author text')),
      ],
      OutlinedButton(onPressed: widget.close, child: const Text('Back to review selection')),
    ]);
  }
}

/// Reuses the same authorized catalogue load as the original single-subject
/// picker. The summary entry receives that exact loaded list, never an
/// independently enumerated catalogue or preselected set.
class _CurriculumKnownSubjectPicker extends StatefulWidget {
  const _CurriculumKnownSubjectPicker({
    required super.key,required this.school,required this.runtime,
    required this.course,required this.term,required this.openSubject,required this.openSummary,
    this.publicationOnly=false,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final CurriculumClass course;
  final CurriculumTerm term;
  final ValueChanged<CurriculumSubject> openSubject;
  final ValueChanged<List<CurriculumSubject>> openSummary;
  final bool publicationOnly;
  @override
  State<_CurriculumKnownSubjectPicker> createState()=>_CurriculumKnownSubjectPickerState();
}

class _CurriculumKnownSubjectPickerState extends State<_CurriculumKnownSubjectPicker> {
  CancelToken? _request;
  late Future<(List<CurriculumSubject>?,Object?)> _records;
  @override
  void initState(){super.initState();_reload();}
  void _reload(){
    _request?.cancel();
    final token=_request=CancelToken();
    _records=Future<List<CurriculumSubject>>.sync(()=>widget.runtime.directory.curriculumSubjects(
      widget.school,widget.course,widget.term,cancel:token,publicationOnly:widget.publicationOnly)).then<(List<CurriculumSubject>?,Object?)>(
        (rows)=>(List<CurriculumSubject>.unmodifiable(rows),null),
        onError:(Object error,StackTrace _)=>(null,error));
  }
  @override
  void dispose(){_request?.cancel();super.dispose();}
  @override
  Widget build(BuildContext context)=>FutureBuilder(
    future:_records,builder:(_,snapshot){
      if(snapshot.connectionState!=ConnectionState.done)return const _Busy();
      final (known,error)=snapshot.requireData;
      if(error!=null){
        return _ErrorNotice(error,retry:()=>setState(_reload),signOut:widget.runtime.session.signOut);
      }
      final rows=known!;
      final showSummary=widget.school.canReadCurriculumObjectives&&rows.isNotEmpty;
      final headingCount=showSummary?2:1;
      return _List(count:headingCount+(rows.isEmpty?1:rows.length),item:(_,index){
        if(index==0)return _Heading('Choose configured subject','${widget.course.year.label} · ${widget.term.label}');
        if(showSummary&&index==1){
          return Align(alignment:AlignmentDirectional.centerStart,
            child:OutlinedButton(onPressed:()=>widget.openSummary(rows),
              child:const Text('Review selected published objective counts')));
        }
        if(rows.isEmpty)return const Text('No subjects are configured for this academic year.');
        final row=rows[index-headingCount];
        return Card(child:ListTile(title:Text(row.label),subtitle:Text(row.code),
          trailing:const Icon(Icons.chevron_right),onTap:()=>widget.openSubject(row)));
      });
    });
}
