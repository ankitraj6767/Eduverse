part of 'workspace_screen.dart';

class _ReviewedStockMovementView extends StatefulWidget{
  const _ReviewedStockMovementView({super.key,required this.school,required this.runtime,
    required this.item,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final SchoolStockItem item;
  final VoidCallback close;
  @override
  State<_ReviewedStockMovementView> createState()=>_ReviewedStockMovementViewState();
}
class _ReviewedStockMovementViewState extends State<_ReviewedStockMovementView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _item=widget.item;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _amount=TextEditingController();
  StockMovementReview? _review;
  StockMovementIntent? _intent;
  StockMovementOutcome? _outcome;
  SchoolStockDirection? _direction;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_invalid=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.item,_item)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewStockMovement(_school,_item);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _intent?.forget();_intent=null;_review=null;_outcome=null;
    _amount.clear();_direction=null;_failed=false;_invalid=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedStockMovementView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();_amount.dispose();super.dispose();}
  Future<void> _load()async{
    if(!_current||_pending!=null||_outcome!=null)return;
    final request=CancelToken();
    setState((){_clear();_pending=request;});
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      final review=await _runtime.directory.reviewStockMovement(_school,_item,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){_pending=null;_review=review;});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  void _choose(SchoolStockDirection value){
    setState((){_direction=value;_invalid=false;});
  }
  void _prepare(){
    final review=_review,direction=_direction;
    if(!_current||_pending!=null||review==null||_outcome!=null)return;
    FocusScope.of(context).unfocus();
    final amount=reviewedStockMovementAmount(_amount.text);
    final intent=amount==null||direction==null?null:
      _runtime.directory.prepareStockMovement(_school,review,direction,amount);
    setState((){_intent=intent;_confirmed=false;_invalid=intent==null;});
  }
  Future<void> _send({required bool recovery})async{
    final intent=_intent;
    if(!_current||_pending!=null||intent==null||
        (recovery?_outcome!=StockMovementOutcome.uncertain||!intent.mayCheck:
          (!_confirmed||_outcome!=null))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.observeStockMovement(_school,intent,cancel:request)
      :await _runtime.directory.confirmStockMovement(_school,intent,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_review=null;_amount.clear();_direction=null;
      if(result!=StockMovementOutcome.uncertain){intent.forget();_intent=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,intent=_intent,outcome=_outcome,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to stock register')),
      _Heading('Review recorded stock movement',_school.displayName),
      const Text('Record one receipt or use of the known item. Recorded quantities are not a physical inventory check. No valuation or payment is calculated.'),
      if(review==null&&outcome==null)
        FilledButton(onPressed:busy?null:_load,child:const Text('Check exact current stock item')),
      if(_failed)
        Semantics(liveRegion:true,child:const Text('The current item or recording authority could not be verified. Return to the register for an explicit fresh selection. No movement is offered.')),
      if(review!=null&&outcome==null)...[
        Text('${review.item.label} · ${review.item.code}'),
        Text('Recorded quantity at check: ${_stockQuantity(context,review.item.quantity,review.item.unitLabel)}'),
        Text('Reviewed item revision: ${review.revision}'),
        if(intent==null)...[
          const Text('Choose the recorded movement direction.'),
          Wrap(spacing:8,runSpacing:8,children:[
            OutlinedButton(onPressed:busy?null:()=>_choose(SchoolStockDirection.receipt),
              child:const Text('Receipt')),
            OutlinedButton(onPressed:busy?null:()=>_choose(SchoolStockDirection.used),
              child:const Text('Used')),
          ]),
          Text(_direction==null?'No direction selected':'Selected: ${_direction!.label}'),
          TextField(controller:_amount,enabled:!busy,maxLength:7,keyboardType:TextInputType.number,
            autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Whole-unit quantity'),
            onChanged:(_)=>setState(()=>_invalid=false)),
          if(_invalid)
            Semantics(liveRegion:true,child:const Text('Choose a direction and an integer from 1 to 1,000,000 within the supported recorded quantity bounds.')),
          FilledButton(onPressed:busy?null:_prepare,child:const Text('Review exact stock movement')),
        ]else...[
          Text('Reviewed direction: ${intent.direction.label}'),
          Text('Reviewed quantity: ${_stockQuantity(context,intent.amount,review.item.unitLabel)}'),
          Text('Proposed recorded quantity after this change: ${_stockQuantity(context,review.item.quantity+(intent.direction==SchoolStockDirection.receipt?intent.amount:-intent.amount),review.item.unitLabel)}'),
          const Text('This arithmetic is based only on the reviewed stored quantity. It is not a current or physical stock count.'),
          OutlinedButton(onPressed:busy?null:()=>setState((){
            intent.forget();_intent=null;_confirmed=false;
          }),child:const Text('Change reviewed movement')),
          CheckboxListTile(value:_confirmed,onChanged:busy?null:(value)=>setState(()=>_confirmed=value==true),
            title:const Text('Confirm this exact movement once')),
          FilledButton(onPressed:busy||!_confirmed?null:()=>_send(recovery:false),
            child:const Text('Record reviewed movement once')),
        ],
      ],
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact recorded stock movement'),
      if(outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          StockMovementOutcome.recorded=>'The exact new movement receipt and independent historical observation matched. This does not verify a current or physical quantity.',
          StockMovementOutcome.observed=>'The original exact recorded movement was independently observed. This is historical evidence, not a claim about current quantity or which attempt recorded it.',
          StockMovementOutcome.notSent=>'No movement was sent. Return to the register and check the current item again.',
          StockMovementOutcome.uncertain=>'The recorded result could not be verified. Do not resend the movement. No current or physical stock quantity is established.',
        })),
        if(outcome==StockMovementOutcome.uncertain&&intent?.mayCheck==true)
          OutlinedButton(onPressed:busy?null:()=>_send(recovery:true),
            child:const Text('Check original movement without recording again')),
      ],
    ]);
  }
}
