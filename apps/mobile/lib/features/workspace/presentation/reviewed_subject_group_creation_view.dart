part of 'workspace_screen.dart';

class _ReviewedSubjectGroupCreationView extends StatefulWidget {
  const _ReviewedSubjectGroupCreationView({super.key,required this.school,required this.year,
    required this.runtime,required this.close});
  final SchoolMembership school;
  final SubjectGroupYear year;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedSubjectGroupCreationView> createState()=>_ReviewedSubjectGroupCreationViewState();
}
class _ReviewedSubjectGroupCreationViewState extends State<_ReviewedSubjectGroupCreationView>{
  late final _school=widget.school;
  late final _year=widget.year;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _code=TextEditingController(),_label=TextEditingController();
  SubjectGroupCreationChoices? _choices;
  final _selected=<GroupCatalogSubject>[];
  SubjectGroupCreationProposal? _proposal;
  ReviewedSubjectGroupCreation? _review;
  SubjectGroupCreationOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.year,_year)&&
    identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&
    _session.protectedReadEpoch==_epoch&&_runtime.directory.canCreateSubjectGroup(_school,_year);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _review?.forget();_review=null;_proposal=null;_outcome=null;_choices=null;_selected.clear();
    _code.clear();_label.clear();_failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedSubjectGroupCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_code.dispose();_label.dispose();super.dispose();}
  Future<void> _load()async{
    if(!_current||_pending!=null)return;
    final request=CancelToken();
    setState((){_clear();_pending=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final choices=await _runtime.directory.subjectGroupCreationChoices(_school,_year,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){_pending=null;_choices=choices;});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  Future<void> _prepare()async{
    final choices=_choices;
    if(!_current||choices==null||_pending!=null)return;
    final proposal=SubjectGroupCreationProposal.prepare(choices,_code.text,_label.text,_selected);
    if(proposal==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_pending=request;_failed=false;_confirmed=false;_review?.forget();_review=null;_proposal=null;});
    try{
      final review=await _runtime.directory.reviewSubjectGroupCreation(_school,proposal,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled){review.forget();return;}
      setState((){_pending=null;_review=review;_proposal=proposal;});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||_pending!=null||review==null||
        (recovery?(_outcome!=SubjectGroupCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmSubjectGroupCreation(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkSubjectGroupCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmSubjectGroupCreation(_school,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_proposal=null;_choices=null;_selected.clear();_code.clear();_label.clear();
      if(result!=SubjectGroupCreationOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final choices=_choices,proposal=_proposal,review=_review,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to subject groups')),
      _Heading('Review creation of one subject group',_year.label),
      const Text('Configure one previously unused code and an ordered group of existing subjects. This does not allocate learners or teachers, alter timetables, or record delivery.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact subject group creation'),
      if(_failed)const Text('The exact unused code, selected subjects, label or current scope could not be verified. No creation confirmation was sent.'),
      if(choices==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Load current year subject choices')),
      if(choices!=null&&proposal==null&&outcome==null&&!busy)...[
        TextField(controller:_code,maxLength:24,decoration:const InputDecoration(labelText:'New canonical group code')),
        TextField(controller:_label,maxLength:256,decoration:const InputDecoration(labelText:'New neutral group label')),
        const Text('Choose 1–16 subjects in the desired order. No subjects are selected by default.'),
        for(var i=0;i<_selected.length;i++)
          ListTile(title:Text('${i+1}. ${_selected[i].label} · ${_selected[i].code}'),
            trailing:TextButton(onPressed:()=>setState(()=>_selected.removeAt(i)),child:const Text('Remove'))),
        for(final subject in choices.subjects.where((s)=>!_selected.contains(s)))
          ListTile(title:Text('${subject.code} · ${subject.label}'),
            onTap:_selected.length<16?()=>setState(()=>_selected.add(subject)):null),
        FilledButton(onPressed:_prepare,child:const Text('Request exact unused-code creation review')),
      ],
      if(proposal!=null&&review!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed new group'),
        Text('Code: ${proposal.code}'),
        Text('Native normalized label: ${review.label}'),
        if(proposal.label!=review.label)Text('Original entered label: ${proposal.label}'),
        for(var i=0;i<proposal.subjects.length;i++)
          Text('${i+1}. ${proposal.subjects[i].label} · ${proposal.subjects[i].code}'),
        const Text('The code was unused at review. This is not a reservation. Current authority and exact unused-code review will be checked again.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm creating this exact normalized group and order once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmSubjectGroupCreation(_school,review)
          ?()=>_send(recovery:false):null,child:const Text('Confirm exact subject group creation')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_proposal=null;_confirmed=false;}),
          child:const Text('Return without creating')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          SubjectGroupCreationOutcome.recorded=>'The exact new group and configured order are recorded and verified. This does not establish learner or teacher assignment.',
          SubjectGroupCreationOutcome.observed=>'A matching active revision-one group was observed. This read-only check does not prove which attempt created it.',
          SubjectGroupCreationOutcome.notSent=>'No creation confirmation was sent. Return to start a new deliberate review.',
          SubjectGroupCreationOutcome.uncertain=>'The creation outcome could not be verified. Do not resend. Check the exact code only.',
        })),
        if(outcome==SubjectGroupCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact recorded subject group only')),
      ],
    ]);
  }
}
