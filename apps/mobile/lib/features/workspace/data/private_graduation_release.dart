part of 'school_directory.dart';

extension PrivateGraduationReleaseGrant on SchoolMembership {
  bool get canReviewPrivateGraduationRelease =>
      canReadKnownStudentGraduation && permissions.contains('graduation.release');
}

/// Shared terminal-action fence: one attempted release OR cancellation for
/// the same record in this authenticated generation, even across relock.
final class _GraduationSettlementFence {
  _GraduationSettlementFence(this.generation)
      : salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final int generation;
  final (int,int) salt;
  final attempted=<int>{};
  int key(String school,String student,String record)=>Object.hash(salt,school,student,record);
}
final _graduationSettlementFences=Expando<_GraduationSettlementFence>();

extension _GraduationTerminalFenceDirectory on SchoolDirectory {
  _GraduationSettlementFence _graduationSettlementFence(){
    var ledger=_graduationSettlementFences[this];
    if(ledger==null || ledger.generation!=_session.generation){
      ledger=_GraduationSettlementFence(_session.generation);
      _graduationSettlementFences[this]=ledger;
    }
    return ledger;
  }
  bool _claimGraduationSettlement(SchoolMembership school,StudentPlacementLink student,
      StudentGraduationRecord record){
    final ledger=_graduationSettlementFence();
    return ledger.attempted.add(ledger.key(school.id,student._studentId,record._recordId));
  }
  bool _graduationSettlementAttempted(SchoolMembership school,StudentPlacementLink student,
      StudentGraduationRecord record){
    final ledger=_graduationSettlementFence();
    return ledger.attempted.contains(ledger.key(school.id,student._studentId,record._recordId));
  }
}

typedef _GraduationReleaseClock=({DateTime day,String timezone});
enum PrivateGraduationReleaseOutcome { notSent, uncertain, released, observed }

final class PrivateGraduationReleaseReview {
  PrivateGraduationReleaseReview._(this._student,this._record,this._clock);
  final StudentPlacementLink _student;
  final StudentGraduationRecord _record;
  final _GraduationReleaseClock _clock;
  bool _started=false,_sent=false,_resolved=false;
  String get learnerName=>_student.displayName;
  String get learnerNumber=>_student.studentNumber;
  String get academicYearLabel=>_record.academicYearLabel;
  String get classLabel=>_record.classLabel;
  String get section=>_record.section;
  DateTime get draftedOn=>_record.draftedOn;
  DateTime get schoolDay=>_clock.day;
  String get timezone=>_clock.timezone;
}

extension PrivateGraduationReleaseDirectory on SchoolDirectory {
  void _requireGraduationRelease(
    SchoolMembership school,StudentPlacementLink student,CancelToken cancel,
  ){
    if(cancel.isCancelled)throw _unavailable;
    if(!school.canReviewPrivateGraduationRelease ||
        student._scope!=_placementScope(school) ||
        _session.phase!=SessionPhase.signedIn || _session.protectedReadsSuspended){
      throw _forbidden;
    }
  }

  Future<DateTime> _proveGraduationRelease(
    SchoolMembership school,StudentPlacementLink student,CancelToken request,
  )async{
    _requireGraduationRelease(school,student,request);
    final members=await _readMemberships(cancel:request,retryUnauthorized:false,
        requireCompleteResponse:true,exactPrivateJson:true);
    _requireGraduationRelease(school,student,request);
    final exact=members.where((row)=>row.id==school.id);
    if(exact.length!=1 || !exact.single.canReviewPrivateGraduationRelease)throw _forbidden;
    final day=await _read<DateTime>('/api/v1/schools/${school.id}/graduation/capabilities',
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:1024,
      parse:(raw){
        final wire=_graduationDraftWire(raw);
        final row=wire._object(4,(key)=>switch(key){
          'canRead'||'canDraft'||'canRelease'=>wire._boolean(),
          'schoolToday'=>wire._string(),_=>throw _invalid,
        });
        wire._end();
        if(row['canRead']!=true || row['canRelease']!=true)throw _forbidden;
        return _date(row,'schoolToday');
      },
    );
    _requireGraduationRelease(school,student,request);
    return day;
  }

  String _releaseRecordPath(SchoolMembership school,StudentPlacementLink student)=>
      '/api/v1/schools/${school.id}/students/${student._studentId}/graduation';

  Future<StudentGraduationRecord> _readGraduationReleaseRecord(
    SchoolMembership school,StudentPlacementLink student,StudentGraduationRecord expected,
    CancelToken request,{required bool exact}
  )=>_read(
    _releaseRecordPath(school,student)+(exact?'/${expected._recordId}':''),
    cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
    requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:4096,
    parse:(raw){
      final wire=_graduationDraftWire(raw);
      final row=wire._object(10,(key)=>switch(key){
        'id'||'academicYearId'||'classId'||'academicYearLabel'||'classLabel'||
        'section'||'draftedOn'||'state'=>wire._string(),
        'releasedOn'=>wire._staffClaimOptionalString(),
        'revision'=>wire._revision(),_=>throw _invalid,
      });
      wire._end();
      if(identical(row['releasedOn'],_staffClaimNull))row['releasedOn']=null;
      final record=StudentGraduationRecord._parse(row,selectedStudent:student);
      if(record._recordId!=expected._recordId || record._year!=expected._year ||
          record._course!=expected._course || record.academicYearLabel!=expected.academicYearLabel ||
          record.classLabel!=expected.classLabel || record.section!=expected.section ||
          record.draftedOn!=expected.draftedOn) {
        throw _invalid;
      }
      return record;
    },
  );

  Future<_GraduationReleaseClock> _freshGraduationRelease(
    SchoolMembership school,StudentPlacementLink student,StudentGraduationRecord expected,
    CancelToken request,
  )async{
    if(!identical(expected._selectedStudent,student) || expected.released)throw _forbidden;
    final before=await _proveGraduationRelease(school,student,request);
    final current=await _readGraduationReleaseRecord(school,student,expected,request,exact:false);
    final detail=await _readGraduationReleaseRecord(school,student,expected,request,exact:true);
    if(current.released || detail.released)throw _forbidden;
    final clock=await _read<_GraduationReleaseClock>(
      '${_releaseRecordPath(school,student)}/${expected._recordId}/actions',
      cancel:request,retryUnauthorized:false,requireCompleteResponse:true,
      requirePrivateNoStore:true,requireExactUtf8JsonMediaType:true,rawJsonByteLimit:1024,
      parse:(raw){
        final wire=_graduationDraftWire(raw);
        final row=wire._object(4,(key)=>switch(key){
          'canCancel'||'canRelease'=>wire._boolean(),
          'schoolToday'||'timezone'=>wire._staffClaimOptionalString(),
          _=>throw _invalid,
        });
        wire._end();
        if(row['canRelease']!=true)throw _forbidden;
        final day=_date(row,'schoolToday');
        if(day.isBefore(expected.draftedOn))throw _invalid;
        return (day:day,timezone:_staffTimeZone(row));
      },
    );
    final after=await _proveGraduationRelease(school,student,request);
    if(before!=clock.day || after!=clock.day)throw _invalid;
    return clock;
  }

  Future<PrivateGraduationReleaseReview> reviewPrivateGraduationRelease(
    SchoolMembership school,StudentPlacementLink student,StudentGraduationRecord record,
    {required CancelToken cancel}
  )=>_withStaffFollowupTransport(cancel,(request)async{
    _requireGraduationRelease(school,student,request);
    if(_graduationSettlementAttempted(school,student,record))throw _forbidden;
    final clock=await _freshGraduationRelease(school,student,record,request);
    if(_graduationSettlementAttempted(school,student,record))throw _forbidden;
    return PrivateGraduationReleaseReview._(student,record,clock);
  });

  Future<void> _observeGraduationRelease(
    SchoolMembership school,PrivateGraduationReleaseReview review,CancelToken request,
  )async{
    final student=review._student,record=review._record;
    await _proveGraduationRelease(school,student,request);
    final detail=await _readGraduationReleaseRecord(school,student,record,request,exact:true);
    if(detail.releasedOn!=review.schoolDay)throw _invalid;
    await _proveGraduationRelease(school,student,request);
  }

  Future<PrivateGraduationReleaseOutcome> releaseReviewedPrivateGraduation(
    SchoolMembership school,PrivateGraduationReleaseReview review,
    {required CancelToken cancel}
  )async{
    if(review._started)return PrivateGraduationReleaseOutcome.notSent;
    review._started=true;
    final student=review._student,record=review._record;
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        _requireGraduationRelease(school,student,request);
        if(_graduationSettlementAttempted(school,student,record))return PrivateGraduationReleaseOutcome.notSent;
        final fresh=await _freshGraduationRelease(school,student,record,request);
        if(fresh!=review._clock)return PrivateGraduationReleaseOutcome.notSent;
        final lease=await _session.access();
        void live(){
          _requireGraduationRelease(school,student,request);
          if(cancel.isCancelled || !_session.isCurrent(lease))throw _signedOut;
        }
        live();
        if(!_claimGraduationSettlement(school,student,record))return PrivateGraduationReleaseOutcome.notSent;
        review._sent=true;
        final reply=await _dio.post<ResponseBody>(
          '${_releaseRecordPath(school,student)}/${record._recordId}/release',
          data:{'expectedRevision':1,'expectedSchoolDay':_schoolDatePath(review.schoolDay),
            'expectedTimezone':review.timezone},
          cancelToken:request,
          options:Options(followRedirects:false,responseType:ResponseType.stream,
              receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
              contentType:Headers.jsonContentType,headers:{'Authorization':'Bearer ${lease.token}',
                'Accept':'application/json','Cache-Control':'no-store'}),
        );
        live();
        final body=reply.data;
        if(reply.statusCode!=200 || body==null || !_staffFollowupPrivateReceipt(reply.headers)){
          request.cancel();throw _invalid;
        }
        final raw=await readBoundedUtf8Body(body.stream,maxBytes:1024,ensureCurrent:live,abort:request.cancel);
        final length=reply.headers.value('content-length');
        if(length!=null && reply.headers.value('content-encoding')==null &&
            int.tryParse(length)!=utf8.encode(raw).length){
          throw _invalid;
        }
        final wire=_graduationDraftWire(raw);
        final row=wire._object(3,(key)=>switch(key){
          'id'||'state'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
        });
        wire._end();
        if(_id(row)!=record._recordId || row['state']!='RELEASED' || row['revision']!=2){
          throw _invalid;
        }
        await _observeGraduationRelease(school,review,request);
        live();review._resolved=true;
        return PrivateGraduationReleaseOutcome.released;
      });
    }catch(_){
      return review._sent?PrivateGraduationReleaseOutcome.uncertain:PrivateGraduationReleaseOutcome.notSent;
    }
  }

  Future<PrivateGraduationReleaseOutcome> checkReviewedPrivateGraduationRelease(
    SchoolMembership school,PrivateGraduationReleaseReview review,{required CancelToken cancel}
  )async{
    if(!review._sent || review._resolved)return PrivateGraduationReleaseOutcome.notSent;
    try{
      await _withStaffFollowupTransport(cancel,(request)=>_observeGraduationRelease(school,review,request));
      review._resolved=true;
      return PrivateGraduationReleaseOutcome.observed;
    }catch(_){
      return PrivateGraduationReleaseOutcome.uncertain;
    }
  }
}
