part of 'workspace_screen.dart';

/// Separate selected-only observation. This pane intentionally has no
/// eligibility, proof token, approval or enrollment/apply action.
class _SelectedAcademicRolloverPreviewView extends StatefulWidget {
  const _SelectedAcademicRolloverPreviewView({
    required this.school,required this.runtime,required this.selection,required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final RolloverSelection selection;
  final VoidCallback onBack;
  @override
  State<_SelectedAcademicRolloverPreviewView> createState()=>_SelectedAcademicRolloverPreviewViewState();
}
class _SelectedAcademicRolloverPreviewViewState extends State<_SelectedAcademicRolloverPreviewView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _selection=widget.selection;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _request;
  SelectedRolloverRoster? _roster;
  final _picked=<SelectedRolloverLearner>{};
  SelectedRolloverObservation? _result;
  bool _failed=false;
  bool get _current=>mounted&&identical(_school,widget.school)&&identical(_runtime,widget.runtime)&&
    identical(_selection,widget.selection)&&_school.canPreviewAcademicRollover&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _clear(){
    _request?.cancel();_request=null;_roster=null;_picked.clear();_result=null;_failed=false;
  }
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _SelectedAcademicRolloverPreviewView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_scopeChanged);_clear();super.dispose();}
  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final roster=await _runtime.directory.selectedRolloverRoster(_school,_selection,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_request=null;_roster=roster;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _check()async{
    final roster=_roster;
    if(!_current||_request!=null||roster==null||_picked.isEmpty)return;
    final request=CancelToken(),selected=roster.learners.where(_picked.contains).toList();
    setState((){_request=request;_result=null;_failed=false;});
    try{
      final result=await _runtime.directory.selectedRolloverPreview(_school,roster,selected,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_request=null;_result=result;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      // No old names, selected IDs or result survive a failed current proof.
      setState((){_clear();_failed=true;});
    }
  }
  void _choose(SelectedRolloverLearner row,bool selected){
    if(!_current||_request!=null||(selected&&_picked.length>=50))return;
    setState((){
      if(selected){_picked.add(row);}else{_picked.remove(row);}
      _result=null;_failed=false;
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final roster=_roster,result=_result,busy=_request!=null;
    final source=_selection.source,target=_selection.target;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to rollover selection')),
      _Heading('Selected learner rollover reason preview',
        '${source.year.label} · ${source.label} · ${source.section} → ${target.year.label} · ${target.label} · ${target.section}'),
      const Text('Load the existing authorized first roster page only (up to 50 learners). Select individual learners to check the existing manual next-year recorded reasons. No full-class count, additional policy eligibility, approval or enrollment is established. No record is changed.'),
      OutlinedButton(onPressed:busy?null:_load,
        child:const Text('Load first authorized roster page')),
      if(_failed)
        Semantics(liveRegion:true,child:const Text('The exact selection could not be verified. No learner preview is shown.')),
      if(busy)
        const LinearProgressIndicator(semanticsLabel:'Checking exact selected rollover scope'),
      if(roster!=null)...[
        Semantics(liveRegion:true,child:Text('Selected learners: ${_picked.length} of at most 50')),
        if(roster.learners.isEmpty)
          const Text('No learners in this authorized first roster page.'),
        if(result==null)...[
          for(final row in roster.learners)
            CheckboxListTile(title:Text(row.label),subtitle:Text(row.number),
              value:_picked.contains(row),onChanged:busy||(!_picked.contains(row)&&_picked.length>=50)?null:
                (value)=>_choose(row,value==true)),
          FilledButton(onPressed:busy||_picked.isEmpty?null:_check,
            child:const Text('Check exact selected recorded reasons')),
        ]else...[
          Semantics(liveRegion:true,child:const Text('Recorded reasons available for the exact selected learners only.')),
          Text('School day at check: ${result.schoolDay.toIso8601String().substring(0,10)}'),
          Text(result.targetIsNextYear?'The selected target met the recorded next-year date rule.':
            'The selected target did not meet the recorded next-year date rule.'),
          for(final row in result.rows)
            Card(child:ListTile(title:Text('${row.label} · ${row.number}'),
              subtitle:Text(row.reason.label))),
          OutlinedButton(onPressed:()=>setState(()=>_result=null),
            child:const Text('Change selected learners')),
        ],
      ],
    ]);
  }
}
