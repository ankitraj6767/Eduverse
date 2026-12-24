part of 'school_directory.dart';

// Ordinary currently-published homework unpublication; not learner withdrawal,
// submission deletion, grading, enrollment, or automatic republication.
enum HomeworkUnpublishOutcome {notSent,uncertain,recorded,observed}

final class PublishedHomeworkChoice {
  PublishedHomeworkChoice._(this._directory,this._school,this._assigned,this._lease,this._choice);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final AccessLease _lease;
  PrivateHomeworkTaskChoice? _choice;
  String? get title=>_choice?.title;
  String? get subject=>_choice?.subject;
  DateTime? get dueOn=>_choice?.dueOn;
  void _forget(){_choice=null;}
}

final class PublishedHomeworkCursor {
  const PublishedHomeworkCursor._(this._directory,this._school,this._assigned,this._lease,this._after);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final AssignedClass _assigned;
  final AccessLease _lease;
  final String _after;
}

final class PublishedHomeworkPage {
  PublishedHomeworkPage._(this._choices,this._next);
  List<PublishedHomeworkChoice> _choices;
  PublishedHomeworkCursor? _next;
  void Function()? _unregister;
  List<PublishedHomeworkChoice> get tasks=>_choices;
  PublishedHomeworkCursor? get next=>_next;
  void forget(){
    _unregister?.call();_unregister=null;
    for(final choice in _choices){choice._forget();}
    _choices=const [];_next=null;
  }
}

final class ReviewedHomeworkUnpublish {
  ReviewedHomeworkUnpublish._(this._choice,this._basis,this._fence);
  final PublishedHomeworkChoice _choice;
  PrivateHomeworkTaskReview? _basis;
  final _PrivateHomeworkPublicationFence _fence;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false,_acknowledged=false;
  String? get title=>_basis?.choice.title;
  String? get subject=>_basis?.choice.subject;
  String? get termLabel=>_basis?.termLabel;
  DateTime? get dueOn=>_basis?.choice.dueOn;
  String? get instructions=>_basis?.instructions;
  int? get revision=>_basis?.revision;
  bool get mayCheck=>_basis!=null&&_attempted&&!_busy&&!_finished&&!_contradiction;
  void forget(){_unregister?.call();_unregister=null;_basis=null;}
}

final class _PublishedHomeworkReader extends _PrivateHomeworkReader {
  _PublishedHomeworkReader(super.directory,super.school,super.assigned,super.path,
    super.lifetime,super.request,super.lease);
  @override
  void current(){
    super.current();
    if(!directory._session.isCurrentBearer(lease)){throw _signedOut;}
  }
  Future<_PublishedHomeworkWire> point(PrivateHomeworkTaskChoice choice)async{
    if(!identical(choice._assigned,assigned)||choice._bearer!=bearer){throw _forbidden;}
    final before=await prove();
    verifyChoiceOptions(choice,before);
    final wire=_StaffCategoryWire(await read('$path/homework/${choice._id}',32768));
    final row=_privateHomeworkTaskWire(wire);wire._end();
    final after=await prove();verifyChoiceOptions(choice,after);await live();
    return row;
  }
  Future<_PublishedHomeworkWire> unpublish(PrivateHomeworkTaskReview basis,void Function() claim)async{
    final choice=basis.choice,options=await prove();
    verifyChoiceOptions(choice,options);
    await live();
    ResponseBody? remaining;
    try{
      claim();
      final reply=await directory._dio.put<ResponseBody>(
        '$path/homework/${choice._id}/publication',
        data:{'published':false,'expectedRevision':basis.revision},
        cancelToken:request,options:Options(responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;await live();
      final body=remaining,envelope=_classCreationEnvelope(reply.headers,32768);
      if(reply.statusCode!=200||body==null||!_exactPrivateHomeworkTaskHeaders(reply.headers)){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:32768,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){throw _invalid;}
      await live();
      final wire=_StaffCategoryWire(raw),row=_privateHomeworkTaskWire(wire);
      wire._end();return row;
    }on DioException catch(error){
      await live();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){unawaited(_discardInvalidHomeworkEnvelope(body));}}
  }
}

extension ReviewedPublishedHomeworkDirectory on SchoolDirectory {
  Future<T> _publishedHomeworkRun<T>(SchoolMembership school,AssignedClass assigned,AccessLease lease,
      CancelToken cancel,Future<T> Function(_PublishedHomeworkReader) action)async{
    if(!school.canReviewAssignedPrivateHomework||!_session.isCurrentBearer(lease)){throw _forbidden;}
    final path=_assignedPath(school,assigned);
    _comparisonId(school.id);_comparisonId(assigned.yearId);_comparisonId(assigned.classId);
    return _withStaffFollowupTransport(cancel,(request)async{
      final reader=_PublishedHomeworkReader(this,school,assigned,path,cancel,request,lease);
      await reader.live();
      try{
        final result=await action(reader);await reader.live();return result;
      }on FormatException{throw _invalid;}
    });
  }
  Future<PublishedHomeworkPage> publishedHomeworkTasks(SchoolMembership school,AssignedClass assigned,
      {PublishedHomeworkCursor? after,required CancelToken cancel})async{
    if(!school.canReviewAssignedPrivateHomework){throw _forbidden;}
    if(after!=null&&(!identical(after._directory,this)||!identical(after._school,school)||!identical(after._assigned,assigned))){throw _forbidden;}
    final lease=after?._lease??await _session.access();
    final page=await _publishedHomeworkRun(school,assigned,lease,cancel,(reader)async{
      final before=await reader.prove();
      final wire=_StaffCategoryWire(await reader.read('${reader.path}/homework',512*1024,
        query:{'limit':_privateHomeworkPageSize+1,'after':?after?._after}));
      final rows=wire._comparisonArray(_privateHomeworkPageSize+1,()=>_privateHomeworkTaskWire(wire));wire._end();
      final selected=<PublishedHomeworkChoice>[];
      String? prior=after?._after;
      for(var i=0;i<rows.length;i++){
        final row=rows[i],previous=prior;
        if(previous!=null&&row.id.compareTo(previous)<=0){throw _invalid;}
        prior=row.id;
        final choice=reader.choice(row,before);
        if(row.published&&i<_privateHomeworkPageSize){
          selected.add(PublishedHomeworkChoice._(this,school,assigned,lease,choice));
        }
      }
      final current=await reader.prove();
      for(final choice in selected){reader.verifyChoiceOptions(choice._choice!,current);}
      return PublishedHomeworkPage._(List.unmodifiable(selected),rows.length>_privateHomeworkPageSize
        ?PublishedHomeworkCursor._(this,school,assigned,lease,rows[_privateHomeworkPageSize-1].id):null);
    });
    try{
      page._unregister=_session.registerAccessCleanup(lease,page.forget);
      return page;
    }on NoWorkspaceSession{page.forget();throw _signedOut;}
  }

  bool _publishedHomeworkChoiceCurrent(SchoolMembership school,AssignedClass assigned,PublishedHomeworkChoice selection)=>
    identical(selection._directory,this)&&identical(selection._school,school)&&identical(selection._assigned,assigned)&&selection._choice!=null&&
    _session.isCurrentBearer(selection._lease)&&school.canReviewAssignedPrivateHomework;

  Future<ReviewedHomeworkUnpublish> reviewHomeworkUnpublish(SchoolMembership school,AssignedClass assigned,
      PublishedHomeworkChoice selection,{required CancelToken cancel})async{
    final choice=selection._choice,fence=_privateHomeworkPublicationFence();
    if(choice==null||!_publishedHomeworkChoiceCurrent(school,assigned,selection)||
        choice._revision>=9007199254740991||!fence.available(choice)){throw _forbidden;}
    final review=await _publishedHomeworkRun(school,assigned,selection._lease,cancel,(reader)async{
      final row=await reader.point(choice),basis=PrivateHomeworkTaskReview._(choice,row.instructions);
      if(!row.published||row.revision!=choice._revision||!_samePrivateHomeworkPublicationContent(basis,row)||
          !identical(selection._choice,choice)||!identical(fence,_privateHomeworkPublicationFence())||!fence.available(choice)){
        throw _forbidden;
      }
      return ReviewedHomeworkUnpublish._(selection,basis,fence);
    });
    try{
      review._unregister=_session.registerAccessCleanup(selection._lease,review.forget);
      if(!_publishedHomeworkChoiceCurrent(school,assigned,selection)||!fence.available(choice)){
        review.forget();throw _forbidden;
      }
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }

  bool canConfirmHomeworkUnpublish(SchoolMembership school,AssignedClass assigned,ReviewedHomeworkUnpublish review){
    final basis=review._basis;
    return basis!=null&&!review._attempted&&!review._busy&&!review._finished&&!review._contradiction&&
      _publishedHomeworkChoiceCurrent(school,assigned,review._choice)&&
      identical(review._fence,_privateHomeworkPublicationFence())&&review._fence.available(basis.choice);
  }

  bool _observeHomeworkUnpublish(ReviewedHomeworkUnpublish review,PrivateHomeworkTaskReview basis,_PublishedHomeworkWire row){
    final next=basis.revision+1,immutable=_samePrivateHomeworkPublicationContent(basis,row);
    final match=immutable&&!row.published&&row.revision==next;
    if(!immutable||row.revision<basis.revision||row.revision>next||(row.revision==next&&!match)||
        (row.revision==basis.revision&&(!row.published||review._acknowledged))){review._contradiction=true;}
    return !review._contradiction&&match&&identical(review._basis,basis);
  }

  Future<HomeworkUnpublishOutcome> confirmHomeworkUnpublish(SchoolMembership school,AssignedClass assigned,
      ReviewedHomeworkUnpublish review,{required bool confirmed,required CancelToken cancel})async{
    final basis=review._basis;
    if(!confirmed||basis==null||!canConfirmHomeworkUnpublish(school,assigned,review)){return HomeworkUnpublishOutcome.notSent;}
    review._busy=true;
    try{
      final outcome=await _publishedHomeworkRun(school,assigned,review._choice._lease,cancel,(reader)async{
        final before=await reader.point(basis.choice);
        if(!before.published||before.revision!=basis.revision||!_samePrivateHomeworkPublicationContent(basis,before)){
          return HomeworkUnpublishOutcome.notSent;
        }
        final receipt=await reader.unpublish(basis,(){
          reader.current();
          if(review._attempted||!identical(review._basis,basis)||
              !_publishedHomeworkChoiceCurrent(school,assigned,review._choice)||
              !identical(review._fence,_privateHomeworkPublicationFence())||!review._fence.claim(basis.choice)){
            throw _forbidden;
          }
          review._attempted=true;
        });
        if(!_observeHomeworkUnpublish(review,basis,receipt)){
          // A structurally valid wrong acknowledgement is not a trusted receipt.
          review._contradiction=true;throw _invalid;
        }
        review._acknowledged=true;
        final fresh=await reader.point(basis.choice);
        if(!_observeHomeworkUnpublish(review,basis,fresh)||fresh!=receipt){throw _invalid;}
        return HomeworkUnpublishOutcome.recorded;
      });
      if(outcome==HomeworkUnpublishOutcome.recorded&&identical(review._basis,basis)&&
          _publishedHomeworkChoiceCurrent(school,assigned,review._choice)&&!review._contradiction){
        review._finished=true;return outcome;
      }
      return review._attempted?HomeworkUnpublishOutcome.uncertain:outcome;
    }catch(_){return review._attempted?HomeworkUnpublishOutcome.uncertain:HomeworkUnpublishOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<HomeworkUnpublishOutcome> checkHomeworkUnpublish(SchoolMembership school,AssignedClass assigned,
      ReviewedHomeworkUnpublish review,{required CancelToken cancel})async{
    final basis=review._basis;
    if(basis==null||!review.mayCheck||!_publishedHomeworkChoiceCurrent(school,assigned,review._choice)||
        !identical(review._fence,_privateHomeworkPublicationFence())){return HomeworkUnpublishOutcome.uncertain;}
    review._busy=true;
    try{
      final matched=await _publishedHomeworkRun(school,assigned,review._choice._lease,cancel,(reader)async{
        final row=await reader.point(basis.choice);
        return _observeHomeworkUnpublish(review,basis,row);
      });
      if(matched&&identical(review._basis,basis)&&
          _publishedHomeworkChoiceCurrent(school,assigned,review._choice)&&!review._contradiction){
        review._finished=true;return HomeworkUnpublishOutcome.observed;
      }
      return HomeworkUnpublishOutcome.uncertain;
    }catch(_){return HomeworkUnpublishOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
