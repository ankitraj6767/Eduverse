part of 'school_directory.dart';

extension ReviewedTermPlanGrant on SchoolMembership {
  bool get canPlanReviewedTermCatalogue => canCompareAcademicConfiguration &&
      permissions.contains('academic_rollover.preview');
}

typedef ReviewedTermSource = ({String id, String label, String startsOn, String endsOn});
typedef ExplicitTermDates = ({String sourceTermId, String startsOn, String endsOn});
typedef ReviewedTermPlanRow = ({String sourceTermId, String label, String sourceStartsOn,
  String sourceEndsOn, String startsOn, String endsOn});
typedef _RecordedPlannedTerm = ({ReviewedTermPlanRow row, String generated});
typedef _TermOptionsSnapshot = ({String day, String timezone, List<ReviewedTermSource> rows});
typedef _TermPlanSnapshot = ({String day, String timezone, String fingerprint,
  String operation, List<ReviewedTermPlanRow> rows});

enum ReviewedTermCopyOutcome { notSent, uncertain, recorded }

// Only the exact native options GET can establish this receipt-only response.
final class _TermOptionsConflict implements Exception {}

final class ReviewedTermOptions {
  ReviewedTermOptions._(this._school,this._source,this._target,this._generation,
    this._epoch,this._tokenHash,this._snapshot);
  final SchoolMembership _school;
  final AcademicYear _source,_target;
  final int _generation,_epoch;
  final String _tokenHash;
  final _TermOptionsSnapshot _snapshot;
  String get reviewedSchoolDay => _snapshot.day;
  String get reviewedTimezone => _snapshot.timezone;
  List<ReviewedTermSource> get terms => _snapshot.rows;
}

final class ReviewedTermPlan {
  ReviewedTermPlan._(this._options,this._actor,this._snapshot);
  final ReviewedTermOptions _options;
  final String _actor;
  final _TermPlanSnapshot _snapshot;
  bool _attempted=false;
  List<ReviewedTermPlanRow> get terms => _snapshot.rows;
  String get reviewedSchoolDay => _snapshot.day;
  String get reviewedTimezone => _snapshot.timezone;
  String get expectedFingerprint => _snapshot.fingerprint;
  String get operationId => _snapshot.operation;
}

String _termPlanDate(Object? value) {
  if(value is! String||_parseLeaveDay(value)==null) {throw _invalid;}
  return value;
}

String _termPlanText(Object? raw) {
  final value=_comparisonText(raw,100);
  if(value.trim()!=value) {throw _invalid;}
  return value;
}

List<String> _termPlanFields(ReviewedTermPlanRow r) =>
  [r.sourceTermId,r.label,r.sourceStartsOn,r.sourceEndsOn,r.startsOn,r.endsOn];

List<ExplicitTermDates> _termPlanDates(List<ReviewedTermPlanRow> rows) =>
  rows.map((r)=>(sourceTermId:r.sourceTermId,startsOn:r.startsOn,endsOn:r.endsOn)).toList();

List<Map<String,String>> _termPlanBody(List<ExplicitTermDates> rows) =>
  rows.map((r)=>{'sourceTermId':r.sourceTermId,'startsOn':r.startsOn,'endsOn':r.endsOn}).toList();

bool _termPlanNonOverlap(List<ExplicitTermDates> rows) {
  final ordered=[...rows]..sort((a,b)=>a.startsOn.compareTo(b.startsOn));
  for(var i=0;i<ordered.length;i++){
    final row=ordered[i];
    if(row.startsOn.compareTo(row.endsOn)>0||
       (i>0&&ordered[i-1].endsOn.compareTo(row.startsOn)>=0)) {return false;}
  }
  return true;
}

bool _termPlanListEquals<T>(List<T> a,List<T> b) =>
  a.length==b.length&&List.generate(a.length,(i)=>a[i]==b[i]).every((v)=>v);

final class _TermCopyFence {
  _TermCopyFence(this.generation);
  final int generation;
  final Set<int> attempted = {};
  final int salt = Random.secure().nextInt(1 << 30);
  int key(String school, String target) => Object.hash(salt, school, target);
  // No eviction or reuse within the same session: exhaustion refuses further
  // confirmations but never blocks exact read-only receipt recovery.
  bool canAttempt(int key) => attempted.length < 256 && !attempted.contains(key);
  bool reserve(int key) => canAttempt(key) && attempted.add(key);
}
final _termCopyFences = Expando<_TermCopyFence>();

extension ReviewedTermCatalogueDirectory on SchoolDirectory {
  bool get reviewedTermPlanAvailable => _reviewedTermPlanEnabled;
  _TermCopyFence _termCopyFence() {
    var fence = _termCopyFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _TermCopyFence(_session.generation);
      _termCopyFences[this] = fence;
    }
    return fence;
  }

  void _termCatalogueScope(SchoolMembership school, AcademicYear source,
      AcademicYear target, CancelToken cancel) {
    if (!_reviewedTermPlanEnabled || !school.canPlanReviewedTermCatalogue) {throw _forbidden;}
    _comparisonCurrent(school, source, cancel);
    _comparisonCurrent(school, target, cancel);
    if (![school.id, source.id, target.id].every(TermCatalogueProof.exactId) ||
        source.id == target.id || !target.startsOn.isAfter(source.endsOn)) {throw _invalid;}
  }

  Future<void> _termCatalogueCurrent(SchoolMembership school, AcademicYear source,
      AcademicYear target, AccessLease lease, CancelToken request) async {
    _termCatalogueScope(school, source, target, request);
    if (!_session.isCurrent(lease) || (await _session.access()).token != lease.token) {throw _signedOut;}
    _termCatalogueScope(school, source, target, request);
    if (!_session.isCurrent(lease)) {throw _signedOut;}
  }

  Future<void> _termCatalogueAuthority(SchoolMembership school, AcademicYear source,
      AcademicYear target, AccessLease lease, CancelToken request) async {
    await _termCatalogueCurrent(school, source, target, lease, request);
    final members = await _readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _termCatalogueCurrent(school, source, target, lease, request);
    final exact=members.where((m)=>m.id==school.id);
    if (members.map((m)=>m.id).toSet().length!=members.length ||
        exact.length!=1 || !exact.single.canPlanReviewedTermCatalogue) {throw _forbidden;}
  }

  String _termCataloguePath(SchoolMembership s,AcademicYear a,AcademicYear b) =>
      '/api/v1/schools/${s.id}/academic-years/${a.id}/term-catalogue-plan/${b.id}';

  Future<String> _termCataloguePrivateWire(String path,SchoolMembership school,AcademicYear source,
      AcademicYear target,AccessLease lease,CancelToken request,{Map<String,Object?>? data,
        Map<String,dynamic>? query,bool allowCreated=false}) async {
    await _termCatalogueCurrent(school,source,target,lease,request);
    final reply=await _dio.request<ResponseBody>(path,data:data,queryParameters:query,
      cancelToken:request,options:Options(method:data==null?'GET':'POST',followRedirects:false,
        responseType:ResponseType.stream,receiveDataWhenStatusError:false,
        validateStatus:(code)=>code==200||(allowCreated&&code==201),
        contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
          'Accept':'application/json','Cache-Control':'no-store'}));
    await _termCatalogueCurrent(school,source,target,lease,request);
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
        _termCatalogueScope(school,source,target,request);
        if(!_session.isCurrent(lease)) {throw _signedOut;}
      },abort:request.cancel);
    if((encoding==null||encoding=='identity')&&reportedLength!=null&&int.parse(reportedLength)!=utf8.encode(raw).length) {throw _invalid;}
    await _termCatalogueCurrent(school,source,target,lease,request);
    return raw;
  }

  List<String> _termCatalogueYearFields(AcademicYear y) => [y.id,y.label,y.startsOn.toIso8601String().substring(0,10),y.endsOn.toIso8601String().substring(0,10)];


  bool _sameTermYears(AcademicYear a,AcademicYear b) =>
    _termPlanListEquals(_termCatalogueYearFields(a),_termCatalogueYearFields(b));

  void _termOptionsCurrent(ReviewedTermOptions options,SchoolMembership school,AccessLease lease) {
    if(!identical(options._school,school)||options._generation!=_session.generation||
       options._epoch!=_session.protectedReadEpoch||
       options._tokenHash!=TermCatalogueProof.bearerBinding(lease.token)) {throw _forbidden;}
  }

  bool _sameTermOptions(_TermOptionsSnapshot a,_TermOptionsSnapshot b) =>
    a.day==b.day&&a.timezone==b.timezone&&_termPlanListEquals(a.rows,b.rows);

  Future<_TermOptionsSnapshot> _readTermOptions(SchoolMembership school,AcademicYear source,
      AcademicYear target,AccessLease lease,CancelToken request) async {
    await _termCatalogueAuthority(school,source,target,lease,request);
    final String raw;
    try {
      raw=await _termCataloguePrivateWire('${_termCataloguePath(school,source,target)}/options',
        school,source,target,lease,request);
    } on DioException catch(e) {
      if(e.response?.statusCode==409||e.response?.statusCode==422) {throw _TermOptionsConflict();}
      rethrow;
    }
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(6,(key)=>switch(key){
      'schoolId'||'reviewedSchoolDay'||'reviewedTimezone'=>wire._string(),
      'source'||'target'=>wire._comparisonYear(source._discoveryScope,school.id),
      'terms'=>wire._comparisonArray(100,wire._reviewedTermSource),
      _=>throw _invalid,
    });
    wire._end();
    final rows=row['terms'] as List<ReviewedTermSource>;
    final left=row['source'] as AcademicYear,right=row['target'] as AcademicYear;
    final day=_termPlanDate(row['reviewedSchoolDay']),zone=_termPlanText(row['reviewedTimezone']);
    if(row['schoolId']!=school.id||!_sameTermYears(left,source)||!_sameTermYears(right,target)||
       !target.startsOn.isAfter(_parseLeaveDay(day)!)||rows.isEmpty||
       rows.map((r)=>r.label).toSet().length!=rows.length) {throw _invalid;}
    final compare=await compareAcademicConfiguration(school,source,target,cancel:request);
    await _termCatalogueCurrent(school,source,target,lease,request);
    if(!_sameTermYears(compare.source,source)||!_sameTermYears(compare.target,target)||
       compare.terms.length!=rows.length||compare.terms.any((r)=>r.status!=AcademicConfigurationStatus.sourceOnly||
         r.targetStartsOn!=null||r.targetEndsOn!=null)) {throw _invalid;}
    for(var i=0;i<rows.length;i++){
      final r=rows[i];
      if((i>0&&rows[i-1].id.compareTo(r.id)>=0)||
         _parseLeaveDay(r.startsOn)!.isBefore(source.startsOn)||_parseLeaveDay(r.endsOn)!.isAfter(source.endsOn)||
         !compare.terms.any((c)=>c.label==r.label&&c.sourceStartsOn==_parseLeaveDay(r.startsOn)&&
           c.sourceEndsOn==_parseLeaveDay(r.endsOn))) {throw _invalid;}
    }
    await _termCatalogueAuthority(school,source,target,lease,request);
    return (day:day,timezone:zone,rows:rows);
  }

  Future<({ReviewedTermOptions? options,bool receiptAvailable})> inspectReviewedTermPlan(
      SchoolMembership school,AcademicYear source,AcademicYear target,{required CancelToken cancel}) async {
    try {
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access();
        await _termCatalogueAuthority(school,source,target,lease,request);
        final _TermOptionsSnapshot snap;
        try{
          snap=await _readTermOptions(school,source,target,lease,request);
        }on _TermOptionsConflict{
          await _termCatalogueAuthority(school,source,target,lease,request);
          return (options:null,receiptAvailable:true);
        }
        final key=_termCopyFence().key(school.id,target.id);
        if(!_termCopyFence().canAttempt(key)) {return (options:null,receiptAvailable:true);}
        return (options:ReviewedTermOptions._(school,source,target,_session.generation,
          _session.protectedReadEpoch,TermCatalogueProof.bearerBinding(lease.token),snap),receiptAvailable:true);
      });
    }catch(_){return (options:null,receiptAvailable:false);}
  }

  List<ExplicitTermDates> _explicitTermPlan(ReviewedTermOptions options,List<ExplicitTermDates> dates){
    final rows=List<ExplicitTermDates>.unmodifiable(dates);
    if(rows.length!=options.terms.length||rows.isEmpty||rows.length>100||
       rows.map((r)=>r.sourceTermId).toSet().length!=rows.length) {throw _invalid;}
    for(final r in rows){
      final start=_parseLeaveDay(r.startsOn),end=_parseLeaveDay(r.endsOn);
      if(!options.terms.any((t)=>t.id==r.sourceTermId)||start==null||end==null||
         start.isBefore(options._target.startsOn)||end.isAfter(options._target.endsOn)||
         end.isBefore(start)) {throw _invalid;}
    }
    if(!_termPlanNonOverlap(rows)) {throw _invalid;}
    return rows;
  }

  Future<_TermPlanSnapshot> _reviewTermPlan(SchoolMembership school,ReviewedTermOptions options,
      List<ExplicitTermDates> dates,AccessLease lease,CancelToken request) async {
    final source=options._source,target=options._target;
    _termOptionsCurrent(options,school,lease);
    final plan=_explicitTermPlan(options,dates);
    final current=await _readTermOptions(school,source,target,lease,request);
    if(!_sameTermOptions(current,options._snapshot)) {throw _invalid;}
    final actor=TermCatalogueProof.actor(lease.token);
    await _termCatalogueAuthority(school,source,target,lease,request);
    final raw=await _termCataloguePrivateWire('${_termCataloguePath(school,source,target)}/review',
      school,source,target,lease,request,data:{'terms':_termPlanBody(plan)});
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(8,(key)=>switch(key){
      'schoolId'||'reviewedSchoolDay'||'reviewedTimezone'||'expectedFingerprint'||'operationId'=>wire._string(),
      'source'||'target'=>wire._comparisonYear(source._discoveryScope,school.id),
      'terms'=>wire._comparisonArray(100,wire._reviewedTermPlanRow),
      _=>throw _invalid,
    });
    wire._end();
    final rows=row['terms'] as List<ReviewedTermPlanRow>;
    final day=_termPlanDate(row['reviewedSchoolDay']),zone=_termPlanText(row['reviewedTimezone']);
    final fp=_field(row,'expectedFingerprint',64),op=_field(row,'operationId',36);
    if(row['schoolId']!=school.id||!_sameTermYears(row['source'] as AcademicYear,source)||
       !_sameTermYears(row['target'] as AcademicYear,target)||day!=current.day||zone!=current.timezone||
       rows.length!=current.rows.length||!TermCatalogueProof.exactFingerprint(fp)) {throw _invalid;}
    for(var i=0;i<rows.length;i++){
      final r=rows[i],t=current.rows[i];
      if(r.sourceTermId!=t.id||r.label!=t.label||r.sourceStartsOn!=t.startsOn||r.sourceEndsOn!=t.endsOn||
         !plan.contains((sourceTermId:r.sourceTermId,startsOn:r.startsOn,endsOn:r.endsOn))) {throw _invalid;}
    }
    if(TermCatalogueProof.fingerprint(actor,school.id,_termCatalogueYearFields(source),
        _termCatalogueYearFields(target),day,zone,rows.map(_termPlanFields).toList())!=fp||
       TermCatalogueProof.operation(actor,school.id,source.id,target.id,fp)!=op) {throw _invalid;}
    await _termCatalogueAuthority(school,source,target,lease,request);
    return (day:day,timezone:zone,fingerprint:fp,operation:op,rows:rows);
  }

  Future<ReviewedTermPlan> prepareReviewedTermPlan(SchoolMembership school,ReviewedTermOptions options,
      List<ExplicitTermDates> dates,{required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
    final lease=await _session.access();
    _termOptionsCurrent(options,school,lease);
    final key=_termCopyFence().key(school.id,options._target.id);
    if(!_termCopyFence().canAttempt(key)) {throw _forbidden;}
    final snapshot=await _reviewTermPlan(school,options,dates,lease,request);
    if(!_termCopyFence().canAttempt(key)) {throw _forbidden;}
    return ReviewedTermPlan._(options,TermCatalogueProof.actor(lease.token),snapshot);
  });

  List<_RecordedPlannedTerm> _termReceipt(String raw,SchoolMembership school,AcademicYear source,
      AcademicYear target,String actor,String day,String zone,String fp,String op,{ReviewedTermPlan? expected}){
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(8,(key)=>switch(key){
      'schoolId'||'sourceYearId'||'targetYearId'||'reviewedSchoolDay'||'reviewedTimezone'||'expectedFingerprint'||'operationId'=>wire._string(),
      'recordedTerms'=>wire._comparisonArray(100,wire._recordedTermPlanRow),
      _=>throw _invalid,
    });
    wire._end();
    final records=row['recordedTerms'] as List<_RecordedPlannedTerm>;
    final rows=records.map((r)=>r.row).toList();
    if(row['schoolId']!=school.id||row['sourceYearId']!=source.id||row['targetYearId']!=target.id||
       row['reviewedSchoolDay']!=day||row['reviewedTimezone']!=zone||row['expectedFingerprint']!=fp||
       row['operationId']!=op||records.isEmpty||rows.map((r)=>r.label).toSet().length!=rows.length||
       records.expand((r)=>[r.row.sourceTermId,r.generated]).toSet().length!=records.length*2||
       !_termPlanNonOverlap(_termPlanDates(rows))||
       (expected!=null&&!_termPlanListEquals(rows,expected.terms))) {throw _invalid;}
    for(var i=0;i<records.length;i++){
      final r=records[i],t=r.row;
      if((i>0&&rows[i-1].sourceTermId.compareTo(t.sourceTermId)>=0)||
         _parseLeaveDay(t.sourceStartsOn)!.isBefore(source.startsOn)||_parseLeaveDay(t.sourceEndsOn)!.isAfter(source.endsOn)||
         _parseLeaveDay(t.startsOn)!.isBefore(target.startsOn)||_parseLeaveDay(t.endsOn)!.isAfter(target.endsOn)||
         r.generated!=TermCatalogueProof.destination(actor,school.id,source.id,target.id,op,t.sourceTermId)) {throw _invalid;}
    }
    if(TermCatalogueProof.fingerprint(actor,school.id,_termCatalogueYearFields(source),_termCatalogueYearFields(target),
        day,zone,rows.map(_termPlanFields).toList())!=fp) {throw _invalid;}
    return records;
  }

  Future<List<_RecordedPlannedTerm>> _readTermReceipt(SchoolMembership school,AcademicYear source,AcademicYear target,
      AccessLease lease,CancelToken request,String day,String zone,String fp,String op,{ReviewedTermPlan? expected})async{
    final actor=TermCatalogueProof.actor(lease.token);
    await _termCatalogueAuthority(school,source,target,lease,request);
    if(_termPlanDate(day)!=day||_termPlanText(zone)!=zone||
       !target.startsOn.isAfter(_parseLeaveDay(day)!)||!TermCatalogueProof.exactFingerprint(fp)||
       TermCatalogueProof.operation(actor,school.id,source.id,target.id,fp)!=op) {throw _invalid;}
    final raw=await _termCataloguePrivateWire('${_termCataloguePath(school,source,target)}/receipts/$op',
      school,source,target,lease,request,query:{'reviewedSchoolDay':day,'reviewedTimezone':zone,'expectedFingerprint':fp});
    final rows=_termReceipt(raw,school,source,target,actor,day,zone,fp,op,expected:expected);
    await _termCatalogueAuthority(school,source,target,lease,request);
    return rows;
  }

  bool _sameTermReview(_TermPlanSnapshot a,_TermPlanSnapshot b)=>
    a.day==b.day&&a.timezone==b.timezone&&a.fingerprint==b.fingerprint&&a.operation==b.operation&&
    _termPlanListEquals(a.rows,b.rows);

  Future<ReviewedTermCopyOutcome> confirmReviewedTermPlan(SchoolMembership school,ReviewedTermPlan review,
      {required CancelToken cancel})async{
    if(review._attempted) {return ReviewedTermCopyOutcome.notSent;}
    review._attempted=true;
    var sent=false;
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        final lease=await _session.access(),options=review._options;
        final source=options._source,target=options._target;
        _termOptionsCurrent(options,school,lease);
        final key=_termCopyFence().key(school.id,target.id);
        if(!_termCopyFence().canAttempt(key)) {return ReviewedTermCopyOutcome.notSent;}
        final dates=_termPlanDates(review.terms);
        final fresh=await _reviewTermPlan(school,options,dates,lease,request);
        if(!_sameTermReview(fresh,review._snapshot)) {return ReviewedTermCopyOutcome.notSent;}
        await _termCatalogueAuthority(school,source,target,lease,request);
        if(!_termCopyFence().reserve(key)) {return ReviewedTermCopyOutcome.notSent;}
        sent=true;
        final raw=await _termCataloguePrivateWire('${_termCataloguePath(school,source,target)}/confirm',
          school,source,target,lease,request,allowCreated:true,data:{'reviewedSchoolDay':fresh.day,'reviewedTimezone':fresh.timezone,
            'expectedFingerprint':fresh.fingerprint,'operationId':fresh.operation,'terms':_termPlanBody(dates)});
        final posted=_termReceipt(raw,school,source,target,review._actor,fresh.day,fresh.timezone,fresh.fingerprint,fresh.operation,expected:review);
        final observed=await _readTermReceipt(school,source,target,lease,request,fresh.day,fresh.timezone,fresh.fingerprint,fresh.operation,expected:review);
        if(!_termPlanListEquals(posted,observed)) {throw _invalid;}
        return ReviewedTermCopyOutcome.recorded;
      });
    }catch(_){return sent?ReviewedTermCopyOutcome.uncertain:ReviewedTermCopyOutcome.notSent;}
  }

  Future<ReviewedTermCopyOutcome> checkReviewedTermPlanReceipt(SchoolMembership school,ReviewedTermPlan review,
      {required CancelToken cancel})async{
    try{return await _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _session.access(),options=review._options,snap=review._snapshot;
      _termOptionsCurrent(options,school,lease);
      await _readTermReceipt(school,options._source,options._target,lease,request,snap.day,snap.timezone,snap.fingerprint,snap.operation,expected:review);
      return ReviewedTermCopyOutcome.recorded;
    });}catch(_){return ReviewedTermCopyOutcome.uncertain;}
  }

  Future<ReviewedTermCopyOutcome> checkKnownTermPlanReceipt(SchoolMembership school,AcademicYear source,AcademicYear target,
      String day,String zone,String fp,String op,{required CancelToken cancel})async{
    try{return await _withStaffFollowupTransport(cancel,(request)async{
      final lease=await _session.access();
      await _readTermReceipt(school,source,target,lease,request,day,zone,fp,op);
      return ReviewedTermCopyOutcome.recorded;
    });}catch(_){return ReviewedTermCopyOutcome.uncertain;}
  }
}

extension _ReviewedTermPlanWire on _StaffCategoryWire {
  ReviewedTermSource _reviewedTermSource(){
    final row=_object(4,(k)=>switch(k){'id'||'label'||'startsOn'||'endsOn'=>_string(),_=>throw _invalid});
    final start=_termPlanDate(row['startsOn']),end=_termPlanDate(row['endsOn']);
    if(start.compareTo(end)>0) {throw _invalid;}
    return (id:_comparisonId(row['id']),label:_termPlanText(row['label']),startsOn:start,endsOn:end);
  }
  ReviewedTermPlanRow _termRow(Map<String,Object?> row){
    final a=_termPlanDate(row['sourceStartsOn']),b=_termPlanDate(row['sourceEndsOn']),
      c=_termPlanDate(row['startsOn']),d=_termPlanDate(row['endsOn']);
    if(a.compareTo(b)>0||c.compareTo(d)>0) {throw _invalid;}
    return (sourceTermId:_comparisonId(row['sourceTermId']),label:_termPlanText(row['label']),
      sourceStartsOn:a,sourceEndsOn:b,startsOn:c,endsOn:d);
  }
  ReviewedTermPlanRow _reviewedTermPlanRow()=>_termRow(
    _object(6,(k)=>switch(k){
      'sourceTermId'||'label'||'sourceStartsOn'||'sourceEndsOn'||'startsOn'||'endsOn'=>_string(),_=>throw _invalid}));
  _RecordedPlannedTerm _recordedTermPlanRow(){
    final row=_object(7,(k)=>switch(k){
      'sourceTermId'||'generatedTermId'||'label'||'sourceStartsOn'||'sourceEndsOn'||'startsOn'||'endsOn'=>_string(),_=>throw _invalid});
    final generated=_comparisonId(row['generatedTermId']),term=_termRow(row);
    if(generated==term.sourceTermId) {throw _invalid;}
    return (row:term,generated:generated);
  }
}
