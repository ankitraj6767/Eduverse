part of 'school_directory.dart';

enum StaffSurveyPublicationOutcome {notSent,uncertain,recorded,observed}

const _publicationNotice='Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const _publicationGuidance='Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.';

final class StaffSurveyPublicationChoice {
  const StaffSurveyPublicationChoice._(this._school,this._entry,this._lease);
  final SchoolMembership _school;
  final StaffSurveyDraftListEntry _entry;
  final AccessLease _lease;
  String get title=>_entry.title;
  int get revision=>_entry.revision;
}
final class StaffSurveyPublicationPage {
  const StaffSurveyPublicationPage._(this._school,this._scope,this._lease,this.rows,this._next);
  final SchoolMembership _school;
  final _SurveyScope _scope;
  final AccessLease _lease;
  final List<StaffSurveyPublicationChoice> rows;
  final String? _next;
  bool get hasNext=>_next!=null;
}
final class StaffSurveyPublicationBasis {
  const StaffSurveyPublicationBasis._(this._choice,this._definition);
  final StaffSurveyPublicationChoice _choice;
  final StaffSurveyDraftDefinition _definition;
  String get title=>_definition.title;
  int get revision=>_definition.revision;
  List<StaffSurveyQuestion> get questions=>_definition.questions;
  String get guidance=>_publicationGuidance;
  String get privacyNotice=>_publicationNotice;
}
final class ReviewedStaffSurveyPublication {
  ReviewedStaffSurveyPublication._(this._basis);
  StaffSurveyPublicationBasis? _basis;
  bool _started=false,_sent=false,_contradiction=false;
  bool get mayCheck=>_basis!=null&&_sent&&!_contradiction;
  bool get contradictory=>_contradiction;
  void forget(){_basis=null;}
}
final class _SurveyPublicationFence {
  _SurveyPublicationFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(StaffSurveyPublicationChoice row)=>Object.hash(salt,row._school.id,row._entry._id);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _surveyPublications=Expando<_SurveyPublicationFence>();

extension ReviewedStaffSurveyPublicationDirectory on SchoolDirectory {
  bool canReviewStaffSurveyPublication(SchoolMembership school)=>school.canEditStaffSurveyDrafts&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  _SurveyPublicationFence _surveyPublicationFence(){
    var fence=_surveyPublications[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_SurveyPublicationFence(_session.generation);_surveyPublications[this]=fence;
    }
    return fence;
  }
  bool _publicationDraftAvailable(StaffSurveyPublicationChoice row){
    final fence=_surveyPublicationFence(),entry=row._entry,edits=_surveyDraftEdits[this];
    return entry._state=='DRAFT'&&entry.revision<=_surveyAuthorMaxExpectedRevision&&
      fence.available(fence.key(row))&&!(edits!=null&&edits.generation==_session.generation&&
        edits.dispatched.contains((row._school.id,entry._id,entry.revision)));
  }
  void _publicationCurrent(SchoolMembership school,_SurveyScope scope,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canReviewStaffSurveyPublication(school)||scope!=_surveyScope(school))throw _forbidden;
  }
  Future<void> _publicationLive(SchoolMembership school,_SurveyScope scope,AccessLease lease,CancelToken cancel)async{
    _publicationCurrent(school,scope,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _publicationCurrent(school,scope,lease,cancel);
  }
  Future<void> _publicationMembership(SchoolMembership school,_SurveyScope scope,AccessLease lease,CancelToken cancel)async{
    await _publicationLive(school,scope,lease,cancel);
    final members=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _publicationLive(school,scope,lease,cancel);
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canEditStaffSurveyDrafts||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<String> _publicationWire(SchoolMembership school,_SurveyScope scope,AccessLease lease,CancelToken cancel,
      String path,{Map<String,Object>? query,Map<String,Object>? data,int max=64*1024,
      void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await _publicationLive(school,scope,lease,cancel);
      beforeSend?.call();
      final response=await _dio.request<ResponseBody>(path,queryParameters:query,data:data,cancelToken:cancel,
        options:Options(method:data==null?'GET':'PUT',responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:data==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=response.data;
      await _publicationLive(school,scope,lease,cancel);
      final envelope=_classCreationEnvelope(response.headers,max),body=remaining;
      if(response.statusCode!=200||body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,
        ensureCurrent:()=>_publicationCurrent(school,scope,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await _publicationLive(school,scope,lease,cancel);
      return raw;
    }on DioException catch(error){
      await _publicationLive(school,scope,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<void> _provePublication(SchoolMembership school,_SurveyScope scope,AccessLease lease,CancelToken cancel)async{
    await _publicationMembership(school,scope,lease,cancel);
    final raw=await _publicationWire(school,scope,lease,cancel,
      '${_staffSurveyAuthorPath(school)}/capabilities',max:4096);
    final wire=_StaffCategoryWire(raw);
    final fields=wire._object(5,(key)=>switch(key){
      'canManage'||'canRespond'||'canReadResults'=>wire._boolean(),
      'privacyNotice'||'authorGuidance'=>wire._string(),_=>throw _invalid,
    });
    wire._end();
    if(fields['canManage']!=true||fields['privacyNotice']!=_publicationNotice||
        fields['authorGuidance']!=_publicationGuidance){
      throw _forbidden;
    }
    await _publicationMembership(school,scope,lease,cancel);
  }
  Future<StaffSurveyPublicationPage> staffSurveyPublicationDrafts(SchoolMembership school,
      {StaffSurveyPublicationPage? after,required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!canReviewStaffSurveyPublication(school))throw _forbidden;
      _comparisonId(school.id);
      final scope=_surveyScope(school),lease=after?._lease??await _session.access();
      if(after!=null&&(!identical(after._school,school)||after._scope!=scope||!after.hasNext))throw _forbidden;
      await _provePublication(school,scope,lease,request);
      final raw=await _publicationWire(school,scope,lease,request,_staffSurveyAuthorPath(school),
        query:{'limit':_surveyAuthorPageSize+1,'after':?after?._next},max:16384);
      final wire=_StaffCategoryWire(raw);
      var previous=after?._next;
      final rows=wire._comparisonArray(_surveyAuthorPageSize+1,(){
        final fields=wire._object(4,wire._surveyAuthorRowField);
        final id=_comparisonId(fields['id']),entry=_surveyAuthorEntry(scope,fields),prior=previous;
        if(prior!=null&&id.compareTo(prior)<=0)throw _invalid;
        previous=id;
        return StaffSurveyPublicationChoice._(school,entry,lease);
      });
      wire._end();
      await _provePublication(school,scope,lease,request);
      return StaffSurveyPublicationPage._(school,scope,lease,
        List.unmodifiable(rows.take(_surveyAuthorPageSize).where(_publicationDraftAvailable)),
        rows.length>_surveyAuthorPageSize?rows[_surveyAuthorPageSize-1]._entry._id:null);
    });
  Future<StaffSurveyDraftDefinition> _publicationExact(SchoolMembership school,StaffSurveyPublicationChoice choice,
      CancelToken request)async{
    final selected=choice._entry,scope=selected._scope,lease=choice._lease;
    if(!identical(choice._school,school))throw _forbidden;
    final id=_comparisonId(selected._id);
    await _provePublication(school,scope,lease,request);
    final raw=await _publicationWire(school,scope,lease,request,'${_staffSurveyAuthorPath(school)}/$id');
    final wire=_StaffCategoryWire(raw);
    final fields=wire._object(5,(key)=>key=='questions'?wire._surveyAuthorQuestions():wire._surveyAuthorRowField(key));
    wire._end();
    final found=_surveyAuthorEntry(scope,fields);
    if(_comparisonId(fields['id'])!=id)throw _invalid;
    final questions=fields['questions']! as List<StaffSurveyQuestion>;
    await _provePublication(school,scope,lease,request);
    return StaffSurveyDraftDefinition._(found,questions,_publicationGuidance);
  }
  Future<StaffSurveyPublicationBasis> openStaffSurveyPublication(SchoolMembership school,StaffSurveyPublicationChoice choice,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!identical(choice._school,school)||!_publicationDraftAvailable(choice))throw _forbidden;
      final found=await _publicationExact(school,choice,request);
      if(!_sameSurveyDraftEntry(found._entry,choice._entry)||!_publicationDraftAvailable(choice))throw _forbidden;
      return StaffSurveyPublicationBasis._(choice,found);
    });
  Future<void> _publicationFresh(SchoolMembership school,StaffSurveyPublicationBasis basis,CancelToken cancel)async{
    final choice=basis._choice;
    if(!identical(choice._school,school)||!_publicationDraftAvailable(choice))throw _forbidden;
    final observed=await _publicationExact(school,choice,cancel);
    if(!_sameSurveyDraftEntry(observed._entry,basis._definition._entry)||
        !_sameSurveyDraftContent(observed.title,observed.questions,basis.title,basis.questions)||
        !_publicationDraftAvailable(choice)){
      throw _forbidden;
    }
  }
  Future<ReviewedStaffSurveyPublication> reviewStaffSurveyPublication(SchoolMembership school,
      StaffSurveyPublicationBasis basis,{required CancelToken cancel})=>
    _withStaffFollowupTransport(cancel,(request)async{
      await _publicationFresh(school,basis,request);
      return ReviewedStaffSurveyPublication._(basis);
    });
  bool canConfirmStaffSurveyPublication(SchoolMembership school,ReviewedStaffSurveyPublication review){
    final b=review._basis;
    if(b==null||review._started||!identical(b._choice._school,school)||
        !canReviewStaffSurveyPublication(school)||!_session.isCurrent(b._choice._lease)||
        b._choice._entry._scope!=_surveyScope(school)){
      return false;
    }
    return _publicationDraftAvailable(b._choice);
  }
  Future<bool> _publicationObserved(SchoolMembership school,StaffSurveyPublicationBasis basis,
      ReviewedStaffSurveyPublication review,CancelToken request)async{
    final current=await _publicationExact(school,basis._choice,request);
    if(!identical(review._basis,basis))throw _forbidden;
    final unchanged=_sameSurveyDraftContent(current.title,current.questions,basis.title,basis.questions);
    final state=current._entry._state,revision=current.revision;
    final match=state=='OPEN'&&revision==basis.revision+1&&unchanged;
    // A later or contradictory exact stored version cannot later regress to
    // something that proves this operation. Keep the no-resend fence.
    if(!match&&(revision!=basis.revision||state!='DRAFT'||!unchanged)){
      review._contradiction=true;
    }
    return match&&!review._contradiction;
  }
  Future<StaffSurveyPublicationOutcome> confirmStaffSurveyPublication(SchoolMembership school,
      ReviewedStaffSurveyPublication review,{required CancelToken cancel})async{
    final b=review._basis;
    if(b==null||!canConfirmStaffSurveyPublication(school,review))return StaffSurveyPublicationOutcome.notSent;
    review._started=true;
    final choice=b._choice,entry=choice._entry,fence=_surveyPublicationFence(),key=fence.key(choice);
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _publicationFresh(school,b,request);
        final raw=await _publicationWire(school,entry._scope,choice._lease,request,
          '${_staffSurveyAuthorPath(school)}/${entry._id}/state',
          data:{'state':'OPEN','expectedRevision':entry.revision},max:1024,beforeSend:(){
            if(!identical(review._basis,b)||!identical(fence,_surveyPublicationFence())||
                !_publicationDraftAvailable(choice)||!fence.claim(key)){
              throw _forbidden;
            }
            // Claim the existing draft-editor revision fence in the same
            // synchronous dispatch step. A previously prepared edit must not
            // send after an ambiguous publication of this exact revision.
            var edits=_surveyDraftEdits[this];
            if(edits==null||edits.generation!=_session.generation){
              edits=_StaffSurveyEdits(_session.generation);
              _surveyDraftEdits[this]=edits;
            }
            if(!edits.dispatched.add((school.id,entry._id,entry.revision)))throw _forbidden;
            review._sent=true;
          });
        final wire=_StaffCategoryWire(raw);
        final fields=wire._object(3,(key)=>switch(key){
          'id'||'state'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();
        if(_comparisonId(fields['id'])!=entry._id||fields['state']!='OPEN'||fields['revision']!=entry.revision+1||
            !await _publicationObserved(school,b,review,request)||
            !identical(fence,_surveyPublicationFence())){
          throw _invalid;
        }
        return StaffSurveyPublicationOutcome.recorded;
      });
    }catch(_){return review._sent?StaffSurveyPublicationOutcome.uncertain:StaffSurveyPublicationOutcome.notSent;}
  }
  Future<StaffSurveyPublicationOutcome> checkStaffSurveyPublication(SchoolMembership school,
      ReviewedStaffSurveyPublication review,{required CancelToken cancel})async{
    final b=review._basis;
    if(b==null||!review._sent||review._contradiction||!identical(b._choice._school,school)){
      return StaffSurveyPublicationOutcome.uncertain;
    }
    final fence=_surveyPublicationFence();
    try{
      final ok=await _withStaffFollowupTransport(cancel,(request)=>_publicationObserved(school,b,review,request));
      if(!ok||!identical(fence,_surveyPublicationFence()))throw _invalid;
      return StaffSurveyPublicationOutcome.observed;
    }catch(_){return StaffSurveyPublicationOutcome.uncertain;}
  }
}
