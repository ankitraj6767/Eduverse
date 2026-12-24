part of 'school_directory.dart';

extension StudentNameCorrectionGrant on SchoolMembership {
  bool get canCorrectStudentName=>permissions.contains('students.read')&&permissions.contains('students.update');
}

// A public StudentSummary.fromJson or a roster row is not a directory
// selection. Only currentStudentDirectory attaches this opaque school/lease.
final class _StudentNameSelection {
  _StudentNameSelection(this.directory,this.school,this.lease);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
}
final _studentNameSelections=Expando<_StudentNameSelection>();
final _studentNameCorrectionFences=Expando<_LessonDraftFences>();

bool _studentNameJavaSpace(int code)=>code>=0x9&&code<=0xd||code>=0x1c&&code<=0x20||
  code==0x1680||code>=0x2000&&code<=0x200a&&code!=0x2007||
  code==0x2028||code==0x2029||code==0x205f||code==0x3000;
String? reviewStudentDisplayName(String raw){
  if(raw.length>160||!_wellFormedCurriculumAuthorUnicode(raw))return null;
  var start=0,end=raw.length;
  while(start<end&&_studentNameJavaSpace(raw.codeUnitAt(start))){start++;}
  while(end>start&&_studentNameJavaSpace(raw.codeUnitAt(end-1))){end--;}
  final name=raw.substring(start,end);
  return name.isEmpty||name.contains('\u0000')?null:name;
}

typedef _StudentNameSnapshot=({String id,String number,String name,int revision});
enum StudentNameCorrectionOutcome {notSent,uncertain,recorded,observed}

_StudentNameSnapshot _parseStudentNameSnapshot(String raw){
  final wire=_StaffCategoryWire(raw);
  final row=wire._object(4,(key)=>switch(key){
    'id'||'studentNumber'||'displayName'=>wire._string(),
    'revision'=>wire._revision(),_=>throw _invalid,
  });
  wire._end();
  final number=row['studentNumber'] as String,name=row['displayName'] as String;
  if(_studentNumber.stringMatch(number)!=number||reviewStudentDisplayName(name)!=name) throw _invalid;
  return (id:_comparisonId(row['id']),number:number,name:name,revision:row['revision'] as int);
}

final class ReviewedStudentName {
  ReviewedStudentName._(this._selection,this._row,this._fence,this._key,this._epoch,this._basis);
  final _StudentNameSelection _selection;
  final StudentSummary _row;
  final _LessonDraftFences _fence;
  final int _key,_epoch;
  _StudentNameSnapshot? _basis;
  String? _proposal;
  void Function()? _unregister;
  bool _attempted=false,_busy=false,_contradiction=false;
  String? get name=>_basis?.name;
  String? get number=>_basis?.number;
  int? get revision=>_basis?.revision;
  String? get proposedName=>_proposal;
  bool get mayCheck=>_attempted&&!_busy&&!_contradiction&&_basis!=null&&_proposal!=null;
  void forget(){_unregister?.call();_unregister=null;_basis=null;_proposal=null;}
}

extension StudentNameCorrectionDirectory on SchoolDirectory {
  _LessonDraftFences _studentNameFence(){
    var fence=_studentNameCorrectionFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_LessonDraftFences(_session.generation);
      _studentNameCorrectionFences[this]=fence;
    }
    return fence;
  }
  bool canReviewStudentName(SchoolMembership school,StudentSummary row){
    final selection=_studentNameSelections[row];
    if(selection==null||!identical(selection.directory,this)||!identical(selection.school,school)||
        !school.canCorrectStudentName||!_session.isCurrentBearer(selection.lease)){
      return false;
    }
    final path='/api/v1/schools/${school.id}/students/${row.id}',fence=_studentNameFence();
    return fence.mayReview(fence.key(path));
  }
  Future<ReviewedStudentName> reviewKnownStudentName(SchoolMembership school,StudentSummary row,{required CancelToken cancel})async{
    if(!canReviewStudentName(school,row))throw _forbidden;
    final selection=_studentNameSelections[row]!;
    final reviewed=await _withStaffFollowupTransport(cancel,(request)async{
      final reader=_StudentNameReader(selection,row,request),fence=_studentNameFence(),key=fence.key(reader.path),epoch=fence.epoch(key);
      if(!fence.mayReview(key))throw _forbidden;
      final basis=await reader.read();
      if(basis.name!=row.displayName||basis.revision>=9007199254740991||
          !identical(fence,_studentNameFence())||!fence.mayReview(key)||fence.epoch(key)!=epoch){
        throw _forbidden;
      }
      return ReviewedStudentName._(selection,row,fence,key,epoch,basis);
    });
    try{
      reviewed._unregister=_session.registerAccessCleanup(selection.lease,reviewed.forget);
      return reviewed;
    }on NoWorkspaceSession{reviewed.forget();throw _signedOut;}
  }
  bool _studentNameCurrent(SchoolMembership school,StudentSummary row,ReviewedStudentName review)=>
    identical(review._row,row)&&identical(review._selection.school,school)&&
    identical(review._selection.directory,this)&&identical(_studentNameSelections[row],review._selection)&&
    _session.isCurrentBearer(review._selection.lease)&&identical(review._fence,_studentNameFence())&&review._basis!=null;
  bool prepareStudentName(SchoolMembership school,StudentSummary row,ReviewedStudentName review,String raw){
    final normalized=reviewStudentDisplayName(raw);
    if(review._attempted||review._busy)return false;
    review._proposal=null;
    if(!_studentNameCurrent(school,row,review)||normalized==null||normalized==review._basis?.name||
        !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch){
      return false;
    }
    review._proposal=normalized;return true;
  }
  bool _matchesStudentName(_StudentNameSnapshot basis,String name,_StudentNameSnapshot now)=>
    now.id==basis.id&&now.number==basis.number&&now.name==name&&now.revision==basis.revision+1;
  void _observeStudentName(ReviewedStudentName review,_StudentNameSnapshot basis,String name,_StudentNameSnapshot now){
    final match=_matchesStudentName(basis,name,now);
    if(now.id!=basis.id||now.number!=basis.number||now.revision>basis.revision+1||(now.revision==basis.revision+1&&!match)){
      review._contradiction=true;
    }
    if(review._contradiction||!match||!identical(review._basis,basis))throw _invalid;
  }
  Future<StudentNameCorrectionOutcome> confirmStudentName(SchoolMembership school,StudentSummary row,ReviewedStudentName review,
      {required CancelToken cancel})async{
    final basis=review._basis,name=review._proposal;
    if(basis==null||name==null||review._attempted||review._busy||!_studentNameCurrent(school,row,review)||
        !review._fence.mayReview(review._key)||review._fence.epoch(review._key)!=review._epoch){
      return StudentNameCorrectionOutcome.notSent;
    }
    review._busy=true;
    try{
      final result=await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_StudentNameReader(review._selection,row,request);
        if((await reader.read())!=basis)return StudentNameCorrectionOutcome.notSent;
        await reader.prove();
        final receipt=await reader.wire(data:{'displayName':name,'expectedRevision':basis.revision},beforeSend:(){
          reader.current();
          if(!_studentNameCurrent(school,row,review)||!identical(review._basis,basis)||review._proposal!=name||
              review._attempted||!review._fence.reserve(review._key,review._epoch)){
            throw _forbidden;
          }
          review._attempted=true;
        });
        await reader.prove();
        _observeStudentName(review,basis,name,receipt);
        _observeStudentName(review,basis,name,await reader.read(enforceIdentity:false));
        return StudentNameCorrectionOutcome.recorded;
      });
      if(result==StudentNameCorrectionOutcome.recorded&&_studentNameCurrent(school,row,review)&&
          identical(review._basis,basis)&&!review._contradiction){
        review._fence.recorded(review._key,review._epoch);return result;
      }
      return review._attempted?StudentNameCorrectionOutcome.uncertain:result;
    }catch(_){return review._attempted?StudentNameCorrectionOutcome.uncertain:StudentNameCorrectionOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<StudentNameCorrectionOutcome> checkStudentName(SchoolMembership school,StudentSummary row,ReviewedStudentName review,
      {required CancelToken cancel})async{
    final basis=review._basis,name=review._proposal;
    if(basis==null||name==null||!review.mayCheck||!_studentNameCurrent(school,row,review))return StudentNameCorrectionOutcome.uncertain;
    review._busy=true;
    try{
      final result=await _withStaffFollowupTransport(cancel,(request)async{
        final reader=_StudentNameReader(review._selection,row,request);
        _observeStudentName(review,basis,name,await reader.read(enforceIdentity:false));
        return StudentNameCorrectionOutcome.observed;
      });
      return _studentNameCurrent(school,row,review)&&identical(review._basis,basis)?result:StudentNameCorrectionOutcome.uncertain;
    }catch(_){return StudentNameCorrectionOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _StudentNameReader{
  _StudentNameReader(this.selection,this.row,this.request);
  final _StudentNameSelection selection;
  final StudentSummary row;
  final CancelToken request;
  SchoolDirectory get directory=>selection.directory;
  SchoolMembership get school=>selection.school;
  AccessLease get lease=>selection.lease;
  String get path=>'/api/v1/schools/${school.id}/students/${row.id}';
  void current(){
    if(request.isCancelled||!directory._session.isCurrentBearer(lease)||
        !identical(_studentNameSelections[row],selection)||!school.canCorrectStudentName){
      throw _forbidden;
    }
    _comparisonId(school.id);_comparisonId(row.id);
  }
  Future<void> prove()async{
    current();
    final schools=await directory._readMemberships(cancel:request,retryUnauthorized:false,requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=schools.where((item)=>item.id==school.id);
    if(schools.map((item)=>_comparisonId(item.id)).toSet().length!=schools.length||exact.length!=1||
        !exact.single.canCorrectStudentName||exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){
      throw _forbidden;
    }
  }
  Future<_StudentNameSnapshot> read({bool enforceIdentity=true})async{
    await prove();
    final result=await wire();
    await prove();
    if(enforceIdentity&&(result.id!=row.id||result.number!=row.number))throw _forbidden;
    return result;
  }
  Future<_StudentNameSnapshot> wire({Map<String,Object>? data,void Function()? beforeSend})async{
    const bound=4096;
    ResponseBody? remaining;
    try{
      current();
      if(data!=null){if(beforeSend==null)throw _invalid;beforeSend();}
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:request,
        options:Options(method:data==null?'GET':'PUT',responseType:ResponseType.stream,
          contentType:data==null?null:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;
      current();
      final envelope=_reportAuthorEnvelope(reply.headers,bound,false),stream=remaining;
      if(stream==null)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(stream.stream,maxBytes:bound,ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();
      return _parseStudentNameSnapshot(raw);
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404||409=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{final body=remaining;if(body!=null){await body.stream.listen((_){}).cancel();}}
  }
}
