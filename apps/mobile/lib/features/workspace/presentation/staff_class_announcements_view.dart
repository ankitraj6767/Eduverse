part of 'workspace_screen.dart';

class _StaffClassAnnouncementsView extends StatefulWidget {
  const _StaffClassAnnouncementsView({
    super.key,
    required this.school,
    required this.assigned,
    required this.runtime,
  });

  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffClassAnnouncementsView> createState() =>
      _StaffClassAnnouncementsViewState();
}

class _StaffClassAnnouncementsViewState
    extends State<_StaffClassAnnouncementsView> {
  late final int _epoch = widget.runtime.session.protectedReadEpoch;
  late final int _generation = widget.runtime.session.generation;
  StaffClassNotice? _pendingPublication, _pendingWithdrawal;
  bool _publishedMode = false;
  bool _createDraft=false;
  final _draftCreation=GlobalKey<_ReviewedClassNoticeCreationState>();
  StaffClassNotice? _editDraft;
  final _draftEdit=GlobalKey<_ReviewedClassNoticeEditState>();
  StaffClassNoticeChoice? _choice;
  StaffClassNotice? _exact;
  CancelToken? _request;
  bool _busy = false;
  bool _confirm = false;
  String? _result;

  bool get _current =>
      mounted &&
      widget.runtime.session.phase == SessionPhase.signedIn &&
      !widget.runtime.session.protectedReadsSuspended &&
      widget.runtime.session.protectedReadEpoch == _epoch &&
      widget.runtime.session.generation == _generation &&
      widget.school.canPublishClassNotices;

  @override
  void initState() {
    super.initState();
    widget.runtime.session.addListener(_privacyChanged);
  }
  void _privacyChanged() {
    if (mounted && !_current) {
      _request?.cancel();
      _draftCreation.currentState?._retire();
      _draftEdit.currentState?._retire();
      setState(() {
        _createDraft=false;
        _editDraft=null;
        _choice = null;
        _exact = null;
        _pendingPublication = null;
        _pendingWithdrawal = null;
        _result = null;
        _busy = false;
        _confirm = false;
      });
    }
  }

  void _closeEdit(){
    _draftEdit.currentState?._retire();
    if(mounted){setState((){_editDraft=null;_choice=null;_exact=null;_confirm=false;_result=null;});}
  }
  bool _back() {
    if(_editDraft!=null){_closeEdit();return true;}
    if(_createDraft){_draftCreation.currentState?._retire();setState(()=>_createDraft=false);return true;}
    if (_choice == null) {
      if (!_publishedMode) return false;
      setState(() => _publishedMode = false);
      return true;
    }
    _request?.cancel();
    setState(() {
      _choice = null;
      _exact = null;
      _pendingPublication = null;
      _pendingWithdrawal = null;
      _busy = false;
      _confirm = false;
      _result = null;
    });
    return true;
  }

  @override
  void dispose() {
    widget.runtime.session.removeListener(_privacyChanged);
    _draftCreation.currentState?._retire();
    _draftEdit.currentState?._retire();
    _editDraft=null;
    _request?.cancel();
    _exact = null;
    _pendingPublication = null;
    _pendingWithdrawal = null;
    super.dispose();
  }

  Future<void> _check(StaffClassNoticeChoice choice) async {
    if (!_current) return;
    _request?.cancel();
    final cancel = _request = CancelToken();
    setState(() {
      _choice = choice;
      _exact = null;
      _confirm = false;
      _busy = true;
      _result = null;
    });
    StaffClassNotice? exact;
    try {
      final pending = _pendingPublication;
      exact = pending == null
          ? await widget.runtime.directory.checkStaffClassNotice(widget.school, widget.assigned, choice, cancel: cancel)
          : await widget.runtime.directory.checkClassNoticeAfterPublication(widget.school, widget.assigned, pending, cancel: cancel);
    } catch (_) {
      // Do not retain an older copy of the notice when this check fails.
    }
    if (cancel.isCancelled || !_current) return;
    setState(() {
      _exact = exact;
      _busy = false;
      _result = exact == null ? 'This announcement could not be verified.' : null;
      if (exact != null && directoryCanAct(exact)) _pendingPublication = null;
    });
  }

  bool directoryCanAct(StaffClassNotice exact) => widget.runtime.directory.canOfferStaffClassWithdrawal(widget.school, widget.assigned, exact);

  Future<void> _publish(StaffClassNotice reviewed) async {
    if (!_current || _busy || !_confirm || !identical(_exact, reviewed)) return;
    final cancel = _request = CancelToken();
    setState(() {
      _busy = true;
      _confirm = false;
      _exact = null;
      _pendingPublication = reviewed;
    });
    String result;
    try {
      await widget.runtime.directory.publishReviewedStaffClassNotice(
        widget.school,
        widget.assigned,
        reviewed,
        cancel: cancel,
      );
      result = 'Published in Eduverse. No external notification was sent.';
      _pendingPublication = null;
    } on ClassNoticePublicationFailure catch (failure) {
      result = switch (failure.issue) {
        ClassNoticePublicationIssue.stale =>
          'The draft changed. Check this announcement and review its latest text.',
        ClassNoticePublicationIssue.alreadyAttempted =>
          'This draft revision has already been attempted. Check its current status.',
        ClassNoticePublicationIssue.unconfirmed =>
          'Publication could not be confirmed. Check this exact announcement without sending it again.',
      };
    } catch (_) {
      result = 'Publication could not be confirmed for this class.';
    }
    if (cancel.isCancelled || !_current) return;
    setState(() {
      _busy = false;
      _result = result;
    });
  }

  Future<void> _withdraw(StaffClassNotice reviewed, {bool checkOnly = false}) async {
    if (!_current || _busy || (checkOnly ? !identical(_pendingWithdrawal, reviewed) :
        (!_confirm || !identical(_exact, reviewed)))) {
      return;
    }
    final cancel = _request = CancelToken();
    setState(() {
      _busy = true;
      _confirm = false;
      _exact = null;
      _pendingWithdrawal = reviewed;
    });
    final directory = widget.runtime.directory;
    final outcome = checkOnly
        ? await directory.checkReviewedStaffClassWithdrawal(widget.school, widget.assigned, reviewed, cancel: cancel)
        : await directory.withdrawReviewedStaffClassNotice(widget.school, widget.assigned, reviewed, cancel: cancel);
    if (!_current || !identical(_request, cancel)) return;
    setState(() {
      _busy = false;
      _result = switch (outcome) {
        ClassNoticeWithdrawalOutcome.recorded => 'The exact class notice withdrawal was recorded and verified.',
        ClassNoticeWithdrawalOutcome.observed => 'The exact withdrawn notice was observed. This does not prove which attempt recorded it.',
        ClassNoticeWithdrawalOutcome.notSent => 'The exact published notice could not be verified. No withdrawal was sent.',
        ClassNoticeWithdrawalOutcome.uncertain => 'Withdrawal could not be confirmed. It may already be recorded. Check the exact withdrawal only; do not resend.',
      };
      if (outcome != ClassNoticeWithdrawalOutcome.uncertain) _pendingWithdrawal = null;
    });
  }

  String get _audience =>
      '${widget.school.displayName} · ${widget.assigned.label} · '
      'Section ${widget.assigned.section} · ${widget.assigned.yearLabel}';

  Widget _page(List<Widget> rows) =>
      _List(count: rows.length, item: (_, index) => rows[index]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime.session,
    builder: (_, _) {
      if (!_current) {
        return const _Notice(
          'Class announcement review closed',
          'Return to My classes and choose the class again to review current access.',
        );
      }
      final choice = _choice;
      final school = widget.school;
      final assigned = widget.assigned;
      final directory = widget.runtime.directory;
      if(_createDraft){
        return _ReviewedClassNoticeCreationPane(key:_draftCreation,school:school,assigned:assigned,runtime:widget.runtime,
          onBack:(){_draftCreation.currentState?._retire();if(mounted)setState(()=>_createDraft=false);});
      }
      if(_editDraft case final selected?){
        return _ReviewedClassNoticeEditPane(key:_draftEdit,school:school,assigned:assigned,runtime:widget.runtime,
          selected:selected,onBack:_closeEdit);
      }
      if (choice == null) {
        return _WorkspacePager<StaffClassNoticePage, StaffClassNoticeCursor>(
          key: ValueKey(_publishedMode),
          load: (after, cancel) => directory.staffClassNoticeDrafts(
            school,
            assigned,
            after: after,
            published: _publishedMode,
            cancel: cancel,
          ),
          signOut: widget.runtime.session.signOut,
          errorTitle: _publishedMode ? 'Published class notices could not be verified' : 'Class drafts could not be verified',
          content: (page, number, first, next) => _page([
            _Heading(_publishedMode ? 'Published class announcements' : 'Class announcement drafts', _audience),
            Text(_publishedMode ? 'Review one currently recorded published class notice. This does not indicate delivery.' :
              'Create, edit or review one private draft for this class.'),
            if(!_publishedMode)
              OutlinedButton(onPressed:()=>setState(()=>_createDraft=true),child:const Text('Create private class draft')),
            OutlinedButton(onPressed: () => setState(() => _publishedMode = !_publishedMode),
                child: Text(_publishedMode ? 'View class drafts' : 'View published class notices')),
            for (final row in page.drafts)
              ListTile(
                title: Text(row.title),
                subtitle: Text(_publishedMode ? 'Review published class notice' : 'Review class draft'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _check(row),
              ),
            _WorkspacePageStart(
              page: number,
              first: first,
              label: _publishedMode ? 'Refresh published notices' : 'Refresh drafts',
            ),
            _WorkspacePageEnd(
              page: number,
              empty: page.drafts.isEmpty ? (_publishedMode ? 'No published notices on this page.' : 'No drafts on this page.') : null,
              onNext: page.next == null ? null : () => next(page.next!),
            ),
          ]),
        );
      }
      if (_busy) return const _Busy();
      final exact = _exact;
      final result = _result;
      final publishedAt = exact?.firstPublishedAt;
      final firstPublishedAt = publishedAt
          ?.toUtc()
          .toIso8601String()
          .replaceFirst('T', ' ')
          .replaceFirst('Z', ' UTC');
      final canPublish = exact != null &&
          directory.canOfferStaffClassPublication(school, assigned, exact);
      final canWithdraw = exact != null && directory.canOfferStaffClassWithdrawal(school, assigned, exact);
      final pendingWithdrawal = _pendingWithdrawal;
      return _page([
        _Heading('Review class announcement', _audience),
        if (result != null)
          Semantics(liveRegion: true, child: Text(result)),
        if (exact != null) ...[
          Text(switch (exact.state) {
            StaffClassNoticeState.draft => 'Current status: private draft',
            StaffClassNoticeState.published => 'Current status: published in Eduverse',
            StaffClassNoticeState.withdrawn => 'Current status: withdrawn',
          }),
          if (firstPublishedAt != null)
            Text('First published in Eduverse: $firstPublishedAt'),
          Text(exact.title, style: Theme.of(context).textTheme.titleLarge),
          Text(exact.body),
          if (canPublish) ...[
            OutlinedButton(onPressed:()=>setState((){_editDraft=exact;_exact=null;_confirm=false;}),
              child:const Text('Edit exact private class draft')),
            const Text(
              'Only this class is selected. Publishing shows the notice in Eduverse; it does not send external notifications.',
            ),
            FilterChip(
              label: const Text('I reviewed this exact announcement and class.'),
              selected: _confirm,
              onSelected: (checked) => setState(() => _confirm = checked),
            ),
            FilledButton(
              onPressed: _confirm ? () => _publish(exact) : null,
              child: const Text('Publish class announcement'),
            ),
          ] else if (canWithdraw) ...[
            const Text('Withdraw only this exact notice from the class. Recorded publication history is preserved; this does not recall delivery or send messages.'),
            FilterChip(label: const Text('I reviewed this exact published notice and class.'),
                selected: _confirm, onSelected: (checked) => setState(() => _confirm = checked)),
            FilledButton(onPressed: _confirm ? () => _withdraw(exact) : null,
                child: const Text('Withdraw exact class announcement')),
          ] else if (exact.state == StaffClassNoticeState.draft)
            const Text('This draft revision cannot be sent again in this session.'),
        ],
        if (pendingWithdrawal != null)
          OutlinedButton(onPressed: () => _withdraw(pendingWithdrawal, checkOnly: true),
              child: const Text('Check exact recorded withdrawal only'))
        else
          OutlinedButton(
            onPressed: () => _check(choice),
            child: const Text('Check this announcement'),
          ),
      ]);
    },
  );
}


class _ReviewedClassNoticeCreationPane extends StatefulWidget{
  const _ReviewedClassNoticeCreationPane({super.key,required this.school,required this.assigned,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedClassNoticeCreationPane> createState()=>_ReviewedClassNoticeCreationState();
}

class _ReviewedClassNoticeCreationState extends State<_ReviewedClassNoticeCreationPane>{
  late final _school=widget.school,_assigned=widget.assigned,_runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _account=_session.generation,_epoch=_session.protectedReadEpoch;
  final _title=TextEditingController(),_body=TextEditingController();
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  CancelToken? _request;
  ReviewedClassNoticeCreation? _review;
  ClassNoticeCreationOutcome? _outcome;
  bool _retired=false,_ready=false,_failed=false,_invalid=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
    identical(widget.runtime,_runtime)&&_school.canPublishClassNotices&&_session.phase==SessionPhase.signedIn&&
    _session.generation==_account&&_session.protectedReadEpoch==_epoch&&!_session.protectedReadsSuspended;
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!)&&
    _runtime.directory.canReviewClassNoticeCreation(_school,_assigned,_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_review?.forget();_review=null;
    _title.clear();_body.clear();_outcome=null;_confirmed=false;_ready=false;
    _expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_verify());
  }
  @override
  void didUpdateWidget(covariant _ReviewedClassNoticeCreationPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();_title.dispose();_body.dispose();super.dispose();}
  void _close(){_retire();widget.onBack();}
  Future<void> _verify()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState(()=>_request=request);
    try{
      final lease=await _session.access();
      if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      await _runtime.directory.verifyClassNoticeCreationAccess(_school,_assigned,lease,cancel:request);
      if(!_owns(request))return;
      setState((){_request=null;_ready=true;});
    }catch(_){
      if(mounted&&!_retired&&identical(_request,request)){setState((){_request=null;_failed=true;});}
    }
  }
  Future<void> _prepare()async{
    if(!_current||!_ready||_request!=null||_review!=null||_outcome!=null)return;
    if(reviewSchoolNoticeCreationText(_title.text,_body.text)==null){setState(()=>_invalid=true);return;}
    final request=CancelToken();
    setState((){_request=request;_invalid=false;});
    ReviewedClassNoticeCreation? review;
    try{
      review=await _runtime.directory.reviewClassNoticeCreation(_school,_assigned,_lease!,_title.text,_body.text,cancel:request);
    }catch(_){/* No preview after an uncertain or revoked proof. */}
    if(!_owns(request)){review?.forget();return;}
    if(review==null){setState(_retire);return;}
    setState((){
      _request=null;_review=review;_confirmed=false;
      _title.clear();_body.clear();
    });
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
      (check?(_outcome!=ClassNoticeCreationOutcome.uncertain||!review.mayCheck):
        (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmClassNoticeCreation(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkClassNoticeCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmClassNoticeCreation(_school,review,confirmed:true,cancel:request);
    if(!_owns(request)||!identical(_review,review))return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=ClassNoticeCreationOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Class draft review closed','Return for a fresh current assigned class review.'),
        TextButton(onPressed:_close,child:const Text('Return to class drafts')),
      ]);
    }
    final text=_review?.text,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Create private class announcement draft','${_school.displayName} · ${_assigned.label} · Section ${_assigned.section} · ${_assigned.yearLabel}'),
      const Text('Only this exact selected class and academic year. Saving a private draft does not publish it or send notifications.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact class draft authority'),
      if(_failed)const Text('Current class draft authority could not be verified. No draft is offered.'),
      if(_ready&&_review==null&&_outcome==null&&!busy)...[
        TextField(controller:_title,maxLength:160,decoration:const InputDecoration(labelText:'Class draft title')),
        TextField(controller:_body,maxLength:8000,minLines:2,maxLines:6,decoration:const InputDecoration(labelText:'Class draft body')),
        if(_invalid)const Text('Enter valid nonempty plain title and body.'),
        FilledButton(onPressed:_prepare,child:const Text('Review exact class draft')),
      ],
      if(text!=null&&_outcome==null&&!busy)...[
        Text('Reviewed title: ${text.title}'),
        Text('Reviewed body: ${text.body}'),
        const Text('Preview only. This creates one private draft for the fixed class and year above.'),
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
          title:const Text('Confirm this exact private class draft once')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmClassNoticeCreation(_school,_review!)
          ?()=>_submit(check:false):null,child:const Text('Save private class draft once')),
      ],
      if(_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          ClassNoticeCreationOutcome.recorded=>'Exact private class draft receipt and readback matched. Nothing was published or sent.',
          ClassNoticeCreationOutcome.observed=>'Exact private class draft observed by the known receipt. No publication or delivery was verified.',
          ClassNoticeCreationOutcome.notSent=>'No create request was sent. Return for fresh current review.',
          ClassNoticeCreationOutcome.uncertain=>'Draft creation could not be verified. Do not resend or search for a replacement.',
        })),
        if(_outcome==ClassNoticeCreationOutcome.uncertain&&_review?.mayCheck==true&&!busy)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact class draft without saving')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to class drafts')),
    ]);
  }
}


class _ReviewedClassNoticeEditPane extends StatefulWidget{
  const _ReviewedClassNoticeEditPane({super.key,required this.school,required this.assigned,
    required this.runtime,required this.selected,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;
  final StaffClassNotice selected;
  final VoidCallback onBack;
  @override
  State<_ReviewedClassNoticeEditPane> createState()=>_ReviewedClassNoticeEditState();
}

class _ReviewedClassNoticeEditState extends State<_ReviewedClassNoticeEditPane>{
  late final _school=widget.school,_assigned=widget.assigned,_runtime=widget.runtime;
  late final _selected=widget.selected;
  late final _session=_runtime.session;
  late final _account=_session.generation,_epoch=_session.protectedReadEpoch;
  final _title=TextEditingController(),_body=TextEditingController();
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  CancelToken? _request;
  ReviewedClassNoticeEdit? _review;
  ClassNoticeEditOutcome? _outcome;
  bool _retired=false,_ready=false,_failed=false,_invalid=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
    identical(widget.runtime,_runtime)&&identical(widget.selected,_selected)&&_school.canPublishClassNotices&&_session.phase==SessionPhase.signedIn&&
    _session.generation==_account&&_session.protectedReadEpoch==_epoch&&!_session.protectedReadsSuspended;
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!)&&
    _runtime.directory.canReviewClassNoticeCreation(_school,_assigned,_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_review?.forget();_review=null;
    _title.clear();_body.clear();_outcome=null;_confirmed=false;_ready=false;
    _expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_verify());
  }
  @override
  void didUpdateWidget(covariant _ReviewedClassNoticeEditPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();_title.dispose();_body.dispose();super.dispose();}
  void _close(){_retire();widget.onBack();}
  Future<void> _verify()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState(()=>_request=request);
    try{
      final lease=await _session.access();
      if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      await _runtime.directory.verifyClassNoticeEditAccess(_school,_assigned,_selected,lease,cancel:request);
      if(!_owns(request))return;
      setState((){_request=null;_ready=true;_title.text=_selected.title;_body.text=_selected.body;});
    }catch(_){
      if(mounted&&!_retired&&identical(_request,request)){setState((){_request=null;_failed=true;});}
    }
  }
  Future<void> _prepare()async{
    if(!_current||!_ready||_request!=null||_review!=null||_outcome!=null)return;
    final candidate=reviewSchoolNoticeCreationText(_title.text,_body.text);
    if(candidate==null||candidate==(title:_selected.title,body:_selected.body)){setState(()=>_invalid=true);return;}
    final request=CancelToken();
    setState((){_request=request;_invalid=false;});
    ReviewedClassNoticeEdit? review;
    try{
      review=await _runtime.directory.reviewClassNoticeEdit(_school,_assigned,_selected,_lease!,_title.text,_body.text,cancel:request);
    }catch(_){/* No preview after an uncertain or revoked proof. */}
    if(!_owns(request)){review?.forget();return;}
    if(review==null){setState(_retire);return;}
    setState((){
      _request=null;_review=review;_confirmed=false;
      _title.clear();_body.clear();
    });
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
      (check?(_outcome!=ClassNoticeEditOutcome.uncertain||!review.mayCheck):
        (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmClassNoticeEdit(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkClassNoticeEdit(_school,review,cancel:request)
      :await _runtime.directory.confirmClassNoticeEdit(_school,review,confirmed:true,cancel:request);
    if(!_owns(request)||!identical(_review,review))return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=ClassNoticeEditOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Class draft edit review closed','Return for a fresh current assigned class review.'),
        TextButton(onPressed:_close,child:const Text('Return to class drafts')),
      ]);
    }
    final text=_review?.text,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Edit private class announcement draft','${_school.displayName} · ${_assigned.label} · Section ${_assigned.section} · ${_assigned.yearLabel}'),
      const Text('Only this exact selected class and academic year. Editing this private draft does not publish it or send notifications.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact class draft authority'),
      if(_failed)const Text('Current class draft authority could not be verified. No draft is offered.'),
      if(_ready&&_review==null&&_outcome==null&&!busy)...[
        TextField(controller:_title,maxLength:160,decoration:const InputDecoration(labelText:'Class draft title')),
        TextField(controller:_body,maxLength:8000,minLines:2,maxLines:6,decoration:const InputDecoration(labelText:'Class draft body')),
        if(_invalid)const Text('Enter changed, valid nonempty plain title and body.'),
        FilledButton(onPressed:_prepare,child:const Text('Review exact class draft edit')),
      ],
      if(text!=null&&_outcome==null&&!busy)...[
        Text('Reviewed title: ${text.title}'),
        Text('Reviewed body: ${text.body}'),
        const Text('Preview only. This edits one exact existing private draft for the fixed class and year above.'),
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
          title:const Text('Confirm this exact private class draft edit once')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmClassNoticeEdit(_school,_review!)
          ?()=>_submit(check:false):null,child:const Text('Save private class draft edit once')),
      ],
      if(_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          ClassNoticeEditOutcome.recorded=>'Exact private class draft edit receipt and readback matched. Nothing was published or sent.',
          ClassNoticeEditOutcome.observed=>'Exact desired private class draft observed. This does not prove which attempt edited it.',
          ClassNoticeEditOutcome.notSent=>'No edit request was sent. Return for fresh current review.',
          ClassNoticeEditOutcome.uncertain=>'Draft edit could not be verified. Check the exact current draft only; do not resend.',
        })),
        if(_outcome==ClassNoticeEditOutcome.uncertain&&_review?.mayCheck==true&&!busy)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact class edit without saving')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to class drafts')),
    ]);
  }
}
