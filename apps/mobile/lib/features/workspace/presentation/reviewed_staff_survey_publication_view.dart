part of 'workspace_screen.dart';

class _ReviewedStaffSurveyPublicationView extends StatefulWidget {
  const _ReviewedStaffSurveyPublicationView({super.key,required this.school,required this.runtime,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedStaffSurveyPublicationView> createState()=>_ReviewedStaffSurveyPublicationViewState();
}
class _ReviewedStaffSurveyPublicationViewState extends State<_ReviewedStaffSurveyPublicationView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  StaffSurveyPublicationPage? _page;
  StaffSurveyPublicationChoice? _choice;
  StaffSurveyPublicationBasis? _basis;
  ReviewedStaffSurveyPublication? _review;
  StaffSurveyPublicationOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewStaffSurveyPublication(_school);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _review?.forget();_review=null;_basis=null;_choice=null;_page=null;_outcome=null;
    _failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedStaffSurveyPublicationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _run<T>(Future<T> Function(CancelToken) action,void Function(T) accept)async{
    if(!_current||_pending!=null)return;
    final request=CancelToken();
    setState((){_pending=request;_failed=false;});
    try{
      if(_cleanup==null){
        final lease=await _session.access();
        if(!_current||!identical(_pending,request)||request.isCancelled)return;
        _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      }
      final result=await action(request);
      if(!_current||!identical(_pending,request)||request.isCancelled){
        if(result is ReviewedStaffSurveyPublication)result.forget();
        return;
      }
      setState((){_pending=null;accept(result);});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  void _load([StaffSurveyPublicationPage? after]){
    if(!_current||_pending!=null)return;
    setState((){_page=null;_choice=null;_basis=null;_review?.forget();_review=null;_outcome=null;_confirmed=false;});
    unawaited(_run((r)=>_runtime.directory.staffSurveyPublicationDrafts(_school,after:after,cancel:r),
      (page)=>_page=page));
  }
  void _choose(StaffSurveyPublicationChoice choice){
    if(!_current||_pending!=null||_page?.rows.contains(choice)!=true)return;
    setState((){_choice=choice;_page=null;_basis=null;_review?.forget();_review=null;_outcome=null;_failed=false;_confirmed=false;});
  }
  void _open(){
    final choice=_choice;
    if(!_current||_pending!=null||choice==null)return;
    unawaited(_run((r)=>_runtime.directory.openStaffSurveyPublication(_school,choice,cancel:r),(basis)=>_basis=basis));
  }
  void _prepare(){
    final b=_basis;
    if(!_current||_pending!=null||b==null||_review!=null)return;
    unawaited(_run((r)=>_runtime.directory.reviewStaffSurveyPublication(_school,b,cancel:r),(review)=>_review=review));
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||_pending!=null||review==null||
        (recovery?(_outcome!=StaffSurveyPublicationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmStaffSurveyPublication(_school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkStaffSurveyPublication(_school,review,cancel:request)
      :await _runtime.directory.confirmStaffSurveyPublication(_school,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_basis=null;_choice=null;_page=null;
      if(result!=StaffSurveyPublicationOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final page=_page,choice=_choice,basis=_basis,review=_review,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to school tools')),
      _Heading('Review publication of one private staff survey',_school.displayName),
      const Text('This opens an existing private draft to staff with the existing response permission. It does not send notifications, reveal individual responses or claim anyone has seen or answered the survey.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact staff survey publication'),
      if(_failed)const Text('The exact current draft or publication authority could not be verified. No publication confirmation was sent.'),
      if(outcome==null&&!busy)...[
        if(choice==null)...[
          if(page==null)
            FilledButton(onPressed:()=>_load(),child:const Text('Load current unpublished staff survey drafts'))
          else...[
            if(page.rows.isEmpty)const Text('No available draft was returned on this page.'),
            for(final row in page.rows)
              ListTile(title:Text(row.title),subtitle:Text('Draft revision ${row.revision}'),onTap:()=>_choose(row)),
            if(page.hasNext)OutlinedButton(onPressed:()=>_load(page),child:const Text('Load next draft page')),
          ],
        ]else...[
          Text('Selected draft: ${choice.title} · Revision ${choice.revision}'),
          if(basis==null)
            FilledButton(onPressed:_open,child:const Text('Check exact saved draft for publication'))
          else...[
            Text(basis.guidance),
            Text(basis.privacyNotice),
            Text('Exact saved title: ${basis.title}'),
            for(var i=0;i<basis.questions.length;i++)...[
              Text('${i+1}. ${basis.questions[i].prompt}'),
              for(final option in basis.questions[i].choices)Text('• $option'),
            ],
            if(review==null)
              FilledButton(onPressed:_prepare,child:const Text('Review unchanged private draft for opening'))
            else...[
              const Text('Current publication review. This does not reserve the revision; the exact stored draft and authority will be rechecked.'),
              CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
                title:const Text('I confirm opening this exact unchanged staff survey once.')),
              FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmStaffSurveyPublication(_school,review)
                ?()=>_send(recovery:false):null,child:const Text('Confirm exact staff survey publication')),
              OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_confirmed=false;}),
                child:const Text('Return without publishing')),
            ],
          ],
          OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Start a fresh private draft selection')),
        ],
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffSurveyPublicationOutcome.recorded=>'The exact unchanged survey was recorded and verified as OPEN at the reviewed next revision. No notification or staff response is established.',
          StaffSurveyPublicationOutcome.observed=>'A matching OPEN survey and exact unchanged next revision were observed in a read-only check. This does not prove which attempt opened it or any staff response.',
          StaffSurveyPublicationOutcome.notSent=>'No publication confirmation was sent. Return for a fresh deliberate review.',
          StaffSurveyPublicationOutcome.uncertain=>review?.contradictory==true
            ?'A later or contradictory revision was observed. No matching publication outcome is verified. Do not resend.'
            :'The publication outcome could not be verified. Do not resend. Check this exact survey only.',
        })),
        if(outcome==StaffSurveyPublicationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact recorded publication only')),
      ],
    ]);
  }
}
