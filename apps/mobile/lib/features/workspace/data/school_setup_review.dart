part of 'school_directory.dart';

const _setupOpenGrants={
  'schools.brand.configure','academics.manage','schools.modules.manage',
  'campuses.directory.manage','website.homepage.draft','website.homepage.publish',
};
extension SchoolSetupReviewGrant on SchoolMembership{
  bool get canOpenSchoolSetupReview=>permissions.any(_setupOpenGrants.contains);
}

enum SetupReviewState { verified, noGrant, denied, unavailable, disabled }
final class SetupReviewEvidence<T>{
  const SetupReviewEvidence(this.state,[this.value]);
  final SetupReviewState state;
  final T? value;
}
typedef SetupBrandReview=({int revision,bool publicEnabled,String color,String timezone,String locale});
typedef SetupHomepageReview=({bool hasDraft,int draftCount,int publishedCount,bool matches});
typedef SetupCampusReview=({bool active,bool more,int returned});
typedef SetupConfigurationCount=({int count,bool more});
typedef SetupProgramsReview=({int revision,int blockCount});
typedef SchoolSetupReviewSnapshot=({
  SetupReviewEvidence<List<AcademicYear>> years,
  SetupReviewEvidence<SetupBrandReview> brand,
  SetupReviewEvidence<SetupHomepageReview> homepage,
  SetupReviewEvidence<SetupCampusReview> campus,
  SetupReviewEvidence<List<SchoolModuleSetting>> modules,
  SetupReviewEvidence<SetupConfigurationCount> fees,
  SetupReviewEvidence<SetupConfigurationCount> grading,
  SetupReviewEvidence<bool> institutionProfile,
  SetupReviewEvidence<SetupProgramsReview> academicPrograms,
});
typedef SetupYearReview=({
  SetupReviewEvidence<int> terms,SetupReviewEvidence<int> classes,SetupReviewEvidence<int> subjects,
});
enum SchoolSetupDestination { academics, branding, homepage, campus, campusCreate, modules, fees, grading, institutionProfile, academicPrograms }

extension SchoolSetupReviewDirectory on SchoolDirectory{
  void _setupCurrent(SchoolMembership school,AccessLease lease,CancelToken cancel){
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!school.canOpenSchoolSetupReview){
      throw _signedOut;
    }
  }
  Future<SchoolMembership> _setupMember(SchoolMembership school,AccessLease lease,CancelToken cancel)async{
    _setupCurrent(school,lease,cancel);
    final rows=await _readMemberships(cancel:cancel,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    _setupCurrent(school,lease,cancel);
    final exact=rows.where((row)=>row.id==school.id);
    if(rows.map((row)=>_comparisonId(row.id)).toSet().length!=rows.length||exact.length!=1||
        exact.single.slug.value!=school.slug.value||exact.single.displayName!=school.displayName||
        !exact.single.permissions.any((grant)=>_setupOpenGrants.contains(grant)&&school.permissions.contains(grant))){
      throw _forbidden;
    }
    return exact.single;
  }
  bool _setupGrant(SchoolMembership school,Set<String> grants)=>school.permissions.any(grants.contains);
  bool _setupSharedGrant(SchoolMembership school,SchoolMembership current,Set<String> grants)=>
    school.permissions.any((grant)=>grants.contains(grant)&&current.permissions.contains(grant));
  Future<SetupReviewEvidence<T>> _setupEvidence<T>(SchoolMembership school,AccessLease lease,CancelToken cancel,
      Set<String> grants,Future<T?> Function() read)async{
    if(!_setupGrant(school,grants))return SetupReviewEvidence(SetupReviewState.noGrant);
    try{
      if(!_setupSharedGrant(school,await _setupMember(school,lease,cancel),grants))throw _forbidden;
      final value=await read();
      if(!_setupSharedGrant(school,await _setupMember(school,lease,cancel),grants))throw _forbidden;
      _setupCurrent(school,lease,cancel);
      return value==null?SetupReviewEvidence(SetupReviewState.disabled):
        SetupReviewEvidence(SetupReviewState.verified,value);
    }on DirectoryFailure catch(error){
      _setupCurrent(school,lease,cancel);
      if(error.kind==DirectoryFailureKind.signInRequired)rethrow;
      return SetupReviewEvidence(error.kind==DirectoryFailureKind.forbidden?SetupReviewState.denied:SetupReviewState.unavailable);
    }catch(_){
      _setupCurrent(school,lease,cancel);
      return SetupReviewEvidence(SetupReviewState.unavailable);
    }
  }
  Future<String> _setupRaw(SchoolMembership school,AccessLease lease,CancelToken cancel,String suffix,int bound,
      {Map<String,Object>? query})async{
    _setupCurrent(school,lease,cancel);
    final raw=await _read<String>('/api/v1/schools/${_comparisonId(school.id)}/$suffix',
      query:query,cancel:cancel,retryUnauthorized:false,requireCompleteResponse:true,requirePrivateNoStore:true,
      requireExactUtf8JsonMediaType:true,rawJsonByteLimit:bound,parse:(value){
        if(value is! String)throw _invalid;
        return value;
      });
    _setupCurrent(school,lease,cancel);
    return raw;
  }
  Future<List<AcademicYear>> _setupYears(SchoolMembership school,AccessLease lease,CancelToken cancel)async{
    final scope=_academicDiscoveryScope(school);
    return _AcademicCatalogueWire(await _setupRaw(school,lease,cancel,'academic-years',262144))
      .read(const {'id','label','startsOn','endsOn'},200,(row)=>AcademicYear._parse(scope,school.id,row));
  }
  Future<SetupConfigurationCount> _setupConfigurationCount(
    SchoolMembership school,AccessLease lease,CancelToken cancel,
    {required bool fees}
  )async{
    final limit=fees?24:25;
    final raw=await _setupRaw(school,lease,cancel,
      fees?'fee-plans':'exam-grading-scales',65536,query:{'limit':limit+1});
    final wire=_StaffCategoryWire(raw),nullClass=Object(),keys=<String>{};
    String? previous;
    var count=0;
    wire._require(0x5b);
    if(!wire._take(0x5d)){
      do{
        if(count>=limit+1)throw _invalid;
        final row=wire._object(fees?8:4,(key)=>switch(key){
          'id'||'label'=>wire._string(),
          'yearId'||'currency' when fees=>wire._string(),
          'classId' when fees=>(() {
            wire._space();
            if(wire._wire.startsWith('null',wire._at)){wire._at+=4;return nullClass;}
            return wire._string();
          })(),
          'published' when fees=>wire._boolean(),
          'revision'||'currencyMinorDigits' when fees=>wire._revision(),
          'key' when !fees=>wire._string(),
          'version' when !fees=>wire._revision(),
          _=>throw _invalid,
        });
        final id=_id(row);
        if(previous!=null&&id.compareTo(previous)<=0)throw _invalid;
        previous=id;
        if(fees){
          if(identical(row['classId'],nullClass)){row['classId']=null;}
          FeePlanSummary._parse(_feeScope(school),row);
        }else{
          _field(row,'label',100);
          final key=_field(row,'key',40),version=row['version'];
          if(_gradeScaleKey.stringMatch(key)!=key||!keys.add(key)||version is! int||version<1){
            throw _invalid;
          }
        }
        count++;
      }while(wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    _setupCurrent(school,lease,cancel);
    return (count:count>limit?limit:count,more:count>limit);
  }
  Future<SetupReviewEvidence<SetupConfigurationCount>> _setupConfiguration(
    SchoolMembership school,AccessLease lease,CancelToken cancel,
    SetupReviewEvidence<List<SchoolModuleSetting>> modules,{required bool fees}
  )async{
    final module=fees?'fees':'exams',grant=fees?'fees.manage':'exams.manage';
    final disabled=modules.state==SetupReviewState.verified&&
      (modules.value?.any((row)=>row.key==module&&!row.enabled)??false);
    if(disabled){
      // A disabled claim requires the exact module-management grant and a
      // fresh explicit false setting. Never turn a changed setting into a
      // list read or infer disablement from a denied configuration endpoint.
      return _setupEvidence<SetupConfigurationCount>(school,lease,cancel,{'schools.modules.manage'},()async{
        final current=_readSchoolModuleSettings(await _setupRaw(school,lease,cancel,'modules',16384));
        if(!current.any((row)=>row.key==module&&!row.enabled))throw _unavailable;
        return null;
      });
    }
    return _setupEvidence(school,lease,cancel,{grant},()=>
      _setupConfigurationCount(school,lease,cancel,fees:fees));
  }
  Future<bool> _setupInstitutionProfile(
    SchoolMembership school,AccessLease lease,CancelToken cancel
  )async{
    // This exact native GET is independently module- and grant-gated.
    // Use a child transport so an invalid profile envelope cannot cancel
    // unrelated setup evidence. Retain only whether a complete pair exists.
    return _withStaffFollowupTransport(cancel,(request)async{
      final state=await _profileWire(school,_profileScope(school),lease,request);
      _setupCurrent(school,lease,cancel);
      return state.pair.category!=null;
    });
  }
  Future<SetupProgramsReview> _setupAcademicPrograms(
    SchoolMembership school,AccessLease lease,CancelToken cancel
  )async{
    // Native exact draft GET proves the independent website module and grant.
    // Keep only saved revision and bounded block count, never the draft text.
    return _withStaffFollowupTransport(cancel,(request)async{
      final draft=_readPrivateProgramsWorkspace(await _setupRaw(school,lease,request,
        'website/pages/academic-programs/draft',32*1024));
      _setupCurrent(school,lease,cancel);
      return (revision:draft.revision,blockCount:draft.blocks.length);
    });
  }
  Future<SchoolSetupReviewSnapshot> readSchoolSetupReview(SchoolMembership school,AccessLease lease,
      {required CancelToken cancel})async{
    await _setupMember(school,lease,cancel);
    final years=await _setupEvidence(school,lease,cancel,{'academics.read'},()=>_setupYears(school,lease,cancel));
    final brand=await _setupEvidence<SetupBrandReview>(school,lease,cancel,{'schools.brand.configure'},()async{
      final wire=_StaffCategoryWire(await _setupRaw(school,lease,cancel,'branding',4096));
      final row=wire._object(7,(key)=>switch(key){
        'slug'||'displayName'||'brandColor'||'timezone'||'locale'=>wire._string(),
        'publicEnabled'=>wire._boolean(),'brandRevision'=>wire._revision(),_=>throw _invalid,
      });
      wire._end();
      final color=_field(row,'brandColor',7);
      if(row['slug']!=school.slug.value||row['displayName']!=school.displayName||
          RegExp(r'^#[0-9A-Fa-f]{6}$').stringMatch(color)!=color){
        throw _invalid;
      }
      return (revision:row['brandRevision'] as int,publicEnabled:row['publicEnabled'] as bool,
        color:color,timezone:_field(row,'timezone',64),locale:_field(row,'locale',35));
    });
    final homepage=await _setupEvidence<SetupHomepageReview>(school,lease,cancel,
      {'website.homepage.draft','website.homepage.publish'},()async{
      final wire=_StaffCategoryWire(await _setupRaw(school,lease,cancel,'website/homepage/capabilities',512));
      final cap=wire._object(1,(key)=>key=='enabled'?wire._boolean():throw _invalid);wire._end();
      if(cap['enabled']!=true)return null;
      final preview=await readPrivateHomepagePreview(school,cancel:cancel);
      _setupCurrent(school,lease,cancel);
      return (hasDraft:preview.draft!=null,draftCount:preview.draft?.length??0,
        publishedCount:preview.published?.length??0,matches:preview.sameStoredSnapshot);
    });
    final campus=await _setupEvidence<SetupCampusReview>(school,lease,cancel,{'campuses.directory.read'},()async{
      final caps=_StaffCategoryWire(await _setupRaw(school,lease,cancel,'campuses/capabilities',512));
      final cap=caps._object(2,(key)=>key=='canRead'||key=='canManage'?caps._boolean():throw _invalid);caps._end();
      if(cap['canRead']!=true)throw _forbidden;
      final wire=_StaffCategoryWire(await _setupRaw(school,lease,cancel,'campuses',32768,query:{'limit':31}));
      final rows=<CampusCatalogueRecord>[],codes=<String>{};
      wire._require(0x5b);
      if(!wire._take(0x5d)){
        do{
          if(rows.length>=31)throw _invalid;
          final row=CampusCatalogueRecord._parse(_campusCatalogueScope(school),wire._object(5,(key)=>switch(key){
            'id'||'code'||'label'||'state'=>wire._string(),'revision'=>wire._revision(),_=>throw _invalid,
          }));
          if(!codes.add(row.code)||(rows.isNotEmpty&&row._key.compareTo(rows.last._key)<=0)){
            throw _invalid;
          }
          rows.add(row);
        }while(wire._take(0x2c));
        wire._require(0x5d);
      }
      wire._end();
      final checked=rows.take(30);
      return (active:checked.any((row)=>!row.retired),more:rows.length>30,returned:checked.length);
    });
    final modules=await _setupEvidence(school,lease,cancel,{'schools.modules.manage'},()async=>
      _readSchoolModuleSettings(await _setupRaw(school,lease,cancel,'modules',16384)));
    final fees=await _setupConfiguration(school,lease,cancel,modules,fees:true);
    final grading=await _setupConfiguration(school,lease,cancel,modules,fees:false);
    final institutionProfile=await _setupEvidence(school,lease,cancel,{'schools.profile.configure'},()=>
      _setupInstitutionProfile(school,lease,cancel));
    final academicPrograms=await _setupEvidence(school,lease,cancel,{'website.pages.draft'},()=>
      _setupAcademicPrograms(school,lease,cancel));
    final current=await _setupMember(school,lease,cancel);
    SetupReviewEvidence<T> retain<T>(SetupReviewEvidence<T> evidence,Set<String> grants){
      if((evidence.state==SetupReviewState.verified||evidence.state==SetupReviewState.disabled)&&
          !_setupSharedGrant(school,current,grants)){
        return SetupReviewEvidence(SetupReviewState.denied);
      }
      return evidence;
    }
    _setupCurrent(school,lease,cancel);
    return (years:retain(years,{'academics.read'}),brand:retain(brand,{'schools.brand.configure'}),
      homepage:retain(homepage,{'website.homepage.draft','website.homepage.publish'}),
      campus:retain(campus,{'campuses.directory.read'}),modules:retain(modules,{'schools.modules.manage'}),
      fees:retain(fees,fees.state==SetupReviewState.disabled?{'schools.modules.manage'}:{'fees.manage'}),
      grading:retain(grading,grading.state==SetupReviewState.disabled?{'schools.modules.manage'}:{'exams.manage'}),
      institutionProfile:retain(institutionProfile,{'schools.profile.configure'}),
      academicPrograms:retain(academicPrograms,{'website.pages.draft'}));
  }
  Future<SetupYearReview> readSchoolSetupYear(SchoolMembership school,AccessLease lease,AcademicYear year,
      {required CancelToken cancel,bool? expectedInstitutionProfile,SetupProgramsReview? expectedAcademicPrograms})async{
    const grant={'academics.read'};
    if(year._schoolId!=school.id||year._discoveryScope!=_academicDiscoveryScope(school))throw _forbidden;
    Future<SetupReviewEvidence<int>> count(String suffix,Set<String> fields,int limit,
        void Function(Map<String,Object?>) validate) => _setupEvidence(school,lease,cancel,grant,()async{
      final rows=await _setupYears(school,lease,cancel);
      final exact=rows.where((row)=>row.id==year.id).singleOrNull;
      if(exact==null||exact.label!=year.label||exact.startsOn!=year.startsOn||exact.endsOn!=year.endsOn)throw _forbidden;
      return _AcademicCatalogueWire(await _setupRaw(school,lease,cancel,
        'academic-years/${_comparisonId(year.id)}/$suffix',524288)).read(fields,limit,(row){
          validate(row);return 1;
        }).length;
    });
    final terms=await count('terms',{'id','label','startsOn','endsOn'},100,(row){
      _field(row,'label',100);
      final start=_date(row,'startsOn'),end=_date(row,'endsOn');
      if(start.isBefore(year.startsOn)||end.isAfter(year.endsOn)||end.isBefore(start))throw _invalid;
    });
    final classes=await count('classes',{'id','yearId','label','section'},400,(row){AcademicClass._parse(year,row);});
    final codes=<String>{};
    final subjects=await count('subjects',{'id','code','label'},400,(row){
      final code=_field(row,'code',24);_field(row,'label',100);
      if(_academicCatalogueSubjectCode.stringMatch(code)!=code||!codes.add(code))throw _invalid;
    });
    if(expectedInstitutionProfile!=null){
      final profile=await _setupEvidence(school,lease,cancel,{'schools.profile.configure'},()=>
        _setupInstitutionProfile(school,lease,cancel));
      if(profile.state!=SetupReviewState.verified||profile.value!=expectedInstitutionProfile){
        throw _forbidden;
      }
    }
    if(expectedAcademicPrograms!=null){
      final programs=await _setupEvidence(school,lease,cancel,{'website.pages.draft'},()=>
        _setupAcademicPrograms(school,lease,cancel));
      if(programs.state!=SetupReviewState.verified||programs.value!=expectedAcademicPrograms){
        throw _forbidden;
      }
    }
    final current=await _setupMember(school,lease,cancel);
    // Selecting a year temporarily leaves all earlier snapshot sections
    // retained by the owner. Do not restore them after another awaited read
    // unless every relevant original exact grant still survives. A new grant
    // cannot substitute for a revoked one or upgrade earlier evidence.
    const snapshotGrants={
      ..._setupOpenGrants,'academics.read','campuses.directory.read',
      'fees.manage','exams.manage','schools.profile.configure','website.pages.draft',
    };
    if(!_setupSharedGrant(school,current,grant)||
        school.permissions.any((g)=>snapshotGrants.contains(g)&&!current.permissions.contains(g))){
      throw _forbidden;
    }
    _setupCurrent(school,lease,cancel);
    return (terms:terms,classes:classes,subjects:subjects);
  }
  Set<String> _setupDestinationGrants(SchoolSetupDestination destination)=>switch(destination){
    SchoolSetupDestination.academics=>{'academics.read'},
    SchoolSetupDestination.branding=>{'schools.brand.configure'},
    SchoolSetupDestination.homepage=>{'website.homepage.draft','website.homepage.publish'},
    SchoolSetupDestination.campus=>{'campuses.directory.read'},
    SchoolSetupDestination.campusCreate=>{'campuses.directory.manage'},
    SchoolSetupDestination.modules=>{'schools.modules.manage'},
    SchoolSetupDestination.fees=>{'fees.manage'},
    SchoolSetupDestination.grading=>{'exams.manage'},
    SchoolSetupDestination.institutionProfile=>{'schools.profile.configure'},
    SchoolSetupDestination.academicPrograms=>{'website.pages.draft'},
  };
  bool canOpenSchoolSetupDestination(SchoolMembership school,SchoolSetupDestination destination)=>
    school.canOpenSchoolSetupReview&&_setupGrant(school,_setupDestinationGrants(destination));
  Future<void> verifySchoolSetupDestination(SchoolMembership school,AccessLease lease,SchoolSetupDestination destination,
      {required CancelToken cancel})async{
    final grants=_setupDestinationGrants(destination);
    if(!_setupGrant(school,grants)||!_setupSharedGrant(school,await _setupMember(school,lease,cancel),grants))throw _forbidden;
    if(destination==SchoolSetupDestination.fees||destination==SchoolSetupDestination.grading){
      final evidence=await _setupEvidence(school,lease,cancel,grants,()=>
        _setupConfigurationCount(school,lease,cancel,fees:destination==SchoolSetupDestination.fees));
      if(evidence.state!=SetupReviewState.verified)throw _forbidden;
    }
    if(destination==SchoolSetupDestination.institutionProfile){
      final evidence=await _setupEvidence(school,lease,cancel,grants,()=>_setupInstitutionProfile(school,lease,cancel));
      if(evidence.state!=SetupReviewState.verified)throw _forbidden;
    }
    if(destination==SchoolSetupDestination.academicPrograms){
      final evidence=await _setupEvidence(school,lease,cancel,grants,()=>_setupAcademicPrograms(school,lease,cancel));
      if(evidence.state!=SetupReviewState.verified)throw _forbidden;
    }
    _setupCurrent(school,lease,cancel);
  }
}
