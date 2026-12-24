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
  AdmissionPipelineCopyOutcome? _outcome;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.link,_link)&&_runtime.directory.canReviewKnownAdmissionPipelineCopy(_school,_link);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_label.clear();_failed=false;_confirmed=false;_outcome=null;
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
    setState((){_review?.forget();_review=null;_failed=false;_confirmed=false;_outcome=null;_request=request;});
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
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (check?!review.mayCheck:(!_confirmed||_outcome!=null||!review.mayConfirm))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkKnownAdmissionPipelineCopy(_school,_link,review,cancel:request)
      :await _runtime.directory.confirmKnownAdmissionPipelineCopy(_school,_link,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=result;
      if(result!=AdmissionPipelineCopyOutcome.uncertain){
        _review?.forget();_review=null;
      }
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,graph=review?.graph,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Back to selected admissions pipeline')),
      const _Heading('Review an independent pipeline copy','Exact private graph and independent copy'),
      const Text('Choose a different name for an independent copy proposal. Reviewing creates no pipeline. A separate confirmation records one independent immutable copy; this does not change any application or form or select a pipeline for admissions.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact immutable pipeline'),
      if(_failed)const Text('The current configuration authority, source graph or independent proposed name could not be verified. No copy was created.'),
      if(!busy&&graph==null&&_outcome==null)...[
        TextField(controller:_label,decoration:const InputDecoration(labelText:'Proposed independent pipeline name'),
          maxLength:100,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,autofillHints:null),
        FilledButton(onPressed:_load,child:const Text('Review exact pipeline copy proposal')),
      ],
      if(!busy&&graph!=null&&_outcome==null)...[
        Text('Source: ${review?.sourceLabel}'),
        Text('Proposed independent name: ${review?.newLabel}'),
        const Text('Verified immutable stage graph'),
        for(final stage in graph.stages)...[
          Text(graph.stageLabel(stage)),
          Text('Outcome: ${stage.outcome.name} · ${stage.entry?'Entry stage':'Not entry stage'}'),
          for(final next in graph.configuredNextStages(stage))Text('Allowed next stage: ${graph.stageLabel(next)}'),
        ],
        const Text('Review only. Nothing was created.'),
        if(review?.mayConfirm==true)...[
          CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
            title:const Text('I confirm creating this exact independent immutable pipeline once.')),
          FilledButton(onPressed:_confirmed?()=>_submit(check:false):null,child:const Text('Create reviewed independent copy')),
        ],
        if(review?.mayCheck==true)...[
          const Text('An earlier exact operation may already be recorded. Do not submit it again.'),
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded copy only')),
        ],
        OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Clear this exact review')),
      ],
      if(!busy&&_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          AdmissionPipelineCopyOutcome.recorded=>'Exact immutable copy recorded and independently verified. No form or case was changed or selected.',
          AdmissionPipelineCopyOutcome.observed=>'Exact immutable copy observed in a read-only check. This does not prove which request created it or that any form or case uses it.',
          AdmissionPipelineCopyOutcome.notSent=>'No copy creation request was sent by this confirmation. Return for a fresh deliberate review.',
          AdmissionPipelineCopyOutcome.uncertain=>'The exact copy outcome could not be verified. Do not submit it again.',
        })),
        if(_outcome==AdmissionPipelineCopyOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded copy only')),
      ],
    ]);
  }
}
