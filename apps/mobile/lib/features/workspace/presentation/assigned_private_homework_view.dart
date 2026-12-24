part of 'workspace_screen.dart';

class _AssignedPrivateHomeworkView extends StatefulWidget {
  const _AssignedPrivateHomeworkView({
    super.key,required this.school,required this.runtime,
    required this.assigned,required this.onBack,required this.onRawScopeLost,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AssignedClass assigned;
  final VoidCallback onBack,onRawScopeLost;
  @override
  State<_AssignedPrivateHomeworkView> createState()=>_AssignedPrivateHomeworkViewState();
}

class _AssignedPrivateHomeworkViewState extends State<_AssignedPrivateHomeworkView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _assigned=widget.assigned;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _request;
  PrivateHomeworkTaskPage? _page;
  PrivateHomeworkTaskReview? _detail;
  bool _failed=false,_publication=false,_creation=false,_unpublish=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&
    identical(widget.runtime,_runtime)&&identical(widget.assigned,_assigned)&&
    _school.canReviewAssignedPrivateHomework&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&
    _session.protectedReadEpoch==_epoch;
  void _clear() {
    _request?.cancel();_request=null;_page=null;_detail=null;_failed=false;_publication=false;_creation=false;_unpublish=false;
  }
  void _scopeChanged() {
    if(mounted&&!_current) setState(_clear);
  }
  @override
  void initState() {
    super.initState();
    _session.addListener(_scopeChanged);
  }
  @override
  void didUpdateWidget(covariant _AssignedPrivateHomeworkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(!_current) _clear();
  }
  @override
  void dispose() {
    _session.removeListener(_scopeChanged);_clear();super.dispose();
  }
  Future<void> _load([PrivateHomeworkTaskCursor? after]) async {
    if(!_current||_request!=null) return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try {
      final page=await _runtime.directory.assignedPrivateHomeworkDrafts(_school,_assigned,
        after:after,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled) return;
      setState((){_request=null;_page=page;});
    } catch(_) {
      if(!_current||!identical(_request,request)) return;
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _read(PrivateHomeworkTaskChoice choice) async {
    if(!_current||_request!=null||_page?.drafts.contains(choice)!=true) return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try {
      final detail=await _runtime.directory.readAssignedPrivateHomeworkDraft(_school,_assigned,
        choice,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled) return;
      setState((){_request=null;_detail=detail;});
    } catch(_) {
      if(!_current||!identical(_request,request)) return;
      setState((){_clear();_failed=true;});
    }
  }
  @override
  Widget build(BuildContext context) {
    if(!_current) return const SizedBox.shrink();
    final page=_page,detail=_detail,busy=_request!=null;
    if (_unpublish) {
      return _ReviewedPublishedHomeworkUnpublishView(
        key: ValueKey(('published-homework-unpublish', _school, _assigned, _runtime)),
        school: _school,runtime: _runtime,assigned: _assigned,
        onRawScopeLost: widget.onRawScopeLost,
        onBack: () { if (_current) {setState(_clear);} },
      );
    }
    if (_creation) {
      return _ReviewedHomeworkCreationView(
        key: ValueKey(('private-homework-creation', _school, _assigned, _runtime)),
        school: _school,
        runtime: _runtime,
        assigned: _assigned,
        onBack: () {
          if (_current) setState(_clear);
        },
      );
    }
    if (_publication && detail != null) {
      return _PrivateHomeworkPublicationView(
        key: ValueKey(('private-homework-publication', _school, _assigned, _runtime, detail)),
        school: _school,
        runtime: _runtime,
        assigned: _assigned,
        basis: detail,
        onBack: () {
          if (_current && identical(_detail,detail)) {
            // A previous draft observation may no longer be current after
            // success, unknown outcome, denial or a cancelled review.
            setState(_clear);
          }
        },
      );
    }
    final scope='${_assigned.yearLabel} · ${_assigned.label} · Section ${_assigned.section}';
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to assigned class')),
      _Heading('Private homework drafts',scope),
      const Text('Review existing unpublished homework for this exact assigned class. Reading this list changes no draft, submission, publication or delivery.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact private homework access'),
      if(_failed) Semantics(liveRegion:true,
        child:const Text('The exact homework information could not be verified. No private draft is shown.')),
      if (!busy)
        OutlinedButton(onPressed: () {
          if (_current && _request == null) {
            setState(() {
              _clear();
              _creation = true;
            });
          }
        }, child: const Text('Review creation of a private homework draft')),
      if (!busy)
        OutlinedButton(onPressed: () {
          if (_current && _request==null) {
            setState(() {_clear();_unpublish=true;});
          }
        },child:const Text('Review unpublication of currently published homework')),
      if(!busy&&page==null&&detail==null)
        FilledButton(onPressed:()=>_load(),child:const Text('Load first homework page')),
      if(page!=null&&!busy)...[
        if(page.drafts.isEmpty) const Text('No private homework drafts on this page.'),
        for(final task in page.drafts)
          Card(child:ListTile(title:Text(task.title),
            subtitle:Text('${task.subject} · Due ${task.dueOn.toIso8601String().split('T').first}'),
            onTap:()=>_read(task))),
        if(page.next!=null)
          OutlinedButton(onPressed:()=>_load(page.next),child:const Text('Load next homework page')),
        OutlinedButton(onPressed:()=>_load(),child:const Text('Reload first homework page')),
      ],
      if(detail!=null&&!busy)...[
        _Heading('Exact stored private homework',detail.choice.title),
        Text('${detail.termLabel} · ${detail.choice.subject} · Due ${detail.choice.dueOn.toIso8601String().split('T').first}'),
        Text('Unpublished draft · revision ${detail.revision}'),
        const Text('Stored instructions:'),
        Text(detail.instructions),
        if (_runtime.directory.canPreparePrivateHomeworkPublication(_school,_assigned,detail))
          OutlinedButton(onPressed: () {
            if (_current && identical(_detail,detail) &&
                _runtime.directory.canPreparePrivateHomeworkPublication(_school,_assigned,detail)) {
              setState(() => _publication = true);
            }
          }, child: const Text('Review publication of this exact draft')),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Return to homework selection')),
      ],
    ]);
  }
}
