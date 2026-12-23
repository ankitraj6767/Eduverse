part of 'school_directory.dart';

extension StaffDraftPairGrant on SchoolMembership {
  bool get canSelectStaffDraftPair => canReadPlacements &&
      permissions.contains('fees.read')&&permissions.contains('fees.issue');
}

final class StaffDraftPairPlan {
  const StaffDraftPairPlan._(this._placement,this._plan,this._bearer);
  final StudentPlacement _placement;
  final FeePlanSummary _plan;
  final String _bearer;
  String get label=>_plan.label;
  bool get published=>_plan.published;
}
final class StaffDraftPairCursor {
  const StaffDraftPairCursor._(this._placement,this._bearer,this._after);
  final StudentPlacement _placement;
  final String _bearer,_after;
}
final class StaffDraftPairPlans {
  const StaffDraftPairPlans._(this.plans,this.next);
  final List<StaffDraftPairPlan> plans;
  final StaffDraftPairCursor? next;
}
final class StaffDraftPairReview {
  StaffDraftPairReview._(this._choice,this._basis,this._prior);
  StaffDraftPairPlan? _choice;
  FeePlanDetails? _basis;
  StaffInvoiceIssueReview? _prior;
  bool _used=false,_nonmatchingSeen=false;
  bool get mayCheck=>_used&&_choice!=null&&_basis!=null;
  String? get existingReference=>_prior?.reference;
  FeePlanDetails? get reviewedPlan=>_basis;
  String? get selectedLearnerName=>_basis==null?null:_choice?._placement._student.displayName;
  String? get selectedLearnerNumber=>_basis==null?null:_choice?._placement._student.studentNumber;
  int? get planRevision=>_basis?.plan.link._revision;
  void forget(){_choice=null;_basis=null;_prior=null;}
}
enum StaffDraftPairOutcome { notSent, uncertain, recordedMatchingDraft, observedMatchingDraft, observedExisting }

final class _StaffDraftPairFence {
  _StaffDraftPairFence(this.generation);
  final int generation;
  final _salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(StaffDraftPairPlan choice)=>Object.hash(_salt,choice._plan.link._scope.$2,
    choice._plan.link._id,choice._placement._student._studentId);
  bool available(StaffDraftPairPlan choice)=>attempted.length<2048&&!attempted.contains(key(choice));
  bool claim(StaffDraftPairPlan choice)=>available(choice)&&attempted.add(key(choice));
}
final _staffDraftPairFences=Expando<_StaffDraftPairFence>();
const _staffDraftPlanPageSize=24;
const _staffDraftPairMarker='x-eduverse-fee-invoice-pair-scope';

bool _draftPlanApplies(FeePlanLink plan,StudentPlacement placement)=>
    plan._year==placement._yearId&&(plan._classId==null||plan._classId==placement._classId);

bool _sameDraftPlacement(StudentPlacement a,StudentPlacement b)=>
    a._student._studentId==b._student._studentId&&a._yearId==b._yearId&&
    a._classId==b._classId&&a.yearLabel==b.yearLabel&&a.classLabel==b.classLabel&&
    a.section==b.section&&a.startsOn==b.startsOn&&a.endsOn==b.endsOn;

StaffInvoiceIssueReview _parseDraftPairInvoice(String raw,_StaffInvoiceReader reader,StaffDraftPairPlan choice) {
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(3,(name)=>switch(name){
    'invoice'=>_staffInvoiceCandidate(wire,reader.scope,reader.bearer),
    'lines'=>wire._comparisonArray(20,()=>FeePlanLine._parse(wire._object(3,(key)=>switch(key){
      'label'||'dueOn'=>wire._string(),'amountMinor'=>wire._revision(),_=>throw _invalid,
    }))),
    'totalMinor'=>wire._revision(),_=>throw _invalid,
  });
  wire._end();
  final invoice=row['invoice'] as StaffInvoiceCandidate;
  final lines=row['lines'] as List<FeePlanLine>;
  final total=row['totalMinor'] as int;
  if(invoice._plan!=choice._plan.link._id||invoice._student!=choice._placement._student._studentId||
      lines.isEmpty||total<1||total>200000000000||
      lines.any((line)=>_staffInvoiceTextControl.hasMatch(line.label))||
      lines.fold<int>(0,(sum,line)=>sum+line._amountMinor)!=total) {
    throw _invalid;
  }
  return StaffInvoiceIssueReview._(invoice,lines,total);
}

bool _draftMatchesReviewedPlan(FeePlanDetails plan,StaffInvoiceIssueReview invoice) {
  final header=invoice._basis;
  if(!header.isDraft||header.revision!=0||header._currency.code!=plan.plan.link._currency.code||
      header._currency.minorDigits!=plan.plan.link._currency.minorDigits||
      invoice._total!=plan._totalMinor||invoice.lines.length!=plan.lines.length) {
    return false;
  }
  for(var i=0;i<plan.lines.length;i++) {
    final a=plan.lines[i],b=invoice.lines[i];
    if(a.label!=b.label||a._amountMinor!=b._amountMinor||a.dueOn!=b.dueOn) return false;
  }
  return true;
}

extension StaffDraftPairDirectory on SchoolDirectory {
  _StaffDraftPairFence _staffDraftPairFence(){
    var fence=_staffDraftPairFences[this];
    if(fence==null||fence.generation!=_session.generation) {
      fence=_StaffDraftPairFence(_session.generation);
      _staffDraftPairFences[this]=fence;
    }
    return fence;
  }

  Future<T> _staffDraftPairRun<T>(SchoolMembership school,StudentPlacement placement,
      CancelToken cancel,Future<T> Function(_StaffDraftPairReader) action,
      {bool Function(T)? requiresFinalSelection}) async {
    if(!school.canReviewStaffInvoiceIssue||!school.canReadPlacements||
        placement._student._scope!=_placementScope(school)) {
      throw _forbidden;
    }
    _comparisonId(school.id);_comparisonId(placement._student._studentId);
    _comparisonId(placement._yearId);_comparisonId(placement._classId);
    final scope=_feeScope(school);
    return _withStaffFollowupTransport(cancel,(request)async{
      final AccessLease lease;
      try { lease=await _session.access(); }
      on NoWorkspaceSession { throw _signedOut; }
      final invoice=_StaffInvoiceReader(this,school,scope,cancel,request,lease);
      final reader=_StaffDraftPairReader(invoice,placement);
      try {
        await invoice.prove();
        final result=await action(reader);
        await invoice.prove();
        if(requiresFinalSelection?.call(result)==true) {
          await reader.proveSelection();
        }
        await invoice.live();
        return result;
      } on FormatException { throw _invalid; }
    });
  }

  Future<StaffDraftPairPlans> staffDraftPairPlans(SchoolMembership school,StudentPlacement placement,
      {StaffDraftPairCursor? after,required CancelToken cancel})=>
    _staffDraftPairRun(school,placement,cancel,(reader)async{
      if(after!=null&&(!identical(after._placement,placement)||after._bearer!=reader.invoice.bearer)) {
        throw _forbidden;
      }
      await reader.proveSelection();
      final wire=_StaffCategoryWire(await reader.invoice.read(reader.plansPath,
        query:{'limit':_staffDraftPlanPageSize+1,'after':?after?._after}));
      final rows=wire._comparisonArray(_staffDraftPlanPageSize+1,(){
        final row=wire._object(8,(key)=>switch(key){
          'id'||'yearId'||'label'||'currency'=>wire._string(),
          'classId'=>(value:wire._comparisonNullableString()),
          'published'=>wire._boolean(),'currencyMinorDigits'||'revision'=>wire._revision(),
          _=>throw _invalid,
        });
        row['classId']=(row['classId'] as ({String? value})).value;
        _comparisonId(row['id']);_comparisonId(row['yearId']);
        if(row['classId']!=null) _comparisonId(row['classId']);
        return FeePlanSummary._parse(reader.invoice.scope,row);
      });
      wire._end();
      String? previous=after?._after;
      for(final row in rows){
        final prior=previous;
        if(prior!=null&&row.link._id.compareTo(prior)<=0) throw _invalid;
        previous=row.link._id;
      }
      await reader.proveSelection();
      final page=rows.take(_staffDraftPlanPageSize).toList();
      return StaffDraftPairPlans._(List.unmodifiable([
        for(final plan in page)
          if(_draftPlanApplies(plan.link,placement)) StaffDraftPairPlan._(placement,plan,reader.invoice.bearer),
      ]),rows.length>_staffDraftPlanPageSize
        ?StaffDraftPairCursor._(placement,reader.invoice.bearer,page.last.link._id):null);
    },requiresFinalSelection:(_)=>true);

  Future<StaffDraftPairReview> reviewStaffDraftPair(SchoolMembership school,StaffDraftPairPlan choice,
      {required CancelToken cancel})=>
    _staffDraftPairRun(school,choice._placement,cancel,(reader)async{
      reader.requireChoice(choice);
      final prior=await reader.locate(choice);
      if(prior!=null) {
        final record=await reader.point(choice,prior);
        final current=await reader.locate(choice);
        if(current!=prior) throw _invalid;
        return StaffDraftPairReview._(choice,null,record);
      }
      if(!choice.published||!_staffDraftPairFence().available(choice)) throw _forbidden;
      await reader.proveSelection();
      final plan=await reader.plan(choice);
      if(!plan.plan.published||plan.plan.link._revision!=choice._plan.link._revision||
          plan.plan.label!=choice.label) {
        throw _forbidden;
      }
      await reader.proveSelection();
      return StaffDraftPairReview._(choice,plan,null);
    },requiresFinalSelection:(review)=>review.reviewedPlan!=null);

  bool canConfirmStaffDraftPair(SchoolMembership school,StaffDraftPairReview review){
    final choice=review._choice,basis=review._basis;
    if(choice==null||basis==null||review._used||!school.canSelectStaffDraftPair||
        _session.phase!=SessionPhase.signedIn||_session.protectedReadsSuspended||
        choice._plan.link._scope!=_feeScope(school)||
        choice._placement._student._scope!=_placementScope(school)||!basis.plan.published) {
      return false;
    }
    return _staffDraftPairFence().available(choice);
  }

  Future<StaffDraftPairOutcome> confirmStaffDraftPair(SchoolMembership school,StaffDraftPairReview review,
      {required CancelToken cancel})async{
    final choice=review._choice,basis=review._basis;
    if(choice==null||basis==null||!canConfirmStaffDraftPair(school,review)) return StaffDraftPairOutcome.notSent;
    var sent=false;
    try {
      final outcome=await _staffDraftPairRun(school,choice._placement,cancel,(reader)async{
        reader.requireChoice(choice);
        await reader.proveSelection();
        if(await reader.locate(choice)!=null||
            !_sameFeePublicationBasis(basis,await reader.plan(choice))) {
          return StaffDraftPairOutcome.notSent;
        }
        await reader.proveSelection();
        await reader.invoice.live();
        final receipt=_parseDraftPairInvoice(await reader.invoice.read(reader.pairPath(choice),
          body:{'expectedPlanRevision':basis.plan.link._revision},beforeWrite:(){
            reader.invoice.current();
            if(!identical(review._choice,choice)||!identical(review._basis,basis)||
                !canConfirmStaffDraftPair(school,review)||!_staffDraftPairFence().claim(choice)) {
              throw _forbidden;
            }
            review._used=true;sent=true;
          }),reader.invoice,choice);
        if(!_draftMatchesReviewedPlan(basis,receipt)) {
          review._nonmatchingSeen=true;
          throw _invalid;
        }
        final id=await reader.locate(choice);
        if(id==null||id!=receipt._basis._id) throw _invalid;
        final observed=await reader.point(choice,id);
        if(!_draftMatchesReviewedPlan(basis,observed)) review._nonmatchingSeen=true;
        if(!_sameStaffInvoiceBasis(receipt,observed)||review._nonmatchingSeen||
            await reader.locate(choice)!=id) {
          throw _invalid;
        }
        return StaffDraftPairOutcome.recordedMatchingDraft;
      });
      return identical(review._choice,choice)&&identical(review._basis,basis)
        ?outcome:StaffDraftPairOutcome.uncertain;
    } catch(_) {
      return sent?StaffDraftPairOutcome.uncertain:StaffDraftPairOutcome.notSent;
    }
  }

  Future<StaffDraftPairOutcome> checkStaffDraftPair(SchoolMembership school,StaffDraftPairReview review,
      {required CancelToken cancel})async{
    final choice=review._choice,basis=review._basis;
    if(choice==null||basis==null||!review._used) return StaffDraftPairOutcome.uncertain;
    try {
      final outcome=await _staffDraftPairRun(school,choice._placement,cancel,(reader)async{
        reader.requireChoice(choice);
        final id=await reader.locate(choice);
        if(id==null) throw _invalid;
        final observed=await reader.point(choice,id);
        if(await reader.locate(choice)!=id) throw _invalid;
        if(!_draftMatchesReviewedPlan(basis,observed)) review._nonmatchingSeen=true;
        return review._nonmatchingSeen
          ?StaffDraftPairOutcome.observedExisting:StaffDraftPairOutcome.observedMatchingDraft;
      });
      return identical(review._choice,choice)&&identical(review._basis,basis)
        ?outcome:StaffDraftPairOutcome.uncertain;
    } catch(_) { return StaffDraftPairOutcome.uncertain; }
  }
}

final class _StaffDraftPairReader {
  _StaffDraftPairReader(this.invoice,this.placement);
  final _StaffInvoiceReader invoice;
  final StudentPlacement placement;
  String get plansPath=>'/api/v1/schools/${invoice.school.id}/fee-plans';
  String pairPath(StaffDraftPairPlan choice)=>'$plansPath/${choice._plan.link._id}/draft-invoices/${placement._student._studentId}';

  void requireChoice(StaffDraftPairPlan choice){
    invoice.current();
    if(!identical(choice._placement,placement)||choice._bearer!=invoice.bearer||
        choice._plan.link._scope!=invoice.scope||!_draftPlanApplies(choice._plan.link,placement)) {
      throw _forbidden;
    }
  }

  Future<void> proveSelection()async{
    await invoice.live();
    final directory=invoice.directory,school=invoice.school;
    Future<void> roles()async{
      final members=await directory._readMemberships(cancel:invoice.request,retryUnauthorized:false,
        requireCompleteResponse:true,exactPrivateJson:true);
      await invoice.live();
      final exact=members.where((m)=>m.id==school.id);
      if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||exact.length!=1||
          !exact.single.canSelectStaffDraftPair||exact.single.slug.value!=school.slug.value||
          exact.single.displayName!=school.displayName) {
        throw _forbidden;
      }
    }
    if(!school.canSelectStaffDraftPair||placement._student._scope!=directory._placementScope(school)) {
      throw _forbidden;
    }
    await roles();
    final wire=_StaffCategoryWire(await invoice.read(
      '/api/v1/schools/${school.id}/students/${placement._student._studentId}/placements'));
    final rows=wire._comparisonArray(100,(){
      final map=wire._object(7,(key)=>switch(key){
        'yearId'||'classId'||'yearLabel'||'startsOn'||'endsOn'||'classLabel'||'section'=>wire._string(),
        _=>throw _invalid,
      });
      _comparisonId(map['yearId']);_comparisonId(map['classId']);
      return StudentPlacement._parse(placement._student,map);
    });
    wire._end();
    if(!isConsistentPlacementHistory(rows.map((r)=>(yearId:r._yearId,classId:r._classId,startsOn:r.startsOn)))) {
      throw _invalid;
    }
    final exact=rows.where((r)=>r._yearId==placement._yearId);
    if(exact.length!=1||!_sameDraftPlacement(placement,exact.single)) throw _forbidden;
    final identityWire=_StaffCategoryWire(await invoice.read(
      '/api/v1/schools/${school.id}/students/${placement._student._studentId}'));
    final identity=identityWire._object(4,(key)=>switch(key){
      'id'||'studentNumber'||'displayName'=>identityWire._string(),
      'revision'=>identityWire._revision(),_=>throw _invalid,
    });
    identityWire._end();
    _comparisonId(identity['id']);
    if(identity['id']!=placement._student._studentId||
        identity['displayName']!=placement._student.displayName||
        identity['studentNumber']!=placement._student.studentNumber) {
      throw _forbidden;
    }
    await roles();
    await invoice.live();
  }
  Future<FeePlanDetails> plan(StaffDraftPairPlan choice)async{
    requireChoice(choice);
    return _feePublicationWire(choice._plan.link,
      await invoice.read('$plansPath/${choice._plan.link._id}'));
  }
  Future<StaffInvoiceIssueReview> point(StaffDraftPairPlan choice,String locator)async{
    requireChoice(choice);
    _comparisonId(locator);
    final value=_parseDraftPairInvoice(await invoice.read('${invoice.base}/$locator'),invoice,choice);
    if(value._basis._id!=locator) throw _invalid;
    return value;
  }

  Future<String?> locate(StaffDraftPairPlan choice)async{
    requireChoice(choice);
    await invoice.prove();
    ResponseBody? remaining;
    try {
      await invoice.live();
      final response=await invoice.directory._dio.get<ResponseBody>(pairPath(choice),
        cancelToken:invoice.request,options:Options(responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==200||code==404,headers:{
            'Authorization':'Bearer ${invoice.lease.token}','Accept':'application/json','Cache-Control':'no-store',
          }));
      remaining=response.data;
      await invoice.live();
      final body=remaining;
      List<String> values(String name)=>response.headers.map.entries.where((e)=>e.key.toLowerCase()==name)
          .expand((e)=>e.value).toList();
      final markers=values(_staffDraftPairMarker),cache=values('cache-control');
      if(body==null||markers.length!=1||markers.single!='current-v1'||
          cache.length!=1||cache.single.trim().toLowerCase()!='no-store') {
        throw _invalid;
      }
      final status=response.statusCode;
      if(status==404) {
        final length=values('content-length'),coding=values('content-encoding'),
            age=values('age'),type=values('content-type');
        if(values('content-range').isNotEmpty||
            (length.isNotEmpty&&(length.length!=1||length.single.trim()!='0'))||
            (coding.isNotEmpty&&(coding.length!=1||coding.single.trim().toLowerCase()!='identity'))||
            (age.isNotEmpty&&(age.length!=1||age.single.trim()!='0'))||
            (type.isNotEmpty&&(type.length!=1||!_exactUtf8JsonMedia.hasMatch(type.single.trim())))) {
          throw _invalid;
        }
        remaining=null;
        final empty=await readBoundedUtf8Body(body.stream,maxBytes:1,
          ensureCurrent:invoice.current,abort:invoice.request.cancel);
        if(empty.isNotEmpty) throw _invalid;
        await invoice.prove();
        await invoice.live();
        return null;
      }
      final envelope=_staffInvoiceIssueEnvelope(response.headers);
      if(envelope.length!=null&&envelope.length!>1024) throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:1024,
        ensureCurrent:invoice.current,abort:invoice.request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
        throw _invalid;
      }
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(4,(key)=>switch(key){
        'schoolId'||'planId'||'studentId'||'invoiceId'=>wire._string(),_=>throw _invalid,
      });
      wire._end();
      if(row['schoolId']!=invoice.school.id||row['planId']!=choice._plan.link._id||
          row['studentId']!=placement._student._studentId) {
        throw _invalid;
      }
      final id=_comparisonId(row['invoiceId']);
      await invoice.prove();
      await invoice.live();
      return id;
    } on DioException catch(error){
      await invoice.live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    } on FormatException { throw _invalid; }
    finally {
      if(remaining!=null) unawaited(_discardInvalidHomeworkEnvelope(remaining));
    }
  }
}
