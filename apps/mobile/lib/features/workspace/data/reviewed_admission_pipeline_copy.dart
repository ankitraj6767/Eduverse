part of 'school_directory.dart';

// The read-only native copy-review exposes an actor-bound proof of an immutable
// graph, not a copy, adoption or an applicant/case operation.
typedef _PipelineCopyProof = ({String fingerprint,String operation,String destination});

String _pipelineCopyLabel(String input) {
  // Native PipelineCopyInputCodec rejects raw Java ISO controls before strip.
  if(input.codeUnits.any((c)=>c<=0x1f||(c>=0x7f&&c<=0x9f)))throw _invalid;
  final canonical=_classCreationCanonical(input,100);
  if(canonical==null)throw _invalid;
  return canonical;
}
String _pipelineCopyInstant(String raw){
  final match=RegExp(r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,9}))?(Z|[+-]\d{2}:\d{2})$').firstMatch(raw);
  if(match==null||match.group(0)!=raw)throw _invalid;
  final normalized=DateTime.tryParse('${match.group(1)}${match.group(3)}')?.toUtc();
  if(normalized==null||normalized.year<1||normalized.year>9999)throw _invalid;
  final stamp=normalized.toIso8601String().split('.').first;
  var fraction=(match.group(2)??'').padRight(9,'0');
  while(fraction.endsWith('000')){fraction=fraction.substring(0,fraction.length-3);}
  return '$stamp${fraction.isEmpty?'':'.$fraction'}Z';
}
void _pipelineCopyActor(String actor){
  if(actor.isEmpty||actor.length>255||actor.contains('\u0000'))throw _invalid;
  final units=actor.codeUnits;
  for(var i=0;i<units.length;i++){
    final c=units[i];
    if(c>=0xd800&&c<=0xdbff){
      if(++i>=units.length||units[i]<0xdc00||units[i]>0xdfff)throw _invalid;
    }else if(c>=0xdc00&&c<=0xdfff){throw _invalid;}
  }
}
String _pipelineCopyActorFromBearer(String bearer){
  // Used only to recompute a proof against the same server-authorized JWT;
  // decoded claims never confer authority. No token or claim is retained.
  try{
    if(bearer.length>32768)throw _invalid;
    final parts=bearer.split('.');
    if(parts.length!=3||parts.any((v)=>!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(v)))throw _invalid;
    final raw=utf8.decode(base64Url.decode(base64Url.normalize(parts[1])),allowMalformed:false);
    final row=jsonDecode(raw);
    if(row is! Map||row['sub'] is! String)throw _invalid;
    final actor=row['sub'] as String;_pipelineCopyActor(actor);return actor;
  }on FormatException{throw _invalid;}
}
void _pipelineCopyCount(List<int> output,int n)=>output.addAll([(n>>24)&255,(n>>16)&255,(n>>8)&255,n&255]);
void _pipelineCopyField(List<int> output,String value){
  final bytes=utf8.encode(value);_pipelineCopyCount(output,bytes.length);output.addAll(bytes);
}
String _pipelineCopyUuid(String domain,String actor,String school,String source,String a,String b){
  final bytes=<int>[];
  for(final field in [domain,actor,school,source,a,b]){_pipelineCopyField(bytes,field);}
  final hash=sha256.convert(bytes).bytes.toList();
  hash[6]=(hash[6]&15)|128;hash[8]=(hash[8]&63)|128;
  final hex=hash.take(16).map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

final class _PipelineCopyGraph{
  const _PipelineCopyGraph(this.id,this.label,this.created,this.graph);
  final String id,label,created;
  final StaffAdmissionPipeline graph;
  List<({String key,String label,bool entry,String outcome})> get stages=>graph.stages.map((s)=>(
    key:s._key,label:s.label,entry:s.entry,outcome:s.outcome.name.toUpperCase())).toList(growable:false);
  List<(String,String)> get edges=>graph.transitions.map((e)=>(e.$1._key,e.$2._key)).toList(growable:false);
  bool matches(_PipelineCopyGraph other)=>id==other.id&&label==other.label&&created==other.created&&
    _pipelineCopyEqual(stages,other.stages)&&_pipelineCopyEqual(edges,other.edges);
}
bool _pipelineCopyEqual<T>(List<T> a,List<T> b)=>a.length==b.length&&
    List.generate(a.length,(i)=>a[i]==b[i]).every((same)=>same);

_PipelineCopyGraph _pipelineCopyGraph(_PipelineWire wire,{StaffAdmissionPipelineLink? link}){
  final row=wire._object({
    'id':wire._string,'label':wire._string,'createdAt':wire._string,
    'stages':()=>wire._array(24,()=>wire._object({'key':wire._string,'label':wire._string,'entryPoint':wire._bool,'outcome':wire._string})),
    'transitions':()=>wire._array(96,()=>wire._object({'fromStage':wire._string,'toStage':wire._string})),
  });
  final id=_comparisonId(row['id']),label=row['label'] as String,rawInstant=row['createdAt'] as String;
  if(_pipelineCopyLabel(label)!=label)throw _invalid;
  final nested=_PipelineWire(jsonEncode(row));
  final graph=link==null?nested.detailForKnownCase(id):nested.detail(link);
  for(final stage in graph.stages){if(_pipelineCopyLabel(stage.label)!=stage.label)throw _invalid;}
  return _PipelineCopyGraph(id,label,_pipelineCopyInstant(rawInstant),graph);
}
_PipelineCopyProof _pipelineCopyProof(String actor,String school,_PipelineCopyGraph source,String label){
  _pipelineCopyActor(actor);_comparisonId(school);_comparisonId(source.id);
  if(source.label==label||_pipelineCopyLabel(label)!=label)throw _invalid;
  final bytes=<int>[];
  for(final field in ['eduverse-admission-pipeline-copy-source-v1',actor,school,source.id,source.label,source.created]){
    _pipelineCopyField(bytes,field);
  }
  final stages=source.stages,edges=source.edges;
  _pipelineCopyCount(bytes,stages.length);
  for(final row in stages){
    _pipelineCopyField(bytes,row.key);_pipelineCopyField(bytes,row.label);bytes.add(row.entry?1:0);
    _pipelineCopyField(bytes,row.outcome);
  }
  _pipelineCopyCount(bytes,edges.length);
  for(final edge in edges){_pipelineCopyField(bytes,edge.$1);_pipelineCopyField(bytes,edge.$2);}
  final fingerprint=sha256.convert(bytes).toString();
  final operation=_pipelineCopyUuid('eduverse-admission-pipeline-copy-operation-v1',actor,school,source.id,fingerprint,label);
  return (fingerprint:fingerprint,operation:operation,
    destination:_pipelineCopyUuid('eduverse-admission-pipeline-copy-destination-v1',actor,school,source.id,operation,''));
}

/// Pure exact cross-language proof vector; does not confer any access.
({String fingerprint,String operation,String destination}) pipelineCopyReviewProof(
    String actor,String school,String rawGraph,String newLabel){
  if(utf8.encode(rawGraph).length>_pipelineWireLimit)throw _invalid;
  final wire=_PipelineWire(rawGraph),graph=_pipelineCopyGraph(wire);wire._end();
  return _pipelineCopyProof(actor,school,graph,_pipelineCopyLabel(newLabel));
}

enum AdmissionPipelineCopyOutcome { notSent,uncertain,recorded,observed }

final class _PipelineCopyAttempt{
  bool busy=false,contradicted=false;
  String? receiptInstant;
}
final class _PipelineCopyFence{
  _PipelineCopyFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempts=<int,_PipelineCopyAttempt>{};
  int key(String school,String source,String operation)=>Object.hash(salt,school,source,operation);
  _PipelineCopyAttempt? claim(int key){
    if(attempts.containsKey(key)||attempts.length>=2048)return null;
    return attempts[key]=_PipelineCopyAttempt()..busy=true;
  }
}
final _pipelineCopyFences=Expando<_PipelineCopyFence>();

final class KnownAdmissionPipelineCopyReview{
  KnownAdmissionPipelineCopyReview._(this._school,this._link,this._lease,this._fence,this._key,this._source,this._newLabel,this._proof);
  final SchoolMembership _school;
  final StaffAdmissionPipelineLink _link;
  final AccessLease _lease;
  final _PipelineCopyFence _fence;
  final int _key;
  _PipelineCopyGraph? _source;
  String? _newLabel;
  _PipelineCopyProof? _proof;
  void Function()? _unregister;
  String? get sourceLabel=>_source?.label;
  String? get newLabel=>_newLabel;
  StaffAdmissionPipeline? get graph=>_source?.graph;
  bool get mayConfirm=>_source!=null&&_proof!=null&&!_fence.attempts.containsKey(_key)&&_fence.attempts.length<2048;
  bool get mayCheck{
    final attempt=_fence.attempts[_key];
    return _source!=null&&_proof!=null&&attempt!=null&&!attempt.busy&&!attempt.contradicted;
  }
  void forget(){_unregister?.call();_unregister=null;_source=null;_newLabel=null;_proof=null;}
}

final class _PipelineCopyReader{
  _PipelineCopyReader(this.directory,this.school,this.link,this.lease,this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffAdmissionPipelineLink link;
  final AccessLease lease;
  final CancelToken request;
  String get path=>'/api/v1/schools/${_comparisonId(school.id)}/admission-pipelines/${_comparisonId(link._id)}';
  String get actor=>_pipelineCopyActorFromBearer(lease.token);
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !directory.canReviewKnownAdmissionPipelineCopy(school,link)){
      throw _signedOut;
    }
  }
  Future<void> live()async{
    current();
    try{if((await directory._session.access()).token!=lease.token)throw _signedOut;}
    on NoWorkspaceSession{throw _signedOut;}
    current();
  }
  Future<void> authority()async{
    await live();
    final rows=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=rows.where((s)=>s.id==school.id);
    if(rows.map((s)=>_comparisonId(s.id)).toSet().length!=rows.length||
        exact.length!=1||!exact.single.permissions.contains('admissions.configure')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<({int status,String? raw})> read(String url,{Map<String,Object>? body,bool mutation=false,bool allowMissing=false,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      await live();
      if(mutation){
        if(body==null||beforeSend==null||url!='$path/reviewed-copy')throw _invalid;
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(url,data:body,cancelToken:request,
        options:Options(method:body==null?'GET':'POST',responseType:ResponseType.stream,
          contentType:body==null?null:Headers.jsonContentType,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==200||(mutation&&code==201)||(allowMissing&&code==404),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      await live();
      if(allowMissing&&reply.statusCode==404){
        final cache=(reply.headers['cache-control']??const <String>[]).expand((v)=>v.split(',')).map((v)=>v.trim().toLowerCase()).toList();
        final age=reply.headers['age'];
        const allowed={'no-store','no-cache','max-age=0','must-revalidate','private'};
        if(!cache.contains('no-store')||cache.toSet().length!=cache.length||!cache.every(allowed.contains)||
            reply.headers['content-range']!=null||(age!=null&&(age.length!=1||age.single.trim()!='0'))){
          throw _invalid;
        }
        return (status:404,raw:null);
      }
      final envelope=_assignedCourseDraftEnvelope(reply.headers,_pipelineWireLimit),stream=remaining;
      if(stream==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:_pipelineWireLimit,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      await live();return (status:reply.statusCode!,raw:raw);
    }on DioException catch(error){
      await live();throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
  Future<_PipelineCopyGraph> source()async{
    await authority();
    final raw=(await read(path)).raw;
    if(raw==null)throw _invalid;
    final wire=_PipelineWire(raw),graph=_pipelineCopyGraph(wire,link:link);wire._end();
    await authority();return graph;
  }
  Future<_PipelineCopyProof> review(_PipelineCopyGraph source,String label)async{
    await authority();
    final proof=_pipelineCopyProof(actor,school.id,source,label);
    final raw=(await read('$path/copy-review',body:{'label':label})).raw;
    if(raw==null)throw _invalid;
    final wire=_PipelineWire(raw);
    final row=wire._object({'source':()=>_pipelineCopyGraph(wire,link:link),
      'newLabel':wire._string,'sourceFingerprint':wire._string,'operationId':wire._string});
    wire._end();
    if(!source.matches(row['source'] as _PipelineCopyGraph)||row['newLabel']!=label||
        row['sourceFingerprint']!=proof.fingerprint||row['operationId']!=proof.operation){
      throw _invalid;
    }
    await authority();return proof;
  }
  String receipt(String raw,_PipelineCopyGraph source,String label,_PipelineCopyProof proof,_PipelineCopyAttempt? attempt){
    final wire=_PipelineWire(raw);
    final row=wire._object({'sourcePipelineId':wire._string,'sourceFingerprint':wire._string,
      'operationId':wire._string,'pipeline':()=>_pipelineCopyGraph(wire)});
    wire._end();
    final copied=row['pipeline'] as _PipelineCopyGraph;
    if(row['sourcePipelineId']!=source.id||row['sourceFingerprint']!=proof.fingerprint||row['operationId']!=proof.operation||
        copied.id!=proof.destination||copied.id==source.id||copied.label!=label||
        !_pipelineCopyEqual(copied.stages,source.stages)||!_pipelineCopyEqual(copied.edges,source.edges)){
      if(attempt!=null)attempt.contradicted=true;
      throw _invalid;
    }
    if(attempt!=null){
      final stamp=sha256.convert(utf8.encode(copied.created)).toString();
      if(attempt.contradicted||(attempt.receiptInstant!=null&&attempt.receiptInstant!=stamp)){
        attempt.contradicted=true;throw _invalid;
      }
      attempt.receiptInstant=stamp;
    }
    return copied.created;
  }
  Future<String?> observe(_PipelineCopyGraph source,String label,_PipelineCopyProof proof,_PipelineCopyAttempt? attempt)async{
    await authority();
    final raw=(await read('$path/copy-receipt/${proof.operation}',allowMissing:true)).raw;
    final result=raw==null?null:receipt(raw,source,label,proof,attempt);
    await authority();return result;
  }
}

extension ReviewedAdmissionPipelineCopyDirectory on SchoolDirectory{
  _PipelineCopyFence _pipelineCopyFence(){
    var fence=_pipelineCopyFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_PipelineCopyFence(_session.generation);_pipelineCopyFences[this]=fence;
    }
    return fence;
  }
  bool canReviewKnownAdmissionPipelineCopy(SchoolMembership school,StaffAdmissionPipelineLink link)=>
    school.permissions.contains('admissions.configure')&&link._scope==_pipelineScope(school)&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _pipelineCopyCurrent(SchoolMembership school,StaffAdmissionPipelineLink link,KnownAdmissionPipelineCopyReview review)=>
    identical(school,review._school)&&identical(link,review._link)&&
    canReviewKnownAdmissionPipelineCopy(school,link)&&_session.isCurrentBearer(review._lease)&&
    identical(_pipelineCopyFence(),review._fence)&&review._source!=null&&review._proof!=null;
  Future<KnownAdmissionPipelineCopyReview> reviewKnownAdmissionPipelineCopy(SchoolMembership school,
      StaffAdmissionPipelineLink link,String input,{required CancelToken cancel})async{
    if(!canReviewKnownAdmissionPipelineCopy(school,link))throw _forbidden;
    final label=_pipelineCopyLabel(input);
    if(label==link._label)throw _invalid;
    final AccessLease lease;
    try{lease=await _session.access();}on NoWorkspaceSession{throw _signedOut;}
    final review=await _withStaffFollowupTransport(cancel,(request)async{
      final reader=_PipelineCopyReader(this,school,link,lease,request);
      final source=await reader.source();
      final proof=await reader.review(source,label);
      final fence=_pipelineCopyFence(),key=fence.key(school.id,source.id,proof.operation);
      return KnownAdmissionPipelineCopyReview._(school,link,lease,fence,key,source,label,proof);
    });
    try{review._unregister=_session.registerAccessCleanup(lease,review.forget);return review;}
    on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  Future<AdmissionPipelineCopyOutcome> confirmKnownAdmissionPipelineCopy(SchoolMembership school,
      StaffAdmissionPipelineLink link,KnownAdmissionPipelineCopyReview review,{required CancelToken cancel})async{
    final source=review._source,label=review._newLabel,proof=review._proof;
    if(source==null||label==null||proof==null||!review.mayConfirm||!_pipelineCopyCurrent(school,link,review)){
      return AdmissionPipelineCopyOutcome.notSent;
    }
    _PipelineCopyAttempt? attempt;
    bool sent=false;
    try{
      final outcome=await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_PipelineCopyReader(this,school,link,review._lease,request);
        if(!source.matches(await reader.source())||await reader.review(source,label)!=proof)return AdmissionPipelineCopyOutcome.notSent;
        if(!_pipelineCopyCurrent(school,link,review)||!identical(review._source,source))return AdmissionPipelineCopyOutcome.notSent;
        // Reserve the exact operation before checking receipt. Concurrent calls
        // cannot race past the absence observation into a second submission.
        attempt=review._fence.claim(review._key);
        final claimed=attempt;
        if(claimed==null)return AdmissionPipelineCopyOutcome.notSent;
        final previous=await reader.observe(source,label,proof,claimed);
        if(previous!=null)return AdmissionPipelineCopyOutcome.observed;
        await reader.authority();
        final reply=await reader.read('${reader.path}/reviewed-copy',body:{'label':label,
          'expectedFingerprint':proof.fingerprint,'operationId':proof.operation},mutation:true,beforeSend:(){
          reader.current();
          if(!_pipelineCopyCurrent(school,link,review)||!identical(review._source,source)||
              !identical(review._fence.attempts[review._key],claimed)||claimed.contradicted){
            throw _forbidden;
          }
          sent=true;
        });
        final raw=reply.raw;
        if(raw==null)throw _invalid;
        final returned=reader.receipt(raw,source,label,proof,claimed);
        final observed=await reader.observe(source,label,proof,claimed);
        if(observed!=returned||claimed.contradicted)throw _invalid;
        return reply.status==201?AdmissionPipelineCopyOutcome.recorded:AdmissionPipelineCopyOutcome.observed;
      });
      if(!_pipelineCopyCurrent(school,link,review)||!identical(review._source,source)){
        return sent||attempt!=null?AdmissionPipelineCopyOutcome.uncertain:AdmissionPipelineCopyOutcome.notSent;
      }
      return outcome;
    }catch(_){return sent||attempt!=null?AdmissionPipelineCopyOutcome.uncertain:AdmissionPipelineCopyOutcome.notSent;}
    finally{if(attempt case final pending?)pending.busy=false;}
  }
  Future<AdmissionPipelineCopyOutcome> checkKnownAdmissionPipelineCopy(SchoolMembership school,
      StaffAdmissionPipelineLink link,KnownAdmissionPipelineCopyReview review,{required CancelToken cancel})async{
    final source=review._source,label=review._newLabel,proof=review._proof,attempt=review._fence.attempts[review._key];
    if(source==null||label==null||proof==null||attempt==null||!review.mayCheck||
        !_pipelineCopyCurrent(school,link,review)){
      return AdmissionPipelineCopyOutcome.uncertain;
    }
    attempt.busy=true;
    try{
      final observed=await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_PipelineCopyReader(this,school,link,review._lease,request);
        if(!source.matches(await reader.source()))throw _invalid;
        return reader.observe(source,label,proof,attempt);
      });
      return observed!=null&&!attempt.contradicted&&_pipelineCopyCurrent(school,link,review)&&identical(review._source,source)
        ?AdmissionPipelineCopyOutcome.observed:AdmissionPipelineCopyOutcome.uncertain;
    }catch(_){return AdmissionPipelineCopyOutcome.uncertain;}
    finally{attempt.busy=false;}
  }
}
