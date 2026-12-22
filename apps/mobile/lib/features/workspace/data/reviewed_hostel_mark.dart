part of 'school_directory.dart';

extension ReviewedHostelMarkGrant on SchoolMembership {
  bool get canReviewHostelMark =>
      canBrowseHostelAttendance && permissions.contains('hostel.attendance.manage');
}

enum ReviewedHostelMarkOutcome { notSent, uncertain, recorded, observed }

final class ReviewedHostelMark {
  ReviewedHostelMark._(this._window,this._entry,this.status,this._operation);
  final StaffHostelAttendanceWindow _window;
  final StaffHostelAttendanceEntry _entry;
  final StaffHostelRollCallStatus status;
  final String _operation;
  bool _used=false,_sent=false,_resolved=false;
  String get bedCode=>_entry.bedCode;
  DateTime get day=>_window.schoolToday;
  String get timezone=>_window.timezone;
}

final class _HostelMarkFence {
  _HostelMarkFence(this.generation)
      : salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final int generation;
  final (int,int) salt;
  final attempted=<int>{};
  int key(String school,String allocation,DateTime day) => Object.hash(salt,school,allocation,day);
}
final _hostelMarkFences=Expando<_HostelMarkFence>();
bool _hostelMarkId(String id)=>id.length==36 && _uuid.stringMatch(id)==id &&
    id!='00000000-0000-0000-0000-000000000000';

String _newHostelMarkOperation(){
  final rng=Random.secure(),bytes=List<int>.filled(16,0);
  for(var i=0;i<bytes.length;i++){bytes[i]=rng.nextInt(256);}
  bytes[6]=(bytes[6]&15)|64;bytes[8]=(bytes[8]&63)|128;
  final h=bytes.map((n)=>n.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}

String _hostelMarkPredecessor(String id){
  if(!_hostelMarkId(id))throw _invalid;
  final h=(BigInt.parse(id.replaceAll('-',''),radix:16)-BigInt.one)
      .toRadixString(16).padLeft(32,'0');
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}

typedef _HostelMarkReceipt=({String id,DateTime day});

extension ReviewedHostelAttendanceDirectory on SchoolDirectory {
  _HostelMarkFence _hostelFence(){
    var value=_hostelMarkFences[this];
    if(value==null || value.generation!=_session.generation){
      value=_HostelMarkFence(_session.generation);
      _hostelMarkFences[this]=value;
    }
    return value;
  }

  void _requireHostelMark(SchoolMembership school, StaffHostelAttendanceWindow window,CancelToken cancel){
    if(cancel.isCancelled)throw _unavailable;
    if(!school.canReviewHostelMark || window.room._scope!=_staffHostelScope(school) ||
        _session.phase!=SessionPhase.signedIn || _session.protectedReadsSuspended){
      throw _forbidden;
    }
  }

  Future<void> _proveHostelMark(SchoolMembership school,StaffHostelAttendanceWindow window,CancelToken request) async {
    _requireHostelMark(school,window,request);
    final members=await _readMemberships(cancel:request,retryUnauthorized:false,
        requireCompleteResponse:true,exactPrivateJson:true);
    _requireHostelMark(school,window,request);
    final exact=members.where((row)=>row.id==school.id);
    if(exact.length!=1 || !exact.single.canReviewHostelMark)throw _forbidden;
    final room=window.room,root=_staffHostelRoomPath(school,room._room);
    final fresh=await _read<StaffHostelRoom>(root,
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:4096,
      parse:(raw){
        if(raw is! String)throw _invalid;
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(8,(key)=>switch(key){
          'id'||'buildingId'||'code'||'label'||'floorLabel'=>wire._string(),
          'capacity'||'revision'=>wire._revision(),
          'active'=>wire._boolean(),
          _=>throw _invalid,
        });
        wire._end();
        return StaffHostelRoom._parse(room._scope,room._room.$1,row);
      },
    );
    if(fresh._room!=room._room || fresh.code!=room.code || fresh.label!=room.label ||
        fresh.floorLabel!=room.floorLabel) {
      throw _forbidden;
    }
    await _read<void>('$root/attendance/capabilities',
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:1024,
      parse:(raw){
        if(raw is! String)throw _invalid;
        final wire=_StaffCategoryWire(raw);
        final row=wire._object(5,(key)=>switch(key){
          'canRead'||'canManage'=>wire._boolean(),
          'schoolToday'||'earliestDay'||'timezone'=>wire._string(),
          _=>throw _invalid,
        });
        wire._end();
        if(row['canRead']!=true || row['canManage']!=true ||
            _date(row,'schoolToday')!=window.schoolToday ||
            _date(row,'earliestDay')!=window.earliestDay || row['timezone']!=window.timezone){
          throw _forbidden;
        }
      },
    );
    _requireHostelMark(school,window,request);
  }

  String _hostelMarkRoot(SchoolMembership school,StaffHostelAttendanceWindow window)=>
      '${_staffHostelRoomPath(school,window.room._room)}/attendance';

  Future<void> _proveUnmarkedHostelEntry(
    SchoolMembership school,StaffHostelAttendanceWindow window,
    StaffHostelAttendanceEntry entry,CancelToken request,
  )async{
    await _proveHostelMark(school,window,request);
    final row=await _read<StaffHostelAttendanceEntry>(
      '${_hostelMarkRoot(school,window)}/roster',
      query:{'limit':1,'after':_hostelMarkPredecessor(entry._allocation)},
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:2048,
      parse:(raw){
        if(raw is! String)throw _invalid;
        final wire=_StaffCategoryWire(raw);
        wire._require(0x5b);
        final row=wire._object(3,(key)=>switch(key){
          'allocationId'||'bedCode'||'status'=>wire._string(),
          _=>throw _invalid,
        });
        wire._require(0x5d);wire._end();
        return StaffHostelAttendanceEntry._parse(row,null);
      },
    );
    if(row._allocation!=entry._allocation || row.bedCode!=entry.bedCode ||
        row.status!=StaffHostelRollCallStatus.unmarked) {
      throw _forbidden;
    }
    await _proveHostelMark(school,window,request);
  }

  Future<ReviewedHostelMark> reviewHostelMark(
    SchoolMembership school,StaffHostelAttendancePage page,
    StaffHostelAttendanceEntry entry,StaffHostelRollCallStatus status,
    {required CancelToken cancel}
  )=>_withStaffFollowupTransport(cancel,(request)async{
    final window=page.window;
    _requireHostelMark(school,window,request);
    if(page.chosenDay!=window.schoolToday || !page.entries.contains(entry) ||
        entry.status!=StaffHostelRollCallStatus.unmarked ||
        (status!=StaffHostelRollCallStatus.present && status!=StaffHostelRollCallStatus.absent) ||
        !_hostelMarkId(entry._allocation)) {
      throw _forbidden;
    }
    final fence=_hostelFence(),key=fence.key(school.id,entry._allocation,window.schoolToday);
    if(fence.attempted.contains(key))throw _forbidden;
    await _proveUnmarkedHostelEntry(school,window,entry,request);
    if(fence.attempted.contains(key))throw _forbidden;
    return ReviewedHostelMark._(window,entry,status,_newHostelMarkOperation());
  });

  Map<String,Object?> _hostelMarkBody(ReviewedHostelMark review)=> {
    'status':review.status.name.toUpperCase(),'operationId':review._operation,
    'expectedDay':_schoolDatePath(review.day),
  };

  Future<_HostelMarkReceipt> _hostelMarkReceipt(
    SchoolMembership school,ReviewedHostelMark review,CancelToken request,
    {required bool readOnly}
  )async{
    final lease=await _session.access();
    void current(){
      _requireHostelMark(school,review._window,request);
      if(!_session.isCurrent(lease))throw _signedOut;
    }
    current();
    final path='${_hostelMarkRoot(school,review._window)}/allocations/${review._entry._allocation}';
    final expected=readOnly?200:201;
    final options=Options(
      followRedirects:false,responseType:ResponseType.stream,
      receiveDataWhenStatusError:false,validateStatus:(code)=>code==expected,
      contentType:Headers.jsonContentType,
      headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'},
    );
    final Response<ResponseBody> reply;
    if(readOnly){
      // Native read-only operation lookup intentionally uses POST so the
      // original operation/status/day are not included in a query string.
      reply=await _dio.post<ResponseBody>('$path/recorded-operation',
        data:_hostelMarkBody(review),options:options,cancelToken:request);
    }else{
      final fence=_hostelFence(),key=fence.key(school.id,review._entry._allocation,review.day);
      if(!fence.attempted.add(key))throw _forbidden;
      review._sent=true;
      reply=await _dio.put<ResponseBody>(path,
        data:_hostelMarkBody(review),options:options,cancelToken:request);
    }
    current();
    final body=reply.data;
    if(reply.statusCode!=expected || body==null || !_staffFollowupPrivateReceipt(reply.headers)){
      request.cancel();throw _invalid;
    }
    final text=await readBoundedUtf8Body(body.stream,maxBytes:2048,
        ensureCurrent:current,abort:request.cancel);
    final length=reply.headers.value('content-length');
    if(length!=null && reply.headers.value('content-encoding')==null &&
        int.tryParse(length)!=utf8.encode(text).length) {
      throw _invalid;
    }
    final wire=_StaffCategoryWire(text);
    final row=wire._object(2,(key)=>switch(key){
      'id'||'attendanceDay'=>wire._string(),_=>throw _invalid,
    });
    wire._end();
    final id=_id(row),day=_date(row,'attendanceDay');
    if(!_hostelMarkId(id)||day!=review.day)throw _invalid;
    return (id:id,day:day);
  }

  Future<_HostelMarkReceipt> _verifyRecordedHostelMark(
    SchoolMembership school,ReviewedHostelMark review,CancelToken request,
  )async{
    final window=review._window;
    await _proveHostelMark(school,window,request);
    final receipt=await _hostelMarkReceipt(school,review,request,readOnly:true);
    await _read<void>(_hostelMarkRoot(school,window),
      query:{'day':_schoolDatePath(review.day),'limit':1,
        'after':_hostelMarkPredecessor(review._entry._allocation)},
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:4096,
      parse:(raw){
        if(raw is! String)throw _invalid;
        final wire=_StaffCategoryWire(raw);wire._require(0x5b);
        final row=wire._object(6,(key)=>switch(key){
          'id'||'allocationId'||'bedCode'||'attendanceDay'||'status'||'recordedAt'=>wire._string(),
          _=>throw _invalid,
        });
        wire._require(0x5d);wire._end();
        final entry=StaffHostelAttendanceEntry._parse(row,review.day);
        if(row['id']!=receipt.id || entry._allocation!=review._entry._allocation ||
            entry.bedCode!=review.bedCode || entry.status!=review.status) {
          throw _invalid;
        }
      },
    );
    await _proveHostelMark(school,window,request);
    return receipt;
  }

  Future<ReviewedHostelMarkOutcome> recordReviewedHostelMark(
    SchoolMembership school,ReviewedHostelMark review,{required CancelToken cancel}
  )async{
    if(review._used)return ReviewedHostelMarkOutcome.notSent;
    review._used=true;
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _proveUnmarkedHostelEntry(school,review._window,review._entry,request);
        final receipt=await _hostelMarkReceipt(school,review,request,readOnly:false);
        final observed=await _verifyRecordedHostelMark(school,review,request);
        if(receipt!=observed)throw _invalid;
        review._resolved=true;
        return ReviewedHostelMarkOutcome.recorded;
      });
    }catch(_){
      return review._sent?ReviewedHostelMarkOutcome.uncertain:ReviewedHostelMarkOutcome.notSent;
    }
  }

  Future<ReviewedHostelMarkOutcome> checkReviewedHostelMark(
    SchoolMembership school,ReviewedHostelMark review,{required CancelToken cancel}
  )async{
    if(!review._sent || review._resolved)return ReviewedHostelMarkOutcome.notSent;
    try{
      await _withStaffFollowupTransport(cancel,(request)=>_verifyRecordedHostelMark(school,review,request));
      review._resolved=true;
      return ReviewedHostelMarkOutcome.observed;
    }catch(_){
      return ReviewedHostelMarkOutcome.uncertain;
    }
  }
}
