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
  List<OwnRegularTimetablePeriod>? _rows;
  String? _shownDate,_error;
  bool _todayAttempt=false;
  VoidCallback? _todayCleanup;

  bool get _current=>mounted&&identical(widget.school,_school)&&
      identical(widget.assigned,_assigned)&&identical(widget.term,_term)&&
      identical(widget.runtime,_runtime)&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&_session.generation==_generation&&
      _session.protectedReadEpoch==_epoch;

  @override
  void initState(){super.initState();_session.addListener(_scopeChanged);}
  void _releaseTodayCleanup(){
    _todayCleanup?.call();_todayCleanup=null;
  }
  void _clear(){
    _releaseTodayCleanup();_pending?.cancel();_pending=null;
    _date.clear();_rows=null;_shownDate=null;_error=null;_todayAttempt=false;
  }
  void _scopeChanged(){if(mounted&&!_current)setState(_clear);}
  @override
  void didUpdateWidget(covariant _OwnTeacherDayTimetableView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current)_clear();
  }
  @override
  void dispose(){
    _session.removeListener(_scopeChanged);_releaseTodayCleanup();_pending?.cancel();
    _date.dispose();_rows=null;super.dispose();
  }

  Future<void> _check({bool today=false}) async {
    if(!_current||_pending!=null)return;
    final date=_date.text;
    if(!today&&ownTeacherDayTimetableDate(_assigned,_term,date)==null){
      setState((){
        _releaseTodayCleanup();_rows=null;_shownDate=null;_todayAttempt=false;
        _error='Enter a valid YYYY-MM-DD school date within the selected timetable term.';
      });
      return;
    }
    final request=CancelToken();
    FocusScope.of(context).unfocus();
    setState((){
      _releaseTodayCleanup();_pending=request;_rows=null;_shownDate=null;_error=null;_todayAttempt=today;
      if(today)_date.clear();
    });
    try{
      if(today) {
        final lease=await _session.access();
        if(!_current||!identical(_pending,request)||request.isCancelled) return;
        _todayCleanup=_session.registerAccessCleanup(lease,(){
          if(mounted) setState(_clear);
        });
      }
      final recorded=today
        ?await _runtime.directory.currentOwnTeacherDayTimetableToday(_school,_assigned,_term,cancel:request)
        :(on:date,periods:await _runtime.directory.currentOwnTeacherDayTimetable(
          _school,_assigned,_term,date,cancel:request));
      if(!_current||!identical(_pending,request)||request.isCancelled)return;
      setState((){
        _pending=null;_rows=recorded.periods;_shownDate=recorded.on;
      });
    }catch(_){
      if(!_current||!identical(_pending,request))return;
      setState((){
        _releaseTodayCleanup();_pending=null;_error=today
          ?'Today’s recorded regular periods are unavailable for this selected term and current assignment. This does not mean there were no recorded periods.'
          :'The exact recorded regular periods could not be verified for this date and current assignment.';
      });
    }
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final rows=_rows,shownDate=_shownDate;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:widget.onBack,child:const Text('Return to my regular periods')),
      _Heading('My recorded regular periods on a date','${_assigned.label} · Section: ${_assigned.section} · ${_term.label}'),
      Text('Choose a school-local date within ${_labelDateRange(context,_term.startsOn,_term.endsOn)}, or explicitly check Today using the school’s current server date.'),
      const Text('Only your recorded recurring periods for this selected class, term and weekday. This is not a published or complete daily schedule and does not include dated changes, calendar closures, substitutes or attendance.'),
      TextField(controller:_date,enabled:_pending==null,maxLength:10,
        keyboardType:TextInputType.datetime,autocorrect:false,enableSuggestions:false,
        decoration:const InputDecoration(labelText:'School timetable date',hintText:'YYYY-MM-DD'),
        onChanged:(_)=>setState((){_releaseTodayCleanup();_rows=null;_shownDate=null;_error=null;_todayAttempt=false;})),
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
        for(final period in rows)
          Card(child:ListTile(title:Text(period.subjectLabel),
            subtitle:Text('${period.subjectCode} · ${period.startsAt} to ${period.endsAt} (school wall time)'))),
      ],
    ]);
  }
}
