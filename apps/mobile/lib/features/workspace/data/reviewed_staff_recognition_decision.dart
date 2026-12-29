part of 'school_directory.dart';

enum RecognitionReviewOutcome { notSent, uncertain, recorded, observed }
enum RecognitionReviewChoice{
  approve('APPROVED',StaffHonourState.approved),decline('DECLINED',StaffHonourState.declined);
  const RecognitionReviewChoice(this._wire,this._state);
  final String _wire;
  final StaffHonourState _state;
  String get label=>_state.label;
}
final _recognitionDecisionFences=Expando<_ReportTemplateVersionFence>();

final class ReviewedRecognitionDecision{
  ReviewedRecognitionDecision._(this._directory,this._school,this._selected,this._lease,this._fence);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  StaffRecognitionRecord? _selected;
  AccessLease? _lease;
  final _ReportTemplateVersionFence _fence;
  RecognitionReviewChoice? _choice;
  bool _receipt=false;
  int? _claim;
  void Function()? _cleanup,_detachLifetime;
  CancelToken? _operation;
  bool _busy=false,_attempted=false,_finished=false,_contradiction=false;

  bool get _current{
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _school!=null&&_selected!=null;
  }
  StaffRecognitionRecord? get record=>_current?_selected:null;
  RecognitionReviewChoice? get choice=>_current?_choice:null;
  bool get mayCheck=>_current&&_attempted&&!_busy&&!_finished&&!_contradiction;
  void forget(){
    _cleanup?.call();_cleanup=null;_detachLifetime?.call();_detachLifetime=null;
    _school=null;_selected=null;_lease=null;_choice=null;_receipt=false;_claim=null;
    _operation?.cancel();_operation=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!_current||caller.isCancelled||_operation!=null)throw _forbidden;
    final operation=_operation=CancelToken();
    CancelToken? forward=operation;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([run(operation),operation.whenCancel.then<T>((_)=>throw _signedOut)])
        .timeout(const Duration(seconds:30),onTimeout:(){operation.cancel();throw _unavailable;});
    }finally{forward=null;if(identical(_operation,operation)){_operation=null;}}
  }
}

extension RecognitionDecisionDirectory on SchoolDirectory{
  _ReportTemplateVersionFence _recognitionDecisionFence(){
    var fence=_recognitionDecisionFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);_recognitionDecisionFences[this]=fence;
    }
    return fence;
  }
  bool canOpenRecognitionReview(SchoolMembership school,StaffRecognitionRecord selected)=>
    school.canReadStaffRecognition&&school.permissions.contains('recognition.review')&&
    selected.state==StaffHonourState.draft&&selected._student._scope==_staffHonourScope(school)&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _recognitionCurrent(SchoolMembership school,ReviewedRecognitionDecision review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._current&&
    canOpenRecognitionReview(school,review._selected!)&&identical(review._fence,_recognitionDecisionFence());
  Future<ReviewedRecognitionDecision> openRecognitionReview(SchoolMembership school,
    StaffRecognitionRecord selected,AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canOpenRecognitionReview(school,selected))throw _forbidden;
    final review=ReviewedRecognitionDecision._(this,school,selected,lease,_recognitionDecisionFence());
    try{
      review._cleanup=_session.registerAccessCleanup(lease,review.forget);
      ReviewedRecognitionDecision? owner=review;
      review._detachLifetime=()=>owner=null;
      unawaited(cancel.whenCancel.then<void>((_)=>owner?.forget()));
      final claim=Object.hash(review._fence.salt,school.id,selected._student._id,selected._recordId,0);
      if(!review._fence.available(claim))throw _forbidden;
      await review._run(cancel,(request)=>_RecognitionReviewReader(this,school,selected,lease,request).draft());
      if(cancel.isCancelled||!_recognitionCurrent(school,review)||!review._fence.available(claim))throw _signedOut;
      review._claim=claim;return review;
    }catch(_){review.forget();rethrow;}
  }
  Future<void> prepareRecognitionReview(SchoolMembership school,ReviewedRecognitionDecision review,
    RecognitionReviewChoice choice,{required CancelToken cancel})async{
    final selected=review._selected,lease=review._lease,claim=review._claim;
    if(selected==null||lease==null||claim==null||review._choice!=null||review._busy||review._attempted||
      cancel.isCancelled||!_recognitionCurrent(school,review)||!review._fence.available(claim)){
      throw _forbidden;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)=>_RecognitionReviewReader(this,school,selected,lease,request).draft());
      if(cancel.isCancelled||!_recognitionCurrent(school,review)||!review._fence.available(claim))throw _forbidden;
      review._choice=choice;
    }on DirectoryFailure catch(error){
      if(_recognitionDecisionAuthorityDenied(error)){review.forget();}
      rethrow;
    }finally{review._busy=false;}
  }
  bool canConfirmRecognitionReview(SchoolMembership school,ReviewedRecognitionDecision review)=>
    _recognitionCurrent(school,review)&&review._choice!=null&&review._claim!=null&&
    !review._busy&&!review._attempted&&!review._finished&&!review._contradiction&&review._fence.available(review._claim!);
  Future<void> _observeRecognitionDecision(SchoolMembership school,ReviewedRecognitionDecision review,_RecognitionReviewReader reader)async{
    final selected=review._selected,choice=review._choice;
    if(selected==null||choice==null||review._contradiction||!_recognitionCurrent(school,review))throw _forbidden;
    await reader.prove();
    final item=await reader.point();
    if(!item._sameRecordedSource(selected)||item.firstReleasedOn!=null){
      review._contradiction=true;throw _invalid;
    }
    if(item.state!=choice._state){
      if(review._receipt||item.state!=StaffHonourState.draft){review._contradiction=true;}
      throw _invalid;
    }
    await reader.prove();
    if(!_recognitionCurrent(school,review))throw _forbidden;
  }
  Future<RecognitionReviewOutcome> confirmRecognitionReview(SchoolMembership school,
    ReviewedRecognitionDecision review,{required bool confirmed,required CancelToken cancel})async{
    final selected=review._selected,lease=review._lease,choice=review._choice,claim=review._claim;
    if(!confirmed||cancel.isCancelled||selected==null||lease==null||choice==null||claim==null||
      !canConfirmRecognitionReview(school,review)){
      return RecognitionReviewOutcome.notSent;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)async{
        final reader=_RecognitionReviewReader(this,school,selected,lease,request);
        await reader.draft();
        final raw=await reader.read('${reader.base}/state',body:{'state':choice._wire,'expectedRevision':0},
          beforeSend:(){
            if(!_recognitionCurrent(school,review)||review._attempted||!review._fence.claim(claim))throw _forbidden;
            review._attempted=true;
          });
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(3,(key)=>switch(key){
          'id'||'state'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();
        if(_id(row)!=selected._recordId||row['state']!=choice._wire||row['revision']!=1){
          review._contradiction=true;throw _invalid;
        }
        if(!_recognitionCurrent(school,review))throw _signedOut;
        review._receipt=true;
        await _observeRecognitionDecision(school,review,reader);
      });
      if(cancel.isCancelled||!_recognitionCurrent(school,review)||review._contradiction)return RecognitionReviewOutcome.uncertain;
      review._finished=true;return RecognitionReviewOutcome.recorded;
    }on DirectoryFailure catch(error){
      if(_recognitionDecisionAuthorityDenied(error)){review.forget();}
      return review._attempted?RecognitionReviewOutcome.uncertain:RecognitionReviewOutcome.notSent;
    }catch(_){return review._attempted?RecognitionReviewOutcome.uncertain:RecognitionReviewOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<RecognitionReviewOutcome> checkRecognitionReview(SchoolMembership school,ReviewedRecognitionDecision review,
    {required CancelToken cancel})async{
    final selected=review._selected,lease=review._lease;
    if(selected==null||lease==null||cancel.isCancelled||!review.mayCheck||!_recognitionCurrent(school,review)){
      return RecognitionReviewOutcome.uncertain;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)=>_observeRecognitionDecision(school,review,
        _RecognitionReviewReader(this,school,selected,lease,request)));
      if(cancel.isCancelled||!_recognitionCurrent(school,review)||review._contradiction)return RecognitionReviewOutcome.uncertain;
      review._finished=true;return RecognitionReviewOutcome.observed;
    }on DirectoryFailure catch(error){
      if(_recognitionDecisionAuthorityDenied(error)){review.forget();}
      return RecognitionReviewOutcome.uncertain;
    }catch(_){return RecognitionReviewOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
bool _recognitionDecisionAuthorityDenied(DirectoryFailure error)=>
  error.kind==DirectoryFailureKind.forbidden||error.kind==DirectoryFailureKind.signInRequired;

final class _RecognitionReviewReader{
  _RecognitionReviewReader(this.directory,this.school,this.selected,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffRecognitionRecord selected;
  final AccessLease lease;
  final CancelToken request;
  String get root=>'/api/v1/schools/${_comparisonId(school.id)}';
  String get base=>'$root/students/${_comparisonId(selected._student._id)}/recognition/${_comparisonId(selected._recordId)}';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!directory.canOpenRecognitionReview(school,selected))throw _forbidden;
  }
  Future<void> _membership()async{
    final wire=_StaffCategoryWire(await read('/api/v1/me/schools',bound:1024*1024));
    final members=<SchoolMembership>[];
    wire._require(0x5b);
    if(!wire._take(0x5d)){
      do{
        if(members.length>=400)throw _invalid;
        final row=wire._object(4,(key)=>switch(key){
          'id'||'slug'||'displayName'=>wire._string(),
          'permissions'=>(() {
            final permissions=<String>{};
            wire._require(0x5b);
            if(!wire._take(0x5d)){
              do{if(permissions.length>=512||!permissions.add(wire._string()))throw _invalid;}
              while(wire._take(0x2c));
              wire._require(0x5d);
            }
            return permissions.toList();
          })(),_=>throw _invalid,
        });
        members.add(SchoolMembership.fromJson(row));
      }while(wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
      exact.length!=1||exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
      !exact.single.canReadStaffRecognition||!exact.single.permissions.contains('recognition.review')){
      throw _forbidden;
    }
  }
  Future<void> prove()async{
    await _membership();
    final wire=_StaffCategoryWire(await read('$root/recognition/capabilities',bound:4096));
    final caps=wire._object(6,(key)=>switch(key){
      'canRead'||'canDraft'||'canReview'||'canPublish'=>wire._boolean(),
      'schoolToday'||'titleGuidance'=>wire._string(),_=>throw _invalid,
    });
    wire._end();
    _date(caps,'schoolToday');_field(caps,'titleGuidance',1024);
    if(caps['canRead']!=true||caps['canReview']!=true)throw _forbidden;
    await _membership();
    current();
  }
  Future<StaffRecognitionRecord> point()async{
    final wire=_StaffCategoryWire(await read(base,bound:4096));
    final absent=Object();
    final row=wire._object(10,(key)=>switch(key){
      'id'||'kind'||'title'||'academicYearLabel'||'classLabel'||'section'||'recordedOn'||'state'=>wire._string(),
      'revision'=>wire._revision(),
      'releasedOn'=>(() {
        wire._space();
        if(wire._wire.startsWith('null',wire._at)){wire._at+=4;return absent;}
        return wire._string();
      })(),_=>throw _invalid,
    });
    wire._end();
    if(identical(row['releasedOn'],absent)){row['releasedOn']=null;}
    return StaffRecognitionRecord._parse(selected._student,row);
  }
  Future<void> draft()async{
    await prove();
    final item=await point();
    if(!item._sameRecordedSource(selected)||item.state!=StaffHonourState.draft||item.firstReleasedOn!=null)throw _forbidden;
    final wire=_StaffCategoryWire(await read('$base/actions',bound:4096));
    final actions=wire._object(4,(key)=>switch(key){
      'canApprove'||'canDecline'||'canRelease'||'canWithdraw'=>wire._boolean(),_=>throw _invalid,
    });
    wire._end();
    if(actions['canApprove']!=true||actions['canDecline']!=true||actions['canRelease']!=false||actions['canWithdraw']!=false)throw _forbidden;
    await _membership();current();
  }
  Future<String> read(String path,{Map<String,Object?>? body,void Function()? beforeSend,
    int bound=64*1024})async{
    ResponseBody? remaining;
    try{
      current();
      if(body!=null){
        if(path!='$base/state'||beforeSend==null)throw _invalid;
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final received=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
      if(received==null||reply.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled)request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}
