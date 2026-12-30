part of 'workspace_screen.dart';

class _StaffRecordedRecognitionView extends StatefulWidget {
  const _StaffRecordedRecognitionView({
    super.key,
    required this.school,
    required this.student,
    required this.runtime,
  });
  final SchoolMembership school;
  final StaffRecognitionStudent student;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffRecordedRecognitionView> createState() =>
      _StaffRecordedRecognitionViewState();
}

class _StaffRecordedRecognitionViewState
    extends State<_StaffRecordedRecognitionView> {
  StaffRecognitionRecord? _selected;
  StaffRecognitionRecord? _decision;
  final _decisionKey=GlobalKey<_RecognitionDecisionPaneState>();
  bool _draftPlacement=false,_recognitionAuthoring=false;
  final _recognitionAuthoringKey=GlobalKey<_RecognitionDraftAuthorPaneState>();
  final _draftPlacementKey=GlobalKey<_RecognitionDraftPlacementPaneState>();
  ({StaffRecognitionCursor after, int page})? _returnPage;

  bool _back() {
    if(_recognitionAuthoring){
      _recognitionAuthoringKey.currentState?._retire();
      setState(()=>_recognitionAuthoring=false);return true;
    }
    if(_draftPlacement){
      _draftPlacementKey.currentState?._retire();
      setState(()=>_draftPlacement=false);
      return true;
    }
    if(_decision!=null){
      _decisionKey.currentState?._retire();
      setState((){_decision=null;_selected=null;});
      return true;
    }
    if (_selected == null) return false;
    setState(() => _selected = null);
    return true;
  }

  String _recognitionDate(DateTime value) =>
      value.toIso8601String().split('T').first;

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final runtime = widget.runtime;
    final school = widget.school;
    final student = widget.student;
    if (!school.canReadStaffRecognition){
      _decisionKey.currentState?._retire();
      _draftPlacementKey.currentState?._retire();
      _recognitionAuthoringKey.currentState?._retire();
      return const SizedBox.shrink();
    }
    if(_recognitionAuthoring){
      return _RecognitionDraftAuthorPane(key:_recognitionAuthoringKey,school:school,student:student,runtime:runtime,
        onBack:(){_recognitionAuthoringKey.currentState?._retire();if(mounted){setState(()=>_recognitionAuthoring=false);}});
    }
    if(_draftPlacement){
      return _RecognitionDraftPlacementPane(key:_draftPlacementKey,school:school,student:student,runtime:runtime,
        onBack:(){_draftPlacementKey.currentState?._retire();if(mounted)setState(()=>_draftPlacement=false);});
    }
    final decision=_decision;
    if(decision!=null){
      return _RecognitionDecisionPane(key:_decisionKey,school:school,selected:decision,runtime:runtime,
        onBack:(){_decisionKey.currentState?._retire();if(mounted)setState((){_decision=null;_selected=null;});});
    }
    if (selected != null) {
      return _WorkspacePager<StaffRecognitionRecord, Never>(
        key: ObjectKey(selected),
        load: (_, cancel) => runtime.directory.staffRecognitionRecord(
          school,
          selected,
          cancel: cancel,
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'The exact recognition record could not be verified',
        content: (record, _, refresh, _) {
          final firstReleased = record.firstReleasedOn;
          final items = [
            _Heading(
              record.title,
              '${record.kind.label} · ${record.state.label}',
            ),
            Text('Recorded on: ${_recognitionDate(record.recordedOn)}'),
            Text(
              'Recorded placement: ${record.year} · ${record.classLabel}'
              '${record.section.isEmpty ? '' : ' · Section ${record.section}'}',
            ),
            if (firstReleased != null)
              Text('First released on: ${_recognitionDate(firstReleased)}'),
            if(runtime.directory.canOpenRecognitionReview(school,record))
              FilledButton(onPressed:()=>setState(()=>_decision=record),
                child:const Text('Review exact recognition decision'))
            else
              const Text('Private staff record. No changes can be made here.'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: refresh,
                child: const Text('Check this exact recognition again'),
              ),
            ),
          ];
          return _List(count: items.length, item: (_, i) => items[i]);
        },
      );
    }
    final canCheckDraftPlacement=runtime.directory.canReadRecognitionDraftPlacement(school,student);
    final extra=canCheckDraftPlacement?2:0;
    return _WorkspacePager<StaffRecognitionPage, StaffRecognitionCursor>(
      initialPosition: _returnPage,
      load: (after, cancel) => runtime.directory.staffRecognitionPage(
        school,
        student,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Recorded recognition could not be verified',
      content: (data, page, first, next) => _List(
        count: data.records.length + 3 + extra,
        item: (_, i) {
          if (i == 0) {
            return _Heading(
              'Recorded student recognition',
              'Private · Staff only',
            );
          }
          if (i == 1) {
            return _WorkspacePageStart(
              page: page,
              first: () {
                _returnPage = null;
                first();
              },
              label: 'Refresh recorded recognition',
            );
          }
          if(canCheckDraftPlacement&&i==2){
            return OutlinedButton(onPressed:()=>setState(()=>_draftPlacement=true),
              child:const Text('Check current recognition draft placement'));
          }
          if(canCheckDraftPlacement&&i==3){
            return OutlinedButton(onPressed:()=>setState(()=>_recognitionAuthoring=true),
              child:const Text('Review new private recognition draft'));
          }
          if (i == data.records.length + 2 + extra) {
            final cursor = data.next;
            return _WorkspacePageEnd(
              page: page,
              empty: data.records.isEmpty
                  ? 'No recognition is listed for this student on this page.'
                  : null,
              onNext: cursor == null
                  ? null
                  : () {
                      _returnPage = (after: cursor, page: page + 1);
                      next(cursor);
                    },
            );
          }
          final record = data.records[i - 2 - extra];
          return Card(
            child: ListTile(
              title: Text(record.title),
              subtitle: Text('${record.kind.label} · ${record.state.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _selected = record;
              }),
            ),
          );
        },
      ),
    );
  }
}


class _RecognitionDraftPlacementPane extends StatefulWidget{
  const _RecognitionDraftPlacementPane({super.key,required this.school,required this.student,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffRecognitionStudent student;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_RecognitionDraftPlacementPane> createState()=>_RecognitionDraftPlacementPaneState();
}
class _RecognitionDraftPlacementPaneState extends State<_RecognitionDraftPlacementPane>{
  late final _school=widget.school,_student=widget.student,_runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  CancelToken? _request;
  VoidCallback? _cleanup;
  Timer? _expiry;
  RecognitionDraftPlacementReview? _review;
  bool _retired=false,_failed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReadRecognitionDraftPlacement(_school,_student);
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_review=null;_failed=false;
    _expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }
  @override
  void didUpdateWidget(covariant _RecognitionDraftPlacementPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}
  void _close(){_retire();widget.onBack();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState((){_request=request;_review=null;_failed=false;});
    try{
      final lease=_lease??await _session.access();
      if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      if(_lease==null){
        _lease=lease;
        _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
        _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      }
      final review=await _runtime.directory.readRecognitionDraftPlacement(_school,_student,lease,cancel:request);
      if(!_owns(request))return;
      setState((){_review=review;_request=null;});
    }catch(_){
      if(!_scope||!identical(_request,request))return;
      if(!_current){setState(_retire);return;}
      setState((){_request=null;_review=null;_failed=true;});
    }
  }
  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Recognition placement check closed','Return for a fresh exact student selection.'),
        TextButton(onPressed:_close,child:const Text('Return to recorded recognition')),
      ]);
    }
    final review=_review;
    return ListView(padding:const EdgeInsets.all(16),children:[
      const _Heading('Private recognition draft placement','Current recorded context only'),
      const Text('This checks only the selected student and school. It neither reserves a placement nor creates, approves, publishes or releases recognition.'),
      if(_request!=null)const LinearProgressIndicator(semanticsLabel:'Checking exact draft placement authority'),
      if(_failed)const Text('The current draft placement context could not be verified. No placement status was inferred.'),
      if(review!=null)...[
        Text('School date checked: ${review.schoolToday.toIso8601String().split('T').first}'),
        if(review.placements.isEmpty)const Text('No current placements were returned for this check.'),
        for(final row in review.placements)
          Card(child:ListTile(title:Text(row.year),subtitle:Text('${row.classLabel}${row.section.isEmpty?'':' · Section ${row.section}'}'))),
        if(review.placements.length==20)
          const Text('Only 20 returned placements were checked. More may exist.'),
        const Text('The returned placement context is not a draft, an enrollment decision or permission to write.'),
      ],
      OutlinedButton(onPressed:_request==null?_open:null,child:const Text('Recheck exact draft placement')),
      TextButton(onPressed:_close,child:const Text('Return to recorded recognition')),
    ]);
  }
}

class _RecognitionDecisionPane extends StatefulWidget{
  const _RecognitionDecisionPane({super.key,required this.school,required this.selected,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffRecognitionRecord selected;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_RecognitionDecisionPane> createState()=>_RecognitionDecisionPaneState();
}
class _RecognitionDecisionPaneState extends State<_RecognitionDecisionPane>{
  late final _school=widget.school,_selected=widget.selected,_runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  CancelToken? _request;
  VoidCallback? _cleanup;
  Timer? _expiry;
  ReviewedRecognitionDecision? _review;
  RecognitionReviewOutcome? _outcome;
  bool _retired=false,_failed=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.selected,_selected)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canOpenRecognitionReview(_school,_selected);
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_review?.forget();_review=null;
    _confirmed=false;_outcome=null;_expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }
  @override
  void didUpdateWidget(covariant _RecognitionDecisionPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}
  void _close(){_retire();widget.onBack();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState(()=>_request=request);
    ReviewedRecognitionDecision? review;
    try{
      final lease=await _session.access();
      if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      review=await _runtime.directory.openRecognitionReview(_school,_selected,lease,cancel:request);
    }catch(_){/* No eligible current reviewer action. */}
    if(!_owns(request)){
      review?.forget();
      if(mounted&&!_retired&&identical(_request,request)){setState(_retire);}
      return;
    }
    setState((){_review=review;_request=null;_failed=review==null;});
  }
  Future<void> _prepare(RecognitionReviewChoice choice)async{
    final review=_review;
    if(!_current||review==null||review.choice!=null||_request!=null||_outcome!=null)return;
    final request=CancelToken();setState(()=>_request=request);
    try{
      await _runtime.directory.prepareRecognitionReview(_school,review,choice,cancel:request);
    }catch(_){
      if(_owns(request)){setState(_retire);}
      return;
    }
    if(!_owns(request))return;
    setState((){_request=null;_confirmed=false;});
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
        (check?(_outcome!=RecognitionReviewOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmRecognitionReview(_school,review)))){
      return;
    }
    final request=CancelToken();setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkRecognitionReview(_school,review,cancel:request)
      :await _runtime.directory.confirmRecognitionReview(_school,review,confirmed:true,cancel:request);
    if(!_owns(request)||!identical(_review,review))return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=RecognitionReviewOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Recognition decision review closed','Return for a fresh exact record review.'),
        TextButton(onPressed:_close,child:const Text('Return to recorded recognition')),
      ]);
    }
    final review=_review,record=review?.record,choice=review?.choice,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      const _Heading('Private recognition review','Review only · no release'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact reviewer authority'),
      if(_failed)const Text('Current recognition reviewer authority and placement could not be verified. No decision is offered.'),
      if(review!=null&&record!=null&&_outcome==null&&!busy)...[
        Text(record.title),
        Text('${record.kind.label} · ${record.state.label}'),
        Text('Recorded placement: ${record.year} · ${record.classLabel}${record.section.isEmpty?'':' · Section ${record.section}'}'),
        Text('Recorded on: ${record.recordedOn.toIso8601String().split('T').first}'),
        if(choice==null)...[
          FilledButton(onPressed:()=>_prepare(RecognitionReviewChoice.approve),child:const Text('Review approval')),
          OutlinedButton(onPressed:()=>_prepare(RecognitionReviewChoice.decline),child:const Text('Review decline')),
        ]else...[
          Text('Selected decision: ${choice.label}'),
          const Text('This is a private reviewer decision only. Nothing is released to learners or families.'),
          CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
            title:const Text('Confirm this exact recognition decision once')),
          FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmRecognitionReview(_school,review)
            ?()=>_submit(check:false):null,child:const Text('Save recognition decision once')),
        ],
      ],
      if(_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          RecognitionReviewOutcome.recorded=>'Exact review receipt and current saved decision matched. Nothing was released.',
          RecognitionReviewOutcome.observed=>'Exact chosen state observed for the known record. This does not establish who saved it.',
          RecognitionReviewOutcome.notSent=>'No decision request was sent. Return for fresh review.',
          RecognitionReviewOutcome.uncertain=>'Recognition decision could not be verified. Do not resend or choose the opposite decision.',
        })),
        if(_outcome==RecognitionReviewOutcome.uncertain&&review?.mayCheck==true&&!busy)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recognition without saving')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to recorded recognition')),
    ]);
  }
}


class _RecognitionDraftAuthorPane extends StatefulWidget{
  const _RecognitionDraftAuthorPane({super.key,required this.school,required this.student,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffRecognitionStudent student;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_RecognitionDraftAuthorPane> createState()=>_RecognitionDraftAuthorPaneState();
}
class _RecognitionDraftAuthorPaneState extends State<_RecognitionDraftAuthorPane>{
  late final _school=widget.school,_student=widget.student,_runtime=widget.runtime,_session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  final _recognitionAuthorTitle=TextEditingController();
  CancelToken? _request,_lifetime;
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  RecognitionDraftAuthoring? _author;
  RecognitionAuthorPlacement? _placement;
  RecognitionKind? _kind;
  RecognitionAuthorOutcome? _outcome;
  bool _retired=false,_failed=false,_invalid=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReadRecognitionDraftPlacement(_school,_student);
  bool get _current=>_scope&&(_lease==null||_session.isCurrentBearer(_lease!));
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _clearAuthor(){
    _author?.forget();_author=null;_placement=null;_kind=null;_recognitionAuthorTitle.clear();_confirmed=false;
  }
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_lifetime?.cancel();_lifetime=null;
    _clearAuthor();_outcome=null;_expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&!_current){setState(_retire);}}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }
  @override
  void didUpdateWidget(covariant _RecognitionDraftAuthorPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_retire();_recognitionAuthorTitle.dispose();super.dispose();
  }
  void _close(){_retire();widget.onBack();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState((){_request=request;_lifetime=request;});
    RecognitionDraftAuthoring? author;
    try{
      final lease=await _session.access();
      if(!_scope||request.isCancelled||!_session.isCurrentBearer(lease)){throw const NoWorkspaceSession();}
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired){setState(_retire);}});
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      author=await _runtime.directory.openRecognitionDraftAuthoring(_school,_student,lease,cancel:request);
    }catch(_){/* No private editor without current exact context. */}
    if(!_owns(request)){author?.forget();return;}
    setState((){_request=null;_author=author;_failed=author==null;});
  }
  Future<void> _prepare()async{
    final author=_author,placement=_placement,kind=_kind,title=_recognitionAuthorTitle.text;
    if(!_current||author==null||_request!=null||_outcome!=null||_failed||author.preview!=null)return;
    if(placement==null||kind==null||!validRecognitionAuthorTitle(title)){
      setState(()=>_invalid=true);return;
    }
    FocusScope.of(context).unfocus();
    final request=CancelToken();setState((){_request=request;_invalid=false;_recognitionAuthorTitle.clear();});
    var success=false;
    try{
      await _runtime.directory.prepareRecognitionDraftAuthor(_school,author,placement,kind,title,cancel:request);
      success=true;
    }catch(_){/* No preview after incomplete proof. */}
    if(!_owns(request)||!identical(_author,author))return;
    setState((){
      _request=null;_confirmed=false;_placement=null;_kind=null;
      if(!success){_clearAuthor();_failed=true;}
    });
  }
  Future<void> _submit({required bool check})async{
    final author=_author;
    if(!_current||author==null||_request!=null||
      (check?(_outcome!=RecognitionAuthorOutcome.uncertain||!author.mayCheck):
        (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmRecognitionDraftAuthor(_school,author)))) {
      return;
    }
    final request=CancelToken();setState((){_request=request;_confirmed=false;});
    final result=check?await _runtime.directory.checkRecognitionDraftAuthor(_school,author,cancel:request):
      await _runtime.directory.confirmRecognitionDraftAuthor(_school,author,confirmed:true,cancel:request);
    if(!_owns(request)||!identical(_author,author))return;
    setState((){
      _request=null;_outcome=result;
      if(result!=RecognitionAuthorOutcome.uncertain||!author.mayCheck){_clearAuthor();}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current&&!_retired){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Recognition authoring closed','Return for fresh current authority and student selection.'),
        TextButton(onPressed:_close,child:const Text('Return to recorded recognition')),
      ]);
    }
    final author=_author,preview=author?.preview,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      const _Heading('Create a private recognition draft','Positive recognition only · no release'),
      const Text('Use one positive achievement title without names, sensitive details, rankings, scores or discipline. Nothing is released or sent.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact recognition draft authoring'),
      if(_failed)const Text('Current exact draft context or review could not be verified. No creation is offered.'),
      if(!busy&&author!=null&&preview==null&&_outcome==null&&!_failed)...[
        if(author.schoolDay case final day?)Text('School date checked: ${day.toIso8601String().split('T').first}'),
        if(author.placements.isEmpty)const Text('No current placement was returned for this check.'),
        if(author.placements.isNotEmpty)...[
          const Text('Choose one exact current placement'),
          for(final row in author.placements)
            OutlinedButton(onPressed:()=>setState(()=>_placement=row),
              child:Text('${identical(_placement,row)?'Selected: ':''}${row.year} · ${row.classLabel}${row.section?.isNotEmpty==true?' · Section ${row.section}':''}')),
          const Text('Choose a positive recognition category'),
          for(final kind in RecognitionKind.values)
            OutlinedButton(onPressed:()=>setState(()=>_kind=kind),
              child:Text('${_kind==kind?'Selected: ':''}${kind.label}')),
          TextField(controller:_recognitionAuthorTitle,maxLength:100,decoration:const InputDecoration(labelText:'Positive achievement title')),
          if(_invalid)const Text('Choose a placement and category and enter one canonical positive title.'),
          FilledButton(onPressed:_prepare,child:const Text('Review exact private recognition draft')),
        ],
      ],
      if(preview!=null&&_outcome==null&&!busy)...[
        const Text('Reviewed exact private draft'),
        Text(preview.title),Text(preview.kind.label),
        Text('Placement: ${preview.year} · ${preview.classLabel}${preview.section.isEmpty?'':' · Section ${preview.section}'}'),
        Text('School date: ${preview.day.toIso8601String().split('T').first}'),
        const Text('The native review binds the exact hidden placement identity and title. It is not authorization or a reservation.'),
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current){setState(()=>_confirmed=value==true);}},
          title:const Text('Confirm this exact private recognition draft once')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmRecognitionDraftAuthor(_school,author!)?
          ()=>_submit(check:false):null,child:const Text('Create reviewed recognition draft once')),
      ],
      if(!busy&&_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          RecognitionAuthorOutcome.notSent=>'No draft creation request was sent. Return for fresh review.',
          RecognitionAuthorOutcome.uncertain=>'Draft creation could not be verified. Do not resend or search for a matching title.',
          RecognitionAuthorOutcome.recorded=>'Exact private recognition draft receipt and current readback matched. Nothing was released.',
          RecognitionAuthorOutcome.observed=>'The exact private draft from the known receipt was observed. Nothing was released.',
        })),
        if(_outcome==RecognitionAuthorOutcome.uncertain&&author?.mayCheck==true)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact known recognition draft only')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to recorded recognition')),
    ]);
  }
}
