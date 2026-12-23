part of 'workspace_screen.dart';

class _ReviewedClassCatalogueView extends StatefulWidget {
  const _ReviewedClassCatalogueView({required this.school,required this.source,
    required this.target,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AcademicYear source,target;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedClassCatalogueView> createState()=>_ReviewedClassCatalogueViewState();
}

class _ReviewedClassCatalogueViewState extends State<_ReviewedClassCatalogueView> {
  late final _session=widget.runtime.session;
  late final _directory=widget.runtime.directory;
  late final _school=widget.school;
  late final _source=widget.source;
  late final _target=widget.target;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _day=TextEditingController(),_fingerprint=TextEditingController(),_operation=TextEditingController();
  CancelToken? _request;
  ReviewedClassCatalogue? _review;
  ReviewedClassCopyOutcome? _outcome;
  bool _confirmed=false,_failed=false,_receiptAvailable=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.source,_source)&&
    identical(widget.target,_target)&&identical(widget.runtime.directory,_directory)&&
    _school.canCopyReviewedClassCatalogue&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _ReviewedClassCatalogueView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  void _clear(){_request?.cancel();_request=null;_review=null;_outcome=null;_confirmed=false;_failed=false;_receiptAvailable=false;
    _day.clear();_fingerprint.clear();_operation.clear();}
  @override
  void dispose(){_session.removeListener(_scopeChanged);_request?.cancel();
    _day.dispose();_fingerprint.dispose();_operation.dispose();super.dispose();}
  Future<void> _prepare()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();setState((){_request=request;_review=null;_outcome=null;_failed=false;_confirmed=false;});
    final result=await _directory.inspectReviewedClassCatalogue(_school,_source,_target,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_review=result.review;_failed=result.review==null;_receiptAvailable=result.receiptAvailable;});
  }
  Future<void> _confirm()async{
    final review=_review;if(review==null||!_current||_request!=null||!_confirmed||_outcome!=null)return;
    final request=CancelToken();setState((){_request=request;_confirmed=false;});
    final result=await _directory.confirmReviewedClassCatalogue(_school,review,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_outcome=result;});
  }
  Future<void> _check({bool known=false})async{
    final review=_review;
    if(!_current||_request!=null||!_receiptAvailable||(!known&&review==null))return;
    final request=CancelToken();setState(()=>_request=request);
    final result=known?await _directory.checkKnownClassCatalogueReceipt(_school,_source,_target,
        _day.text,_fingerprint.text,_operation.text,cancel:request):
      await _directory.checkReviewedClassCatalogueReceipt(_school,review!,cancel:request);
    if(!_current||!identical(_request,request))return;
    setState((){_request=null;_outcome=result;});
  }
  @override
  Widget build(BuildContext context){
    if(!_current||!_directory.reviewedClassCatalogueAvailable)return const SizedBox.shrink();
    final review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
        OutlinedButton(onPressed:busy?null:widget.onBack,child:const Text('Return to exact year comparison')),
        const Text('Reviewed class catalogue'),
        Text('${_source.label} → ${_target.label}'),
        const Text('Review only exact class labels and sections. No subjects, term dates, assignments, timetable, staff or learners are generated.'),
        if(review==null&&outcome==null)FilledButton(onPressed:busy?null:_prepare,child:const Text('Review exact next-year classes')),
        if(_failed)const Text('A fresh exact empty-target class review was unavailable. No generation is offered.'),
        if(review!=null)...[
          const Text('Exact reviewed class labels and sections'),
          for(final row in review.classes)ListTile(title:Text(row.label),subtitle:Text('Section: ${row.section}')),
          const Text('Source data only. Confirm creating this exact set once in the selected empty future year.'),
          SelectableText('Operation: ${review.operationId}'),
          SelectableText('Reviewed school day: ${review.reviewedSchoolDay}'),
          SelectableText('Fingerprint: ${review.expectedFingerprint}'),
          if(outcome==null)...[
            CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
              title:const Text('Confirm generating exactly these class labels and sections')),
            FilledButton(onPressed:busy||!_confirmed?null:_confirm,child:const Text('Generate reviewed classes once')),
          ],
          if(outcome==ReviewedClassCopyOutcome.uncertain)OutlinedButton(onPressed:busy?null:()=>_check(),
            child:const Text('Check recorded receipt only')),
        ],
        if(outcome!=null)Text(switch(outcome){
          ReviewedClassCopyOutcome.recorded=>'The exact historical generation receipt was verified. This does not confirm current catalogue completeness.',
          ReviewedClassCopyOutcome.notSent=>'No generation request was sent. Reload the exact comparison to review again.',
          ReviewedClassCopyOutcome.uncertain=>'The recorded outcome could not be verified. Do not resend; use exact receipt recovery.',
        }),
        if(_receiptAvailable)...[
        const Divider(),
        const Text('Check an exact earlier recorded receipt (read-only)'),
        TextField(controller:_operation,enabled:!busy,maxLength:36,decoration:const InputDecoration(labelText:'Operation ID')),
        TextField(controller:_day,enabled:!busy,maxLength:10,decoration:const InputDecoration(labelText:'Reviewed school day (YYYY-MM-DD)')),
        TextField(controller:_fingerprint,enabled:!busy,maxLength:64,decoration:const InputDecoration(labelText:'Review fingerprint')),
        OutlinedButton(onPressed:busy?null:()=>_check(known:true),child:const Text('Check exact historical receipt')),
        ],
        if(busy)const LinearProgressIndicator(),
      ]);
  }
}
