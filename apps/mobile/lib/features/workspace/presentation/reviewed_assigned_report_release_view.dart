part of 'workspace_screen.dart';

class _AssignedReportReleaseView extends StatefulWidget{
  const _AssignedReportReleaseView({super.key,required this.school,required this.cohort,required this.learner,
    required this.selection,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffReviewCohort cohort;
  final StaffReviewLearner learner;
  final StaffReportReviewObservation selection;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_AssignedReportReleaseView> createState()=>_AssignedReportReleaseViewState();
}
class _AssignedReportReleaseViewState extends State<_AssignedReportReleaseView>{
  late final _school=widget.school;
  late final _cohort=widget.cohort;
  late final _learner=widget.learner;
  late final _selection=widget.selection;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  CancelToken? _request;
  VoidCallback? _unregister;
  ReviewedAssignedReportRelease? _review;
  AssignedReportReleaseOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.cohort,_cohort)&&
    identical(widget.learner,_learner)&&identical(widget.selection,_selection)&&identical(widget.runtime,_runtime)&&
    _runtime.directory.canReviewAssignedReportRelease(_school,_cohort,_learner,_selection);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _AssignedReportReleaseView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _load()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      _unregister=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final review=await _runtime.directory.reviewAssignedReportRelease(_school,_cohort,_learner,_selection,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled||!_session.isCurrentBearer(lease)){
        review.forget();return;
      }
      setState((){_request=null;_review=review;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _send({required bool check})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (check?(_outcome!=AssignedReportReleaseOutcome.uncertain||!review.mayCheck):(!_confirmed||_outcome!=null))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkAssignedReportRelease(_school,_cohort,_learner,review,cancel:request)
      :await _runtime.directory.confirmAssignedReportRelease(_school,_cohort,_learner,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=AssignedReportReleaseOutcome.uncertain){_review?.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,pointers=review?.pointers,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Back to report status')),
      _Heading('Review an exact approved report for release',
        '${_learner.displayName} · ${_cohort.classLabel} · ${_cohort.termLabel}'),
      const Text('Release makes this exact already-approved saved version eligible for the school’s existing private learner and guardian access. It does not change grades, approve another version, or verify delivery or reading.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact approved report'),
      if(_failed)const Text('The approved report, current release authority or exact scope could not be verified. No release request was sent.'),
      if(!busy&&review==null&&_outcome==null)
        FilledButton(onPressed:_load,child:const Text('Check exact approved report for release')),
      if(!busy&&pointers!=null&&_outcome==null)...[
        Text('Exact approved saved version: ${pointers.approved}'),
        Text('Current saved version: ${pointers.draft} · Review revision: ${pointers.revision}'),
        Text('Previously released version: ${pointers.released??'None recorded'}'),
        Text('Template: ${review?.templateLabel}'),
        const Text('The exact stored snapshot is checked privately. This release review does not show or edit individual marks or comments.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm releasing this exact already-approved saved report once.')),
        FilledButton(onPressed:_confirmed?()=>_send(check:false):null,child:const Text('Release reviewed approved report')),
      ],
      if(!busy&&_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          AssignedReportReleaseOutcome.recorded=>'Exact approved report release recorded and independently verified. This does not establish delivery or reading.',
          AssignedReportReleaseOutcome.observed=>'Matching exact release observed in a read-only check. This does not establish which request released it or whether it was read.',
          AssignedReportReleaseOutcome.notSent=>'No release request was sent by this confirmation. Return for a fresh review.',
          AssignedReportReleaseOutcome.uncertain=>'The exact release outcome could not be verified. Do not submit again.',
        })),
        if(_outcome==AssignedReportReleaseOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:const Text('Check exact recorded release only')),
      ],
    ]);
  }
}
