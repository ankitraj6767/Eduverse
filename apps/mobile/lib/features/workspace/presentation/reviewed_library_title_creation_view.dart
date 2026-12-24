part of 'workspace_screen.dart';

class _ReviewedLibraryTitleCreationView extends StatefulWidget{
  const _ReviewedLibraryTitleCreationView({super.key,required this.school,required this.runtime,
    required this.lease,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback close;
  @override
  State<_ReviewedLibraryTitleCreationView> createState()=>_ReviewedLibraryTitleCreationViewState();
}
class _ReviewedLibraryTitleCreationViewState extends State<_ReviewedLibraryTitleCreationView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _lease=widget.lease;
  final _title=TextEditingController(),_author=TextEditingController(),_isbn=TextEditingController();
  ReviewedLibraryTitleCreation? _review;
  LibraryTitleCreationOutcome? _outcome;
  CancelToken? _request;
  VoidCallback? _unregister;
  bool _confirmed=false,_failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.lease,_lease)&&_school.permissions.contains('library.manage')&&_session.isCurrentBearer(_lease);
  void _clear(){
    _request?.cancel();_request=null;_review?.forget();_review=null;_outcome=null;
    _title.clear();_author.clear();_isbn.clear();_confirmed=false;_failed=false;
  }
  void _changed(){if(mounted&&!_current){setState(_clear);}}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    try{
      _unregister=_session.registerAccessCleanup(_lease,(){
        if(mounted){setState(_clear);}
      });
    }on NoWorkspaceSession{_clear();}
  }
  @override
  void didUpdateWidget(covariant _ReviewedLibraryTitleCreationView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_unregister?.call();_unregister=null;
    _clear();_title.dispose();_author.dispose();_isbn.dispose();super.dispose();
  }
  bool _pending(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  Future<void> _prepare()async{
    if(!_current||_request!=null){return;}
    final title=_title.text,author=_author.text,isbn=_isbn.text;
    if(reviewLibraryTitleCreationText(title,author,isbn)==null){setState(()=>_failed=true);return;}
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_request=request;_failed=false;_confirmed=false;});
    try{
      final review=await _runtime.directory.reviewLibraryTitleCreation(_school,title,author,isbn,cancel:request);
      if(!_pending(request)){review.forget();return;}
      setState((){_request=null;_review=review;});
    }catch(_){
      if(!_pending(request)){return;}
      setState((){_clear();_failed=true;});
    }
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (recovery?(_outcome!=LibraryTitleCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmLibraryTitleCreation(_school,review)))){return;}
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkLibraryTitleCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmLibraryTitleCreation(_school,review,confirmed:true,cancel:request);
    if(!_pending(request)){return;}
    setState((){
      _request=null;_outcome=result;_title.clear();_author.clear();_isbn.clear();
      if(result!=LibraryTitleCreationOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final review=_review,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to library titles')),
      _Heading('Create one private library title draft',_school.displayName),
      const Text('Create catalogue metadata only. No publication, physical copy, loan, reservation, fee or provider action is requested.'),
      if(busy) const LinearProgressIndicator(semanticsLabel:'Checking exact private library title creation'),
      if(_failed) const Text('The exact title metadata or current authority could not be verified. No creation request was sent.'),
      if(review==null&&outcome==null&&!busy)...[
        TextField(controller:_title,maxLength:180,decoration:const InputDecoration(labelText:'Private library title')),
        TextField(controller:_author,maxLength:160,decoration:const InputDecoration(labelText:'Author (optional)')),
        TextField(controller:_isbn,maxLength:24,decoration:const InputDecoration(labelText:'ISBN (optional)')),
        FilledButton(onPressed:_prepare,child:const Text('Review exact private library title draft')),
      ],
      if(review!=null&&review.text!=null&&outcome==null&&!busy)...[
        const Text('Exact reviewed library title draft'),
        Text('Title: ${review.text!.title}'),
        Text('Author: ${review.text!.author??'Not recorded'}'),
        Text('Canonical ISBN: ${review.text!.isbn??'Not recorded'}'),
        const Text('The review is not a reservation. Native current management and module access will be checked again.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm creating this exact private library title draft once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmLibraryTitleCreation(_school,review)
          ?()=>_send(recovery:false):null,child:const Text('Create reviewed library title draft')),
        OutlinedButton(onPressed:()=>setState((){review.forget();_review=null;_confirmed=false;}),
          child:const Text('Return without creating')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          LibraryTitleCreationOutcome.recorded=>'Exact private library title draft confirmed by fresh read-back. No publication or physical inventory change was requested.',
          LibraryTitleCreationOutcome.observed=>'Matching private title draft observed by its exact known ID. This does not establish which attempt created it.',
          LibraryTitleCreationOutcome.notSent=>'No library title creation request was sent by this confirmation. Return for a fresh review.',
          LibraryTitleCreationOutcome.uncertain=>'The title creation outcome could not be verified. Do not resend or search by title.',
        })),
        if(outcome==LibraryTitleCreationOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact known library title draft only')),
      ],
    ]);
  }
}
