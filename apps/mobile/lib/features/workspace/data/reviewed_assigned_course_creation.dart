part of 'school_directory.dart';

typedef AssignedCourseCreationText=({String title,String summary});

AssignedCourseCreationText? reviewAssignedCourseCreationText(String title,String summary){
  // Native binds raw UTF-16 lengths, then Java strip. Keep NBSP around
  // real content; reject Dart-trim-empty values the exact point cannot read.
  if(title.length>140||summary.length>1200||
      !_wellFormedCurriculumAuthorUnicode(title)||!_wellFormedCurriculumAuthorUnicode(summary)){
    return null;
  }
  final t=_appendJavaStrip(title),s=_appendJavaStrip(summary);
  if(t.trim().isEmpty||s.trim().isEmpty||
      RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(t)||
      RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]').hasMatch(s)){
    return null;
  }
  return (title:t,summary:s);
}

typedef _AssignedCourseCreationSubject=({String id,String code,String label});

final class AssignedCourseCreationSubject {
  AssignedCourseCreationSubject._(this._row);
  _AssignedCourseCreationSubject? _row;
  String? get code=>_row?.code;
  String? get label=>_row?.label;
  void _forget(){_row=null;}
}

final class AssignedCourseCreationOptions {
  AssignedCourseCreationOptions._(this._directory,this._school,this._assigned,this._lease,
      this._fence,this._key,this._epoch,this._subjects);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final AccessLease _lease;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  List<AssignedCourseCreationSubject> _subjects;
  void Function()? _unregister;
  bool _forgotten=false;
  List<AssignedCourseCreationSubject> get subjects=>_subjects;
  void forget(){
    _unregister?.call();_unregister=null;
    for(final subject in _subjects){subject._forget();}
    _subjects=const [];_forgotten=true;
  }
}

final class ReviewedAssignedCourseCreation {
  ReviewedAssignedCourseCreation._(this._options,this._subject,this._text);
  final AssignedCourseCreationOptions _options;
  final AssignedCourseCreationSubject _subject;
  AssignedCourseCreationText? _text;
  _StaffCourseWire? _receipt;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false;
  AssignedCourseCreationText? get text=>_options._forgotten?null:_text;
  String? get subjectLabel=>text==null?null:_subject.label;
  bool get mayCheck=>_attempted&&!_busy&&!_finished&&!_contradiction&&text!=null&&_receipt!=null;
  void forget(){
    _unregister?.call();_unregister=null;_text=null;_receipt=null;
  }
}

enum AssignedCourseCreationOutcome {notSent,uncertain,recorded,observed}

// No native uniqueness or idempotency is inferred from a title. One bounded
// local unresolved class-scope attempt blocks another create, even with changed
// subject or content. A trusted independently matching record may advance it.
final _assignedCourseCreationFences=Expando<_LessonDraftFences>();

extension AssignedCourseCreationDirectory on SchoolDirectory {
  _LessonDraftFences _courseCreationFence(){
    var fence=_assignedCourseCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LessonDraftFences(_session.generation);_assignedCourseCreationFences[this]=fence;
    }
    return fence;
  }
  bool canReviewAssignedCourseCreation(SchoolMembership school,AssignedClass assigned){
    if(!school.canEditAssignedCourseDraft||_session.phase!=SessionPhase.signedIn||
        _session.protectedReadsSuspended){return false;}
    try{
      final path='${_assignedPath(school,assigned)}/learning-courses',fence=_courseCreationFence();
      return fence.mayReview(fence.key(path));
    }on DirectoryFailure{return false;}
  }
  Future<T> _courseCreationRun<T>(SchoolMembership school,AssignedClass assigned,AccessLease lease,
      CancelToken cancel,Future<T> Function(_AssignedCourseCreationReader) use)=>
    _withStaffFollowupTransport(cancel,(request)async{
      final reader=_AssignedCourseCreationReader(this,school,assigned,request,lease);
      await reader.live();
      final result=await use(reader);
      await reader.live();
      return result;
    });
  bool _creationOptionsCurrent(SchoolMembership school,AssignedClass assigned,AssignedCourseCreationOptions options)=>
    identical(options._directory,this)&&identical(options._school,school)&&identical(options._assigned,assigned)&&
    !options._forgotten&&_session.isCurrentBearer(options._lease)&&identical(options._fence,_courseCreationFence());
  bool _freshCreationBasis(AssignedCourseCreationOptions o)=>o._fence.mayReview(o._key)&&o._fence.epoch(o._key)==o._epoch;
  Future<AssignedCourseCreationOptions> assignedCourseCreationOptions(SchoolMembership school,AssignedClass assigned,
      {required CancelToken cancel})async{
    if(!canReviewAssignedCourseCreation(school,assigned)){throw _forbidden;}
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final result=await _courseCreationRun(school,assigned,lease,cancel,(reader)async{
      final fence=_courseCreationFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key)){throw _forbidden;}
      final subjects=await reader.options();
      if(!identical(fence,_courseCreationFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){throw _forbidden;}
      return AssignedCourseCreationOptions._(this,school,assigned,lease,fence,key,epoch,
        List.unmodifiable(subjects.map(AssignedCourseCreationSubject._)));
    });
    try{
      result._unregister=_session.registerAccessCleanup(lease,result.forget);
      if(!_creationOptionsCurrent(school,assigned,result)||!_freshCreationBasis(result)){
        result.forget();throw _forbidden;
      }
      return result;
    }on NoWorkspaceSession{result.forget();throw _signedOut;}
  }
  Future<ReviewedAssignedCourseCreation> reviewAssignedCourseCreation(SchoolMembership school,AssignedClass assigned,
      AssignedCourseCreationOptions options,AssignedCourseCreationSubject subject,String title,String summary,
      {required CancelToken cancel})async{
    final text=reviewAssignedCourseCreationText(title,summary),selected=subject._row;
    if(text==null||selected==null||!_creationOptionsCurrent(school,assigned,options)||
        !_freshCreationBasis(options)||!options._subjects.contains(subject)){throw _forbidden;}
    final review=await _courseCreationRun(school,assigned,options._lease,cancel,(reader)async{
      final subjects=await reader.options();
      if(!subjects.contains(selected)||!_creationOptionsCurrent(school,assigned,options)||
          !_freshCreationBasis(options)||subject._row!=selected){throw _forbidden;}
      return ReviewedAssignedCourseCreation._(options,subject,text);
    });
    try{
      review._unregister=_session.registerAccessCleanup(options._lease,review.forget);
      if(!canConfirmAssignedCourseCreation(school,assigned,review)){
        review.forget();throw _forbidden;
      }
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool canConfirmAssignedCourseCreation(SchoolMembership school,AssignedClass assigned,ReviewedAssignedCourseCreation review)=>
    review.text!=null&&review._subject._row!=null&&!review._attempted&&!review._busy&&!review._finished&&
    !review._contradiction&&_creationOptionsCurrent(school,assigned,review._options)&&_freshCreationBasis(review._options);

  Future<AssignedCourseCreationOutcome> confirmAssignedCourseCreation(SchoolMembership school,AssignedClass assigned,
      ReviewedAssignedCourseCreation review,{required bool confirmed,required CancelToken cancel})async{
    final text=review.text,selected=review._subject._row,o=review._options;
    if(!confirmed||text==null||selected==null||!canConfirmAssignedCourseCreation(school,assigned,review)){
      return AssignedCourseCreationOutcome.notSent;
    }
    review._busy=true;
    try{
      final result=await _courseCreationRun(school,assigned,o._lease,cancel,(reader)async{
        final subjects=await reader.options();
        if(!subjects.contains(selected)||review.text!=text||review._subject._row!=selected||
            !_creationOptionsCurrent(school,assigned,o)||!_freshCreationBasis(o)){return AssignedCourseCreationOutcome.notSent;}
        final raw=await reader.read(reader.path,8192,body:{
          'subjectId':selected.id,'title':text.title,'summary':text.summary,
        },beforeSend:(){
          reader.current();
          if(review._attempted||review.text!=text||review._subject._row!=selected||
              !_creationOptionsCurrent(school,assigned,o)||!o._fence.reserve(o._key,o._epoch)){
            throw _forbidden;
          }
          review._attempted=true;
        });
        final wire=_StaffCategoryWire(raw),receipt=_reviewedAssignedCourseWire(wire);wire._end();
        if(!_courseCreationMatches(text,selected,receipt)||
            RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(receipt.id)!=receipt.id){
          review._contradiction=true;throw _invalid;
        }
        // Only a valid native random ID in this exact closed 201 response
        // can authorize a subsequent point. No lookup by title or list scan.
        if(review.text!=text||!_creationOptionsCurrent(school,assigned,o)){throw _forbidden;}
        review._receipt=receipt;
        await reader.observe(review,selected,receipt);
        return AssignedCourseCreationOutcome.recorded;
      });
      if(result==AssignedCourseCreationOutcome.recorded&&review.text==text&&_creationOptionsCurrent(school,assigned,o)&&!review._contradiction){
        o._fence.recorded(o._key,o._epoch);review._finished=true;return result;
      }
      return review._attempted?AssignedCourseCreationOutcome.uncertain:result;
    }catch(_){return review._attempted?AssignedCourseCreationOutcome.uncertain:AssignedCourseCreationOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<AssignedCourseCreationOutcome> checkAssignedCourseCreation(SchoolMembership school,AssignedClass assigned,
      ReviewedAssignedCourseCreation review,{required CancelToken cancel})async{
    final o=review._options,text=review.text,selected=review._subject._row,receipt=review._receipt;
    if(text==null||selected==null||receipt==null||!review.mayCheck||!_creationOptionsCurrent(school,assigned,o)){
      return AssignedCourseCreationOutcome.uncertain;
    }
    review._busy=true;
    try{
      final result=await _courseCreationRun(school,assigned,o._lease,cancel,(reader)async{
        await reader.observe(review,selected,receipt);
        return AssignedCourseCreationOutcome.observed;
      });
      if(review.text==text&&_creationOptionsCurrent(school,assigned,o)&&!review._contradiction){
        review._finished=true;return result;
      }
      return AssignedCourseCreationOutcome.uncertain;
    }catch(_){return AssignedCourseCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

bool _courseCreationMatches(AssignedCourseCreationText text,_AssignedCourseCreationSubject selected,_StaffCourseWire receipt)=>
    receipt.subjectId==selected.id&&receipt.subject==selected.label&&receipt.title==text.title&&receipt.summary==text.summary&&
    receipt.state==StaffCourseState.draft&&receipt.revision==0;

final class _AssignedCourseCreationReader {
  _AssignedCourseCreationReader(this.directory,this.school,this.assigned,this.request,this.lease);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AssignedClass assigned;
  final CancelToken request;
  final AccessLease lease;
  String get base=>directory._assignedPath(school,assigned);
  String get path=>'$base/learning-courses';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||!school.canEditAssignedCourseDraft){throw _forbidden;}
    for(final id in [school.id,assigned.yearId,assigned.classId]){_comparisonId(id);}
    directory._assignedPath(school,assigned);
  }
  Future<void> live()async{
    current();
    try{if((await directory._session.access()).token!=lease.token){throw _signedOut;}}
    on NoWorkspaceSession{throw _signedOut;}
    current();
  }
  Future<void> prove()async{
    await live();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canEditAssignedCourseDraft||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){throw _forbidden;}
    final assignments=await directory._readAssignedClasses(exact.single,cancel:request,exactReviewProof:true,retryUnauthorized:false);
    await live();
    final matches=assignments.where((a)=>a.yearId==assigned.yearId&&a.classId==assigned.classId);
    if(matches.length!=1||matches.single.yearLabel!=assigned.yearLabel||matches.single.label!=assigned.label||
        matches.single.section!=assigned.section||matches.single.startsOn!=assigned.startsOn||matches.single.endsOn!=assigned.endsOn){
      throw _forbidden;
    }
  }
  Future<List<_AssignedCourseCreationSubject>> options()async{
    await prove();
    final wire=_StaffCategoryWire(await read('$base/learning-options',256*1024));
    final options=wire._object(5,(key)=>switch(key){
      'canManage'=>wire._boolean(),
      'classLabel'||'section'||'yearLabel'=>wire._string(),
      'subjects'=>wire._comparisonArray(400,()=>wire._object(3,(name)=>switch(name){
        'id'||'code'||'label'=>wire._string(),_=>throw _invalid,
      })),
      _=>throw _invalid,
    });wire._end();
    if(options['canManage']!=true||options['classLabel']!=assigned.label||options['section']!=assigned.section||options['yearLabel']!=assigned.yearLabel){
      throw _forbidden;
    }
    final ids=<String>{},codes=<String>{},subjects=<_AssignedCourseCreationSubject>[];
    for(final row in options['subjects'] as List<Map<String,Object?>>){
      final id=_comparisonId(row['id']),code=_field(row,'code',40),label=_field(row,'label',100);
      if(!ids.add(id)||!codes.add(code)){throw _invalid;}
      subjects.add((id:id,code:code,label:label));
    }
    await prove();
    await live();
    return List.unmodifiable(subjects);
  }
  Future<void> observe(ReviewedAssignedCourseCreation review,_AssignedCourseCreationSubject selected,_StaffCourseWire receipt)async{
    if(!(await options()).contains(selected)){throw _forbidden;}
    final actual=_reviewedAssignedCourseDetail(await read('$path/${receipt.id}',_assignedCourseDetailBound));
    if(!(await options()).contains(selected)){throw _forbidden;}
    if(actual.course!=receipt||actual.lessons.isNotEmpty){review._contradiction=true;throw _invalid;}
    await live();
  }
  Future<String> read(String url,int bound,{Map<String,Object?>? body,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await live();
      if(body!=null){
        if(beforeSend==null){throw _invalid;}
        beforeSend();
      }
      final response=await directory._dio.request<ResponseBody>(url,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'POST',responseType:ResponseType.stream,
          contentType:body==null?null:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==(body==null?200:201),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=response.data;await live();
      final received=remaining,envelope=_assignedCourseDraftEnvelope(response.headers,bound);
      if(received==null){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      await live();return raw;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
}
