part of 'workspace_screen.dart';

class _StudentNameCorrectionView extends StatefulWidget{
  const _StudentNameCorrectionView({super.key,required this.school,required this.row,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StudentSummary row;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_StudentNameCorrectionView> createState()=>_StudentNameCorrectionViewState();
}

class _StudentNameCorrectionViewState extends State<_StudentNameCorrectionView>{
  late final _school=widget.school;
  late final _row=widget.row;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _name=TextEditingController();
  AccessLease? _lease;
  VoidCallback? _unregister;
  CancelToken? _request;
  ReviewedStudentName? _review;
  StudentNameCorrectionOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.row,_row)&&
    identical(widget.runtime,_runtime)&&_school.canCorrectStudentName&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  bool get _canUse=>_current&&_lease!=null&&_session.isCurrentBearer(_lease!);
  void _clear(){
    _unregister?.call();_unregister=null;_lease=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;_name.clear();
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);_prime();}
  Future<void> _prime()async{
    try{
      final lease=await _session.access();
      if(!_current||!_session.isCurrentBearer(lease))return;
      _unregister=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      setState(()=>_lease=lease);
    }catch(_){if(mounted)setState(_clear);}
  }
  @override
  void didUpdateWidget(covariant _StudentNameCorrectionView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_name.dispose();super.dispose();}
  Future<void> _load()async{
    if(!_canUse||_request!=null||_review!=null||_outcome!=null)return;
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final review=await _runtime.directory.reviewKnownStudentName(_school,_row,cancel:request);
      if(!_canUse||!identical(_request,request)||request.isCancelled){review.forget();return;}
      setState((){_request=null;_review=review;_name.text=review.name??'';});
    }catch(_){
      if(!_canUse||!identical(_request,request))return;
      setState((){_request=null;_failed=true;_name.clear();});
    }
  }
  void _prepare(){
    final review=_review;
    if(!_canUse||review==null||_request!=null||_outcome!=null)return;
    final valid=_runtime.directory.prepareStudentName(_school,_row,review,_name.text);
    setState((){_failed=!valid;_confirmed=false;if(valid)_name.clear();});
  }
  Future<void> _send({required bool check})async{
    final review=_review;
    if(!_canUse||review==null||_request!=null||
        (!check&&(!_confirmed||_outcome!=null))||
        (check&&(_outcome!=StudentNameCorrectionOutcome.uncertain||!review.mayCheck))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkStudentName(_school,_row,review,cancel:request)
      :await _runtime.directory.confirmStudentName(_school,_row,review,cancel:request);
    if(!_canUse||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=outcome;_name.clear();
      if(outcome!=StudentNameCorrectionOutcome.uncertain){_review?.forget();_review=null;}
    });
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,proposed=review?.proposedName,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to fresh student directory')),
      const _Heading('Correct one student display name','Private exact student record'),
      const Text('Only the current display name is changed. Student number, enrollment, guardians, identity links and historical documents are not edited.'),
      if(!_canUse)const Text('Return to the directory for a fresh selection.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact student record'),
      if(_failed)const Text('The exact student, current authority or proposed name could not be verified. No correction was sent.'),
      if(_canUse&&review==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Check exact selected student')),
      if(_canUse&&review!=null&&outcome==null&&!busy)...[
        Text('Student number: ${review.number}'),Text('Current display name: ${review.name}'),
        Text('Recorded revision: ${review.revision}'),
        if(proposed==null)...[
          TextField(controller:_name,maxLength:160,decoration:const InputDecoration(labelText:'Corrected display name')),
          FilledButton(onPressed:_prepare,child:const Text('Review corrected display name')),
        ]else...[
          Text('Proposed display name: $proposed'),
          CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
            title:const Text('I confirm changing only this exact student display name once.')),
          FilledButton(onPressed:_confirmed?()=>_send(check:false):null,child:const Text('Save reviewed display name')),
        ],
      ],
      if(_canUse&&outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StudentNameCorrectionOutcome.recorded=>'Exact display-name correction recorded and independently verified.',
          StudentNameCorrectionOutcome.observed=>'Matching display name observed in a read-only check. This does not establish which request changed it.',
          StudentNameCorrectionOutcome.notSent=>'No correction request was sent by this confirmation. Return for a fresh student selection.',
          StudentNameCorrectionOutcome.uncertain=>'The exact correction outcome could not be verified. Do not submit again.',
        })),
        if(outcome==StudentNameCorrectionOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:const Text('Check exact recorded name only')),
      ],
    ]);
  }
}
