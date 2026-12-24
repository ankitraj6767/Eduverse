part of 'workspace_screen.dart';

class _ReviewedManualPromotionView extends StatefulWidget{
  const _ReviewedManualPromotionView({super.key,required this.school,required this.student,
    required this.source,required this.runtime,required this.lease,required this.onBack});
  final SchoolMembership school;
  final StudentPlacementLink student;
  final StudentPlacement source;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final VoidCallback onBack;
  @override
  State<_ReviewedManualPromotionView> createState()=>_ReviewedManualPromotionViewState();
}

class _ReviewedManualPromotionViewState extends State<_ReviewedManualPromotionView>{
  late final _school=widget.school;
  late final _student=widget.student;
  late final _source=widget.source;
  late final _runtime=widget.runtime;
  late final _lease=widget.lease;
  late final _session=_runtime.session;
  VoidCallback? _unregister;
  CancelToken? _request;
  ManualPromotionYears? _years;
  AcademicYear? _year;
  ManualPromotionClasses? _classes;
  AcademicClass? _class;
  ReviewedManualPromotion? _review;
  ManualPromotionOutcome? _outcome;
  bool _confirmed=false,_failed=false;

  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.student,_student)&&
    identical(widget.source,_source)&&identical(widget.runtime,_runtime)&&identical(widget.lease,_lease)&&
    _session.isCurrentBearer(_lease)&&_runtime.directory.canReviewOriginalPromotion(_school,_source);
  bool _accept(CancelToken request)=>_current&&identical(request,_request)&&!request.isCancelled;

  @override
  void initState(){
    super.initState();
    try{
      _unregister=_session.registerAccessCleanup(_lease,(){if(mounted){setState(_clear);}});
    }on NoWorkspaceSession{_clear();}
  }
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_classes?.forget();_classes=null;_years?.forget();_years=null;
    _year=null;_class=null;_outcome=null;_confirmed=false;_failed=false;
  }
  @override
  void didUpdateWidget(covariant _ReviewedManualPromotionView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current){_clear();}
  }
  @override
  void dispose(){_clear();super.dispose();}
  Future<void> _loadYears()async{
    if(!_current||_request!=null||_years!=null||_outcome!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final years=await _runtime.directory.manualPromotionYears(_school,_source,cancel:request);
      if(!_accept(request)){years.forget();return;}
      setState((){_request=null;_years=years;});
    }catch(_){if(_accept(request)){setState((){_request=null;_failed=true;});}}
  }
  Future<void> _loadClasses()async{
    final years=_years,year=_year;
    if(!_current||_request!=null||years==null||year==null||_classes!=null||_outcome!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final classes=await _runtime.directory.manualPromotionClasses(_school,_source,years,year,cancel:request);
      if(!_accept(request)){classes.forget();return;}
      setState((){_request=null;_classes=classes;});
    }catch(_){if(_accept(request)){setState((){_request=null;_failed=true;});}}
  }
  Future<void> _prepare()async{
    final classes=_classes,course=_class;
    if(!_current||_request!=null||classes==null||course==null||_review!=null||_outcome!=null){return;}
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final review=await _runtime.directory.reviewManualPromotion(_school,_source,classes,course,cancel:request);
      if(!_accept(request)){review.forget();return;}
      setState((){_request=null;_review=review;_confirmed=false;});
    }catch(_){if(_accept(request)){setState((){_request=null;_failed=true;});}}
  }
  Future<void> _finish({required bool check})async{
    final review=_review;
    if(!_current||_request!=null||review==null||
        (check?(_outcome!=ManualPromotionOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmManualPromotion(_school,_source,review)))){return;}
    final request=CancelToken(),confirmed=_confirmed;
    setState((){_request=request;_confirmed=false;});
    final result=check
      ?await _runtime.directory.checkManualPromotion(_school,_source,review,cancel:request)
      :await _runtime.directory.confirmManualPromotion(_school,_source,review,confirmed:confirmed,cancel:request);
    if(!_accept(request)){return;}
    setState((){_request=null;_outcome=result;});
  }

  @override
  Widget build(BuildContext context){
    if(!_current){return const SizedBox.shrink();}
    final years=_years,year=_year,classes=_classes,course=_class,review=_review,outcome=_outcome,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Leave promotion review')),
      _Heading('Review one original manual promotion','Private single-learner record'),
      Text('${_student.displayName} · Student number: ${_student.studentNumber}'),
      Text('Source: ${_source.yearLabel} · ${_source.classLabel} · Section ${_source.section}'),
      const Text('The source placement is retained. A promotion is not proof of current enrollment or a change to attendance, fees, results, withdrawal, or other records.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact private promotion evidence'),
      if(_failed)const Text('The source, selected destination or current authority could not be verified. No promotion was sent.'),
      if(!busy&&review==null&&outcome==null)...[
        if(years==null)FilledButton(onPressed:_loadYears,child:const Text('Load exact source and configured next years')),
        if(years!=null&&year==null)...[
          const Text('Select the configured next academic year'),
          if(years.years.isEmpty)const Text('No later academic year was returned by the verified catalogue.'),
          for(final option in years.years)
            ListTile(title:Text(option.label),subtitle:Text(_labelDateRange(context,option.startsOn,option.endsOn)),
              onTap:()=>setState(()=>_year=option)),
        ],
        if(year!=null)...[
          Text('Selected target year: ${year.label}'),
          Text(_labelDateRange(context,year.startsOn,year.endsOn)),
          if(classes==null)FilledButton(onPressed:_loadClasses,child:const Text('Load configured target classes')),
          if(classes!=null&&course==null)...[
            const Text('Select the exact target class and section'),
            if(classes.classes.isEmpty)const Text('No classes were returned for this verified year.'),
            for(final option in classes.classes)
              ListTile(title:Text('${option.label} · Section ${option.section}'),onTap:()=>setState(()=>_class=option)),
          ],
          if(course!=null)...[
            Text('Selected target: ${course.label} · Section ${course.section}'),
            FilledButton(onPressed:_prepare,child:const Text('Review exact selected promotion')),
          ],
        ],
      ],
      if(!busy&&review!=null&&outcome==null)...[
        _Heading('Review exact source and destination','Original single-learner promotion'),
        Text('From: ${review.sourceYear} · ${review.sourceClass} · Section ${review.sourceSection}'),
        Text('To: ${review.targetYear} · ${review.targetClass} · Section ${review.targetSection}'),
        Text(review.targetAlreadyPlaced==true
          ?'The exact target placement is already recorded; the promotion will use it.'
          :'The promotion will create the selected target-year placement.'),
        const Text('No promotion is requested until you confirm. This is not reviewed rollover apply.'),
        CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),
          title:const Text('I confirm requesting this exact original promotion once.')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmManualPromotion(_school,_source,review)
          ?()=>_finish(check:false):null,child:const Text('Request reviewed original promotion')),
      ],
      if(!busy&&outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(outcome){
          ManualPromotionOutcome.recorded=>'Matching promotion recorded for the exact source and target. This does not establish which request recorded it or current enrollment.',
          ManualPromotionOutcome.observed=>'Matching recorded promotion observed by a read-only check. This does not establish which request recorded it or current enrollment.',
          ManualPromotionOutcome.notSent=>'No promotion request was sent by this confirmation. Leave for a fresh selected source review.',
          ManualPromotionOutcome.uncertain=>'The promotion outcome could not be verified. Do not submit again.',
        })),
        if(outcome==ManualPromotionOutcome.uncertain&&review?.mayCheck==true)
          OutlinedButton(onPressed:()=>_finish(check:true),child:const Text('Check exact trusted promotion receipt only')),
        if(outcome==ManualPromotionOutcome.uncertain&&review?.mayCheck!=true)
          const Text('No trusted exact destination could be confirmed here. An outgoing event or target placement alone does not identify the destination. No request was resent.'),
      ],
    ]);
  }
}
