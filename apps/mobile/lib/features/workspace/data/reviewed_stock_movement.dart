part of 'school_directory.dart';

const _stockMovementManage='inventory.stock.manage';
const _stockMovementWireLimit=4096;
typedef _StockMovementEditScope=(SchoolMembership,_StockScope);
typedef _StockMovementReceipt=({String id,int itemRevision});

final class StockMovementReview {
  const StockMovementReview._(this._scope,this.item,this._bearer,this._key,this._epoch);
  final _StockMovementEditScope _scope;
  final SchoolStockItem item;
  final String _bearer,_key;
  final Object _epoch;
  int get revision=>item._revision;
}
final class StockMovementIntent {
  StockMovementIntent._(this._review,this.direction,this.amount,this._operation);
  StockMovementReview? _review;
  final SchoolStockDirection direction;
  final int amount;
  final String _operation;
  bool _sent=false,_contradiction=false;
  Object? _owner;
  _StockMovementReceipt? _knownReceipt;
  bool get mayCheck=>_review!=null&&_owner!=null&&!_contradiction;
  void forget(){_review=null;_knownReceipt=null;}
}
enum StockMovementOutcome {notSent,uncertain,recorded,observed}

final class _StockMovementFence {
  _StockMovementFence(this.generation);
  final int generation;
  final _salt=List.generate(4,(_)=>Random.secure().nextInt(1<<30)).join(':');
  final _epochs=<String,Object>{},_pending=<String,Object>{};
  String key(String school,String item)=>sha256.convert(utf8.encode('$_salt:$school:$item')).toString();
  Object? epoch(String key){
    if(_epochs.containsKey(key))return _epochs[key];
    if(_epochs.length>=256)return null;
    return _epochs[key]=Object();
  }
  bool available(String key)=>!_pending.containsKey(key);
  Object? claim(String key,Object epoch){
    if(!available(key)||!identical(_epochs[key],epoch))return null;
    final owner=Object();_pending[key]=owner;_epochs[key]=Object();return owner;
  }
  void finish(String key,Object owner){
    if(identical(_pending[key],owner))_pending.remove(key);
  }
}
final _stockMovementFences=Expando<_StockMovementFence>();
final _stockMovementAmountPattern=RegExp(r'^[1-9][0-9]{0,6}$');

int? reviewedStockMovementAmount(String raw){
  if(_stockMovementAmountPattern.stringMatch(raw)!=raw)return null;
  final amount=int.parse(raw);
  return amount<=1000000?amount:null;
}
bool _stockMovementWithin(SchoolStockItem item,SchoolStockDirection direction,int amount){
  if(!item.active||item._revision>=_stockMaxRevision||amount<1||amount>1000000)return false;
  final result=item.quantity+(direction==SchoolStockDirection.receipt?amount:-amount);
  return result>=0&&result<=_stockMaxQuantity;
}
String _freshStockMovementOperation(){
  final random=Random.secure(),bytes=List.generate(16,(_)=>random.nextInt(256));
  bytes[6]=(bytes[6]&15)|64;bytes[8]=(bytes[8]&63)|128;
  final hex=bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-'
    '${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

extension ReviewedStockMovementDirectory on SchoolDirectory {
  _StockMovementFence _stockMovementFence(){
    var fence=_stockMovementFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_StockMovementFence(_session.generation);_stockMovementFences[this]=fence;
    }
    return fence;
  }
  _StockMovementEditScope _stockMovementScope(SchoolMembership school)=>(school,_stockScope(school));
  bool canReviewStockMovement(SchoolMembership school,SchoolStockItem item)=>
    school.permissions.contains('inventory.stock.read')&&school.permissions.contains(_stockMovementManage)&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      item._scope==_stockScope(school)&&item.active&&item._revision<_stockMaxRevision;
  String _stockMovementBearer(AccessLease lease)=>sha256.convert(utf8.encode(lease.token)).toString();
  void _stockMovementCurrent(SchoolMembership school,_StockMovementEditScope scope,CancelToken request){
    if(request.isCancelled||_session.protectedReadsSuspended||_session.phase!=SessionPhase.signedIn){
      throw _signedOut;
    }
    if(scope!=_stockMovementScope(school)||!school.permissions.contains('inventory.stock.read')||
        !school.permissions.contains(_stockMovementManage)){
      throw _forbidden;
    }
  }
  Future<AccessLease> _stockMovementAccess()async{
    try{return await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}catch(_){throw _unavailable;}
  }
  Future<void> _stockMovementLive(SchoolMembership school,_StockMovementEditScope scope,
      AccessLease lease,CancelToken request)async{
    _stockMovementCurrent(school,scope,request);
    if(!_session.isCurrent(lease))throw _signedOut;
    if((await _stockMovementAccess()).token!=lease.token)throw _signedOut;
    _stockMovementCurrent(school,scope,request);
    if(!_session.isCurrent(lease))throw _signedOut;
  }
  Future<void> _proveStockMovement(SchoolMembership school,_StockMovementEditScope scope,
      AccessLease lease,CancelToken request)async{
    await _stockMovementLive(school,scope,lease,request);
    final members=await _readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _stockMovementLive(school,scope,lease,request);
    final ids=members.map((row)=>_comparisonId(row.id)).toSet();
    final exact=members.where((m)=>m.id==school.id);
    if(ids.length!=members.length||exact.length!=1||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.permissions.contains('inventory.stock.read')||
        !exact.single.permissions.contains(_stockMovementManage)){
      throw _forbidden;
    }
    final capability=await _stockMovementWire('${_stockEndpoint(school)}/capabilities',
      school,scope,lease,request,parse:(raw){
        final wire=_StaffCategoryWire(raw),row=wire._object(2,(key)=>switch(key){
          'canRead'||'canManage'=>wire._boolean(),_=>throw _invalid,
        });
        wire._end();
        return row['canRead']==true&&row['canManage']==true;
      });
    if(!capability.$2)throw _forbidden;
    await _stockMovementLive(school,scope,lease,request);
  }
  Future<(int,T)> _stockMovementWire<T>(String path,SchoolMembership school,_StockMovementEditScope scope,
      AccessLease lease,CancelToken request,{required T Function(String) parse,
      Map<String,Object?>? body,bool acceptCreation=false,void Function()? beforeSend})async{
    ResponseBody? unconsumed;
    try{
      await _stockMovementLive(school,scope,lease,request);
      beforeSend?.call();
      final reply=await _dio.request<ResponseBody>(path,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'POST',responseType:ResponseType.stream,
          receiveDataWhenStatusError:false,followRedirects:false,
          validateStatus:(code)=>code==200||(acceptCreation&&code==201),contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      unconsumed=reply.data;
      await _stockMovementLive(school,scope,lease,request);
      final received=unconsumed,envelope=_stockMovementEnvelope(reply.headers);
      if(received==null)throw _invalid;
      unconsumed=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:_stockMovementWireLimit,
        ensureCurrent:(){
          _stockMovementCurrent(school,scope,request);
          if(!_session.isCurrent(lease))throw _signedOut;
        },abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){
        throw _invalid;
      }
      await _stockMovementLive(school,scope,lease,request);
      return (reply.statusCode!,parse(raw));
    } on DioException catch(error){
      await _stockMovementLive(school,scope,lease,request);
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException{throw _invalid;}
    finally{
      final remaining=unconsumed;
      if(remaining!=null)await remaining.stream.listen((_){}).cancel();
    }
  }
  bool _sameStockMovementItem(SchoolStockItem a,SchoolStockItem b)=>
    a._scope==b._scope&&a._itemId==b._itemId&&a.code==b.code&&a.label==b.label&&
    a.unitLabel==b.unitLabel&&a.quantity==b.quantity&&a.active==b.active&&a._revision==b._revision;
  Future<SchoolStockItem> _stockMovementPoint(SchoolMembership school,_StockMovementEditScope scope,
      AccessLease lease,CancelToken request,SchoolStockItem selected)async{
    final result=await _stockMovementWire('${_stockEndpoint(school)}/items/${selected._itemId}',
      school,scope,lease,request,parse:(raw)=>_parseExactStockCodeItem(scope.$2,raw));
    _comparisonId(result.$2._itemId);
    if(!_sameStockMovementItem(result.$2,selected))throw _forbidden;
    return result.$2;
  }
  Future<StockMovementReview> reviewStockMovement(SchoolMembership school,SchoolStockItem selected,
      {required CancelToken cancel})async{
    final scope=_stockMovementScope(school);
    _stockMovementCurrent(school,scope,cancel);
    _comparisonId(school.id);_comparisonId(selected._itemId);
    if(!canReviewStockMovement(school,selected))throw _forbidden;
    final fence=_stockMovementFence(),key=fence.key(school.id,selected._itemId),epoch=fence.epoch(key);
    if(epoch==null||!fence.available(key))throw _forbidden;
    return _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _stockMovementAccess();
      await _proveStockMovement(school,scope,lease,request);
      final item=await _stockMovementPoint(school,scope,lease,request,selected);
      await _proveStockMovement(school,scope,lease,request);
      await _stockMovementLive(school,scope,lease,request);
      if(!identical(fence,_stockMovementFence())||!fence.available(key)||!identical(epoch,fence.epoch(key))){
        throw _forbidden;
      }
      return StockMovementReview._(scope,item,_stockMovementBearer(lease),key,epoch);
    });
  }
  StockMovementIntent? prepareStockMovement(SchoolMembership school,StockMovementReview review,
      SchoolStockDirection direction,int amount){
    final fence=_stockMovementFence();
    if(!canReviewStockMovement(school,review.item)||review._scope!=_stockMovementScope(school)||
        !_stockMovementWithin(review.item,direction,amount)||
        review._key!=fence.key(school.id,review.item._itemId)||!fence.available(review._key)||
        !identical(review._epoch,fence.epoch(review._key))){
      return null;
    }
    return StockMovementIntent._(review,direction,amount,_freshStockMovementOperation());
  }
  Map<String,Object?> _stockMovementBody(StockMovementReview review,StockMovementIntent intent)=>{
    'direction':intent.direction==SchoolStockDirection.receipt?'RECEIPT':'USED',
    'amount':intent.amount,'expectedRevision':review.revision,'operationId':intent._operation,
  };
  Future<(int,_StockMovementReceipt)> _stockMovementSend(SchoolMembership school,StockMovementReview review,
      StockMovementIntent intent,AccessLease lease,CancelToken request,
      {required bool observation,void Function()? beforeSend}){
    final suffix=observation?'/recorded-observation':'';
    return _stockMovementWire('${_stockEndpoint(school)}/items/${review.item._itemId}/movements$suffix',
      school,review._scope,lease,request,body:_stockMovementBody(review,intent),
      acceptCreation:!observation,beforeSend:beforeSend,parse:(raw){
        final wire=_StaffCategoryWire(raw),row=wire._object(2,(key)=>switch(key){
          'id'=>wire._string(),'itemRevision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();
        final id=_comparisonId(row['id']),revision=row['itemRevision'] as int;
        if(revision!=review.revision+1)throw _invalid;
        return (id:id,itemRevision:revision);
      });
  }
  bool _stockMovementMatches(StockMovementIntent intent,_StockMovementReceipt result){
    final prior=intent._knownReceipt;
    if(prior!=null&&prior!=result)intent._contradiction=true;
    if(intent._contradiction)return false;
    intent._knownReceipt=result;
    return true;
  }
  Future<StockMovementOutcome> confirmStockMovement(SchoolMembership school,StockMovementIntent intent,
      {required CancelToken cancel})async{
    final review=intent._review;
    if(review==null||intent._sent)return StockMovementOutcome.notSent;
    var sent=false;
    try{
      final scope=review._scope,fence=_stockMovementFence();
      _stockMovementCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _stockMovementAccess();
        if(_stockMovementBearer(lease)!=review._bearer)return StockMovementOutcome.notSent;
        await _proveStockMovement(school,scope,lease,request);
        final prior=await _stockMovementPoint(school,scope,lease,request,review.item);
        if(!_stockMovementWithin(prior,intent.direction,intent.amount))return StockMovementOutcome.notSent;
        await _proveStockMovement(school,scope,lease,request);
        final receipt=await _stockMovementSend(school,review,intent,lease,request,
          observation:false,beforeSend:(){
            _stockMovementCurrent(school,scope,cancel);
            if(intent._sent||!identical(intent._review,review)||!identical(fence,_stockMovementFence())||
                review._key!=fence.key(school.id,review.item._itemId)){
              throw _forbidden;
            }
            final owner=fence.claim(review._key,review._epoch);
            if(owner==null)throw _forbidden;
            intent._owner=owner;intent._sent=true;sent=true;
          });
        await _proveStockMovement(school,scope,lease,request);
        if(!identical(intent._review,review)||cancel.isCancelled)throw _signedOut;
        if(!_stockMovementMatches(intent,receipt.$2))throw _invalid;
        // A historical native replay is not treated as a newly recorded movement.
        final observed=await _stockMovementSend(school,review,intent,lease,request,observation:true);
        await _proveStockMovement(school,scope,lease,request);
        await _stockMovementLive(school,scope,lease,request);
        if(!identical(intent._review,review)||cancel.isCancelled)throw _signedOut;
        if(!_stockMovementMatches(intent,observed.$2))throw _invalid;
        fence.finish(review._key,intent._owner!);
        return receipt.$1==201?StockMovementOutcome.recorded:StockMovementOutcome.observed;
      });
    }catch(_){
      return sent?StockMovementOutcome.uncertain:StockMovementOutcome.notSent;
    }
  }
  Future<StockMovementOutcome> observeStockMovement(SchoolMembership school,StockMovementIntent intent,
      {required CancelToken cancel})async{
    final review=intent._review,owner=intent._owner;
    if(review==null||owner==null||intent._contradiction)return StockMovementOutcome.uncertain;
    try{
      final scope=review._scope,fence=_stockMovementFence();
      _stockMovementCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _stockMovementAccess();
        if(_stockMovementBearer(lease)!=review._bearer||
            review._key!=fence.key(school.id,review.item._itemId)||
            !identical(fence._pending[review._key],owner)){
          return StockMovementOutcome.uncertain;
        }
        await _proveStockMovement(school,scope,lease,request);
        // No current item point, balance, active state or revision is required.
        // This route observes only the original actor's recorded intent.
        final observed=await _stockMovementSend(school,review,intent,lease,request,observation:true);
        await _proveStockMovement(school,scope,lease,request);
        await _stockMovementLive(school,scope,lease,request);
        if(!identical(intent._review,review)||cancel.isCancelled)throw _signedOut;
        if(!_stockMovementMatches(intent,observed.$2))return StockMovementOutcome.uncertain;
        fence.finish(review._key,owner);
        return StockMovementOutcome.observed;
      });
    }catch(_){return StockMovementOutcome.uncertain;}
  }
}

({bool identity,int? length}) _stockMovementEnvelope(Headers headers) {
  List<String> values(String name)=>headers.map.entries
    .where((entry)=>entry.key.toLowerCase()==name).expand((entry)=>entry.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(','))
    .map((v)=>v.trim().toLowerCase()).toList();
  final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
  final length=lengths.length==1?lengths.single.trim():null;
  final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
  if (!_staffFollowupPrivateReceipt(headers)||directives.toSet().length!=directives.length||
      ages.length>1||(ages.isNotEmpty&&ages.single.trim()!='0')||
      encodings.length>1||(encoding!=null&&!['identity','gzip'].contains(encoding))||
      lengths.length>1||(length!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length)!=length||int.parse(length)>_stockMovementWireLimit))) {
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}
