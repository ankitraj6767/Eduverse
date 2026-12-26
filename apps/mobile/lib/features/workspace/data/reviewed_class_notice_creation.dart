part of 'school_directory.dart';

enum ClassNoticeCreationOutcome { notSent, uncertain, recorded, observed }
final _classNoticeCreationFences=Expando<_ReportTemplateVersionFence>();

final class ReviewedClassNoticeCreation{
  ReviewedClassNoticeCreation._(this._directory,this._school,this._assigned,this._lease,
    this._text,this._fence,this._claim);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AssignedClass? _assigned;
  AccessLease? _lease;
  SchoolNoticeCreationText? _text;
  _SchoolNoticeCreationSnapshot? _receipt;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  void Function()? _cleanup,_detachLifetime;
  CancelToken? _operation;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false;
  bool get _current{
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _school!=null&&_assigned!=null&&_text!=null;
  }
  SchoolNoticeCreationText? get text=>_current?_text:null;
  bool get mayCheck=>_current&&_attempted&&!_busy&&!_finished&&!_contradiction&&_receipt!=null;
  void forget(){
    _cleanup?.call();_cleanup=null;_detachLifetime?.call();_detachLifetime=null;
    _school=null;_assigned=null;_lease=null;_text=null;_receipt=null;
    _operation?.cancel();_operation=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!_current||caller.isCancelled||_operation!=null)throw _forbidden;
    final request=_operation=CancelToken();
    CancelToken? forward=request;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([
        run(request),request.whenCancel.then<T>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
    }finally{
      forward=null;
      if(identical(_operation,request)){_operation=null;}
    }
  }
}

extension ReviewedClassNoticeCreationDirectory on SchoolDirectory{
  _ReportTemplateVersionFence _classNoticeCreationFence(){
    var fence=_classNoticeCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);
      _classNoticeCreationFences[this]=fence;
    }
    return fence;
  }
  bool canReviewClassNoticeCreation(SchoolMembership school,AssignedClass assigned,AccessLease lease){
    if(!_session.isCurrentBearer(lease)||!school.canPublishClassNotices)return false;
    try{_assertClassNoticeScope(school,assigned,CancelToken());return true;}
    catch(_){return false;}
  }
  bool _classNoticeCreateCurrent(SchoolMembership school,ReviewedClassNoticeCreation review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._current&&
    canReviewClassNoticeCreation(school,review._assigned!,review._lease!)&&
    identical(review._fence,_classNoticeCreationFence());
  bool canConfirmClassNoticeCreation(SchoolMembership school,ReviewedClassNoticeCreation review)=>
    _classNoticeCreateCurrent(school,review)&&!review._attempted&&!review._busy&&!review._finished&&
    !review._contradiction&&review._fence.available(review._claim);

  Future<void> verifyClassNoticeCreationAccess(SchoolMembership school,AssignedClass assigned,
    AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!canReviewClassNoticeCreation(school,assigned,lease))throw _forbidden;
    final operation=CancelToken();
    CancelToken? forward=operation;
    void Function()? release;
    try{
      release=_session.registerAccessCleanup(lease,operation.cancel);
      unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
      await Future.any<void>([
        _ClassNoticeCreationReader(this,school,assigned,lease,operation).prove(),
        operation.whenCancel.then<void>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:15),onTimeout:(){operation.cancel();throw _unavailable;});
      if(cancel.isCancelled||!canReviewClassNoticeCreation(school,assigned,lease))throw _forbidden;
    }finally{
      forward=null;release?.call();operation.cancel();
    }
  }

  Future<ReviewedClassNoticeCreation> reviewClassNoticeCreation(SchoolMembership school,AssignedClass assigned,
    AccessLease lease,String title,String body,{required CancelToken cancel})async{
    final text=reviewSchoolNoticeCreationText(title,body);
    if(text==null||cancel.isCancelled||!canReviewClassNoticeCreation(school,assigned,lease))throw _forbidden;
    final fence=_classNoticeCreationFence();
    final claim=Object.hash(fence.salt,school.id,assigned.yearId,assigned.classId,text.title,text.body);
    if(!fence.available(claim))throw _forbidden;
    final review=ReviewedClassNoticeCreation._(this,school,assigned,lease,text,fence,claim);
    try{
      review._cleanup=_session.registerAccessCleanup(lease,review.forget);
      ReviewedClassNoticeCreation? lifetime=review;
      review._detachLifetime=()=>lifetime=null;
      unawaited(cancel.whenCancel.then<void>((_)=>lifetime?.forget()));
      await review._run(cancel,(request)=>_ClassNoticeCreationReader(this,school,assigned,lease,request).prove());
      if(cancel.isCancelled||!canConfirmClassNoticeCreation(school,review))throw _forbidden;
      return review;
    }catch(_){review.forget();rethrow;}
  }

  bool _matchesClassNoticeCreation(_SchoolNoticeCreationSnapshot row,AssignedClass assigned,SchoolNoticeCreationText text)=>
    _schoolNoticeCreationUuidV4.stringMatch(row.id)==row.id&&row.title==text.title&&row.body==text.body&&
    row.year==assigned.yearId&&row.schoolClass==assigned.classId&&row.state=='DRAFT'&&
    row.revision==0&&row.publishedAt==null;

  Future<void> _observeClassNoticeCreation(SchoolMembership school,ReviewedClassNoticeCreation review,
    _ClassNoticeCreationReader reader)async{
    final receipt=review._receipt;
    if(receipt==null||review._contradiction||!_classNoticeCreateCurrent(school,review))throw _forbidden;
    await reader.prove();
    final point=_schoolNoticeCreationWire(await reader.read('${reader.base}/${receipt.id}',
      query: _classNoticeQuery(reader.assigned)));
    await reader.prove();
    if(!_classNoticeCreateCurrent(school,review)||review._receipt!=receipt)throw _signedOut;
    if(point!=receipt){review._contradiction=true;throw _invalid;}
  }

  Future<ClassNoticeCreationOutcome> confirmClassNoticeCreation(SchoolMembership school,
    ReviewedClassNoticeCreation review,{required bool confirmed,required CancelToken cancel})async{
    final assigned=review._assigned,lease=review._lease,text=review.text;
    if(!confirmed||cancel.isCancelled||assigned==null||lease==null||text==null||
        !canConfirmClassNoticeCreation(school,review)){
      return ClassNoticeCreationOutcome.notSent;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)async{
        final reader=_ClassNoticeCreationReader(this,school,assigned,lease,request);
        await reader.prove();
        final raw=await reader.read(reader.base,expected:201,
          body:{'yearId':assigned.yearId,'classId':assigned.classId,'title':text.title,'body':text.body},beforeSend:(){
            reader.current();
            if(!_classNoticeCreateCurrent(school,review)||review._attempted||
                !review._fence.claim(review._claim)){
              throw _forbidden;
            }
            review._attempted=true;
          });
        final receipt=_schoolNoticeCreationWire(raw);
        if(!_matchesClassNoticeCreation(receipt,assigned,text)){
          review._contradiction=true;throw _invalid;
        }
        if(!_classNoticeCreateCurrent(school,review))throw _signedOut;
        review._receipt=receipt;
        await _observeClassNoticeCreation(school,review,reader);
      });
      if(cancel.isCancelled||!_classNoticeCreateCurrent(school,review)||review._contradiction)return ClassNoticeCreationOutcome.uncertain;
      review._finished=true;
      return ClassNoticeCreationOutcome.recorded;
    }catch(_){return review._attempted?ClassNoticeCreationOutcome.uncertain:ClassNoticeCreationOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<ClassNoticeCreationOutcome> checkClassNoticeCreation(SchoolMembership school,
    ReviewedClassNoticeCreation review,{required CancelToken cancel})async{
    final assigned=review._assigned,lease=review._lease;
    if(assigned==null||lease==null||cancel.isCancelled||!review.mayCheck||!_classNoticeCreateCurrent(school,review)){
      return ClassNoticeCreationOutcome.uncertain;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)=>_observeClassNoticeCreation(school,review,
        _ClassNoticeCreationReader(this,school,assigned,lease,request)));
      if(cancel.isCancelled||!_classNoticeCreateCurrent(school,review)||review._contradiction)return ClassNoticeCreationOutcome.uncertain;
      review._finished=true;return ClassNoticeCreationOutcome.observed;
    }catch(_){return ClassNoticeCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _ClassNoticeCreationReader{
  _ClassNoticeCreationReader(this.directory,this.school,this.assigned,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AssignedClass assigned;
  final AccessLease lease;
  final CancelToken request;
  String get base=>'/api/v1/schools/${_comparisonId(school.id)}/announcements';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    directory._assertClassNoticeScope(school,assigned,request);
  }

  Future<void> prove()async{
    current();
    final memberWire=_StaffCategoryWire(await read('/api/v1/me/schools',bound:1024*1024));
    final members=<SchoolMembership>[];
    memberWire._require(0x5b);
    if(!memberWire._take(0x5d)){
      do{
        if(members.length>=400)throw _invalid;
        final row=memberWire._object(4,(key)=>switch(key){
          'id'||'slug'||'displayName'=>memberWire._string(),
          'permissions'=>(() {
            final permissions=<String>{};
            memberWire._require(0x5b);
            if(!memberWire._take(0x5d)){
              do{
                if(permissions.length>=512||!permissions.add(memberWire._string()))throw _invalid;
              }while(memberWire._take(0x2c));
              memberWire._require(0x5d);
            }
            return permissions.toList();
          })(),_=>throw _invalid,
        });
        members.add(SchoolMembership.fromJson(row));
      }while(memberWire._take(0x2c));
      memberWire._require(0x5d);
    }
    memberWire._end();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.canPublishClassNotices){
      throw _forbidden;
    }
    final classes=_StaffCategoryWire(await read('/api/v1/schools/${school.id}/my-classes',bound:1024*1024));
    final ids=<(String,String)>{},years=<String,(String,DateTime,DateTime)>{};
    var found=false,count=0;
    classes._require(0x5b);
    if(!classes._take(0x5d)){
      do{
        if(++count>400)throw _invalid;
        final row=classes._object(9,(key)=>switch(key){
          'yearId'||'classId'||'yearLabel'||'label'||'section'||'startsOn'||'endsOn'=>classes._string(),
          'attendanceAvailable'||'canMarkAttendance'=>classes._boolean(),_=>throw _invalid,
        });
        final value=AssignedClass._parse(directory._assignmentAuthority,school.id,
          directory._session.generation,directory._session.protectedReadEpoch,row);
        if(!ids.add((value.yearId,value.classId)))throw _invalid;
        final year=(value.yearLabel,value.startsOn,value.endsOn);
        if(years.putIfAbsent(value.yearId,()=>year)!=year)throw _invalid;
        found=found||(value.yearId==assigned.yearId&&value.classId==assigned.classId&&
          value.label==assigned.label&&value.section==assigned.section&&value.yearLabel==assigned.yearLabel&&
          value.startsOn==assigned.startsOn&&value.endsOn==assigned.endsOn);
      }while(classes._take(0x2c));
      classes._require(0x5d);
    }
    classes._end();
    if(!found)throw _forbidden;
    final wire=_StaffCategoryWire(await read('$base/capabilities',bound:1024));
    final cap=wire._object(3,(key)=>switch(key){
      'canRead'||'canManage'||'schoolWideManage'=>wire._boolean(),_=>throw _invalid,
    });
    wire._end();
    if(cap['canRead']!=true||cap['canManage']!=true)throw _forbidden;
    current();
  }

  Future<String> read(String path,{Map<String,Object>? query,Map<String,Object?>? body,
    void Function()? beforeSend,int expected=200,int bound=64*1024,String? editId})async{
    ResponseBody? remaining;
    try{
      current();
      if(body!=null){
        if (beforeSend == null) throw _invalid;
        if (editId == null) {
          if(path!=base||expected!=201||query!=null)throw _invalid;
        } else if (path != '$base/${_comparisonId(editId)}/draft' || expected != 200 ||
            query?.length != 2 || query?['year'] != assigned.yearId ||
            query?['schoolClass'] != assigned.classId) {
          throw _invalid;
        }
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:body,queryParameters:query,
        cancelToken:request,options:Options(method:body==null?'GET':editId==null?'POST':'PUT',responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==expected,
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final received=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
      if(received==null||reply.statusCode!=expected)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled)request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}

Future<void> _detachClassNoticeCreationBody(ResponseBody body)async{
  try{await body.stream.listen((_) {},onError:(Object _) {}).cancel();}
  catch(_){/* Request already cancelled. */}
}


enum ClassNoticeEditOutcome { notSent, uncertain, recorded, observed }

/// Exact privately reviewed edit; shares the existing class notice mutation
/// fence with publication and withdrawal, and never changes publication state.
final class ReviewedClassNoticeEdit {
  ReviewedClassNoticeEdit._(this._directory,this._school,this._assigned,this._lease,
    this._base,this._text,this._fence,this._key,this._epoch);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AssignedClass? _assigned;
  AccessLease? _lease;
  StaffClassNotice? _base;
  SchoolNoticeCreationText? _text;
  final _ClassNoticeActionFence _fence;
  final int _key;
  final Object _epoch;
  Object? _owner;
  void Function()? _cleanup,_detachLifetime;
  CancelToken? _operation;
  bool _attempted=false,_busy=false,_finished=false;

  bool get _current {
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _base!=null&&_text!=null&&_school!=null&&_assigned!=null;
  }
  SchoolNoticeCreationText? get text=>_current?_text:null;
  bool get mayCheck=>_current&&_attempted&&!_busy&&!_finished&&_owner!=null;
  void forget(){
    _cleanup?.call();_cleanup=null;_detachLifetime?.call();_detachLifetime=null;
    _school=null;_assigned=null;_lease=null;_base=null;_text=null;
    _operation?.cancel();_operation=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!_current||caller.isCancelled||_operation!=null)throw _forbidden;
    final request=_operation=CancelToken();
    CancelToken? forward=request;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([
        run(request),request.whenCancel.then<T>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
    }finally{
      forward=null;
      if(identical(_operation,request)){_operation=null;}
    }
  }
}

extension ReviewedClassNoticeEditDirectory on SchoolDirectory {
  bool canOpenClassNoticeEdit(SchoolMembership school,AssignedClass assigned,StaffClassNotice selected,AccessLease lease)=>
    _session.isCurrentBearer(lease)&&canOfferStaffClassPublication(school,assigned,selected);
  bool _classNoticeEditCurrent(SchoolMembership school,ReviewedClassNoticeEdit review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._current&&
    canReviewClassNoticeCreation(school,review._assigned!,review._lease!)&&
    identical(review._fence,_classNoticeFence());
  bool canConfirmClassNoticeEdit(SchoolMembership school,ReviewedClassNoticeEdit review)=>
    _classNoticeEditCurrent(school,review)&&!review._attempted&&!review._busy&&!review._finished&&
    canOfferStaffClassPublication(school,review._assigned!,review._base!);

  bool _matchesExistingClassDraft(StaffClassNotice selected,_SchoolNoticeCreationSnapshot point)=>
    point.id==selected._choice._id&&point.year==selected._choice._scope.$2.yearId&&
    point.schoolClass==selected._choice._scope.$2.classId&&point.state=='DRAFT'&&
    point.publishedAt==null&&point.revision==selected._revision&&
    point.title==selected.title&&point.body==selected.body;
  bool _matchesClassNoticeEdit(StaffClassNotice selected,SchoolNoticeCreationText text,_SchoolNoticeCreationSnapshot point)=>
    point.id==selected._choice._id&&point.year==selected._choice._scope.$2.yearId&&
    point.schoolClass==selected._choice._scope.$2.classId&&point.state=='DRAFT'&&
    point.publishedAt==null&&point.revision==selected._revision+1&&point.title==text.title&&point.body==text.body;

  Future<_SchoolNoticeCreationSnapshot> _readClassDraftEditPoint(
    _ClassNoticeCreationReader reader,StaffClassNotice selected)async{
    await reader.prove();
    final point=_schoolNoticeCreationWire(await reader.read('${reader.base}/${selected._choice._id}',
      query:_classNoticeQuery(reader.assigned)));
    await reader.prove();
    reader.current();
    return point;
  }

  Future<void> verifyClassNoticeEditAccess(SchoolMembership school,AssignedClass assigned,
    StaffClassNotice selected,AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!canOpenClassNoticeEdit(school,assigned,selected,lease))throw _forbidden;
    final request=CancelToken();
    CancelToken? forward=request;
    void Function()? unregister;
    try{
      unregister=_session.registerAccessCleanup(lease,request.cancel);
      unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
      final point=await Future.any<_SchoolNoticeCreationSnapshot>([
        _readClassDraftEditPoint(_ClassNoticeCreationReader(this,school,assigned,lease,request),selected),
        request.whenCancel.then<_SchoolNoticeCreationSnapshot>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:15),onTimeout:(){request.cancel();throw _unavailable;});
      if(cancel.isCancelled||!canOpenClassNoticeEdit(school,assigned,selected,lease)||
          !_matchesExistingClassDraft(selected,point)){throw _invalid;}
    }finally{
      forward=null;unregister?.call();request.cancel();
    }
  }

  Future<ReviewedClassNoticeEdit> reviewClassNoticeEdit(SchoolMembership school,AssignedClass assigned,
    StaffClassNotice selected,AccessLease lease,String title,String body,{required CancelToken cancel})async{
    final text=reviewSchoolNoticeCreationText(title,body);
    if(text==null||text==(title:selected.title,body:selected.body)||cancel.isCancelled||
        !canOpenClassNoticeEdit(school,assigned,selected,lease)){throw _forbidden;}
    final fence=_classNoticeFence(),key=fence.key(selected._choice);
    final epoch=selected._epoch;
    if(epoch==null||!identical(fence.epochs[key],epoch))throw _forbidden;
    final review=ReviewedClassNoticeEdit._(this,school,assigned,lease,selected,text,fence,key,epoch);
    try{
      review._cleanup=_session.registerAccessCleanup(lease,review.forget);
      ReviewedClassNoticeEdit? lifetime=review;
      review._detachLifetime=()=>lifetime=null;
      unawaited(cancel.whenCancel.then<void>((_)=>lifetime?.forget()));
      await review._run(cancel,(request)async{
        final point=await _readClassDraftEditPoint(_ClassNoticeCreationReader(this,school,assigned,lease,request),selected);
        if(!_matchesExistingClassDraft(selected,point))throw _invalid;
      });
      if(cancel.isCancelled||!canConfirmClassNoticeEdit(school,review))throw _forbidden;
      return review;
    }catch(_){review.forget();rethrow;}
  }

  Future<void> _observeClassNoticeEdit(SchoolMembership school,ReviewedClassNoticeEdit review,
    _ClassNoticeCreationReader reader,StaffClassNotice selected,SchoolNoticeCreationText text)async{
    final point=await _readClassDraftEditPoint(reader,selected);
    if(!_classNoticeEditCurrent(school,review)||!_matchesClassNoticeEdit(selected,text,point))throw _invalid;
  }

  Future<ClassNoticeEditOutcome> confirmClassNoticeEdit(SchoolMembership school,ReviewedClassNoticeEdit review,
    {required bool confirmed,required CancelToken cancel})async{
    final assigned=review._assigned,lease=review._lease,selected=review._base,text=review.text;
    if(!confirmed||cancel.isCancelled||assigned==null||lease==null||selected==null||text==null||
        !canConfirmClassNoticeEdit(school,review)){return ClassNoticeEditOutcome.notSent;}
    review._busy=true;
    try{
      await review._run(cancel,(request)async{
        final reader=_ClassNoticeCreationReader(this,school,assigned,lease,request);
        final current=await _readClassDraftEditPoint(reader,selected);
        if(!_matchesExistingClassDraft(selected,current))throw _invalid;
        final id=selected._choice._id;
        final raw=await reader.read('${reader.base}/$id/draft',editId:id,query:_classNoticeQuery(assigned),
          body:{'title':text.title,'body':text.body,'expectedRevision':selected._revision},beforeSend:(){
            reader.current();
            if(!_classNoticeEditCurrent(school,review)||review._attempted)throw _forbidden;
            final owner=review._fence.claim(review._key,review._epoch);
            if(owner==null)throw _forbidden;
            review._owner=owner;review._attempted=true;
          });
        if(!_matchesClassNoticeEdit(selected,text,_schoolNoticeCreationWire(raw)))throw _invalid;
        await _observeClassNoticeEdit(school,review,reader,selected,text);
      });
      if(cancel.isCancelled||!_classNoticeEditCurrent(school,review))return ClassNoticeEditOutcome.uncertain;
      review._fence.finish(review._key,review._owner!);review._finished=true;
      return ClassNoticeEditOutcome.recorded;
    }catch(_){return review._attempted?ClassNoticeEditOutcome.uncertain:ClassNoticeEditOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<ClassNoticeEditOutcome> checkClassNoticeEdit(SchoolMembership school,ReviewedClassNoticeEdit review,
    {required CancelToken cancel})async{
    final assigned=review._assigned,lease=review._lease,selected=review._base,text=review.text;
    if(assigned==null||lease==null||selected==null||text==null||cancel.isCancelled||
        !review.mayCheck||!_classNoticeEditCurrent(school,review)){return ClassNoticeEditOutcome.uncertain;}
    review._busy=true;
    try{
      await review._run(cancel,(request)=>_observeClassNoticeEdit(school,review,
        _ClassNoticeCreationReader(this,school,assigned,lease,request),selected,text));
      if(cancel.isCancelled||!_classNoticeEditCurrent(school,review))return ClassNoticeEditOutcome.uncertain;
      review._fence.finish(review._key,review._owner!);review._finished=true;
      return ClassNoticeEditOutcome.observed;
    }catch(_){return ClassNoticeEditOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
