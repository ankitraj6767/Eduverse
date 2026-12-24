part of 'workspace_screen.dart';

class _StaffRecordedFeeIntentSection extends StatefulWidget{
  const _StaffRecordedFeeIntentSection({required super.key,required this.school,required this.runtime,
    required this.match,required this.isCurrent});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final IssuedInvoiceReferenceMatch match;
  final bool Function() isCurrent;
  @override
  State<_StaffRecordedFeeIntentSection> createState()=>_StaffRecordedFeeIntentSectionState();
}

class _StaffRecordedFeeIntentSectionState extends State<_StaffRecordedFeeIntentSection>{
  final _day=TextEditingController(),_amount=TextEditingController();
  CancelToken? _request;
  VoidCallback? _cleanup;
  StaffRecordedFeeBasis? _basis;
  StaffRecordedFeeReview? _review;
  StaffRecordedFeeOutcome? _outcome;
  String? _method;
  bool _opened=false,_confirmed=false,_failed=false;
  bool get _current=>mounted&&widget.isCurrent()&&widget.school.canRecordStaffOfflineReceipt;
  bool get _pending=>_current&&widget.runtime.directory.hasPendingStaffRecordedFee(widget.school,widget.match);
  bool get _canCheck=>_current&&widget.runtime.directory.canCheckPendingStaffRecordedFee(widget.school,widget.match);

  @override
  void initState(){
    super.initState();
    widget.runtime.session.addListener(_scopeChanged);
  }
  void _clear(){
    _cleanup?.call();_cleanup=null;
    _request?.cancel();_request=null;
    _review?.discard();_review=null;_basis=null;_outcome=null;
    _day.clear();_amount.clear();_method=null;_confirmed=false;_failed=false;_opened=false;
  }
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _StaffRecordedFeeIntentSection oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(oldWidget.runtime,widget.runtime)){
      oldWidget.runtime.session.removeListener(_scopeChanged);
      widget.runtime.session.addListener(_scopeChanged);
    }
    if(!_current||!identical(oldWidget.match,widget.match)||!identical(oldWidget.school,widget.school)||
        !identical(oldWidget.runtime,widget.runtime)){
      _clear();
    }
  }
  @override
  void dispose(){
    widget.runtime.session.removeListener(_scopeChanged);
    _clear();_day.dispose();_amount.dispose();
    super.dispose();
  }
  Future<void> _open()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_clear();_opened=true;_request=request;});
    try{
      final session=widget.runtime.session;
      final lease=await session.access();
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      _cleanup=session.registerAccessCleanup(lease,(){
        if(mounted)setState(_clear);
      });
      if(_pending){
        setState((){_request=null;_outcome=StaffRecordedFeeOutcome.uncertain;});
        return;
      }
      final basis=await widget.runtime.directory.readStaffRecordedFeeBasis(widget.school,widget.match,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_basis=basis;_request=null;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _prepare()async{
    final basis=_basis,method=_method;
    if(!_current||_request!=null||basis==null||method==null||_pending)return;
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){_request=request;_failed=false;_confirmed=false;});
    try{
      final review=await widget.runtime.directory.reviewStaffRecordedFee(widget.school,basis,method:method,
        day:_day.text,amount:_amount.text,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled){review.discard();return;}
      setState((){_review=review;_request=null;_day.clear();_amount.clear();_method=null;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _send({required bool recover})async{
    final review=_review;
    if(!_current||_request!=null||
        (recover?!_canCheck:(review==null||!_confirmed||_outcome!=null||
          !widget.runtime.directory.canConfirmStaffRecordedFee(widget.school,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final result=recover
      ?await widget.runtime.directory.checkPendingStaffRecordedFee(widget.school,widget.match,cancel:request)
      :await widget.runtime.directory.confirmStaffRecordedFee(widget.school,review!,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled)return;
    setState((){_request=null;_outcome=result;_basis=null;_day.clear();_amount.clear();_method=null;_review=null;});
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    if(!_opened){
      return OutlinedButton(onPressed:_open,
        child:Text(_pending?'Check unresolved recorded receipt':'Record money already received outside Eduverse'));
    }
    final basis=_basis,review=_review,outcome=_outcome,busy=_request!=null;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,spacing:8,children:[
      const Text('Record an existing off-platform receipt only. This does not request, collect or move money.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact recorded receipt scope'),
      if(_failed)Semantics(liveRegion:true,child:const Text(
        'The exact receipt review could not be verified. No recording was requested. Check the date, amount and current invoice evidence.')),
      if(!busy&&basis!=null&&review==null&&outcome==null&&!_pending)...[
        Text('Issued time: ${basis.issuedAt.toIso8601String()}'),
        Text('School date: ${basis.schoolToday.toIso8601String().split('T').first}'),
        Text('Internal recorded remainder at review: ${basis.recordedRemainder}'),
        const Text('Choose the method of money already received. Enter its actual received date.'),
        Wrap(spacing:8,runSpacing:4,children:[
          for(final method in staffRecordedFeeMethods)
            ChoiceChip(label:Text(method),selected:_method==method,
              onSelected:(selected)=>setState(()=>_method=selected?method:null)),
        ]),
        TextField(controller:_day,decoration:const InputDecoration(labelText:'Received date (YYYY-MM-DD)'),
          autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,autofillHints:null),
        TextField(controller:_amount,decoration:InputDecoration(labelText:'Received amount (${basis.currency.code})'),
          keyboardType:const TextInputType.numberWithOptions(decimal:true),autocorrect:false,
          enableSuggestions:false,enableIMEPersonalizedLearning:false,autofillHints:null),
        OutlinedButton(onPressed:_method==null?null:_prepare,child:const Text('Review exact receipt entry')),
      ],
      if(!busy&&review!=null&&outcome==null&&!_pending)...[
        Text('Review: ${review.method} · ${review.day} · ${review.formattedAmount}'),
        const Text('The server independently checks current authority, invoice and recorded amounts. This review does not reserve a balance.'),
        CheckboxListTile(value:_confirmed,onChanged:(checked)=>setState(()=>_confirmed=checked==true),
          title:const Text('I confirm this exact money-already-received entry.')),
        FilledButton(onPressed:_confirmed&&widget.runtime.directory.canConfirmStaffRecordedFee(widget.school,review)
          ?()=>_send(recover:false):null,child:const Text('Record exact offline receipt')),
      ],
      if(!busy&&outcome!=null)
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StaffRecordedFeeOutcome.notSent=>'No recording request was sent by this confirmation. Start a fresh review.',
          StaffRecordedFeeOutcome.uncertain=>'The recording outcome could not be verified. Do not submit it again.',
          StaffRecordedFeeOutcome.recorded||StaffRecordedFeeOutcome.observed=>
            'An exact matching internal receipt was observed. This does not prove which attempt or actor recorded it, or settlement.',
          StaffRecordedFeeOutcome.recordedReversed||StaffRecordedFeeOutcome.observedReversed=>
            'An exact matching internal receipt was observed with a recorded reversal. This does not prove settlement or a refund.',
        })),
      if(!busy&&_pending&&_canCheck)
        OutlinedButton(onPressed:()=>_send(recover:true),child:const Text('Check exact recorded entry only')),
      if(!busy&&_pending&&!_canCheck)
        const Text('The unresolved entry cannot be checked here. Do not record it again.'),
      if(!busy)TextButton(onPressed:()=>setState(_clear),child:const Text('Close receipt recording')),
    ]);
  }
}
