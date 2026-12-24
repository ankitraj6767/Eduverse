part of 'school_directory.dart';

typedef LibraryTitleCreationText=({String title,String? author,String? isbn});

// Native accepts a checksum-valid ISBN-10 (including X) and canonicalizes it
// to ISBN-13, or an already valid 978/979 ISBN-13. Only ASCII separators and
// case are normalized; no catalogue lookup or availability is inferred.
String? _libraryDraftIsbn(String raw){
  final code=raw.replaceAll('-','').replaceAll(' ','').toUpperCase();
  int digit(String stem){
    var sum=0;
    for(var i=0;i<12;i++){sum+=(stem.codeUnitAt(i)-48)*(i.isEven?1:3);}
    return (10-sum%10)%10;
  }
  if(RegExp(r'^[0-9]{9}[0-9X]$').stringMatch(code)==code){
    var sum=0;
    for(var i=0;i<10;i++){sum+=(10-i)*(code[i]=='X'?10:code.codeUnitAt(i)-48);}
    if(sum%11!=0){return null;}
    final stem='978${code.substring(0,9)}';
    return '$stem${digit(stem)}';
  }
  if(RegExp(r'^97[89][0-9]{10}$').stringMatch(code)==code&&
      code.codeUnitAt(12)-48==digit(code.substring(0,12))){return code;}
  return null;
}

LibraryTitleCreationText? reviewLibraryTitleCreationText(String title,String author,String isbn){
  // Native Bean Validation binds raw UTF-16 lengths before Java strip.
  if(title.length>180||author.length>160||isbn.length>24||
      !_wellFormedCurriculumAuthorUnicode(title)||!_wellFormedCurriculumAuthorUnicode(author)||
      !_wellFormedCurriculumAuthorUnicode(isbn)){return null;}
  final t=_appendJavaStrip(title),a=_appendJavaStrip(author),i=_appendJavaStrip(isbn);
  if(t.trim().isEmpty||!_validLibraryTitleText(t)||
      (a.isNotEmpty&&(a.trim().isEmpty||!_validLibraryTitleText(a)))){return null;}
  // Native blanks are nullable, but non-ASCII separators are not stripped
  // from a nonblank ISBN. Reject invalid nonblank instead of losing it.
  final canonical=i.isEmpty?null:_libraryDraftIsbn(isbn);
  if(i.isNotEmpty&&canonical==null){return null;}
  return (title:t,author:a.isEmpty?null:a,isbn:canonical);
}

enum LibraryTitleCreationOutcome {notSent,uncertain,recorded,observed}
final class ReviewedLibraryTitleCreation {
  ReviewedLibraryTitleCreation._(this._directory,this._school,this._scope,this._lease,
    this._fence,this._key,this._epoch,this._text);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _StaffCatalogScope _scope;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  LibraryTitleCreationText? _text;
  StaffCatalogBook? _receipt;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false;
  LibraryTitleCreationText? get text=>_text;
  bool get mayCheck=>_attempted&&!_busy&&!_finished&&!_contradiction&&_text!=null&&_receipt!=null;
  void forget(){_unregister?.call();_unregister=null;_text=null;_receipt=null;}
}

// No title uniqueness or idempotency is inferred. Keep one bounded unresolved
// local school-scoped create regardless of changed metadata or re-open.
final _libraryTitleCreationFences=Expando<_LessonDraftFences>();

extension ReviewedLibraryTitleCreationDirectory on SchoolDirectory {
  _LessonDraftFences _libraryTitleCreationFence(){
    var fence=_libraryTitleCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LessonDraftFences(_session.generation);_libraryTitleCreationFences[this]=fence;
    }
    return fence;
  }
  bool canReviewLibraryTitleCreation(SchoolMembership school){
    if(!school.permissions.contains(_libraryTitleManage)||_session.phase!=SessionPhase.signedIn||
        _session.protectedReadsSuspended){return false;}
    final fence=_libraryTitleCreationFence();
    return fence.mayReview(fence.key(_staffBooksPath(school)));
  }
  Future<T> _libraryTitleCreationRun<T>(SchoolMembership school,_StaffCatalogScope scope,AccessLease lease,
      CancelToken cancel,Future<T> Function(_LibraryTitleCreationReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_LibraryTitleCreationReader(this,school,scope,lease,request);
      await reader.live();
      final result=await use(reader);
      await reader.live();
      return result;
    });
  bool _libraryTitleCreationCurrent(SchoolMembership school,ReviewedLibraryTitleCreation review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._scope==_staffCatalogScope(school)&&
    _session.isCurrentBearer(review._lease)&&identical(review._fence,_libraryTitleCreationFence())&&review.text!=null;

  Future<ReviewedLibraryTitleCreation> reviewLibraryTitleCreation(SchoolMembership school,String title,String author,String isbn,
      {required CancelToken cancel})async{
    final text=reviewLibraryTitleCreationText(title,author,isbn);
    if(text==null||!canReviewLibraryTitleCreation(school)){throw _forbidden;}
    final scope=_staffCatalogScope(school),fence=_libraryTitleCreationFence(),key=fence.key(_staffBooksPath(school)),epoch=fence.epoch(key);
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _libraryTitleCreationRun(school,scope,lease,cancel,(reader)async{
      await reader.prove();
      if(!identical(fence,_libraryTitleCreationFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){throw _forbidden;}
      return ReviewedLibraryTitleCreation._(this,school,scope,lease,fence,key,epoch,text);
    });
    try{
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      if(!canConfirmLibraryTitleCreation(school,review)){review.forget();throw _forbidden;}
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool canConfirmLibraryTitleCreation(SchoolMembership school,ReviewedLibraryTitleCreation review)=>
    !review._attempted&&!review._busy&&!review._finished&&!review._contradiction&&
    _libraryTitleCreationCurrent(school,review)&&review._fence.mayReview(review._key)&&
    review._fence.epoch(review._key)==review._epoch;

  Future<LibraryTitleCreationOutcome> confirmLibraryTitleCreation(SchoolMembership school,ReviewedLibraryTitleCreation review,
      {required bool confirmed,required CancelToken cancel})async{
    final text=review.text;
    if(!confirmed||text==null||!canConfirmLibraryTitleCreation(school,review)){return LibraryTitleCreationOutcome.notSent;}
    review._busy=true;
    try{
      final result=await _libraryTitleCreationRun(school,review._scope,review._lease,cancel,(reader)async{
        await reader.prove();
        final raw=await reader.read(reader.path,body:{'title':text.title,'author':text.author,'isbn':text.isbn},
          beforeSend:(){
            reader.current();
            if(review._attempted||review.text!=text||!_libraryTitleCreationCurrent(school,review)||
                !review._fence.reserve(review._key,review._epoch)){throw _forbidden;}
            review._attempted=true;
          });
        final receipt=_parseLibraryTitlePublication(raw,review._scope);
        if(receipt.title!=text.title||receipt.author!=text.author||receipt.isbn!=text.isbn||
            receipt.state!=StaffCatalogBookState.draft||receipt._revision!=0||
            RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(receipt._id)!=receipt._id){
          review._contradiction=true;throw _invalid;
        }
        if(review.text!=text||!_libraryTitleCreationCurrent(school,review)){throw _forbidden;}
        // A locator is trusted only from this exact private native 201.
        // A lost/malformed/wrong acknowledgement never allows a title scan.
        review._receipt=receipt;
        await reader.observe(review,receipt);
        return LibraryTitleCreationOutcome.recorded;
      });
      if(result==LibraryTitleCreationOutcome.recorded&&review.text==text&&_libraryTitleCreationCurrent(school,review)&&!review._contradiction){
        review._fence.recorded(review._key,review._epoch);review._finished=true;return result;
      }
      return review._attempted?LibraryTitleCreationOutcome.uncertain:result;
    }catch(_){return review._attempted?LibraryTitleCreationOutcome.uncertain:LibraryTitleCreationOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<LibraryTitleCreationOutcome> checkLibraryTitleCreation(SchoolMembership school,ReviewedLibraryTitleCreation review,
      {required CancelToken cancel})async{
    final text=review.text,receipt=review._receipt;
    if(text==null||receipt==null||!review.mayCheck||!_libraryTitleCreationCurrent(school,review)){return LibraryTitleCreationOutcome.uncertain;}
    review._busy=true;
    try{
      final result=await _libraryTitleCreationRun(school,review._scope,review._lease,cancel,(reader)async{
        await reader.observe(review,receipt);
        return LibraryTitleCreationOutcome.observed;
      });
      if(review.text==text&&_libraryTitleCreationCurrent(school,review)&&!review._contradiction){
        review._finished=true;return result;
      }
      return LibraryTitleCreationOutcome.uncertain;
    }catch(_){return LibraryTitleCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _LibraryTitleCreationReader {
  _LibraryTitleCreationReader(this.directory,this.school,this.scope,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _StaffCatalogScope scope;
  final AccessLease lease;
  final CancelToken request;
  String get path=>directory._staffBooksPath(school);
  void current(){
    directory._assertStaffCatalogScope(school,scope,request);
    if(!directory._session.isCurrentBearer(lease)||!school.permissions.contains(_libraryTitleManage)){throw _forbidden;}
    _comparisonId(school.id);
  }
  Future<void> live()async{
    current();
    try{if((await directory._session.access()).token!=lease.token){throw _signedOut;}}
    on NoWorkspaceSession{throw _signedOut;}
    current();
  }
  Future<void> membership()async{
    await live();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final ids=rows.map((row)=>_comparisonId(row.id)).toSet(),exact=rows.where((row)=>row.id==school.id);
    if(ids.length!=rows.length||exact.length!=1||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName||!exact.single.permissions.contains(_libraryTitleManage)){throw _forbidden;}
  }
  Future<void> prove()async{
    await membership();
    // Existing capability returns only the current library module availability.
    // It is not a staff permission check; exact manager proof surrounds it.
    final wire=_StaffCategoryWire(await read('/api/v1/schools/${school.id}/my-library/capability'));
    final cap=wire._object(1,(key)=>key=='enabled'?wire._boolean():throw _invalid);wire._end();
    if(cap['enabled']!=true){throw _forbidden;}
    await membership();
    await live();
  }
  Future<void> observe(ReviewedLibraryTitleCreation review,StaffCatalogBook receipt)async{
    await prove();
    final current=_parseLibraryTitlePublication(await read('$path/${receipt._id}'),scope);
    await prove();
    if(!current._sameRecord(receipt)){review._contradiction=true;throw _invalid;}
    // Counts are validated and discarded by the strict point parser. No
    // matching copy counts or physical availability are claimed.
    await live();
  }
  Future<String> read(String url,{Map<String,Object?>? body,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await live();
      if(body!=null){
        if(beforeSend==null){throw _invalid;}
        beforeSend();
      }
      final response=await directory._dio.request<ResponseBody>(url,data:body,cancelToken:request,options:Options(
        method:body==null?'GET':'POST',responseType:ResponseType.stream,followRedirects:false,
        receiveDataWhenStatusError:false,validateStatus:(code)=>code==(body==null?200:201),
        contentType:body==null?null:Headers.jsonContentType,
        headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'},
      ));
      remaining=response.data;await live();
      final received=remaining,envelope=_libraryTitleEnvelope(response.headers);
      if(received==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:_libraryTitleWireLimit,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      await live();return raw;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
}
