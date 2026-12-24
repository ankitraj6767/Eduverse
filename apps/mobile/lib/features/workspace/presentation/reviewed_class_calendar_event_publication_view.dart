part of 'workspace_screen.dart';

class _ClassCalendarEventPublicationView extends StatefulWidget {
  const _ClassCalendarEventPublicationView({super.key,required this.school,required this.runtime,
    required this.selection,required this.lease,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffCalendarRegisterItem selection;
  final AccessLease lease;
  final VoidCallback onBack;
  @override
  State<_ClassCalendarEventPublicationView> createState()=>_ClassCalendarEventPublicationViewState();
}
class _ClassCalendarEventPublicationViewState extends State<_ClassCalendarEventPublicationView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _selection=widget.selection;
  late final _session=_runtime.session;
  late final _lease=widget.lease;
  ReviewedClassCalendarEventPublication? _review;
  ClassCalendarEventPublicationOutcome? _outcome;
  CancelToken? _request;
  VoidCallback? _cleanup;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.selection,_selection)&&identical(widget.lease,_lease)&&
    _school.permissions.contains('calendar.manage')&&_session.isCurrentBearer(_lease);
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;_outcome=null;_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current){setState(_clear);}}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    try{
      _cleanup=_session.registerAccessCleanup(_lease,(){
        if(mounted){setState(_clear);}
      });
    }on NoWorkspaceSession{_clear();}
  }
  @override
  void didUpdateWidget(covariant _ClassCalendarEventPublicationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_cleanup?.call();_cleanup=null;_clear();super.dispose();
  }
  bool _pending(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  Future<void> _load()async{
    if(!_current||_request!=null){return;}
    final request=CancelToken();
    setState((){_clear();_request=request;});
    try{
      final review=await _runtime.directory.reviewClassCalendarEventPublication(_school,_selection,cancel:request);
      if(!_pending(request)){review.forget();return;}
      setState((){_request=null;_review=review;});
    }catch(_){
      if(!_pending(request)){return;}
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _send({required bool recover})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (recover?(_outcome!=ClassCalendarEventPublicationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmClassCalendarEventPublication(_school,review)))){return;}
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recover
      ?await _runtime.directory.checkClassCalendarEventPublication(_school,review,cancel:request)
      :await _runtime.directory.confirmClassCalendarEventPublication(_school,review,confirmed:true,cancel:request);
    if(!_pending(request)){return;}
    setState((){
      _request=null;_outcome=result;
      if(result!=ClassCalendarEventPublicationOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final review=_review,event=review?.event,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to staff calendar register')),
      _Heading('Publish one existing class event draft',_school.displayName),
      const Text('Only an exact ordinary class event initial draft is offered. No closure, registration, cancellation, replacement or notice action is requested.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact class event publication'),
      if(_failed)const Text('The exact selected draft or current authority could not be verified. No publication request was sent.'),
      if(review==null&&outcome==null&&!busy)
        FilledButton(onPressed:_load,child:const Text('Check exact initial class event draft')),
      if(event!=null&&review!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed class event draft'),
        Text(event.title),Text('Academic year: ${event.yearLabel}'),
        Text('${event.classLabel} · Section ${event.section}'),
        Text(_labelDateRange(context,event.startsOn,event.endsOn)),
        Text('Ordinary event · Draft · Revision ${event.revision}'),
        const Text('Publication makes this stored event eligible for existing assigned and linked calendar access. It does not establish delivery, registration, attendance or whether school is open.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm publishing only this exact initial class event draft.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmClassCalendarEventPublication(_school,review)
          ?()=>_send(recover:false):null,child:const Text('Publish reviewed class event')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ClassCalendarEventPublicationOutcome.recorded=>'Exact published class event and unchanged dates confirmed by fresh read-back.',
          ClassCalendarEventPublicationOutcome.observed=>'Matching published revision observed by a read-only check. This does not establish which attempt published it.',
          ClassCalendarEventPublicationOutcome.notSent=>'No class event publication request was sent by this confirmation. Return for a fresh review.',
          ClassCalendarEventPublicationOutcome.uncertain=>'The event publication outcome could not be verified. Do not resend.',
        })),
        if(outcome==ClassCalendarEventPublicationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recover:true),child:const Text('Check exact stored event publication only')),
      ],
    ]);
  }
}
