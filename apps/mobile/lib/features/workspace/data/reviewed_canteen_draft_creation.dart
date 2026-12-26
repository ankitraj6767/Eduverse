part of 'school_directory.dart';

enum CanteenDraftCreationOutcome { notSent, uncertain, recorded, observed }
typedef CanteenDraftProposal=({String day,String startsAt,String endsAt,List<String> foods});
typedef _CanteenDraftContext=({DateTime today,String zone,String categoryLabel});
final _canteenDraftCreationFences=Expando<_ReportTemplateVersionFence>();

CanteenDraftProposal? reviewCanteenDraftProposal(String day,String start,String end,List<String> names){
  try{
    _date({'day':day},'day');
    if(_canteenClock.stringMatch(start)!=start||_canteenClock.stringMatch(end)!=end||
        end.compareTo(start)<=0||names.isEmpty||names.length>12){
      return null;
    }
    final foods=<String>[],seen=<String>{};
    for(final raw in names){
      if(raw.length>80||!_wellFormedCurriculumAuthorUnicode(raw))throw _invalid;
      _canteenLine(raw,80,name:true);
      final food=_appendJavaStrip(raw);
      _canteenLine(food,80,name:true);
      if(!seen.add(food.toLowerCase()))throw _invalid;
      foods.add(food);
    }
    return (day:day,startsAt:start,endsAt:end,foods:List.unmodifiable(foods));
  }catch(_){return null;}
}

/// Both strings are canonical school-local dates, not device-local instants.
bool canteenDraftDateInWindow(String offered,String schoolToday){
  try{
    final day=_date({'day':offered},'day'),today=_date({'day':schoolToday},'day');
    return !day.isBefore(today)&&!day.isAfter(today.add(const Duration(days:90)));
  }catch(_){return false;}
}

final class ReviewedCanteenDraftCreation{
  ReviewedCanteenDraftCreation._(this._directory,this._school,this._category,this._lease,this._fence);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  StaffCanteenCategory? _category;
  AccessLease? _lease;
  final _ReportTemplateVersionFence _fence;
  _CanteenDraftContext? _context;
  CanteenDraftProposal? _proposal;
  String? _receiptId;
  int? _claim;
  void Function()? _cleanup,_detachLifetime;
  CancelToken? _operation;
  bool _busy=false,_attempted=false,_finished=false,_contradiction=false;

  bool get _current{
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _school!=null&&_category!=null;
  }
  String? get schoolToday=>_current&&_context!=null?_schoolDatePath(_context!.today):null;
  String? get timezone=>_current?_context?.zone:null;
  String? get categoryLabel=>_current?_context?.categoryLabel:null;
  CanteenDraftProposal? get proposal=>_current?_proposal:null;
  bool get mayCheck=>_current&&_attempted&&!_busy&&!_finished&&!_contradiction&&_receiptId!=null;
  void forget(){
    _cleanup?.call();_cleanup=null;_detachLifetime?.call();_detachLifetime=null;
    _school=null;_category=null;_lease=null;_context=null;_proposal=null;_receiptId=null;_claim=null;
    _operation?.cancel();_operation=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!_current||caller.isCancelled||_operation!=null)throw _forbidden;
    final operation=_operation=CancelToken();
    CancelToken? forward=operation;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([run(operation),operation.whenCancel.then<T>((_)=>throw _signedOut)])
        .timeout(const Duration(seconds:30),onTimeout:(){operation.cancel();throw _unavailable;});
    }finally{forward=null;if(identical(_operation,operation)){_operation=null;}}
  }
}

extension CanteenDraftCreationDirectory on SchoolDirectory{
  _ReportTemplateVersionFence _canteenDraftCreationFence(){
    var fence=_canteenDraftCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);_canteenDraftCreationFences[this]=fence;
    }
    return fence;
  }
  bool canOpenCanteenDraftCreation(SchoolMembership school,StaffCanteenCategory category)=>
    school.canReadStaffCanteen&&school.permissions.contains('canteen.menus.manage')&&category.enabled&&
    category._scope==_staffMealScope(school)&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _canteenCreateCurrent(SchoolMembership school,ReviewedCanteenDraftCreation review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._current&&
    canOpenCanteenDraftCreation(school,review._category!)&&identical(review._fence,_canteenDraftCreationFence());

  Future<ReviewedCanteenDraftCreation> openCanteenDraftCreation(SchoolMembership school,
    StaffCanteenCategory category,AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canOpenCanteenDraftCreation(school,category))throw _forbidden;
    final review=ReviewedCanteenDraftCreation._(this,school,category,lease,_canteenDraftCreationFence());
    try{
      review._cleanup=_session.registerAccessCleanup(lease,review.forget);
      ReviewedCanteenDraftCreation? owner=review;
      review._detachLifetime=()=>owner=null;
      unawaited(cancel.whenCancel.then<void>((_)=>owner?.forget()));
      final context=await review._run(cancel,(request)=>_CanteenDraftReader(this,school,category,lease,request).prove());
      if(cancel.isCancelled||!_canteenCreateCurrent(school,review))throw _signedOut;
      review._context=context;
      return review;
    }catch(_){review.forget();rethrow;}
  }

  bool _validCanteenDraftDay(_CanteenDraftContext context,CanteenDraftProposal proposal){
    final day=_date({'day':proposal.day},'day');
    return !day.isBefore(context.today)&&!day.isAfter(context.today.add(const Duration(days:90)));
  }

  Future<void> reviewCanteenDraftCreation(SchoolMembership school,ReviewedCanteenDraftCreation review,
    String day,String start,String end,List<String> names,{required CancelToken cancel})async{
    final category=review._category,lease=review._lease,context=review._context;
    final proposal=reviewCanteenDraftProposal(day,start,end,names);
    if(category==null||lease==null||context==null||proposal==null||review._busy||review._attempted||
        cancel.isCancelled||!_canteenCreateCurrent(school,review)||!_validCanteenDraftDay(context,proposal)){
      throw _forbidden;
    }
    final claim=Object.hash(review._fence.salt,school.id,category._id,proposal.day);
    if(!review._fence.available(claim))throw _forbidden;
    review._busy=true;
    try{
      final fresh=await review._run(cancel,(request)=>_CanteenDraftReader(this,school,category,lease,request).prove());
      if(cancel.isCancelled||!_canteenCreateCurrent(school,review)||fresh!=context||!review._fence.available(claim))throw _forbidden;
      review._claim=claim;review._proposal=proposal;
    }finally{review._busy=false;}
  }

  bool canConfirmCanteenDraftCreation(SchoolMembership school,ReviewedCanteenDraftCreation review)=>
    _canteenCreateCurrent(school,review)&&review._proposal!=null&&review._context!=null&&review._claim!=null&&
    !review._busy&&!review._attempted&&!review._finished&&!review._contradiction&&review._fence.available(review._claim!);

  bool _matchesCanteenDraft(ReviewedCanteenDraftCreation review,StaffCanteenMenu menu){
    final proposal=review._proposal,context=review._context,category=review._category;
    if(proposal==null||context==null||category==null)return false;
    return menu._id==review._receiptId&&menu._category==category._id&&menu._revision==0&&
      menu.state==StaffCanteenMenuState.draft&&menu.categoryLabel==context.categoryLabel&&
      _schoolDatePath(menu.servingOn)==proposal.day&&menu.startsAt==proposal.startsAt&&menu.endsAt==proposal.endsAt&&
      menu.timezone==context.zone&&menu._foods.length==proposal.foods.length&&
      List.generate(menu._foods.length,(i)=>menu._foods[i]==proposal.foods[i]).every((match)=>match);
  }

  Future<void> _observeCanteenDraft(SchoolMembership school,ReviewedCanteenDraftCreation review,_CanteenDraftReader reader)async{
    final id=review._receiptId,context=review._context;
    if(id==null||context==null||review._contradiction||!_canteenCreateCurrent(school,review))throw _forbidden;
    // The selected date/zone/label cannot be upgraded or silently rebased.
    if(await reader.prove()!=context)throw _forbidden;
    final raw=await reader.read('${reader.base}/menus/$id');
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(9,(key)=>switch(key){
      'id'||'categoryLabel'||'servingOn'||'startsAt'||'endsAt'||'timezone'||'state'=>wire._string(),
      'revision'=>wire._revision(),
      'foods'=>(() {
        final foods=<String>[];
        wire._require(0x5b);
        if(!wire._take(0x5d)){
          do{
            if(foods.length>=12)throw _invalid;
            foods.add(wire._string());
          }while(wire._take(0x2c));
          wire._require(0x5d);
        }
        return foods;
      })(),_=>throw _invalid,
    });
    wire._end();
    final menu=_staffMealMenu(row,reader.category._scope,reader.category._id);
    if(!_matchesCanteenDraft(review,menu)){review._contradiction=true;throw _invalid;}
    if(await reader.prove()!=context||!_canteenCreateCurrent(school,review))throw _forbidden;
  }

  Future<CanteenDraftCreationOutcome> confirmCanteenDraftCreation(SchoolMembership school,
    ReviewedCanteenDraftCreation review,{required bool confirmed,required CancelToken cancel})async{
    final category=review._category,lease=review._lease,proposal=review._proposal,context=review._context,claim=review._claim;
    if(!confirmed||cancel.isCancelled||category==null||lease==null||proposal==null||context==null||claim==null||
        !canConfirmCanteenDraftCreation(school,review)){
      return CanteenDraftCreationOutcome.notSent;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)async{
        final reader=_CanteenDraftReader(this,school,category,lease,request);
        if(await reader.prove()!=context||!_validCanteenDraftDay(context,proposal))throw _forbidden;
        final raw=await reader.read('${reader.base}/menus',expected:201,
          body:{'servingOn':proposal.day,'startsAt':proposal.startsAt,'endsAt':proposal.endsAt,'foods':proposal.foods},
          beforeSend:(){
            if(!_canteenCreateCurrent(school,review)||review._attempted||!review._fence.claim(claim))throw _forbidden;
            review._attempted=true;
          });
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(3,(key)=>switch(key){
          'id'||'state'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();
        final id=_id(row);
        if(_schoolNoticeCreationUuidV4.stringMatch(id)!=id||row['state']!='DRAFT'||row['revision']!=0){
          review._contradiction=true;throw _invalid;
        }
        if(!_canteenCreateCurrent(school,review))throw _signedOut;
        review._receiptId=id;
        await _observeCanteenDraft(school,review,reader);
      });
      if(cancel.isCancelled||!_canteenCreateCurrent(school,review)||review._contradiction)return CanteenDraftCreationOutcome.uncertain;
      review._finished=true;return CanteenDraftCreationOutcome.recorded;
    }catch(_){return review._attempted?CanteenDraftCreationOutcome.uncertain:CanteenDraftCreationOutcome.notSent;}
    finally{review._busy=false;}
  }

  Future<CanteenDraftCreationOutcome> checkCanteenDraftCreation(SchoolMembership school,
    ReviewedCanteenDraftCreation review,{required CancelToken cancel})async{
    final category=review._category,lease=review._lease;
    if(category==null||lease==null||cancel.isCancelled||!review.mayCheck||!_canteenCreateCurrent(school,review)){
      return CanteenDraftCreationOutcome.uncertain;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)=>_observeCanteenDraft(school,review,
        _CanteenDraftReader(this,school,category,lease,request)));
      if(cancel.isCancelled||!_canteenCreateCurrent(school,review)||review._contradiction)return CanteenDraftCreationOutcome.uncertain;
      review._finished=true;return CanteenDraftCreationOutcome.observed;
    }catch(_){return CanteenDraftCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _CanteenDraftReader{
  _CanteenDraftReader(this.directory,this.school,this.category,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffCanteenCategory category;
  final AccessLease lease;
  final CancelToken request;
  String get root=>'/api/v1/schools/${_comparisonId(school.id)}/canteen';
  String get base=>'$root/categories/${_comparisonId(category._id)}';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!directory.canOpenCanteenDraftCreation(school,category))throw _forbidden;
  }
  Future<void> _membership()async{
    final wire=_StaffCategoryWire(await read('/api/v1/me/schools',bound:1024*1024));
    final members=<SchoolMembership>[];
    wire._require(0x5b);
    if(!wire._take(0x5d)){
      do{
        if(members.length>=400)throw _invalid;
        final row=wire._object(4,(key)=>switch(key){
          'id'||'slug'||'displayName'=>wire._string(),
          'permissions'=>(() {
            final permissions=<String>{};
            wire._require(0x5b);
            if(!wire._take(0x5d)){
              do{if(permissions.length>=512||!permissions.add(wire._string()))throw _invalid;}
              while(wire._take(0x2c));
              wire._require(0x5d);
            }
            return permissions.toList();
          })(),_=>throw _invalid,
        });
        members.add(SchoolMembership.fromJson(row));
      }while(wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
      exact.length!=1||exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
      !exact.single.canReadStaffCanteen||!exact.single.permissions.contains('canteen.menus.manage')){
      throw _forbidden;
    }
  }
  Future<_CanteenDraftContext> prove()async{
    await _membership();
    final capsWire=_StaffCategoryWire(await read('$root/capabilities',bound:4096));
    final caps=capsWire._object(7,(key)=>switch(key){
      'canRead'||'canConfigureCategories'||'canDraft'||'canPublish'=>capsWire._boolean(),
      'schoolToday'||'timezone'||'guidance'=>capsWire._string(),_=>throw _invalid,
    });
    capsWire._end();
    if(caps['canRead']!=true||caps['canDraft']!=true)throw _forbidden;
    final today=_date(caps,'schoolToday'),zone=_staffMealTimezone(caps);
    _canteenLine(caps['guidance'],240);
    final categoryWire=_StaffCategoryWire(await read('$base/context',bound:4096));
    final row=categoryWire._object(3,(key)=>switch(key){
      'id'||'label'=>categoryWire._string(),'enabled'=>categoryWire._boolean(),_=>throw _invalid,
    });
    categoryWire._end();
    if(_id(row)!=category._id||row['enabled']!=true||_canteenLine(row['label'],100,name:true)!=category.label){
      throw _forbidden;
    }
    await _membership();
    current();return (today:today,zone:zone,categoryLabel:category.label);
  }
  Future<String> read(String path,{Map<String,Object?>? body,void Function()? beforeSend,
    int expected=200,int bound=64*1024})async{
    ResponseBody? remaining;
    try{
      current();
      if(body!=null){
        if(path!='$base/menus'||expected!=201||beforeSend==null)throw _invalid;
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'POST',responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(status)=>status==expected,
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final received=remaining,envelope=_classCreationEnvelope(reply.headers,bound);
      if(received==null||reply.statusCode!=expected)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled)request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}

final _canteenDraftEditFences=Expando<_ReportTemplateVersionFence>();
final class ReviewedCanteenDraftEdit{
  ReviewedCanteenDraftEdit._(this._directory,this._school,this._category,this._original,this._lease,this._fence);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  StaffCanteenCategory? _category;
  StaffCanteenMenu? _original;
  AccessLease? _lease;
  final _ReportTemplateVersionFence _fence;
  _CanteenDraftContext? _context;
  CanteenDraftProposal? _proposal;

  int? _claim;
  void Function()? _cleanup,_detachLifetime;
  CancelToken? _operation;
  bool _busy=false,_attempted=false,_finished=false,_contradiction=false;

  bool get _current{
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _school!=null&&_category!=null&&_original!=null;
  }
  String? get schoolToday=>_current&&_context!=null?_schoolDatePath(_context!.today):null;
  String? get timezone=>_current?_context?.zone:null;
  String? get categoryLabel=>_current?_context?.categoryLabel:null;
  CanteenDraftProposal? get proposal=>_current?_proposal:null;
  String? get day=>_current?_schoolDatePath(_original!.servingOn):null;
  String? get originalStart=>_current?_original?.startsAt:null;
  String? get originalEnd=>_current?_original?.endsAt:null;
  List<String> get originalFoods=>_current?List.unmodifiable(_original!._foods):const [];
  bool get mayCheck=>_current&&_attempted&&!_busy&&!_finished&&!_contradiction;
  void forget(){
    _cleanup?.call();_cleanup=null;_detachLifetime?.call();_detachLifetime=null;
    _school=null;_category=null;_lease=null;_context=null;_proposal=null;_original=null;_claim=null;
    _operation?.cancel();_operation=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!_current||caller.isCancelled||_operation!=null)throw _forbidden;
    final operation=_operation=CancelToken();
    CancelToken? forward=operation;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([run(operation),operation.whenCancel.then<T>((_)=>throw _signedOut)])
        .timeout(const Duration(seconds:30),onTimeout:(){operation.cancel();throw _unavailable;});
    }finally{forward=null;if(identical(_operation,operation)){_operation=null;}}
  }
}


extension CanteenDraftEditDirectory on SchoolDirectory{
  _ReportTemplateVersionFence _canteenEditFence(){
    var fence=_canteenDraftEditFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);_canteenDraftEditFences[this]=fence;
    }
    return fence;
  }
  bool canOpenCanteenDraftEdit(SchoolMembership school,StaffCanteenCategory category,StaffCanteenMenu menu)=>
    canOpenCanteenDraftCreation(school,category)&&menu._scope==category._scope&&
    menu._category==category._id&&menu.state==StaffCanteenMenuState.draft&&menu._revision<9007199254740991;
  bool _editCurrent(SchoolMembership school,ReviewedCanteenDraftEdit owner)=>
    identical(owner._directory,this)&&identical(owner._school,school)&&owner._current&&
    canOpenCanteenDraftEdit(school,owner._category!,owner._original!)&&identical(owner._fence,_canteenEditFence());

  Future<ReviewedCanteenDraftEdit> openCanteenDraftEdit(SchoolMembership school,
    StaffCanteenCategory category,StaffCanteenMenu menu,AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canOpenCanteenDraftEdit(school,category,menu))throw _forbidden;
    final owner=ReviewedCanteenDraftEdit._(this,school,category,menu,lease,_canteenEditFence());
    try{
      owner._cleanup=_session.registerAccessCleanup(lease,owner.forget);
      ReviewedCanteenDraftEdit? retained=owner;
      owner._detachLifetime=()=>retained=null;
      unawaited(cancel.whenCancel.then<void>((_)=>retained?.forget()));
      owner._context=await owner._run(cancel,(request)=>_CanteenEditReader(this,school,category,menu,lease,request).proveOriginal());
      if(cancel.isCancelled||!_editCurrent(school,owner))throw _signedOut;
      owner._claim=Object.hash(owner._fence.salt,school.id,category._id,menu._id,menu._revision);
      if(!owner._fence.available(owner._claim!))throw _forbidden;
      return owner;
    }catch(_){owner.forget();rethrow;}
  }
  Future<void> reviewCanteenDraftEdit(SchoolMembership school,ReviewedCanteenDraftEdit owner,
    String start,String end,List<String> names,{required CancelToken cancel})async{
    final category=owner._category,lease=owner._lease,original=owner._original,context=owner._context,claim=owner._claim;
    if(category==null||lease==null||original==null||context==null||claim==null||owner._busy||owner._attempted||
        cancel.isCancelled||!_editCurrent(school,owner)||!owner._fence.available(claim)){
      throw _forbidden;
    }
    final proposal=reviewCanteenDraftProposal(_schoolDatePath(original.servingOn),start,end,names);
    if(proposal==null||(start==original.startsAt&&end==original.endsAt&&context.zone==original.timezone&&
        _sameMealFoods(proposal.foods,original._foods))){
      throw _invalid;
    }
    owner._busy=true;
    try{
      final fresh=await owner._run(cancel,(request)=>_CanteenEditReader(this,school,category,original,lease,request).proveOriginal());
      if(cancel.isCancelled||!_editCurrent(school,owner)||fresh!=context||!owner._fence.available(claim))throw _forbidden;
      owner._proposal=proposal;
    }finally{owner._busy=false;}
  }
  bool canConfirmCanteenDraftEdit(SchoolMembership school,ReviewedCanteenDraftEdit owner)=>
    _editCurrent(school,owner)&&owner._proposal!=null&&owner._context!=null&&owner._claim!=null&&
    !owner._busy&&!owner._attempted&&!owner._finished&&!owner._contradiction&&owner._fence.available(owner._claim!);
  Future<void> _observeMealEdit(SchoolMembership school,ReviewedCanteenDraftEdit owner,_CanteenEditReader reader)async{
    final original=owner._original,proposal=owner._proposal,context=owner._context;
    if(original==null||proposal==null||context==null||owner._contradiction||!_editCurrent(school,owner))throw _forbidden;
    if(await reader.proof.prove()!=context)throw _forbidden;
    final point=await reader.point();
    if(point._id!=original._id||point._category!=original._category||point.state!=StaffCanteenMenuState.draft||
        point._revision!=original._revision+1||point.servingOn!=original.servingOn||point.categoryLabel!=context.categoryLabel||
        point.timezone!=context.zone||point.startsAt!=proposal.startsAt||point.endsAt!=proposal.endsAt||
        !_sameMealFoods(point._foods,proposal.foods)){
      owner._contradiction=true;throw _invalid;
    }
    if(await reader.proof.prove()!=context||!_editCurrent(school,owner))throw _forbidden;
  }
  Future<CanteenDraftCreationOutcome> confirmCanteenDraftEdit(SchoolMembership school,ReviewedCanteenDraftEdit owner,
    {required bool confirmed,required CancelToken cancel})async{
    final category=owner._category,lease=owner._lease,original=owner._original,proposal=owner._proposal,context=owner._context,claim=owner._claim;
    if(!confirmed||cancel.isCancelled||category==null||lease==null||original==null||proposal==null||context==null||
        claim==null||!canConfirmCanteenDraftEdit(school,owner)){
      return CanteenDraftCreationOutcome.notSent;
    }
    owner._busy=true;
    try{
      await owner._run(cancel,(request)async{
        final reader=_CanteenEditReader(this,school,category,original,lease,request);
        if(await reader.proveOriginal()!=context)throw _forbidden;
        final raw=await reader.put({'startsAt':proposal.startsAt,'endsAt':proposal.endsAt,'foods':proposal.foods,
          'expectedRevision':original._revision},(){
          if(!_editCurrent(school,owner)||owner._attempted||!owner._fence.claim(claim))throw _forbidden;
          owner._attempted=true;
        });
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(3,(key)=>switch(key){
          'id'||'state'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();
        if(_id(row)!=original._id||row['state']!='DRAFT'||row['revision']!=original._revision+1){
          owner._contradiction=true;throw _invalid;
        }
        await _observeMealEdit(school,owner,reader);
      });
      if(cancel.isCancelled||!_editCurrent(school,owner)||owner._contradiction)return CanteenDraftCreationOutcome.uncertain;
      owner._finished=true;return CanteenDraftCreationOutcome.recorded;
    }catch(_){return owner._attempted?CanteenDraftCreationOutcome.uncertain:CanteenDraftCreationOutcome.notSent;}
    finally{owner._busy=false;}
  }
  Future<CanteenDraftCreationOutcome> checkCanteenDraftEdit(SchoolMembership school,ReviewedCanteenDraftEdit owner,
    {required CancelToken cancel})async{
    final category=owner._category,lease=owner._lease,original=owner._original;
    if(category==null||lease==null||original==null||cancel.isCancelled||!owner.mayCheck||!_editCurrent(school,owner)){
      return CanteenDraftCreationOutcome.uncertain;
    }
    owner._busy=true;
    try{
      await owner._run(cancel,(request)=>_observeMealEdit(school,owner,_CanteenEditReader(this,school,category,original,lease,request)));
      if(cancel.isCancelled||!_editCurrent(school,owner)||owner._contradiction)return CanteenDraftCreationOutcome.uncertain;
      owner._finished=true;return CanteenDraftCreationOutcome.observed;
    }catch(_){return CanteenDraftCreationOutcome.uncertain;}
    finally{owner._busy=false;}
  }
}

bool _sameMealFoods(List<String> left,List<String> right)=>
  left.length==right.length&&List.generate(left.length,(i)=>left[i]==right[i]).every((match)=>match);

final class _CanteenEditReader{
  _CanteenEditReader(this.directory,this.school,this.category,this.original,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffCanteenCategory category;
  final StaffCanteenMenu original;
  final AccessLease lease;
  final CancelToken request;
  _CanteenDraftReader get proof=>_CanteenDraftReader(directory,school,category,lease,request);
  String get path=>'${proof.base}/menus/${_comparisonId(original._id)}';
  void current(){
    proof.current();
    if(!directory.canOpenCanteenDraftEdit(school,category,original))throw _forbidden;
  }
  Future<StaffCanteenMenu> point()async{
    final wire=_StaffCategoryWire(await proof.read(path));
    final row=wire._object(9,(key)=>switch(key){
      'id'||'categoryLabel'||'servingOn'||'startsAt'||'endsAt'||'timezone'||'state'=>wire._string(),
      'revision'=>wire._revision(),
      'foods'=>(() {
        final foods=<String>[];
        wire._require(0x5b);
        if(!wire._take(0x5d)){
          do{
            if(foods.length>=12)throw _invalid;
            foods.add(wire._string());
          }while(wire._take(0x2c));
          wire._require(0x5d);
        }
        return foods;
      })(),_=>throw _invalid,
    });
    wire._end();
    current();
    return _staffMealMenu(row,category._scope,category._id);
  }
  Future<_CanteenDraftContext> proveOriginal()async{
    final context=await proof.prove();
    if(!(await point())._sameSnapshot(original))throw _forbidden;
    final wire=_StaffCategoryWire(await proof.read('$path/actions',bound:4096));
    final actions=wire._object(4,(key)=>switch(key){
      'canEdit'||'canPublish'||'canAbandon'||'canWithdraw'=>wire._boolean(),_=>throw _invalid,
    });
    wire._end();
    if(actions['canEdit']!=true||!(await point())._sameSnapshot(original)||
        await proof.prove()!=context){
      throw _forbidden;
    }
    current();return context;
  }
  Future<String> put(Map<String,Object?> body,void Function() beforeSend)async{
    ResponseBody? remaining;
    try{
      current();beforeSend();
      final reply=await directory._dio.put<ResponseBody>(path,data:body,cancelToken:request,
        options:Options(responseType:ResponseType.stream,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
          contentType:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final received=remaining,envelope=_classCreationEnvelope(reply.headers,4096);
      if(received==null||reply.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:4096,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled){request.cancel();}
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}
