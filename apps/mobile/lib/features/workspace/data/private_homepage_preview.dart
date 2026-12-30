part of 'school_directory.dart';

const _homepageDraftGrant = 'website.homepage.draft';
const _homepagePublishGrant = 'website.homepage.publish';
const _privateHomepageLimit = 64 * 1024;

extension PrivateHomepagePreviewGrant on SchoolMembership {
  bool get canPreviewPrivateHomepage =>
      permissions.contains(_homepageDraftGrant) || permissions.contains(_homepagePublishGrant);
}

enum PrivateHomepageKind { about, admissions, faq }
typedef PrivateHomepageFaq = ({String question,String answer});
typedef PrivateHomepageBlock = ({
  PrivateHomepageKind kind,String heading,String? body,List<PrivateHomepageFaq> entries,
});
typedef PrivateHomepagePreview = ({
  int revision,List<PrivateHomepageBlock>? draft,List<PrivateHomepageBlock>? published,
  bool sameStoredSnapshot,
});
typedef _PrivateHomepageSnapshot = (String,List<PrivateHomepageBlock>);
const _noHomepageSnapshot = Object();
final _privateHomepageControls = RegExp(r'[<>\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]',unicode:true);
final _privateHomepageEdgeSpaces = RegExp(
  r'^[ \u1680\u2000-\u2006\u2008-\u200a\u205f\u3000]+|'
  r'[ \u1680\u2000-\u2006\u2008-\u200a\u205f\u3000]+$',unicode:true);
final _privateHomepageLink = RegExp(
  r'(?:[a-z][a-z0-9+.-]*:\s*//|(?:javascript|data|mailto|tel|sms|http|https):|'
  r'\bwww\.|(?<!:)/{2}\s*[a-z0-9]|'
  r'\b[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:[a-z]{2,24}|xn--[a-z0-9-]+)(?:\b|/)|'
  r'[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,})',caseSensitive:false);

String _privateHomepageText(Object? raw,int max) {
  if (raw is! String || raw.isEmpty || raw.length > max ||
      _privateHomepageControls.hasMatch(raw) || _privateHomepageLink.hasMatch(raw) ||
      _privateHomepageEdgeSpaces.hasMatch(raw)) {
    throw _invalid;
  }
  return raw;
}

extension _PrivateHomepageWire on _StaffCategoryWire {
  PrivateHomepageFaq _privateHomepageFaq() {
    final row = _object(2,(key)=>switch(key){
      'question'||'answer'=>_string(),_=>throw _invalid,
    });
    return (question:_privateHomepageText(row['question'],120),
      answer:_privateHomepageText(row['answer'],400));
  }
  PrivateHomepageBlock _privateHomepageBlock() {
    final row = _object(3,(key)=>switch(key){
      'kind'||'heading'||'body'=>_string(),
      'entries'=>_comparisonArray(6,_privateHomepageFaq),
      _=>throw _invalid,
    });
    final heading = _privateHomepageText(row['heading'],100);
    return switch((row['kind'],row['body'],row['entries'])){
      ('ABOUT',final String body,null)=>(kind:PrivateHomepageKind.about,heading:heading,
        body:_privateHomepageText(body,600),entries:const <PrivateHomepageFaq>[]),
      ('ADMISSIONS',final String body,null)=>(kind:PrivateHomepageKind.admissions,heading:heading,
        body:_privateHomepageText(body,600),entries:const <PrivateHomepageFaq>[]),
      ('FAQ',null,final List<PrivateHomepageFaq> entries) when entries.isNotEmpty=>
        (kind:PrivateHomepageKind.faq,heading:heading,body:null,
          entries:List<PrivateHomepageFaq>.unmodifiable(entries)),
      _=>throw _invalid,
    };
  }
  Object _privateHomepageSnapshot() {
    _space();
    if (_wire.startsWith('null',_at)) {
      _at+=4;
      return _noHomepageSnapshot;
    }
    final row = _object(2,(key)=>switch(key){
      'id'=>_string(),'blocks'=>_comparisonArray(3,_privateHomepageBlock),_=>throw _invalid,
    });
    final id = _comparisonId(row['id']),blocks = row['blocks'] as List<PrivateHomepageBlock>;
    if (blocks.map((b)=>b.kind).toSet().length != blocks.length) throw _invalid;
    return (id,List<PrivateHomepageBlock>.unmodifiable(blocks));
  }
}
bool _samePrivateHomepageBlocks(List<PrivateHomepageBlock> first,List<PrivateHomepageBlock> second) {
  if (first.length != second.length) return false;
  for (var i=0;i<first.length;i++) {
    final a=first[i],b=second[i];
    if (a.kind!=b.kind||a.heading!=b.heading||a.body!=b.body||a.entries.length!=b.entries.length) {
      return false;
    }
    for (var j=0;j<a.entries.length;j++) {
      if(a.entries[j]!=b.entries[j])return false;
    }
  }
  return true;
}

extension PrivateHomepagePreviewDirectory on SchoolDirectory {
  Future<PrivateHomepagePreview> readPrivateHomepagePreview(SchoolMembership school,
      {required CancelToken cancel}) async {
    final generation = _session.generation,epoch = _session.protectedReadEpoch;
    if(!school.canPreviewPrivateHomepage)throw _forbidden;
    _comparisonId(school.id);
    final path='/api/v1/schools/${school.id}/website/homepage';
    return _boundedStaffQuizStatus(cancel,(request)async{
      final AccessLease lease;
      try{
        lease=await _session.access();
      }on NoWorkspaceSession{
        throw _signedOut;
      }
      void current(){
        if(cancel.isCancelled||request.isCancelled||!_session.isCurrent(lease)||
            generation!=_session.generation||epoch!=_session.protectedReadEpoch) {
          throw _signedOut;
        }
      }
      Future<void> live()async{
        current();
        try{
          if((await _session.access()).token!=lease.token)throw _signedOut;
        }on NoWorkspaceSession{
          throw _signedOut;
        }
        current();
      }
      Future<(bool,bool)> membership()async{
        await live();
        final rows=await _readMemberships(cancel:request,retryUnauthorized:false,
          requireCompleteResponse:true,exactPrivateJson:true);
        await live();
        final exact=rows.where((row)=>row.id==school.id);
        if(rows.map((row)=>row.id).toSet().length!=rows.length||exact.length!=1||
            exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
            !exact.single.canPreviewPrivateHomepage) {
          throw _forbidden;
        }
        return (exact.single.permissions.contains(_homepageDraftGrant),
          exact.single.permissions.contains(_homepagePublishGrant));
      }
      Future<String> read(String exactPath,int bound)async{
        ResponseBody? unconsumed;
        try{
          await live();
          final reply=await _dio.get<ResponseBody>(exactPath,cancelToken:request,
            options:Options(responseType:ResponseType.stream,followRedirects:false,
              receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
              headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
          unconsumed=reply.data;
          await live();
          final body=unconsumed,envelope=_privateHomepageEnvelope(reply.headers,bound);
          if(body==null)throw _invalid;
          unconsumed=null;
          final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,
            ensureCurrent:current,abort:request.cancel);
          if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length){
            throw _invalid;
          }
          await live();
          return raw;
        }on DioException catch(error){
          await live();
          throw switch(error.response?.statusCode){
            401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
          };
        }on FormatException{
          throw _invalid;
        }finally{
          final remaining=unconsumed;
          if(remaining!=null)await remaining.stream.listen((_){}).cancel();
        }
      }
      Future<void> capability()async{
        final wire=_StaffCategoryWire(await read('$path/capabilities',512));
        final result=wire._object(1,(key)=>key=='enabled'?wire._boolean():throw _invalid);
        wire._end();
        if(result['enabled']!=true)throw _forbidden;
      }
      final before=await membership();
      await capability();
      final wire=_StaffCategoryWire(await read(path,_privateHomepageLimit));
      final row=wire._object(6,(key)=>switch(key){
        'revision'=>wire._revision(),
        'draft'||'published'=>wire._privateHomepageSnapshot(),
        'canDraft'||'canPublish'||'canWithdraw'=>wire._boolean(),
        _=>throw _invalid,
      });
      wire._end();
      final revision=row['revision'] as int;
      final draftValue=row['draft'],publishedValue=row['published'];
      final draft=identical(draftValue,_noHomepageSnapshot)?null:draftValue as _PrivateHomepageSnapshot;
      final published=identical(publishedValue,_noHomepageSnapshot)?null:publishedValue as _PrivateHomepageSnapshot;
      final same=draft!=null&&published!=null&&draft.$1==published.$1;
      if((revision==0)!=(draft==null)||(published!=null&&(draft==null||published.$2.isEmpty))||
          (draft!=null&&published!=null&&same&&!_samePrivateHomepageBlocks(draft.$2,published.$2))||
          row['canDraft']!=before.$1||row['canWithdraw']!=(before.$2&&published!=null)||
          (row['canPublish']==true&&(!before.$2||draft==null||draft.$2.isEmpty||same))){
        throw _invalid;
      }
      await capability();
      if(await membership()!=before)throw _forbidden;
      await live();
      // Snapshot IDs and action flags deliberately do not leave the adapter.
      return (revision:revision,draft:draft?.$2,published:published?.$2,sameStoredSnapshot:same);
    });
  }
}
({bool identity,int? length}) _privateHomepageEnvelope(Headers headers,int bound){
  List<String> values(String name)=>headers.map.entries.where((e)=>e.key.toLowerCase()==name)
    .expand((e)=>e.value).toList();
  final directives=values('cache-control').expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList();
  final ages=values('age'),lengths=values('content-length'),encodings=values('content-encoding');
  final length=lengths.length==1?lengths.single.trim():null;
  final encoding=encodings.length==1?encodings.single.trim().toLowerCase():null;
  if(!_staffFollowupPrivateReceipt(headers)||directives.length!=directives.toSet().length||
      ages.length>1||(ages.isNotEmpty&&ages.single.trim()!='0')||
      encodings.length>1||(encoding!=null&&!['identity','gzip'].contains(encoding))||
      lengths.length>1||(length!=null&&
        (RegExp(r'^(0|[1-9][0-9]{0,4})$').stringMatch(length)!=length||int.parse(length)>bound))){
    throw _invalid;
  }
  return (identity:encoding==null||encoding=='identity',length:length==null?null:int.parse(length));
}


// Draft authoring is separate from the existing reviewer-only snapshot view.
extension HomepageDraftAuthorGrant on SchoolMembership {
  bool get canAuthorHomepageDraft => permissions.contains(_homepageDraftGrant);
}
enum HomepageDraftOutcome { notSent, uncertain, recorded, observed }
typedef _HomepageAuthorPoint = ({
  int revision,_PrivateHomepageSnapshot? draft,_PrivateHomepageSnapshot? published,
  bool canPublish,bool canWithdraw,bool publisher,
});
const _homepageMaxRevision=9007199254740991;
final _homepageAuthorFences=Expando<_ReportTemplateVersionFence>();
bool _sameHomepageSnapshot(_PrivateHomepageSnapshot? a,_PrivateHomepageSnapshot? b)=>
    a==null||b==null?a==b:a.$1==b.$1&&_samePrivateHomepageBlocks(a.$2,b.$2);
bool _sameHomepageAuthorPoint(_HomepageAuthorPoint a,_HomepageAuthorPoint b)=>
    a.revision==b.revision&&a.canPublish==b.canPublish&&a.canWithdraw==b.canWithdraw&&
    a.publisher==b.publisher&&_sameHomepageSnapshot(a.draft,b.draft)&&
    _sameHomepageSnapshot(a.published,b.published);

String _homepageAuthorText(String raw,int max){
  if(!_wellFormedCurriculumAuthorUnicode(raw)||raw.trim().isEmpty||_appendJavaStrip(raw)!=raw){throw _invalid;}
  return _privateHomepageText(raw,max);
}
/// Validate and freeze the exact proposal. Empty drafts are deliberately not
/// authored by this narrow editor; it does not implicitly clear a snapshot.
List<PrivateHomepageBlock>? reviewHomepageDraftBlocks(List<PrivateHomepageBlock> blocks){
  if(blocks.isEmpty||blocks.length>3||blocks.map((b)=>b.kind).toSet().length!=blocks.length)return null;
  try{
    final result=<PrivateHomepageBlock>[];
    for(final block in blocks){
      final heading=_homepageAuthorText(block.heading,100);
      if(block.kind==PrivateHomepageKind.faq){
        if(block.body!=null||block.entries.isEmpty||block.entries.length>6)throw _invalid;
        final entries=block.entries.map((e)=>(question:_homepageAuthorText(e.question,120),
          answer:_homepageAuthorText(e.answer,400))).toList(growable:false);
        result.add((kind:block.kind,heading:heading,body:null,entries:List<PrivateHomepageFaq>.unmodifiable(entries)));
      }else{
        final body=block.body;
        if(body==null||block.entries.isNotEmpty)throw _invalid;
        result.add((kind:block.kind,heading:heading,body:_homepageAuthorText(body,600),entries:const <PrivateHomepageFaq>[]));
      }
    }
    return List<PrivateHomepageBlock>.unmodifiable(result);
  }catch(_){return null;}
}
List<Map<String,Object?>> _homepageDraftBody(List<PrivateHomepageBlock> blocks)=>[
  for(final block in blocks){
    'kind':switch(block.kind){PrivateHomepageKind.about=>'ABOUT',PrivateHomepageKind.admissions=>'ADMISSIONS',
      PrivateHomepageKind.faq=>'FAQ'},
    'heading':block.heading,
    if(block.kind==PrivateHomepageKind.faq)'entries':[
      for(final entry in block.entries){'question':entry.question,'answer':entry.answer},
    ]else 'body':block.body!,
  },
];

final class HomepageDraftAuthoring {
  HomepageDraftAuthoring._(this._directory,this._school,this._lease,this._fence);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AccessLease? _lease;
  final _ReportTemplateVersionFence _fence;
  _HomepageAuthorPoint? _homepageAuthorPoint;
  List<PrivateHomepageBlock>? _proposal;
  String? _receipt;
  int? _claim;
  CancelToken? _operation;
  void Function()? _cleanup,_detachLifetime;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false;
  bool get isCurrent{
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _school!=null&&_lease!=null;
  }
  int? get revision=>isCurrent?_homepageAuthorPoint?.revision:null;
  List<PrivateHomepageBlock>? get draft=>isCurrent?_homepageAuthorPoint?.draft?.$2:null;
  List<PrivateHomepageBlock>? get published=>isCurrent?_homepageAuthorPoint?.published?.$2:null;
  List<PrivateHomepageBlock>? get proposal=>isCurrent?_proposal:null;
  bool get mayCheck=>isCurrent&&_attempted&&!_busy&&!_finished&&!_contradiction&&_receipt!=null;
  void forget(){
    _cleanup?.call();_cleanup=null;_detachLifetime?.call();_detachLifetime=null;
    _school=null;_lease=null;_homepageAuthorPoint=null;_proposal=null;_receipt=null;_claim=null;
    _operation?.cancel();_operation=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!isCurrent||caller.isCancelled||_operation!=null)throw _forbidden;
    final request=_operation=CancelToken();
    CancelToken? forward=request;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([
        run(request),request.whenCancel.then<T>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
    }finally{
      forward=null;
      if(identical(_operation,request)){_operation=null;}
    }
  }
}

extension HomepageDraftAuthoringDirectory on SchoolDirectory{
  _ReportTemplateVersionFence _homepageAuthorFence(){
    var fence=_homepageAuthorFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);
      _homepageAuthorFences[this]=fence;
    }
    return fence;
  }
  bool _homepageAuthorCurrent(SchoolMembership school,HomepageDraftAuthoring review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review.isCurrent&&
    school.canAuthorHomepageDraft&&identical(review._fence,_homepageAuthorFence());
  bool canConfirmHomepageDraft(SchoolMembership school,HomepageDraftAuthoring review)=>
    _homepageAuthorCurrent(school,review)&&review._homepageAuthorPoint!=null&&review._proposal!=null&&
    review._claim!=null&&review._fence.available(review._claim!)&&!review._attempted&&!review._busy&&!review._finished;

  Future<HomepageDraftAuthoring> openHomepageDraftAuthoring(SchoolMembership school,{required CancelToken cancel})async{
    if(!school.canAuthorHomepageDraft||cancel.isCancelled)throw _forbidden;
    final lease=await _session.access();
    if(!_session.isCurrentBearer(lease)||cancel.isCancelled)throw _signedOut;
    final fence=_homepageAuthorFence(),review=HomepageDraftAuthoring._(this,school,lease,fence);
    try{
      review._cleanup=_session.registerAccessCleanup(lease,review.forget);
      HomepageDraftAuthoring? lifetime=review;
      review._detachLifetime=()=>lifetime=null;
      unawaited(cancel.whenCancel.then<void>((_)=>lifetime?.forget()));
      final point=await review._run(cancel,(request)=>_HomepageAuthorReader(this,school,lease,request).point());
      if(cancel.isCancelled||!_homepageAuthorCurrent(school,review)||point.revision>=_homepageMaxRevision){throw _forbidden;}
      // A sticky, revision-bound attempt prohibits reopening and resending the
      // same write after an uncertain result within the current account.
      final claim=Object.hash(fence.salt,school.id,point.revision);
      if(!fence.available(claim))throw _forbidden;
      review._homepageAuthorPoint=point;review._claim=claim;
      return review;
    }catch(_){review.forget();rethrow;}
  }

  Future<void> reviewHomepageDraft(SchoolMembership school,HomepageDraftAuthoring review,
    List<PrivateHomepageBlock> raw,{required CancelToken cancel})async{
    final point=review._homepageAuthorPoint,lease=review._lease,blocks=reviewHomepageDraftBlocks(raw);
    if(point==null||lease==null||blocks==null||cancel.isCancelled||!_homepageAuthorCurrent(school,review)||
        review._proposal!=null||review._attempted||review._busy||review._claim==null||
        !review._fence.available(review._claim!)||
        (point.draft!=null&&_samePrivateHomepageBlocks(point.draft!.$2,blocks))){throw _forbidden;}
    review._busy=true;
    try{
      final fresh=await review._run(cancel,(request)=>_HomepageAuthorReader(this,school,lease,request).point());
      if(cancel.isCancelled||!_homepageAuthorCurrent(school,review)||!_sameHomepageAuthorPoint(point,fresh)||
          !review._fence.available(review._claim!)){throw _invalid;}
      review._proposal=blocks;
    }catch(_){review.forget();rethrow;}
    finally{review._busy=false;}
  }
  bool _matchesHomepageDraft(HomepageDraftAuthoring review,_HomepageAuthorPoint found){
    final before=review._homepageAuthorPoint,proposal=review._proposal,id=review._receipt;
    return before!=null&&proposal!=null&&id!=null&&found.revision==before.revision+1&&
      found.draft?.$1==id&&_samePrivateHomepageBlocks(found.draft!.$2,proposal)&&
      _sameHomepageSnapshot(before.published,found.published);
  }
  Future<void> _observeHomepageDraft(SchoolMembership school,HomepageDraftAuthoring review,_HomepageAuthorReader reader)async{
    if(!_homepageAuthorCurrent(school,review)||review._receipt==null)throw _forbidden;
    final point=await reader.point();
    if(!_homepageAuthorCurrent(school,review))throw _signedOut;
    if(!_matchesHomepageDraft(review,point)){
      review._contradiction=true;throw _invalid;
    }
  }
  Future<HomepageDraftOutcome> confirmHomepageDraft(SchoolMembership school,HomepageDraftAuthoring review,
    {required bool confirmed,required CancelToken cancel})async{
    final before=review._homepageAuthorPoint,lease=review._lease,proposal=review._proposal,claim=review._claim;
    if(!confirmed||cancel.isCancelled||before==null||lease==null||proposal==null||claim==null||
        !canConfirmHomepageDraft(school,review)){return HomepageDraftOutcome.notSent;}
    review._busy=true;
    try{
      await review._run(cancel,(request)async{
        final reader=_HomepageAuthorReader(this,school,lease,request);
        final fresh=await reader.point();
        if(!_sameHomepageAuthorPoint(before,fresh))throw _invalid;
        final raw=await reader.read('${reader.path}/draft',1024,body:{
          'expectedRevision':before.revision,'blocks':_homepageDraftBody(proposal),
        },beforeSend:(){
          reader.current();
          if(!_homepageAuthorCurrent(school,review)||review._attempted||!review._fence.claim(claim)){
            throw _forbidden;
          }
          review._attempted=true;
        });
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(2,(key)=>switch(key){
          'revision'=>wire._revision(),'snapshotId'=>wire._string(),_=>throw _invalid,
        });
        wire._end();
        final id=_comparisonId(row['snapshotId']);
        if(row['revision']!=before.revision+1||_schoolNoticeCreationUuidV4.stringMatch(id)!=id||
            id==before.draft?.$1||id==before.published?.$1){throw _invalid;}
        if(!_homepageAuthorCurrent(school,review))throw _signedOut;
        review._receipt=id;
        await _observeHomepageDraft(school,review,reader);
      });
      if(cancel.isCancelled||!_homepageAuthorCurrent(school,review)||review._contradiction)return HomepageDraftOutcome.uncertain;
      review._finished=true;return HomepageDraftOutcome.recorded;
    }on DirectoryFailure catch(error){
      if(error.kind==DirectoryFailureKind.forbidden||error.kind==DirectoryFailureKind.signInRequired){
        review.forget();
      }else if(error.kind!=DirectoryFailureKind.unavailable){review._contradiction=true;}
      return review._attempted?HomepageDraftOutcome.uncertain:HomepageDraftOutcome.notSent;
    }catch(_){
      review._contradiction=true;
      return review._attempted?HomepageDraftOutcome.uncertain:HomepageDraftOutcome.notSent;
    }
    finally{review._busy=false;}
  }
  Future<HomepageDraftOutcome> checkHomepageDraft(SchoolMembership school,HomepageDraftAuthoring review,
    {required CancelToken cancel})async{
    final lease=review._lease;
    if(lease==null||cancel.isCancelled||!review.mayCheck||!_homepageAuthorCurrent(school,review)){
      return HomepageDraftOutcome.uncertain;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)=>_observeHomepageDraft(school,review,
        _HomepageAuthorReader(this,school,lease,request)));
      if(cancel.isCancelled||!_homepageAuthorCurrent(school,review)||review._contradiction)return HomepageDraftOutcome.uncertain;
      review._finished=true;return HomepageDraftOutcome.observed;
    }on DirectoryFailure catch(error){
      if(error.kind==DirectoryFailureKind.forbidden||error.kind==DirectoryFailureKind.signInRequired){
        review.forget();
      }else if(error.kind!=DirectoryFailureKind.unavailable){review._contradiction=true;}
      return HomepageDraftOutcome.uncertain;
    }catch(_){review._contradiction=true;return HomepageDraftOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _HomepageAuthorReader {
  _HomepageAuthorReader(this.directory,this.school,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
  final CancelToken request;
  String get path=>'/api/v1/schools/${_comparisonId(school.id)}/website/homepage';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||!school.canAuthorHomepageDraft){
      throw _signedOut;
    }
  }
  Future<bool> _member()async{
    current();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=rows.where((r)=>r.id==school.id);
    if(rows.map((r)=>r.id).toSet().length!=rows.length||exact.length!=1||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.canAuthorHomepageDraft){throw _forbidden;}
    return exact.single.permissions.contains(_homepagePublishGrant);
  }
  Future<void> _capability()async{
    final wire=_StaffCategoryWire(await read('$path/capabilities',512));
    final row=wire._object(1,(key)=>key=='enabled'?wire._boolean():throw _invalid);
    wire._end();if(row['enabled']!=true)throw _forbidden;
  }
  Future<_HomepageAuthorPoint> point()async{
    final publisher=await _member();
    await _capability();
    final wire=_StaffCategoryWire(await read(path,_privateHomepageLimit));
    final row=wire._object(6,(key)=>switch(key){
      'revision'=>wire._revision(),'draft'||'published'=>wire._privateHomepageSnapshot(),
      'canDraft'||'canPublish'||'canWithdraw'=>wire._boolean(),_=>throw _invalid,
    });
    wire._end();
    final revision=row['revision'] as int;
    final draftValue=row['draft'],publishedValue=row['published'];
    final draft=identical(draftValue,_noHomepageSnapshot)?null:draftValue as _PrivateHomepageSnapshot;
    final published=identical(publishedValue,_noHomepageSnapshot)?null:publishedValue as _PrivateHomepageSnapshot;
    final same=draft!=null&&published!=null&&draft.$1==published.$1;
    if(row['canDraft']!=true)throw _forbidden;
    if((revision==0)!=(draft==null)||(published!=null&&(draft==null||published.$2.isEmpty))||
        (draft!=null&&published!=null&&same&&!_samePrivateHomepageBlocks(draft.$2,published.$2))||
        row['canWithdraw']!=(publisher&&published!=null)||
        (row['canPublish']==true&&(!publisher||draft==null||draft.$2.isEmpty||same))){
      throw _invalid;
    }
    await _capability();
    if(await _member()!=publisher)throw _forbidden;
    current();
    return (revision:revision,draft:draft,published:published,canPublish:row['canPublish'] as bool,
      canWithdraw:row['canWithdraw'] as bool,publisher:publisher);
  }
  Future<String> read(String exactPath,int bound,{Map<String,Object?>? body,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      current();
      if(body!=null){
        if(exactPath!='$path/draft'||beforeSend==null)throw _invalid;
        beforeSend();
      }else if(exactPath!=path&&exactPath!='$path/capabilities'){
        throw _invalid;
      }
      final reply=await directory._dio.request<ResponseBody>(exactPath,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final received=remaining,envelope=_privateHomepageEnvelope(reply.headers,bound);
      if(received==null||reply.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled)request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}

 
// Independent publisher scope; the native exact canPublish proof includes
// different actor, current public branding, current grant and snapshot.
extension HomepagePublishReviewGrant on SchoolMembership {
  bool get canReviewHomepagePublication=>permissions.contains(_homepagePublishGrant);
}
enum HomepagePublishOutcome { notSent, uncertain, recorded, observed }
typedef _HomepagePublishPoint=({
  int revision,_PrivateHomepageSnapshot? draft,_PrivateHomepageSnapshot? published,
  bool canPublish,bool canWithdraw,bool author,
});
final _homepagePublishFences=Expando<_ReportTemplateVersionFence>();
bool _sameHomepagePublishPoint(_HomepagePublishPoint a,_HomepagePublishPoint b)=>
  a.revision==b.revision&&a.canPublish==b.canPublish&&a.canWithdraw==b.canWithdraw&&
  a.author==b.author&&_sameHomepageSnapshot(a.draft,b.draft)&&
  _sameHomepageSnapshot(a.published,b.published);

final class HomepagePublicationReview {
  HomepagePublicationReview._(this._directory,this._school,this._lease,this._fence);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AccessLease? _lease;
  final _ReportTemplateVersionFence _fence;
  _HomepagePublishPoint? _homepagePublishPoint;
  int? _claim;
  CancelToken? _operation;
  void Function()? _cleanup,_detachLifetime;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false,_receipt=false;
  bool get isCurrent{
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)){forget();}
    return _school!=null&&_lease!=null;
  }
  int? get revision=>isCurrent?_homepagePublishPoint?.revision:null;
  List<PrivateHomepageBlock>? get draft=>isCurrent?_homepagePublishPoint?.draft?.$2:null;
  List<PrivateHomepageBlock>? get published=>isCurrent?_homepagePublishPoint?.published?.$2:null;
  bool get mayCheck=>isCurrent&&_attempted&&!_busy&&!_finished&&!_contradiction&&_receipt;
  void forget(){
    _cleanup?.call();_cleanup=null;_detachLifetime?.call();_detachLifetime=null;
    _school=null;_lease=null;_homepagePublishPoint=null;_claim=null;_receipt=false;
    _operation?.cancel();_operation=null;
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) run)async{
    if(!isCurrent||caller.isCancelled||_operation!=null)throw _forbidden;
    final request=_operation=CancelToken();
    CancelToken? forward=request;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([
        run(request),request.whenCancel.then<T>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
    }finally{
      forward=null;
      if(identical(_operation,request)){_operation=null;}
    }
  }
}

extension HomepagePublicationDirectory on SchoolDirectory{
  _ReportTemplateVersionFence _homepagePublishFence(){
    var fence=_homepagePublishFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);
      _homepagePublishFences[this]=fence;
    }
    return fence;
  }
  bool _homepagePublishCurrent(SchoolMembership school,HomepagePublicationReview review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review.isCurrent&&
    school.canReviewHomepagePublication&&identical(review._fence,_homepagePublishFence());
  bool canConfirmHomepagePublication(SchoolMembership school,HomepagePublicationReview review)=>
    _homepagePublishCurrent(school,review)&&review._homepagePublishPoint?.canPublish==true&&
    review._claim!=null&&review._fence.available(review._claim!)&&!review._attempted&&!review._busy&&!review._finished&&!review._contradiction;

  Future<HomepagePublicationReview> openHomepagePublicationReview(SchoolMembership school,{required CancelToken cancel})async{
    if(!school.canReviewHomepagePublication||cancel.isCancelled)throw _forbidden;
    final lease=await _session.access();
    if(!_session.isCurrentBearer(lease)||cancel.isCancelled)throw _signedOut;
    final fence=_homepagePublishFence(),review=HomepagePublicationReview._(this,school,lease,fence);
    try{
      review._cleanup=_session.registerAccessCleanup(lease,review.forget);
      HomepagePublicationReview? lifetime=review;
      review._detachLifetime=()=>lifetime=null;
      unawaited(cancel.whenCancel.then<void>((_)=>lifetime?.forget()));
      final point=await review._run(cancel,(request)=>_HomepagePublishReader(this,school,lease,request).point());
      if(cancel.isCancelled||!_homepagePublishCurrent(school,review)||!point.canPublish||
          point.draft==null||point.revision>=_homepageMaxRevision){throw _forbidden;}
      final claim=Object.hash(fence.salt,school.id,point.revision);
      if(!fence.available(claim))throw _forbidden;
      review._homepagePublishPoint=point;review._claim=claim;
      return review;
    }catch(_){review.forget();rethrow;}
  }
  Future<void> _observeHomepagePublication(SchoolMembership school,HomepagePublicationReview review,_HomepagePublishReader reader)async{
    if(!_homepagePublishCurrent(school,review)||!review._receipt)throw _forbidden;
    final before=review._homepagePublishPoint;
    if(before==null||before.draft==null)throw _invalid;
    final point=await reader.point();
    if(!_homepagePublishCurrent(school,review))throw _signedOut;
    if(point.revision!=before.revision+1||point.author!=before.author||point.canPublish||!point.canWithdraw||
        !_sameHomepageSnapshot(before.draft,point.draft)||!_sameHomepageSnapshot(before.draft,point.published)){
      review._contradiction=true;throw _invalid;
    }
  }
  Future<HomepagePublishOutcome> confirmHomepagePublication(SchoolMembership school,HomepagePublicationReview review,
    {required bool confirmed,required CancelToken cancel})async{
    final before=review._homepagePublishPoint,lease=review._lease,claim=review._claim;
    final draft=before?.draft;
    if(!confirmed||cancel.isCancelled||before==null||lease==null||draft==null||claim==null||
        !canConfirmHomepagePublication(school,review)){return HomepagePublishOutcome.notSent;}
    review._busy=true;
    try{
      await review._run(cancel,(request)async{
        final reader=_HomepagePublishReader(this,school,lease,request);
        final fresh=await reader.point();
        if(!_sameHomepagePublishPoint(before,fresh))throw _invalid;
        final raw=await reader.read('${reader.path}/publish',1024,body:{
          'expectedRevision':before.revision,'snapshotId':draft.$1,
        },beforeSend:(){
          reader.current();
          if(!_homepagePublishCurrent(school,review)||review._attempted||!review._fence.claim(claim)){
            throw _forbidden;
          }
          review._attempted=true;
        });
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(2,(key)=>switch(key){
          'revision'=>wire._revision(),'snapshotId'=>wire._string(),_=>throw _invalid,
        });
        wire._end();
        if(row['revision']!=before.revision+1||_comparisonId(row['snapshotId'])!=draft.$1){throw _invalid;}
        if(!_homepagePublishCurrent(school,review))throw _signedOut;
        review._receipt=true;
        await _observeHomepagePublication(school,review,reader);
      });
      if(cancel.isCancelled||!_homepagePublishCurrent(school,review)||review._contradiction)return HomepagePublishOutcome.uncertain;
      review._finished=true;return HomepagePublishOutcome.recorded;
    }on DirectoryFailure catch(error){
      if(!review._attempted||error.kind==DirectoryFailureKind.forbidden||error.kind==DirectoryFailureKind.signInRequired){
        review.forget();
      }else if(error.kind!=DirectoryFailureKind.unavailable){review._contradiction=true;}
      return review._attempted?HomepagePublishOutcome.uncertain:HomepagePublishOutcome.notSent;
    }catch(_){
      if(!review._attempted){review.forget();}else{review._contradiction=true;}
      return review._attempted?HomepagePublishOutcome.uncertain:HomepagePublishOutcome.notSent;
    }
    finally{review._busy=false;}
  }
  Future<HomepagePublishOutcome> checkHomepagePublication(SchoolMembership school,HomepagePublicationReview review,
    {required CancelToken cancel})async{
    final lease=review._lease;
    if(lease==null||cancel.isCancelled||!review.mayCheck||!_homepagePublishCurrent(school,review)){
      return HomepagePublishOutcome.uncertain;
    }
    review._busy=true;
    try{
      await review._run(cancel,(request)=>_observeHomepagePublication(school,review,
        _HomepagePublishReader(this,school,lease,request)));
      if(cancel.isCancelled||!_homepagePublishCurrent(school,review)||review._contradiction)return HomepagePublishOutcome.uncertain;
      review._finished=true;return HomepagePublishOutcome.observed;
    }on DirectoryFailure catch(error){
      if(error.kind==DirectoryFailureKind.forbidden||error.kind==DirectoryFailureKind.signInRequired){
        review.forget();
      }else if(error.kind!=DirectoryFailureKind.unavailable){review._contradiction=true;}
      return HomepagePublishOutcome.uncertain;
    }catch(_){review._contradiction=true;return HomepagePublishOutcome.uncertain;}
    finally{review._busy=false;}
  }
}
final class _HomepagePublishReader {
  _HomepagePublishReader(this.directory,this.school,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
  final CancelToken request;
  String get path=>'/api/v1/schools/${_comparisonId(school.id)}/website/homepage';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||!school.canReviewHomepagePublication){
      throw _signedOut;
    }
  }
  Future<bool> _member()async{
    current();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=rows.where((r)=>r.id==school.id);
    if(rows.map((r)=>r.id).toSet().length!=rows.length||exact.length!=1||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.canReviewHomepagePublication){throw _forbidden;}
    return exact.single.permissions.contains(_homepageDraftGrant);
  }
  Future<void> _capability()async{
    final wire=_StaffCategoryWire(await read('$path/capabilities',512));
    final row=wire._object(1,(key)=>key=='enabled'?wire._boolean():throw _invalid);
    wire._end();if(row['enabled']!=true)throw _forbidden;
  }
  Future<_HomepagePublishPoint> point()async{
    final author=await _member();
    await _capability();
    final wire=_StaffCategoryWire(await read(path,_privateHomepageLimit));
    final row=wire._object(6,(key)=>switch(key){
      'revision'=>wire._revision(),'draft'||'published'=>wire._privateHomepageSnapshot(),
      'canDraft'||'canPublish'||'canWithdraw'=>wire._boolean(),_=>throw _invalid,
    });
    wire._end();
    final revision=row['revision'] as int;
    final draftValue=row['draft'],publishedValue=row['published'];
    final draft=identical(draftValue,_noHomepageSnapshot)?null:draftValue as _PrivateHomepageSnapshot;
    final published=identical(publishedValue,_noHomepageSnapshot)?null:publishedValue as _PrivateHomepageSnapshot;
    final same=draft!=null&&published!=null&&draft.$1==published.$1;
    if(row['canDraft']!=author)throw _invalid;
    if((revision==0)!=(draft==null)||(published!=null&&(draft==null||published.$2.isEmpty))||
        (draft!=null&&published!=null&&same&&!_samePrivateHomepageBlocks(draft.$2,published.$2))||
        row['canWithdraw']!=(published!=null)||
        (row['canPublish']==true&&(draft==null||draft.$2.isEmpty||same))){
      throw _invalid;
    }
    await _capability();
    if(await _member()!=author)throw _forbidden;
    current();
    return (revision:revision,draft:draft,published:published,canPublish:row['canPublish'] as bool,
      canWithdraw:row['canWithdraw'] as bool,author:author);
  }
  Future<String> read(String exactPath,int bound,{Map<String,Object?>? body,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      current();
      if(body!=null){
        if(exactPath!='$path/publish'||beforeSend==null)throw _invalid;
        beforeSend();
      }else if(exactPath!=path&&exactPath!='$path/capabilities'){
        throw _invalid;
      }
      final reply=await directory._dio.request<ResponseBody>(exactPath,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,
          followRedirects:false,receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          contentType:body==null?null:Headers.jsonContentType,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final received=remaining,envelope=_privateHomepageEnvelope(reply.headers,bound);
      if(received==null||reply.statusCode!=200)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(received.stream,maxBytes:bound,ensureCurrent:current,
        abort:request.cancel,cancellation:request.whenCancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }finally{
      if(remaining case final body?){
        if(!request.isCancelled)request.cancel();
        unawaited(_detachClassNoticeCreationBody(body));
      }
    }
  }
}
