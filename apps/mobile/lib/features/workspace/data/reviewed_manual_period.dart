part of 'school_directory.dart';

final class ReviewedManualPeriod {
  ReviewedManualPeriod._(this._term,this._proposal,this._operation,this._fingerprint,
      this._period,this._bearer,this._scope,this.observation);
  final ManagedTimetableTerm _term;
  ManagedPlacementProposal? _proposal;
  final String _operation,_fingerprint,_period,_bearer;
  final Object _scope;
  final ManagedPlacementObservation observation;
  bool _used=false;
  bool get mayCheck=>_used&&_proposal!=null;
  bool get mayConfirm=>!_used&&_proposal!=null&&observation==ManagedPlacementObservation.noRecordedClash;
  void forget(){_proposal=null;}
}

enum ReviewedManualPeriodOutcome { notSent, uncertain, recorded, observed }

final class _ManualPeriodFence {
  _ManualPeriodFence(this.generation);
  final int generation;
  final _salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(SchoolMembership school,ManagedTimetableTerm term,ManagedPlacementProposal p)=>
      Object.hash(_salt,school.id,term._year.id,term._course.id,term._id,p.subject._id,
        p.weekday,p.startsAt,p.endsAt,p.room);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _manualPeriodFences=Expando<_ManualPeriodFence>();

extension ReviewedManualPeriodDirectory on SchoolDirectory {
  _ManualPeriodFence _manualPeriodFence(){
    var fence=_manualPeriodFences[this];
    if(fence==null||fence.generation!=_session.generation) {
      fence=_ManualPeriodFence(_session.generation);
      _manualPeriodFences[this]=fence;
    }
    return fence;
  }

  Future<_ManualPeriodReader> _manualPeriodReader(SchoolMembership school,
      ManagedTimetableTerm term,ManagedPlacementProposal proposal,CancelToken cancel) async {
    if(!school.canReadManagedTimetable||!school.permissions.contains('academics.read')||
        !identical(proposal.subject._term,term)||
        ManagedPlacementProposal.review(term,proposal.subject,proposal.weekday,
          proposal.startsAt,proposal.endsAt,proposal.room??'')==null) {
      throw _forbidden;
    }
    final AccessLease lease;
    try {lease=await _session.access();}
    on NoWorkspaceSession {throw _signedOut;}
    final reader=_ManualPeriodReader(this,school,term,proposal,lease,cancel);
    await reader.prove();
    return reader;
  }

  Future<ReviewedManualPeriod> reviewManualPeriod(SchoolMembership school,
      ManagedTimetableTerm term,ManagedPlacementProposal proposal,{required CancelToken cancel}) async {
    final reader=await _manualPeriodReader(school,term,proposal,cancel);
    final raw=await reader.read('/review',body:reader.body,expected:[200]);
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(15,(key)=>switch(key){
      'schoolId'||'yearId'||'classId'||'termId'||'termStartsOn'||'termEndsOn'||
      'subjectId'||'startsAt'||'endsAt'||'operationId'||'expectedFingerprint'||'observation'=>wire._string(),
      'weekday'=>wire._revision(),'room'=>(value:wire._comparisonNullableString()),
      'teacherSelected'=>wire._boolean(),_=>throw _invalid,
    });
    wire._end();
    reader.scopeRow(row);
    final nonce=row['operationId'] as String, fingerprint=row['expectedFingerprint'] as String;
    if(!ManualTimetableProof.nonce(nonce)||!ClassCatalogueProof.exactFingerprint(fingerprint)||
        row['termStartsOn']!=_schoolDatePath(term.startsOn)||row['termEndsOn']!=_schoolDatePath(term.endsOn)||
        row['subjectId']!=proposal.subject._id||row['weekday']!=proposal.weekday||
        row['startsAt']!=proposal.startsAt||row['endsAt']!=proposal.endsAt||
        (row['room'] as ({String? value})).value!=proposal.room||row['teacherSelected']!=false||
        reader.fingerprint(nonce)!=fingerprint) {
      throw _invalid;
    }
    final observation=switch(row['observation']){
      'NO_RECORDED_CLASH'=>ManagedPlacementObservation.noRecordedClash,
      'CLASH'=>ManagedPlacementObservation.clash,_=>throw _invalid,
    };
    await reader.prove();
    await reader.live();
    return ReviewedManualPeriod._(term,proposal,nonce,fingerprint,reader.period(nonce),
      reader.bearer,reader.scope,observation);
  }

  bool canConfirmManualPeriod(SchoolMembership school,ReviewedManualPeriod review){
    final p=review._proposal;
    return p!=null&&review.mayConfirm&&school.canReadManagedTimetable&&
      school.permissions.contains('academics.read')&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      review._scope==_academicDiscoveryScope(school)&&
      _manualPeriodFence().available(_manualPeriodFence().key(school,review._term,p));
  }

  Future<ReviewedManualPeriodOutcome> confirmManualPeriod(SchoolMembership school,
      ReviewedManualPeriod review,{required CancelToken cancel}) async {
    final proposal=review._proposal;
    if(proposal==null||!canConfirmManualPeriod(school,review)) {
      return ReviewedManualPeriodOutcome.notSent;
    }
    var sent=false;
    try {
      final reader=await _manualPeriodReader(school,review._term,proposal,cancel);
      reader.requireReview(review);
      final receipt=await reader.read('/confirm',body:{...reader.body,
        'operationId':review._operation,'expectedFingerprint':review._fingerprint},expected:[200,201],
        beforeSend:(){
          reader.current();
          final fence=_manualPeriodFence();
          if(!identical(review._proposal,proposal)||!canConfirmManualPeriod(school,review)||
              !fence.claim(fence.key(school,review._term,proposal))) {
            throw _forbidden;
          }
          review._used=true;sent=true;
        });
      reader.receipt(receipt,review);
      await reader.observe(review);
      if(!identical(review._proposal,proposal)) throw _forbidden;
      return ReviewedManualPeriodOutcome.recorded;
    } catch(_) {
      return sent?ReviewedManualPeriodOutcome.uncertain:ReviewedManualPeriodOutcome.notSent;
    }
  }

  Future<ReviewedManualPeriodOutcome> checkManualPeriod(SchoolMembership school,
      ReviewedManualPeriod review,{required CancelToken cancel}) async {
    final proposal=review._proposal;
    if(proposal==null||!review.mayCheck) return ReviewedManualPeriodOutcome.uncertain;
    try {
      final reader=await _manualPeriodReader(school,review._term,proposal,cancel);
      reader.requireReview(review);
      await reader.observe(review);
      if(!identical(review._proposal,proposal)) throw _forbidden;
      return ReviewedManualPeriodOutcome.observed;
    } catch(_) {return ReviewedManualPeriodOutcome.uncertain;}
  }
}

final class _ManualPeriodReader {
  _ManualPeriodReader(this.directory,this.school,this.term,this.proposal,this.lease,this.cancel);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final ManagedTimetableTerm term;
  final ManagedPlacementProposal proposal;
  final AccessLease lease;
  final CancelToken cancel;
  Object get scope=>term._year._discoveryScope;
  String get bearer=>ClassCatalogueProof.bearerBinding(lease.token);
  String get actor=>ClassCatalogueProof.actor(lease.token);
  List<String> get ids=>[school.id,term._year.id,term._course.id,term._id];
  String get base=>'/api/v1/schools/${school.id}/academic-years/${term._year.id}/classes/${term._course.id}/terms/${term._id}/timetable';
  Map<String,Object?> get body=>{'subjectId':proposal.subject._id,'weekday':proposal.weekday,
    'startsAt':proposal.startsAt,'endsAt':proposal.endsAt,'room':proposal.room,'teacherSubject':null};
  int minutes(String wall)=>int.parse(wall.substring(0,2))*60+int.parse(wall.substring(3,5));
  String fingerprint(String nonce)=>ManualTimetableProof.fingerprint(actor,ids,nonce,
    _schoolDatePath(term.startsOn),_schoolDatePath(term.endsOn),proposal.subject._id,
    proposal.weekday,minutes(proposal.startsAt),minutes(proposal.endsAt),proposal.room);
  String period(String nonce)=>ManualTimetableProof.period(actor,ids,nonce);

  void current(){
    if(cancel.isCancelled||!directory._session.isCurrent(lease)) throw _signedOut;
    if(scope!=directory._academicDiscoveryScope(school)||!school.canReadManagedTimetable||
        !school.permissions.contains('academics.read')||
        !_matchesClass(school,term._year,term._course)||
        !identical(term._course._selectedYear,term._year)) {
      throw _forbidden;
    }
  }
  Future<void> live()async{
    current();
    try{if((await directory._session.access()).token!=lease.token) throw _signedOut;}
    on NoWorkspaceSession {throw _signedOut;}
    current();
  }
  Future<void> roles()async {
    await live();
    final members=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||exact.length!=1||
        !exact.single.canReadManagedTimetable||!exact.single.permissions.contains('academics.read')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName) {
      throw _forbidden;
    }
  }
  Future<void> prove()async {
    for(final id in [...ids,proposal.subject._id]) { _comparisonId(id); }
    await roles();
    final terms=await directory.managedTimetableTerms(school,term._year,term._course,cancel:cancel);
    await live();
    final currentTerm=terms.where((t)=>t._id==term._id);
    if(currentTerm.length!=1||currentTerm.single.label!=term.label||
        currentTerm.single.startsOn!=term.startsOn||currentTerm.single.endsOn!=term.endsOn) {
      throw _forbidden;
    }
    final subjects=await directory.managedPlacementSubjects(school,term,cancel:cancel);
    await live();
    final exact=subjects.where((s)=>s._id==proposal.subject._id);
    if(exact.length!=1||exact.single.code!=proposal.subject.code||exact.single.label!=proposal.subject.label) {
      throw _forbidden;
    }
    await roles();
  }
  void requireReview(ReviewedManualPeriod review){
    current();
    if(review._scope!=scope||review._bearer!=bearer||!identical(review._term,term)||
        !identical(review._proposal,proposal)||review._period!=period(review._operation)||
        review._fingerprint!=fingerprint(review._operation)) {
      throw _forbidden;
    }
  }
  void scopeRow(Map<String,Object?> row){
    if(row['schoolId']!=school.id||row['yearId']!=term._year.id||
        row['classId']!=term._course.id||row['termId']!=term._id) {
      throw _invalid;
    }
  }

  Future<String> read(String suffix,{Map<String,Object?>? body,required List<int> expected,
      void Function()? beforeSend})async{
    ResponseBody? remaining;
    try {
      await live();
      beforeSend?.call();
      final reply=await directory._dio.request<ResponseBody>('$base/reviewed-placement$suffix',
        data:body,cancelToken:cancel,options:Options(method:body==null?'GET':'POST',
          responseType:ResponseType.stream,contentType:body==null?null:Headers.jsonContentType,
          followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>expected.contains(code),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      await live();
      final stream=remaining,envelope=_managedPlacementEnvelope(reply.headers);
      if(stream==null||!expected.contains(reply.statusCode)) throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:4096,
        ensureCurrent:current,abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
        throw _invalid;
      }
      await live();
      return raw;
    } on DioException catch(e) {
      await live();
      throw switch(e.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    } on FormatException {throw _invalid;}
    finally {final stream=remaining;if(stream!=null) {await stream.stream.listen((_){}).cancel();}}
  }
  void receipt(String raw,ReviewedManualPeriod review){
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(6,(key)=>switch(key){
      'schoolId'||'yearId'||'classId'||'termId'||'operationId'||'periodId'=>wire._string(),_=>throw _invalid,
    });
    wire._end();scopeRow(row);
    if(row['operationId']!=review._operation||row['periodId']!=review._period) throw _invalid;
  }
  Future<void> observe(ReviewedManualPeriod review)async {
    await prove();
    receipt(await read('/receipts/${review._operation}',expected:[200]),review);
    await live();
    // The existing private manager list includes period IDs. Do not publish
    // them or infer teacher assignment from the intentionally redacted DTO.
    final matched=await directory._managedTimetableRead(school,cancel,base,(wire){
      final ids=<String>{},subjects=<({String id,String code,String label})>[];
      String? previous;
      var matches=0;
      wire._comparisonArray(499,(){
        final row=wire._object(8,(key)=>switch(key){
          'id'||'subjectId'||'subjectCode'||'subjectLabel'||'startsAt'||'endsAt'=>wire._string(),
          'weekday'=>wire._revision(),'room'=>(value:wire._comparisonNullableString()),_=>throw _invalid,
        });
        final id=_comparisonId(row['id']),subject=_comparisonId(row['subjectId']);
        final code=_managedTimetableText(row['subjectCode'],24),label=_managedTimetableText(row['subjectLabel'],100);
        final weekday=row['weekday'] as int,start=_clock(row,'startsAt'),end=_clock(row,'endsAt');
        final room=(row['room'] as ({String? value})).value;
        final order='$weekday$start$id',prior=previous;
        if(!ids.add(id)||!_subjectCode.hasMatch(code)||weekday<1||weekday>7||
            start.compareTo(end)>=0||(weekday+7-term.startsOn.weekday)%7>term.endsOn.difference(term.startsOn).inDays||
            (prior!=null&&order.compareTo(prior)<=0)) {
          throw _invalid;
        }
        previous=order;
        if(room!=null) _managedTimetableText(room,100);
        subjects.add((id:subject,code:code,label:label));
        if(id==review._period&&subject==proposal.subject._id&&code==proposal.subject.code&&
            label==proposal.subject.label&&weekday==proposal.weekday&&start==proposal.startsAt&&
            end==proposal.endsAt&&room==proposal.room) {
          matches++;
        }
        return id;
      });
      if(!timetableSubjectIdentityIsCoherent(subjects)) throw _invalid;
      return matches==1;
    },year:term._year,course:term._course);
    await live();
    if(!matched) throw _invalid;
    await prove();
    await live();
  }
}
