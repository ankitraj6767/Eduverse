part of 'school_directory.dart';

// Original, active V24 only. The optional rollover-preview observation and
// reviewed V129 apply are separate protocols and never authorize this writer.
enum ManualPromotionOutcome {notSent,uncertain,recorded,observed}

typedef _PromotionYearFact=({String id,String label,DateTime start,DateTime end});
typedef _PromotionClassFact=({String id,String year,String label,String section});
typedef _PromotionPlacementFact=({String year,String cls,String yearLabel,DateTime start,DateTime end,String classLabel,String section});
typedef _PromotionSourceFact=({int studentRevision,String placedAt,_PromotionYearFact year,
  _PromotionClassFact cls,List<_PromotionYearFact> next});
typedef _PromotionTargetFact=({ _PromotionYearFact year,_PromotionClassFact cls,bool alreadyPlaced});

_PromotionYearFact _promotionYear(AcademicYear y)=>(id:y.id,label:y.label,start:y.startsOn,end:y.endsOn);
_PromotionClassFact _promotionClass(AcademicClass c)=>(id:c.id,year:c._yearId,label:c.label,section:c.section);
_PromotionPlacementFact _promotionPlacement(StudentPlacement p)=>(year:p._yearId,cls:p._classId,
  yearLabel:p.yearLabel,start:p.startsOn,end:p.endsOn,classLabel:p.classLabel,section:p.section);
bool _samePromotionSource(_PromotionSourceFact a,_PromotionSourceFact b)=>
  a.studentRevision==b.studentRevision&&a.placedAt==b.placedAt&&a.year==b.year&&a.cls==b.cls&&
  a.next.length==b.next.length&&a.next.every(b.next.contains);

bool _originalPromotionGrant(SchoolMembership school)=>
  ['academics.read','academics.manage','students.read','placement_provenance.read'].every(school.permissions.contains);

final class _OriginalPromotionFence {
  _OriginalPromotionFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(SchoolMembership school,StudentPlacement source)=>Object.hash(salt,school.id,source._student._studentId,source._yearId);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _originalPromotionFences=Expando<_OriginalPromotionFence>();

final class _OriginalPromotionScope {
  _OriginalPromotionScope(this._school,this._source,this.lease,this.fence,this.key);
  SchoolMembership? _school;
  StudentPlacement? _source;
  final AccessLease lease;
  final _OriginalPromotionFence fence;
  final int key;
  void Function()? _unregister;
  bool get alive=>_school!=null&&_source!=null;
  void forget(){_unregister?.call();_unregister=null;_school=null;_source=null;}
}

final class ManualPromotionYears {
  ManualPromotionYears._(this._scope,this._basis,this._years);
  final _OriginalPromotionScope _scope;
  _PromotionSourceFact? _basis;
  List<AcademicYear> _years;
  void Function()? _unregister;
  _PromotionSourceFact get _requiredBasis=>_basis??(throw _forbidden);
  List<AcademicYear> get years=>_scope.alive?_years:const [];
  void forget(){_unregister?.call();_unregister=null;_basis=null;_years=const [];_scope.forget();}
}

final class ManualPromotionClasses {
  ManualPromotionClasses._(this._years,this._year,this._classes);
  final ManualPromotionYears _years;
  final AcademicYear _year;
  final List<AcademicClass> _classes;
  AcademicYear? get year=>_years._scope.alive?_year:null;
  List<AcademicClass> get classes=>_years._scope.alive?_classes:const [];
  void forget()=>_years.forget();
}

final class ReviewedManualPromotion {
  ReviewedManualPromotion._(this._choices,this._selected,this._target);
  final ManualPromotionClasses _choices;
  final AcademicClass _selected;
  final _PromotionTargetFact _target;
  String? _receiptAt;
  void Function()? _unregister;
  bool _sent=false,_busy=false,_finished=false,_contradiction=false;
  bool get mayCheck=>_choices._years._scope.alive&&_receiptAt!=null&&_sent&&!_busy&&!_finished&&!_contradiction;
  String? get sourceYear=>_choices._years._scope.alive?_choices._years._requiredBasis.year.label:null;
  String? get sourceClass=>_choices._years._scope.alive?_choices._years._requiredBasis.cls.label:null;
  String? get sourceSection=>_choices._years._scope.alive?_choices._years._requiredBasis.cls.section:null;
  String? get targetYear=>_choices._years._scope.alive?_target.year.label:null;
  String? get targetClass=>_choices._years._scope.alive?_target.cls.label:null;
  String? get targetSection=>_choices._years._scope.alive?_target.cls.section:null;
  bool? get targetAlreadyPlaced=>_choices._years._scope.alive?_target.alreadyPlaced:null;
  void forget(){_unregister?.call();_unregister=null;_receiptAt=null;_choices.forget();}
}

final class _OriginalPromotionReader {
  _OriginalPromotionReader(this.directory,this.scope,this.cancel);
  final SchoolDirectory directory;
  final _OriginalPromotionScope scope;
  final CancelToken cancel;
  SchoolMembership get school=>scope._school??(throw _forbidden);
  StudentPlacement get source=>scope._source??(throw _forbidden);
  StudentPlacementLink get student=>source._student;
  String get base=>'/api/v1/schools/${_comparisonId(school.id)}';
  String get learner=>'$base/students/${_comparisonId(student._studentId)}';
  String get catalogue=>'$base/academic-years';
  String get provenance=>'$catalogue/${_comparisonId(source._yearId)}/classes/${_comparisonId(source._classId)}/students/${_comparisonId(student._studentId)}/placement-provenance';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(scope.lease)){throw _signedOut;}
    if(!directory.canReviewOriginalPromotion(school,source)||
        !identical(scope.fence,directory._originalPromotionFence())){throw _forbidden;}
  }
  Future<void> live()async{
    current();
    try{await directory._session.access();}on NoWorkspaceSession{throw _signedOut;}
    current();
  }
  Future<void> membership()async{
    await live();
    final rows=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=rows.where((r)=>r.id==school.id);
    if(rows.map((r)=>_comparisonId(r.id)).toSet().length!=rows.length||exact.length!=1||
        !_originalPromotionGrant(exact.single)||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName){throw _forbidden;}
  }
  Future<String> read(String path,int bound,{Map<String,Object>? body,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await live();
      if(body!=null){if(beforeSend==null){throw _invalid;}beforeSend();}
      final reply=await directory._dio.request<ResponseBody>(path,data:body,cancelToken:cancel,
        options:Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${scope.lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      await live();
      final envelope=_classCreationEnvelope(reply.headers,bound),received=remaining;
      if(reply.statusCode!=200||received==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      await live();
      return raw;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409||422=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
  Future<int> identity()async{
    final wire=_StaffCategoryWire(await read(learner,4096));
    final row=wire._object(4,(key)=>switch(key){
      'id'||'displayName'||'studentNumber'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
    });
    wire._end();
    if(_comparisonId(row['id'])!=student._studentId||row['displayName']!=student.displayName||
        row['studentNumber']!=student.studentNumber){throw _forbidden;}
    return row['revision'] as int;
  }
  Future<PlacementProvenance> sourceEvidence()async{
    final wire=_StaffCategoryWire(await read(provenance,4096)),nil=Object();
    final row=wire._object(6,(key)=>switch(key){
      'schoolToday'||'timezone'||'academicYearStartsOn'||'academicYearEndsOn'||'placementRecordedAt'=>wire._string(),
      'outgoingPromotionRecordedAt'=>_nullableNoticeInstant(wire,nil),_=>throw _invalid,
    });
    wire._end();
    return PlacementProvenance._parse(source,{...row,
      if(identical(row['outgoingPromotionRecordedAt'],nil))'outgoingPromotionRecordedAt':null});
  }
  Future<List<AcademicYear>> years()async{
    final wire=_StaffCategoryWire(await read(catalogue,128*1024)),ids=<String>{};
    final rows=wire._comparisonArray(200,(){
      final row=wire._object(4,(key)=>switch(key){'id'||'label'||'startsOn'||'endsOn'=>wire._string(),_=>throw _invalid});
      if(!ids.add(_comparisonId(row['id']))){throw _invalid;}
      return AcademicYear._parse(directory._academicDiscoveryScope(school),school.id,row);
    });
    wire._end();
    // A cap cannot prove the earliest next configured year.
    if(rows.length==200){throw _invalid;}
    return rows;
  }
  Future<List<AcademicClass>> classes(AcademicYear year)async{
    final wire=_StaffCategoryWire(await read('$catalogue/${_comparisonId(year.id)}/classes',256*1024)),ids=<String>{};
    final rows=wire._comparisonArray(400,(){
      final row=wire._object(4,(key)=>switch(key){'id'||'yearId'||'label'||'section'=>wire._string(),_=>throw _invalid});
      if(!ids.add(_comparisonId(row['id']))||_comparisonId(row['yearId'])!=year.id){throw _invalid;}
      return AcademicClass._parse(year,row);
    });
    wire._end();
    if(rows.length==400){throw _invalid;}
    return rows;
  }
  Future<List<_PromotionPlacementFact>> history()async{
    final wire=_StaffCategoryWire(await read('$learner/placements',128*1024)),ids=<String>{};
    final rows=wire._comparisonArray(100,(){
      final row=wire._object(7,(key)=>switch(key){
        'yearId'||'classId'||'yearLabel'||'classLabel'||'section'||'startsOn'||'endsOn'=>wire._string(),_=>throw _invalid,
      });
      if(!ids.add(_comparisonId(row['yearId']))){throw _invalid;}
      _comparisonId(row['classId']);
      return _promotionPlacement(StudentPlacement._parse(student,row));
    });
    wire._end();
    if(rows.length==100){throw _invalid;}
    if(!rows.contains(_promotionPlacement(source))){throw _forbidden;}
    return rows;
  }
  Future<({_PromotionSourceFact basis,List<AcademicYear> next,List<_PromotionPlacementFact> history})> basis()async{
    await membership();
    final revision=await identity(),catalogueYears=await years();
    final exact=catalogueYears.where((y)=>y.id==source._yearId);
    if(exact.length!=1){throw _forbidden;}
    final sourceYear=exact.single;
    if(sourceYear.label!=source.yearLabel||sourceYear.startsOn!=source.startsOn||sourceYear.endsOn!=source.endsOn){throw _forbidden;}
    final sourceClasses=await classes(sourceYear),exactClass=sourceClasses.where((c)=>c.id==source._classId);
    if(exactClass.length!=1||exactClass.single.label!=source.classLabel||exactClass.single.section!=source.section){throw _forbidden;}
    final recorded=await history(),evidence=await sourceEvidence();
    if(evidence.outgoingPromotionTimestamp!=null){throw _forbidden;}
    final following=catalogueYears.where((y)=>y.startsOn.isAfter(sourceYear.endsOn)).toList();
    following.sort((a,b)=>a.startsOn.compareTo(b.startsOn));
    final next=following.isEmpty?<AcademicYear>[]:following.where((y)=>y.startsOn==following.first.startsOn).toList();
    await membership();
    if(await identity()!=revision){throw _forbidden;}
    await membership();
    return (basis:(studentRevision:revision,placedAt:evidence.placementTimestamp,year:_promotionYear(sourceYear),
      cls:_promotionClass(exactClass.single),next:List<_PromotionYearFact>.unmodifiable(next.map(_promotionYear))),next:next,history:recorded);
  }
  Future<_PromotionTargetFact> target(ManualPromotionClasses choice,AcademicClass selected)async{
    final fresh=await basis(),prior=choice._years._requiredBasis;
    if(!_samePromotionSource(prior,fresh.basis)||!choice.classes.contains(selected)||
        !fresh.next.map(_promotionYear).contains(_promotionYear(choice._year))||
        !identical(selected._selectedYear,choice._year)){throw _forbidden;}
    final currentClasses=await classes(choice._year),match=currentClasses.where((c)=>c.id==selected.id);
    if(match.length!=1||_promotionClass(match.single)!=_promotionClass(selected)){throw _forbidden;}
    final existing=fresh.history.where((p)=>p.year==choice._year.id);
    if(existing.isNotEmpty&&existing.single!=(
      year:choice._year.id,cls:selected.id,yearLabel:choice._year.label,start:choice._year.startsOn,
      end:choice._year.endsOn,classLabel:selected.label,section:selected.section)){throw _forbidden;}
    await membership();
    final evidence=await sourceEvidence();
    if(evidence.placementTimestamp!=prior.placedAt||evidence.outgoingPromotionTimestamp!=null||
        await identity()!=prior.studentRevision){throw _forbidden;}
    await membership();
    return (year:_promotionYear(choice._year),cls:_promotionClass(selected),alreadyPlaced:existing.isNotEmpty);
  }
  String receipt(String raw,_PromotionTargetFact target){
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(5,(key)=>switch(key){
      'studentId'||'sourceYearId'||'targetYearId'||'targetClassId'||'promotedAt'=>wire._string(),_=>throw _invalid,
    });
    wire._end();
    if(_comparisonId(row['studentId'])!=student._studentId||_comparisonId(row['sourceYearId'])!=source._yearId||
        _comparisonId(row['targetYearId'])!=target.year.id||_comparisonId(row['targetClassId'])!=target.cls.id){throw _invalid;}
    _directoryInstant(row,'promotedAt');
    return row['promotedAt'] as String;
  }
  Future<void> observe(ReviewedManualPromotion review)async{
    final at=review._receiptAt,target=review._target,prior=review._choices._years._requiredBasis;
    if(at==null||review._contradiction){throw _forbidden;}
    // Historical verification requires a trusted tuple. A target placement
    // and a timestamp alone never identify a destination after a lost receipt.
    await membership();
    if(await identity()!=prior.studentRevision){throw _forbidden;}
    final placements=await history(),evidence=await sourceEvidence();
    final actual=placements.where((p)=>p.year==target.year.id),expected=(
      year:target.year.id,cls:target.cls.id,yearLabel:target.year.label,start:target.year.start,
      end:target.year.end,classLabel:target.cls.label,section:target.cls.section);
    // The source timestamp is stored evidence, independent of the presence of
    // an outgoing record. The active catalogue is create-only; a conflicting
    // projection of the very same target cannot establish this reviewed tuple,
    // even if a later representation reverts. No claim about operator edits.
    if(evidence.placementTimestamp!=prior.placedAt||
        (evidence.outgoingPromotionTimestamp!=null&&evidence.outgoingPromotionTimestamp!=at)||
        (actual.isNotEmpty&&actual.single!=expected)){review._contradiction=true;}
    if(review._contradiction||evidence.outgoingPromotionTimestamp!=at||
        actual.length!=1||actual.single!=expected){throw _invalid;}
    await membership();
    current();
  }
}

extension OriginalManualPromotionDirectory on SchoolDirectory {
  bool canReviewOriginalPromotion(SchoolMembership school,StudentPlacement source)=>
    _originalPromotionGrant(school)&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    source._student._scope==_placementScope(school);
  _OriginalPromotionFence _originalPromotionFence(){
    var fence=_originalPromotionFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_OriginalPromotionFence(_session.generation);_originalPromotionFences[this]=fence;
    }
    return fence;
  }
  bool _originalPromotionOwns(_OriginalPromotionScope scope,SchoolMembership school,StudentPlacement source)=>
    identical(scope._school,school)&&identical(scope._source,source)&&_session.isCurrentBearer(scope.lease)&&
    identical(scope.fence,_originalPromotionFence())&&canReviewOriginalPromotion(school,source);
  Future<ManualPromotionYears> manualPromotionYears(SchoolMembership school,StudentPlacement source,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
    if(!canReviewOriginalPromotion(school,source)){throw _forbidden;}
    final lease=await _session.access(),fence=_originalPromotionFence(),key=fence.key(school,source);
    if(!fence.available(key)){throw _forbidden;}
    final scope=_OriginalPromotionScope(school,source,lease,fence,key);
    try{
      scope._unregister=_session.registerAccessCleanup(lease,scope.forget);
      final reader=_OriginalPromotionReader(this,scope,request),fresh=await reader.basis();
      reader.current();
      if(!fence.available(key)){throw _forbidden;}
      final options=ManualPromotionYears._(scope,fresh.basis,List.unmodifiable(fresh.next));
      options._unregister=_session.registerAccessCleanup(lease,options.forget);
      return options;
    }catch(_){scope.forget();rethrow;}
  });
  Future<ManualPromotionClasses> manualPromotionClasses(SchoolMembership school,StudentPlacement source,
      ManualPromotionYears options,AcademicYear year,{required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
    final scope=options._scope;
    if(!_originalPromotionOwns(scope,school,source)||!options.years.contains(year)||!scope.fence.available(scope.key)){throw _forbidden;}
    final reader=_OriginalPromotionReader(this,scope,request),fresh=await reader.basis();
    if(!_samePromotionSource(options._requiredBasis,fresh.basis)||!fresh.next.map(_promotionYear).contains(_promotionYear(year))){throw _forbidden;}
    final classes=await reader.classes(year);
    await reader.membership();reader.current();
    if(!scope.fence.available(scope.key)){throw _forbidden;}
    return ManualPromotionClasses._(options,year,List.unmodifiable(classes));
  });
  Future<ReviewedManualPromotion> reviewManualPromotion(SchoolMembership school,StudentPlacement source,
      ManualPromotionClasses choices,AcademicClass target,{required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
    final scope=choices._years._scope;
    if(!_originalPromotionOwns(scope,school,source)||!choices.classes.contains(target)||!scope.fence.available(scope.key)){throw _forbidden;}
    final reader=_OriginalPromotionReader(this,scope,request),fact=await reader.target(choices,target);
    reader.current();
    if(!scope.fence.available(scope.key)){throw _forbidden;}
    final review=ReviewedManualPromotion._(choices,target,fact);
    review._unregister=_session.registerAccessCleanup(scope.lease,review.forget);
    return review;
  });
  bool canConfirmManualPromotion(SchoolMembership school,StudentPlacement source,ReviewedManualPromotion review){
    final scope=review._choices._years._scope;
    return !review._sent&&!review._busy&&!review._finished&&_originalPromotionOwns(scope,school,source)&&scope.fence.available(scope.key);
  }
  Future<ManualPromotionOutcome> confirmManualPromotion(SchoolMembership school,StudentPlacement source,
      ReviewedManualPromotion review,{required bool confirmed,required CancelToken cancel})async{
    final scope=review._choices._years._scope;
    if(!confirmed||!canConfirmManualPromotion(school,source,review)){return ManualPromotionOutcome.notSent;}
    review._busy=true;
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_OriginalPromotionReader(this,scope,request);
        if(await reader.target(review._choices,review._selected)!=review._target){throw _forbidden;}
        final raw=await reader.read('${reader.catalogue}/${_comparisonId(source._yearId)}/students/${_comparisonId(source._student._studentId)}/promotion',
          4096,body:{'targetYearId':review._target.year.id,'targetClassId':review._target.cls.id},beforeSend:(){
            reader.current();
            if(review._sent||!scope.fence.claim(scope.key)){throw _forbidden;}
            review._sent=true;
          });
        final at=reader.receipt(raw,review._target);
        await reader.membership();reader.current();
        review._receiptAt=at;
        await reader.observe(review);
        review._finished=true;
        return ManualPromotionOutcome.recorded;
      });
    }catch(_){return review._sent?ManualPromotionOutcome.uncertain:ManualPromotionOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<ManualPromotionOutcome> checkManualPromotion(SchoolMembership school,StudentPlacement source,
      ReviewedManualPromotion review,{required CancelToken cancel})async{
    final scope=review._choices._years._scope;
    if(!review.mayCheck||!_originalPromotionOwns(scope,school,source)){return ManualPromotionOutcome.uncertain;}
    review._busy=true;
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_OriginalPromotionReader(this,scope,request);
        await reader.observe(review);review._finished=true;
        return ManualPromotionOutcome.observed;
      });
    }catch(_){return ManualPromotionOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
