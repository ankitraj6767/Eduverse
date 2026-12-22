part of 'workspace_screen.dart';

class _PrivateGraduationReleaseView extends StatefulWidget{
  const _PrivateGraduationReleaseView({
    required this.school,required this.runtime,required this.student,
    required this.record,required this.close,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StudentPlacementLink student;
  final StudentGraduationRecord record;
  final VoidCallback close;
  @override
  State<_PrivateGraduationReleaseView> createState()=>_PrivateGraduationReleaseViewState();
}
class _PrivateGraduationReleaseViewState extends State<_PrivateGraduationReleaseView>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _student=widget.student;
  late final _record=widget.record;
  late final _session=_runtime.session;
  late final _generation=_session.generation;
  late final _epoch=_session.protectedReadEpoch;
  CancelToken? _pending;
  PrivateGraduationReleaseReview? _review;
  PrivateGraduationReleaseOutcome? _outcome;
  bool _failed=false;
  bool get _current=>mounted && identical(widget.school,_school) &&
      identical(widget.runtime,_runtime) && identical(widget.student,_student) &&
      identical(widget.record,_record) && _school.canReviewPrivateGraduationRelease &&
      _session.phase==SessionPhase.signedIn && !_session.protectedReadsSuspended &&
      _session.generation==_generation && _session.protectedReadEpoch==_epoch;
  @override
  void initState(){super.initState();_session.addListener(_privacyChanged);}
  @override
  void didUpdateWidget(covariant _PrivateGraduationReleaseView oldWidget){
    super.didUpdateWidget(oldWidget);if(!_current)_clear();
  }
  @override
  void dispose(){_session.removeListener(_privacyChanged);_clear();super.dispose();}
  void _clear(){_pending?.cancel();_pending=null;_review=null;_outcome=null;_failed=false;}
  void _privacyChanged(){if(mounted && !_current)setState(_clear);}

  Future<void> _prepare()async{
    if(!_current || _pending!=null || _review!=null || _outcome!=null)return;
    final request=CancelToken();
    setState((){_pending=request;_failed=false;});
    PrivateGraduationReleaseReview? review;
    try{
      review=await _runtime.directory.reviewPrivateGraduationRelease(
        _school,_student,_record,cancel:request,
      );
    }catch(_){
      // Native actions separately prove the actor is an eligible reviewer.
      // A denied or stale action gives no eligibility or identity inference.
    }
    if(!_current || !identical(request,_pending) || request.isCancelled)return;
    setState((){_pending=null;_review=review;_failed=review==null;});
  }

  Future<void> _finish({bool check=false})async{
    final review=_review;
    if(!_current || _pending!=null || review==null ||
        (check?_outcome!=PrivateGraduationReleaseOutcome.uncertain:_outcome!=null)) {
      return;
    }
    final request=CancelToken();
    setState(()=>_pending=request);
    final result=check
        ?await _runtime.directory.checkReviewedPrivateGraduationRelease(_school,review,cancel:request)
        :await _runtime.directory.releaseReviewedPrivateGraduation(_school,review,cancel:request);
    if(!_current || !identical(request,_pending) || request.isCancelled)return;
    setState((){_pending=null;_outcome=result;});
  }

  @override
  Widget build(BuildContext context){
    if(!_current)return const SizedBox.shrink();
    final review=_review,outcome=_outcome;
    final format=MaterialLocalizations.of(context).formatFullDate;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Review independent graduation release',_school.displayName),
      const Text('This releases one private historical graduation record only. It does not change '
          'enrollment, placement or attendance, and is not a credential. The server checks '
          'that the reviewing actor is different from the draft author.'),
      if(_pending!=null)
        const LinearProgressIndicator(semanticsLabel:'Checking exact graduation release')
      else if(review==null)...[
        if(_failed)Semantics(liveRegion:true,child:const Text(
          'This exact draft could not be reviewed for independent release. No release was sent. '
          'If an earlier terminal request was interrupted, inspect that exact recorded status.',
        )),
        OutlinedButton(onPressed:_prepare,child:const Text('Check exact release review')),
      ]else...[
        Text('Known learner: ${review.learnerName} · ${review.learnerNumber}'),
        Text('Recorded academic year: ${review.academicYearLabel}'),
        Text('Recorded class: ${review.classLabel}${review.section.isEmpty?'':' · Section ${review.section}'}'),
        Text('Drafted on: ${format(review.draftedOn)} (school date)'),
        Text('Reviewed release day: ${format(review.schoolDay)} · ${review.timezone}'),
        if(outcome==null)...[
          const Text('Confirm only this exact draft, its recorded placement and the reviewed school day.'),
          FilledButton(onPressed:_finish,child:const Text('Confirm this private graduation release')),
        ]else...[
          Semantics(liveRegion:true,child:Text(switch(outcome){
            PrivateGraduationReleaseOutcome.released=>'Exact private graduation release recorded.',
            PrivateGraduationReleaseOutcome.observed=>'The exact record is now released on the reviewed day. This status check sent no change.',
            PrivateGraduationReleaseOutcome.notSent=>'No release request was sent from this review. The current draft could not be verified.',
            PrivateGraduationReleaseOutcome.uncertain=>'Graduation release could not be confirmed. '
                'An unverified reply does not mean the record was never released.',
          })),
          if(outcome==PrivateGraduationReleaseOutcome.uncertain)
            OutlinedButton(onPressed:()=>_finish(check:true),child:const Text('Check exact recorded release (read-only)')),
          const Text('Checking never resends release or cancellation and does not prove current enrollment.'),
        ],
      ],
      OutlinedButton(onPressed:widget.close,child:const Text('Back to graduation record')),
    ]);
  }
}
