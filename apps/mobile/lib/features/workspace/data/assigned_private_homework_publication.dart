part of 'school_directory.dart';

enum PrivateHomeworkPublishOutcome { notSent, uncertain, recorded, observed }

final class ReviewedPrivateHomeworkPublication {
  ReviewedPrivateHomeworkPublication._(this._basis);
  PrivateHomeworkTaskReview? _basis;
  bool _used=false,_laterSeen=false;
  String? get title=>_basis?.choice.title;
  int? get revision=>_basis?.revision;
  bool get mayCheck=>_basis!=null&&_used;
  void forget() { _basis=null; }
}

final class _PrivateHomeworkPublicationFence {
  _PrivateHomeworkPublicationFence(this.generation);
  final int generation;
  final _salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  int key(PrivateHomeworkTaskChoice choice)=>Object.hash(_salt,choice._assigned._schoolId,
    choice._assigned.yearId,choice._assigned.classId,choice._id);
  bool available(PrivateHomeworkTaskChoice choice)=>
      attempted.length<2048&&!attempted.contains(key(choice));
  bool claim(PrivateHomeworkTaskChoice choice)=>available(choice)&&attempted.add(key(choice));
}
final _privateHomeworkPublicationFences=Expando<_PrivateHomeworkPublicationFence>();

bool _samePrivateHomeworkPublicationContent(PrivateHomeworkTaskReview basis,_PublishedHomeworkWire row) {
  final choice=basis.choice;
  return row.id==choice._id&&row.termId==choice._term.id&&row.subjectId==choice._subject.id&&
      row.subject==choice.subject&&row.title==choice.title&&row.due==choice.dueOn&&
      row.instructions==basis.instructions&&_privateHomeworkInstructionHash(row.instructions)==choice._instructionHash;
}

extension PrivateHomeworkPublicationDirectory on SchoolDirectory {
  _PrivateHomeworkPublicationFence _privateHomeworkPublicationFence() {
    var fence=_privateHomeworkPublicationFences[this];
    if(fence==null||fence.generation!=_session.generation) {
      fence=_PrivateHomeworkPublicationFence(_session.generation);
      _privateHomeworkPublicationFences[this]=fence;
    }
    return fence;
  }

  bool canPreparePrivateHomeworkPublication(SchoolMembership school,AssignedClass assigned,
      PrivateHomeworkTaskReview basis) {
    if(!school.canReviewAssignedPrivateHomework||
        _session.phase!=SessionPhase.signedIn||_session.protectedReadsSuspended||
        !identical(basis.choice._assigned,assigned)||basis.revision>=9007199254740991) {
      return false;
    }
    try { _assignedPath(school,assigned); }
    on DirectoryFailure { return false; }
    return _privateHomeworkPublicationFence().available(basis.choice);
  }

  Future<ReviewedPrivateHomeworkPublication> preparePrivateHomeworkPublication(
      SchoolMembership school,AssignedClass assigned,PrivateHomeworkTaskReview basis,
      {required CancelToken cancel}) async {
    if(!canPreparePrivateHomeworkPublication(school,assigned,basis)) throw _forbidden;
    final fresh=await readAssignedPrivateHomeworkDraft(school,assigned,basis.choice,cancel:cancel);
    if(fresh.instructions!=basis.instructions||fresh.revision!=basis.revision||
        !canPreparePrivateHomeworkPublication(school,assigned,basis)) {
      throw _forbidden;
    }
    return ReviewedPrivateHomeworkPublication._(basis);
  }

  Future<_PublishedHomeworkWire> _publicationFresh(_PrivateHomeworkReader reader,
      PrivateHomeworkTaskReview basis) async {
    final choice=basis.choice;
    if(!identical(choice._assigned,reader.assigned)||choice._bearer!=reader.bearer) throw _forbidden;
    final before=await reader.prove();
    reader.verifyChoiceOptions(choice,before);
    final wire=_StaffCategoryWire(await reader.read('${reader.path}/homework/${choice._id}',32768));
    final row=_privateHomeworkTaskWire(wire);
    wire._end();
    final after=await reader.prove();
    reader.verifyChoiceOptions(choice,after);
    await reader.live();
    return row;
  }

  bool _observePrivateHomeworkPublication(ReviewedPrivateHomeworkPublication review,
      PrivateHomeworkTaskReview basis,_PublishedHomeworkWire row) {
    if(row.revision>basis.revision+1) review._laterSeen=true;
    return !review._laterSeen&&row.published&&row.revision==basis.revision+1&&
      _samePrivateHomeworkPublicationContent(basis,row);
  }

  Future<PrivateHomeworkPublishOutcome> confirmPrivateHomeworkPublication(
      SchoolMembership school,AssignedClass assigned,ReviewedPrivateHomeworkPublication review,
      {required CancelToken cancel}) async {
    final basis=review._basis;
    if(basis==null||review._used||!canPreparePrivateHomeworkPublication(school,assigned,basis)) {
      return PrivateHomeworkPublishOutcome.notSent;
    }
    var sent=false;
    try {
      final outcome=await _privateHomeworkRun(school,assigned,cancel,(reader) async {
        final before=await _publicationFresh(reader,basis);
        if(before.published||before.revision!=basis.revision||
            !_samePrivateHomeworkPublicationContent(basis,before)) {
          return PrivateHomeworkPublishOutcome.notSent;
        }
        final receipt=await _sendPrivateHomeworkPublication(reader,basis,(){
          reader.current();
          if(review._used||!identical(review._basis,basis)||
              !canPreparePrivateHomeworkPublication(school,assigned,basis)||
              !_privateHomeworkPublicationFence().claim(basis.choice)) {
            throw _forbidden;
          }
          review._used=true;sent=true;
        });
        if(!_observePrivateHomeworkPublication(review,basis,receipt)) throw _invalid;
        final observed=await _publicationFresh(reader,basis);
        if(!_observePrivateHomeworkPublication(review,basis,observed)||
            receipt!=observed||!identical(review._basis,basis)) {
          throw _invalid;
        }
        return PrivateHomeworkPublishOutcome.recorded;
      });
      return identical(review._basis,basis)?outcome:PrivateHomeworkPublishOutcome.uncertain;
    } catch(_) {
      return sent?PrivateHomeworkPublishOutcome.uncertain:PrivateHomeworkPublishOutcome.notSent;
    }
  }

  Future<PrivateHomeworkPublishOutcome> checkPrivateHomeworkPublication(
      SchoolMembership school,AssignedClass assigned,ReviewedPrivateHomeworkPublication review,
      {required CancelToken cancel}) async {
    final basis=review._basis;
    if(basis==null||!review._used) return PrivateHomeworkPublishOutcome.uncertain;
    try {
      final outcome=await _privateHomeworkRun(school,assigned,cancel,(reader) async {
        final row=await _publicationFresh(reader,basis);
        if(!_observePrivateHomeworkPublication(review,basis,row)||
            !identical(review._basis,basis)) {
          throw _invalid;
        }
        return PrivateHomeworkPublishOutcome.observed;
      });
      return identical(review._basis,basis)?outcome:PrivateHomeworkPublishOutcome.uncertain;
    } catch(_) {
      return PrivateHomeworkPublishOutcome.uncertain;
    }
  }

  Future<_PublishedHomeworkWire> _sendPrivateHomeworkPublication(_PrivateHomeworkReader reader,
      PrivateHomeworkTaskReview basis,void Function() claim) async {
    final choice=basis.choice;
    final options=await reader.prove();
    reader.verifyChoiceOptions(choice,options);
    await reader.live();
    ResponseBody? remaining;
    try {
      // The original exact reviewed point read, latest assignment/option
      // proof and one-use per-task fence precede the sole deliberate PUT.
      claim();
      final response=await _dio.put<ResponseBody>(
        '${reader.path}/homework/${choice._id}/publication',
        data:{'published':true,'expectedRevision':basis.revision},
        cancelToken:reader.request,options:Options(responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:Headers.jsonContentType,headers:{
            'Authorization':'Bearer ${reader.lease.token}','Accept':'application/json','Cache-Control':'no-store',
          }));
      remaining=response.data;
      await reader.live();
      final body=remaining;
      if(body==null||!_staffFollowupPrivateReceipt(response.headers)||
          !_exactPrivateHomeworkTaskHeaders(response.headers)) {
        throw _invalid;
      }
      final length=response.headers.value('content-length')?.trim();
      final encoding=response.headers.value('content-encoding')?.trim().toLowerCase();
      if(length!=null&&int.parse(length)>32768) throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:32768,
        ensureCurrent:reader.current,abort:reader.request.cancel);
      if((encoding==null||encoding=='identity')&&length!=null&&utf8.encode(raw).length!=int.parse(length)) {
        throw _invalid;
      }
      await reader.live();
      final wire=_StaffCategoryWire(raw);
      final result=_privateHomeworkTaskWire(wire);
      wire._end();
      return result;
    } on DioException catch(error) {
      await reader.live();
      throw switch(error.response?.statusCode){
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException { throw _invalid; }
    finally {
      final body=remaining;
      if(body!=null) {
        unawaited(_discardInvalidHomeworkEnvelope(body));
      }
    }
  }
}
