part of 'school_directory.dart';

enum LibraryCopyCreationOutcome {notSent,uncertain,recorded,observed}

/// Matches the existing native input length and Java strip semantics. The
/// existing mobile accession grammar deliberately permits ASCII only.
String? reviewLibraryCopyAccession(String raw){
  final clean=_classCreationCanonical(raw,40);
  if(clean==null||_staffAccessionInput.stringMatch(clean)!=clean)return null;
  return clean.toUpperCase();
}

final class ReviewedLibraryCopyCreation{
  ReviewedLibraryCopyCreation._(this._directory,this._school,this._scope,this._lease,this._book,this._accession);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _StaffCatalogScope _scope;
  final AccessLease _lease;
  StaffCatalogBook? _book;
  String? _accession,_receiptId;
  bool _attempted=false,_busy=false,_contradictory=false,_finished=false;
  void Function()? _unregister;
  CancelToken? _operation;
  bool _ownerCurrent(){
    if(_directory._libraryCopyCreationCurrent(_school,this))return true;
    forget();return false;
  }
  String? get accession=>_ownerCurrent()?_accession:null;
  String? get title=>_ownerCurrent()?_book?.title:null;
  bool get mayCheck=>_ownerCurrent()&&_receiptId!=null&&
    _attempted&&!_busy&&!_contradictory&&!_finished;
  void forget(){
    _unregister?.call();_unregister=null;
    _book=null;_accession=null;_receiptId=null;
    final pending=_operation;
    _operation=null;
    if(pending!=null&&!pending.isCancelled)pending.cancel();
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(caller.isCancelled||!_ownerCurrent()||_operation!=null)throw _signedOut;
    final operation=CancelToken();
    _operation=operation;
    CancelToken? forward=operation;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([
        run(operation),
        operation.whenCancel.then<T>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:30),onTimeout:(){
        if(!operation.isCancelled)operation.cancel();
        throw _unavailable;
      });
    }finally{
      forward=null;
      if(identical(_operation,operation))_operation=null;
    }
  }
}

final class _LibraryCopyCreationFence{
  _LibraryCopyCreationFence(this.generation);
  final int generation;
  final _salt=List.generate(4,(_)=>Random.secure().nextInt(1<<30)).join(':');
  final attempted=<String>{};
  // The native uniqueness key is school+accession, not selected title.
  String key(SchoolMembership school,String code)=>sha256.convert(utf8.encode('$_salt:${school.id}:$code')).toString();
  bool available(String key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(String key)=>available(key)&&attempted.add(key);
}
final _libraryCopyCreationFences=Expando<_LibraryCopyCreationFence>();
bool _libraryCopyCreatedUuid(String id)=>RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(id)==id;

extension ReviewedLibraryCopyCreationDirectory on SchoolDirectory{
  bool canReviewLibraryCopyCreation(SchoolMembership school,StaffCatalogBook book)=>
    school.permissions.contains(_libraryTitleManage)&&_session.phase==SessionPhase.signedIn&&
    !_session.protectedReadsSuspended&&book._scope==_staffCatalogScope(school)&&
    (book.state==StaffCatalogBookState.draft||book.state==StaffCatalogBookState.published);
  _LibraryCopyCreationFence _libraryCopyCreationFence(){
    var fence=_libraryCopyCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LibraryCopyCreationFence(_session.generation);_libraryCopyCreationFences[this]=fence;
    }
    return fence;
  }
  bool _libraryCopyCreationCurrent(SchoolMembership school,ReviewedLibraryCopyCreation review){
    final book=review._book;
    return identical(review._directory,this)&&identical(review._school,school)&&book!=null&&
      review._accession!=null&&review._scope==_staffCatalogScope(school)&&
      canReviewLibraryCopyCreation(school,book)&&_session.isCurrentBearer(review._lease);
  }
  Future<void> verifyLibraryCopyCreationAccess(SchoolMembership school,StaffCatalogBook book,
      AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canReviewLibraryCopyCreation(school,book)){
      throw _forbidden;
    }
    final scope=_staffCatalogScope(school);
    await _withStaffFollowupTransport(cancel,(request)async{
      final reader=_LibraryCopyCreationReader(this,school,book,scope,lease,request);
      await reader.prove().timeout(const Duration(seconds:15),onTimeout:(){
        if(!request.isCancelled)request.cancel();
        throw _unavailable;
      });
    });
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canReviewLibraryCopyCreation(school,book)){
      throw _forbidden;
    }
  }
  Future<ReviewedLibraryCopyCreation> reviewLibraryCopyCreation(SchoolMembership school,StaffCatalogBook book,
      String raw,{required CancelToken cancel})async{
    final code=reviewLibraryCopyAccession(raw);
    if(code==null||!canReviewLibraryCopyCreation(school,book))throw _forbidden;
    _comparisonId(school.id);_comparisonId(book._id);
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final scope=_staffCatalogScope(school),fence=_libraryCopyCreationFence(),key=fence.key(school,code);
    if(!fence.available(key))throw _forbidden;
    await _withStaffFollowupTransport(cancel,(request)async{
      final reader=_LibraryCopyCreationReader(this,school,book,scope,lease,request);
      await reader.prove().timeout(const Duration(seconds:15),onTimeout:(){
        if(!request.isCancelled)request.cancel();
        throw _unavailable;
      });
    });
    final review=ReviewedLibraryCopyCreation._(this,school,scope,lease,book,code);
    try{
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      if(cancel.isCancelled||!_libraryCopyCreationCurrent(school,review)||
          !identical(fence,_libraryCopyCreationFence())||!fence.available(key)){
        review.forget();throw _forbidden;
      }
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool canConfirmLibraryCopyCreation(SchoolMembership school,ReviewedLibraryCopyCreation review){
    final code=review._accession,fence=_libraryCopyCreationFence();
    return code!=null&&review._ownerCurrent()&&!review._attempted&&!review._busy&&!review._finished&&
      _libraryCopyCreationCurrent(school,review)&&fence.available(fence.key(school,code));
  }
  Future<LibraryCopyCreationOutcome> confirmLibraryCopyCreation(SchoolMembership school,
      ReviewedLibraryCopyCreation review,{required bool confirmed,required CancelToken cancel})async{
    final book=review._book,code=review._accession;
    if(!confirmed||book==null||code==null||!canConfirmLibraryCopyCreation(school,review))return LibraryCopyCreationOutcome.notSent;
    final fence=_libraryCopyCreationFence(),key=fence.key(school,code);
    var sent=false;
    review._busy=true;
    try{
      final result=await review._run(cancel,(operation)async{
      final reader=_LibraryCopyCreationReader(this,school,book,review._scope,review._lease,operation);
      void live(){
        reader.current();
        if(!_libraryCopyCreationCurrent(school,review)||!identical(book,review._book)||review._accession!=code||
            !identical(fence,_libraryCopyCreationFence())) {
          throw _forbidden;
        }
      }
      await reader.prove();live();
      final raw=await reader.read(reader.copies,1024,data:{'accessionCode':code},creating:true,beforeSend:(){
        live();
        if(review._attempted||!fence.claim(key))throw _forbidden;
        review._attempted=true;sent=true;
      });
      live();
      final wire=_StaffCategoryWire(raw);
      final receipt=wire._object(4,(field)=>switch(field){
        'id'||'accessionCode'||'status'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
      });
      wire._end();
      final id=_comparisonId(receipt['id']);
      if(!_libraryCopyCreatedUuid(id)||receipt['accessionCode']!=code||receipt['status']!='ACTIVE'||receipt['revision']!=0){
        review._contradictory=true;throw _invalid;
      }
      // The lookup has no copy ID. Only this exact native private201 can
      // establish an acknowledgement; a lookup is never a substitute.
      await reader.prove();live();
      review._receiptId=id;
      await reader.observe(review,code);live();
      return LibraryCopyCreationOutcome.recorded;
      });
      if(!review._ownerCurrent()||cancel.isCancelled)return LibraryCopyCreationOutcome.uncertain;
      review._finished=true;return result;
    }catch(_){return sent?LibraryCopyCreationOutcome.uncertain:LibraryCopyCreationOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<LibraryCopyCreationOutcome> checkLibraryCopyCreation(SchoolMembership school,
      ReviewedLibraryCopyCreation review,{required CancelToken cancel})async{
    final book=review._book,code=review._accession;
    if(book==null||code==null||!review.mayCheck||!_libraryCopyCreationCurrent(school,review))return LibraryCopyCreationOutcome.uncertain;
    review._busy=true;
    try{
      final result=await review._run(cancel,(operation)async{
      final reader=_LibraryCopyCreationReader(this,school,book,review._scope,review._lease,operation);
      await reader.observe(review,code);reader.current();
      if(!_libraryCopyCreationCurrent(school,review)||!identical(book,review._book)||
          review._accession!=code||review._contradictory) {
        throw _forbidden;
      }
      return LibraryCopyCreationOutcome.observed;
      });
      if(!review._ownerCurrent()||cancel.isCancelled)return LibraryCopyCreationOutcome.uncertain;
      review._finished=true;return result;
    }catch(_){return LibraryCopyCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _LibraryCopyCreationReader{
  _LibraryCopyCreationReader(this.directory,this.school,this.book,this.scope,this.lease,this.cancel);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffCatalogBook book;
  final _StaffCatalogScope scope;
  final AccessLease lease;
  final CancelToken cancel;
  String get point=>'/api/v1/schools/${_comparisonId(school.id)}/library/books/${_comparisonId(book._id)}';
  String get copies=>'$point/copies';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(scope!=directory._staffCatalogScope(school)||!directory.canReviewLibraryCopyCreation(school,book))throw _forbidden;
  }
  Future<void> membership()async{
    current();
    final rows=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=rows.where((m)=>m.id==school.id);
    if(rows.map((m)=>_comparisonId(m.id)).toSet().length!=rows.length||
        exact.length!=1||!exact.single.permissions.contains(_libraryTitleManage)||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName) {
      throw _forbidden;
    }
  }
  Future<void> prove()async{
    await membership();
    final selected=_parseLibraryTitlePublication(await read(point,_libraryTitleWireLimit),scope);
    await membership();current();
    if(!selected._sameRecord(book)||selected.state==StaffCatalogBookState.archived)throw _forbidden;
  }
  Future<String> read(String path,int bound,{Map<String,Object?>? data,bool creating=false,
      void Function()? beforeSend})async{
    // The reader already owns its operation token, never the caller token.
    // Keep Dio on that exact token so raw relock cancels it synchronously.
    final transport=cancel;
    var succeeded=false;
    ResponseBody? remaining;
    void live(){
      current();
      if(transport.isCancelled)throw _signedOut;
    }
    try{
      live();
      if(creating){
        if(path!=copies||data==null||beforeSend==null)throw _invalid;
        beforeSend();
      }else if(data!=null&&path!='$copies/lookup'||data==null&&path!=point){
        throw _invalid;
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:transport,
        options:Options(method:data==null?'GET':'POST',contentType:data==null?null:Headers.jsonContentType,
          responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==(creating?201:200),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;live();
      final body=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
      if(reply.statusCode!=(creating?201:200)||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:live,abort:transport.cancel,
        cancellation:transport.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      live();succeeded=true;return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      if(!succeeded&&!transport.isCancelled)transport.cancel();
      final body=remaining;
      if(body!=null){
        if(!transport.isCancelled)transport.cancel();
        unawaited(_detachRejectedLibraryCopyCreationBody(body));
      }
    }
  }
  Future<void> observe(ReviewedLibraryCopyCreation review,String code)async{
    final id=review._receiptId;
    if(id==null||!_libraryCopyCreatedUuid(id)||review._contradictory||
        !identical(review._book,book)||review._accession!=code) {
      throw _forbidden;
    }
    await prove();
    // Existing read-only POST keeps accession out of URL and query logs.
    final wire=_StaffCategoryWire(await read('$copies/lookup',1024,data:{'accessionCode':code}));
    final fields=wire._object(4,(key)=>switch(key){
      'bookId'||'accessionCode'||'status'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
    });
    wire._end();
    await prove();current();
    if(review._receiptId!=id||!identical(review._book,book)||review._accession!=code)throw _forbidden;
    if(_comparisonId(fields['bookId'])!=book._id||fields['accessionCode']!=code||
        fields['status']!='ACTIVE'||fields['revision']!=0){
      review._contradictory=true;throw _invalid;
    }
    // This confirms the stored accession metadata, not a physical copy,
    // circulation, availability, or independent causal attempt proof.
  }
}

Future<void> _detachRejectedLibraryCopyCreationBody(ResponseBody body)async{
  try{
    final subscription=body.stream.listen((_) {},onError:(Object _) {});
    await subscription.cancel();
  }catch(_){/* Upstream abort has already been requested. */}
}
