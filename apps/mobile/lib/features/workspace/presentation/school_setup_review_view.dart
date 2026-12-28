part of 'workspace_screen.dart';

class _SchoolSetupReviewView extends StatefulWidget{
  const _SchoolSetupReviewView({super.key,required this.school,required this.runtime,required this.open});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(SchoolSetupDestination,AcademicYear?) open;
  @override
  State<_SchoolSetupReviewView> createState()=>_SchoolSetupReviewState();
}

class _SchoolSetupReviewState extends State<_SchoolSetupReviewView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _account=_session.generation,_epoch=_session.protectedReadEpoch;
  final _life=CancelToken();
  AccessLease? _lease;
  VoidCallback? _cleanup;
  Timer? _expiry;
  SchoolSetupReviewSnapshot? _snapshot;
  AcademicYear? _year;
  SetupYearReview? _yearReview;
  CancelToken? _pending;
  bool _retired=false,_loading=true,_checkingProgramsDestination=false;

  bool get _scope=>mounted&&!_retired&&!_life.isCancelled&&identical(widget.school,_school)&&
    identical(widget.runtime,_runtime)&&_school.canOpenSchoolSetupReview&&
    _session.generation==_account&&_session.protectedReadEpoch==_epoch&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_pending,request)&&!request.isCancelled;
  void _retire(){
    if(_retired)return;
    _retired=true;_life.cancel();_pending?.cancel();_pending=null;
    _expiry?.cancel();_expiry=null;_cleanup?.call();_cleanup=null;
    _lease=null;_snapshot=null;_year=null;_yearReview=null;
  }
  void _changed(){
    if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);
  }
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_load());
  }
  @override
  void didUpdateWidget(covariant _SchoolSetupReviewView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){_session.removeListener(_changed);_retire();super.dispose();}

  Future<void> _load()async{
    if(!_scope)return;
    try{
      final lease=await _session.access();
      if(!_scope||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      final snapshot=await _runtime.directory.readSchoolSetupReview(_school,lease,cancel:_life);
      if(!_current)return;
      setState((){_snapshot=snapshot;_loading=false;});
    }catch(_){if(mounted&&!_retired)setState(_retire);}
  }
  Future<void> _choose(AcademicYear year)async{
    if(!_current||_pending!=null||!(_snapshot?.years.value?.any((row)=>identical(row,year))??false))return;
    final request=CancelToken();
    setState((){_year=year;_yearReview=null;_pending=request;});
    try{
      final review=await _runtime.directory.readSchoolSetupYear(_school,_lease!,year,cancel:request,
        expectedInstitutionProfile:_snapshot?.institutionProfile.value,
        expectedAcademicPrograms:_snapshot?.academicPrograms.value,
        expectedAdmissions:_snapshot?.admissions.value);
      if(!_owns(request))return;
      setState((){_yearReview=review;_pending=null;});
    }catch(_){if(_owns(request))setState(_retire);}
  }
  Future<void> _open(SchoolSetupDestination destination)async{
    if(!_current||_pending!=null||!_runtime.directory.canOpenSchoolSetupDestination(_school,destination))return;
    final request=CancelToken();
    setState((){_pending=request;_checkingProgramsDestination=destination==SchoolSetupDestination.academicPrograms;});
    try{
      await _runtime.directory.verifySchoolSetupDestination(_school,_lease!,destination,cancel:request);
      if(!_owns(request))return;
      final year=destination==SchoolSetupDestination.academics?_year:null;
      _retire();widget.open(destination,year);
    }catch(_){if(_owns(request))setState(_retire);}
  }
  Widget _state<T>(SetupReviewEvidence<T> evidence,Widget Function(T) render){
    final value=evidence.value;
    if(evidence.state==SetupReviewState.verified&&value!=null)return render(value);
    return Text(switch(evidence.state){
      SetupReviewState.noGrant=>'This account cannot verify these settings.',
      SetupReviewState.denied=>'Unavailable to this account or disabled for this school. No status was inferred.',
      SetupReviewState.disabled=>'Disabled for this school.',
      _=>'Could not verify the saved settings. No status was inferred.',
    });
  }
  Widget _count(String label,SetupReviewEvidence<int> value,int limit)=>
    _state(value,(n)=>Text('$label: ${n==0?'No records returned':(n>=limit?'At least $n recorded':'$n recorded')}'));
  Widget _configurationCount(String singular,String plural,SetupReviewEvidence<SetupConfigurationCount> evidence)=>
    _state(evidence,(value)=>Text(value.count==0?'No $plural were returned on the checked page.':
      '${value.more?'At least ':''}${value.count} ${value.count==1?singular:plural} recorded on the checked page.'));
  String _date(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Widget _link(SchoolSetupDestination destination,String label)=>
    OutlinedButton(onPressed:_pending==null?()=>_open(destination):null,child:Text(label));

  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired)return const _Notice('School setup review unavailable','Return to school tools for a fresh current review. No readiness status was inferred.');
    // The selected-year read must reprove the retained snapshot before any
    // earlier private evidence or editor link can become visible again.
    if(_loading||_checkingProgramsDestination||(_year!=null&&_yearReview==null&&_pending!=null))return const _Busy();
    final snapshot=_snapshot!,year=_year,review=_yearReview;
    final busy=_pending!=null;
    bool allowed(SchoolSetupDestination destination)=>_runtime.directory.canOpenSchoolSetupDestination(_school,destination);
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review school setup',_school.displayName),
      const Text('Private saved settings only. This makes no changes, publishes nothing and is not a launch-readiness checklist.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact school setup'),
      const _Heading('Academic year','Choose a recorded year explicitly.'),
      _state(snapshot.years,(years)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        if(year==null)...[
          if(years.isEmpty)const Text('No academic-year records were returned.'),
          for(final item in years)
            OutlinedButton(onPressed:busy?null:()=>_choose(item),child:Text('${item.label} · ${_date(item.startsOn)} to ${_date(item.endsOn)}')),
          if(years.length==200)const Text('At most 200 years were returned. Absence is not proof that no record exists.'),
        ]else...[
          Text('Selected year: ${year.label}'),
          if(review!=null)...[
            _count('Terms',review.terms,100),
            _count('Classes and sections',review.classes,400),
            _count('Subjects',review.subjects,400),
          ],
          OutlinedButton(onPressed:busy?null:()=>setState((){_year=null;_yearReview=null;}),
            child:const Text('Review another academic year')),
        ],
      ])),
      if(allowed(SchoolSetupDestination.academics)&&snapshot.years.state==SetupReviewState.verified)
        _link(SchoolSetupDestination.academics,'Open academic setup'),
      const _Heading('Website and branding','Saved configuration'),
      _state(snapshot.brand,(brand)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Brand settings revision ${brand.revision}'),
        Text('Public school page setting: ${brand.publicEnabled?'Enabled':'Disabled'}'),
        Text('Saved timezone: ${brand.timezone}'),
        Text('Saved locale: ${brand.locale}'),
        Text('Saved brand colour: ${brand.color}'),
      ])),
      if(allowed(SchoolSetupDestination.branding)&&snapshot.brand.state==SetupReviewState.verified)
        _link(SchoolSetupDestination.branding,'Open school accent settings'),
      const _Heading('Custom school homepage','Snapshot metadata only'),
      _state(snapshot.homepage,(homepage)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(homepage.hasDraft?'${homepage.draftCount} sections in the saved draft.':'No saved homepage draft.'),
        Text(homepage.publishedCount==0?'No published custom snapshot.':'${homepage.publishedCount} sections in the published snapshot.'),
        if(homepage.matches)const Text('The saved draft matches that snapshot.'),
        const Text('A snapshot does not prove public page or custom domain reachability.'),
      ])),
      if(allowed(SchoolSetupDestination.homepage)&&snapshot.homepage.state==SetupReviewState.verified)
        _link(SchoolSetupDestination.homepage,'Open private homepage preview'),
      const _Heading('Campuses','Bounded directory metadata only'),
      _state(snapshot.campus,(campus)=>Text(campus.active?'At least one active campus was verified.':
        campus.more?'No active campus was found on the checked page. More campus records remain unchecked.':
        campus.returned==0?'No campus records were returned.':'No active campus is recorded in the returned directory.')),
      if(allowed(SchoolSetupDestination.campus)&&snapshot.campus.state==SetupReviewState.verified)
        _link(SchoolSetupDestination.campus,'Open campus directory'),
      if(!allowed(SchoolSetupDestination.campus)&&allowed(SchoolSetupDestination.campusCreate))
        _link(SchoolSetupDestination.campusCreate,'Open campus creation review'),
      const _Heading('Optional modules','Saved settings do not grant people access.'),
      _state(snapshot.modules,(modules)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        if(modules.isEmpty)const Text('No module settings were returned.'),
        for(final setting in modules)Text('${setting.key}: ${setting.enabled?'Enabled':'Disabled'} · ${setting.revision==0?'Catalog default':'School setting'}'),
      ])),
      if(allowed(SchoolSetupDestination.modules)&&snapshot.modules.state==SetupReviewState.verified)
        _link(SchoolSetupDestination.modules,'Open module settings'),
      const _Heading('Fee and grading policies','Bounded saved configuration counts only'),
      const Text('Configured fee plans'),
      _configurationCount('fee plan','fee plans',snapshot.fees),
      if(allowed(SchoolSetupDestination.fees)&&snapshot.fees.state==SetupReviewState.verified)
        _link(SchoolSetupDestination.fees,'Open fee plan configuration'),
      const Text('Latest grading scale versions'),
      _configurationCount('grading scale','grading scales',snapshot.grading),
      if(allowed(SchoolSetupDestination.grading)&&snapshot.grading.state==SetupReviewState.verified)
        _link(SchoolSetupDestination.grading,'Open grading scale configuration'),
      const Text('No invoices, payments, grading bands, GPA or readiness were verified here.'),
      if(allowed(SchoolSetupDestination.institutionProfile))...[
        const _Heading('Institution profile','Private saved status only'),
        _state(snapshot.institutionProfile,(configured)=>Text(configured?'A private institution profile is recorded.':'The private institution profile is unconfigured.')),
        if(snapshot.institutionProfile.state==SetupReviewState.verified)
          _link(SchoolSetupDestination.institutionProfile,'Open institution profile review'),
        const Text('This does not verify affiliation, compliance, curriculum or public settings.'),
      ],
      if(allowed(SchoolSetupDestination.academicPrograms))...[
        const _Heading('Academic Programs draft','Private saved status only'),
        _state(snapshot.academicPrograms,(programs)=>Text(programs.revision==0?
          'No saved Academic Programs draft.':
          'Academic Programs draft revision ${programs.revision} · ${programs.blockCount} saved sections.')),
        if(snapshot.academicPrograms.state==SetupReviewState.verified)
          _link(SchoolSetupDestination.academicPrograms,'Open private Academic Programs draft'),
        const Text('Saved draft metadata does not verify public listing, accreditation, curriculum or delivery.'),
      ],
      if(_school.permissions.contains('admissions.configure'))...[
        const _Heading('Admissions configuration','Bounded saved catalogue counts only'),
        _state(snapshot.admissions,(admissions)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(admissions.pipelines==0?'No admissions pipelines were returned on the checked page.':
            '${admissions.pipelines==100?'At least ':''}${admissions.pipelines} admissions ${admissions.pipelines==1?'pipeline':'pipelines'} recorded on the checked page.'),
          Text(admissions.forms==0?'No configured admissions forms were returned on the checked page.':
            '${admissions.forms==100?'At least ':''}${admissions.forms} configured admissions ${admissions.forms==1?'form':'forms'} recorded on the checked page.'),
          Text('Intake enabled on ${admissions.enabledForms} of the ${admissions.forms} returned forms.'),
          if(admissions.forms==100||admissions.pipelines==100)
            const Text('Only the returned records were checked. More records may exist.'),
        ])),
        const Text('Saved intake settings do not verify public listing, application eligibility or applicant records.'),
      ],
      const Text('Not verified here: workflow definitions, communications or delivery, data imports, domain activation or overall readiness.'),
    ]);
  }
}
