part of 'workspace_screen.dart';

class _KnownAdmissionPipelineCopyReviewView extends StatefulWidget{
  const _KnownAdmissionPipelineCopyReviewView({super.key,required this.school,
    required this.runtime,required this.link,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffAdmissionPipelineLink link;
  final VoidCallback onBack;
  @override
  State<_KnownAdmissionPipelineCopyReviewView> createState()=>_KnownAdmissionPipelineCopyReviewViewState();
}
class _KnownAdmissionPipelineCopyReviewViewState extends State<_KnownAdmissionPipelineCopyReviewView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _link=widget.link;
  late final _session=_runtime.session;
  final _label=TextEditingController();
  CancelToken? _request;
  VoidCallback? _unregister;
  KnownAdmissionPipelineCopyReview? _review;
  bool _failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.link,_link)&&_runtime.directory.canReviewKnownAdmissionPipelineCopy(_school,_link);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_label.clear();_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _KnownAdmissionPipelineCopyReviewView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_label.dispose();super.dispose();}
  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final raw=_label.text,request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_review?.forget();_review=null;_failed=false;_request=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      _unregister?.call();
      _unregister=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final result=await _runtime.directory.reviewKnownAdmissionPipelineCopy(_school,_link,raw,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease)){
        result.forget();return;
      }
      setState((){_request=null;_review=result;_label.clear();});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,graph=review?.graph,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Back to selected admissions pipeline')),
      const _Heading('Review an independent pipeline copy','Private read-only graph review'),
      const Text('Choose a different name for an independent copy proposal. This review creates no pipeline, changes no application or form, and does not select a pipeline for admissions.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact immutable pipeline'),
      if(_failed)const Text('The current configuration authority, source graph or independent proposed name could not be verified. No copy was created.'),
      if(!busy&&graph==null)...[
        TextField(controller:_label,decoration:const InputDecoration(labelText:'Proposed independent pipeline name'),
          maxLength:100,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,autofillHints:null),
        FilledButton(onPressed:_load,child:const Text('Review exact pipeline copy proposal')),
      ],
      if(!busy&&graph!=null)...[
        Text('Source: ${review?.sourceLabel}'),
        Text('Proposed independent name: ${review?.newLabel}'),
        const Text('Verified immutable stage graph'),
        for(final stage in graph.stages)...[
          Text(graph.stageLabel(stage)),
          Text('Outcome: ${stage.outcome.name} · ${stage.entry?'Entry stage':'Not entry stage'}'),
          for(final next in graph.configuredNextStages(stage))Text('Allowed next stage: ${graph.stageLabel(next)}'),
        ],
        const Text('Review only. Nothing was created.'),
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Clear this exact review')),
      ],
    ]);
  }
}
