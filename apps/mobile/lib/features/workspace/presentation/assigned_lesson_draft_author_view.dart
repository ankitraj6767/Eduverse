part of 'workspace_screen.dart';

/// Private draft authoring stays separate from the existing exact plan reader
/// and its curriculum projection. The native original-teacher gate is checked
/// before editable fields and again immediately before the one reviewed PUT.
class _AssignedLessonDraftAuthorView extends StatefulWidget {
  const _AssignedLessonDraftAuthorView({required this.school,required this.assigned,
    required this.selection,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final AssignedLessonDate selection;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_AssignedLessonDraftAuthorView> createState()=>_AssignedLessonDraftAuthorViewState();
}

class _AssignedLessonDraftAuthorViewState extends State<_AssignedLessonDraftAuthorView> {
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _selection=widget.selection;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _objective=TextEditingController(),_wrap=TextEditingController();
  final _activities=List.generate(8,(_)=>TextEditingController());
  int _activityCount=1;
  CancelToken? _request;
  ReviewedAssignedLessonDraft? _review;
  ReviewedAssignedLessonIntent? _intent;
  ReviewedLessonDraftOutcome? _outcome;
  bool _confirmed=false,_failed=false,_invalid=false;

  bool get _current=>mounted&&identical(widget.school,_school)&&
      identical(widget.assigned,_assigned)&&identical(widget.selection,_selection)&&
      identical(widget.runtime,_runtime)&&_school.canReadAssignedLessonPlans&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      _session.generation==_generation&&_session.protectedReadEpoch==_epoch;

  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _AssignedLessonDraftAuthorView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  void _disposeActivities(){
    for(final c in _activities){c.dispose();}
  }
  void _clear(){
    _request?.cancel();_request=null;_review=null;_intent=null;_outcome=null;
    _confirmed=false;_failed=false;_invalid=false;
    _objective.clear();_wrap.clear();
    for(final c in _activities){c.clear();}
    _activityCount=1;
  }
  @override
  void dispose(){
    _session.removeListener(_scopeChanged);
    _request?.cancel();_objective.dispose();_wrap.dispose();_disposeActivities();
    _review=null;_intent=null;super.dispose();
  }

  Future<void> _load() async {
    if(!_current||_request!=null||_outcome==ReviewedLessonDraftOutcome.uncertain)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    ReviewedAssignedLessonDraft? result;
    try{
      result=await _runtime.directory.reviewAssignedLessonDraft(
        _school,_assigned,_selection,cancel:request);
    }catch(_){
      // Do not present old or partial editable data when exact review fails.
    }
    if(!_current||!identical(_request,request))return;
    final ready=result;
    setState((){
      _request=null;_review=ready;_failed=ready==null;
      if(ready!=null){
        final text=ready.content;
        _objective.text=text?.objective??'';
        _wrap.text=text?.wrapUp??'';
        final lines=text?.activities??const [''];
        _activityCount=lines.length;
        for(final (index,line) in lines.indexed){
          _activities[index].text=line;
        }
      }
    });
  }

  void _prepare(){
    final review=_review;
    if(!_current||review==null||_request!=null||_outcome!=null)return;
    FocusScope.of(context).unfocus();
    final intent=_runtime.directory.prepareAssignedLessonDraft(
      review,_objective.text,_activities.take(_activityCount).map((c)=>c.text).toList(),_wrap.text);
    setState((){_intent=intent;_confirmed=false;_invalid=intent==null;});
  }

  Future<void> _confirm() async {
    final intent=_intent;
    if(!_current||intent==null||!_confirmed||_request!=null||_outcome!=null)return;
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=await _runtime.directory.confirmAssignedLessonDraft(
      _school,_assigned,_selection,intent,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_outcome=outcome;});
  }

  Widget _field(TextEditingController controller,String label)=>TextField(
    controller:controller,maxLength:480,maxLines:1,autocorrect:false,
    enableSuggestions:false,enabled:_request==null,
    decoration:InputDecoration(labelText:label),
    onChanged:(_)=>setState((){_invalid=false;_confirmed=false;}));

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,intent=_intent,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to exact lesson plan')),
      _Heading('Review private lesson draft','${_assigned.label} · ${_selection.period.subjectLabel}'),
      Text('Selected school date: ${MaterialLocalizations.of(context).formatFullDate(_selection.day)}'),
      Text('Scheduled school wall time: ${_selection.period.startsAt} to ${_selection.period.endsAt}'),
      const Text('For your original assigned period only. Plain group planning text, no names or other personal details, links or markup. This does not record completed teaching, participation or attendance.'),
      if(review==null&&outcome==null)
        FilledButton(onPressed:busy?null:_load,child:const Text('Check exact current draft authority')),
      if(_failed)
        Semantics(liveRegion:true,child:const Text('Exact current draft authority could not be verified, or an earlier save is unresolved. No save is offered.')),
      if(review!=null&&outcome==null)...[
        Text('Reviewed school day: ${review.schoolDay} · ${review.timezone}'),
        Text(review.revision==0?'No saved draft at this exact check.':'Current draft revision: ${review.revision}'),
        if(intent==null)...[
          _field(_objective,'Objective (plain text)'),
          for(final (index,controller) in _activities.take(_activityCount).indexed)...[
            _field(controller,'Planned activity ${index+1}'),
            if(_activityCount>1)
              OutlinedButton(onPressed:busy?null:()=>setState((){
                for(var i=index;i<_activityCount-1;i++){
                  _activities[i].text=_activities[i+1].text;
                }
                _activities[--_activityCount].clear();_invalid=false;
              }),child:Text('Remove activity ${index+1}')),
          ],
          if(_activityCount<8)
            OutlinedButton(onPressed:busy?null:()=>setState((){_activityCount++;_invalid=false;}),
              child:const Text('Add one planned activity')),
          _field(_wrap,'Optional wrap-up'),
          if(_invalid)Semantics(liveRegion:true,child:const Text(
            'Enter one objective and 1–8 nonblank plain activities, each at most 240 characters. Check current authority.')),
          FilledButton(onPressed:busy?null:_prepare,child:const Text('Review exact draft content')),
        ]else...[
          const Text('Review the exact text that will be sent. The school additionally normalizes Unicode to NFC. A different returned text cannot be confirmed as an exact match.'),
          _PlanTextCard('Objective',intent.content.objective),
          for(final (index,line) in intent.content.activities.indexed)
            _PlanTextCard('Planned activity ${index+1}',line),
          if(intent.content.wrapUp case final text?)_PlanTextCard('Wrap-up',text),
          OutlinedButton(onPressed:busy?null:()=>setState((){_intent=null;_confirmed=false;}),
            child:const Text('Edit reviewed content')),
          CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('Confirm this exact dated group-planning draft once')),
          FilledButton(onPressed:busy||!_confirmed?null:_confirm,child:const Text('Save reviewed lesson draft once')),
        ],
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact lesson draft'),
      if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReviewedLessonDraftOutcome.recorded=>'The exact saved draft and receipt matched at the current check. This does not record teaching or attendance.',
          ReviewedLessonDraftOutcome.notSent=>'No save request was sent. Review the exact current occurrence again before saving.',
          ReviewedLessonDraftOutcome.uncertain=>'The result could not be verified. Do not resend. Return to the exact read-only plan to check what is currently recorded. A later revision does not establish this attempt.',
        })),
        if(outcome==ReviewedLessonDraftOutcome.notSent||outcome==ReviewedLessonDraftOutcome.recorded)
          OutlinedButton(onPressed:busy?null:_load,child:const Text('Review current draft again')),
      ],
    ]);
  }
}
