part of 'school_directory.dart';

extension ClassCalendarEventDraftGrant on SchoolMembership {
  bool get canReviewClassCalendarEventDraft=>
      permissions.contains('calendar.manage')&&permissions.contains('academics.read');
}
typedef ClassCalendarEventDraftText=({String title,String startsOn,String endsOn});
enum ClassCalendarEventDraftOutcome {notSent,uncertain,recorded,observed}

ClassCalendarEventDraftText? reviewClassCalendarEventDraftText(String title,String startsOn,String endsOn){
  final label=_classCreationCanonical(title,120);
  if(label==null){return null;}
  // Native Java 21 Unicode 15.0 ISOControl/FORMAT restriction, after
  // String.strip. Reject exactly the native Cf codepoints even if the host
  // Dart Unicode property table is older; malformed UTF-16 was rejected above.
  bool range(int x,int a,int b)=>x>=a&&x<=b;
  for(final r in label.runes){
    if(r<32||range(r,127,159)||const {0xad,0x61c,0x6dd,0x70f,0x8e2,0x180e,0xfeff,0x110bd,0x110cd,0xe0001}.contains(r)||
      range(r,0x600,0x605)||range(r,0x890,0x891)||range(r,0x200b,0x200f)||range(r,0x202a,0x202e)||
      range(r,0x2060,0x2064)||range(r,0x2066,0x206f)||range(r,0xfff9,0xfffb)||
      range(r,0x13430,0x1343f)||range(r,0x1bca0,0x1bca3)||range(r,0x1d173,0x1d17a)||range(r,0xe0020,0xe007f)){
      return null;
    }
  }
  try{
    // The current exact calendar point reader is intentionally stricter
    // than native for a Java-strip canonical value with Dart-trimmable edges.
    // Do not silently alter the title or create an unreadable receipt.
    _managedTimetableText(label,120);
    final start=_date({'date':startsOn},'date'),end=_date({'date':endsOn},'date');
    if(_schoolDatePath(start)!=startsOn||_schoolDatePath(end)!=endsOn||
        start.year<1900||end.year>9999||end.isBefore(start)||end.difference(start).inDays>366){
      return null;
    }
    return (title:label,startsOn:startsOn,endsOn:endsOn);
  }catch(_){return null;}
}

final class ClassCalendarEventDraftOptions {
  ClassCalendarEventDraftOptions._(this._directory,this._school,this._year,this._lease,this._classes,{this._schoolWide=false});
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final AcademicYear _year;
  final AccessLease _lease;
  final bool _schoolWide;
  List<AcademicClass> _classes;
  void Function()? _unregister;
  bool _forgotten=false;
  List<AcademicClass> get classes=>_classes;
  String? get yearLabel=>_forgotten?null:_year.label;
  void forget(){_unregister?.call();_unregister=null;_forgotten=true;_classes=const [];}
}

final class ReviewedClassCalendarEventDraft {
  ReviewedClassCalendarEventDraft._(this._options,this._course,this._text);
  final ClassCalendarEventDraftOptions _options;
  final AcademicClass? _course;
  ClassCalendarEventDraftText? _text;
  String? _recordedId;
  void Function()? _unregister;
  bool _busy=false,_attempted=false,_contradiction=false,_finished=false;
  ClassCalendarEventDraftText? get text=>_options._forgotten?null:_text;
  String? get yearLabel=>text==null?null:_options._year.label;
  String? get classLabel=>text==null?null:_course?.label;
  String? get section=>text==null?null:_course?.section;
  bool get mayCheck=>text!=null&&_attempted&&!_busy&&!_contradiction&&!_finished&&_recordedId!=null;
  void forget(){_unregister?.call();_unregister=null;_text=null;_recordedId=null;}
}
final class _ClassCalendarEventDraftFence {
  _ClassCalendarEventDraftFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(ReviewedClassCalendarEventDraft r,ClassCalendarEventDraftText text)=>Object.hash(
      salt,r._options._school.id,r._options._year.id,r._options._schoolWide,r._course?.id,text.title,text.startsOn,text.endsOn);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _classCalendarEventDraftFences=Expando<_ClassCalendarEventDraftFence>();

extension ClassCalendarEventDraftDirectory on SchoolDirectory {
  _ClassCalendarEventDraftFence _classCalendarEventDraftFence(){
    var fence=_classCalendarEventDraftFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ClassCalendarEventDraftFence(_session.generation);_classCalendarEventDraftFences[this]=fence;
    }
    return fence;
  }
  Future<_ClassCalendarEventDraftReader> _classEventReader(SchoolMembership school,CancelToken cancel,
      [AcademicYear? year])async{
    if(!school.canReviewClassCalendarEventDraft||
        (year!=null&&(year._schoolId!=school.id||year._discoveryScope!=_academicDiscoveryScope(school)))){
      throw _forbidden;
    }
    try{
      final lease=await _session.access();
      return _ClassCalendarEventDraftReader(this,school,year,lease,cancel);
    }on NoWorkspaceSession{throw _signedOut;}
  }
  Future<List<AcademicYear>> loadClassCalendarEventYears(SchoolMembership school,{required CancelToken cancel})async{
    final reader=await _classEventReader(school,cancel);
    await reader.prove();
    final rows=await reader.rows(reader.yearsPath,const {'id','label','startsOn','endsOn'},200);
    final scope=_academicDiscoveryScope(school);
    final years=List<AcademicYear>.unmodifiable(rows.map((row){
      final selected=AcademicYear._parse(scope,school.id,row);
      _managedTimetableText(selected.label,100);
      return selected;
    }));
    await reader.prove();
    reader.current();
    if(scope!=_academicDiscoveryScope(school)){throw _forbidden;}
    return years;
  }
  Future<ClassCalendarEventDraftOptions> loadClassCalendarEventOptions(SchoolMembership school,AcademicYear year,
      {required CancelToken cancel})async{
    final reader=await _classEventReader(school,cancel,year);
    final classes=await reader.classes();
    final options=ClassCalendarEventDraftOptions._(this,school,year,reader.lease,classes);
    try{
      options._unregister=_session.registerAccessCleanup(reader.lease,options.forget);
      reader.current();return options;
    }catch(_){options.forget();throw _signedOut;}
  }
  Future<ReviewedClassCalendarEventDraft> reviewClassCalendarEventDraft(SchoolMembership school,
      ClassCalendarEventDraftOptions options,AcademicClass course,String title,String startsOn,String endsOn,
      {required CancelToken cancel})async{
    final text=reviewClassCalendarEventDraftText(title,startsOn,endsOn);
    if(text==null||options._forgotten||!identical(options._school,school)||!identical(options._directory,this)||
        options._schoolWide||!options.classes.contains(course)||!identical(course._selectedYear,options._year)){
      throw _forbidden;
    }
    final start=_date({'date':text.startsOn},'date'),end=_date({'date':text.endsOn},'date');
    if(start.isBefore(options._year.startsOn)||end.isAfter(options._year.endsOn)){throw _forbidden;}
    final reader=_ClassCalendarEventDraftReader(this,school,options._year,options._lease,cancel);
    final classes=await reader.classes();
    if(options._forgotten||!_sameClassEventChoice(course,classes)){throw _forbidden;}
    final draft=ReviewedClassCalendarEventDraft._(options,course,text);
    try{
      draft._unregister=_session.registerAccessCleanup(options._lease,draft.forget);
      reader.current();return draft;
    }catch(_){draft.forget();throw _signedOut;}
  }
  Future<ClassCalendarEventDraftOptions> loadSchoolWideCalendarEventOptions(SchoolMembership school,AcademicYear year,
      {required CancelToken cancel})async{
    final reader=await _classEventReader(school,cancel,year);
    await reader.yearChoice();
    await reader.prove();reader.current();
    final options=ClassCalendarEventDraftOptions._(this,school,year,reader.lease,const [],schoolWide:true);
    try{
      options._unregister=_session.registerAccessCleanup(reader.lease,options.forget);
      reader.current();return options;
    }catch(_){options.forget();throw _signedOut;}
  }
  Future<ReviewedClassCalendarEventDraft> reviewSchoolWideCalendarEventDraft(SchoolMembership school,
      ClassCalendarEventDraftOptions options,String title,String startsOn,String endsOn,
      {required CancelToken cancel})async{
    final text=reviewClassCalendarEventDraftText(title,startsOn,endsOn);
    if(text==null||options._forgotten||!options._schoolWide||
        !identical(options._school,school)||!identical(options._directory,this)){throw _forbidden;}
    final start=_date({'date':text.startsOn},'date'),end=_date({'date':text.endsOn},'date');
    if(start.isBefore(options._year.startsOn)||end.isAfter(options._year.endsOn)){throw _forbidden;}
    final reader=_ClassCalendarEventDraftReader(this,school,options._year,options._lease,cancel);
    await reader.yearChoice();await reader.prove();reader.current();
    if(options._forgotten){throw _forbidden;}
    final draft=ReviewedClassCalendarEventDraft._(options,null,text);
    try{
      draft._unregister=_session.registerAccessCleanup(options._lease,draft.forget);
      reader.current();return draft;
    }catch(_){draft.forget();throw _signedOut;}
  }
  bool canConfirmClassCalendarEventDraft(SchoolMembership school,ReviewedClassCalendarEventDraft draft)=>
    !draft._options._schoolWide&&_canConfirmCalendarEventDraft(school,draft);
  bool canConfirmSchoolWideCalendarEventDraft(SchoolMembership school,ReviewedClassCalendarEventDraft draft)=>
    draft._options._schoolWide&&_canConfirmCalendarEventDraft(school,draft);
  bool _canConfirmCalendarEventDraft(SchoolMembership school,ReviewedClassCalendarEventDraft draft){
    final text=draft.text,o=draft._options;
    return text!=null&&(o._schoolWide==(draft._course==null))&&!draft._attempted&&!draft._busy&&!draft._finished&&
      identical(o._school,school)&&identical(o._directory,this)&&school.canReviewClassCalendarEventDraft&&
      _session.isCurrentBearer(o._lease)&&_classCalendarEventDraftFence().available(_classCalendarEventDraftFence().key(draft,text));
  }
  Future<ClassCalendarEventDraftOutcome> confirmClassCalendarEventDraft(SchoolMembership school,
      ReviewedClassCalendarEventDraft draft,{required bool confirmed,required CancelToken cancel})async{
    if(draft._options._schoolWide){return ClassCalendarEventDraftOutcome.notSent;}
    return _confirmCalendarEventDraft(school,draft,confirmed:confirmed,cancel:cancel);
  }
  Future<ClassCalendarEventDraftOutcome> confirmSchoolWideCalendarEventDraft(SchoolMembership school,
      ReviewedClassCalendarEventDraft draft,{required bool confirmed,required CancelToken cancel})async{
    if(!draft._options._schoolWide){return ClassCalendarEventDraftOutcome.notSent;}
    return _confirmCalendarEventDraft(school,draft,confirmed:confirmed,cancel:cancel);
  }
  Future<ClassCalendarEventDraftOutcome> _confirmCalendarEventDraft(SchoolMembership school,
      ReviewedClassCalendarEventDraft draft,{required bool confirmed,required CancelToken cancel})async{
    final text=draft.text,o=draft._options;
    if(!confirmed||text==null||!_canConfirmCalendarEventDraft(school,draft)){
      return ClassCalendarEventDraftOutcome.notSent;
    }
    final fence=_classCalendarEventDraftFence(),key=fence.key(draft,text);
    draft._busy=true;
    var sent=false;
    try{
      final reader=_ClassCalendarEventDraftReader(this,school,o._year,o._lease,cancel);
      void live(){
        reader.current();
        if(draft.text!=text||!identical(fence,_classCalendarEventDraftFence())){throw _forbidden;}
      }
      final course=draft._course;
      if(o._schoolWide){
        if(course!=null){throw _forbidden;}
        await reader.yearChoice();await reader.prove();live();
      }else{
        final fresh=await reader.classes();
        live();
        if(course==null||!_sameClassEventChoice(course,fresh)){throw _forbidden;}
      }
      final raw=await reader.read(reader.eventPath,8192,creating:true,data:{
        'yearId':o._year.id,'classId':course?.id,'title':text.title,'kind':'EVENT',
        'startsOn':text.startsOn,'endsOn':text.endsOn,
      },beforeSend:(){
        live();
        if(draft._attempted||!fence.claim(key)){throw _forbidden;}
        draft._attempted=true;sent=true;
      });
      live();
      final receipt=_staffCalendarPointWire(raw);
      if(!_classEventRandomId(receipt.id)||!_matchesClassEventDraft(draft,text,receipt)){
        draft._contradiction=true;throw _invalid;
      }
      // Native random identity is usable only after a private exact 201.
      await reader.prove();
      live();
      draft._recordedId=receipt.id;
      await reader.observe(draft,text);
      live();
      draft._finished=true;
      return ClassCalendarEventDraftOutcome.recorded;
    }catch(_){return sent?ClassCalendarEventDraftOutcome.uncertain:ClassCalendarEventDraftOutcome.notSent;}
    finally{draft._busy=false;}
  }
  Future<ClassCalendarEventDraftOutcome> checkClassCalendarEventDraft(SchoolMembership school,
      ReviewedClassCalendarEventDraft draft,{required CancelToken cancel})async{
    if(draft._options._schoolWide){return ClassCalendarEventDraftOutcome.uncertain;}
    return _checkCalendarEventDraft(school,draft,cancel:cancel);
  }
  Future<ClassCalendarEventDraftOutcome> checkSchoolWideCalendarEventDraft(SchoolMembership school,
      ReviewedClassCalendarEventDraft draft,{required CancelToken cancel})async{
    if(!draft._options._schoolWide){return ClassCalendarEventDraftOutcome.uncertain;}
    return _checkCalendarEventDraft(school,draft,cancel:cancel);
  }
  Future<ClassCalendarEventDraftOutcome> _checkCalendarEventDraft(SchoolMembership school,
      ReviewedClassCalendarEventDraft draft,{required CancelToken cancel})async{
    final text=draft.text,o=draft._options;
    if(text==null||!draft.mayCheck||!identical(o._school,school)||!identical(o._directory,this)){
      return ClassCalendarEventDraftOutcome.uncertain;
    }
    draft._busy=true;
    try{
      final reader=_ClassCalendarEventDraftReader(this,school,o._year,o._lease,cancel);
      await reader.observe(draft,text);
      reader.current();
      if(draft.text!=text||draft._contradiction){throw _forbidden;}
      draft._finished=true;return ClassCalendarEventDraftOutcome.observed;
    }catch(_){return ClassCalendarEventDraftOutcome.uncertain;}
    finally{draft._busy=false;}
  }
}

bool _sameClassEventChoice(AcademicClass selected,List<AcademicClass> fresh)=>
    fresh.where((c)=>c.id==selected.id&&c.label==selected.label&&c.section==selected.section).length==1;

bool _classEventRandomId(String id)=>
    RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(id)==id;

bool _matchesClassEventDraft(ReviewedClassCalendarEventDraft draft,ClassCalendarEventDraftText text,
    _StaffCalendarEventBasis row)=>
      row.year==draft._options._year.id&&row.cls==draft._course?.id&&row.yearLabel==draft._options._year.label&&
      row.classLabel==draft._course?.label&&row.section==draft._course?.section&&row.title==text.title&&
      row.kind==PublishedCalendarKind.event&&row.state==StaffCalendarRegisterState.draft&&row.revision==0&&
      _schoolDatePath(row.starts)==text.startsOn&&_schoolDatePath(row.ends)==text.endsOn;

final class _ClassCalendarEventDraftReader{
  _ClassCalendarEventDraftReader(this.directory,this.school,this.year,this.lease,this.cancel);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AcademicYear? year;
  final AccessLease lease;
  final CancelToken cancel;
  String get yearsPath=>'/api/v1/schools/${_comparisonId(school.id)}/academic-years';
  String get eventPath=>'/api/v1/schools/${_comparisonId(school.id)}/calendar-events';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(lease)){throw _signedOut;}
    final selected=year;
    if(!school.canReviewClassCalendarEventDraft||(selected!=null&&
        (selected._schoolId!=school.id||selected._discoveryScope!=directory._academicDiscoveryScope(school)))){
      throw _forbidden;
    }
    _comparisonId(school.id);
    if(selected!=null){_comparisonId(selected.id);}
  }
  Future<void> prove()async{
    current();
    final members=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canReviewClassCalendarEventDraft||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<String> read(String path,int bound,{bool creating=false,Map<String,Object?>? data,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      current();
      if(creating){
        if(data==null||beforeSend==null||path!=eventPath){throw _invalid;}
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
  Future<List<Map<String,Object?>>> rows(String path,Set<String> fields,int cap)async{
    final raw=await read(path,1024*1024);
    try{
      final wire=_StaffCategoryWire(raw),ids=<String>{};
      final parsed=wire._comparisonArray(cap,(){
        final row=wire._object(fields.length,(key)=>fields.contains(key)?wire._string():throw _invalid);
        if(!ids.add(_comparisonId(row['id']))){throw _invalid;}
        return row;
      });
      wire._end();return parsed;
    }on FormatException{throw _invalid;}
  }
  Future<void> yearChoice()async{
    final selected=year;
    if(selected==null){throw _forbidden;}
    await prove();
    final years=await rows(yearsPath,const {'id','label','startsOn','endsOn'},200);
    final exact=years.where((y)=>y['id']==selected.id);
    if(exact.length!=1||exact.single['label']!=selected.label||
        _date(exact.single,'startsOn')!=selected.startsOn||_date(exact.single,'endsOn')!=selected.endsOn){
      throw _forbidden;
    }
    _managedTimetableText(selected.label,100);
  }
  Future<List<AcademicClass>> classes()async{
    final selected=year;
    if(selected==null){throw _forbidden;}
    await yearChoice();
    final classes=await rows('$yearsPath/${selected.id}/classes',const {'id','yearId','label','section'},400);
    final parsed=List<AcademicClass>.unmodifiable(classes.map((c){
      final choice=AcademicClass._parse(selected,c);
      _managedTimetableText(choice.label,100);_managedTimetableText(choice.section,80);
      return choice;
    }));
    await prove();current();
    return parsed;
  }
  Future<void> observe(ReviewedClassCalendarEventDraft draft,ClassCalendarEventDraftText text)async{
    final id=draft._recordedId;
    if(id==null||draft._contradiction||draft.text!=text||!_classEventRandomId(id)){throw _forbidden;}
    if(draft._options._schoolWide){await yearChoice();}
    await prove();
    final row=_staffCalendarPointWire(await read('$eventPath/${_comparisonId(id)}',8192));
    if(draft._options._schoolWide){await yearChoice();}
    await prove();current();
    if(draft.text!=text||draft._recordedId!=id){throw _forbidden;}
    if(row.id!=id||!_matchesClassEventDraft(draft,text,row)){
      draft._contradiction=true;throw _invalid;
    }
  }
}
