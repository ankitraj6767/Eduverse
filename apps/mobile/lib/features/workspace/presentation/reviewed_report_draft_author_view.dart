part of 'workspace_screen.dart';

/// Separate literal DRAFT author lane. No approved/released report action.
class _ReviewedReportDraftAuthorView extends StatefulWidget {
  const _ReviewedReportDraftAuthorView({super.key,required this.school,required this.runtime,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedReportDraftAuthorView> createState()=>_ReviewedReportDraftAuthorViewState();
}
class _ReviewedReportDraftAuthorViewState extends State<_ReviewedReportDraftAuthorView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _teacher=TextEditingController(),_principal=TextEditingController();
  ReportAuthorCohortPage? _cohorts;
  ReportAuthorCohort? _cohort;
  ReportAuthorLearnerPage? _learners;
  ReportAuthorLearner? _learner;
  ReportAuthorBasis? _basis;
  ReportAuthorTemplatePage? _templates;
  ReportAuthorTemplate? _template;
  ReportAuthorProposal? _proposal;
  ReviewedReportAuthorDraft? _review;
  ReportDraftAuthorOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canAuthorReportDraft(_school);
  void _clearProposal(){
    _review?.forget();_review=null;_proposal=null;_outcome=null;_confirmed=false;
    _teacher.clear();_principal.clear();
  }
  void _clearLearner(){
    _basis=null;_templates=null;_template=null;_clearProposal();
  }
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _cohorts=null;_cohort=null;_learners=null;_learner=null;_clearLearner();_failed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedReportDraftAuthorView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_teacher.dispose();_principal.dispose();super.dispose();}
  Future<void> _run<T>(Future<T> Function(CancelToken) operation,void Function(T) accept)async{
    if(!_current||_pending!=null)return;
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_pending=request;_failed=false;});
    try{
      if(_cleanup==null){
        final lease=await _session.access();
        if(!_current||!identical(_pending,request)||request.isCancelled)return;
        _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      }
      final result=await operation(request);
      if(!_current||!identical(_pending,request)||request.isCancelled){
        if(result is ReviewedReportAuthorDraft)result.forget();
        return;
      }
      setState((){_pending=null;accept(result);});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  void _loadCohorts([ReportAuthorCohort? after]){
    if(!_current||_pending!=null)return;
    setState((){_cohorts=null;_cohort=null;_learners=null;_learner=null;_clearLearner();});
    unawaited(_run((r)=>_runtime.directory.reportAuthorCohorts(_school,after:after,cancel:r),(value)=>_cohorts=value));
  }
  void _chooseCohort(ReportAuthorCohort cohort){
    if(!_current||_pending!=null||_cohorts?.rows.contains(cohort)!=true)return;
    setState((){_cohort=cohort;_cohorts=null;_learners=null;_learner=null;_clearLearner();_failed=false;});
  }
  void _loadLearners([ReportAuthorLearner? after]){
    final cohort=_cohort;
    if(!_current||_pending!=null||cohort==null)return;
    setState((){_learners=null;_learner=null;_clearLearner();});
    unawaited(_run((r)=>_runtime.directory.reportAuthorLearners(_school,cohort,after:after,cancel:r),
      (value)=>_learners=value));
  }
  void _chooseLearner(ReportAuthorLearner learner){
    if(!_current||_pending!=null||_learners?.rows.contains(learner)!=true)return;
    setState((){_learner=learner;_learners=null;_clearLearner();_failed=false;});
  }
  void _loadBasis(){
    final learner=_learner;
    if(!_current||_pending!=null||learner==null)return;
    setState(_clearLearner);
    unawaited(_run((r)=>_runtime.directory.reportAuthorBasis(_school,learner,cancel:r),(value)=>_basis=value));
  }
  void _loadTemplates([ReportAuthorTemplatePage? after]){
    final learner=_learner;
    if(!_current||_pending!=null||learner==null||_basis==null)return;
    setState((){_templates=null;_template=null;_clearProposal();});
    unawaited(_run((r)=>_runtime.directory.reportAuthorTemplates(_school,learner,after:after,cancel:r),
      (value)=>_templates=value));
  }
  void _chooseTemplate(StaffReportTemplate template){
    final page=_templates;
    if(!_current||_pending!=null||page==null||!page.rows.contains(template))return;
    setState((){_template=null;_clearProposal();});
    unawaited(_run((r)=>_runtime.directory.reportAuthorTemplate(_school,page,template,cancel:r),
      (value)=>_template=value));
  }
  void _prepare(){
    final basis=_basis,template=_template;
    if(!_current||_pending!=null||basis==null||template==null)return;
    final proposal=ReportAuthorProposal.prepare(basis,template,_teacher.text,_principal.text);
    if(proposal==null){setState(()=>_failed=true);return;}
    setState((){_review?.forget();_review=null;_proposal=null;_confirmed=false;});
    unawaited(_run((r)=>_runtime.directory.reviewReportAuthorDraft(_school,proposal,cancel:r),
      (value){_review=value;_proposal=proposal;}));
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||_pending!=null||review==null||
        (recovery?(_outcome!=ReportDraftAuthorOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmReportAuthorDraft(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final outcome=recovery?await _runtime.directory.checkReportAuthorDraft(_school,review,cancel:request):
      await _runtime.directory.confirmReportAuthorDraft(_school,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=outcome;_proposal=null;_basis=null;_template=null;_templates=null;
      _learner=null;_learners=null;_cohort=null;_cohorts=null;_teacher.clear();_principal.clear();
      if(outcome!=ReportDraftAuthorOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final cohorts=_cohorts,cohort=_cohort,learners=_learners,learner=_learner,basis=_basis,
      templates=_templates,template=_template,proposal=_proposal,review=_review,outcome=_outcome,
      busy=_pending!=null;
    final principalAllowed=basis?.canApprovePrincipal==true;
    final hasTeacher=template?.sections.any((s)=>s.kind==StaffReportSectionKind.teacherRemarks)==true;
    final hasPrincipal=template?.sections.any((s)=>s.kind==StaffReportSectionKind.principalRemarks)==true;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to school tools')),
      _Heading('Review a private report draft',_school.displayName),
      const Text('Author one exact selected learner report draft. No approval, release, guardian access or delivery is requested. Exam and attendance inputs are captured only by the native save when confirmed.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact report draft authority'),
      if(_failed)Semantics(liveRegion:true,child:const Text('The exact current report draft information or proposed remarks could not be verified. No confirmation was sent.')),
      if(outcome==null&&!busy)...[
        if(cohort==null)...[
          if(cohorts==null)
            FilledButton(onPressed:()=>_loadCohorts(),child:const Text('Load authorized report draft cohorts'))
          else...[
            if(cohorts.rows.isEmpty)const Text('No authorized cohort was returned on this page.'),
            for(final choice in cohorts.rows)
              ListTile(title:Text('${choice.yearLabel} · ${choice.termLabel}'),
                subtitle:Text('${choice.classLabel} · Section ${choice.section}'),
                onTap:()=>_chooseCohort(choice)),
            if(cohorts.next!=null)OutlinedButton(onPressed:()=>_loadCohorts(cohorts.next),child:const Text('Load next report cohort page')),
          ],
        ]else...[
          Text('Selected cohort: ${cohort.yearLabel} · ${cohort.termLabel} · ${cohort.classLabel} · Section ${cohort.section}'),
          if(learner==null)...[
            if(learners==null)
              FilledButton(onPressed:()=>_loadLearners(),child:const Text('Load exact cohort report learners'))
            else...[
              if(learners.rows.isEmpty)const Text('No authorized learner was returned on this page.'),
              for(final choice in learners.rows)
                ListTile(title:Text(choice.name),onTap:()=>_chooseLearner(choice)),
              if(learners.next!=null)OutlinedButton(onPressed:()=>_loadLearners(learners.next),child:const Text('Load next exact learner page')),
            ],
          ]else...[
            Text('Selected learner: ${learner.name}'),
            if(basis==null)
              FilledButton(onPressed:_loadBasis,child:const Text('Check exact current private report draft'))
            else...[
              Text('Term dates: ${_labelDateRange(context,basis.startsOn,basis.endsOn)}'),
              if(basis.currentRevision==0)
                const Text('The authorized current context has no recorded report card.')
              else...[
                Text('Stored draft version: ${basis.currentRevision} · Template: ${basis.priorTemplateLabel}'),
                Text('Previously captured exam rows: ${basis.priorCapturedExamCount}; attendance categories: ${basis.priorCapturedAttendanceCategoryCount}. These are stored observations, not totals of expected work.'),
                if(basis.priorTeacherRemarks!=null)Text('Previous teacher remarks: ${basis.priorTeacherRemarks}'),
                if(basis.priorPrincipalRemarks!=null)Text('Previous principal remarks: ${basis.priorPrincipalRemarks}'),
              ],
              if(basis.priorPrincipalRemarks!=null&&!principalAllowed)
                const Text('This draft already contains principal remarks. A new draft review requires your existing approval permission so earlier principal remarks cannot be inadvertently changed or cleared.')
              else if(template==null)...[
                if(templates==null)
                  FilledButton(onPressed:()=>_loadTemplates(),child:const Text('Load current report templates'))
                else...[
                  if(templates.rows.isEmpty)const Text('No template was returned on this page.'),
                  for(final choice in templates.rows)
                    ListTile(title:Text(choice.label),subtitle:Text('Template version ${choice.version}'),
                      onTap:()=>_chooseTemplate(choice)),
                  if(templates.next!=null)OutlinedButton(onPressed:()=>_loadTemplates(templates),child:const Text('Load next report template page')),
                ],
              ]else if(proposal==null)...[
                Text('Selected template: ${template.label} · Version ${template.version}'),
                for(var i=0;i<template.sections.length;i++)
                  Text('${i+1}. ${template.sections[i].heading} · ${template.sections[i].kind.label}'),
                const Text('Enter the intended remarks for this next draft. Blank remarks are omitted; previous remarks are not automatically copied. Native capture may differ from earlier stored evidence.'),
                if(hasTeacher)TextField(controller:_teacher,maxLength:1600,minLines:2,maxLines:5,
                  decoration:const InputDecoration(labelText:'Proposed teacher remarks')),
                if(hasPrincipal&&principalAllowed)TextField(controller:_principal,maxLength:1600,minLines:2,maxLines:5,
                  decoration:const InputDecoration(labelText:'Proposed principal remarks')),
                if(hasPrincipal&&!principalAllowed)const Text('Principal remarks require your existing approval permission.'),
                FilledButton(onPressed:_prepare,child:const Text('Review exact next report draft')),
                OutlinedButton(onPressed:()=>setState((){_template=null;_clearProposal();}),child:const Text('Choose another template')),
              ],
            ],
          ],
        ],
        if(proposal!=null&&review!=null)...[
          Text('Exact proposed draft version ${proposal.basis.currentRevision+1}'),
          Text('Template: ${proposal.template.label}'),
          for(var i=0;i<proposal.template.sections.length;i++)
            Text('${i+1}. ${proposal.template.sections[i].heading} · ${proposal.template.sections[i].kind.label}'),
          Text('Teacher remarks: ${proposal.teacher??"Omitted"}'),
          Text('Principal remarks: ${proposal.principal??"Omitted"}'),
          const Text('Native capture of selected exam and attendance sections happens only on confirmed save. This review is not a reservation and does not approve or release the report.'),
          CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
            title:const Text('I confirm saving this exact private draft request once.')),
          FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmReportAuthorDraft(_school,review)
            ?()=>_send(recovery:false):null,child:const Text('Confirm exact report draft save')),
          OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_proposal=null;_confirmed=false;}),
            child:const Text('Return without saving')),
        ],
        if(cohort!=null||cohorts!=null)
          OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Start a fresh report draft selection')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ReportDraftAuthorOutcome.recorded=>'Matching recorded report draft version verified by its exact receipt and historical read. This is not a current approval, release or delivery claim.',
          ReportDraftAuthorOutcome.observed=>'Matching requested draft version observed in a read-only check. The stored native capture is not proof of which attempt wrote it or current release.',
          ReportDraftAuthorOutcome.notSent=>'No draft confirmation was sent. Return for a fresh exact selection and review.',
          ReportDraftAuthorOutcome.uncertain=>review?.hasContradictoryObservation==true
            ?'The exact stored version returned contradictory content. No save outcome is verified; a competing save is blocked. Do not resend.'
            :'The draft save could not be verified. Do not resend. Check only the exact intended version.',
        })),
        if(outcome==ReportDraftAuthorOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact recorded draft version only')),
      ],
    ]);
  }
}
