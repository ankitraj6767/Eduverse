part of 'school_directory.dart';

typedef FeeDraftCurrency = FeeCurrency;
typedef FeeDraftInstallment = ({String label,String dueOn,int amountMinor});
enum FeeDraftCreationOutcome {notSent,uncertain,recorded,observed}

/// Parses a user-entered amount using the selected server currency precision.
/// This is integer conversion only; no rounding, exponent or inferred currency.
int? parseFeeDraftAmountMinor(FeeCurrency currency,String raw){
  final clean=raw.trim();
  if(clean.length>24)return null;
  final match=RegExp(r'^[0-9]+(?:\.[0-9]+)?$').firstMatch(clean);
  if(match==null||match.end!=clean.length)return null;
  final parts=clean.split('.'),decimal=parts.length==2?parts[1]:'';
  if(decimal.length>currency.minorDigits)return null;
  final scale=BigInt.from(10).pow(currency.minorDigits);
  final whole=BigInt.parse(parts[0])*scale;
  final padded=decimal.padRight(currency.minorDigits,'0');
  final fraction=padded.isEmpty?BigInt.zero:BigInt.parse(padded);
  final total=whole+fraction;
  return total>BigInt.zero&&total<=BigInt.from(10000000000)?total.toInt():null;
}

final class ReviewedFeeDraftProposal{
  ReviewedFeeDraftProposal._(this.year,this.selectedClass,this.currency,this.label,this.lines);
  final AcademicYear year;
  final AcademicClass? selectedClass;
  final FeeCurrency currency;
  final String label;
  final List<FeeDraftInstallment> lines;
  String get formattedTotal=>currency.formatMinor(lines.fold<int>(0,(sum,line)=>sum+line.amountMinor));

  static ReviewedFeeDraftProposal? prepare({
    required AcademicYear year,
    required AcademicClass? selectedClass,
    required FeeCurrency currency,
    required String label,
    required List<FeeDraftInstallment> lines,
  }){
    final canonical=_classCreationCanonical(label,100);
    if(canonical==null||canonical.trim().isEmpty||lines.isEmpty||lines.length>20||
        (selectedClass!=null&&!identical(selectedClass._selectedYear,year))){return null;}
    final result=<FeeDraftInstallment>[];
    for(final line in lines){
      final text=_classCreationCanonical(line.label,100);
      if(text==null||text.trim().isEmpty||line.amountMinor<1||line.amountMinor>10000000000)return null;
      final DateTime due;
      try{due=_date({'dueOn':line.dueOn},'dueOn');}catch(_){return null;}
      if(due.isBefore(year.startsOn)||due.isAfter(year.endsOn))return null;
      result.add((label:text,dueOn:line.dueOn,amountMinor:line.amountMinor));
    }
    return ReviewedFeeDraftProposal._(year,selectedClass,currency,canonical,List.unmodifiable(result));
  }
}

final class ReviewedFeeDraftCreation{
  ReviewedFeeDraftCreation._(this._directory,this._school,this._lease,this._proposal);
  final SchoolDirectory _directory;
  final SchoolMembership _school;
  final AccessLease _lease;
  ReviewedFeeDraftProposal? _proposal;
  String? _recordedId;
  bool _attempted=false,_busy=false,_contradiction=false,_finished=false;
  void Function()? _unregister;
  ReviewedFeeDraftProposal? get proposal=>_proposal;
  bool get mayCheck=>_proposal!=null&&_recordedId!=null&&_attempted&&!_busy&&!_contradiction&&!_finished;
  void forget(){
    _unregister?.call();_unregister=null;_proposal=null;_recordedId=null;
  }
}
final class _FeeDraftCreationFence{
  _FeeDraftCreationFence(this.generation);
  final int generation;
  final salt=(Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final attempted=<int>{};
  // The native unique key is school + year + normalized label, not class.
  int key(SchoolMembership s,ReviewedFeeDraftProposal p)=>Object.hash(salt,s.id,p.year.id,p.label);
  bool available(int key)=>attempted.length<2048&&!attempted.contains(key);
  bool claim(int key)=>available(key)&&attempted.add(key);
}
final _feeDraftCreationFences=Expando<_FeeDraftCreationFence>();
const _feeDraftReceiptBound=32768;
bool _feeDraftUuid(String id)=>RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').stringMatch(id)==id;

FeePlanDetails _feeDraftPrivateWire(String raw,_FeesScope scope){
  final wire=_StaffCategoryWire(raw),nullClass=Object();
  final json=wire._object(3,(name)=>switch(name){
    'plan'=>wire._object(8,(key)=>switch(key){
      'id'||'yearId'||'label'||'currency'=>wire._string(),
      'classId'=>(() {
        wire._space();
        if(wire._wire.startsWith('null',wire._at)){wire._at+=4;return nullClass;}
        return wire._string();
      })(),
      'published'=>wire._boolean(),
      'revision'||'currencyMinorDigits'=>wire._revision(),
      _=>throw _invalid,
    }),
    'lines'=>(() {
      wire._require(0x5b);
      final rows=<Map<String,Object?>>[];
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=20)throw _invalid;
          rows.add(wire._object(3,(key)=>switch(key){
            'label'||'dueOn'=>wire._string(),
            'amountMinor'=>wire._revision(),
            _=>throw _invalid,
          }));
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      return rows;
    })(),
    'totalMinor'=>wire._revision(),
    _=>throw _invalid,
  });
  wire._end();
  final summary=json['plan']! as Map<String,Object?>;
  if(identical(summary['classId'],nullClass))summary['classId']=null;
  return _parseFeePlanDetail(FeePlanSummary._parse(scope,summary).link,json);
}

bool _matchesFeeDraft(ReviewedFeeDraftProposal p,FeePlanDetails detail){
  final plan=detail.plan,link=plan.link;
  if(!_feeDraftUuid(link._id)||link._year!=p.year.id||link._classId!=p.selectedClass?.id||
      link._currency.code!=p.currency.code||link._currency.minorDigits!=p.currency.minorDigits||
      plan.label!=p.label||plan.published||link._revision!=0||detail.lines.length!=p.lines.length){return false;}
  var total=0;
  for(var i=0;i<p.lines.length;i++){
    final expected=p.lines[i],actual=detail.lines[i];
    if(actual.label!=expected.label||actual._amountMinor!=expected.amountMinor||
        actual.dueOn!=_date({'dueOn':expected.dueOn},'dueOn')){return false;}
    total+=expected.amountMinor;
  }
  return detail._totalMinor==total;
}

extension ReviewedFeeDraftCreationDirectory on SchoolDirectory{
  bool canReviewFeeDraftCreation(SchoolMembership school)=>
    school.canReadAcademics&&school.permissions.contains('fees.manage')&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool _feeDraftSelected(SchoolMembership school,ReviewedFeeDraftProposal p)=>
    p.year._schoolId==school.id&&p.year._discoveryScope==_academicDiscoveryScope(school)&&
    (p.selectedClass==null||(_matchesClass(school,p.year,p.selectedClass!)&&identical(p.selectedClass!._selectedYear,p.year)));
  bool _feeDraftCurrent(SchoolMembership school,ReviewedFeeDraftCreation review)=>
    identical(review._directory,this)&&identical(review._school,school)&&
    review._proposal!=null&&canReviewFeeDraftCreation(school)&&
    _feeDraftSelected(school,review._proposal!)&&_session.isCurrentBearer(review._lease);
  _FeeDraftCreationFence _feeDraftCreationFence(){
    var fence=_feeDraftCreationFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_FeeDraftCreationFence(_session.generation);_feeDraftCreationFences[this]=fence;
    }
    return fence;
  }
  Future<AccessLease> _feeDraftAccess()async{
    try{return await _session.access();}
    on NoWorkspaceSession{throw _signedOut;}
  }
  Future<({List<AcademicYear> years,List<FeeCurrency> currencies})> feeDraftCreationOptions(
      SchoolMembership school,AccessLease lease,{required CancelToken cancel})async{
    final reader=_FeeDraftCreationReader(this,school,lease,cancel);
    await reader.prove();
    final years=await reader.years(),currencies=await reader.currencies();
    await reader.prove();reader.current();
    return (years:years,currencies:currencies);
  }
  Future<List<AcademicClass>> feeDraftCreationClasses(SchoolMembership school,AccessLease lease,
      AcademicYear year,{required CancelToken cancel})async{
    final reader=_FeeDraftCreationReader(this,school,lease,cancel);
    await reader.prove();
    if(year._schoolId!=school.id||year._discoveryScope!=_academicDiscoveryScope(school)){
      throw _forbidden;
    }
    await reader.proveYear(year);
    final rows=await reader.classes(year);
    await reader.prove();reader.current();
    return rows;
  }
  Future<List<FeeCurrency>> feeDraftCreationCurrencies(SchoolMembership school,{required CancelToken cancel})async{
    if(!canReviewFeeDraftCreation(school))throw _forbidden;
    final lease=await _feeDraftAccess();
    final reader=_FeeDraftCreationReader(this,school,lease,cancel);
    await reader.prove();
    final rows=await reader.currencies();
    await reader.prove();reader.current();
    return rows;
  }
  Future<ReviewedFeeDraftCreation> reviewFeeDraftCreation(SchoolMembership school,ReviewedFeeDraftProposal proposal,
      {required CancelToken cancel})async{
    if(!canReviewFeeDraftCreation(school)||!_feeDraftSelected(school,proposal))throw _forbidden;
    final lease=await _feeDraftAccess(),fence=_feeDraftCreationFence(),key=fence.key(school,proposal);
    if(!fence.available(key))throw _forbidden;
    final reader=_FeeDraftCreationReader(this,school,lease,cancel);
    await reader.proveSelection(proposal);
    final review=ReviewedFeeDraftCreation._(this,school,lease,proposal);
    try{
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      if(cancel.isCancelled||!_feeDraftCurrent(school,review)||!identical(fence,_feeDraftCreationFence())||!fence.available(key)){
        review.forget();throw _forbidden;
      }
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool canConfirmFeeDraftCreation(SchoolMembership school,ReviewedFeeDraftCreation review){
    final p=review._proposal,fence=_feeDraftCreationFence();
    return p!=null&&!review._attempted&&!review._busy&&!review._finished&&
      _feeDraftCurrent(school,review)&&fence.available(fence.key(school,p));
  }
  Future<FeeDraftCreationOutcome> confirmFeeDraftCreation(SchoolMembership school,ReviewedFeeDraftCreation review,
      {required bool confirmed,required CancelToken cancel})async{
    final p=review._proposal;
    if(!confirmed||p==null||!canConfirmFeeDraftCreation(school,review))return FeeDraftCreationOutcome.notSent;
    final fence=_feeDraftCreationFence(),key=fence.key(school,p);
    var sent=false;
    review._busy=true;
    try{
      final reader=_FeeDraftCreationReader(this,school,review._lease,cancel);
      void live(){
        reader.current();
        if(!_feeDraftCurrent(school,review)||!identical(p,review._proposal)||!identical(fence,_feeDraftCreationFence()))throw _forbidden;
      }
      await reader.proveSelection(p);live();
      final raw=await reader.read(reader.feeBase,_feeDraftReceiptBound,data:{
        'yearId':p.year.id,'classId':p.selectedClass?.id,'label':p.label,'currency':p.currency.code,
        'lines':[for(final row in p.lines){'label':row.label,'dueOn':row.dueOn,'amountMinor':row.amountMinor}],
      },beforeSend:(){
        live();
        if(review._attempted||!fence.claim(key))throw _forbidden;
        review._attempted=true;sent=true;
      });
      live();
      final receipt=_feeDraftPrivateWire(raw,_feeScope(school));
      if(!_matchesFeeDraft(p,receipt)){review._contradiction=true;throw _invalid;}
      await reader.prove();live();
      review._recordedId=receipt.plan.link._id;
      await reader.observe(review,p);live();
      review._finished=true;return FeeDraftCreationOutcome.recorded;
    }catch(_){return sent?FeeDraftCreationOutcome.uncertain:FeeDraftCreationOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<FeeDraftCreationOutcome> checkFeeDraftCreation(SchoolMembership school,ReviewedFeeDraftCreation review,
      {required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!review.mayCheck||!_feeDraftCurrent(school,review))return FeeDraftCreationOutcome.uncertain;
    review._busy=true;
    try{
      final reader=_FeeDraftCreationReader(this,school,review._lease,cancel);
      await reader.observe(review,p);reader.current();
      if(!_feeDraftCurrent(school,review)||!identical(p,review._proposal)||review._contradiction)throw _forbidden;
      review._finished=true;return FeeDraftCreationOutcome.observed;
    }catch(_){return FeeDraftCreationOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

final class _FeeDraftCreationReader{
  _FeeDraftCreationReader(this.directory,this.school,this.lease,this.cancel);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final AccessLease lease;
  final CancelToken cancel;
  String get schoolBase=>'/api/v1/schools/${_comparisonId(school.id)}';
  String get feeBase=>'$schoolBase/fee-plans';
  void current(){
    if(cancel.isCancelled||!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!directory.canReviewFeeDraftCreation(school))throw _forbidden;
  }
  Future<void> prove()async{
    current();
    final members=await directory._readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    current();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||
        exact.length!=1||!exact.single.canReadAcademics||!exact.single.permissions.contains('fees.manage')||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName){throw _forbidden;}
  }
  Future<List<FeeCurrency>> currencies()async{
    final wire=_StaffCategoryWire(await read('$feeBase/currencies',65536));
    final rows=<FeeCurrency>[];
    wire._require(0x5b);
    if(!wire._take(0x5d)){
      do{
        if(rows.length>=400)throw _invalid;
        final row=wire._object(2,(key)=>switch(key){
          'code'=>wire._string(),'currencyMinorDigits'=>wire._revision(),_=>throw _invalid,
        });
        final currency=FeeCurrency.tryParse(row['code'],row['currencyMinorDigits']);
        if(currency==null||(rows.isNotEmpty&&rows.last.code.compareTo(currency.code)>=0))throw _invalid;
        rows.add(currency);
      }while(wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();current();
    return List.unmodifiable(rows);
  }
  Future<List<AcademicYear>> years()async{
    final scope=directory._academicDiscoveryScope(school);
    return _AcademicCatalogueWire(await read('$schoolBase/academic-years',262144))
      .read(const {'id','label','startsOn','endsOn'},200,(row)=>AcademicYear._parse(scope,school.id,row));
  }
  Future<void> proveYear(AcademicYear year)async{
    final exact=(await years()).where((y)=>y.id==year.id);
    // Positive exact selection only: a missing row in a bounded catalogue is not an absence proof.
    if(exact.length!=1||exact.single.label!=year.label||exact.single.startsOn!=year.startsOn||
        exact.single.endsOn!=year.endsOn){throw _forbidden;}
  }
  Future<List<AcademicClass>> classes(AcademicYear year)async=>
    _AcademicCatalogueWire(await read('$schoolBase/academic-years/${_comparisonId(year.id)}/classes',524288))
      .read(const {'id','yearId','label','section'},400,(row)=>AcademicClass._parse(year,row));
  Future<void> proveSelection(ReviewedFeeDraftProposal p)async{
    await prove();
    if(!directory._feeDraftSelected(school,p))throw _forbidden;
    await proveYear(p.year);
    final selected=p.selectedClass;
    if(selected!=null){
      final matches=(await classes(p.year)).where((c)=>c.id==selected.id);
      if(matches.length!=1||matches.single.label!=selected.label||matches.single.section!=selected.section)throw _forbidden;
    }
    final choices=await currencies();
    if(!choices.any((c)=>c.code==p.currency.code&&c.minorDigits==p.currency.minorDigits))throw _forbidden;
    await prove();current();
    if(!directory._feeDraftSelected(school,p))throw _forbidden;
  }
  Future<String> read(String path,int bound,{Map<String,Object?>? data,void Function()? beforeSend})async{
    ResponseBody? remaining;
    try{
      current();
      final creating=data!=null;
      if(creating){
        if(path!=feeBase||beforeSend==null)throw _invalid;
        beforeSend();
      }
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:cancel,
        options:Options(method:creating?'POST':'GET',contentType:creating?Headers.jsonContentType:null,
          responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==(creating?201:200),
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=reply.data;current();
      final body=remaining,envelope=_assignedCourseDraftEnvelope(reply.headers,bound);
      if(reply.statusCode!=(creating?201:200)||body==null||
          (path.startsWith(feeBase)&&!_feePublicationPrivateReceipt(reply.headers))){throw _invalid;}
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:bound,ensureCurrent:current,abort:cancel.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      current();return raw;
    }on DioException catch(error){
      current();throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      final body=remaining;
      if(body!=null)await body.stream.listen((_){}).cancel();
    }
  }
  Future<void> observe(ReviewedFeeDraftCreation review,ReviewedFeeDraftProposal p)async{
    final id=review._recordedId;
    if(id==null||!_feeDraftUuid(id)||review._contradiction||!identical(review._proposal,p))throw _forbidden;
    await prove();
    final row=_feeDraftPrivateWire(await read('$feeBase/$id',_feeDraftReceiptBound),directory._feeScope(school));
    await prove();current();
    if(review._recordedId!=id||!identical(review._proposal,p))throw _forbidden;
    if(row.plan.link._id!=id||!_matchesFeeDraft(p,row)){
      review._contradiction=true;throw _invalid;
    }
  }
}
