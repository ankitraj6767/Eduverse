part of 'workspace_screen.dart';

class _AssignedReportApprovalView extends StatefulWidget{
  const _AssignedReportApprovalView({super.key,required this.school,required this.cohort,required this.learner,
    required this.selection,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffReviewCohort cohort;
  final StaffReviewLearner learner;
  final StaffReportReviewObservation selection;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_AssignedReportApprovalView> createState()=>_AssignedReportApprovalViewState();
}
class _AssignedReportApprovalViewState extends State<_AssignedReportApprovalView>{
  late final _school=widget.school;
  late final _cohort=widget.cohort;
  late final _learner=widget.learner;
  late final _selection=widget.selection;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  CancelToken? _request;
  VoidCallback? _unregister;
  ReviewedAssignedReportApproval? _review;
  AssignedReportApprovalOutcome? _outcome;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.cohort,_cohort)&&
    identical(widget.learner,_learner)&&identical(widget.selection,_selection)&&identical(widget.runtime,_runtime)&&
    _runtime.directory.canReviewAssignedReportApproval(_school,_cohort,_learner,_selection);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _AssignedReportApprovalView oldWidget){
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
      final review=await _runtime.directory.reviewAssignedReportApproval(_school,_cohort,_learner,_selection,cancel:request);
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
        (check?(_outcome!=AssignedReportApprovalOutcome.uncertain||!review.mayCheck):(!_confirmed||_outcome!=null))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkAssignedReportApproval(_school,_cohort,_learner,review,cancel:request)
      :await _runtime.directory.confirmAssignedReportApproval(_school,_cohort,_learner,review,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=AssignedReportApprovalOutcome.uncertain){_review?.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,preview=review?.preview,pointers=review?.pointers,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Back to report status')),
      _Heading('Review and approve an exact saved report draft',
        '${_learner.displayName} · ${_cohort.classLabel} · ${_cohort.termLabel}'),
      const Text('Approval records only the exact current stored draft and review version. It does not publish the report, change grades, affect source records or release content to a family.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact saved report draft'),
      if(_failed)const Text('The saved draft, current authority or scope could not be verified. No approval was sent.'),
      if(!busy&&review==null&&_outcome==null)
        FilledButton(onPressed:_load,child:const Text('Check exact saved draft for approval')),
      if(!busy&&preview!=null&&pointers!=null&&_outcome==null)...[
        Text('Saved draft version: ${pointers.draft} · Review revision: ${pointers.revision}'),
        Text('Previously approved version: ${pointers.approved??'None'} · Previously released version: ${pointers.released??'None'}'),
        Text('Template: ${preview.templateLabel}'),
        for(final section in preview.sections)...[
          Text(section.heading),
          if(section.kind==StaffDraftPreviewSection.results)
            for(final exam in preview.exams)
              Text('${exam.examTitle} · ${exam.subjectLabel} · ${exam.status}${exam.points==null?'':' · ${exam.points}/${exam.maximumPoints}'}${exam.gradeLabel==null?'':' · ${exam.gradeLabel}'}'),
          if(section.kind==StaffDraftPreviewSection.attendance)
            for(final mark in preview.attendance)Text('${mark.status}: ${mark.recordedDays} recorded days'),
          if(section.kind==StaffDraftPreviewSection.teacherRemarks)Text(preview.teacherRemarks??'No saved remarks'),
          if(section.kind==StaffDraftPreviewSection.principalRemarks)Text(preview.principalRemarks??'No saved remarks'),
        ],
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm approving this exact saved draft version once.')),
        FilledButton(onPressed:_confirmed?()=>_send(check:false):null,child:const Text('Approve reviewed saved draft')),
      ],
      if(!busy&&_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          AssignedReportApprovalOutcome.recorded=>'Exact saved draft approval recorded and independently verified. No report was released.',
          AssignedReportApprovalOutcome.observed=>'Matching exact approval observed in a read-only check. This does not establish which request approved it.',
          AssignedReportApprovalOutcome.notSent=>'No approval request was sent by this confirmation. Return for a fresh review.',
          AssignedReportApprovalOutcome.uncertain=>'The exact approval outcome could not be verified. Do not submit again.',
        })),
        if(_outcome==AssignedReportApprovalOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(check:true),child:const Text('Check exact recorded approval only')),
      ],
    ]);
  }
}
