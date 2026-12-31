part of 'workspace_screen.dart';

// Author inspection is separate from deliberate blank DRAFT creation. No paper
// or answer-key request is made by opening the selected course or listing its quizzes.
class _AssignedQuizAuthorView extends StatefulWidget {
  const _AssignedQuizAuthorView({
    super.key,
    required this.school,
    required this.runtime,
    required this.course,
    required this.lease,
    required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffAssignedCourse course;
  final AccessLease lease;
  final VoidCallback onBack;

  @override
  State<_AssignedQuizAuthorView> createState() => _AssignedQuizAuthorViewState();
}

class _AssignedQuizAuthorViewState extends State<_AssignedQuizAuthorView> {
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final StaffAssignedCourse _course;
  late final AccessLease _lease;
  WorkspaceSession get _session => _runtime.session;
  CancelToken? _pending;
  StaffQuizAuthorPage? _page;
  StaffQuizAuthorPaper? _paper;
  VoidCallback? _unregister;
  Timer? _expiryCheck;
  bool _closed = false;
  bool _failed = false;
  bool _point = false;
  bool _preview = false;
  final Map<int, int> _previewChoices = {};
  bool _creation = false, _confirmed = false, _attempted = false, _invalidTitle = false;
  final _newTitle = TextEditingController();
  ReviewedAssignedQuizCreation? _creationReview;
  StaffQuizCreationOutcome? _creationOutcome;
  bool _append = false, _appendConfirmed = false, _appendAttempted = false, _invalidQuestion = false;
  final _prompt = TextEditingController();
  final _choices = List.generate(6, (_) => TextEditingController());
  int _choiceCount = 2, _correctIndex = -1;
  ReviewedAssignedQuizAppend? _appendReview;
  StaffQuizAppendOutcome? _appendOutcome;
  bool _publication=false,_publishConfirmed=false,_publishAttempted=false;
  ReviewedAssignedQuizPublication? _publishReview;
  StaffQuizPublicationOutcome? _publishOutcome;

  bool get _current => mounted && !_closed &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.course, _course) &&
      identical(widget.lease, _lease) &&
      _school.canReadAssignedQuizAuthorPaper &&
      _session.isCurrentBearer(_lease);

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _course = widget.course;
    _lease = widget.lease;
    try {
      _unregister = _session.registerAccessCleanup(_lease, _invalidate);
      // Expiry may occur without a session notification; do not wait for the
      // next tap to remove an already visible private answer key.
      _expiryCheck = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_current) {
          _invalidate();
        } else if (_preview && !(_paper?.isCurrent ?? false)) {
          _backToList();
        }
      });
    } on NoWorkspaceSession {
      _closed = true;
    }
  }

  @override
  void didUpdateWidget(covariant _AssignedQuizAuthorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_current) _invalidate();
  }

  void _dropOwned() {
    _pending?.cancel();
    _pending = null;
    _paper?.dispose();
    _paper = null;
    _page?.dispose();
    _page = null;
    _point = false;
    _preview = false;
    _previewChoices.clear();
    _creation = false; _confirmed = false; _attempted = false; _invalidTitle = false;
    _creationReview?.forget(); _creationReview = null; _creationOutcome = null;
    _newTitle.clear();
    _append = false; _appendConfirmed = false; _appendAttempted = false; _invalidQuestion = false;
    _appendReview?.forget(); _appendReview = null; _appendOutcome = null;
    _publication=false;_publishConfirmed=false;_publishAttempted=false;
    _publishReview?.forget();_publishReview=null;_publishOutcome=null;
    _clearQuestion();
  }

  void _clearQuestion() {
    _prompt.clear();
    for (final controller in _choices) { controller.clear(); }
    _choiceCount = 2; _correctIndex = -1;
  }

  void _invalidate() {
    if (_closed) return;
    _closed = true;
    _expiryCheck?.cancel();
    _expiryCheck = null;
    _dropOwned();
    _unregister?.call();
    _unregister = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _closed = true;
    _expiryCheck?.cancel();
    _unregister?.call();
    _dropOwned();
    _newTitle.dispose();
    _prompt.dispose();
    for (final controller in _choices) { controller.dispose(); }
    super.dispose();
  }

  bool _accept(CancelToken request) => _current &&
      identical(_pending, request) && !request.isCancelled;

  Future<void> _list({bool next = false}) async {
    if (!_current || _creation || _append || _publication || _pending != null) return;
    final previous = _page;
    if (next && !(previous?.hasNext ?? false)) return;
    final request = CancelToken();
    setState(() {
      _paper?.dispose();
      _paper = null;
      _point = false;
      _failed = false;
      _pending = request;
      if (!next) {
        previous?.dispose();
        _page = null;
      }
    });
    StaffQuizAuthorPage? loaded;
    try {
      loaded = await _runtime.directory.assignedQuizAuthorPage(
        _school, _course, after: next ? previous : null, cancel: request);
    } on DirectoryFailure {
      // No empty-list claim or stale metadata after an unverified request.
    }
    if (!_accept(request)) {
      loaded?.dispose();
      return;
    }
    previous?.dispose();
    setState(() {
      _page = loaded;
      _pending = null;
      _failed = loaded == null;
    });
  }

  Future<void> _open(StaffQuizAuthorSelection selection) async {
    if (!_current || _creation || _append || _publication || _pending != null ||
        !(_page?.isCurrent ?? false) || !selection.canOpenPaper) {
      return;
    }
    final request = CancelToken();
    setState(() {
      _paper?.dispose();
      _paper = null;
      _point = true;
      _pending = request;
      _failed = false;
    });
    StaffQuizAuthorPaper? loaded;
    try {
      loaded = await _runtime.directory.checkAssignedQuizAuthorPaper(
        _school, _course, selection, cancel: request);
    } on DirectoryFailure {
      // Do not show even a partial paper when live authorization is uncertain.
    }
    if (!_accept(request)) {
      loaded?.dispose();
      return;
    }
    setState(() {
      _paper = loaded;
      _pending = null;
      _failed = loaded == null;
      if (_failed) {
        _page?.dispose();
        _page = null;
        _point = false;
      }
    });
  }

  void _backToList() {
    if (!mounted) return;
    // A paper is not a navigation cache. Return to a deliberate fresh list.
    setState(() {
      _dropOwned();
      _failed = false;
    });
  }

  void _leave() {
    _dropOwned();
    widget.onBack();
  }


  void _enterCreation() {
    if (!_current || _pending != null || _point || _creation ||
        !_runtime.directory.canReviewAssignedQuizCreation(_school, _course)) {
      return;
    }
    setState(() { _dropOwned(); _creation = true; _failed = false; });
  }

  Future<void> _prepareCreation() async {
    if (!_current || !_creation || _pending != null || _creationReview != null || _attempted) return;
    final raw = _newTitle.text;
    if (reviewAssignedQuizTitle(raw) == null) {
      setState(() => _invalidTitle = true); return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() { _pending = request; _newTitle.clear(); _invalidTitle = false; });
    ReviewedAssignedQuizCreation? review;
    try {
      review = await _runtime.directory.reviewAssignedQuizCreation(_school, _course,
        _lease, raw, cancel: request);
    } catch (_) { /* No private proposal on failed proof. */ }
    if (!_accept(request) || !_creation) { review?.forget(); return; }
    setState(() { _pending = null; _creationReview = review; _failed = review == null; });
  }

  Future<void> _finishCreation({required bool check}) async {
    final review = _creationReview;
    if (!_current || !_creation || _pending != null || review == null ||
        (check ? (_creationOutcome != StaffQuizCreationOutcome.uncertain || !review.mayCheck) :
          (_attempted || !_confirmed || !_runtime.directory.canConfirmAssignedQuizCreation(_school, review)))) {
      return;
    }
    final request = CancelToken();
    setState(() { _pending = request; _attempted = true; _confirmed = false; _newTitle.clear(); });
    final outcome = check
      ? await _runtime.directory.checkAssignedQuizCreation(_school, review, cancel: request)
      : await _runtime.directory.confirmAssignedQuizCreation(_school, review, confirmed: true, cancel: request);
    if (!_accept(request) || !_creation || !identical(_creationReview, review)) return;
    setState(() {
      _pending = null; _creationOutcome = outcome;
      if (outcome != StaffQuizCreationOutcome.uncertain || !review.mayCheck) {
        review.forget(); _creationReview = null;
      }
    });
  }

  Widget _creationView() {
    final review = _creationReview, outcome = _creationOutcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: _backToList, child: const Text('Return to private quiz review')),
      _Heading('Create one private quiz draft', _course.title),
      const Text('Blank draft only. No questions, answer keys, publication, grading or learner access are changed.'),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking exact quiz draft creation'),
      if (_failed) const Text('The exact current creation review could not be verified.'),
      if (_pending == null && review == null && outcome == null && !_attempted) ...[
        TextField(controller: _newTitle, maxLength: 140, autocorrect: false, enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'New quiz title'),
          onChanged: (_) { if (!_current) _invalidate(); }),
        if (_invalidTitle) const Text('Enter a valid plain title within the displayed limit.'),
        FilledButton(onPressed: _prepareCreation, child: const Text('Review exact new quiz')),
      ],
      if (_pending == null && review != null && outcome == null && !_attempted) ...[
        const Text('Exact reviewed private DRAFT0'),
        Text(review.title ?? ''),
        CheckboxListTile(value: _confirmed, onChanged: (value) {
          if (_current && _creation) setState(() => _confirmed = value == true);
        }, title: const Text('I confirm creating this exact blank quiz draft once.')),
        FilledButton(onPressed: _confirmed && _runtime.directory.canConfirmAssignedQuizCreation(_school, review)
          ? () => _finishCreation(check: false) : null, child: const Text('Create reviewed private quiz')),
      ],
      if (_pending == null && outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          StaffQuizCreationOutcome.recorded => 'Exact blank private quiz draft confirmed by receipt and read-back.',
          StaffQuizCreationOutcome.observed => 'Matching blank draft observed by its exact known reference. This does not prove which request created it.',
          StaffQuizCreationOutcome.notSent => 'No creation request was sent from this confirmation. Return for fresh review.',
          StaffQuizCreationOutcome.uncertain => 'Quiz creation could not be verified. Do not resend or search by title.',
        })),
        if (outcome == StaffQuizCreationOutcome.uncertain && review?.mayCheck == true)
          OutlinedButton(onPressed: () => _finishCreation(check: true),
            child: const Text('Check exact known quiz draft only')),
      ],
    ]);
  }


  void _enterAppend() {
    final paper = _paper;
    if (!_current || _pending != null || !_point || _append || paper == null ||
        !_runtime.directory.canReviewAssignedQuizAppend(_school, _course, paper, _lease)) {
      return;
    }
    setState(() { _append = true; _failed = false; _clearQuestion(); });
  }

  Future<void> _prepareAppend() async {
    final paper = _paper;
    if (!_current || !_append || _pending != null || _appendReview != null ||
        _appendAttempted || paper == null) {
      return;
    }
    final prompt = _prompt.text, choices = [for (var i = 0; i < _choiceCount; i++) _choices[i].text];
    final correct = _correctIndex;
    if (reviewAssignedQuizQuestion(prompt, choices, correct) == null) {
      setState(() => _invalidQuestion = true); return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() { _pending = request; _clearQuestion(); _invalidQuestion = false; });
    ReviewedAssignedQuizAppend? review;
    try {
      review = await _runtime.directory.reviewAssignedQuizAppend(_school, _course,
        paper, _lease, prompt, choices, correct, cancel: request);
    } catch (_) { /* No unverified proposal. */ }
    if (!_accept(request) || !_append) { review?.forget(); return; }
    setState(() {
      _pending = null; _appendReview = review; _failed = review == null;
      _paper?.dispose(); _paper = null; _page?.dispose(); _page = null;
    });
  }

  Future<void> _finishAppend({required bool check}) async {
    final review = _appendReview;
    if (!_current || !_append || _pending != null || review == null ||
        (check ? (_appendOutcome != StaffQuizAppendOutcome.uncertain || !review.mayCheck) :
          (_appendAttempted || !_appendConfirmed || !_runtime.directory.canConfirmAssignedQuizAppend(_school, review)))) {
      return;
    }
    final request = CancelToken();
    setState(() { _pending = request; _appendAttempted = true; _appendConfirmed = false; _clearQuestion(); });
    final outcome = check
      ? await _runtime.directory.checkAssignedQuizAppend(_school, review, cancel: request)
      : await _runtime.directory.confirmAssignedQuizAppend(_school, review, confirmed: true, cancel: request);
    if (!_accept(request) || !_append || !identical(_appendReview, review)) return;
    setState(() {
      _pending = null; _appendOutcome = outcome;
      if (outcome != StaffQuizAppendOutcome.uncertain || !review.mayCheck) {
        review.forget(); _appendReview = null;
      }
    });
  }

  Widget _appendView() {
    final review = _appendReview, outcome = _appendOutcome;
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton(onPressed: _backToList, child: const Text('Return for fresh private quiz review')),
      _Heading('Append one private quiz question', _paper?.title ?? review?.quizTitle ?? 'Selected draft'),
      const Text('One question with 2–6 choices and one correct answer. The quiz stays a draft; no publication or learner access changes.'),
      if (_pending != null) const LinearProgressIndicator(semanticsLabel: 'Checking exact quiz question append'),
      if (_failed) const Text('The exact current question review could not be verified. Return for fresh review.'),
      if (_pending == null && review == null && outcome == null && !_appendAttempted && !_failed) ...[
        TextField(controller: _prompt, maxLength: 1000, autocorrect: false, enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Question prompt'),
          onChanged: (_) { if (!_current) _invalidate(); }),
        for (var i = 0; i < _choiceCount; i++) ...[
          TextField(controller: _choices[i], maxLength: 280, autocorrect: false, enableSuggestions: false,
            decoration: InputDecoration(labelText: 'Choice ${i+1}'),
            onChanged: (_) { if (!_current) _invalidate(); }),
          CheckboxListTile(value: _correctIndex == i, onChanged: (value) {
            if (_current && _append) setState(() => _correctIndex = value == true ? i : -1);
          }, title: Text('Choice ${i+1} is correct')),
        ],
        if (_choiceCount < 6) OutlinedButton(onPressed: () {
          if (_current && _append) setState(() => _choiceCount++);
        }, child: const Text('Add another choice')),
        if (_choiceCount > 2) OutlinedButton(onPressed: () {
          if (_current && _append) {
            setState(() {
              _choices[--_choiceCount].clear();
              if (_correctIndex >= _choiceCount) _correctIndex = -1;
            });
          }
        }, child: const Text('Remove last choice')),
        if (_invalidQuestion) const Text('Enter a valid question, distinct choices and one correct answer.'),
        FilledButton(onPressed: _prepareAppend, child: const Text('Review exact new question')),
      ],
      if (_pending == null && review != null && outcome == null && !_appendAttempted) ...[
        Text('Exact reviewed draft revision ${review.expectedRevision}'),
        Text(review.prompt ?? ''),
        for (var i = 0; i < review.choiceCount; i++)
          Text('${review.choiceAt(i) ?? ''}${review.correctIndex == i ? ' · Correct answer' : ''}'),
        CheckboxListTile(value: _appendConfirmed, onChanged: (value) {
          if (_current && _append) setState(() => _appendConfirmed = value == true);
        }, title: const Text('I confirm appending this exact question once.')),
        FilledButton(onPressed: _appendConfirmed && _runtime.directory.canConfirmAssignedQuizAppend(_school, review)
          ? () => _finishAppend(check: false) : null, child: const Text('Append reviewed private question')),
      ],
      if (_pending == null && outcome != null) ...[
        Semantics(liveRegion: true, child: Text(switch (outcome) {
          StaffQuizAppendOutcome.recorded => 'Exact private question append confirmed by receipt and read-back.',
          StaffQuizAppendOutcome.observed => 'Matching question observed in the exact selected draft. This does not prove which request appended it.',
          StaffQuizAppendOutcome.notSent => 'No append request was sent from this confirmation. Return for fresh review.',
          StaffQuizAppendOutcome.uncertain => 'Question append could not be verified. Do not resend.',
        })),
        if (outcome == StaffQuizAppendOutcome.uncertain && review?.mayCheck == true)
          OutlinedButton(onPressed: () => _finishAppend(check: true),
            child: const Text('Check exact selected draft only')),
      ],
    ]);
  }

  Future<void> _enterPublication()async{
    final paper=_paper;
    if(!_current||_pending!=null||!_point||_publication||_append||paper==null||
        !_runtime.directory.canReviewAssignedQuizPublication(_school,_course,paper,_lease)){
      return;
    }
    final request=CancelToken();
    setState((){_publication=true;_pending=request;_failed=false;});
    ReviewedAssignedQuizPublication? review;
    try{
      review=await _runtime.directory.reviewAssignedQuizPublication(_school,_course,paper,_lease,cancel:request);
    }catch(_){/* No editable or confirmable state after an uncertain proof. */}
    if(!_accept(request)||!_publication){review?.forget();return;}
    setState((){
      _publishReview=review;_pending=null;_failed=review==null;
      _paper?.dispose();_paper=null;_page?.dispose();_page=null;
    });
  }

  Future<void> _finishPublication({required bool check})async{
    final review=_publishReview;
    if(!_current||!_publication||_pending!=null||review==null||
        (check?(_publishOutcome!=StaffQuizPublicationOutcome.uncertain||!review.mayCheck):
          (_publishAttempted||!_publishConfirmed||!_runtime.directory.canConfirmAssignedQuizPublication(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_publishAttempted=true;_publishConfirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkAssignedQuizPublication(_school,review,cancel:request)
      :await _runtime.directory.confirmAssignedQuizPublication(_school,review,confirmed:true,cancel:request);
    if(!_accept(request)||!_publication||!identical(_publishReview,review))return;
    setState((){
      _pending=null;_publishOutcome=outcome;
      if(outcome!=StaffQuizPublicationOutcome.uncertain||!review.mayCheck){
        review.forget();_publishReview=null;
      }
    });
  }

  Widget _publicationView(){
    final review=_publishReview,outcome=_publishOutcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review quiz publication',review?.quizTitle??'Selected draft'),
      const Text('Publication freezes this exact nonempty quiz paper. Learner access still depends on the published course and current eligibility. This does not publish the course or release answer keys.'),
      if(_pending!=null)const LinearProgressIndicator(semanticsLabel:'Checking exact quiz publication'),
      if(_failed)const Text('The exact current draft could not be verified. No publication is offered.'),
      if(_pending==null&&review!=null&&outcome==null&&!_publishAttempted)...[
        Text('Reviewed draft revision: ${review.expectedRevision}'),
        Text('Reviewed question count: ${review.questionCount}'),
        CheckboxListTile(value:_publishConfirmed,onChanged:(value){
          if(_current&&_publication)setState(()=>_publishConfirmed=value==true);
        },title:const Text('Confirm publication of this exact quiz paper once')),
        FilledButton(onPressed:_publishConfirmed&&_runtime.directory.canConfirmAssignedQuizPublication(_school,review)
          ?()=>_finishPublication(check:false):null,child:const Text('Publish reviewed quiz once')),
      ],
      if(outcome!=null)...[
        Text(switch(outcome){
          StaffQuizPublicationOutcome.recorded=>'Exact frozen quiz publication confirmed by receipt and current paper readback.',
          StaffQuizPublicationOutcome.observed=>'Exact frozen quiz publication observed. This does not establish which request published it.',
          StaffQuizPublicationOutcome.notSent=>'No publication request was sent. Return for fresh review.',
          StaffQuizPublicationOutcome.uncertain=>'Quiz publication could not be verified. Do not resend.',
        }),
        if(outcome==StaffQuizPublicationOutcome.uncertain&&review?.mayCheck==true&&_pending==null)
          OutlinedButton(onPressed:()=>_finishPublication(check:true),child:const Text('Check exact quiz publication without saving')),
      ],
      TextButton(onPressed:_backToList,child:const Text('Back to private quiz list')),
      TextButton(onPressed:_leave,child:const Text('Return to class courses')),
    ]);
  }

  static String _stateName(StaffQuizAuthorState? state) => switch (state) {
    StaffQuizAuthorState.draft => 'Draft',
    StaffQuizAuthorState.published => 'Published',
    StaffQuizAuthorState.archived => 'Archived',
    null => 'Unverified',
  };

  void _enterPreview() {
    final paper = _paper;
    if (!_current || _pending != null || !_point || paper == null ||
        !paper.isCurrent || paper.state == StaffQuizAuthorState.archived) {
      return;
    }
    setState(() {
      _previewChoices.clear();
      _preview = true;
    });
  }

  void _leavePreview() {
    if (!_current) return;
    setState(() {
      _previewChoices.clear();
      _preview = false;
    });
  }

  Widget _previewView(StaffQuizAuthorPaper paper) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      OutlinedButton(onPressed: _leavePreview,
        child: const Text('Return to private answer key')),
      _Heading('Private quiz question preview', paper.title ?? ''),
      const Text('Try choices as staff only. Nothing is submitted or scored.'),
      if (paper.questions.isEmpty) const Text('No questions to preview.'),
      for (final question in paper.questions)
        Card(child: Column(children: [
          Padding(padding: const EdgeInsets.all(16),
            child: Text('Question ${question.position}: ${question.prompt ?? ''}')),
          for (var i = 0; i < (question.choiceCount ?? 0); i++)
            CheckboxListTile(
              key: ValueKey('quiz-preview-choice-${question.position}-$i'),
              title: Text(question.choiceAt(i) ?? ''),
              value: _previewChoices[question.position] == i,
              onChanged: (checked) {
                final position = question.position;
                if (!_current || !_preview || !identical(_paper, paper) ||
                    !paper.isCurrent || position == null) {
                  return;
                }
                setState(() {
                  if (checked == true) {
                    _previewChoices[position] = i;
                  } else {
                    _previewChoices.remove(position);
                  }
                });
              },
            ),
        ])),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (!_current) {
      return ListView(children: [
        const Text('The private quiz author scope is no longer current.'),
        TextButton(onPressed: _leave, child: const Text('Return to class courses')),
      ]);
    }
    if (_publication) return _publicationView();
    if (_append) return _appendView();
    if (_creation) return _creationView();
    final page = _page;
    final paper = _paper;
    if (_preview) {
      if (paper != null && paper.isCurrent) return _previewView(paper);
      return ListView(children: [
        const Text('The private quiz preview is no longer current.'),
        TextButton(onPressed: _backToList, child: const Text('Back to private quiz list')),
      ]);
    }
    final children = <Widget>[
      const _Heading('Private quiz author review',
        'Assigned course · Read-only · Author access only'),
      const Text('Quiz papers and answer keys are private. This review does not change quizzes or release answers to learners.'),
      if (_pending != null)
        const LinearProgressIndicator(semanticsLabel: 'Checking private quiz author records'),
      if (_failed)
        const Text('The private quiz author record could not be verified.'),
      if (_pending == null && _point && paper != null && paper.isCurrent) ...[
        _Heading('Private quiz answer key',
          '${paper.title ?? ''} · ${_stateName(paper.state)}'),
        if (paper.questions.isEmpty) const Text('No questions in this verified draft.'),
        for (final question in paper.questions)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Question ${question.position}: ${question.prompt ?? ''}'),
                  for (var i = 0; i < (question.choiceCount ?? 0); i++)
                    Text('${question.choiceAt(i) ?? ''}${question.correctIndex == i ? ' · Correct answer' : ''}'),
                ],
              ),
            ),
          ),
        OutlinedButton(onPressed: _enterPreview,
          child: const Text('Preview questions without the answer key')),
        if (_runtime.directory.canReviewAssignedQuizAppend(_school, _course, paper, _lease))
          OutlinedButton(onPressed: _enterAppend, child: const Text('Review append one private question')),
        if (_runtime.directory.canReviewAssignedQuizPublication(_school, _course, paper, _lease))
          OutlinedButton(onPressed: _enterPublication, child: const Text('Review publication of selected quiz')),
        TextButton(onPressed: _backToList, child: const Text('Back to private quiz list')),
      ] else if (_pending == null && !_point) ...[
        OutlinedButton(
          onPressed: () => _list(),
          child: Text(page == null ? 'Load private author quizzes' : 'Reload private author quizzes'),
        ),
        if (page != null && page.isCurrent) ...[
          if (page.rows.isEmpty) const Text('No quizzes on this verified author page.'),
          for (final selected in page.rows)
            Card(
              child: ListTile(
                title: Text(selected.title ?? ''),
                subtitle: Text(selected.canOpenPaper
                  ? '${_stateName(selected.state)} · Open private paper'
                  : 'Archived · Paper review unavailable'),
                onTap: selected.canOpenPaper ? () => _open(selected) : null,
              ),
            ),
          if (page.hasNext)
            TextButton(onPressed: () => _list(next: true),
              child: const Text('Next private author page')),
        ],
        if (_runtime.directory.canReviewAssignedQuizCreation(_school, _course))
          OutlinedButton(onPressed: _enterCreation, child: const Text('Review new blank quiz draft')),
      ],
      TextButton(onPressed: _leave, child: const Text('Return to class courses')),
    ];
    return _List(count: children.length, item: (_, i) => children[i]);
  }
}
