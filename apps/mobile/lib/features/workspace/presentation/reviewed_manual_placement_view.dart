part of 'workspace_screen.dart';

class _ReviewedManualPlacementView extends StatefulWidget {
  const _ReviewedManualPlacementView({super.key,required this.school,required this.student,
    required this.runtime,required this.close});
  final SchoolMembership school;
  final StudentPlacementLink student;
  final WorkspaceRuntime runtime;
  final VoidCallback close;
  @override
  State<_ReviewedManualPlacementView> createState()=>_ReviewedManualPlacementViewState();
}
class _ReviewedManualPlacementViewState extends State<_ReviewedManualPlacementView>{
  late final _school=widget.school;
  late final _student=widget.student;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  ManualPlacementYears? _years;
  AcademicYear? _year;
  ManualPlacementClasses? _classes;
  AcademicClass? _course;
  ReviewedManualPlacement? _review;
  ManualPlacementOutcome? _outcome;
  CancelToken? _pending;
  VoidCallback? _cleanup;
  bool _failed=false,_confirmed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
    _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canReviewManualPlacement(_school,_student);
  void _clear(){
    _cleanup?.call();_cleanup=null;_pending?.cancel();_pending=null;
    _review?.forget();_review=null;_years=null;_year=null;_classes=null;_course=null;_outcome=null;
    _failed=false;_confirmed=false;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  @override
  void didUpdateWidget(covariant _ReviewedManualPlacementView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _run<T>(Future<T> Function(CancelToken) action,void Function(T) accept)async{
    if(!_current||_pending!=null)return;
    final request=CancelToken();
    setState((){_pending=request;_failed=false;});
    try{
      if(_cleanup==null){
        final lease=await _session.access();
        if(!_current||!identical(_pending,request)||request.isCancelled)return;
        _cleanup=_session.registerAccessCleanup(lease,(){if(mounted)setState(_clear);});
      }
      final result=await action(request);
      if(!_current||!identical(_pending,request)||request.isCancelled){
        if(result is ReviewedManualPlacement)result.forget();
        return;
      }
      setState((){_pending=null;accept(result);});
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){_pending=null;_failed=true;});
    }
  }
  void _loadYears()=>unawaited(_run((r)=>_runtime.directory.manualPlacementYears(_school,_student,cancel:r),
    (years)=>_years=years));
  void _pickYear(AcademicYear year){
    if(!_current||_pending!=null||_years?.years.contains(year)!=true)return;
    setState((){_year=year;_classes=null;_course=null;_review?.forget();_review=null;_failed=false;_confirmed=false;});
  }
  void _loadClasses(){
    final years=_years,year=_year;
    if(years==null||year==null)return;
    unawaited(_run((r)=>_runtime.directory.manualPlacementClasses(_school,_student,years,year,cancel:r),
      (classes)=>_classes=classes));
  }
  void _pickClass(AcademicClass course){
    if(!_current||_pending!=null||_classes?.classes.contains(course)!=true)return;
    setState((){_course=course;_review?.forget();_review=null;_failed=false;_confirmed=false;});
  }
  void _prepare(){
    final classes=_classes,course=_course;
    if(classes==null||course==null||_review!=null)return;
    unawaited(_run((r)=>_runtime.directory.reviewManualPlacement(_school,_student,classes,course,cancel:r),
      (review)=>_review=review));
  }
  Future<void> _send({required bool recovery})async{
    final review=_review;
    if(!_current||_pending!=null||review==null||
        (recovery?(_outcome!=ManualPlacementOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmManualPlacement(_school,_student,review)))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;});
    final result=recovery
      ?await _runtime.directory.checkManualPlacement(_school,_student,review,cancel:request)
      :await _runtime.directory.confirmManualPlacement(_school,_student,review,cancel:request);
    if(!_current||!identical(_pending,request)||request.isCancelled)return;
    setState((){
      _pending=null;_outcome=result;_years=null;_year=null;_classes=null;_course=null;
      if(result!=ManualPlacementOutcome.uncertain){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final years=_years,year=_year,classes=_classes,course=_course,review=_review,outcome=_outcome,busy=_pending!=null;
    final locale=MaterialLocalizations.of(context);
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.close,child:const Text('Return to placement history')),
      _Heading('Review one manual placement','${_student.displayName} · Student number: ${_student.studentNumber}'),
      const Text('Choose an existing academic year and class explicitly. This records only the selected placement under existing school rules. It does not establish admission, active enrollment, promotion, attendance, fees or withdrawal.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact placement'),
      if(_failed)const Text('This exact selection or current authority could not be verified. No placement confirmation was sent.'),
      if(outcome==null&&!busy)...[
        if(years==null)
          FilledButton(onPressed:_loadYears,child:const Text('Load configured academic years'))
        else if(year==null)...[
          if(years.years.isEmpty)const Text('No configured academic years were returned.'),
          for(final row in years.years)
            ListTile(title:Text(row.label),subtitle:Text('${locale.formatFullDate(row.startsOn)} – ${locale.formatFullDate(row.endsOn)}'),onTap:()=>_pickYear(row)),
        ]else...[
          Text('Selected academic year: ${year.label}'),
          Text('Configured dates: ${locale.formatFullDate(year.startsOn)} – ${locale.formatFullDate(year.endsOn)}'),
          if(classes==null)
            FilledButton(onPressed:_loadClasses,child:const Text('Load configured classes for this year'))
          else if(course==null)...[
            if(classes.classes.isEmpty)const Text('No configured classes were returned for this year.'),
            for(final row in classes.classes)
              ListTile(title:Text('${row.label} · Section ${row.section}'),onTap:()=>_pickClass(row)),
          ]else...[
            Text('Selected class: ${course.label} · Section ${course.section}'),
            if(review==null)
              FilledButton(onPressed:_prepare,child:const Text('Check exact selected placement'))
            else if(review.alreadyRecorded)
              const Text('The exact selected placement is already recorded at review. No placement confirmation is needed. This does not establish current enrollment.')
            else...[
              const Text('There was no placement in the selected year at the exact review. This is not eligibility or a reservation; the native rule and exact selection will be checked again.'),
              CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
                title:const Text('I confirm recording this exact selected placement once.')),
              FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmManualPlacement(_school,_student,review)
                ?()=>_send(recovery:false):null,child:const Text('Confirm exact manual placement')),
            ],
          ],
        ],
        if(years!=null)OutlinedButton(onPressed:()=>setState(_clear),child:const Text('Start a fresh exact placement selection')),
      ],
      if(outcome!=null&&!busy)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ManualPlacementOutcome.recorded=>'The exact placement is recorded and verified. This does not establish which operation created it or current enrollment.',
          ManualPlacementOutcome.observed=>'The matching exact placement was observed in a read-only check. This does not prove which attempt created it or current enrollment.',
          ManualPlacementOutcome.notSent=>'No placement confirmation was sent. Return for a fresh deliberate review.',
          ManualPlacementOutcome.uncertain=>'The placement outcome could not be verified. Do not resend. Check only the exact reviewed placement.',
        })),
        if(outcome==ManualPlacementOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_send(recovery:true),child:const Text('Check exact recorded placement only')),
      ],
    ]);
  }
}
