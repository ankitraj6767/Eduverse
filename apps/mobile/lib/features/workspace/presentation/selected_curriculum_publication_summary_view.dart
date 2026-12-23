part of 'workspace_screen.dart';

/// Select only explicit known subjects from the existing authorized
/// catalogue. This pane never fetches or selects subjects by itself.
class _SelectedCurriculumPublicationSummaryView extends StatefulWidget {
  const _SelectedCurriculumPublicationSummaryView({
    required this.school,required this.runtime,required this.course,
    required this.term,required this.subjects,required this.onBack,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final CurriculumClass course;
  final CurriculumTerm term;
  final List<CurriculumSubject> subjects;
  final VoidCallback onBack;
  @override
  State<_SelectedCurriculumPublicationSummaryView> createState()=>
    _SelectedCurriculumPublicationSummaryViewState();
}

class _SelectedCurriculumPublicationSummaryViewState extends State<_SelectedCurriculumPublicationSummaryView> {
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _course=widget.course;
  late final _term=widget.term;
  late final _source=widget.subjects;
  late final _subjects=List<CurriculumSubject>.unmodifiable(_source);
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _picked=<CurriculumSubject>{};
  CancelToken? _request;
  List<SelectedCurriculumPublicationCount>? _rows;
  bool _failed=false;
  bool get _current=>mounted&&identical(_school,widget.school)&&identical(_runtime,widget.runtime)&&
      identical(_course,widget.course)&&identical(_term,widget.term)&&identical(_source,widget.subjects)&&
      _school.canReadCurriculumObjectives&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _clear(){_request?.cancel();_request=null;_rows=null;_failed=false;_picked.clear();}
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _SelectedCurriculumPublicationSummaryView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_scopeChanged);_clear();super.dispose();}
  Future<void> _check()async{
    if(!_current||_request!=null)return;
    final review=SelectedCurriculumPublicationSelection.review(_course,_term,
      _subjects.where(_picked.contains).toList());
    if(review==null)return;
    final request=CancelToken();
    setState((){_request=request;_rows=null;_failed=false;});
    try{
      final rows=await _runtime.directory.selectedCurriculumPublicationSummary(_school,review,cancel:request);
      if(!_current||!identical(_request,request)||request.isCancelled)return;
      setState((){_request=null;_rows=rows;});
    }catch(_){
      if(!_current||!identical(_request,request))return;
      setState((){_request=null;_failed=true;});
    }
  }
  void _choose(CurriculumSubject subject,bool value){
    if(!_current||_request!=null||(value&&_picked.length>=50))return;
    setState((){
      if(value){_picked.add(subject);}else{_picked.remove(subject);}
      _rows=null;_failed=false;
    });
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final rows=_rows,busy=_request!=null;
    return Column(children:[
      Expanded(child:ListView(padding:const EdgeInsets.all(16),children:[
        OutlinedButton(onPressed:widget.onBack,child:const Text('Return to subject selection')),
        _Heading('Selected published objective counts','${_course.year.label} · ${_course.label} · Section: ${_course.section} · ${_term.label}'),
        const Text('Choose between 1 and 50 already configured subjects. Only the current published objective count for each exact selected subject is checked. No draft, text, learner progress, attendance, allocation or teaching delivery is shown.'),
        if(_failed)Semantics(liveRegion:true,child:const Text('The selected publication counts could not be verified. No counts are available.')),
        if(rows==null)...[
          if(_subjects.isEmpty)
            const Text('No known subjects are available in the current selection.'),
          for(final subject in _subjects)
            CheckboxListTile(title:Text(subject.label),subtitle:Text(subject.code),value:_picked.contains(subject),
              onChanged:busy||(!_picked.contains(subject)&&_picked.length>=50)?null:
                (value)=>_choose(subject,value==true)),
        ]else...[
          Semantics(liveRegion:true,child:const Text('Current published objective counts ready for the exact selected subjects.')),
          for(final row in rows)
            Card(child:ListTile(title:Text('${row.label} · ${row.code}'),
              subtitle:Text(row.publishedObjectiveCount==null
                ?'No current published snapshot': 'Published objectives: ${row.publishedObjectiveCount}'))),
        ],
      ])),
      Padding(padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Semantics(liveRegion:true,child:Text('Selected subjects: ${_picked.length} of at most 50')),
        if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact selected objective publication counts'),
        if(rows!=null)
          OutlinedButton(onPressed:()=>setState(()=>_rows=null),
            child:const Text('Change or recheck subject selection'))
        else
          FilledButton(onPressed:busy||_picked.isEmpty?null:_check,
            child:const Text('Check exact selected publication counts')),
      ])),
    ]);
  }
}
