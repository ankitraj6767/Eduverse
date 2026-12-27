part of 'workspace_screen.dart';

class _PlacementTransitionContextView extends StatefulWidget {
  const _PlacementTransitionContextView({
    required this.school,
    required this.student,
    required this.placement,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final StudentPlacementLink student;
  final StudentPlacement placement;
  final WorkspaceRuntime runtime;

  @override
  State<_PlacementTransitionContextView> createState()=>_PlacementTransitionContextViewState();
}

class _PlacementTransitionContextViewState extends State<_PlacementTransitionContextView>{
  late final _school=widget.school,_student=widget.student,_placement=widget.placement,_runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  AccessLease? _lease;
  CancelToken? _request;
  VoidCallback? _cleanup;
  Timer? _expiry;
  PlacementTransitionContext? _record;
  Object? _error;
  bool _retired=false,_loading=true;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.placement,_placement)&&identical(widget.runtime,_runtime)&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReadKnownPlacementTransition(_school,_student,_placement);
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_record=null;_error=null;_loading=false;
    _expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_load());
  }
  @override
  void didUpdateWidget(covariant _PlacementTransitionContextView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}

  Future<void> _load()async{
    if(!_scope){
      if(mounted&&!_retired)setState(_retire);
      return;
    }
    if(_request!=null)return;
    final request=CancelToken();
    setState((){_request=request;_record=null;_error=null;_loading=true;});
    try{
      final lease=_lease??await _session.access();
      if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      if(_lease==null){
        _lease=lease;
        _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
        _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      }
      final result=await _runtime.directory.readPlacementTransitionContext(_school,_student,_placement,
        ownerLease:lease,cancel:request);
      if(!_owns(request)){
        if(mounted&&!_retired&&identical(_request,request))setState(_retire);
        return;
      }
      setState((){_record=result;_request=null;_loading=false;});
    }catch(error){
      if(!_scope){
        if(mounted&&!_retired)setState(_retire);
        return;
      }
      if(!identical(_request,request))return;
      if(!_current){setState(_retire);return;}
      setState((){_request=null;_record=null;_error=error;_loading=false;});
    }
  }

  @override
  Widget build(BuildContext context){
    if(!_scope||(_lease!=null&&!_current)){_retire();}
    if(_retired)return const _Notice('Placement transition context unavailable','Return to placement history for a fresh current check.');
    if(_loading)return const _Busy();
    if(_error case final error?){
      return Semantics(liveRegion:true,child:_ErrorNotice(
        error,retry:_load,signOut:_session.signOut,unavailableTitle:'Placement transition context could not be verified'));
    }
    final record=_record!;
      final date = MaterialLocalizations.of(
        context,
      ).formatFullDate(record.schoolToday);
      String result(bool value) => value ? 'Yes' : 'No';
      return _List(
        count: 8,
        item: (_, index) => switch (index) {
          0 => _Heading(
            'Placement transition context',
            '${_placement.yearLabel} · ${_placement.classLabel} · Section ${_placement.section}',
          ),
          1 => Text(
            'School date at lookup: $date · School zone: ${record.timezone}',
          ),
          2 => const Text(
            'These are recorded facts and configured dates only. They do not establish current enrollment, eligibility, a withdrawal decision, or an effective date.',
          ),
          3 => _PlanTextCard(
            'Selected academic year includes this school date',
            result(record.sourceYearContainsSchoolToday),
          ),
          4 => _PlanTextCard(
            'Outgoing promotion recorded for this placement',
            result(record.hasExactOutgoingPromotion),
          ),
          5 => _PlanTextCard(
            'Another recorded placement year includes this school date',
            result(record.otherPlacementYearIncludesSchoolToday),
          ),
          6 => _PlanTextCard(
            'Another recorded placement year starts later',
            result(record.hasLaterDatedPlacementYear),
          ),
          _ => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: _load,
              child: const Text('Refresh placement transition context'),
            ),
          ),
        },
      );
  }
}
