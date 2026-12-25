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
typedef SchoolSetupReviewSnapshot=({
  SetupReviewEvidence<List<AcademicYear>> years,
  SetupReviewEvidence<SetupBrandReview> brand,
  SetupReviewEvidence<SetupHomepageReview> homepage,
  SetupReviewEvidence<SetupCampusReview> campus,
  SetupReviewEvidence<List<SchoolModuleSetting>> modules,
});
typedef SetupYearReview=({
  SetupReviewEvidence<int> terms,SetupReviewEvidence<int> classes,SetupReviewEvidence<int> subjects,
});
enum SchoolSetupDestination { academics, branding, homepage, campus, campusCreate, modules }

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
      campus:retain(campus,{'campuses.directory.read'}),modules:retain(modules,{'schools.modules.manage'}));
  }
  Future<SetupYearReview> readSchoolSetupYear(SchoolMembership school,AccessLease lease,AcademicYear year,
      {required CancelToken cancel})async{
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
    final current=await _setupMember(school,lease,cancel);
    if(!_setupSharedGrant(school,current,grant))throw _forbidden;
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
  };
  bool canOpenSchoolSetupDestination(SchoolMembership school,SchoolSetupDestination destination)=>
    school.canOpenSchoolSetupReview&&_setupGrant(school,_setupDestinationGrants(destination));
  Future<void> verifySchoolSetupDestination(SchoolMembership school,AccessLease lease,SchoolSetupDestination destination,
      {required CancelToken cancel})async{
    final grants=_setupDestinationGrants(destination);
    if(!_setupGrant(school,grants)||!_setupSharedGrant(school,await _setupMember(school,lease,cancel),grants))throw _forbidden;
    _setupCurrent(school,lease,cancel);
  }
}
