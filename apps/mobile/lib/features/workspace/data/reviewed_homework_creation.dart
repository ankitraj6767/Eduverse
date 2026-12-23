part of 'school_directory.dart';

final class HomeworkCreationChoices {
  HomeworkCreationChoices._(this._assigned,this._bearer,this._options);
  final AssignedClass _assigned;
  final String _bearer;
  final _PrivateHomeworkOptions _options;
  List<HomeworkCreationTerm> get terms=>List.unmodifiable([
    for(final t in _options.terms.values) HomeworkCreationTerm._(this,t),
  ]);
  List<HomeworkCreationSubject> get subjects=>List.unmodifiable([
    for(final s in _options.subjects.values) HomeworkCreationSubject._(this,s),
  ]);
}
final class HomeworkCreationTerm {
  const HomeworkCreationTerm._(this._owner,this._term);
  final HomeworkCreationChoices _owner;
  final _PrivateHomeworkTerm _term;
  String get label=>_term.label;
  DateTime get startsOn=>_term.start;
  DateTime get endsOn=>_term.end;
}
final class HomeworkCreationSubject {
  const HomeworkCreationSubject._(this._owner,this._subject);
  final HomeworkCreationChoices _owner;
  final _PrivateHomeworkSubject _subject;
  String get code=>_subject.code;
  String get label=>_subject.label;
}
final class HomeworkCreationProposal {
  const HomeworkCreationProposal._(this._owner,this.term,this.subject,this.dueOn,this.title,this.instructions);
  final HomeworkCreationChoices _owner;
  final HomeworkCreationTerm term;
  final HomeworkCreationSubject subject;
  final DateTime dueOn;
  final String title,instructions;
  Map<String,Object?> get _body=>{'termId':term._term.id,'subjectId':subject._subject.id,
    'dueOn':_schoolDatePath(dueOn),'title':title,'instructions':instructions};

  static HomeworkCreationProposal? prepare(HomeworkCreationChoices choices,
      HomeworkCreationTerm term,HomeworkCreationSubject subject,String due,String title,String instructions){
    if(!identical(term._owner,choices)||!identical(subject._owner,choices))return null;
    final date=_parseLeaveDay(due),t=title.trim(),i=instructions.trim();
    if(date==null||date.year<1||date.isBefore(term.startsOn)||date.isAfter(term.endsOn)||
        t.isEmpty||t.length>140||i.isEmpty||i.length>4000||
        !HomeworkCreationProof.validText(t)||!HomeworkCreationProof.validText(i)||
        _privateHomeworkUnsafeLabel.hasMatch(t)||_staffHwUnsafeText.hasMatch(i)||
        _privateHomeworkUnsafeBody.hasMatch(i)){
      return null;
    }
    return HomeworkCreationProposal._(choices,term,subject,date,t,i);
  }
}
final class ReviewedHomeworkCreation {
  ReviewedHomeworkCreation._(this._school,this._assigned,this._proposal,this._bearer,
    this._operation,this._fingerprint,this._homeworkId,this._key,this._epoch);
  final SchoolMembership _school;
  final AssignedClass _assigned;
  HomeworkCreationProposal? _proposal;
  final String _bearer,_operation,_fingerprint,_homeworkId;
  final int _key,_epoch;
  bool _used=false;
  bool get mayCheck=>_used&&_proposal!=null;
  bool get mayConfirm=>!_used&&_proposal!=null;
  void forget(){_proposal=null;}
}
enum HomeworkCreationOutcome {notSent,uncertain,recorded,observed}
final _reviewedHomeworkCreationFences=Expando<_LessonDraftFences>();

extension ReviewedHomeworkCreationDirectory on SchoolDirectory {
  _LessonDraftFences _homeworkCreationFence(){
    var fence=_reviewedHomeworkCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LessonDraftFences(_session.generation);
      _reviewedHomeworkCreationFences[this]=fence;
    }
    return fence;
  }
  Future<HomeworkCreationChoices> homeworkCreationChoices(SchoolMembership school,AssignedClass assigned,
      {required CancelToken cancel})=>
    _privateHomeworkRun(school,assigned,cancel,(reader)async{
      final fence=_homeworkCreationFence(),key=fence.key(reader.path);
      if(!fence.mayReview(key))throw _forbidden;
      final options=await reader.prove();
      if(!identical(fence,_homeworkCreationFence())||!fence.mayReview(key))throw _forbidden;
      return HomeworkCreationChoices._(assigned,reader.bearer,options);
    });

  Future<ReviewedHomeworkCreation> reviewHomeworkCreation(SchoolMembership school,AssignedClass assigned,
      HomeworkCreationProposal proposal,{required CancelToken cancel})=>
    _privateHomeworkRun(school,assigned,cancel,(reader)async{
      final fence=_homeworkCreationFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key))throw _forbidden;
      final scoped=_ReviewedHomeworkCreationReader(reader,proposal);
      await scoped.proveSelection();
      final raw=await scoped.post('/review',proposal._body,expected:[200],bound:32768);
      final wire=_StaffCategoryWire(raw);
      final result=wire._object(12,(field)=>switch(field){
        'schoolId'||'yearId'||'classId'||'termId'||'subjectId'||'termStartsOn'||'termEndsOn'||
        'dueOn'||'title'||'instructions'||'operationId'||'expectedFingerprint'=>wire._string(),
        _=>throw _invalid,
      });
      wire._end();
      scoped.requireScope(result);
      final operation=result['operationId'] as String,fingerprint=result['expectedFingerprint'] as String;
      if(!HomeworkCreationProof.nonce(operation)||!ClassCatalogueProof.exactFingerprint(fingerprint)||
          result['termId']!=proposal.term._term.id||result['subjectId']!=proposal.subject._subject.id||
          result['termStartsOn']!=_schoolDatePath(proposal.term.startsOn)||
          result['termEndsOn']!=_schoolDatePath(proposal.term.endsOn)||
          result['dueOn']!=_schoolDatePath(proposal.dueOn)||result['title']!=proposal.title||
          result['instructions']!=proposal.instructions||scoped.fingerprint(operation)!=fingerprint){
        throw _invalid;
      }
      await scoped.proveSelection();
      if(!identical(fence,_homeworkCreationFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return ReviewedHomeworkCreation._(school,assigned,proposal,reader.bearer,operation,fingerprint,
        scoped.homeworkId(operation),key,epoch);
    });

  bool canConfirmHomeworkCreation(SchoolMembership school,AssignedClass assigned,ReviewedHomeworkCreation review){
    if(!review.mayConfirm||!identical(review._school,school)||!identical(review._assigned,assigned)||
        !school.canReviewAssignedPrivateHomework||_session.phase!=SessionPhase.signedIn||
        _session.protectedReadsSuspended){
      return false;
    }
    try {
      final fence=_homeworkCreationFence(),key=fence.key(_assignedPath(school,assigned));
      return key==review._key&&fence.mayReview(key)&&fence.epoch(key)==review._epoch;
    }on DirectoryFailure{return false;}
  }

  Future<HomeworkCreationOutcome> confirmHomeworkCreation(SchoolMembership school,AssignedClass assigned,
      ReviewedHomeworkCreation review,{required CancelToken cancel}) async{
    final proposal=review._proposal;
    if(proposal==null||!canConfirmHomeworkCreation(school,assigned,review))return HomeworkCreationOutcome.notSent;
    var sent=false;
    final fence=_homeworkCreationFence();
    try{
      final outcome=await _privateHomeworkRun(school,assigned,cancel,(reader)async{
        final scoped=_ReviewedHomeworkCreationReader(reader,proposal);
        scoped.requireReview(review);
        await scoped.proveSelection();
        final receipt=await scoped.post('/confirm',{
          ...proposal._body,'operationId':review._operation,'expectedFingerprint':review._fingerprint,
        },expected:[200,201],bound:2048,beforeSend:(){
          reader.current();
          if(!identical(review._proposal,proposal)||!canConfirmHomeworkCreation(school,assigned,review)||
              !identical(fence,_homeworkCreationFence())||
              !fence.reserve(review._key,review._epoch)){
            throw _forbidden;
          }
          review._used=true;sent=true;
        });
        scoped.requireReceipt(receipt,review);
        await scoped.observe(review);
        if(!identical(review._proposal,proposal))throw _forbidden;
        return HomeworkCreationOutcome.recorded;
      });
      if(!identical(review._proposal,proposal)||!identical(fence,_homeworkCreationFence())){
        return HomeworkCreationOutcome.uncertain;
      }
      fence.recorded(review._key,review._epoch);
      return outcome;
    }catch(_){return sent?HomeworkCreationOutcome.uncertain:HomeworkCreationOutcome.notSent;}
  }

  Future<HomeworkCreationOutcome> checkHomeworkCreation(SchoolMembership school,AssignedClass assigned,
      ReviewedHomeworkCreation review,{required CancelToken cancel}) async{
    final proposal=review._proposal;
    if(proposal==null||!review.mayCheck||!identical(review._school,school)||
        !identical(review._assigned,assigned)){
      return HomeworkCreationOutcome.uncertain;
    }
    final fence=_homeworkCreationFence();
    try{
      final outcome=await _privateHomeworkRun(school,assigned,cancel,(reader)async{
        final scoped=_ReviewedHomeworkCreationReader(reader,proposal);
        scoped.requireReview(review);
        await scoped.observe(review);
        if(!identical(review._proposal,proposal))throw _forbidden;
        return HomeworkCreationOutcome.observed;
      });
      if(!identical(review._proposal,proposal)||!identical(fence,_homeworkCreationFence())){
        return HomeworkCreationOutcome.uncertain;
      }
      fence.recorded(review._key,review._epoch);
      return outcome;
    }catch(_){return HomeworkCreationOutcome.uncertain;}
  }
}

final class _ReviewedHomeworkCreationReader {
  _ReviewedHomeworkCreationReader(this.reader,this.proposal);
  final _PrivateHomeworkReader reader;
  final HomeworkCreationProposal proposal;
  String get base=>'${reader.path}/homework/reviewed-creation';
  String get actor=>ClassCatalogueProof.actor(reader.lease.token);
  List<String> get scope=>[reader.school.id,reader.assigned.yearId,reader.assigned.classId];
  String fingerprint(String operation)=>HomeworkCreationProof.fingerprint(actor,scope,operation,
    proposal.term._term.id,proposal.subject._subject.id,_schoolDatePath(proposal.dueOn),
    proposal.title,proposal.instructions);
  String homeworkId(String operation)=>HomeworkCreationProof.homeworkId(actor,scope,operation);

  Future<void> proveSelection()async{
    if(!identical(proposal._owner._assigned,reader.assigned)||proposal._owner._bearer!=reader.bearer){
      throw _forbidden;
    }
    final options=await reader.prove();
    if(options.terms[proposal.term._term.id]!=proposal.term._term||
        options.subjects[proposal.subject._subject.id]!=proposal.subject._subject){
      throw _forbidden;
    }
    await reader.live();
  }
  void requireScope(Map<String,Object?> result){
    if(result['schoolId']!=scope[0]||result['yearId']!=scope[1]||result['classId']!=scope[2]){
      throw _invalid;
    }
  }
  void requireReview(ReviewedHomeworkCreation review){
    reader.current();
    if(review._bearer!=reader.bearer||!identical(review._proposal,proposal)||
        !identical(review._school,reader.school)||!identical(review._assigned,reader.assigned)||
        review._fingerprint!=fingerprint(review._operation)||review._homeworkId!=homeworkId(review._operation)){
      throw _forbidden;
    }
  }

  void requireReceipt(String raw,ReviewedHomeworkCreation review){
    final wire=_StaffCategoryWire(raw);
    final result=wire._object(6,(key)=>switch(key){
      'schoolId'||'yearId'||'classId'||'operationId'||'homeworkId'||'intentFingerprint'=>wire._string(),
      _=>throw _invalid,
    });
    wire._end();requireScope(result);
    if(result['operationId']!=review._operation||result['homeworkId']!=review._homeworkId||
        result['intentFingerprint']!=review._fingerprint){
      throw _invalid;
    }
  }
  Future<void> observe(ReviewedHomeworkCreation review)async{
    // The native receipt reconstructs the immutable recorded intent from the
    // deterministic row and creation audit; no current term dates, draft state
    // or publication are required or asserted. No list or content reread.
    await reader.proveAuthority();
    requireReview(review);
    requireReceipt(await reader.read('$base/receipts/${review._operation}',2048),review);
    await reader.proveAuthority();
    await reader.live();
  }

  Future<String> post(String suffix,Map<String,Object?> body,{required List<int> expected,
      required int bound,void Function()? beforeSend}) async{
    ResponseBody? remaining;
    try{
      await reader.live();
      beforeSend?.call();
      final response=await reader.directory._dio.post<ResponseBody>('$base$suffix',data:body,
        cancelToken:reader.request,options:Options(responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:expected.contains,
          contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${reader.lease.token}',
            'Accept':'application/json','Cache-Control':'no-store'}));
      remaining=response.data;
      await reader.live();
      final stream=remaining;
      if(stream==null||!expected.contains(response.statusCode)||
          !_staffFollowupPrivateReceipt(response.headers)||!_exactPrivateHomeworkTaskHeaders(response.headers)){
        throw _invalid;
      }
      final length=response.headers.value('content-length')?.trim();
      final encoding=response.headers.value('content-encoding')?.trim().toLowerCase();
      if(length!=null&&int.parse(length)>bound)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:bound,
        ensureCurrent:reader.current,abort:reader.request.cancel);
      if((encoding==null||encoding=='identity')&&length!=null&&utf8.encode(raw).length!=int.parse(length)){
        throw _invalid;
      }
      await reader.live();
      return raw;
    }on DioException catch(error){
      await reader.live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException {throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null){
        unawaited(_discardInvalidHomeworkEnvelope(body));
      }
    }
  }
}
