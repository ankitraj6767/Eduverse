part of 'workspace_screen.dart';

class _ReviewedLibraryTitlePublicationView extends StatefulWidget{
  const _ReviewedLibraryTitlePublicationView({super.key,required this.school,required this.runtime,
    required this.book,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffCatalogBook book;
  final VoidCallback close;
  @override
  State<_ReviewedLibraryTitlePublicationView> createState()=>_ReviewedLibraryTitlePublicationViewState();
}
class _ReviewedLibraryTitlePublicationViewState extends State<_ReviewedLibraryTitlePublicationView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _book=widget.book;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  LibraryTitlePublicationReview? _review;
  LibraryTitlePublicationIntent? _intent;
  LibraryTitlePublicationOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.book,_book)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewLibraryTitlePublication(_school,_book);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _intent?.forget();_intent=null;_review=null;_outcome=null;_failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedLibraryTitlePublicationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _load()async{
    if(!_current||_pending!=null||_outcome!=null)return;
    final request=CancelToken();
    setState((){_clear();_pending=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final review=await _runtime.directory.reviewLibraryTitlePublication(_school,_book,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){_pending=null;_review=review;});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  void _prepare(){
    final review=_review;
    if(!_current||_pending!=null||review==null||_outcome!=null)return;
    final intent=_runtime.directory.prepareLibraryTitlePublication(_school,review);
    setState((){_intent=intent;_confirmed=false;_failed=intent==null;});
  }
  Future<void> _send({required bool recovery})async{
    final intent=_intent;
    if(!_current||_pending!=null||intent==null||
        (recovery?_outcome!=LibraryTitlePublicationOutcome.uncertain||!intent.mayCheck:
          (!_confirmed||_outcome!=null))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkLibraryTitlePublication(_school,intent,cancel:request)
      :await _runtime.directory.confirmLibraryTitlePublication(_school,intent,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_review=null;
      if(result!=LibraryTitlePublicationOutcome.uncertain){intent.forget();_intent=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,intent=_intent,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to library titles')),
      _Heading('Review existing library title publication',_school.displayName),
      const Text('Publishing an existing draft makes its stored metadata eligible for the existing private member library catalogue. It does not change physical copies, lending, reservations, fees or external delivery.'),
      if(review==null&&outcome==null)
        FilledButton(onPressed:busy?null:_load,child:const Text('Check exact current draft title')),
      if(_failed)
        Semantics(liveRegion:true,child:const Text('Exact current draft or management authority could not be verified. Return to the catalogue for a fresh selection. No publication is offered.')),
      if(review!=null&&outcome==null)...[
        Text('Title: ${review.title}'),
        Text('Author: ${review.author??'Not recorded'}'),
        Text('ISBN: ${review.isbn??'Not recorded'}'),
        Text('Current state: Draft · Revision ${review.revision}'),
        if(intent==null)
          FilledButton(onPressed:busy?null:_prepare,child:const Text('Review exact title publication'))
        else...[
          const Text('Reviewed change: Draft → Published. Title, author and ISBN remain unchanged.'),
          OutlinedButton(onPressed:busy?null:()=>setState((){
            intent.forget();_intent=null;_confirmed=false;
          }),child:const Text('Discard publication review')),
          CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('Confirm this exact title publication once')),
          FilledButton(onPressed:busy||!_confirmed?null:()=>_send(recovery:false),
            child:const Text('Publish reviewed title once')),
        ],
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact library title'),
      if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          LibraryTitlePublicationOutcome.recorded=>'The exact published title state and fresh current readback matched at this check. Member delivery and physical availability are not verified.',
          LibraryTitlePublicationOutcome.observed=>'The intended exact published state was observed by a fresh current read. This does not establish which attempt caused it or prove member delivery.',
          LibraryTitlePublicationOutcome.notSent=>'No publication was sent. Return to the catalogue and select the current draft again.',
          LibraryTitlePublicationOutcome.uncertain=>'The result could not be verified. Do not resend. A different or later revision does not establish this attempt.',
        })),
        if(outcome==LibraryTitlePublicationOutcome.uncertain&&intent?.mayCheck==true)
          OutlinedButton(onPressed:busy?null:()=>_send(recovery:true),
            child:const Text('Check exact title without publishing again')),
      ],
    ]);
  }
}
