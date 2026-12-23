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
