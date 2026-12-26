part of 'school_directory.dart';

class PlacementProvenance {
  const PlacementProvenance._(
    this.schoolToday,
    this.timezone,
    this.academicYearStart,
    this.academicYearEnd,
    this.placementTimestamp,
    this.outgoingPromotionTimestamp,
  );

  final DateTime schoolToday;
  final String timezone;
  final DateTime academicYearStart;
  final DateTime academicYearEnd;
  final String placementTimestamp;
  final String? outgoingPromotionTimestamp;

  static PlacementProvenance _parse(StudentPlacement selected, Object? raw) =>
      _parseForDates(selected.startsOn, selected.endsOn, raw);

  static PlacementProvenance _parseForDates(
    DateTime selectedStart,
    DateTime selectedEnd,
    Object? raw,
  ) {
    if (raw is! Map<String, Object?> ||
        raw.length != 6 ||
        !raw.containsKey('outgoingPromotionRecordedAt')) {
      throw _invalid;
    }
    final starts = _date(raw, 'academicYearStartsOn');
    final ends = _date(raw, 'academicYearEndsOn');
    if (starts != selectedStart || ends != selectedEnd) {
      throw _invalid;
    }

    String validatedTimestamp(String key) {
      _directoryInstant(raw, key);
      // Retain the wire text, including original supplied fractional
      // precision and numeric offset. Never use device or current school
      // time-zone rules to display an old instant.
      return _field(raw, key, 48);
    }

    return PlacementProvenance._(
      _date(raw, 'schoolToday'),
      _lessonPlanZone(raw, 'timezone'),
      starts,
      ends,
      validatedTimestamp('placementRecordedAt'),
      raw['outgoingPromotionRecordedAt'] == null
          ? null
          : validatedTimestamp('outgoingPromotionRecordedAt'),
    );
  }
}

extension PlacementProvenanceDirectory on SchoolDirectory {
  Future<PlacementProvenance> readPlacementProvenance(
    SchoolMembership school,
    StudentPlacementLink student,
    StudentPlacement selected, {
    CancelToken? cancel,
  }) async {
    bool hasExactScope() =>
        identical(selected._student, student) &&
        school.canReadPlacementProvenance &&
        student._scope == _placementScope(school);

    Future<void> reprove() async {
      if (!hasExactScope()) throw _forbidden;
      final member = (await memberships(
        cancel: cancel,
      )).where((entry) => entry.id == school.id).firstOrNull;
      if (!hasExactScope() || member?.canReadPlacementProvenance != true) {
        throw _forbidden;
      }
    }

    await reprove();
    final projection = await _read(
      '/api/v1/schools/${school.id}/academic-years/${selected._yearId}'
      '/classes/${selected._classId}/students/${student._studentId}'
      '/placement-provenance',
      cancel: cancel,
      retryUnauthorized: false,
      parse: (data) => PlacementProvenance._parse(selected, data),
    );
    await reprove();
    return projection;
  }
}


/// One selected pair, never inferred from the order of placement history.
class KnownPlacementPromotionLink {
  const KnownPlacementPromotionLink._(this.recordedAt);
  final String? recordedAt;
}

extension KnownPlacementPromotionLinkDirectory on SchoolDirectory {
  Future<KnownPlacementPromotionLink> readKnownPlacementPromotionLink(
    SchoolMembership school, StudentPlacementLink student,
    StudentPlacement source, StudentPlacement target, AccessLease lease, {
    required CancelToken cancel,
  }) async {
    bool scope() => !cancel.isCancelled && !_session.protectedReadsSuspended &&
      _session.isCurrentBearer(lease) && school.canReadPlacementProvenance &&
      identical(source._student,student) && identical(target._student,student) &&
      student._scope==_placementScope(school) && source._yearId!=target._yearId;
    if (!scope()) throw _forbidden;
    final request=CancelToken();
    CancelToken? forward=request;
    unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
    void Function()? cleanup;
    void current(){
      if(request.isCancelled||!scope())throw _forbidden;
    }
    Future<String> read(String path,int bound) async {
      ResponseBody? remaining;
      try{
        current();
        final reply=await _dio.get<ResponseBody>(path,cancelToken:request,
          options:Options(responseType:ResponseType.stream,followRedirects:false,
            receiveDataWhenStatusError:false,validateStatus:(status)=>status==200,
            headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
        remaining=reply.data;current();
        final envelope=_classCreationEnvelope(reply.headers,bound),body=remaining;
        if(reply.statusCode!=200||body==null)throw _invalid;
        remaining=null;
        final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:current,
          abort:request.cancel,cancellation:request.whenCancel);
        if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
        current();return raw;
      }on DioException catch(error){
        if(!scope())throw _forbidden;
        throw switch(error.response?.statusCode){
          401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
        };
      }on FormatException{throw _invalid;}
      finally{
        if(remaining case final body?){
          if(!request.isCancelled)request.cancel();
          unawaited(_detachClassNoticeCreationBody(body));
        }
      }
    }
    Future<void> member()async{
      final wire=_StaffCategoryWire(await read('/api/v1/me/schools',1024*1024));
      final rows=<SchoolMembership>[];
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=400)throw _invalid;
          rows.add(SchoolMembership.fromJson(wire._object(4,(key)=>switch(key){
            'id'||'slug'||'displayName'=>wire._string(),
            'permissions'=>(() {
              final permissions=<String>{};wire._require(0x5b);
              if(!wire._take(0x5d)){
                do{if(permissions.length>=512||!permissions.add(wire._string()))throw _invalid;}
                while(wire._take(0x2c));
                wire._require(0x5d);
              }
              return permissions.toList();
            })(),_=>throw _invalid,
          })));
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      wire._end();
      final exact=rows.where((row)=>row.id==school.id);
      if(rows.map((row)=>_comparisonId(row.id)).toSet().length!=rows.length||
        exact.length!=1||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName||!exact.single.canReadPlacementProvenance){
        throw _forbidden;
      }
      current();
    }
    Future<KnownPlacementPromotionLink> fetch()async{
      await member();
      final raw=await read('/api/v1/schools/${school.id}/academic-years/${source._yearId}'
        '/classes/${source._classId}/students/${student._studentId}/placement-provenance'
        '/promotion-link/${target._yearId}/${target._classId}',512);
      // Native has a closed one-field object, with exactly a nullable ISO timestamp.
      // Reject extra/duplicate keys and noncanonical key spellings before decoding.
      final match=RegExp(r'^\s*\{\s*"promotionRecordedAt"\s*:\s*(null|"[0-9T:Z+.\-]+")\s*\}\s*$').firstMatch(raw);
      if(match==null||match.group(0)!=raw)throw _invalid;
      final fields=jsonDecode(raw) as Map<String,Object?>;
      String? timestamp;
      if(fields['promotionRecordedAt']!=null){
        _directoryInstant(fields,'promotionRecordedAt');
        timestamp=_field(fields,'promotionRecordedAt',48);
      }
      await member();current();
      return KnownPlacementPromotionLink._(timestamp);
    }
    try{
      cleanup=_session.registerAccessCleanup(lease,request.cancel);
      return await Future.any<KnownPlacementPromotionLink>([
        fetch(),request.whenCancel.then<KnownPlacementPromotionLink>((_)=>throw _unavailable),
      ]).timeout(const Duration(seconds:30),onTimeout:(){request.cancel();throw _unavailable;});
    }finally{forward=null;cleanup?.call();}
  }
}
