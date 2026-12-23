part of 'school_directory.dart';

const _libraryTitleManage='library.manage';
const _libraryTitleWireLimit=4096;
const _libraryTitleMaxRevision=9007199254740991;
enum _LibraryTitleNull {value}

final class LibraryTitlePublicationReview {
  const LibraryTitlePublicationReview._(this._book,this._bearer,this._key,this._epoch);
  final StaffCatalogBook _book;
  final String _bearer,_key;
  final Object _epoch;
  String get title=>_book.title;
  String? get author=>_book.author;
  String? get isbn=>_book.isbn;
  int get revision=>_book._revision;
}
final class LibraryTitlePublicationIntent {
  LibraryTitlePublicationIntent._(this._review);
  LibraryTitlePublicationReview? _review;
  bool _sent=false,_contradiction=false;
  Object? _owner;
  bool get mayCheck=>_review!=null&&_owner!=null&&!_contradiction;
  void forget(){_review=null;}
}
enum LibraryTitlePublicationOutcome {notSent,uncertain,recorded,observed}

final class _LibraryTitleFence {
  _LibraryTitleFence(this.generation);
  final int generation;
  final _salt=List.generate(4,(_)=>Random.secure().nextInt(1<<30)).join(':');
  final _epochs=<String,Object>{},_pending=<String,Object>{};
  String key(String school,String book)=>sha256.convert(utf8.encode('$_salt:$school:$book')).toString();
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
final _libraryTitleFences=Expando<_LibraryTitleFence>();

extension ReviewedLibraryTitleDirectory on SchoolDirectory {
  _LibraryTitleFence _libraryTitleFence(){
    var fence=_libraryTitleFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LibraryTitleFence(_session.generation);_libraryTitleFences[this]=fence;
    }
    return fence;
  }
  bool canReviewLibraryTitlePublication(SchoolMembership school,StaffCatalogBook book)=>
    school.permissions.contains(_libraryTitleManage)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&book._scope==_staffCatalogScope(school)&&
    book.state==StaffCatalogBookState.draft&&book._revision<_libraryTitleMaxRevision;
  String _libraryTitleBearer(AccessLease lease)=>sha256.convert(utf8.encode(lease.token)).toString();
  void _libraryTitleCurrent(SchoolMembership school,_StaffCatalogScope scope,CancelToken request){
    _assertStaffCatalogScope(school,scope,request);
    if(!school.permissions.contains(_libraryTitleManage))throw _forbidden;
  }
  Future<AccessLease> _libraryTitleAccess()async{
    try{return await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}catch(_){throw _unavailable;}
  }
  Future<void> _libraryTitleLive(SchoolMembership school,_StaffCatalogScope scope,
      AccessLease lease,CancelToken request)async{
    _libraryTitleCurrent(school,scope,request);
    if(!_session.isCurrent(lease))throw _signedOut;
    if((await _libraryTitleAccess()).token!=lease.token)throw _signedOut;
    _libraryTitleCurrent(school,scope,request);
    if(!_session.isCurrent(lease))throw _signedOut;
  }
  Future<void> _proveLibraryTitle(SchoolMembership school,_StaffCatalogScope scope,
      AccessLease lease,CancelToken request)async{
    await _libraryTitleLive(school,scope,lease,request);
    final rows=await _readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _libraryTitleLive(school,scope,lease,request);
    final ids=rows.map((row)=>_comparisonId(row.id)).toSet();
    final exact=rows.where((row)=>row.id==school.id);
    if(ids.length!=rows.length||exact.length!=1||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.permissions.contains(_libraryTitleManage)){
      throw _forbidden;
    }
  }
  Future<StaffCatalogBook> _libraryTitleWire(SchoolMembership school,StaffCatalogBook book,
      AccessLease lease,CancelToken request,{bool publish=false,void Function()? beforeSend})async{
    final scope=book._scope;
    final path='${_staffBooksPath(school)}/${book._id}${publish?'/state':''}';
    ResponseBody? unconsumed;
    try{
      await _libraryTitleLive(school,scope,lease,request);
      beforeSend?.call();
      final reply=await _dio.request<ResponseBody>(path,
        data:publish?{'state':'PUBLISHED','expectedRevision':book._revision}:null,cancelToken:request,
        options:Options(method:publish?'PUT':'GET',responseType:ResponseType.stream,
          receiveDataWhenStatusError:false,followRedirects:false,
          validateStatus:(code)=>code==200,contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      unconsumed=reply.data;
      await _libraryTitleLive(school,scope,lease,request);
      final received=unconsumed,envelope=_libraryTitleEnvelope(reply.headers);
      if(received==null)throw _invalid;
      unconsumed=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:_libraryTitleWireLimit,
        ensureCurrent:(){
          _libraryTitleCurrent(school,scope,request);
          if(!_session.isCurrent(lease))throw _signedOut;
        },abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){
        throw _invalid;
      }
      await _libraryTitleLive(school,scope,lease,request);
      final result=_parseLibraryTitlePublication(raw,scope);
      if(result._id!=book._id)throw _invalid;
      return result;
    } on DioException catch(error){
      await _libraryTitleLive(school,scope,lease,request);
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException{throw _invalid;}
    finally{
      final remaining=unconsumed;
      if(remaining!=null)await remaining.stream.listen((_){}).cancel();
    }
  }
  Future<LibraryTitlePublicationReview> reviewLibraryTitlePublication(SchoolMembership school,
      StaffCatalogBook selected,{required CancelToken cancel})async{
    final scope=selected._scope;
    _libraryTitleCurrent(school,scope,cancel);
    _comparisonId(school.id);_comparisonId(selected._id);
    if(!canReviewLibraryTitlePublication(school,selected))throw _forbidden;
    final fence=_libraryTitleFence(),key=fence.key(school.id,selected._id),epoch=fence.epoch(key);
    if(epoch==null||!fence.available(key))throw _forbidden;
    return _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _libraryTitleAccess();
      await _proveLibraryTitle(school,scope,lease,request);
      final point=await _libraryTitleWire(school,selected,lease,request);
      await _proveLibraryTitle(school,scope,lease,request);
      await _libraryTitleLive(school,scope,lease,request);
      if(!point._sameRecord(selected)||!identical(fence,_libraryTitleFence())||
          !fence.available(key)||!identical(epoch,fence.epoch(key))){
        throw _forbidden;
      }
      return LibraryTitlePublicationReview._(point,_libraryTitleBearer(lease),key,epoch);
    });
  }
  LibraryTitlePublicationIntent? prepareLibraryTitlePublication(SchoolMembership school,LibraryTitlePublicationReview review){
    final book=review._book,fence=_libraryTitleFence();
    if(!canReviewLibraryTitlePublication(school,book)||review._key!=fence.key(school.id,book._id)||
        !fence.available(review._key)||!identical(review._epoch,fence.epoch(review._key))){
      return null;
    }
    return LibraryTitlePublicationIntent._(review);
  }
  bool _libraryTitleMatch(StaffCatalogBook before,StaffCatalogBook after)=>
    before._scope==after._scope&&before._id==after._id&&before.title==after.title&&
    before.author==after.author&&before.isbn==after.isbn&&
    after.state==StaffCatalogBookState.published&&after._revision==before._revision+1;
  bool _libraryTitleObserve(LibraryTitlePublicationIntent intent,StaffCatalogBook before,StaffCatalogBook after){
    final matches=_libraryTitleMatch(before,after);
    if(after._revision>before._revision+1||(after._revision==before._revision+1&&!matches)){
      intent._contradiction=true;
    }
    return matches&&!intent._contradiction;
  }
  Future<LibraryTitlePublicationOutcome> confirmLibraryTitlePublication(SchoolMembership school,
      LibraryTitlePublicationIntent intent,{required CancelToken cancel})async{
    final review=intent._review;
    if(review==null||intent._sent)return LibraryTitlePublicationOutcome.notSent;
    var sent=false;
    try{
      final book=review._book,scope=review._book._scope,fence=_libraryTitleFence();
      _libraryTitleCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _libraryTitleAccess();
        if(_libraryTitleBearer(lease)!=review._bearer)return LibraryTitlePublicationOutcome.notSent;
        await _proveLibraryTitle(school,scope,lease,request);
        final prior=await _libraryTitleWire(school,book,lease,request);
        if(!prior._sameRecord(book))return LibraryTitlePublicationOutcome.notSent;
        await _proveLibraryTitle(school,scope,lease,request);
        final receipt=await _libraryTitleWire(school,book,lease,request,publish:true,beforeSend:(){
          _libraryTitleCurrent(school,scope,cancel);
          if(intent._sent||!identical(intent._review,review)||!identical(fence,_libraryTitleFence())||
              review._key!=fence.key(school.id,book._id)){
            throw _forbidden;
          }
          final owner=fence.claim(review._key,review._epoch);
          if(owner==null)throw _forbidden;
          intent._owner=owner;intent._sent=true;sent=true;
        });
        if(!_libraryTitleMatch(book,receipt))throw _invalid;
        await _proveLibraryTitle(school,scope,lease,request);
        final observed=await _libraryTitleWire(school,book,lease,request);
        await _proveLibraryTitle(school,scope,lease,request);
        await _libraryTitleLive(school,scope,lease,request);
        if(!identical(intent._review,review)||cancel.isCancelled)throw _signedOut;
        if(!_libraryTitleObserve(intent,book,observed))throw _invalid;
        fence.finish(review._key,intent._owner!);
        return LibraryTitlePublicationOutcome.recorded;
      });
    }catch(_){
      return sent?LibraryTitlePublicationOutcome.uncertain:LibraryTitlePublicationOutcome.notSent;
    }
  }
  Future<LibraryTitlePublicationOutcome> checkLibraryTitlePublication(SchoolMembership school,
      LibraryTitlePublicationIntent intent,{required CancelToken cancel})async{
    final review=intent._review,owner=intent._owner;
    if(review==null||owner==null||intent._contradiction)return LibraryTitlePublicationOutcome.uncertain;
    try{
      final book=review._book,scope=review._book._scope,fence=_libraryTitleFence();
      _libraryTitleCurrent(school,scope,cancel);
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _libraryTitleAccess();
        if(_libraryTitleBearer(lease)!=review._bearer||
            review._key!=fence.key(school.id,book._id)||
            !identical(fence._pending[review._key],owner)){
          return LibraryTitlePublicationOutcome.uncertain;
        }
        await _proveLibraryTitle(school,scope,lease,request);
        final observed=await _libraryTitleWire(school,book,lease,request);
        await _proveLibraryTitle(school,scope,lease,request);
        await _libraryTitleLive(school,scope,lease,request);
        if(!identical(intent._review,review)||cancel.isCancelled)throw _signedOut;
        if(!_libraryTitleObserve(intent,book,observed))return LibraryTitlePublicationOutcome.uncertain;
        fence.finish(review._key,owner);
        return LibraryTitlePublicationOutcome.observed;
      });
    }catch(_){return LibraryTitlePublicationOutcome.uncertain;}
  }
}

bool _validLibraryTitleText(String value){
  if(_libraryControls.hasMatch(value))return false;
  final units=value.codeUnits;
  for(var i=0;i<units.length;i++){
    final c=units[i];
    if(c>=0xd800&&c<=0xdbff){
      if(++i>=units.length||units[i]<0xdc00||units[i]>0xdfff)return false;
    }else if(c>=0xdc00&&c<=0xdfff){
      return false;
    }
  }
  return true;
}
StaffCatalogBook _parseLibraryTitlePublication(String raw,_StaffCatalogScope scope){
  final wire=_StaffCategoryWire(raw);
  Object nullable(){
    wire._space();
    if(wire._wire.startsWith('null',wire._at)){
      wire._at+=4;return _LibraryTitleNull.value;
    }
    return wire._string();
  }
  final fields=wire._object(8,(key)=>switch(key){
    'id'||'title'||'state'=>wire._string(),
    'author'||'isbn'=>nullable(),
    'revision'=>wire._revision(),
    'activeCopies'||'availableCopies'=>_readLibraryInventoryCount(wire),
    _=>throw _invalid,
  });
  wire._end();
  final id=_comparisonId(fields['id']),title=_field(fields,'title',180);
  final author=fields['author']==_LibraryTitleNull.value?null:_field(fields,'author',160);
  final isbn=fields['isbn']==_LibraryTitleNull.value?null:_field(fields,'isbn',13);
  if(!_validLibraryTitleText(title)||(author!=null&&!_validLibraryTitleText(author))||
      (isbn!=null&&_catalogIsbn.stringMatch(isbn)!=isbn)||
      (fields['availableCopies'] as BigInt)>(fields['activeCopies'] as BigInt)){
    throw _invalid;
  }
  final state=switch(fields['state']){
    'DRAFT'=>StaffCatalogBookState.draft,'PUBLISHED'=>StaffCatalogBookState.published,
    'ARCHIVED'=>StaffCatalogBookState.archived,_=>throw _invalid,
  };
  // Counts are validated and discarded because circulation can change them
  // without a title revision. Never use them to infer physical availability.
  return StaffCatalogBook._(scope,id,fields['revision'] as int,title,author,isbn,state);
}

({bool identity,int? length}) _libraryTitleEnvelope(Headers headers) {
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
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length)!=length||int.parse(length)>_libraryTitleWireLimit))) {
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}
