part of 'school_directory.dart';

extension ReportTemplateVersionAppendGrant on SchoolMembership{
  bool get canAppendReportTemplateVersion=>permissions.contains('reports.cards.template');
}
typedef ReportTemplateVersionSection=({StaffReportSectionKind kind,String heading});
typedef _ReportTemplateVersionSnapshot=({String id,String key,String label,int version,List<ReportTemplateVersionSection> sections});
enum ReportTemplateVersionAppendOutcome {notSent,uncertain,recorded,observed}

String? normalizeReportTemplateVersionText(String raw,int limit){
  if(limit!=90&&limit!=120){return null;}
  final text=_classCreationCanonical(raw,limit);
  // Native Java strip must produce content representable by existing
  // template point parsing. Preserve surrounding NBSP with real content.
  if(text==null||text.trim().isEmpty||_templateControls.hasMatch(text)){return null;}
  // Java 21 Unicode 15.0 ISOControl/FORMAT; explicit native boundary also
  // rejects Cf if a host Dart Unicode category table is older.
  bool range(int x,int a,int b)=>x>=a&&x<=b;
  for(final r in text.runes){
    if(r<32||range(r,127,159)||const {0xad,0x61c,0x6dd,0x70f,0x8e2,0x180e,0xfeff,0x110bd,0x110cd,0xe0001}.contains(r)||
      range(r,0x600,0x605)||range(r,0x890,0x891)||range(r,0x200b,0x200f)||range(r,0x202a,0x202e)||
      range(r,0x2060,0x2064)||range(r,0x2066,0x206f)||range(r,0xfff9,0xfffb)||
      range(r,0x13430,0x1343f)||range(r,0x1bca0,0x1bca3)||range(r,0x1d173,0x1d17a)||range(r,0xe0020,0xe007f)){
      return null;
    }
  }
  return text;
}

final class ReportTemplateVersionBasis {
  ReportTemplateVersionBasis._(this._directory,this._school,this._selected,this._lease,this._snapshot);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final StaffReportTemplate _selected;
  final AccessLease _lease;
  _ReportTemplateVersionSnapshot? _snapshot;
  void Function()? _unregister;
  String? get label=>_snapshot?.label;
  int? get version=>_snapshot?.version;
  List<ReportTemplateVersionSection> get sections=>_snapshot?.sections??const [];
  void forget(){_unregister?.call();_unregister=null;_snapshot=null;}
}
final class ReviewedReportTemplateVersionAppend {
  ReviewedReportTemplateVersionAppend._(this._basis,this._label,this._sections);
  final ReportTemplateVersionBasis _basis;
  String? _label;
  List<ReportTemplateVersionSection>? _sections;
  String? _recordedId;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_contradiction=false,_finished=false;
  String? get label=>_basis._snapshot==null?null:_label;
  int? get sourceVersion=>label==null?null:_basis.version;
  List<ReportTemplateVersionSection> get sections=>label==null?const []:_sections??const [];
  bool get mayCheck=>label!=null&&_sections!=null&&_attempted&&!_busy&&!_contradiction&&!_finished&&_recordedId!=null;
  void forget(){_unregister?.call();_unregister=null;_label=null;_sections=null;_recordedId=null;}
}

final class _ReportTemplateVersionFence {
  _ReportTemplateVersionFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(SchoolMembership school,_ReportTemplateVersionSnapshot basis)=>
    Object.hash(salt,school.id,basis.key,basis.version);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _reportTemplateVersionFences=Expando<_ReportTemplateVersionFence>();

String _templateSectionName(StaffReportSectionKind kind)=>switch(kind){
  StaffReportSectionKind.examResults=>'EXAM_RESULTS',
  StaffReportSectionKind.attendanceSummary=>'ATTENDANCE_SUMMARY',
  StaffReportSectionKind.teacherRemarks=>'TEACHER_REMARKS',
  StaffReportSectionKind.principalRemarks=>'PRINCIPAL_REMARKS',
};

_ReportTemplateVersionSnapshot _reportTemplateVersionWire(String raw){
  final wire=_StaffCategoryWire(raw),kinds=<StaffReportSectionKind>{};
  final row=wire._object(5,(key)=>switch(key){
    'id'||'key'||'label'=>wire._string(),'version'=>wire._revision(),
    'sections'=>wire._comparisonArray(4,(){
      final section=wire._object(2,(name)=>switch(name){
        'kind'||'heading'=>wire._string(),_=>throw _invalid,
      });
      final kind=switch(section['kind']){
        'EXAM_RESULTS'=>StaffReportSectionKind.examResults,
        'ATTENDANCE_SUMMARY'=>StaffReportSectionKind.attendanceSummary,
        'TEACHER_REMARKS'=>StaffReportSectionKind.teacherRemarks,
        'PRINCIPAL_REMARKS'=>StaffReportSectionKind.principalRemarks,_=>throw _invalid,
      };
      final heading=section['heading'] as String;
      if(!kinds.add(kind)||normalizeReportTemplateVersionText(heading,90)!=heading){throw _invalid;}
      return (kind:kind,heading:heading);
    }),
    _=>throw _invalid,
  });
  wire._end();
  final id=_comparisonId(row['id']),key=row['key'] as String,label=row['label'] as String,
      version=row['version'] as int,sections=row['sections'] as List<ReportTemplateVersionSection>;
  if(_templateKey.stringMatch(key)!=key||normalizeReportTemplateVersionText(label,120)!=label||
      version<1||sections.isEmpty){throw _invalid;}
  return (id:id,key:key,label:label,version:version,sections:List.unmodifiable(sections));
}
bool _sameReportTemplateVersionSections(List<ReportTemplateVersionSection> a,List<ReportTemplateVersionSection> b)=>
    a.length==b.length&&List.generate(a.length,(i)=>a[i]==b[i]).every((same)=>same);
bool _sameReportTemplateVersion(_ReportTemplateVersionSnapshot a,_ReportTemplateVersionSnapshot b)=>
    a.id==b.id&&a.key==b.key&&a.label==b.label&&a.version==b.version&&_sameReportTemplateVersionSections(a.sections,b.sections);
bool _reportTemplateVersionNewId(String id)=>
    RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(id)==id;
bool _matchesReportTemplateVersionAppend(_ReportTemplateVersionSnapshot source,String label,
    List<ReportTemplateVersionSection> sections,_ReportTemplateVersionSnapshot row)=>
    row.id!=source.id&&_reportTemplateVersionNewId(row.id)&&row.key==source.key&&
    row.version==source.version+1&&row.label==label&&_sameReportTemplateVersionSections(row.sections,sections);

extension ReportTemplateVersionAppendDirectory on SchoolDirectory {
  _ReportTemplateVersionFence _reportTemplateVersionFence(){
    var fence=_reportTemplateVersionFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);_reportTemplateVersionFences[this]=fence;
    }
    return fence;
  }
  bool canReviewReportTemplateVersionAppend(SchoolMembership school,StaffReportTemplate selected)=>
    school.canAppendReportTemplateVersion&&selected._scope==_templateScope(school)&&
    selected.version<9007199254740991&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _reportTemplateVersionCurrent(SchoolMembership school,ReportTemplateVersionBasis basis)=>
    identical(basis._directory,this)&&identical(basis._school,school)&&basis._snapshot!=null&&
    canReviewReportTemplateVersionAppend(school,basis._selected)&&_session.isCurrentBearer(basis._lease);
  Future<ReportTemplateVersionBasis> loadReportTemplateVersionBasis(SchoolMembership school,StaffReportTemplate selected,
      {required CancelToken cancel})async{
    if(!canReviewReportTemplateVersionAppend(school,selected)){throw _forbidden;}
    final AccessLease lease;
    try{lease=await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}
    final reader=_ReportTemplateVersionReader(this,school,selected,lease,cancel);
    final row=await reader.point(selected._id);
    if(row.id!=selected._id||row.key!=selected._key||row.label!=selected.label||row.version!=selected.version){
      throw _forbidden;
    }
    final basis=ReportTemplateVersionBasis._(this,school,selected,lease,row);
    try{
      basis._unregister=_session.registerAccessCleanup(lease,basis.forget);
      if(!_reportTemplateVersionCurrent(school,basis)){basis.forget();throw _forbidden;}
      return basis;
    }on NoWorkspaceSession{basis.forget();throw _signedOut;}
  }
  Future<ReviewedReportTemplateVersionAppend> reviewReportTemplateVersionAppend(SchoolMembership school,
      ReportTemplateVersionBasis basis,String label,List<String> headings,{required CancelToken cancel})async{
    final source=basis._snapshot,cleanLabel=normalizeReportTemplateVersionText(label,120);
    if(source==null||cleanLabel==null||headings.length!=source.sections.length||
        !_reportTemplateVersionCurrent(school,basis)){throw _forbidden;}
    final sections=<ReportTemplateVersionSection>[];
    for(var i=0;i<source.sections.length;i++){
      final before=source.sections[i],heading=normalizeReportTemplateVersionText(headings[i],90);
      if(heading==null||(before.kind==StaffReportSectionKind.principalRemarks&&
          (headings[i]!=before.heading||heading!=before.heading))){
        throw _forbidden;
      }
      sections.add((kind:before.kind,heading:heading));
    }
    if(cleanLabel==source.label&&_sameReportTemplateVersionSections(source.sections,sections)){throw _forbidden;}
    final fence=_reportTemplateVersionFence(),key=fence.key(school,source);
    if(!fence.available(key)){throw _forbidden;}
    final reader=_ReportTemplateVersionReader(this,school,basis._selected,basis._lease,cancel);
    if(!_sameReportTemplateVersion(source,await reader.point(source.id))||
        !identical(basis._snapshot,source)||!_reportTemplateVersionCurrent(school,basis)||
        !identical(fence,_reportTemplateVersionFence())||!fence.available(key)){throw _forbidden;}
    final review=ReviewedReportTemplateVersionAppend._(basis,cleanLabel,List.unmodifiable(sections));
    try{
      review._unregister=_session.registerAccessCleanup(basis._lease,review.forget);
      if(!_reportTemplateVersionCurrent(school,basis)||!identical(basis._snapshot,source)||
          !identical(fence,_reportTemplateVersionFence())||!fence.available(key)){
        review.forget();throw _forbidden;
      }
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool canConfirmReportTemplateVersionAppend(SchoolMembership school,ReviewedReportTemplateVersionAppend review){
    final source=review._basis._snapshot;
    return source!=null&&review.label!=null&&review._sections!=null&&!review._attempted&&!review._busy&&!review._finished&&
      _reportTemplateVersionCurrent(school,review._basis)&&
      _reportTemplateVersionFence().available(_reportTemplateVersionFence().key(school,source));
  }
  Future<ReportTemplateVersionAppendOutcome> confirmReportTemplateVersionAppend(SchoolMembership school,
      ReviewedReportTemplateVersionAppend review,{required bool confirmed,required CancelToken cancel})async{
    final basis=review._basis,source=review._basis._snapshot,label=review.label,sections=review._sections;
    if(!confirmed||source==null||label==null||sections==null||!canConfirmReportTemplateVersionAppend(school,review)){
      return ReportTemplateVersionAppendOutcome.notSent;
    }
    final fence=_reportTemplateVersionFence(),key=fence.key(school,source);
    var sent=false;
    review._busy=true;
    try{
      final reader=_ReportTemplateVersionReader(this,school,basis._selected,basis._lease,cancel);
      void live(){
        reader.current();
        if(!identical(basis._snapshot,source)||review.label!=label||!identical(review._sections,sections)||
            !identical(fence,_reportTemplateVersionFence())){throw _forbidden;}
      }
      final fresh=await reader.point(source.id);live();
      if(!_sameReportTemplateVersion(source,fresh)){throw _forbidden;}
      await reader.prove();live();
      final raw=await reader.read(reader.base,creating:true,data:{
        'key':source.key,'label':label,'expectedVersion':source.version,
        'sections':[for(final section in sections){'kind':_templateSectionName(section.kind),'heading':section.heading}],
      },beforeSend:(){
        live();
        if(review._attempted||!fence.claim(key)){throw _forbidden;}
        review._attempted=true;sent=true;
      });
      live();
      final receipt=_reportTemplateVersionWire(raw);
      if(!_matchesReportTemplateVersionAppend(source,label,sections,receipt)){
        review._contradiction=true;throw _invalid;
      }
      await reader.prove();live();
      // A native random ID only becomes a recovery locator after the
      // exact private version-append receipt. Never search a template list.
      review._recordedId=receipt.id;
      await reader.observe(review,source,label,sections);live();
      review._finished=true;return ReportTemplateVersionAppendOutcome.recorded;
    }catch(_){return sent?ReportTemplateVersionAppendOutcome.uncertain:ReportTemplateVersionAppendOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<ReportTemplateVersionAppendOutcome> checkReportTemplateVersionAppend(SchoolMembership school,
      ReviewedReportTemplateVersionAppend review,{required CancelToken cancel})async{
    final basis=review._basis,source=review._basis._snapshot,label=review.label,sections=review._sections;
    if(source==null||label==null||sections==null||!review.mayCheck||!_reportTemplateVersionCurrent(school,basis)){
      return ReportTemplateVersionAppendOutcome.uncertain;
    }
    review._busy=true;
    try{
      final reader=_ReportTemplateVersionReader(this,school,basis._selected,basis._lease,cancel);
      await reader.observe(review,source,label,sections);
      reader.current();
      if(!identical(basis._snapshot,source)||review.label!=label||!identical(review._sections,sections)||
          review._contradiction){throw _forbidden;}
      review._finished=true;return ReportTemplateVersionAppendOutcome.observed;
    }catch(_){return ReportTemplateVersionAppendOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _ReportTemplateVersionReader{
  _ReportTemplateVersionReader(this.directory,this.school,this.selected,this.lease,this.cancel);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffReportTemplate selected;
  final AccessLease lease;
  final CancelToken cancel;
  String get base=>'/api/v1/schools/${_comparisonId(school.id)}/report-card-templates';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(lease)){throw _signedOut;}
    if(!directory.canReviewReportTemplateVersionAppend(school,selected)){throw _forbidden;}
    _comparisonId(school.id);_comparisonId(selected._id);
  }
  Future<void> prove()async{
    current();
    final members=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canAppendReportTemplateVersion||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){throw _forbidden;}
  }
  Future<String> read(String path,{bool creating=false,Map<String,Object?>? data,void Function()? beforeSend})async{
    ResponseBody? remaining;
    const bound=_templateWireMax;
    try{
      current();
      if(creating){
        if(path!=base||beforeSend==null||data==null){throw _invalid;}
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:cancel,
        options:Options(method:creating?'POST':'GET',contentType:creating?Headers.jsonContentType:null,
          responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==(creating?201:200),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final body=remaining,envelope=_assignedCourseDraftEnvelope(reply.headers,bound);
      if(body==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:current,abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      current();return raw;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  Future<_ReportTemplateVersionSnapshot> point(String id)async{
    await prove();
    final _ReportTemplateVersionSnapshot row;
    try{row=_reportTemplateVersionWire(await read('$base/${_comparisonId(id)}'));}
    on FormatException{throw _invalid;}
    await prove();current();
    return row;
  }
  Future<void> observe(ReviewedReportTemplateVersionAppend review,_ReportTemplateVersionSnapshot source,
      String label,List<ReportTemplateVersionSection> sections)async{
    final id=review._recordedId;
    if(id==null||review._contradiction||!_reportTemplateVersionNewId(id)||review.label!=label){throw _forbidden;}
    final row=await point(id);
    current();
    if(review._recordedId!=id||review.label!=label||!identical(review._sections,sections)||
        !identical(review._basis._snapshot,source)){throw _forbidden;}
    if(row.id!=id||!_matchesReportTemplateVersionAppend(source,label,sections,row)){
      review._contradiction=true;throw _invalid;
    }
  }
}
