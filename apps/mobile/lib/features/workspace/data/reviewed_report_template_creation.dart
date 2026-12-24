part of 'school_directory.dart';

enum ReportTemplateCreationOutcome {notSent,uncertain,recorded,observed}

final class ReviewedReportTemplateCreation {
  ReviewedReportTemplateCreation._(this._directory,this._school,this._lease,this._key,this._label,this._sections);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final AccessLease _lease;
  String? _key,_label,_recordedId;
  List<ReportTemplateVersionSection>? _sections;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_contradiction=false,_finished=false;
  String? get key=>_key;
  String? get label=>_label;
  List<ReportTemplateVersionSection> get sections=>_sections??const [];
  bool get mayCheck=>_key!=null&&_label!=null&&_sections!=null&&_attempted&&!_busy&&!_contradiction&&!_finished&&_recordedId!=null;
  void forget(){_unregister?.call();_unregister=null;_key=null;_label=null;_sections=null;_recordedId=null;}
}

bool _matchesReportTemplateCreation(String key,String label,List<ReportTemplateVersionSection> sections,
    _ReportTemplateVersionSnapshot row)=>
    _reportTemplateVersionNewId(row.id)&&row.key==key&&row.version==1&&row.label==label&&
    _sameReportTemplateVersionSections(row.sections,sections);

extension ReportTemplateCreationDirectory on SchoolDirectory {
  bool canReviewReportTemplateCreation(SchoolMembership school)=>
    school.canAppendReportTemplateVersion&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _reportTemplateCreationCurrent(SchoolMembership school,ReviewedReportTemplateCreation review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._key!=null&&
    canReviewReportTemplateCreation(school)&&_session.isCurrentBearer(review._lease);
  // The same bounded, salted version fence used by append. Zero is reserved
  // for the first version CAS; later explicit saved-version appends retain
  // their existing exact positive-version fence and policy.
  int _reportTemplateCreationKey(_ReportTemplateVersionFence fence,SchoolMembership school,String key)=>
    Object.hash(fence.salt,school.id,key,0);

  Future<ReviewedReportTemplateCreation> reviewReportTemplateCreation(SchoolMembership school,String key,String label,
      List<ReportTemplateVersionSection> proposed,{required CancelToken cancel})async{
    final cleanLabel=normalizeReportTemplateVersionText(label,120);
    if(!canReviewReportTemplateCreation(school)||_templateKey.stringMatch(key)!=key||
        cleanLabel==null||proposed.isEmpty||proposed.length>4){throw _forbidden;}
    final sections=<ReportTemplateVersionSection>[],kinds=<StaffReportSectionKind>{};
    for(final section in proposed){
      final heading=normalizeReportTemplateVersionText(section.heading,90);
      if(heading==null||!kinds.add(section.kind)){throw _forbidden;}
      sections.add((kind:section.kind,heading:heading));
    }
    final fence=_reportTemplateVersionFence(),claim=_reportTemplateCreationKey(fence,school,key);
    if(!fence.available(claim)){throw _forbidden;}
    final AccessLease lease;
    try{lease=await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}
    final reader=_ReportTemplateCreationReader(this,school,lease,cancel);
    // This review proves current authority, not absence of a key. Only the
    // native atomic expectedVersion:0 check decides whether it is unused.
    await reader.prove();
    final review=ReviewedReportTemplateCreation._(this,school,lease,key,cleanLabel,List.unmodifiable(sections));
    try{
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      if(!_reportTemplateCreationCurrent(school,review)||!identical(fence,_reportTemplateVersionFence())||
          !fence.available(claim)){review.forget();throw _forbidden;}
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }

  bool canConfirmReportTemplateCreation(SchoolMembership school,ReviewedReportTemplateCreation review){
    final key=review._key,fence=_reportTemplateVersionFence();
    return key!=null&&review._label!=null&&review._sections!=null&&!review._attempted&&!review._busy&&!review._finished&&
      _reportTemplateCreationCurrent(school,review)&&fence.available(_reportTemplateCreationKey(fence,school,key));
  }

  Future<ReportTemplateCreationOutcome> confirmReportTemplateCreation(SchoolMembership school,
      ReviewedReportTemplateCreation review,{required bool confirmed,required CancelToken cancel})async{
    final key=review._key,label=review._label,sections=review._sections;
    if(!confirmed||key==null||label==null||sections==null||!canConfirmReportTemplateCreation(school,review)){
      return ReportTemplateCreationOutcome.notSent;
    }
    final fence=_reportTemplateVersionFence(),claim=_reportTemplateCreationKey(fence,school,key);
    var sent=false;
    review._busy=true;
    try{
      final reader=_ReportTemplateCreationReader(this,school,review._lease,cancel);
      void live(){
        reader.current();
        if(!_reportTemplateCreationCurrent(school,review)||review._key!=key||review._label!=label||
            !identical(review._sections,sections)||!identical(fence,_reportTemplateVersionFence())){throw _forbidden;}
      }
      await reader.prove();live();
      final raw=await reader.read(reader.base,creating:true,data:{
        'key':key,'label':label,'expectedVersion':0,
        'sections':[for(final section in sections){'kind':_templateSectionName(section.kind),'heading':section.heading}],
      },beforeSend:(){
        live();
        if(review._attempted||!fence.claim(claim)){throw _forbidden;}
        review._attempted=true;sent=true;
      });
      live();
      final receipt=_reportTemplateVersionWire(raw);
      if(!_matchesReportTemplateCreation(key,label,sections,receipt)){
        review._contradiction=true;throw _invalid;
      }
      await reader.prove();live();
      review._recordedId=receipt.id;
      await _observeReportTemplateCreation(reader,review,key,label,sections);live();
      review._finished=true;return ReportTemplateCreationOutcome.recorded;
    }catch(_){return sent?ReportTemplateCreationOutcome.uncertain:ReportTemplateCreationOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<ReportTemplateCreationOutcome> checkReportTemplateCreation(SchoolMembership school,
      ReviewedReportTemplateCreation review,{required CancelToken cancel})async{
    final key=review._key,label=review._label,sections=review._sections;
    if(key==null||label==null||sections==null||!review.mayCheck||!_reportTemplateCreationCurrent(school,review)){
      return ReportTemplateCreationOutcome.uncertain;
    }
    review._busy=true;
    try{
      final reader=_ReportTemplateCreationReader(this,school,review._lease,cancel);
      await _observeReportTemplateCreation(reader,review,key,label,sections);
      reader.current();
      if(!_reportTemplateCreationCurrent(school,review)||review._key!=key||review._label!=label||
          !identical(review._sections,sections)||review._contradiction){throw _forbidden;}
      review._finished=true;return ReportTemplateCreationOutcome.observed;
    }catch(_){return ReportTemplateCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
Future<void> _observeReportTemplateCreation(_ReportTemplateCreationReader reader,ReviewedReportTemplateCreation review,
    String key,String label,List<ReportTemplateVersionSection> sections)async{
  final id=review._recordedId;
  if(id==null||review._contradiction||!_reportTemplateVersionNewId(id)||review._key!=key){throw _forbidden;}
  final row=await reader.point(id);reader.current();
  if(review._recordedId!=id||review._key!=key||review._label!=label||!identical(review._sections,sections)){throw _forbidden;}
  if(row.id!=id||!_matchesReportTemplateCreation(key,label,sections,row)){
    review._contradiction=true;throw _invalid;
  }
}

final class _ReportTemplateCreationReader{
  _ReportTemplateCreationReader(this.directory,this.school,this.lease,this.cancel);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
  final CancelToken cancel;
  String get base=>'/api/v1/schools/${_comparisonId(school.id)}/report-card-templates';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(lease)){throw _signedOut;}
    if(!directory.canReviewReportTemplateCreation(school)){throw _forbidden;}
    _comparisonId(school.id);
  }
  Future<void> prove()async{
    current();
    final members=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canAppendReportTemplateVersion||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){throw _forbidden;}
  }
  Future<String> read(String path,{bool creating=false,Map<String,Object?>? data,void Function()? beforeSend})async{
    ResponseBody? remaining;
    const bound=_templateWireMax;
    try{
      current();
      if(creating){
        if(path!=base||beforeSend==null||data==null){throw _invalid;}
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:cancel,
        options:Options(method:creating?'POST':'GET',contentType:creating?Headers.jsonContentType:null,
          responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==(creating?201:200),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final body=remaining,envelope=_assignedCourseDraftEnvelope(reply.headers,bound);
      if(body==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:current,abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      current();return raw;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<_ReportTemplateVersionSnapshot> point(String id)async{
    await prove();
    final _ReportTemplateVersionSnapshot row;
    try{row=_reportTemplateVersionWire(await read('$base/${_comparisonId(id)}'));}
    on FormatException{throw _invalid;}
    await prove();current();
    return row;
  }
}
