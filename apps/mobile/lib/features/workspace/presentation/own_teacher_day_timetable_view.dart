part of 'workspace_screen.dart';

/// This is the existing teacher's own recorded base recurrence, not a
/// published schedule, a whole-day plan or a dated substitution view.
class _OwnTeacherDayTimetableView extends StatefulWidget {
  const _OwnTeacherDayTimetableView({required this.school,required this.assigned,
    required this.term,required this.runtime,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final AssignedTimetableTerm term;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_OwnTeacherDayTimetableView> createState()=>_OwnTeacherDayTimetableViewState();
}

class _OwnTeacherDayTimetableViewState extends State<_OwnTeacherDayTimetableView> {
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _term=widget.term;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  final _date=TextEditingController();
  CancelToken? _pending;
  List<OwnTeacherDatedPeriodChoice>? _rows;
  OwnTeacherDatedPeriodChoice? _lessonChoice;
  String? _shownDate,_error;
  bool _todayAttempt=false;
  VoidCallback? _dayCleanup;

  bool get _current=>mounted&&identical(widget.school,_school)&&
      identical(widget.assigned,_assigned)&&identical(widget.term,_term)&&
      identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&
      _session.protectedReadEpoch==_epoch;

  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _releaseDayCleanup(){
    _dayCleanup?.call();_dayCleanup=null;
  }
  void _clear(){
    _releaseDayCleanup();_pending?.cancel();_pending=null;
    _date.clear();_rows=null;_lessonChoice=null;_shownDate=null;_error=null;_todayAttempt=false;
  }
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _OwnTeacherDayTimetableView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_scopeChanged);_releaseDayCleanup();_pending?.cancel();
    _date.dispose();_rows=null;_lessonChoice=null;super.dispose();
  }

  Future<void> _check({bool today=false}) async {
    if(!_current||_pending!=null)return;
    final date=_date.text;
    if(!today&&ownTeacherDayTimetableDate(_assigned,_term,date)==null){
      setState((){
        _releaseDayCleanup();_rows=null;_shownDate=null;_todayAttempt=false;
        _error='Enter a valid YYYY-MM-DD school date within the selected timetable term.';
      });
      return;
    }
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){
      _releaseDayCleanup();_pending=request;_rows=null;_shownDate=null;_error=null;_todayAttempt=today;
      if(today)_date.clear();
    });
    try{
      final lease=await _session.access();
      if(!_current||!identical(_pending,request)||request.isCancelled) return;
      _dayCleanup=_session.registerAccessCleanup(lease,(){
        if(mounted) setState(_clear);
      });
      final recorded=await _runtime.directory.currentOwnTeacherDatedPeriodChoices(
        _school,_assigned,_term,today?null:date,cancel:request);
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){
        _pending=null;_rows=recorded.choices;_shownDate=recorded.on;
      });
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){
        _releaseDayCleanup();_pending=null;_error=today
          ?'Today’s recorded regular periods are unavailable for this selected term and current assignment. This does not mean there were no recorded periods.'
          :'The exact recorded regular periods could not be verified for this date and current assignment.';
      });
    }
  }

  // The native response already validates canonical school wall times and
  // orders rows by start time. Adjacent half-open periods do not overlap.
  bool _hasRecordedOverlap(List<OwnTeacherDatedPeriodChoice> rows) {
    String? previousEnd;
    for (final choice in rows) {
      final period = choice.period;
      if (previousEnd != null && period.startsAt.compareTo(previousEnd) < 0) {
        return true;
      }
      previousEnd = period.endsAt;
    }
    return false;
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final selected=_lessonChoice;
    if(selected!=null) {
      return _OwnDatedLessonObservationPane(key:ObjectKey(selected),school:_school,
        assigned:_assigned,term:_term,runtime:_runtime,choice:selected,onBack:(){
          if(_current&&identical(_lessonChoice,selected)) {
            setState((){_releaseDayCleanup();_lessonChoice=null;_rows=null;_shownDate=null;_error=null;_todayAttempt=false;});
          }
        });
    }
    final rows=_rows,shownDate=_shownDate;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to my regular periods')),
      _Heading('My recorded regular periods on a date','${_assigned.label} · Section: ${_assigned.section} · ${_term.label}'),
      Text('Choose a school-local date within ${_labelDateRange(context,_term.startsOn,_term.endsOn)}, or explicitly check Today using the school’s current server date.'),
      const Text('Only your recorded recurring periods for this selected class, term and weekday. This is not a published or complete daily schedule and does not include dated changes, calendar closures, substitutes or attendance.'),
      TextField(controller:_date,enabled:_pending==null,maxLength:10,
        keyboardType:TextInputType.datetime,autocorrect:false,enableSuggestions:false,
        decoration:const InputDecoration(labelText:'School timetable date',hintText:'YYYY-MM-DD'),
        onChanged:(_)=>setState((){_releaseDayCleanup();_rows=null;_shownDate=null;_error=null;_todayAttempt=false;})),
      FilledButton(onPressed:_pending==null?()=>_check():null,
        child:const Text('Check my recorded regular periods')),
      OutlinedButton(onPressed:_pending==null?()=>_check(today:true):null,
        child:const Text('Check my recorded regular periods today')),
      if(_pending!=null)const LinearProgressIndicator(semanticsLabel:'Checking my recorded regular periods'),
      if(_error!=null)Semantics(liveRegion:true,child:Text(_error!)),
      if(rows!=null&&shownDate!=null)...[
        Text(_todayAttempt?'School today at check: $shownDate':'Selected school date: $shownDate'),
        Semantics(liveRegion:true,child:Text(rows.isEmpty
          ?'No recorded regular periods were returned for this exact class, term and date.'
          :'Recorded regular periods ready for this exact selection.')),
        if (_hasRecordedOverlap(rows))
          Semantics(
            liveRegion: true,
            child: const Text(
              'Some recorded periods overlap in school wall time for this '
              'selected class, term and date. This is only a recurrence '
              'overlap hint; it does not confirm or resolve schedule changes.',
            ),
          ),
        for(final choice in rows)
          Card(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            ListTile(title:Text(choice.period.subjectLabel),
              subtitle:Text('${choice.period.subjectCode} · ${choice.period.startsAt} to ${choice.period.endsAt} (school wall time)')),
            if(_runtime.directory.canReadOwnDatedLesson(_school,_assigned,_term,choice))
              OutlinedButton(onPressed:(){
                if(_current&&identical(_rows,rows)&&_pending==null&&
                    _runtime.directory.canReadOwnDatedLesson(_school,_assigned,_term,choice)) {
                  setState((){_lessonChoice=choice;_rows=null;_shownDate=null;_error=null;});
                }
              },child:const Text('Open original lesson observation for this date')),
          ])),
      ],
    ]);
  }
}


/// Read-only independent observation of a selected original recurring period.
/// No subject ID, curriculum access, editor, substitution or attendance action.
class _OwnDatedLessonObservationPane extends StatefulWidget {
  const _OwnDatedLessonObservationPane({super.key,required this.school,required this.assigned,
    required this.term,required this.runtime,required this.choice,required this.onBack});
  final SchoolMembership school;
  final AssignedClass assigned;
  final AssignedTimetableTerm term;
  final WorkspaceRuntime runtime;
  final OwnTeacherDatedPeriodChoice choice;
  final VoidCallback onBack;
  @override
  State<_OwnDatedLessonObservationPane> createState()=>_OwnDatedLessonObservationPaneState();
}
class _OwnDatedLessonObservationPaneState extends State<_OwnDatedLessonObservationPane> {
  late final _school=widget.school;
  late final _assigned=widget.assigned;
  late final _term=widget.term;
  late final _runtime=widget.runtime;
  late final _choice=widget.choice;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _pending;
  OwnDatedLessonObservation? _result;
  bool _failed=false;
  bool get _current=>mounted&&identical(widget.school,_school)&&identical(widget.assigned,_assigned)&&
      identical(widget.term,_term)&&identical(widget.runtime,_runtime)&&identical(widget.choice,_choice)&&
      _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended&&
      _session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
      _runtime.directory.canReadOwnDatedLesson(_school,_assigned,_term,_choice);
  @override
  void initState(){super.initState();_session.addListener(_changed);}
  void _clear(){_pending?.cancel();_pending=null;_result=null;_failed=false;}
  void _changed(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _OwnDatedLessonObservationPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_changed);_clear();super.dispose();}
  Future<void> _check()async{
    if(!_current||_pending!=null)return;
    final token=CancelToken();
    setState((){_clear();_pending=token;});
    try{
      final observed=await _runtime.directory.readOwnDatedLesson(_school,_assigned,_term,_choice,cancel:token);
      if(!_current||!identical(_pending,token)||token.isCancelled)return;
      setState((){_pending=null;_result=observed;});
    }catch(_){
      if(!_current||!identical(_pending,token))return;
      setState((){_clear();_failed=true;});
    }
  }
  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final result=_result,plan=result?.plan;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to own date selection')),
      _Heading('Read original lesson plan observation','${_assigned.label} · Section: ${_assigned.section} · ${_term.label}'),
      Text('Selected school date: ${_choice.on}'),
      Text('${_choice.period.subjectLabel} · ${_choice.period.startsAt} to ${_choice.period.endsAt} (school wall time)'),
      const Text('Read-only original-assignment check. No cover, curriculum, editing, delivery or attendance is inferred.'),
      FilledButton(onPressed:_pending==null?_check:null,child:const Text('Check original lesson record only')),
      if(_pending!=null)const LinearProgressIndicator(semanticsLabel:'Checking original lesson record'),
      if(_failed)Semantics(liveRegion:true,child:const Text(
        'The exact original lesson record could not be verified. No lesson content is shown. Return and choose the school date again.')),
      if(result!=null)...[
        Text('Verified school timezone: ${result.schoolTimezone}'),
        if(result.closed)const Text('The original occurrence is currently marked closed. Any recorded plan is historical only.'),
        if(plan==null)Semantics(liveRegion:true,child:const Text(
          'No recorded private lesson plan was returned for this exact original period. This is not a delivery or editing status.'))
        else...[
          Text('Recorded plan timezone: ${plan.plannedTimezone}'),
          const Text('Objective'),Text(plan.objective),
          const Text('Recorded activities'),
          for(final activity in plan.activities) Text(activity),
          if(plan.wrapUp case final closing?) ...[const Text('Wrap-up'),Text(closing)],
          const Text('This is a recorded private plan, not evidence of actual teaching or attendance.'),
        ],
      ],
    ]);
  }
}
