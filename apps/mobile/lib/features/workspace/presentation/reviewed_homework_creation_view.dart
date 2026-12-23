part of 'workspace_screen.dart';

class _ReviewedHomeworkCreationView extends StatefulWidget {
  const _ReviewedHomeworkCreationView({super.key,required this.school,required this.assigned,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedHomeworkCreationView> createState()=>_ReviewedHomeworkCreationViewState();
}
class _ReviewedHomeworkCreationViewState extends State<_ReviewedHomeworkCreationView> {
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _title=TextEditingController(),_instructions=TextEditingController(),_due=TextEditingController();
  HomeworkCreationChoices? _choices;
  List<HomeworkCreationTerm> _terms=const [];
  List<HomeworkCreationSubject> _subjects=const [];
  HomeworkCreationTerm? _term;
  HomeworkCreationSubject? _subject;
  HomeworkCreationProposal? _proposal;
  ReviewedHomeworkCreation? _review;
  HomeworkCreationOutcome? _outcome;
  CancelToken? _request;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
      identical(widget.runtime,_runtime)&&_school.canReviewAssignedPrivateHomework&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;_proposal=null;_outcome=null;
    _choices=null;_terms=const [];_subjects=const [];_term=null;_subject=null;
    _title.clear();_instructions.clear();_due.clear();_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedHomeworkCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_clear();_title.dispose();_instructions.dispose();_due.dispose();
    super.dispose();
  }
  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final choices=await _runtime.directory.homeworkCreationChoices(_school,_assigned,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_choices=choices;_terms=choices.terms;_subjects=choices.subjects;_request=null;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }

  Future<void> _reviewProposal()async{
    final choices=_choices,term=_term,subject=_subject;
    if(!_current||_request!=null||choices==null||term==null||subject==null)return;
    final proposal=HomeworkCreationProposal.prepare(choices,term,subject,_due.text,_title.text,_instructions.text);
    if(proposal==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_request=request;_failed=false;_review?.forget();_review=null;_proposal=null;_confirmed=false;});
    try{
      final reply=await _runtime.directory.reviewHomeworkCreation(_school,_assigned,proposal,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled){reply.forget();return;}
      setState((){_request=null;_review=reply;_proposal=proposal;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
        (recovery?(_outcome!=HomeworkCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmHomeworkCreation(_school,_assigned,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkHomeworkCreation(_school,_assigned,review,cancel:request)
      :await _runtime.directory.confirmHomeworkCreation(_school,_assigned,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=result;_proposal=null;
      _title.clear();_instructions.clear();_due.clear();_term=null;_subject=null;
      _choices=null;_terms=const [];_subjects=const [];
      if(result!=HomeworkCreationOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,proposal=_proposal,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to private homework')),
      _Heading('Review creation of one private homework draft',
        '${_assigned.yearLabel} · ${_assigned.label} · Section ${_assigned.section}'),
      const Text('Create one exact private draft only. No publication, learner access, submission or notice is requested.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact private homework creation'),
      if(_failed)const Text('The exact proposal or current scope could not be verified. No creation confirmation was sent.'),
      if(_choices==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Load current homework creation choices')),
      if(_choices!=null&&proposal==null&&outcome==null&&!busy)...[
        const Text('Choose a term and subject. No choice is selected automatically.'),
        if(_terms.isEmpty||_subjects.isEmpty)const Text('No complete current term or subject choice was returned.'),
        if(_term==null)
          for(final term in _terms)
            ListTile(title:Text(term.label),subtitle:Text(_labelDateRange(context,term.startsOn,term.endsOn)),
              onTap:()=>setState((){_term=term;_due.clear();_failed=false;})),
        if(_term!=null)...[
          Text('Selected term: ${_term!.label}'),
          OutlinedButton(onPressed:()=>setState((){_term=null;_subject=null;_due.clear();_failed=false;}),
            child:const Text('Change term')),
          if(_subject==null)
            for(final subject in _subjects)
              ListTile(title:Text('${subject.code} · ${subject.label}'),
                onTap:()=>setState((){_subject=subject;_failed=false;})),
        ],
        if(_subject!=null)...[
          Text('Selected subject: ${_subject!.code} · ${_subject!.label}'),
          OutlinedButton(onPressed:()=>setState((){_subject=null;_failed=false;}),
            child:const Text('Change subject')),
        ],
        if(_term!=null&&_subject!=null)...[
          TextField(controller:_due,maxLength:10,keyboardType:TextInputType.datetime,
            decoration:const InputDecoration(labelText:'Due school date (YYYY-MM-DD)')),
          TextField(controller:_title,maxLength:140,decoration:const InputDecoration(labelText:'Draft homework title')),
          TextField(controller:_instructions,maxLength:4000,minLines:3,maxLines:8,
            decoration:const InputDecoration(labelText:'Draft homework instructions')),
          FilledButton(onPressed:_reviewProposal,child:const Text('Request exact draft creation review')),
        ],
      ],
      if(review!=null&&proposal!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed private draft'),
        Text('${proposal.term.label} · ${proposal.subject.code} · ${proposal.subject.label}'),
        Text('Due ${proposal.dueOn.toIso8601String().split('T').first}'),
        Text(proposal.title),Text(proposal.instructions),
        const Text('The review is not a reservation. Native current authority and due-date context will be checked again before creating.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm requesting this exact private homework draft once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmHomeworkCreation(_school,_assigned,review)
          ?()=>_send(recovery:false):null,child:const Text('Confirm reviewed draft creation')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_proposal=null;_confirmed=false;}),
          child:const Text('Return without creating')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          HomeworkCreationOutcome.recorded=>'Matching recorded homework creation confirmed by its exact receipt. This is not a claim of current draft status, publication, delivery or which attempt created it.',
          HomeworkCreationOutcome.observed=>'Matching recorded homework creation observed in a read-only check. This does not identify which attempt created it or its current publication status.',
          HomeworkCreationOutcome.notSent=>'No creation confirmation was sent. Return for a fresh review.',
          HomeworkCreationOutcome.uncertain=>'The creation outcome could not be verified. Do not resend. Check only the existing exact operation.',
        })),
        if(outcome==HomeworkCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact recorded homework creation only')),
      ],
    ]);
  }
}
