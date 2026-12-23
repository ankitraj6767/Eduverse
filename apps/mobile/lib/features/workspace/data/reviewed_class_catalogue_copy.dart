part of 'school_directory.dart';

extension ReviewedClassCatalogueGrant on SchoolMembership {
  bool get canCopyReviewedClassCatalogue => canCompareAcademicConfiguration &&
      permissions.contains('academic_rollover.preview');
}

typedef ReviewedClassCatalogueDefinition = ({String id, String label, String section});
typedef _ClassCopySnapshot = ({
  String fingerprint, String operation, String day,
  List<ReviewedClassCatalogueDefinition> rows,
});
typedef _RecordedClassCatalogue = ({String source, String generated, String label, String section});

enum ReviewedClassCopyOutcome { notSent, uncertain, recorded }

final class ReviewedClassCatalogue {
  ReviewedClassCatalogue._(this._school, this._source, this._target,
      this._generation, this._epoch, this._actor, this._tokenHash, this._snapshot);
  final SchoolMembership _school;
  final AcademicYear _source, _target;
  final int _generation, _epoch;
  final String _actor, _tokenHash;
  final _ClassCopySnapshot _snapshot;
  bool _attempted = false;
  List<ReviewedClassCatalogueDefinition> get classes => _snapshot.rows;
  String get operationId => _snapshot.operation;
  String get reviewedSchoolDay => _snapshot.day;
  String get expectedFingerprint => _snapshot.fingerprint;
}

final class _ClassCopyFence {
  _ClassCopyFence(this.generation);
  final int generation;
  final Set<int> attempted = {};
  final int salt = Random.secure().nextInt(1 << 30);
  int key(String school, String target) => Object.hash(salt, school, target);
  // No eviction or reuse within the same session: exhaustion refuses further
  // confirmations but never blocks exact read-only receipt recovery.
  bool canAttempt(int key) => attempted.length < 256 && !attempted.contains(key);
  bool reserve(int key) => canAttempt(key) && attempted.add(key);
}
final _classCopyFences = Expando<_ClassCopyFence>();

extension ReviewedClassCatalogueDirectory on SchoolDirectory {
  bool get reviewedClassCatalogueAvailable => _reviewedClassCatalogueEnabled;
  _ClassCopyFence _classCopyFence() {
    var fence = _classCopyFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ClassCopyFence(_session.generation);
      _classCopyFences[this] = fence;
    }
    return fence;
  }

  void _classCatalogueScope(SchoolMembership school, AcademicYear source,
      AcademicYear target, CancelToken cancel) {
    if (!_reviewedClassCatalogueEnabled || !school.canCopyReviewedClassCatalogue) {throw _forbidden;}
    _comparisonCurrent(school, source, cancel);
    _comparisonCurrent(school, target, cancel);
    if (![school.id, source.id, target.id].every(ClassCatalogueProof.exactId) ||
        source.id == target.id || !target.startsOn.isAfter(source.endsOn)) {throw _invalid;}
  }

  Future<void> _classCatalogueCurrent(SchoolMembership school, AcademicYear source,
      AcademicYear target, AccessLease lease, CancelToken request) async {
    _classCatalogueScope(school, source, target, request);
    if (!_session.isCurrent(lease) || (await _session.access()).token != lease.token) {throw _signedOut;}
    _classCatalogueScope(school, source, target, request);
    if (!_session.isCurrent(lease)) {throw _signedOut;}
  }

  Future<void> _classCatalogueAuthority(SchoolMembership school, AcademicYear source,
      AcademicYear target, AccessLease lease, CancelToken request) async {
    await _classCatalogueCurrent(school, source, target, lease, request);
    final members = await _readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _classCatalogueCurrent(school, source, target, lease, request);
    final exact=members.where((m)=>m.id==school.id);
    if (members.map((m)=>m.id).toSet().length!=members.length ||
        exact.length!=1 || !exact.single.canCopyReviewedClassCatalogue) {throw _forbidden;}
  }

  String _classCataloguePath(SchoolMembership s,AcademicYear a,AcademicYear b) =>
      '/api/v1/schools/${s.id}/academic-years/${a.id}/class-catalogue-copy/${b.id}';

  Future<String> _classCataloguePrivateWire(String path,SchoolMembership school,AcademicYear source,
      AcademicYear target,AccessLease lease,CancelToken request,{Map<String,Object?>? data,
        Map<String,dynamic>? query}) async {
    await _classCatalogueCurrent(school,source,target,lease,request);
    final reply=await _dio.request<ResponseBody>(path,data:data,queryParameters:query,
      cancelToken:request,options:Options(method:data==null?'GET':'POST',followRedirects:false,
        responseType:ResponseType.stream,receiveDataWhenStatusError:false,
        validateStatus:(code)=>data==null?code==200:code==200||code==201,
        contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
          'Accept':'application/json','Cache-Control':'no-store'}));
    await _classCatalogueCurrent(school,source,target,lease,request);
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
      (reportedLength!=null&&(lengthPattern.stringMatch(reportedLength)!=reportedLength||int.parse(reportedLength)>128000))||
      (encoding!=null&&!['identity','gzip'].contains(encoding))) {request.cancel();throw _invalid;}
    final raw=await readBoundedUtf8Body(body.stream,maxBytes:128000,
      ensureCurrent:(){
        _classCatalogueScope(school,source,target,request);
        if(!_session.isCurrent(lease)) {throw _signedOut;}
      },abort:request.cancel);
    if((encoding==null||encoding=='identity')&&reportedLength!=null&&int.parse(reportedLength)!=utf8.encode(raw).length) {throw _invalid;}
    await _classCatalogueCurrent(school,source,target,lease,request);
    return raw;
  }

  List<String> _classCatalogueYearFields(AcademicYear y) => [y.id,y.label,y.startsOn.toIso8601String().substring(0,10),y.endsOn.toIso8601String().substring(0,10)];

  Future<_ClassCopySnapshot> _classCatalogueReview(SchoolMembership school,AcademicYear source,
      AcademicYear target,AccessLease lease,CancelToken request) async {
    final actor=ClassCatalogueProof.actor(lease.token);
    await _classCatalogueAuthority(school,source,target,lease,request);
    final raw=await _classCataloguePrivateWire('${_classCataloguePath(school,source,target)}/review',school,source,target,lease,request);
    final comparison=await compareAcademicConfiguration(school,source,target,cancel:request);
    await _classCatalogueCurrent(school,source,target,lease,request);
    if(comparison.classes.isEmpty||comparison.classes.any((r)=>r.status!=AcademicConfigurationStatus.sourceOnly)||
        _classCatalogueYearFields(comparison.source).join('\u0000')!=_classCatalogueYearFields(source).join('\u0000')||
        _classCatalogueYearFields(comparison.target).join('\u0000')!=_classCatalogueYearFields(target).join('\u0000')) {throw _invalid;}
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(7,(key)=>switch(key){
      'schoolId'||'reviewedSchoolDay'||'expectedFingerprint'||'operationId'=>wire._string(),
      'source'||'target'=>wire._comparisonYear(source._discoveryScope,school.id),
      'classes'=>wire._comparisonArray(100,wire._reviewedClassDefinition),
      _=>throw _invalid,
    });
    wire._end();
    final left=row['source'] as AcademicYear,right=row['target'] as AcademicYear;
    final rows=row['classes'] as List<ReviewedClassCatalogueDefinition>;
    final day=_date(row,'reviewedSchoolDay'),dayText=_field(row,'reviewedSchoolDay',10);
    final fingerprint=_field(row,'expectedFingerprint',64),op=_field(row,'operationId',36);
    if(row['schoolId']!=school.id||_classCatalogueYearFields(left).join('\u0000')!=_classCatalogueYearFields(source).join('\u0000')||
       _classCatalogueYearFields(right).join('\u0000')!=_classCatalogueYearFields(target).join('\u0000')||
       !right.startsOn.isAfter(day)||rows.isEmpty||!ClassCatalogueProof.exactFingerprint(fingerprint)||
       rows.length!=comparison.classes.length||rows.map((r)=>(r.label,r.section)).toSet().length!=rows.length) {throw _invalid;}
    for(var i=0;i<rows.length;i++){
      final r=rows[i];
      if((i>0&&rows[i-1].id.compareTo(r.id)>=0)||
          !comparison.classes.any((c)=>c.label==r.label&&c.section==r.section)) {throw _invalid;}
    }
    if(ClassCatalogueProof.fingerprint(actor,school.id,_classCatalogueYearFields(source),_classCatalogueYearFields(target),dayText,
      rows.map((r)=>[r.id,r.label,r.section]).toList())!=fingerprint||
      ClassCatalogueProof.operation(actor,school.id,source.id,target.id,fingerprint)!=op) {throw _invalid;}
    await _classCatalogueAuthority(school,source,target,lease,request);
    return (fingerprint:fingerprint,operation:op,day:dayText,rows:rows);
  }

  Future<ReviewedClassCatalogue> prepareReviewedClassCatalogue(SchoolMembership school,AcademicYear source,
      AcademicYear target,{required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request) async {
    final lease=await _session.access();
    _classCatalogueScope(school,source,target,request);
    final key=_classCopyFence().key(school.id,target.id);
    if(!_classCopyFence().canAttempt(key)) {throw _forbidden;}
    final snap=await _classCatalogueReview(school,source,target,lease,request);
    if(!_classCopyFence().canAttempt(key)) {throw _forbidden;}
    return ReviewedClassCatalogue._(school,source,target,_session.generation,_session.protectedReadEpoch,
      ClassCatalogueProof.actor(lease.token),ClassCatalogueProof.bearerBinding(lease.token),snap);
  });

  Future<({ReviewedClassCatalogue? review,bool receiptAvailable})> inspectReviewedClassCatalogue(
      SchoolMembership school,AcademicYear source,AcademicYear target,{required CancelToken cancel})async {
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access();
        await _classCatalogueAuthority(school,source,target,lease,request);
        // An exact native review or an authorized conflict is the only gate
        // to receipt recovery, even when the local target fence is consumed.
        try{
          await _classCataloguePrivateWire('${_classCataloguePath(school,source,target)}/review',school,source,target,lease,request);
        }on DioException catch(e){
          if(e.response?.statusCode!=409&&e.response?.statusCode!=422) {rethrow;}
          await _classCatalogueAuthority(school,source,target,lease,request);
          return (review:null,receiptAvailable:true);
        }
        final snap=await _classCatalogueReview(school,source,target,lease,request);
        final key=_classCopyFence().key(school.id,target.id);
        if(!_classCopyFence().canAttempt(key)) {return (review:null,receiptAvailable:true);}
        final review=ReviewedClassCatalogue._(school,source,target,_session.generation,_session.protectedReadEpoch,
          ClassCatalogueProof.actor(lease.token),ClassCatalogueProof.bearerBinding(lease.token),snap);
        return (review:review,receiptAvailable:true);
      });
    }catch(_){return (review:null,receiptAvailable:false);}
  }

  List<_RecordedClassCatalogue> _classCatalogueReceipt(String raw,SchoolMembership school,AcademicYear source,
      AcademicYear target,ReviewedClassCatalogue review) {
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(7,(key)=>switch(key){
      'schoolId'||'sourceYearId'||'targetYearId'||'reviewedSchoolDay'||'expectedFingerprint'||'operationId'=>wire._string(),
      'recordedClasses'=>wire._comparisonArray(100,wire._recordedClassDefinition),
      _=>throw _invalid,
    });
    wire._end();
    final rows=row['recordedClasses'] as List<_RecordedClassCatalogue>,snap=review._snapshot;
    if(row['schoolId']!=school.id||row['sourceYearId']!=source.id||row['targetYearId']!=target.id||
       row['reviewedSchoolDay']!=snap.day||row['expectedFingerprint']!=snap.fingerprint||row['operationId']!=snap.operation||
       rows.length!=snap.rows.length||rows.expand((r)=>[r.source,r.generated]).toSet().length!=rows.length*2) {throw _invalid;}
    for(var i=0;i<rows.length;i++){
      final a=rows[i],b=snap.rows[i];
      if(a.source!=b.id||a.label!=b.label||a.section!=b.section||a.generated!=ClassCatalogueProof.destination(review._actor,
        school.id,source.id,target.id,snap.operation,b.id)) {throw _invalid;}
    }
    return rows;
  }
  /// Exact known operation lookup is always GET-only. It does not revive a
  /// mutation after a session or process interruption.
  Future<ReviewedClassCopyOutcome> checkKnownClassCatalogueReceipt(
      SchoolMembership school,AcademicYear source,AcademicYear target,
      String day,String fingerprint,String operation,{required CancelToken cancel})async {
    try{return await _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _session.access(),actor=ClassCatalogueProof.actor(lease.token);
      await _classCatalogueAuthority(school,source,target,lease,request);
      if(!ClassCatalogueProof.exactFingerprint(fingerprint)||
         ClassCatalogueProof.operation(actor,school.id,source.id,target.id,fingerprint)!=operation||
         day.length!=10||_date({'day':day},'day').toIso8601String().substring(0,10)!=day) {throw _invalid;}
      final raw=await _classCataloguePrivateWire('${_classCataloguePath(school,source,target)}/receipts/$operation',
        school,source,target,lease,request,query:{'reviewedSchoolDay':day,'expectedFingerprint':fingerprint});
      final wire=_StaffCategoryWire(raw);
      final row=wire._object(7,(key)=>switch(key){
        'schoolId'||'sourceYearId'||'targetYearId'||'reviewedSchoolDay'||'expectedFingerprint'||'operationId'=>wire._string(),
        'recordedClasses'=>wire._comparisonArray(100,wire._recordedClassDefinition),_=>throw _invalid});
      wire._end();
      final rows=row['recordedClasses'] as List<_RecordedClassCatalogue>;
      if(row['schoolId']!=school.id||row['sourceYearId']!=source.id||row['targetYearId']!=target.id||
         row['reviewedSchoolDay']!=day||row['expectedFingerprint']!=fingerprint||row['operationId']!=operation||
         rows.isEmpty||rows.map((r)=>(r.label,r.section)).toSet().length!=rows.length||
         rows.expand((r)=>[r.source,r.generated]).toSet().length!=rows.length*2) {throw _invalid;}
      for(var i=0;i<rows.length;i++){
        final r=rows[i];
        if((i>0&&rows[i-1].source.compareTo(r.source)>=0)||
           r.generated!=ClassCatalogueProof.destination(actor,school.id,source.id,target.id,operation,r.source)) {throw _invalid;}
      }
      if(ClassCatalogueProof.fingerprint(actor,school.id,_classCatalogueYearFields(source),
          _classCatalogueYearFields(target),day,rows.map((r)=>[r.source,r.label,r.section]).toList())!=fingerprint) {
        throw _invalid;
      }
      await _classCatalogueAuthority(school,source,target,lease,request);
      return ReviewedClassCopyOutcome.recorded;
    });}catch(_){return ReviewedClassCopyOutcome.uncertain;}
  }

  bool _sameClassSnapshot(_ClassCopySnapshot a,_ClassCopySnapshot b)=>
      a.fingerprint==b.fingerprint&&a.operation==b.operation&&a.day==b.day&&
      a.rows.length==b.rows.length&&List.generate(a.rows.length,(i)=>a.rows[i]==b.rows[i]).every((v)=>v);

  Future<ReviewedClassCopyOutcome> confirmReviewedClassCatalogue(SchoolMembership school,
      ReviewedClassCatalogue review,{required CancelToken cancel}) async {
    if(review._attempted) {return ReviewedClassCopyOutcome.notSent;}
    review._attempted=true;
    var sent=false;
    try{
      return await _withStaffFollowupTransport(cancel,(request) async {
        final lease=await _session.access(),source=review._source,target=review._target;
        if(!identical(school,review._school)||review._generation!=_session.generation||
           review._epoch!=_session.protectedReadEpoch||review._tokenHash!=ClassCatalogueProof.bearerBinding(lease.token)) {throw _forbidden;}
        final key=_classCopyFence().key(school.id,target.id);
        if(!_classCopyFence().canAttempt(key)) {return ReviewedClassCopyOutcome.notSent;}
        final fresh=await _classCatalogueReview(school,source,target,lease,request);
        if(!_sameClassSnapshot(fresh,review._snapshot)) {return ReviewedClassCopyOutcome.notSent;}
        await _classCatalogueAuthority(school,source,target,lease,request);
        if(!_classCopyFence().reserve(key)) {return ReviewedClassCopyOutcome.notSent;}
        sent=true;
        final raw=await _classCataloguePrivateWire('${_classCataloguePath(school,source,target)}/confirm',school,source,target,lease,request,
          data:{'reviewedSchoolDay':fresh.day,'expectedFingerprint':fresh.fingerprint,'operationId':fresh.operation});
        final posted=_classCatalogueReceipt(raw,school,source,target,review);
        await _classCatalogueAuthority(school,source,target,lease,request);
        final observed=await _classCatalogueReceiptRead(school,review,lease,request);
        if(posted.length!=observed.length||!List.generate(posted.length,(i)=>posted[i]==observed[i]).every((v)=>v)) {throw _invalid;}
        return ReviewedClassCopyOutcome.recorded;
      });
    }catch(_){return sent?ReviewedClassCopyOutcome.uncertain:ReviewedClassCopyOutcome.notSent;}
  }

  Future<List<_RecordedClassCatalogue>> _classCatalogueReceiptRead(SchoolMembership school,ReviewedClassCatalogue review,
      AccessLease lease,CancelToken request) async {
    final source=review._source,target=review._target,snap=review._snapshot;
    await _classCatalogueAuthority(school,source,target,lease,request);
    final raw=await _classCataloguePrivateWire('${_classCataloguePath(school,source,target)}/receipts/${snap.operation}',
      school,source,target,lease,request,query:{'reviewedSchoolDay':snap.day,'expectedFingerprint':snap.fingerprint});
    final rows=_classCatalogueReceipt(raw,school,source,target,review);
    await _classCatalogueAuthority(school,source,target,lease,request);
    return rows;
  }

  Future<ReviewedClassCopyOutcome> checkReviewedClassCatalogueReceipt(SchoolMembership school,
      ReviewedClassCatalogue review,{required CancelToken cancel})async{
    try{return await _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _session.access();
      if(!identical(school,review._school)||review._generation!=_session.generation||review._epoch!=_session.protectedReadEpoch||
         review._tokenHash!=ClassCatalogueProof.bearerBinding(lease.token)) {throw _forbidden;}
      await _classCatalogueReceiptRead(school,review,lease,request);
      return ReviewedClassCopyOutcome.recorded;
    });}catch(_){return ReviewedClassCopyOutcome.uncertain;}
  }
}

extension _ReviewedClassCatalogueWire on _StaffCategoryWire {
  ReviewedClassCatalogueDefinition _reviewedClassDefinition(){
    final row=_object(3,(k)=>switch(k){'id'||'label'||'section'=>_string(),_=>throw _invalid});
    final id=_comparisonId(row['id']),label=_comparisonText(row['label'],100),section=_comparisonText(row['section'],80);
    if(label.trim()!=label||section.trim()!=section) {throw _invalid;}
    return (id:id,label:label,section:section);
  }
  _RecordedClassCatalogue _recordedClassDefinition(){
    final row=_object(4,(k)=>switch(k){'sourceClassId'||'generatedClassId'||'label'||'section'=>_string(),_=>throw _invalid});
    final source=_comparisonId(row['sourceClassId']),generated=_comparisonId(row['generatedClassId']),
        label=_comparisonText(row['label'],100),section=_comparisonText(row['section'],80);
    if(label.trim()!=label||section.trim()!=section||source==generated) {throw _invalid;}
    return (source:source,generated:generated,label:label,section:section);
  }
}
