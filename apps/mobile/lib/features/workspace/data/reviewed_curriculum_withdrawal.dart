part of 'school_directory.dart';

extension CurriculumWithdrawalPermission on SchoolMembership {
  bool get canReviewCurriculumWithdrawal =>
      canReadAcademics && permissions.contains('curriculum_objectives.publish');
}

typedef _CurriculumPublicationPoint = ({String draft,String? published,int revision,bool canWithdraw});
enum CurriculumWithdrawalOutcome { notSent, uncertain, recorded, observed }

final class ReviewedCurriculumWithdrawal {
  ReviewedCurriculumWithdrawal._(this._directory,this._school,this._selection,this._lease,
    this._fence,this._key,this._epoch);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  CurriculumSelection? _selection;
  AccessLease? _lease;
  _CurriculumPublicationPoint? _before;
  final _CurriculumPublishFence _fence;
  final int _key;
  final Object? _epoch;
  CancelToken? _operation;
  void Function()? _cleanup,_detach;
  bool _started=false,_sent=false,_receipt=false,_contradiction=false,_settled=false;
  bool get current{
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _school!=null&&_selection!=null&&_lease!=null;
  }
  bool get hasPublication=>current&&_before?.published!=null;
  bool get attempted=>current&&_fence.attempted.contains(_key);
  bool get mayCheck=>current&&_sent&&!_contradiction&&!_settled&&_operation==null;
  bool get mayHaveSent=>_sent;
  void forget(){
    _school=null;_selection=null;_lease=null;_before=null;_receipt=false;
    _operation?.cancel();_operation=null;
    _cleanup?.call();_cleanup=null;_detach?.call();_detach=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) body)async{
    if(!current||caller.isCancelled||_operation!=null)throw _forbidden;
    final operation=_operation=CancelToken();
    CancelToken? forward=operation;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([body(operation),operation.whenCancel.then<T>((_)=>throw _unavailable)])
        .timeout(const Duration(seconds:30),onTimeout:(){operation.cancel();throw _unavailable;});
    }finally{forward=null;if(identical(_operation,operation)){_operation=null;}}
  }
}

extension CurriculumWithdrawalDirectory on SchoolDirectory {
  bool canOpenCurriculumWithdrawal(SchoolMembership school,CurriculumSelection selection)=>
      school.canReviewCurriculumWithdrawal&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&selection.year._scope==_curriculumScope(school)&&
      identical(selection.course.year,selection.term.year)&&identical(selection.course.year,selection.subject.year);

  Future<void> _proveWithdrawalCatalogue(SchoolMembership school,_CurriculumScope scope,AccessLease lease,
    CancelToken? caller)async{
    final token=CancelToken();
    CancelToken? forward=token;
    if(caller!=null){
      if(caller.isCancelled)throw _forbidden;
      unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    }
    void Function()? cleanup;
    try{
      cleanup=_session.registerAccessCleanup(lease,token.cancel);
      await Future.any<void>([
        _CurriculumWithdrawalReader(this,school,scope,lease,token).prove(),
        token.whenCancel.then<void>((_)=>throw _unavailable),
      ]).timeout(const Duration(seconds:30),onTimeout:(){token.cancel();throw _unavailable;});
    }finally{forward=null;cleanup?.call();}
  }

  bool _withdrawalCurrent(SchoolMembership school,ReviewedCurriculumWithdrawal review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review.current&&
    canOpenCurriculumWithdrawal(school,review._selection!)&&identical(review._fence,_publishFence());

  Future<ReviewedCurriculumWithdrawal> openCurriculumWithdrawal(SchoolMembership school,CurriculumSelection selection,
    AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canOpenCurriculumWithdrawal(school,selection))throw _forbidden;
    final fence=_publishFence(),key=_publishKey(school,selection);
    final review=ReviewedCurriculumWithdrawal._(this,school,selection,lease,fence,key,fence.epoch(key));
    try{
      review._cleanup=_session.registerAccessCleanup(lease,review.forget);
      ReviewedCurriculumWithdrawal? retained=review;
      review._detach=()=>retained=null;
      unawaited(cancel.whenCancel.then<void>((_)=>retained?.forget()));
      final point=await review._run(cancel,(request)=>_CurriculumWithdrawalReader(this,school,selection.year._scope,lease,request).point(selection));
      if(cancel.isCancelled||!_withdrawalCurrent(school,review))throw _signedOut;
      review._before=point;return review;
    }catch(_){review.forget();rethrow;}
  }

  bool canConfirmCurriculumWithdrawal(SchoolMembership school,ReviewedCurriculumWithdrawal review)=>
    _withdrawalCurrent(school,review)&&review._before?.canWithdraw==true&&!review._started&&
    !review._fence.attempted.contains(review._key)&&review._epoch!=null&&
    identical(review._fence.epoch(review._key),review._epoch);

  Future<CurriculumWithdrawalOutcome> _observeCurriculumWithdrawal(SchoolMembership school,
    ReviewedCurriculumWithdrawal review,_CurriculumWithdrawalReader reader)async{
    final before=review._before,selection=review._selection;
    if(before==null||selection==null||review._contradiction||!_withdrawalCurrent(school,review))throw _forbidden;
    final point=await reader.point(selection);
    if(!_withdrawalCurrent(school,review))throw _signedOut;
    if(point.draft==before.draft&&point.published==null&&point.revision==before.revision+1&&!point.canWithdraw){
      review._settled=true;
      if(review._receipt){review._fence.attempted.remove(review._key);}
      return review._receipt?CurriculumWithdrawalOutcome.recorded:CurriculumWithdrawalOutcome.observed;
    }
    if(review._receipt||point!=before){review._contradiction=true;}
    return CurriculumWithdrawalOutcome.uncertain;
  }

  Future<CurriculumWithdrawalOutcome> confirmCurriculumWithdrawal(SchoolMembership school,ReviewedCurriculumWithdrawal review,
    {required bool confirmed,required CancelToken cancel})async{
    final before=review._before,selection=review._selection,lease=review._lease;
    if(!confirmed||cancel.isCancelled||before==null||selection==null||lease==null||!canConfirmCurriculumWithdrawal(school,review)){
      return review._sent?CurriculumWithdrawalOutcome.uncertain:CurriculumWithdrawalOutcome.notSent;
    }
    review._started=true;
    try{
      final result=await review._run(cancel,(request)async{
        final reader=_CurriculumWithdrawalReader(this,school,selection.year._scope,lease,request);
        if(await reader.point(selection)!=before||!_withdrawalCurrent(school,review)||cancel.isCancelled||
          !review._fence.claim(review._key,review._epoch)){return CurriculumWithdrawalOutcome.notSent;}
        review._sent=true;
        await reader.read('${reader.path(selection)}/withdraw',(wire){
          try{
            final receipt=wire._object(2,(key)=>switch(key){
              'snapshotId'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
            });
            wire._end();
            if(receipt['snapshotId']!=before.published||receipt['revision']!=before.revision+1)throw _invalid;
            return true;
          }catch(_){review._contradiction=true;rethrow;}
        },command:{'snapshotId':before.published!,'expectedRevision':before.revision});
        if(!_withdrawalCurrent(school,review)||cancel.isCancelled)throw _signedOut;
        review._receipt=true;
        return _observeCurriculumWithdrawal(school,review,reader);
      });
      return !cancel.isCancelled&&_withdrawalCurrent(school,review)?result:
        review._sent?CurriculumWithdrawalOutcome.uncertain:CurriculumWithdrawalOutcome.notSent;
    }catch(error){
      if(_curriculumWithdrawalDenied(error)){review.forget();}
      return review._sent?CurriculumWithdrawalOutcome.uncertain:CurriculumWithdrawalOutcome.notSent;
    }
  }

  Future<CurriculumWithdrawalOutcome> checkCurriculumWithdrawal(SchoolMembership school,ReviewedCurriculumWithdrawal review,
    {required CancelToken cancel})async{
    if(!_withdrawalCurrent(school,review)||cancel.isCancelled||!review.mayCheck)return CurriculumWithdrawalOutcome.uncertain;
    final selection=review._selection!,lease=review._lease!;
    try{
      final result=await review._run(cancel,(request)=>_observeCurriculumWithdrawal(school,review,
        _CurriculumWithdrawalReader(this,school,selection.year._scope,lease,request)));
      return !cancel.isCancelled&&_withdrawalCurrent(school,review)?result:CurriculumWithdrawalOutcome.uncertain;
    }catch(error){
      if(_curriculumWithdrawalDenied(error)){review.forget();}
      return CurriculumWithdrawalOutcome.uncertain;
    }
  }
}

bool _curriculumWithdrawalDenied(Object error)=>
  error is DirectoryFailure&&(error.kind==DirectoryFailureKind.forbidden||error.kind==DirectoryFailureKind.signInRequired)||
  error is DioException&&const {401,403,404}.contains(error.response?.statusCode);

final class _CurriculumWithdrawalReader {
  _CurriculumWithdrawalReader(this.directory,this.school,this.scope,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _CurriculumScope scope;
  final AccessLease lease;
  final CancelToken request;
  String get root=>directory._curriculumSchool(school);
  String path(CurriculumSelection selection)=>
    '${directory._curriculumYear(school,selection.year)}/terms/${selection.term._key}'
    '/classes/${selection.course._course.id}/subjects/${selection.subject._key}/curriculum-objectives';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
      !school.canReviewCurriculumWithdrawal||scope!=directory._curriculumScope(school)){throw _forbidden;}
  }
  Future<T> read<T>(String path,T Function(_StaffCategoryWire) parse,
    {Map<String,Object>? command,int bound=4096})async{
    ResponseBody? remaining;
    try{
      current();
      final reply=await directory._dio.request<ResponseBody>(path,data:command,cancelToken:request,
        options:Options(method:command==null?'GET':'POST',responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
          contentType:command==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final body=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
      if(body==null||reply.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();
      final wire=_StaffCategoryWire(raw),value=parse(wire);
      wire._end();current();return value;
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled){request.cancel();}
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
  Future<void> member()async{
    await read('/api/v1/me/schools',(wire){
      final rows=<SchoolMembership>[];
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=400)throw _invalid;
          final fields=wire._object(4,(key)=>switch(key){
            'id'||'slug'||'displayName'=>wire._string(),
            'permissions'=>(() {
              final values=<String>{};
              wire._require(0x5b);
              if(!wire._take(0x5d)){
                do{if(values.length>=512||!values.add(wire._string()))throw _invalid;}
                while(wire._take(0x2c));
                wire._require(0x5d);
              }
              return values.toList();
            })(),_=>throw _invalid,
          });
          rows.add(SchoolMembership.fromJson(fields));
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      final exact=rows.where((row)=>row.id==school.id);
      if(rows.map((row)=>_comparisonId(row.id)).toSet().length!=rows.length||
        exact.length!=1||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName||!exact.single.canReviewCurriculumWithdrawal){throw _forbidden;}
      return true;
    },bound:1024*1024);
  }
  Future<void> prove()async{
    await member();
    await read('$root/curriculum-objectives/capabilities',(wire){
      final flags=wire._object(3,(key)=>switch(key){
        'canRead'||'canDraft'||'canPublish'=>wire._boolean(),_=>throw _invalid,
      });
      if(flags['canPublish']!=true)throw _forbidden;
      return true;
    });
    await member();current();
  }
  Future<_CurriculumPublicationPoint> point(CurriculumSelection selection)async{
    if(!directory.canOpenCurriculumWithdrawal(school,selection)||selection.year._scope!=scope)throw _forbidden;
    await prove();
    await read('${path(selection)}/context',(wire){
      final context=wire._object(6,(key)=>switch(key){
        'academicYearLabel'||'termLabel'||'classLabel'||'section'||'subjectCode'||'subjectLabel'=>wire._string(),
        _=>throw _invalid,
      });
      if(context['academicYearLabel']!=selection.year.label||context['termLabel']!=selection.term.label||
        context['classLabel']!=selection.course.label||context['section']!=selection.course.section||
        context['subjectCode']!=selection.subject.code||context['subjectLabel']!=selection.subject.label){throw _forbidden;}
      return true;
    });
    final value=await read('${path(selection)}/publication-pointer',(wire){
      final row=wire._object(4,(key)=>switch(key){
        'draftId'=>wire._string(),'publishedId'=>_curriculumDraftPublishedId(wire),
        'revision'=>wire._revision(),'canWithdraw'=>wire._boolean(),_=>throw _invalid,
      });
      final draft=_id(row,'draftId'),published=row['publishedId']==false?null:_id(row,'publishedId');
      final revision=row['revision']! as int,canWithdraw=row['canWithdraw']! as bool;
      if(!_validObjectiveSnapshot(draft)||(published!=null&&!_validObjectiveSnapshot(published))||
        revision<1||canWithdraw!=(published!=null&&revision<9007199254740991)){throw _invalid;}
      return (draft:draft,published:published,revision:revision,canWithdraw:canWithdraw);
    });
    await prove();current();return value;
  }
}
