part of 'school_directory.dart';

extension ReviewedSubjectCatalogueGrant on SchoolMembership {
  bool get canCopyReviewedSubjectCatalogue => canCompareAcademicConfiguration &&
      permissions.contains('academic_rollover.preview');
}

typedef ReviewedSubjectDefinition = ({String id, String code, String label});
typedef _SubjectCopySnapshot = ({
  String fingerprint, String operation, String day,
  List<ReviewedSubjectDefinition> rows,
});
typedef _RecordedSubject = ({String source, String generated, String code, String label});

enum ReviewedSubjectCopyOutcome { notSent, uncertain, recorded }

final class ReviewedSubjectCatalogue {
  ReviewedSubjectCatalogue._(this._school, this._source, this._target,
      this._generation, this._epoch, this._actor, this._tokenHash, this._snapshot);
  final SchoolMembership _school;
  final AcademicYear _source, _target;
  final int _generation, _epoch;
  final String _actor, _tokenHash;
  final _SubjectCopySnapshot _snapshot;
  bool _attempted = false;
  List<ReviewedSubjectDefinition> get subjects => _snapshot.rows;
  String get operationId => _snapshot.operation;
  String get reviewedSchoolDay => _snapshot.day;
  String get expectedFingerprint => _snapshot.fingerprint;
}

final class _SubjectCopyFence {
  _SubjectCopyFence(this.generation);
  final int generation;
  final Set<int> attempted = {};
  final int salt = Random.secure().nextInt(1 << 30);
  int key(String school, String target) => Object.hash(salt, school, target);
  // No eviction or reuse within the same session: exhaustion refuses further
  // confirmations but never blocks exact read-only receipt recovery.
  bool canAttempt(int key) => attempted.length < 256 && !attempted.contains(key);
  bool reserve(int key) => canAttempt(key) && attempted.add(key);
}
final _subjectCopyFences = Expando<_SubjectCopyFence>();

extension ReviewedSubjectCatalogueDirectory on SchoolDirectory {
  bool get reviewedSubjectCatalogueAvailable => _reviewedSubjectCatalogueEnabled;
  _SubjectCopyFence _subjectCopyFence() {
    var fence = _subjectCopyFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _SubjectCopyFence(_session.generation);
      _subjectCopyFences[this] = fence;
    }
    return fence;
  }

  void _subjectScope(SchoolMembership school, AcademicYear source,
      AcademicYear target, CancelToken cancel) {
    if (!_reviewedSubjectCatalogueEnabled || !school.canCopyReviewedSubjectCatalogue) {throw _forbidden;}
    _comparisonCurrent(school, source, cancel);
    _comparisonCurrent(school, target, cancel);
    if (![school.id, source.id, target.id].every(SubjectCatalogueProof.exactId) ||
        source.id == target.id || !target.startsOn.isAfter(source.endsOn)) {throw _invalid;}
  }

  Future<void> _subjectCurrent(SchoolMembership school, AcademicYear source,
      AcademicYear target, AccessLease lease, CancelToken request) async {
    _subjectScope(school, source, target, request);
    if (!_session.isCurrent(lease) || (await _session.access()).token != lease.token) {throw _signedOut;}
    _subjectScope(school, source, target, request);
    if (!_session.isCurrent(lease)) {throw _signedOut;}
  }

  Future<void> _subjectAuthority(SchoolMembership school, AcademicYear source,
      AcademicYear target, AccessLease lease, CancelToken request) async {
    await _subjectCurrent(school, source, target, lease, request);
    final members = await _readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _subjectCurrent(school, source, target, lease, request);
    final exact=members.where((m)=>m.id==school.id);
    if (members.map((m)=>m.id).toSet().length!=members.length ||
        exact.length!=1 || !exact.single.canCopyReviewedSubjectCatalogue) {throw _forbidden;}
  }

  String _subjectPath(SchoolMembership s,AcademicYear a,AcademicYear b) =>
      '/api/v1/schools/${s.id}/academic-years/${a.id}/subject-catalogue-copy/${b.id}';

  Future<String> _subjectPrivateWire(String path,SchoolMembership school,AcademicYear source,
      AcademicYear target,AccessLease lease,CancelToken request,{Map<String,Object?>? data,
        Map<String,dynamic>? query}) async {
    await _subjectCurrent(school,source,target,lease,request);
    final reply=await _dio.request<ResponseBody>(path,data:data,queryParameters:query,
      cancelToken:request,options:Options(method:data==null?'GET':'POST',followRedirects:false,
        responseType:ResponseType.stream,receiveDataWhenStatusError:false,
        validateStatus:(code)=>data==null?code==200:code==200||code==201,
        contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
          'Accept':'application/json','Cache-Control':'no-store'}));
    await _subjectCurrent(school,source,target,lease,request);
    final body=reply.data;
    List<String> values(String key)=>reply.headers.map.entries
      .where((entry)=>entry.key.toLowerCase()==key).expand((entry)=>entry.value).toList();
    final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
    final directives=values('cache-control').expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList();
    final reportedLength=lengths.length==1?lengths.single:null;
    final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
    final lengthPattern=RegExp(r'^(0|[1-9][0-9]{0,5})$');
    if(body==null||!_staffFollowupPrivateReceipt(reply.headers)||
      directives.toSet().length!=directives.length||directives.where((v)=>v=='no-store').length!=1||
      ages.length>1||(ages.isNotEmpty&&ages.single!='0')||lengths.length>1||encodings.length>1||
      (reportedLength!=null&&(lengthPattern.stringMatch(reportedLength)!=reportedLength||int.parse(reportedLength)>320000))||
      (encoding!=null&&!['identity','gzip'].contains(encoding))) {request.cancel();throw _invalid;}
    final raw=await readBoundedUtf8Body(body.stream,maxBytes:320000,
      ensureCurrent:(){
        _subjectScope(school,source,target,request);
        if(!_session.isCurrent(lease)) {throw _signedOut;}
      },abort:request.cancel);
    if((encoding==null||encoding=='identity')&&reportedLength!=null&&int.parse(reportedLength)!=utf8.encode(raw).length) {throw _invalid;}
    await _subjectCurrent(school,source,target,lease,request);
    return raw;
  }

  List<String> _subjectYearFields(AcademicYear y) => [y.id,y.label,y.startsOn.toIso8601String().substring(0,10),y.endsOn.toIso8601String().substring(0,10)];

  Future<_SubjectCopySnapshot> _subjectReview(SchoolMembership school,AcademicYear source,
      AcademicYear target,AccessLease lease,CancelToken request) async {
    final actor=SubjectCatalogueProof.actor(lease.token);
    await _subjectAuthority(school,source,target,lease,request);
    final raw=await _subjectPrivateWire('${_subjectPath(school,source,target)}/review',school,source,target,lease,request);
    final comparison=await compareAcademicConfiguration(school,source,target,cancel:request);
    await _subjectCurrent(school,source,target,lease,request);
    if(comparison.subjects.isEmpty||comparison.subjects.any((r)=>r.status!=AcademicConfigurationStatus.sourceOnly)) {throw _invalid;}
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(7,(key)=>switch(key){
      'schoolId'||'reviewedSchoolDay'||'expectedFingerprint'||'operationId'=>wire._string(),
      'source'||'target'=>wire._comparisonYear(source._discoveryScope,school.id),
      'subjects'=>wire._comparisonArray(400,wire._reviewedSubjectDefinition),
      _=>throw _invalid,
    });
    wire._end();
    final left=row['source'] as AcademicYear,right=row['target'] as AcademicYear;
    final rows=row['subjects'] as List<ReviewedSubjectDefinition>;
    final day=_date(row,'reviewedSchoolDay'),dayText=_field(row,'reviewedSchoolDay',10);
    final fingerprint=_field(row,'expectedFingerprint',64),op=_field(row,'operationId',36);
    if(row['schoolId']!=school.id||_subjectYearFields(left).join('\u0000')!=_subjectYearFields(source).join('\u0000')||
       _subjectYearFields(right).join('\u0000')!=_subjectYearFields(target).join('\u0000')||
       !right.startsOn.isAfter(day)||rows.isEmpty||!SubjectCatalogueProof.exactFingerprint(fingerprint)||
       rows.length!=comparison.subjects.length||rows.map((r)=>r.code).toSet().length!=rows.length) {throw _invalid;}
    for(var i=0;i<rows.length;i++){
      final r=rows[i];
      if((i>0&&rows[i-1].id.compareTo(r.id)>=0)||
          !comparison.subjects.any((c)=>c.code==r.code&&c.sourceLabel==r.label)) {throw _invalid;}
    }
    if(SubjectCatalogueProof.fingerprint(actor,school.id,_subjectYearFields(source),_subjectYearFields(target),dayText,
      rows.map((r)=>[r.id,r.code,r.label]).toList())!=fingerprint||
      SubjectCatalogueProof.operation(actor,school.id,source.id,target.id,fingerprint)!=op) {throw _invalid;}
    await _subjectAuthority(school,source,target,lease,request);
    return (fingerprint:fingerprint,operation:op,day:dayText,rows:rows);
  }

  Future<ReviewedSubjectCatalogue> prepareReviewedSubjectCatalogue(SchoolMembership school,AcademicYear source,
      AcademicYear target,{required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request) async {
    final lease=await _session.access();
    _subjectScope(school,source,target,request);
    final key=_subjectCopyFence().key(school.id,target.id);
    if(!_subjectCopyFence().canAttempt(key)) {throw _forbidden;}
    final snap=await _subjectReview(school,source,target,lease,request);
    if(!_subjectCopyFence().canAttempt(key)) {throw _forbidden;}
    return ReviewedSubjectCatalogue._(school,source,target,_session.generation,_session.protectedReadEpoch,
      SubjectCatalogueProof.actor(lease.token),SubjectCatalogueProof.bearerBinding(lease.token),snap);
  });

  Future<({ReviewedSubjectCatalogue? review,bool receiptAvailable})> inspectReviewedSubjectCatalogue(
      SchoolMembership school,AcademicYear source,AcademicYear target,{required CancelToken cancel})async {
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access();
        await _subjectAuthority(school,source,target,lease,request);
        // An exact native review or an authorized conflict is the only gate
        // to receipt recovery, even when the local target fence is consumed.
        try{
          await _subjectPrivateWire('${_subjectPath(school,source,target)}/review',school,source,target,lease,request);
        }on DioException catch(e){
          if(e.response?.statusCode!=409&&e.response?.statusCode!=422) {rethrow;}
          await _subjectAuthority(school,source,target,lease,request);
          return (review:null,receiptAvailable:true);
        }
        final snap=await _subjectReview(school,source,target,lease,request);
        final key=_subjectCopyFence().key(school.id,target.id);
        if(!_subjectCopyFence().canAttempt(key)) {return (review:null,receiptAvailable:true);}
        final review=ReviewedSubjectCatalogue._(school,source,target,_session.generation,_session.protectedReadEpoch,
          SubjectCatalogueProof.actor(lease.token),SubjectCatalogueProof.bearerBinding(lease.token),snap);
        return (review:review,receiptAvailable:true);
      });
    }catch(_){return (review:null,receiptAvailable:false);}
  }

  List<_RecordedSubject> _subjectReceipt(String raw,SchoolMembership school,AcademicYear source,
      AcademicYear target,ReviewedSubjectCatalogue review) {
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(7,(key)=>switch(key){
      'schoolId'||'sourceYearId'||'targetYearId'||'reviewedSchoolDay'||'expectedFingerprint'||'operationId'=>wire._string(),
      'recordedSubjects'=>wire._comparisonArray(400,wire._recordedSubjectDefinition),
      _=>throw _invalid,
    });
    wire._end();
    final rows=row['recordedSubjects'] as List<_RecordedSubject>,snap=review._snapshot;
    if(row['schoolId']!=school.id||row['sourceYearId']!=source.id||row['targetYearId']!=target.id||
       row['reviewedSchoolDay']!=snap.day||row['expectedFingerprint']!=snap.fingerprint||row['operationId']!=snap.operation||
       rows.length!=snap.rows.length||rows.map((r)=>r.generated).toSet().length!=rows.length) {throw _invalid;}
    for(var i=0;i<rows.length;i++){
      final a=rows[i],b=snap.rows[i];
      if(a.source!=b.id||a.code!=b.code||a.label!=b.label||a.generated!=SubjectCatalogueProof.destination(review._actor,
        school.id,source.id,target.id,snap.operation,b.id)) {throw _invalid;}
    }
    return rows;
  }
  /// Exact known operation lookup is always GET-only. It does not revive a
  /// mutation after a session or process interruption.
  Future<ReviewedSubjectCopyOutcome> checkKnownSubjectCatalogueReceipt(
      SchoolMembership school,AcademicYear source,AcademicYear target,
      String day,String fingerprint,String operation,{required CancelToken cancel})async {
    try{return await _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _session.access(),actor=SubjectCatalogueProof.actor(lease.token);
      await _subjectAuthority(school,source,target,lease,request);
      if(!SubjectCatalogueProof.exactFingerprint(fingerprint)||
         SubjectCatalogueProof.operation(actor,school.id,source.id,target.id,fingerprint)!=operation||
         day.length!=10||_date({'day':day},'day').toIso8601String().substring(0,10)!=day) {throw _invalid;}
      final raw=await _subjectPrivateWire('${_subjectPath(school,source,target)}/receipts/$operation',
        school,source,target,lease,request,query:{'reviewedSchoolDay':day,'expectedFingerprint':fingerprint});
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(7,(key)=>switch(key){
        'schoolId'||'sourceYearId'||'targetYearId'||'reviewedSchoolDay'||'expectedFingerprint'||'operationId'=>wire._string(),
        'recordedSubjects'=>wire._comparisonArray(400,wire._recordedSubjectDefinition),_=>throw _invalid});
      wire._end();
      final rows=row['recordedSubjects'] as List<_RecordedSubject>;
      if(row['schoolId']!=school.id||row['sourceYearId']!=source.id||row['targetYearId']!=target.id||
         row['reviewedSchoolDay']!=day||row['expectedFingerprint']!=fingerprint||row['operationId']!=operation||
         rows.isEmpty||rows.map((r)=>r.code).toSet().length!=rows.length||
         rows.expand((r)=>[r.source,r.generated]).toSet().length!=rows.length*2) {throw _invalid;}
      for(var i=0;i<rows.length;i++){
        final r=rows[i];
        if((i>0&&rows[i-1].source.compareTo(r.source)>=0)||
           r.generated!=SubjectCatalogueProof.destination(actor,school.id,source.id,target.id,operation,r.source)) {throw _invalid;}
      }
      await _subjectAuthority(school,source,target,lease,request);
      return ReviewedSubjectCopyOutcome.recorded;
    });}catch(_){return ReviewedSubjectCopyOutcome.uncertain;}
  }

  bool _sameSubjectSnapshot(_SubjectCopySnapshot a,_SubjectCopySnapshot b)=>
      a.fingerprint==b.fingerprint&&a.operation==b.operation&&a.day==b.day&&
      a.rows.length==b.rows.length&&List.generate(a.rows.length,(i)=>a.rows[i]==b.rows[i]).every((v)=>v);

  Future<ReviewedSubjectCopyOutcome> confirmReviewedSubjectCatalogue(SchoolMembership school,
      ReviewedSubjectCatalogue review,{required CancelToken cancel}) async {
    if(review._attempted) {return ReviewedSubjectCopyOutcome.notSent;}
    review._attempted=true;
    var sent=false;
    try{
      return await _withStaffFollowupTransport(cancel,(request) async {
        final lease=await _session.access(),source=review._source,target=review._target;
        if(!identical(school,review._school)||review._generation!=_session.generation||
           review._epoch!=_session.protectedReadEpoch||review._tokenHash!=SubjectCatalogueProof.bearerBinding(lease.token)) {throw _forbidden;}
        final key=_subjectCopyFence().key(school.id,target.id);
        if(!_subjectCopyFence().canAttempt(key)) {return ReviewedSubjectCopyOutcome.notSent;}
        final fresh=await _subjectReview(school,source,target,lease,request);
        if(!_sameSubjectSnapshot(fresh,review._snapshot)) {return ReviewedSubjectCopyOutcome.notSent;}
        await _subjectAuthority(school,source,target,lease,request);
        if(!_subjectCopyFence().reserve(key)) {return ReviewedSubjectCopyOutcome.notSent;}
        sent=true;
        final raw=await _subjectPrivateWire('${_subjectPath(school,source,target)}/confirm',school,source,target,lease,request,
          data:{'reviewedSchoolDay':fresh.day,'expectedFingerprint':fresh.fingerprint,'operationId':fresh.operation});
        final posted=_subjectReceipt(raw,school,source,target,review);
        await _subjectAuthority(school,source,target,lease,request);
        final observed=await _subjectReceiptRead(school,review,lease,request);
        if(posted.length!=observed.length||!List.generate(posted.length,(i)=>posted[i]==observed[i]).every((v)=>v)) {throw _invalid;}
        return ReviewedSubjectCopyOutcome.recorded;
      });
    }catch(_){return sent?ReviewedSubjectCopyOutcome.uncertain:ReviewedSubjectCopyOutcome.notSent;}
  }

  Future<List<_RecordedSubject>> _subjectReceiptRead(SchoolMembership school,ReviewedSubjectCatalogue review,
      AccessLease lease,CancelToken request) async {
    final source=review._source,target=review._target,snap=review._snapshot;
    await _subjectAuthority(school,source,target,lease,request);
    final raw=await _subjectPrivateWire('${_subjectPath(school,source,target)}/receipts/${snap.operation}',
      school,source,target,lease,request,query:{'reviewedSchoolDay':snap.day,'expectedFingerprint':snap.fingerprint});
    final rows=_subjectReceipt(raw,school,source,target,review);
    await _subjectAuthority(school,source,target,lease,request);
    return rows;
  }

  Future<ReviewedSubjectCopyOutcome> checkReviewedSubjectCatalogueReceipt(SchoolMembership school,
      ReviewedSubjectCatalogue review,{required CancelToken cancel})async{
    try{return await _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _session.access();
      if(!identical(school,review._school)||review._generation!=_session.generation||review._epoch!=_session.protectedReadEpoch||
         review._tokenHash!=SubjectCatalogueProof.bearerBinding(lease.token)) {throw _forbidden;}
      await _subjectReceiptRead(school,review,lease,request);
      return ReviewedSubjectCopyOutcome.recorded;
    });}catch(_){return ReviewedSubjectCopyOutcome.uncertain;}
  }
}

extension _ReviewedSubjectWire on _StaffCategoryWire {
  ReviewedSubjectDefinition _reviewedSubjectDefinition(){
    final row=_object(3,(k)=>switch(k){'id'||'code'||'label'=>_string(),_=>throw _invalid});
    final id=_comparisonId(row['id']),code=_comparisonText(row['code'],24),label=_comparisonText(row['label'],100);
    if(_comparisonCode.stringMatch(code)!=code||label.trim()!=label) {throw _invalid;}
    return (id:id,code:code,label:label);
  }
  _RecordedSubject _recordedSubjectDefinition(){
    final row=_object(4,(k)=>switch(k){'sourceSubjectId'||'generatedSubjectId'||'code'||'label'=>_string(),_=>throw _invalid});
    final source=_comparisonId(row['sourceSubjectId']),generated=_comparisonId(row['generatedSubjectId']),
        code=_comparisonText(row['code'],24),label=_comparisonText(row['label'],100);
    if(_comparisonCode.stringMatch(code)!=code||label.trim()!=label||source==generated) {throw _invalid;}
    return (source:source,generated:generated,code:code,label:label);
  }
}
