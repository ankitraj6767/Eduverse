part of 'school_directory.dart';

typedef _ReportAuthorScope = (SchoolDirectory,SchoolMembership,int,int);
typedef _ReportAuthorContext = ({String classId,String classLabel,String section,String studentName,
  String termLabel,DateTime startsOn,DateTime endsOn});
typedef _ReportAuthorSection = ({String kind,String heading});
typedef _ReportAuthorExam = ({String id,int markVersion,String examTitle,String subjectLabel,
  String status,int? points,int maximum,String? grade});
typedef _ReportAuthorAttendance = ({String status,int recordedDays});

enum ReportDraftAuthorOutcome {notSent,uncertain,recorded,observed}

final class ReportAuthorCohort {
  const ReportAuthorCohort._(this._scope,this._lease,this._year,this._term,this._class,
    this.yearLabel,this.termLabel,this.classLabel,this.section);
  final _ReportAuthorScope _scope;
  final AccessLease _lease;
  final String _year,_term,_class;
  final String yearLabel,termLabel,classLabel,section;
  String get _cursor=>'$_term~$_class';
}
final class ReportAuthorLearner {
  const ReportAuthorLearner._(this._cohort,this._id,this.name);
  final ReportAuthorCohort _cohort;
  final String _id,name;
}
typedef ReportAuthorCohortPage=({List<ReportAuthorCohort> rows,ReportAuthorCohort? next});
typedef ReportAuthorLearnerPage=({List<ReportAuthorLearner> rows,ReportAuthorLearner? next});
final class ReportAuthorTemplatePage {
  const ReportAuthorTemplatePage._(this._scope,this._lease,this.rows,this.next);
  final _ReportAuthorScope _scope;
  final AccessLease _lease;
  final List<StaffReportTemplate> rows;
  final StaffReportTemplatesCursor? next;
}
final class ReportAuthorTemplate {
  const ReportAuthorTemplate._(this._page,this._template,this.sections);
  final ReportAuthorTemplatePage _page;
  final StaffReportTemplate _template;
  final List<StaffReportSection> sections;
  String get label=>_template.label;
  int get version=>_template.version;
}
final class _ReportAuthorSnapshot {
  const _ReportAuthorSnapshot(this.id,this.templateId,this.cardRevision,this.version,
    this.studentName,this.classLabel,this.section,this.termLabel,this.templateLabel,
    this.sections,this.exams,this.attendance,this.teacher,this.principal);
  final String id,templateId,studentName,classLabel,section,termLabel,templateLabel;
  final int cardRevision,version;
  final List<_ReportAuthorSection> sections;
  final List<_ReportAuthorExam> exams;
  final List<_ReportAuthorAttendance> attendance;
  final String? teacher,principal;
  bool immutableEquals(_ReportAuthorSnapshot other)=>id==other.id&&templateId==other.templateId&&
    version==other.version&&studentName==other.studentName&&classLabel==other.classLabel&&
    section==other.section&&termLabel==other.termLabel&&templateLabel==other.templateLabel&&
    _reportAuthorEqual(sections,other.sections)&&_reportAuthorEqual(exams,other.exams)&&
    _reportAuthorEqual(attendance,other.attendance)&&teacher==other.teacher&&principal==other.principal;
}
bool _reportAuthorEqual<T>(List<T> a,List<T> b){
  if(a.length!=b.length)return false;
  for(var i=0;i<a.length;i++){if(a[i]!=b[i])return false;}
  return true;
}
final class ReportAuthorBasis {
  const ReportAuthorBasis._(this.learner,this._context,this._snapshot,this.canApprovePrincipal);
  final ReportAuthorLearner learner;
  final _ReportAuthorContext _context;
  final _ReportAuthorSnapshot? _snapshot;
  final bool canApprovePrincipal;
  int get currentRevision=>_snapshot?.cardRevision??0;
  String? get priorTeacherRemarks=>_snapshot?.teacher;
  String? get priorPrincipalRemarks=>_snapshot?.principal;
  String? get priorTemplateLabel=>_snapshot?.templateLabel;
  int get priorCapturedExamCount=>_snapshot?.exams.length??0;
  int get priorCapturedAttendanceCategoryCount=>_snapshot?.attendance.length??0;
  DateTime get startsOn=>_context.startsOn;
  DateTime get endsOn=>_context.endsOn;
}
final class ReportAuthorProposal {
  const ReportAuthorProposal._(this.basis,this.template,this.teacher,this.principal);
  final ReportAuthorBasis basis;
  final ReportAuthorTemplate template;
  final String? teacher,principal;
  bool get _needsApproval=>basis.priorPrincipalRemarks!=null||principal!=null;
  static ReportAuthorProposal? prepare(ReportAuthorBasis basis,ReportAuthorTemplate template,
      String teacher,String principal){
    try{
      if(template._page._scope!=basis.learner._cohort._scope||
          template._page._lease.token!=basis.learner._cohort._lease.token||
          basis.currentRevision>=9007199254740991){
        throw _forbidden;
      }
      final a=_reportAuthorRemark(teacher),b=_reportAuthorRemark(principal);
      final sections=template.sections.map((s)=>s.kind).toSet();
      if((a!=null&&!sections.contains(StaffReportSectionKind.teacherRemarks))||
          (b!=null&&!sections.contains(StaffReportSectionKind.principalRemarks))||
          ((basis.priorPrincipalRemarks!=null||b!=null)&&!basis.canApprovePrincipal)) {
        return null;
      }
      return ReportAuthorProposal._(basis,template,a,b);
    }on DirectoryFailure{return null;}
  }
}
final class ReviewedReportAuthorDraft {
  ReviewedReportAuthorDraft._(this._proposal,this._epoch);
  ReportAuthorProposal? _proposal;
  final Object _epoch;
  Object? _owner;
  _ReportAuthorSnapshot? _receipt;
  int _highestRevision=0;
  bool _started=false,_immutableConflict=false;
  bool get mayCheck=>_proposal!=null&&_owner!=null&&!_immutableConflict;
  bool get hasContradictoryObservation=>_immutableConflict;
  void forget(){_proposal=null;_receipt=null;}
}
final class _ReportAuthorFence {
  _ReportAuthorFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final epochs=<int,Object>{},pending=<int,Object>{};
  int key(SchoolMembership school,ReportAuthorLearner learner)=>Object.hash(salt,school.id,
    learner._cohort._year,learner._cohort._term,learner._id);
  Object? epoch(int key){
    if(epochs.containsKey(key))return epochs[key];
    if(epochs.length>=2048)return null;
    return epochs[key]=Object();
  }
  Object? claim(int key,Object expected){
    if(!identical(epochs[key],expected)||pending.containsKey(key))return null;
    final owner=Object();pending[key]=owner;epochs[key]=Object();return owner;
  }
  void finish(int key,Object? owner){if(owner!=null&&identical(pending[key],owner))pending.remove(key);}
}
final _reportAuthorFences=Expando<_ReportAuthorFence>();
final _authorControls=RegExp(r'[\p{Cc}\p{Cf}\p{Cs}]',unicode:true);

String _reportAuthorText(Object? v,int max,{bool blank=false}){
  if(v is! String||v.length>max||(!blank&&v.trim().isEmpty)||_authorControls.hasMatch(v))throw _invalid;
  return v;
}
// Match Java String.strip; preserve NBSP and exact normalized content. Reject
// malformed surrogates and forbidden controls, allowing only LF/CR in remarks.
String? _reportAuthorRemark(String raw){
  if(raw.length>1600||_authorControls.hasMatch(raw.replaceAll(RegExp(r'[\r\n]'),'')))throw _invalid;
  bool gap(int c)=>(c>=9&&c<=13)||(c>=28&&c<=32)||c==0x1680||
    (c>=0x2000&&c<=0x2006)||(c>=0x2008&&c<=0x200a)||c==0x2028||
    c==0x2029||c==0x205f||c==0x3000;
  final units=raw.codeUnits;
  var start=0,end=units.length;
  while(start<end&&gap(units[start])){start++;}
  while(end>start&&gap(units[end-1])){end--;}
  return start==end?null:raw.substring(start,end);
}
String? _reportAuthorStoredRemark(Object? value){
  if(identical(value,_staffClaimNull))return null;
  if(value is! String||_reportAuthorRemark(value)!=value)throw _invalid;
  return value;
}

const _reportAuthorMax=512*1024;
({bool identity,int? length}) _reportAuthorEnvelope(Headers headers,int max,bool absent){
  List<String> values(String name)=>headers.map.entries.where((e)=>e.key.toLowerCase()==name)
    .expand((e)=>e.value).toList();
  final cache=values('cache-control').expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList();
  final age=values('age'),encoding=values('content-encoding'),length=values('content-length');
  final coding=encoding.length==1?encoding.single.trim().toLowerCase():null;
  final advertised=length.length==1?length.single.trim():null;
  const privateDirectives={'no-store','private','no-cache','max-age=0','must-revalidate'};
  if((absent?(!cache.contains('no-store')||!cache.every(privateDirectives.contains)||values('content-range').isNotEmpty||
      (coding!=null&&coding!='identity')):!_staffFollowupPrivateReceipt(headers))||
      cache.toSet().length!=cache.length||age.length>1||(age.isNotEmpty&&age.single.trim()!='0')||
      encoding.length>1||(coding!=null&&!['identity','gzip'].contains(coding))||length.length>1||
      (advertised!=null&&(RegExp(r'^(0|[1-9][0-9]{0,6})$').stringMatch(advertised)!=advertised||
        int.parse(advertised)>max))){
    throw _invalid;
  }
  return(identity:coding==null||coding=='identity',length:advertised==null?null:int.parse(advertised));
}
bool _reportAuthorMarker(Headers headers){
  final values=headers.map.entries.where((e)=>e.key.toLowerCase()=='x-eduverse-report-draft-scope')
    .expand((e)=>e.value).toList();
  return values.length==1&&values.single=='current-v1';
}

extension ReportDraftAuthorDirectory on SchoolDirectory {
  bool canAuthorReportDraft(SchoolMembership school)=>school.permissions.contains('reports.cards.draft')&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  _ReportAuthorScope _reportAuthorScope(SchoolMembership school)=>
    (this,school,_session.generation,_session.protectedReadEpoch);
  _ReportAuthorFence _reportAuthorFence(){
    var fence=_reportAuthorFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportAuthorFence(_session.generation);_reportAuthorFences[this]=fence;
    }
    return fence;
  }
  void _authorCurrent(SchoolMembership school,_ReportAuthorScope scope,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrent(lease))throw _signedOut;
    if(!canAuthorReportDraft(school)||scope!=_reportAuthorScope(school))throw _forbidden;
  }
  Future<void> _authorLive(SchoolMembership school,_ReportAuthorScope scope,AccessLease lease,CancelToken cancel)async{
    _authorCurrent(school,scope,lease,cancel);
    try{if((await _session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    _authorCurrent(school,scope,lease,cancel);
  }
  Future<bool> _authorProve(SchoolMembership school,_ReportAuthorScope scope,AccessLease lease,
      CancelToken cancel,{bool approve=false})async{
    await _authorLive(school,scope,lease,cancel);
    final memberships=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await _authorLive(school,scope,lease,cancel);
    final exact=memberships.where((m)=>m.id==school.id);
    if(memberships.map((m)=>_comparisonId(m.id)).toSet().length!=memberships.length||
        exact.length!=1||!exact.single.permissions.contains('reports.cards.draft')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
    final allowed=school.permissions.contains('reports.cards.approve')&&exact.single.permissions.contains('reports.cards.approve');
    if(approve&&!allowed)throw _forbidden;
    return allowed;
  }
  Future<String?> _authorWire(SchoolMembership school,_ReportAuthorScope scope,AccessLease lease,CancelToken cancel,
      String path,{Map<String,Object>? query,Map<String,Object?>? data,bool marker=false,bool missing=false,
      int max=_reportAuthorMax,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await _authorLive(school,scope,lease,cancel);
      beforeSend?.call();
      final reply=await _dio.request<ResponseBody>(path,queryParameters:query,data:data,cancelToken:cancel,
        options:Options(method:data==null?'GET':'PUT',responseType:ResponseType.stream,
          contentType:data==null?null:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(s)=>s==200||(missing&&s==404),
          headers:{'Authorization':'Bearer ${lease.token}','Cache-Control':'no-store','Accept':'application/json'}));
      remaining=reply.data;
      await _authorLive(school,scope,lease,cancel);
      final absent=reply.statusCode==404;
      if((marker||absent)&&!_reportAuthorMarker(reply.headers))throw _invalid;
      final envelope=_reportAuthorEnvelope(reply.headers,max,absent),body=remaining;
      if(body==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:absent?1:max,
        ensureCurrent:()=>_authorCurrent(school,scope,lease,cancel),abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      if(absent&&raw.isNotEmpty)throw _invalid;
      await _authorLive(school,scope,lease,cancel);
      return absent?null:raw;
    }on DioException catch(error){
      await _authorLive(school,scope,lease,cancel);
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
  Future<ReportAuthorCohortPage> reportAuthorCohorts(SchoolMembership school,{ReportAuthorCohort? after,
      required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!canAuthorReportDraft(school))throw _forbidden;
      _comparisonId(school.id);
      final scope=_reportAuthorScope(school),lease=after?._lease??await _session.access();
      if(after!=null&&after._scope!=scope)throw _forbidden;
      await _authorProve(school,scope,lease,request);
      final raw=await _authorWire(school,scope,lease,request,
        '/api/v1/schools/${school.id}/report-card-cohorts',
        query:{'limit':15,'after':?after?._cursor},max:65536);
      if(raw==null)throw _invalid;
      final wire=_StaffCategoryWire(raw);
      var prior=after?._cursor;
      final rows=wire._comparisonArray(15,(){
        final row=wire._object(8,(key)=>switch(key){
          'cursor'||'yearId'||'yearLabel'||'termId'||'termLabel'||'classId'||'classLabel'||'section'=>wire._string(),
          _=>throw _invalid,
        });
        final y=_comparisonId(row['yearId']),t=_comparisonId(row['termId']),c=_comparisonId(row['classId']);
        final cursor='$t~$c';
        final preceding=prior;
        if(row['cursor']!=cursor||(preceding!=null&&cursor.compareTo(preceding)<=0))throw _invalid;
        prior=cursor;
        return ReportAuthorCohort._(scope,lease,y,t,c,_reportAuthorText(row['yearLabel'],100),
          _reportAuthorText(row['termLabel'],100),_reportAuthorText(row['classLabel'],100),
          _reportAuthorText(row['section'],80,blank:true));
      });
      wire._end();await _authorProve(school,scope,lease,request);
      return(rows:List<ReportAuthorCohort>.unmodifiable(rows),next:rows.length==15?rows.last:null);
    });
  Future<ReportAuthorLearnerPage> reportAuthorLearners(SchoolMembership school,ReportAuthorCohort cohort,
      {ReportAuthorLearner? after,required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(after!=null&&!identical(after._cohort,cohort))throw _forbidden;
      final scope=cohort._scope,lease=cohort._lease;
      await _authorProve(school,scope,lease,request);
      final raw=await _authorWire(school,scope,lease,request,
        '/api/v1/schools/${school.id}/academic-years/${cohort._year}/terms/${cohort._term}/classes/${cohort._class}/report-card-roster',
        query:{'limit':15,'after':?after?._id},max:65536);
      if(raw==null)throw _invalid;
      final wire=_StaffCategoryWire(raw);
      var prior=after?._id;
      final rows=wire._comparisonArray(15,(){
        final row=wire._object(2,(key)=>switch(key){
          'studentId'||'studentName'=>wire._string(),_=>throw _invalid,
        });
        final id=_comparisonId(row['studentId']);
        final preceding=prior;
        if(preceding!=null&&id.compareTo(preceding)<=0)throw _invalid;
        prior=id;
        return ReportAuthorLearner._(cohort,id,_reportAuthorText(row['studentName'],160));
      });
      wire._end();await _authorProve(school,scope,lease,request);
      return(rows:List<ReportAuthorLearner>.unmodifiable(rows),next:rows.length==15?rows.last:null);
    });
  Future<ReportAuthorTemplatePage> reportAuthorTemplates(SchoolMembership school,ReportAuthorLearner learner,
      {ReportAuthorTemplatePage? after,required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      final scope=learner._cohort._scope,lease=learner._cohort._lease;
      if(after!=null&&(after._scope!=scope||after._lease.token!=lease.token||after.next==null))throw _forbidden;
      await _authorProve(school,scope,lease,request);
      final raw=await _authorWire(school,scope,lease,request,
        '/api/v1/schools/${school.id}/report-card-templates',
        query:{'limit':15,'after':?after?.next?._id},max:49152);
      if(raw==null)throw _invalid;
      final rows=_TemplateWire(raw).summaries(_templateScope(school));
      var previous=after?.next?._id;
      for(final row in rows){
        _comparisonId(row._id);
        if(previous!=null&&row._id.compareTo(previous)<=0)throw _invalid;
        previous=row._id;
      }
      await _authorProve(school,scope,lease,request);
      return ReportAuthorTemplatePage._(scope,lease,List.unmodifiable(rows),
        rows.length==15?StaffReportTemplatesCursor._(_templateScope(school),rows.last._id):null);
    });
  Future<ReportAuthorTemplate> reportAuthorTemplate(SchoolMembership school,ReportAuthorTemplatePage page,
      StaffReportTemplate template,{required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!page.rows.contains(template))throw _forbidden;
      await _authorProve(school,page._scope,page._lease,request);
      final sections=await _authorTemplateSections(school,page._scope,page._lease,template,request);
      await _authorProve(school,page._scope,page._lease,request);
      return ReportAuthorTemplate._(page,template,sections);
    });
  Future<List<StaffReportSection>> _authorTemplateSections(SchoolMembership school,_ReportAuthorScope scope,
      AccessLease lease,StaffReportTemplate template,CancelToken request)async{
    if(template._scope!=_templateScope(school))throw _forbidden;
    final raw=await _authorWire(school,scope,lease,request,
      '/api/v1/schools/${school.id}/report-card-templates/${_comparisonId(template._id)}',max:49152);
    if(raw==null)throw _invalid;
    final rows=_TemplateWire(raw).sections(template);
    for(final row in rows){_reportAuthorText(row.heading,90);}
    return rows;
  }
  String _authorPath(SchoolMembership school,ReportAuthorLearner learner)=>
    '/api/v1/schools/${school.id}/academic-years/${learner._cohort._year}/terms/${learner._cohort._term}/students/${learner._id}/report-card';
  Future<_ReportAuthorContext> _authorContext(SchoolMembership school,ReportAuthorLearner learner,CancelToken request)async{
    final cohort=learner._cohort;
    final raw=await _authorWire(school,cohort._scope,cohort._lease,request,
      '${_authorPath(school,learner)}/context',marker:true,max:8192);
    if(raw==null)throw _invalid;
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(7,(key)=>switch(key){
      'classId'||'classLabel'||'section'||'studentName'||'termLabel'||'startsOn'||'endsOn'=>wire._string(),
      _=>throw _invalid,
    });
    wire._end();
    final start=_date(row,'startsOn'),end=_date(row,'endsOn');
    final found=(classId:_comparisonId(row['classId']),classLabel:_reportAuthorText(row['classLabel'],100),
      section:_reportAuthorText(row['section'],80,blank:true),studentName:_reportAuthorText(row['studentName'],160),
      termLabel:_reportAuthorText(row['termLabel'],100),startsOn:start,endsOn:end);
    if(found.classId!=cohort._class||found.classLabel!=cohort.classLabel||found.section!=cohort.section||
        found.studentName!=learner.name||found.termLabel!=cohort.termLabel||end.isBefore(start)){
      throw _forbidden;
    }
    return found;
  }
  Future<_ReportAuthorSnapshot?> _authorSnapshot(SchoolMembership school,ReportAuthorLearner learner,
      CancelToken request,{int? version})async{
    final cohort=learner._cohort;
    final raw=await _authorWire(school,cohort._scope,cohort._lease,request,_authorPath(school,learner),
      query:version==null?null:{'version':version},marker:true,missing:version==null);
    if(raw==null)return null;
    final result=_parseReportAuthorSnapshot(raw);
    if(version==null?result.cardRevision!=result.version:result.version!=version)throw _invalid;
    return result;
  }
  bool _authorMatchesContext(_ReportAuthorSnapshot record,_ReportAuthorContext context)=>
    record.studentName==context.studentName&&record.classLabel==context.classLabel&&
    record.section==context.section&&record.termLabel==context.termLabel;
  Future<ReportAuthorBasis> reportAuthorBasis(SchoolMembership school,ReportAuthorLearner learner,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      final cohort=learner._cohort;
      final initialApprove=await _authorProve(school,cohort._scope,cohort._lease,request);
      final context=await _authorContext(school,learner,request);
      final snapshot=await _authorSnapshot(school,learner,request);
      if(snapshot!=null&&!_authorMatchesContext(snapshot,context))throw _forbidden;
      if(await _authorContext(school,learner,request)!=context)throw _forbidden;
      final finalApprove=await _authorProve(school,cohort._scope,cohort._lease,request);
      return ReportAuthorBasis._(learner,context,snapshot,initialApprove&&finalApprove);
    });
  Future<void> _authorFreshProposal(SchoolMembership school,ReportAuthorProposal proposal,CancelToken request)async{
    final b=proposal.basis,l=b.learner,c=l._cohort,t=proposal.template;
    await _authorProve(school,c._scope,c._lease,request,approve:proposal._needsApproval);
    if(await _authorContext(school,l,request)!=b._context)throw _forbidden;
    final current=await _authorSnapshot(school,l,request),prior=b._snapshot;
    if(prior==null?current!=null:current==null||current.cardRevision!=prior.cardRevision||!current.immutableEquals(prior)){
      throw _forbidden;
    }
    final sections=await _authorTemplateSections(school,c._scope,c._lease,t._template,request);
    if(!_reportAuthorEqual(sections.map((s)=>(s.kind,s.heading)).toList(),
        t.sections.map((s)=>(s.kind,s.heading)).toList())||
        await _authorContext(school,l,request)!=b._context){
      throw _forbidden;
    }
    await _authorProve(school,c._scope,c._lease,request,approve:proposal._needsApproval);
  }
  Future<ReviewedReportAuthorDraft> reviewReportAuthorDraft(SchoolMembership school,ReportAuthorProposal proposal,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      final fence=_reportAuthorFence(),key=fence.key(school,proposal.basis.learner),epoch=fence.epoch(key);
      if(epoch==null||fence.pending.containsKey(key))throw _forbidden;
      await _authorFreshProposal(school,proposal,request);
      if(!identical(fence,_reportAuthorFence())||!identical(fence.epoch(key),epoch)||fence.pending.containsKey(key)){
        throw _forbidden;
      }
      return ReviewedReportAuthorDraft._(proposal,epoch);
    });
  bool canConfirmReportAuthorDraft(SchoolMembership school,ReviewedReportAuthorDraft review){
    final p=review._proposal;
    if(p==null||review._started||!canAuthorReportDraft(school)||
        !_session.isCurrent(p.basis.learner._cohort._lease)||
        p.basis.learner._cohort._scope!=_reportAuthorScope(school)){
      return false;
    }
    final fence=_reportAuthorFence(),key=fence.key(school,p.basis.learner);
    return !fence.pending.containsKey(key)&&identical(fence.epoch(key),review._epoch);
  }
  bool _authorMatchesIntent(ReportAuthorProposal p,_ReportAuthorSnapshot record){
    final b=p.basis,t=p.template,prior=b._snapshot;
    return record.version==b.currentRevision+1&&record.cardRevision>=record.version&&
      (prior==null||record.id==prior.id)&&record.templateId==t._template._id&&
      _authorMatchesContext(record,b._context)&&record.templateLabel==t.label&&
      record.teacher==p.teacher&&record.principal==p.principal&&
      _reportAuthorEqual(record.sections,t.sections.map((s)=>(kind:switch(s.kind){
        StaffReportSectionKind.examResults=>'EXAM_RESULTS',StaffReportSectionKind.attendanceSummary=>'ATTENDANCE_SUMMARY',
        StaffReportSectionKind.teacherRemarks=>'TEACHER_REMARKS',StaffReportSectionKind.principalRemarks=>'PRINCIPAL_REMARKS',
      },heading:s.heading)).toList());
  }
  Future<bool> _authorRecorded(ReportAuthorProposal p,SchoolMembership school,ReviewedReportAuthorDraft review,CancelToken request)async{
    final b=p.basis,l=b.learner,c=l._cohort;
    await _authorProve(school,c._scope,c._lease,request,approve:p._needsApproval);
    if(await _authorContext(school,l,request)!=b._context)throw _forbidden;
    final record=await _authorSnapshot(school,l,request,version:b.currentRevision+1);
    if(record==null||await _authorContext(school,l,request)!=b._context)throw _forbidden;
    await _authorProve(school,c._scope,c._lease,request,approve:p._needsApproval);
    if(!identical(review._proposal,p))throw _forbidden;
    final knownCard=review._receipt?.id??b._snapshot?.id;
    if(knownCard!=null&&record.id!=knownCard)return false;
    // A structurally valid, currently authorized observation of this exact
    // immutable version cannot later change its contents. Do not release the
    // retained operation fence if a subsequent response appears to regress.
    if(!_authorMatchesIntent(p,record)||
        (review._receipt!=null&&!record.immutableEquals(review._receipt!))){
      review._immutableConflict=true;
      return false;
    }
    if(review._immutableConflict||record.cardRevision<review._highestRevision)return false;
    review._highestRevision=record.cardRevision;
    return true;
  }
  Future<ReportDraftAuthorOutcome> confirmReportAuthorDraft(SchoolMembership school,ReviewedReportAuthorDraft review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!canConfirmReportAuthorDraft(school,review))return ReportDraftAuthorOutcome.notSent;
    review._started=true;
    final b=p.basis,l=b.learner,c=l._cohort,fence=_reportAuthorFence(),key=fence.key(school,l);
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _authorFreshProposal(school,p,request);
        final raw=await _authorWire(school,c._scope,c._lease,request,_authorPath(school,l),marker:true,
          data:{'templateId':p.template._template._id,'expectedRevision':b.currentRevision,
            'teacherRemarks':p.teacher,'principalRemarks':p.principal},beforeSend:(){
            if(!identical(review._proposal,p)||!identical(fence,_reportAuthorFence()))throw _forbidden;
            final owner=fence.claim(key,review._epoch);
            if(owner==null)throw _forbidden;
            review._owner=owner;
          });
        if(raw==null)throw _invalid;
        final receipt=_parseReportAuthorSnapshot(raw);
        if(receipt.cardRevision!=receipt.version||!_authorMatchesIntent(p,receipt))throw _invalid;
        review._receipt=receipt;review._highestRevision=receipt.cardRevision;
        if(!(await _authorRecorded(p,school,review,request))||
            !identical(review._proposal,p)||!identical(fence,_reportAuthorFence())){
          throw _invalid;
        }
        fence.finish(key,review._owner);
        return ReportDraftAuthorOutcome.recorded;
      });
    }catch(_){return review._owner==null?ReportDraftAuthorOutcome.notSent:ReportDraftAuthorOutcome.uncertain;}
  }
  Future<ReportDraftAuthorOutcome> checkReportAuthorDraft(SchoolMembership school,ReviewedReportAuthorDraft review,
      {required CancelToken cancel})async{
    final p=review._proposal,owner=review._owner;
    if(p==null||owner==null||review._immutableConflict)return ReportDraftAuthorOutcome.uncertain;
    final fence=_reportAuthorFence(),key=fence.key(school,p.basis.learner);
    if(!identical(fence.pending[key],owner))return ReportDraftAuthorOutcome.uncertain;
    try{
      final ok=await _withStaffFollowupTransport(cancel,(request)=>_authorRecorded(p,school,review,request));
      if(!ok||!identical(review._proposal,p)||!identical(fence,_reportAuthorFence()))throw _invalid;
      fence.finish(key,owner);
      return ReportDraftAuthorOutcome.observed;
    }catch(_){return ReportDraftAuthorOutcome.uncertain;}
  }
}

_ReportAuthorSnapshot _parseReportAuthorSnapshot(String raw){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(5,(key)=>switch(key){
    'id'||'templateId'=>wire._string(),'cardRevision'||'version'=>wire._revision(),
    'content'=>wire._object(10,(field)=>switch(field){
      'studentName'||'classLabel'||'section'||'termLabel'||'templateLabel'=>wire._string(),
      'sections'=>wire._comparisonArray(4,()=>wire._object(2,(key)=>switch(key){
        'kind'||'heading'=>wire._string(),_=>throw _invalid,
      })),
      'exams'=>wire._comparisonArray(100,()=>wire._object(8,(key)=>switch(key){
        'examId'||'examTitle'||'subjectLabel'||'status'=>wire._string(),
        'markVersion'=>wire._revision(),'points'=>_nullableMarkField(wire,()=>_readMarkPoints(wire)),
        'maximumPoints'=>_readMarkPoints(wire),'gradeLabel'=>wire._staffClaimOptionalString(),_=>throw _invalid,
      })),
      'attendance'=>wire._comparisonArray(4,()=>wire._object(2,(key)=>switch(key){
        'status'=>wire._string(),'recordedDays'=>wire._revision(),_=>throw _invalid,
      })),
      'teacherRemarks'||'principalRemarks'=>wire._staffClaimOptionalString(),_=>throw _invalid,
    }),_=>throw _invalid,
  });
  wire._end();
  final id=_comparisonId(row['id']),template=_comparisonId(row['templateId']),
    revision=row['cardRevision'] as int,version=row['version'] as int;
  if(version<1||revision<version)throw _invalid;
  final content=row['content'] as Map<String,Object?>;
  final kinds=<String>{};
  final sections=(content['sections'] as List<Map<String,Object?>>).map((s){
    final kind=s['kind'] as String;
    if(!['EXAM_RESULTS','ATTENDANCE_SUMMARY','TEACHER_REMARKS','PRINCIPAL_REMARKS'].contains(kind)||!kinds.add(kind))throw _invalid;
    return(kind:kind,heading:_reportAuthorText(s['heading'],90));
  }).toList(growable:false);
  if(sections.isEmpty)throw _invalid;
  final examIds=<String>{};
  final exams=(content['exams'] as List<Map<String,Object?>>).map((e){
    final exam=_comparisonId(e['examId']),markVersion=e['markVersion'] as int,
      status=e['status'] as String,max=e['maximumPoints'] as int;
    final points=e['points'] is int?e['points'] as int:null;
    final grade=identical(e['gradeLabel'],_staffClaimNull)?null:_reportAuthorText(e['gradeLabel'],80);
    if(!kinds.contains('EXAM_RESULTS')||!examIds.add(exam)||markVersion<1||max<1||
        !['SCORED','ABSENT','EXEMPT'].contains(status)||(status=='SCORED')!=(points!=null)||
        (points!=null&&points>max)||(points==null&&grade!=null)){
      throw _invalid;
    }
    return(id:exam,markVersion:markVersion,examTitle:_reportAuthorText(e['examTitle'],140),
      subjectLabel:_reportAuthorText(e['subjectLabel'],100),status:status,points:points,maximum:max,grade:grade);
  }).toList(growable:false);
  final attendanceKinds=<String>{};
  final attendance=(content['attendance'] as List<Map<String,Object?>>).map((a){
    final status=a['status'] as String,days=a['recordedDays'] as int;
    if(!kinds.contains('ATTENDANCE_SUMMARY')||!['PRESENT','ABSENT','LATE','EXCUSED'].contains(status)||
        !attendanceKinds.add(status)||days<1||days>2147483647){
      throw _invalid;
    }
    return(status:status,recordedDays:days);
  }).toList(growable:false);
  final teacher=_reportAuthorStoredRemark(content['teacherRemarks']),principal=_reportAuthorStoredRemark(content['principalRemarks']);
  if((teacher!=null&&!kinds.contains('TEACHER_REMARKS'))||(principal!=null&&!kinds.contains('PRINCIPAL_REMARKS')))throw _invalid;
  return _ReportAuthorSnapshot(id,template,revision,version,_reportAuthorText(content['studentName'],160),
    _reportAuthorText(content['classLabel'],100),_reportAuthorText(content['section'],80,blank:true),
    _reportAuthorText(content['termLabel'],100),_reportAuthorText(content['templateLabel'],120),
    List.unmodifiable(sections),List.unmodifiable(exams),List.unmodifiable(attendance),teacher,principal);
}
