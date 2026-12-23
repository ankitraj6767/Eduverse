part of 'workspace_screen.dart';

class _ReviewedSubjectGroupMembershipView extends StatefulWidget {
  const _ReviewedSubjectGroupMembershipView({super.key,required this.school,required this.group,required this.year,
    required this.runtime,required this.close});
  final SchoolMembership school;
  final SubjectGroupDetail group;
  final SubjectGroupYear year;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedSubjectGroupMembershipView> createState()=>_ReviewedSubjectGroupMembershipViewState();
}
class _ReviewedSubjectGroupMembershipViewState extends State<_ReviewedSubjectGroupMembershipView>{
  late final _school=widget.school;
  late final _group=widget.group;
  late final _year=widget.year;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  SubjectGroupMembershipBasis? _basis;
  final _desired=<GroupCatalogSubject>[];
  SubjectGroupMembershipProposal? _proposal;
  ReviewedSubjectGroupMembership? _review;
  SubjectGroupMembershipOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.group,_group)&&identical(widget.year,_year)&&
    identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _school.canConfigureSubjectGroupOrder;
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _review?.forget();_review=null;_proposal=null;_outcome=null;_basis=null;_desired.clear();
    _failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedSubjectGroupMembershipView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _load()async{
    if(!_current||_pending!=null)return;
    final request=CancelToken();
    setState((){_clear();_pending=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final basis=await _runtime.directory.openSubjectGroupMembership(_school,_group,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){_pending=null;_basis=basis;_desired.addAll(basis.current);});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  void _move(int from,int to){
    if(!_current||_pending!=null||to<0||to>=_desired.length)return;
    setState((){final item=_desired.removeAt(from);_desired.insert(to,item);_failed=false;});
  }
  Future<void> _prepare()async{
    final basis=_basis;
    if(!_current||basis==null||_pending!=null)return;
    final proposal=SubjectGroupMembershipProposal.prepare(basis,_desired);
    if(proposal==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    setState((){_pending=request;_failed=false;_confirmed=false;_review?.forget();_review=null;_proposal=null;});
    try{
      final review=await _runtime.directory.reviewSubjectGroupMembership(_school,proposal,cancel:request);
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
        (recovery?(_outcome!=SubjectGroupMembershipOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmSubjectGroupMembership(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery?await _runtime.directory.checkSubjectGroupMembership(_school,review,cancel:request):
      await _runtime.directory.confirmSubjectGroupMembership(_school,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_proposal=null;_basis=null;_desired.clear();
      if(result!=SubjectGroupMembershipOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final basis=_basis,proposal=_proposal,review=_review,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to subject group selection')),
      _Heading('Review configured subject membership',_year.label),
      Text('${_group.header.label} · ${_group.header.code} · Selected revision ${_group.header.revision}'),
      const Text('Change the configured ordered set of subjects in this exact active group. The code and label stay unchanged. No learner choices, teacher assignments, timetable, assessment or fees are changed.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact subject membership'),
      if(_failed)const Text('The exact current group, subject choices or proposed changed set could not be verified. No confirmation was sent.'),
      if(basis==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Load exact current membership and year subjects')),
      if(basis!=null&&proposal==null&&outcome==null&&!busy)...[
        const Text('Current configured subjects'),
        for(var i=0;i<basis.current.length;i++)Text('${i+1}. ${basis.current[i].label} · ${basis.current[i].code}'),
        const Text('Proposed ordered set: explicitly add or remove subjects; keep 1–16. For ordering alone, return to the existing subject order tool.'),
        for(var i=0;i<_desired.length;i++)
          Card(child:Column(children:[
            Text('${i+1}. ${_desired[i].label} · ${_desired[i].code}'),
            Wrap(alignment:WrapAlignment.spaceEvenly,children:[
              IconButton(onPressed:i==0?null:()=>_move(i,i-1),tooltip:'Move ${_desired[i].label} up',icon:const Icon(Icons.arrow_upward)),
              IconButton(onPressed:i==_desired.length-1?null:()=>_move(i,i+1),tooltip:'Move ${_desired[i].label} down',icon:const Icon(Icons.arrow_downward)),
              TextButton(onPressed:()=>setState((){_desired.removeAt(i);_failed=false;}),child:Text('Remove ${_desired[i].code}')),
            ]),
          ])),
        const Text('Add known subjects from this exact year'),
        for(final subject in basis.catalogue.where((s)=>!_desired.contains(s)))
          ListTile(title:Text('${subject.code} · ${subject.label}'),
            onTap:_desired.length<16?()=>setState((){_desired.add(subject);_failed=false;}):null),
        FilledButton(onPressed:SubjectGroupMembershipProposal.prepare(basis,_desired)==null?null:_prepare,
          child:const Text('Review exact changed membership')),
      ],
      if(proposal!=null&&review!=null&&outcome==null&&!busy)...[
        const Text('Exact configured membership review'),
        const Text('Previously configured order'),
        for(var i=0;i<proposal.basis.current.length;i++)Text('${i+1}. ${proposal.basis.current[i].label} · ${proposal.basis.current[i].code}'),
        const Text('Proposed configured order'),
        for(var i=0;i<proposal.desired.length;i++)Text('${i+1}. ${proposal.desired[i].label} · ${proposal.desired[i].code}'),
        const Text('Current authority, group revision and exact selected subjects will be checked again. This is not a reservation.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm this exact changed subject set and order once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmSubjectGroupMembership(_school,review)
          ?()=>_send(recovery:false):null,child:const Text('Confirm exact subject membership change')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_proposal=null;_confirmed=false;}),
          child:const Text('Return without changing')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          SubjectGroupMembershipOutcome.recorded=>'Matching configured subject membership and order recorded and verified. No learner or teacher assignment is established.',
          SubjectGroupMembershipOutcome.observed=>'Matching configured membership and order observed in a read-only check. This does not prove which attempt changed it.',
          SubjectGroupMembershipOutcome.notSent=>'No membership confirmation was sent. Return for a fresh exact selection.',
          SubjectGroupMembershipOutcome.uncertain=>review?.hasContradictoryObservation==true
            ?'A later or contradictory configured revision was observed. No matching outcome is verified. Do not resend.'
            :'The membership outcome could not be verified. Do not resend. Check the exact group only.',
        })),
        if(outcome==SubjectGroupMembershipOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact recorded membership only')),
      ],
    ]);
  }
}
