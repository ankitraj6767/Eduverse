part of 'workspace_screen.dart';

/// Independent explicit GET-only observation. It has no review ticket,
/// mutation authority, causal receipt, or retained learner identifiers.
class _RecordedPromotionObservationView extends StatefulWidget {
  const _RecordedPromotionObservationView({super.key,required this.school,
    required this.runtime,required this.placement,required this.selection,
    this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StudentPlacement placement;
  final RolloverSelection selection;
  final VoidCallback? onBack;
  @override
  State<_RecordedPromotionObservationView> createState()=>_RecordedPromotionObservationViewState();
}
class _RecordedPromotionObservationViewState extends State<_RecordedPromotionObservationView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _placement=widget.placement;
  late final _selection=widget.selection;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _pending;
  RecordedPromotionObservation? _result;
  bool _failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
      identical(widget.placement,_placement)&&identical(widget.selection,_selection)&&
      _school.canPreviewAcademicRollover&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&
      _session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  void _clear(){_pending?.cancel();_pending=null;_result=null;_failed=false;}
  void _changed(){if(mounted&&!_current) setState(_clear);}
  @override
  void didUpdateWidget(covariant _RecordedPromotionObservationView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current) _clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _check()async{
    if(!_current||_pending!=null) return;
    final request=CancelToken();
    setState((){_clear();_pending=request;});
    try{
      final result=await _runtime.directory.observeRecordedPromotion(
        _school,_placement,_selection,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled) return;
      setState((){_pending=null;_result=result;});
    }catch(_){
      if(!_current||!identical(_pending,request)) return;
      setState((){_pending=null;_failed=true;});
    }
  }
  @override
  Widget build(BuildContext context){
    if(!_current) return const SizedBox.shrink();
    final back=widget.onBack,result=_result;
    final content=<Widget>[
      if(back!=null)...[
        _Heading('Independent recorded promotion observation',_school.displayName),
        _RolloverClassLabel(_selection.source,descriptor:'Recorded source class'),
        _RolloverClassLabel(_selection.target,descriptor:'Exact target class'),
      ],
      const Text('Check only whether this exact source-to-target promotion is recorded. No promotion request will be sent.'),
      if(_pending!=null) const LinearProgressIndicator(semanticsLabel:'Checking exact recorded promotion'),
      if(_failed) Semantics(liveRegion:true,child:const Text(
        'The recorded promotion observation could not be verified. No conclusion is shown.')),
      if(result!=null) Semantics(liveRegion:true,child:Text(
        result==RecordedPromotionObservation.matching
          ?'A matching recorded promotion to this exact target was observed. This does not establish which request recorded it or current enrollment.'
          :'A matching recorded promotion was not observed. This does not establish that an interrupted request failed or allow a resend.')),
      OutlinedButton(onPressed:_pending==null?_check:null,
        child:const Text('Check matching recorded promotion only')),
      if(back!=null) OutlinedButton(onPressed:back,child:const Text('Back to review selection')),
    ];
    return back!=null
      ?ListView(padding:const EdgeInsets.all(16),children:content)
      :Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:content);
  }
}
