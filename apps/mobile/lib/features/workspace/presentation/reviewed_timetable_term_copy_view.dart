part of 'workspace_screen.dart';

class _ReviewedTimetableCopyView extends StatefulWidget{
  const _ReviewedTimetableCopyView({super.key,required this.school,required this.runtime,
    required this.source,required this.lease,required this.onBack});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final ManagedTimetableTerm source;
  final AccessLease lease;
  final VoidCallback onBack;
  @override
  State<_ReviewedTimetableCopyView> createState()=>_ReviewedTimetableCopyViewState();
}

class _ReviewedTimetableCopyViewState extends State<_ReviewedTimetableCopyView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _source=widget.source;
  late final _lease=widget.lease;
  late final _session=_runtime.session;
  CancelToken? _request;
  VoidCallback? _unregister;
  List<ManagedTimetableTerm>? _terms;
  ManagedTimetableTerm? _target;
  ReviewedTimetableTermCopy? _review;
  bool _failed=false,_confirmed=false;
  TimetableCopyOutcome? _outcome;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&
    identical(widget.source,_source)&&identical(widget.lease,_lease)&&_school.canReadManagedTimetable&&
    _session.isCurrentBearer(_lease);
  void _clear(){
    _unregister?.call();_unregister=null;_request?.cancel();_request=null;
    _review?.forget();_review=null;_terms=null;_target=null;_failed=false;_confirmed=false;_outcome=null;
  }
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void initState(){
    super.initState();
    _session.addListener(_changed);
    try{
      _unregister=_session.registerAccessCleanup(_lease,(){if(mounted)setState(_clear);});
    }on NoWorkspaceSession{_clear();}
  }
  @override
  void didUpdateWidget(covariant _ReviewedTimetableCopyView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _loadTerms()async{
    if(!_current||_request!=null)return;
    final request=CancelToken();
    setState((){_request=request;_failed=false;_terms=null;_target=null;_review?.forget();_review=null;_confirmed=false;_outcome=null;});
    try{
      final terms=await _runtime.directory.timetableCopyTargets(_school,_source,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_request=null;_terms=terms;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }
  Future<void> _read()async{
    final target=_target;
    if(!_current||target==null||_request!=null||_review!=null)return;
    final request=CancelToken();
    setState((){_request=request;_failed=false;});
    try{
      final review=await _runtime.directory.reviewTimetableTermCopy(_school,_source,target,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled||!identical(_target,target)||
          !_runtime.directory.isCurrentTimetableTermCopy(_school,_source,target,review)){
        review.forget();return;
      }
      setState((){_request=null;_review=review;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }
  void _choose(ManagedTimetableTerm term){
    if(!_current||_request!=null||_terms?.contains(term)!=true||
        !_runtime.directory.canReviewTimetableTermCopy(_school,_source,term)){
      return;
    }
    setState((){_review?.forget();_review=null;_target=term;_failed=false;_confirmed=false;_outcome=null;});
  }
  void _chooseAgain(){
    if(!_current)return;
    setState((){_request?.cancel();_request=null;_review?.forget();_review=null;_target=null;_failed=false;_confirmed=false;_outcome=null;});
  }
  Future<void> _submit({required bool check})async{
    final target=_target,review=_review,confirmed=_confirmed;
    if(!_current||target==null||review==null||_request!=null||
        (!check&&(!confirmed||_outcome!=null||!review.mayConfirm))||
        (check&&(_outcome!=TimetableCopyOutcome.uncertain||!review.mayCheck))){
      return;
    }
    final request=CancelToken();
    setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkTimetableTermCopy(_school,_source,target,review,cancel:request)
      :await _runtime.directory.confirmTimetableTermCopy(_school,_source,target,review,confirmed:confirmed,cancel:request);
    if(!_current||!identical(_request,request)||request.isCancelled||
        !identical(_target,target)||!identical(_review,review)){
      return;
    }
    setState((){_request=null;_outcome=outcome;});
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    const days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    final terms=_terms,target=_target,review=_review,busy=_request!=null,outcome=_outcome;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Back to recorded timetable')),
      _Heading('Review same-class timetable term copy','${_source.yearLabel} · ${_source.classLabel} · Section ${_source.section}'),
      Text('Selected source: ${_source.label} · ${_labelDateRange(context,_source.startsOn,_source.endsOn)}'),
      const Text('Choose a different existing term in this exact class and year. Review the exact existing source and target before choosing whether to request one copy. Reviewing alone changes nothing and does not establish eligibility or actual class delivery.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact timetable copy scope'),
      if(_failed)const Text('The exact selected terms, stored source periods, target evidence or current authority could not be verified. No copy request was sent.'),
      if(!busy&&terms==null)
        FilledButton(onPressed:_loadTerms,child:const Text('Load same-class target terms')),
      if(!busy&&terms!=null&&target==null)...[
        const Text('Choose a different target term'),
        if(terms.isEmpty)const Text('No other exact terms were returned.'),
        for(final term in terms)
          ListTile(title:Text(term.label),subtitle:Text(_labelDateRange(context,term.startsOn,term.endsOn)),onTap:()=>_choose(term)),
      ],
      if(target!=null&&!busy)...[
        Text('Selected target: ${target.label} · ${_labelDateRange(context,target.startsOn,target.endsOn)}'),
        if(review==null)FilledButton(onPressed:_read,child:const Text('Check exact source and target copy evidence')),
        if(review!=null)...[
          Text('Reviewed source periods: ${review.sourcePeriods.length}'),
          if(outcome==null&&review.alreadyRecorded==true)
            Text(review.targetContainsOtherPeriods==true
              ?'The exact reviewed copy is recorded; other target periods are also recorded. This is not a complete target timetable.'
              :'The exact reviewed copy is recorded; no other target periods were observed.')
          else if(outcome==null)
            const Text('Native review returned no recorded exact copy or other target periods. This is not an eligibility guarantee.'),
          for(final p in review.sourcePeriods)
            ListTile(title:Text('${p.subjectCode} · ${p.subjectLabel}'),
              subtitle:Text('${days[p.weekday-1]} · ${p.startsAt} to ${p.endsAt}\nRoom: ${p.room??'Not set'}')),
          const Text('Teacher identities and the opaque source proof are not displayed. A copy request would be checked against current native authority and compatibility; no source edit is requested.'),
          if(outcome==null&&review.mayConfirm)...[
            CheckboxListTile(value:_confirmed,onChanged:(value)=>setState(()=>_confirmed=value==true),
              title:const Text('I confirm requesting one exact copy of all these reviewed source periods to the selected target term.')),
            FilledButton(onPressed:_confirmed?()=>_submit(check:false):null,child:const Text('Request reviewed timetable copy')),
          ]else if(outcome==null&&review.alreadyRecorded==false)
            const Text('A new copy request is not available for this reviewed target. No request will be sent from this review.'),
          if(outcome!=null)...[
            Semantics(liveRegion:true,child:Text(switch(outcome){
              TimetableCopyOutcome.recorded=>'Exact timetable copy recorded and independently verified. This does not establish actual class delivery.',
              TimetableCopyOutcome.observed=>'Matching exact timetable copy observed in a read-only check. This does not establish which request recorded it or actual class delivery.',
              TimetableCopyOutcome.notSent=>'No copy request was sent by this confirmation. Return for a fresh review.',
              TimetableCopyOutcome.uncertain=>'The exact timetable copy outcome could not be verified. Do not submit again.',
            })),
            if((outcome==TimetableCopyOutcome.recorded||outcome==TimetableCopyOutcome.observed)&&review.observedOtherPeriods!=null)
              Text(review.observedOtherPeriods!
                ?'Other target periods are also recorded. This is not a complete target timetable.'
                :'No other target periods were observed in this exact check.'),
            if(outcome==TimetableCopyOutcome.uncertain&&review.mayCheck)
              OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact recorded timetable copy only')),
          ],
        ],
        OutlinedButton(onPressed:_chooseAgain,child:const Text('Choose different target term')),
      ],
    ]);
  }
}
