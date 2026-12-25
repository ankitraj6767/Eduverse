part of 'school_directory.dart';

enum StaffSurveyCreationOutcome {notSent,uncertain,recorded,observed}

final class StaffSurveyCreationProposal{
  const StaffSurveyCreationProposal._(this.title,this.questions);
  final String title;
  final List<StaffSurveyQuestion> questions;
  static StaffSurveyCreationProposal? prepare(
      String title,List<({String prompt,List<String> choices})> questions){
    if(questions.isEmpty||questions.length>8||
        questions.any((q)=>q.choices.length<2||q.choices.length>5)) {
      return null;
    }
    try{
      String normalized(String value,int max){
        // Existing author validation on submitted text, then Java strip
        // normalization shared with the native creation contracts.
        _surveyAuthorInput(value,max);
        final clean=_classCreationCanonical(value,max);
        if(clean==null)throw _invalid;
        return _surveyAuthorInput(clean,max);
      }
      final content=[
        for(final q in questions)StaffSurveyQuestion._parse({
          'prompt':normalized(q.prompt,200),
          'choices':[for(final value in q.choices)normalized(value,80)],
        }),
      ];
      return StaffSurveyCreationProposal._(normalized(title,120),List.unmodifiable(content));
    }catch(_){return null;}
  }
}

final class ReviewedStaffSurveyCreation{
  ReviewedStaffSurveyCreation._(this._directory,this._school,this._scope,this._lease,this._proposal);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _SurveyScope _scope;
  final AccessLease _lease;
  StaffSurveyCreationProposal? _proposal;
  String? _knownId;
  bool _attempted=false,_busy=false,_contradictory=false,_finished=false;
  void Function()? _unregister;
  StaffSurveyCreationProposal? get proposal=>_proposal;
  String get guidance=>_proposal==null?'':_publicationGuidance;
  String get privacyNotice=>_proposal==null?'':_publicationNotice;
  bool get mayCheck=>_proposal!=null&&_knownId!=null&&_attempted&&!_busy&&!_contradictory&&!_finished;
  void forget(){
    _unregister?.call();_unregister=null;
    _proposal=null;_knownId=null;
  }
}

final class _StaffSurveyCreationFence{
  _StaffSurveyCreationFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  // This is an ephemeral local duplicate-attempt fence, not native uniqueness.
  int key(SchoolMembership school,StaffSurveyCreationProposal p)=>Object.hash(
    salt,school.id,p.title,Object.hashAll(p.questions.map((q)=>Object.hash(q.prompt,Object.hashAll(q.choices)))));
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _staffSurveyCreationFences=Expando<_StaffSurveyCreationFence>();
bool _surveyCreatedUuid(String id)=>RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(id)==id;

extension ReviewedStaffSurveyCreationDirectory on SchoolDirectory{
  bool canReviewStaffSurveyCreation(SchoolMembership school)=>school.canEditStaffSurveyDrafts&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  _StaffSurveyCreationFence _staffSurveyCreationFence(){
    var fence=_staffSurveyCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_StaffSurveyCreationFence(_session.generation);
      _staffSurveyCreationFences[this]=fence;
    }
    return fence;
  }
  bool _staffSurveyCreationCurrent(SchoolMembership school,ReviewedStaffSurveyCreation review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._proposal!=null&&
    canReviewStaffSurveyCreation(school)&&review._scope==_surveyScope(school)&&
    _session.isCurrentBearer(review._lease);

  Future<ReviewedStaffSurveyCreation> reviewStaffSurveyCreation(SchoolMembership school,
      StaffSurveyCreationProposal proposal,{required CancelToken cancel})async{
    if(!canReviewStaffSurveyCreation(school))throw _forbidden;
    _comparisonId(school.id);
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final scope=_surveyScope(school),fence=_staffSurveyCreationFence(),key=fence.key(school,proposal);
    if(!fence.available(key))throw _forbidden;
    final reader=_StaffSurveyCreationReader(this,school,scope,lease,cancel);
    await reader.prove();
    final review=ReviewedStaffSurveyCreation._(this,school,scope,lease,proposal);
    try{
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      if(cancel.isCancelled||!_staffSurveyCreationCurrent(school,review)||
          !identical(fence,_staffSurveyCreationFence())||!fence.available(key)){
        review.forget();throw _forbidden;
      }
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool canConfirmStaffSurveyCreation(SchoolMembership school,ReviewedStaffSurveyCreation review){
    final p=review._proposal;
    return p!=null&&!review._attempted&&!review._busy&&!review._finished&&
      _staffSurveyCreationCurrent(school,review)&&
      _staffSurveyCreationFence().available(_staffSurveyCreationFence().key(school,p));
  }
  Future<StaffSurveyCreationOutcome> confirmStaffSurveyCreation(SchoolMembership school,
      ReviewedStaffSurveyCreation review,{required bool confirmed,required CancelToken cancel})async{
    final p=review._proposal;
    if(!confirmed||p==null||!canConfirmStaffSurveyCreation(school,review))return StaffSurveyCreationOutcome.notSent;
    final fence=_staffSurveyCreationFence(),key=fence.key(school,p);
    var sent=false;
    review._busy=true;
    try{
      final reader=_StaffSurveyCreationReader(this,school,review._scope,review._lease,cancel);
      void live(){
        reader.current();
        if(!_staffSurveyCreationCurrent(school,review)||!identical(p,review._proposal)||
            !identical(fence,_staffSurveyCreationFence())) {
          throw _forbidden;
        }
      }
      await reader.prove();live();
      final raw=await reader.read(reader.root,1024,data:{
        'title':p.title,
        'questions':[for(final q in p.questions){'prompt':q.prompt,'choices':q.choices}],
      },beforeSend:(){
        live();
        if(review._attempted||!fence.claim(key))throw _forbidden;
        review._attempted=true;sent=true;
      });
      live();
      final wire=_StaffCategoryWire(raw);
      final receipt=wire._object(3,(field)=>switch(field){
        'id'||'state'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
      });
      wire._end();
      final id=_comparisonId(receipt['id']);
      if(!_surveyCreatedUuid(id)||receipt['state']!='DRAFT'||receipt['revision']!=0){
        review._contradictory=true;throw _invalid;
      }
      // A locator is usable only after a complete private201 and fresh proof.
      await reader.prove();live();
      review._knownId=id;
      await reader.observe(review,p);live();
      review._finished=true;return StaffSurveyCreationOutcome.recorded;
    }catch(_){return sent?StaffSurveyCreationOutcome.uncertain:StaffSurveyCreationOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<StaffSurveyCreationOutcome> checkStaffSurveyCreation(SchoolMembership school,
      ReviewedStaffSurveyCreation review,{required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!review.mayCheck||!_staffSurveyCreationCurrent(school,review))return StaffSurveyCreationOutcome.uncertain;
    review._busy=true;
    try{
      final reader=_StaffSurveyCreationReader(this,school,review._scope,review._lease,cancel);
      await reader.observe(review,p);reader.current();
      if(!_staffSurveyCreationCurrent(school,review)||!identical(p,review._proposal)||
          review._contradictory) {
        throw _forbidden;
      }
      review._finished=true;return StaffSurveyCreationOutcome.observed;
    }catch(_){return StaffSurveyCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _StaffSurveyCreationReader{
  _StaffSurveyCreationReader(this.directory,this.school,this.scope,this.lease,this.cancel);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _SurveyScope scope;
  final AccessLease lease;
  final CancelToken cancel;
  String get root=>'/api/v1/schools/${_comparisonId(school.id)}/staff-surveys';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!directory.canReviewStaffSurveyCreation(school)||scope!=directory._surveyScope(school))throw _forbidden;
  }
  Future<void> membership()async{
    current();
    final members=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canEditStaffSurveyDrafts||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName) {
      throw _forbidden;
    }
  }
  Future<void> prove()async{
    await membership();
    final wire=_StaffCategoryWire(await read('$root/capabilities',4096));
    final fields=wire._object(5,(key)=>switch(key){
      'canManage'||'canRespond'||'canReadResults'=>wire._boolean(),
      'privacyNotice'||'authorGuidance'=>wire._string(),_=>throw _invalid,
    });
    wire._end();
    if(fields['canManage']!=true||fields['privacyNotice']!=_publicationNotice||
        fields['authorGuidance']!=_publicationGuidance) {
      throw _forbidden;
    }
    await membership();current();
  }
  Future<String> read(String path,int bound,{Map<String,Object?>? data,void Function()? beforeSend})=>
    _withStaffFollowupTransport(cancel,(transport)async{
    ResponseBody? remaining;
    void live(){
      current();
      if(transport.isCancelled)throw _signedOut;
    }
    try{
      live();
      final creating=data!=null;
      if(creating){
        if(path!=root||beforeSend==null)throw _invalid;
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:transport,
        options:Options(method:creating?'POST':'GET',contentType:creating?Headers.jsonContentType:null,
          responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==(creating?201:200),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;live();
      final body=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
      if(reply.statusCode!=(creating?201:200)||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:live,abort:transport.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      live();return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){
        // An untrusted, unread body can stall subscription cancellation.
        // Abort only this owned transport immediately, without delaying
        // the failure or cancelling the caller's next exact read.
        if(!transport.isCancelled)transport.cancel();
        unawaited(_detachRejectedSurveyCreationBody(body));
      }
    }
  });
  Future<void> observe(ReviewedStaffSurveyCreation review,StaffSurveyCreationProposal p)async{
    final id=review._knownId;
    if(id==null||!_surveyCreatedUuid(id)||review._contradictory||!identical(review._proposal,p))throw _forbidden;
    await prove();
    final wire=_StaffCategoryWire(await read('$root/$id',64*1024));
    final fields=wire._object(5,(key)=>key=='questions'?wire._surveyAuthorQuestions():wire._surveyAuthorRowField(key));
    wire._end();
    final found=_surveyAuthorEntry(scope,fields),questions=fields['questions']! as List<StaffSurveyQuestion>;
    await prove();current();
    if(review._knownId!=id||!identical(review._proposal,p))throw _forbidden;
    if(_comparisonId(found._id)!=id||found._state!='DRAFT'||found.revision!=0||
        !_sameSurveyDraftContent(found.title,questions,p.title,p.questions)){
      review._contradictory=true;throw _invalid;
    }
  }
}

Future<void> _detachRejectedSurveyCreationBody(ResponseBody body)async{
  try{
    final subscription=body.stream.listen((_) {},onError:(Object _) {});
    await subscription.cancel();
  }catch(_){
    // Upstream abort has already been requested.
  }
}
