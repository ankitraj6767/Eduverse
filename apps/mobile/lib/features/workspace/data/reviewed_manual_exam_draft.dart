part of 'school_directory.dart';

extension ManualExamDraftGrant on SchoolMembership {
  bool get canReviewManualExamDraft =>
      permissions.contains('exams.manage') && permissions.contains('academics.read');
}

final class ManualExamDraftTerm {
  const ManualExamDraftTerm._(this._id,this.label,this.startsOn,this.endsOn);
  final String _id,label;
  final DateTime startsOn,endsOn;
}
final class ManualExamDraftSubject {
  const ManualExamDraftSubject._(this._id,this.code,this.label);
  final String _id,code,label;
}

final class ManualExamDraftOptions {
  ManualExamDraftOptions._(this._school,this._year,this._lease,this._directory,
      this._classes,this._terms,this._subjects);
  final SchoolMembership _school;
  final AcademicYear _year;
  final AccessLease _lease;
  final SchoolDirectory _directory;
  List<AcademicClass> _classes;
  List<ManualExamDraftTerm> _terms;
  List<ManualExamDraftSubject> _subjects;
  void Function()? _unregister;
  bool _forgotten=false;
  List<AcademicClass> get classes=>_classes;
  List<ManualExamDraftTerm> get terms=>_terms;
  List<ManualExamDraftSubject> get subjects=>_subjects;
  void forget(){
    _unregister?.call();_unregister=null;_forgotten=true;
    _classes=const [];_terms=const [];_subjects=const [];
  }
}

typedef ManualExamDraftText=({String title,String examOn,String startsAt,String endsAt,String? room});

String? _canonicalExamDraftRoom(String raw){
  // Native uses Java isBlank/strip, not Dart trim or a facility ID.
  return _classCreationCanonical(raw,100);
}
bool _validExamDraftText(String raw,int limit)=>
    raw.length<=limit&&_wellFormedCurriculumAuthorUnicode(raw)&&!raw.contains('\u0000');

ManualExamDraftText? reviewManualExamDraftText(String title,String examOn,
    String startsAt,String endsAt,String room){
  if(!_validExamDraftText(title,140)||!_validExamDraftText(room,100)||
      _schoolClock.stringMatch(startsAt)!=startsAt||_schoolClock.stringMatch(endsAt)!=endsAt||
      startsAt.compareTo(endsAt)>=0){
    return null;
  }
  final canonical=_classCreationCanonical(title,140);
  if(canonical==null||RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(canonical)){
    return null;
  }
  final canonicalRoom=_canonicalExamDraftRoom(room);
  // Java 21 Locale.ROOT uses Unicode 15.0. Its unconditional
  // lowercase expansion U+0130 -> U+0069 U+0307 adds one UTF-16 unit;
  // contextual final sigma keeps its length, and locale-specific mappings
  // do not apply. Check the native room key bound without changing the label.
  if(canonicalRoom!=null&&(RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(canonicalRoom)||
      canonicalRoom.length+canonicalRoom.codeUnits.where((c)=>c==0x0130).length>100)){
    return null;
  }
  // Native date and minute wall times are civil school values; no device zone,
  // UTC conversion, offset or inferred availability.
  try {
    final day=_date({'examOn':examOn},'examOn');
    if(_schoolDatePath(day)!=examOn){
      return null;
    }
  }catch(_){return null;}
  return (title:canonical,examOn:examOn,startsAt:startsAt,endsAt:endsAt,room:canonicalRoom);
}

final class ReviewedManualExamDraft {
  ReviewedManualExamDraft._(this._options,this._course,this._term,this._subject,this._text);
  final ManualExamDraftOptions _options;
  final AcademicClass _course;
  final ManualExamDraftTerm _term;
  final ManualExamDraftSubject _subject;
  ManualExamDraftText? _text;
  void Function()? _unregister;
  String? _recordedId;
  bool _busy=false,_attempted=false,_contradiction=false,_finished=false;
  bool get mayCheck=>text!=null&&_attempted&&!_busy&&!_contradiction&&!_finished&&_recordedId!=null;
  ManualExamDraftText? get text=>_options._forgotten?null:_text;
  String? get yearLabel=>text==null?null:_options._year.label;
  String? get classLabel=>text==null?null:_course.label;
  String? get section=>text==null?null:_course.section;
  String? get termLabel=>text==null?null:_term.label;
  String? get subjectLabel=>text==null?null:_subject.label;
  void forget(){_unregister?.call();_unregister=null;_text=null;_recordedId=null;}
}

enum ManualExamDraftOutcome {notSent,uncertain,recorded,observed}

final class _ManualExamDraftFence {
  _ManualExamDraftFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  // One local attempt for the exact selected civil class slot, independent
  // of mutable title/room or other labels. Native owns overlap/eligibility.
  int key(ReviewedManualExamDraft r,ManualExamDraftText text)=>Object.hash(
      salt,r._options._school.id,r._options._year.id,r._course.id,
      text.examOn,text.startsAt,text.endsAt);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _manualExamDraftFences=Expando<_ManualExamDraftFence>();

extension ReviewManualExamDraftDirectory on SchoolDirectory {
  _ManualExamDraftFence _manualExamDraftFence(){
    var fence=_manualExamDraftFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ManualExamDraftFence(_session.generation);
      _manualExamDraftFences[this]=fence;
    }
    return fence;
  }
  Future<List<AcademicYear>> loadManualExamDraftYears(SchoolMembership school,
      {required CancelToken cancel})async{
    if(!school.canReviewManualExamDraft){throw _forbidden;}
    final AccessLease lease;
    try{lease=await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}
    final reader=_ManualExamDraftReader.years(this,school,lease,cancel);
    await reader.prove();
    final rows=await reader.rows(reader.root,const {'id','label','startsOn','endsOn'},200);
    final scope=_academicDiscoveryScope(school);
    final years=List<AcademicYear>.unmodifiable(rows.map((row)=>AcademicYear._parse(scope,school.id,row)));
    await reader.prove();
    reader.current();
    if(scope!=_academicDiscoveryScope(school)){throw _forbidden;}
    return years;
  }

  Future<ManualExamDraftOptions> loadManualExamDraftOptions(SchoolMembership school,
      AcademicYear year,{required CancelToken cancel})async{
    if(!school.canReviewManualExamDraft||year._schoolId!=school.id||
        year._discoveryScope!=_academicDiscoveryScope(school)){
      throw _forbidden;
    }
    final AccessLease lease;
    try {lease=await _session.access();}
    on NoWorkspaceSession {throw _signedOut;}
    final reader=_ManualExamDraftReader(this,school,year,lease,cancel);
    final rows=await reader.catalogue();
    final options=ManualExamDraftOptions._(school,year,lease,this,rows.classes,rows.terms,rows.subjects);
    try{
      options._unregister=_session.registerAccessCleanup(lease,options.forget);
      reader.current();
      return options;
    }catch(_){options.forget();throw _signedOut;}
  }

  Future<ReviewedManualExamDraft> reviewManualExamDraft(SchoolMembership school,
      ManualExamDraftOptions options,AcademicClass course,ManualExamDraftTerm term,
      ManualExamDraftSubject subject,String title,String examOn,String startsAt,String endsAt,
      String room,{required CancelToken cancel})async{
    final text=reviewManualExamDraftText(title,examOn,startsAt,endsAt,room);
    if(text==null||options._forgotten||!identical(options._school,school)||
        !identical(options._directory,this)||!options.classes.contains(course)||
        !options.terms.contains(term)||!options.subjects.contains(subject)){
      throw _forbidden;
    }
    final day=_date({'examOn':text.examOn},'examOn');
    if(day.isBefore(term.startsOn)||day.isAfter(term.endsOn)){
      throw _forbidden;
    }
    final reader=_ManualExamDraftReader(this,school,options._year,options._lease,cancel);
    final fresh=await reader.catalogue();
    if(options._forgotten||
        fresh.classes.where((c)=>c.id==course.id&&c.label==course.label&&c.section==course.section).length!=1||
        fresh.terms.where((t)=>t._id==term._id&&t.label==term.label&&t.startsOn==term.startsOn&&t.endsOn==term.endsOn).length!=1||
        fresh.subjects.where((s)=>s._id==subject._id&&s.code==subject.code&&s.label==subject.label).length!=1){
      throw _forbidden;
    }
    final draft=ReviewedManualExamDraft._(options,course,term,subject,text);
    try{
      draft._unregister=_session.registerAccessCleanup(options._lease,draft.forget);
      reader.current();
      return draft;
    }catch(_){draft.forget();throw _signedOut;}
  }
  bool canConfirmManualExamDraft(SchoolMembership school,ReviewedManualExamDraft draft){
    final text=draft.text,o=draft._options;
    return text!=null&&!draft._attempted&&!draft._busy&&!draft._finished&&
      identical(o._school,school)&&identical(o._directory,this)&&school.canReviewManualExamDraft&&
      _session.isCurrentBearer(o._lease)&&_manualExamDraftFence().available(_manualExamDraftFence().key(draft,text));
  }

  Future<ManualExamDraftOutcome> confirmManualExamDraft(SchoolMembership school,ReviewedManualExamDraft draft,
      {required bool confirmed,required CancelToken cancel})async{
    final text=draft.text,o=draft._options;
    if(!confirmed||text==null||!canConfirmManualExamDraft(school,draft)){
      return ManualExamDraftOutcome.notSent;
    }
    final fence=_manualExamDraftFence(),key=fence.key(draft,text);
    draft._busy=true;
    var sent=false;
    try{
      final reader=_ManualExamDraftReader(this,school,o._year,o._lease,cancel);
      void live(){
        reader.current();
        if(draft.text!=text||!identical(fence,_manualExamDraftFence())){
          throw _forbidden;
        }
      }
      final fresh=await reader.catalogue();
      live();
      if(!_matchesManualExamDraftSelection(draft,fresh)){
        throw _forbidden;
      }
      final raw=await reader.examRequest(creating:true,data:{
        'yearId':o._year.id,'termId':draft._term._id,'classId':draft._course.id,
        'subjectId':draft._subject._id,'title':text.title,'examOn':text.examOn,
        'startsAt':text.startsAt,'endsAt':text.endsAt,'room':text.room,
      },beforeSend:(){
        live();
        if(draft._attempted||!fence.claim(key)){throw _forbidden;}
        draft._attempted=true;sent=true;
      });
      live();
      final receipt=_manualExamDraftRow(raw);
      if(!_matchesManualExamDraftRow(draft,text,receipt)){
        draft._contradiction=true;throw _invalid;
      }
      // Native random ID is usable only from the exact private 201 receipt.
      // A lost/untrusted receipt never authorizes a scan or another POST.
      await reader.prove();
      live();
      draft._recordedId=receipt['id'] as String;
      await reader.observe(draft,text);
      live();
      draft._finished=true;
      return ManualExamDraftOutcome.recorded;
    }catch(_){return sent?ManualExamDraftOutcome.uncertain:ManualExamDraftOutcome.notSent;}
    finally{draft._busy=false;}
  }

  Future<ManualExamDraftOutcome> checkManualExamDraft(SchoolMembership school,ReviewedManualExamDraft draft,
      {required CancelToken cancel})async{
    final text=draft.text,o=draft._options;
    if(text==null||!draft.mayCheck||!identical(o._school,school)||!identical(o._directory,this)){
      return ManualExamDraftOutcome.uncertain;
    }
    draft._busy=true;
    try{
      final reader=_ManualExamDraftReader(this,school,o._year,o._lease,cancel);
      await reader.observe(draft,text);
      reader.current();
      if(draft.text!=text||draft._contradiction){throw _forbidden;}
      draft._finished=true;
      return ManualExamDraftOutcome.observed;
    }catch(_){return ManualExamDraftOutcome.uncertain;}
    finally{draft._busy=false;}
  }
}

typedef _ManualExamCatalogue=({List<AcademicClass> classes,List<ManualExamDraftTerm> terms,List<ManualExamDraftSubject> subjects});

bool _matchesManualExamDraftSelection(ReviewedManualExamDraft draft,_ManualExamCatalogue fresh)=>
    fresh.classes.where((c)=>c.id==draft._course.id&&c.label==draft._course.label&&c.section==draft._course.section).length==1&&
    fresh.terms.where((t)=>t._id==draft._term._id&&t.label==draft._term.label&&
      t.startsOn==draft._term.startsOn&&t.endsOn==draft._term.endsOn).length==1&&
    fresh.subjects.where((s)=>s._id==draft._subject._id&&s.code==draft._subject.code&&s.label==draft._subject.label).length==1;

Map<String,Object?> _manualExamDraftRow(String raw){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(15,(key)=>switch(key){
    'id'||'yearId'||'termId'||'classId'||'subjectId'||'classLabel'||'section'||'subjectLabel'||
      'title'||'examOn'||'startsAt'||'endsAt'||'state'=>wire._string(),
    'revision'=>wire._revision(),'room'=>(value:wire._comparisonNullableString()),_=>throw _invalid,
  });
  wire._end();
  for(final key in ['id','yearId','termId','classId','subjectId']){_comparisonId(row[key]);}
  final id=row['id'] as String;
  if(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(id)!=id){
    throw _invalid;
  }
  return row;
}
bool _matchesManualExamDraftRow(ReviewedManualExamDraft draft,ManualExamDraftText text,Map<String,Object?> row)=>
    row['yearId']==draft._options._year.id&&row['termId']==draft._term._id&&
    row['classId']==draft._course.id&&row['subjectId']==draft._subject._id&&
    row['classLabel']==draft._course.label&&row['section']==draft._course.section&&
    row['subjectLabel']==draft._subject.label&&row['title']==text.title&&row['examOn']==text.examOn&&
    row['startsAt']==text.startsAt&&row['endsAt']==text.endsAt&&
    (row['room'] as ({String? value})).value==text.room&&row['state']=='DRAFT'&&row['revision']==0;

final class _ManualExamDraftReader {
  _ManualExamDraftReader(this.directory,this.school,AcademicYear year,this.lease,this.cancel):_year=year;
  _ManualExamDraftReader.years(this.directory,this.school,this.lease,this.cancel):_year=null;
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AcademicYear? _year;
  AcademicYear get year=>_year??(throw _forbidden);
  final AccessLease lease;
  final CancelToken cancel;
  String get root=>'/api/v1/schools/${_comparisonId(school.id)}/academic-years';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(lease)){throw _signedOut;}
    final selected=_year;
    if(!school.canReviewManualExamDraft||(selected!=null&&
        (selected._schoolId!=school.id||selected._discoveryScope!=directory._academicDiscoveryScope(school)))){
      throw _forbidden;
    }
    if(selected!=null){_comparisonId(selected.id);}
  }
  Future<void> prove()async{
    current();
    final members=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canReviewManualExamDraft||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }

  Future<List<Map<String,Object?>>> rows(String path,Set<String> fields,int cap)async{
    const bound=1024*1024;
    ResponseBody? remaining;
    try{
      current();
      final reply=await directory._dio.get<ResponseBody>(path,cancelToken:cancel,
        options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      current();
      final body=remaining,envelope=_assignedCourseDraftEnvelope(reply.headers,bound);
      if(body==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:current,abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){
        throw _invalid;
      }
      current();
      final wire=_StaffCategoryWire(raw),ids=<String>{};
      final parsed=wire._comparisonArray(cap,(){
        final row=wire._object(fields.length,(key)=>fields.contains(key)?wire._string():throw _invalid);
        if(!ids.add(_comparisonId(row['id']))){throw _invalid;}
        return row;
      });
      wire._end();
      return parsed;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }
  String get examPath=>'/api/v1/schools/${_comparisonId(school.id)}/exam-sessions';
  Future<String> examRequest({required bool creating,Map<String,Object?>? data,String? id,
      void Function()? beforeSend})async{
    const bound=8192;
    ResponseBody? remaining;
    try{
      current();
      final path=creating?examPath:'$examPath/${_comparisonId(id)}';
      beforeSend?.call();
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:cancel,
        options:Options(method:creating?'POST':'GET',contentType:creating?Headers.jsonContentType:null,
          responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==(creating?201:200),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      current();
      final body=remaining,envelope=_assignedCourseDraftEnvelope(reply.headers,bound);
      if(body==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:current,abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      current();
      return raw;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){await body.stream.listen((_){}).cancel();}
    }
  }

  Future<void> observe(ReviewedManualExamDraft draft,ManualExamDraftText text)async{
    final id=draft._recordedId;
    if(id==null||draft._contradiction||draft.text!=text){throw _forbidden;}
    await prove();
    final row=_manualExamDraftRow(await examRequest(creating:false,id:id));
    await prove();
    current();
    if(draft.text!=text||draft._recordedId!=id){throw _forbidden;}
    if(row['id']!=id||!_matchesManualExamDraftRow(draft,text,row)){
      draft._contradiction=true;throw _invalid;
    }
  }

  Future<_ManualExamCatalogue> catalogue()async{
    await prove();
    final years=await rows(root,const {'id','label','startsOn','endsOn'},200);
    final exact=years.where((y)=>y['id']==year.id);
    if(exact.length!=1||exact.single['label']!=year.label||
        _date(exact.single,'startsOn')!=year.startsOn||_date(exact.single,'endsOn')!=year.endsOn){
      throw _forbidden;
    }
    final base='$root/${year.id}';
    final classes=await rows('$base/classes',const {'id','yearId','label','section'},400);
    final terms=await rows('$base/terms',const {'id','label','startsOn','endsOn'},100);
    final subjects=await rows('$base/subjects',const {'id','code','label'},400);
    final typedClasses=List<AcademicClass>.unmodifiable(classes.map((c)=>AcademicClass._parse(year,c)));
    final typedTerms=List<ManualExamDraftTerm>.unmodifiable(terms.map((t){
      final start=_date(t,'startsOn'),end=_date(t,'endsOn');
      if(end.isBefore(start)||start.isBefore(year.startsOn)||end.isAfter(year.endsOn)){
        throw _invalid;
      }
      return ManualExamDraftTerm._(_comparisonId(t['id']),_field(t,'label',100),start,end);
    }));
    final codes=<String>{};
    final typedSubjects=List<ManualExamDraftSubject>.unmodifiable(subjects.map((s){
      final code=_field(s,'code',24);
      if(_subjectCode.stringMatch(code)!=code||!codes.add(code)){throw _invalid;}
      return ManualExamDraftSubject._(_comparisonId(s['id']),code,_field(s,'label',100));
    }));
    await prove();
    current();
    return (classes:typedClasses,terms:typedTerms,subjects:typedSubjects);
  }
}
