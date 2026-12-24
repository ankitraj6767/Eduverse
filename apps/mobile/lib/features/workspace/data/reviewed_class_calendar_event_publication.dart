part of 'school_directory.dart';

// Existing ordinary class EVENT draft publication only. Returned drafts,
// school-wide events, closures, cancellation and reviewed replacements stay
// separate, with no new transition or registration policy.
enum ClassCalendarEventPublicationOutcome {notSent,uncertain,recorded,observed}

final class ReviewedClassCalendarEventPublication {
  ReviewedClassCalendarEventPublication._(this._directory,this._school,this._scope,this._lease,
    this._fence,this._key,this._epoch,this._basis);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final _SchoolCalendarScope _scope;
  final AccessLease _lease;
  final _CalendarReplacementFence _fence;
  final int _key;
  final Object _epoch;
  _StaffCalendarEventBasis? _basis;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false,_acknowledged=false;
  StaffCalendarEventObservation? get event=>_basis==null?null:StaffCalendarEventObservation._(_basis!);
  bool get mayCheck=>_basis!=null&&_attempted&&!_busy&&!_finished&&!_contradiction;
  void forget(){_unregister?.call();_unregister=null;_basis=null;}
}

_CalendarDraftReplacementSelection? _classEventPublicationFenceSelection(_StaffCalendarEventSelection selected){
  final row=selected.basis,cls=row.cls,label=row.classLabel,section=row.section;
  if(cls==null||label==null||section==null||row.kind!=PublishedCalendarKind.event||
      row.state!=StaffCalendarRegisterState.draft||row.revision!=0){return null;}
  // Use precisely the existing reviewed replacement key (opaque school and
  // event identity). A competing replacement cannot escape its pending fence
  // by switching to ordinary publication or vice versa.
  return _CalendarDraftReplacementSelection(selected.scope,row.id,row.year,cls,row.title,
    row.yearLabel,label,section,(_schoolDatePath(row.starts),_schoolDatePath(row.ends)));
}

bool _matchesClassEventPublication(_StaffCalendarEventBasis a,_StaffCalendarEventBasis b)=>
    a.id==b.id&&a.year==b.year&&a.cls==b.cls&&a.title==b.title&&a.kind==b.kind&&
    a.starts==b.starts&&a.ends==b.ends&&a.yearLabel==b.yearLabel&&a.classLabel==b.classLabel&&a.section==b.section&&
    b.state==StaffCalendarRegisterState.published&&b.revision==a.revision+1;

extension ReviewedClassCalendarEventPublicationDirectory on SchoolDirectory {
  bool canReviewClassCalendarEventPublication(SchoolMembership school,StaffCalendarRegisterItem item){
    final selected=item._point;
    if(selected==null||!school.permissions.contains('calendar.manage')||
        !canCheckStaffCalendarEvent(school,item)){return false;}
    final replacement=_classEventPublicationFenceSelection(selected);
    if(replacement==null){return false;}
    final fence=_calendarReplacementFence(),key=fence.key(replacement);
    return !fence.pending.containsKey(key)&&(fence.epochs.containsKey(key)||fence.epochs.length<2048);
  }
  Future<T> _classEventPublicationRun<T>(SchoolMembership school,_SchoolCalendarScope scope,AccessLease lease,
      CancelToken cancel,Future<T> Function(_ClassCalendarEventPublicationReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_ClassCalendarEventPublicationReader(this,school,scope,lease,request);
      await reader.live();
      try{
        final result=await use(reader);
        await reader.live();
        return result;
      }on FormatException{throw _invalid;}
    });
  bool _classEventPublicationCurrent(SchoolMembership school,ReviewedClassCalendarEventPublication review)=>
    identical(review._directory,this)&&identical(review._school,school)&&
    school.permissions.contains('calendar.manage')&&review._scope==_calendarScope(school,review._scope.$5)&&
    _session.isCurrentBearer(review._lease)&&identical(review._fence,_calendarReplacementFence())&&review._basis!=null;

  bool canConfirmClassCalendarEventPublication(SchoolMembership school,ReviewedClassCalendarEventPublication review)=>
    _classEventPublicationCurrent(school,review)&&!review._attempted&&!review._busy&&!review._finished&&!review._contradiction&&
    !review._fence.pending.containsKey(review._key)&&identical(review._fence.epoch(review._key),review._epoch);

  Future<ReviewedClassCalendarEventPublication> reviewClassCalendarEventPublication(SchoolMembership school,
      StaffCalendarRegisterItem item,{required CancelToken cancel})async{
    final selected=item._point,replacement= item._point==null?null:_classEventPublicationFenceSelection(item._point);
    if(selected==null||replacement==null||!canReviewClassCalendarEventPublication(school,item)){throw _forbidden;}
    final fence=_calendarReplacementFence(),key=fence.key(replacement),epoch=fence.epoch(key);
    if(epoch==null||fence.pending.containsKey(key)){throw _forbidden;}
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _classEventPublicationRun(school,selected.scope,lease,cancel,(reader)async{
      final fresh=await reader.point(selected.basis.id);
      if(fresh!=selected.basis||!identical(fence,_calendarReplacementFence())||
          !identical(fence.epoch(key),epoch)||fence.pending.containsKey(key)){throw _forbidden;}
      return ReviewedClassCalendarEventPublication._(this,school,selected.scope,lease,fence,key,epoch,fresh);
    });
    try{
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      if(!canConfirmClassCalendarEventPublication(school,review)){review.forget();throw _forbidden;}
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }

  bool _observeClassEventPublication(ReviewedClassCalendarEventPublication review,_StaffCalendarEventBasis basis,
      _StaffCalendarEventBasis observed){
    final match=_matchesClassEventPublication(basis,observed);
    if(!match&&(observed!=basis||review._acknowledged)){review._contradiction=true;}
    return match&&!review._contradiction&&review._basis==basis;
  }

  Future<ClassCalendarEventPublicationOutcome> confirmClassCalendarEventPublication(SchoolMembership school,
      ReviewedClassCalendarEventPublication review,{required bool confirmed,required CancelToken cancel})async{
    final basis=review._basis;
    if(!confirmed||basis==null||!canConfirmClassCalendarEventPublication(school,review)){return ClassCalendarEventPublicationOutcome.notSent;}
    review._busy=true;
    Object? owner;
    try{
      final result=await _classEventPublicationRun(school,review._scope,review._lease,cancel,(reader)async{
        final fresh=await reader.point(basis.id);
        if(fresh!=basis||review._basis!=basis||!_classEventPublicationCurrent(school,review)){
          return ClassCalendarEventPublicationOutcome.notSent;
        }
        final raw=await reader.read('${reader.path}/${basis.id}/state',
          body:{'state':'PUBLISHED','expectedRevision':basis.revision},beforeSend:(){
            reader.current();
            if(review._attempted||review._basis!=basis||!_classEventPublicationCurrent(school,review)){throw _forbidden;}
            owner=review._fence.claim(review._key,review._epoch);
            if(owner==null){throw _forbidden;}
            review._attempted=true;
          });
        final receipt=_staffCalendarPointWire(raw);
        if(!_matchesClassEventPublication(basis,receipt)){review._contradiction=true;throw _invalid;}
        review._acknowledged=true;
        if(!_observeClassEventPublication(review,basis,await reader.point(basis.id))){throw _invalid;}
        return ClassCalendarEventPublicationOutcome.recorded;
      });
      if(result==ClassCalendarEventPublicationOutcome.recorded&&review._basis==basis&&
          _classEventPublicationCurrent(school,review)&&!review._contradiction&&owner!=null){
        review._fence.finish(review._key,owner!);review._finished=true;return result;
      }
      return review._attempted?ClassCalendarEventPublicationOutcome.uncertain:result;
    }catch(_){return review._attempted?ClassCalendarEventPublicationOutcome.uncertain:ClassCalendarEventPublicationOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<ClassCalendarEventPublicationOutcome> checkClassCalendarEventPublication(SchoolMembership school,
      ReviewedClassCalendarEventPublication review,{required CancelToken cancel})async{
    final basis=review._basis;
    if(basis==null||!review.mayCheck||!_classEventPublicationCurrent(school,review)){return ClassCalendarEventPublicationOutcome.uncertain;}
    review._busy=true;
    try{
      final result=await _classEventPublicationRun(school,review._scope,review._lease,cancel,(reader)async{
        if(!_observeClassEventPublication(review,basis,await reader.point(basis.id))){throw _invalid;}
        return ClassCalendarEventPublicationOutcome.observed;
      });
      if(review._basis==basis&&_classEventPublicationCurrent(school,review)&&!review._contradiction){
        review._finished=true;return result;
      }
      return ClassCalendarEventPublicationOutcome.uncertain;
    }catch(_){return ClassCalendarEventPublicationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _ClassCalendarEventPublicationReader{
  _ClassCalendarEventPublicationReader(this.directory,this.school,this.scope,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _SchoolCalendarScope scope;
  final AccessLease lease;
  final CancelToken request;
  String get path=>'/api/v1/schools/${school.id}/calendar-events';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !school.permissions.contains('calendar.manage')||scope!=directory._calendarScope(school,scope.$5)){
      throw _forbidden;
    }
    _comparisonId(school.id);
  }
  Future<void> live()async{
    current();
    try{if((await directory._session.access()).token!=lease.token){throw _signedOut;}}
    on NoWorkspaceSession{throw _signedOut;}
    current();
  }
  Future<void> prove()async{
    await live();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=rows.where((row)=>row.id==school.id);
    if(rows.map((row)=>_comparisonId(row.id)).toSet().length!=rows.length||exact.length!=1||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.permissions.contains('calendar.manage')){throw _forbidden;}
  }
  Future<_StaffCalendarEventBasis> point(String id)async{
    await prove();
    // Actual native exact point checks calendar module and read/manage; the
    // separate current literal manage proof surrounds the full private read.
    final row=_staffCalendarPointWire(await read('$path/${_comparisonId(id)}'));
    await prove();await live();return row;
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
        method:body==null?'GET':'PUT',responseType:ResponseType.stream,followRedirects:false,
        receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
        contentType:body==null?null:Headers.jsonContentType,
        headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'},
      ));
      remaining=response.data;await live();
      final received=remaining,envelope=_classCreationEnvelope(response.headers,4096);
      if(received==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:4096,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      await live();return raw;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
}
