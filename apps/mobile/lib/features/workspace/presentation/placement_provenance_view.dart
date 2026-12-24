part of 'workspace_screen.dart';

class _PlacementProvenanceView extends StatefulWidget {
  const _PlacementProvenanceView({
    super.key,
    required this.school,
    required this.student,
    required this.placement,
    required this.runtime,
    this.openOriginalPromotion,
  });
  final SchoolMembership school;
  final StudentPlacementLink student;
  final StudentPlacement placement;
  final WorkspaceRuntime runtime;
  final ValueChanged<AccessLease>? openOriginalPromotion;

  @override
  State<_PlacementProvenanceView> createState()=>_PlacementProvenanceViewState();
}

class _PlacementProvenanceViewState extends State<_PlacementProvenanceView>{
  AccessLease? _promotionLease;

  Future<PlacementProvenance> _load(CancelToken cancel)async{
    _promotionLease=null;
    final school=widget.school,student=widget.student,placement=widget.placement,runtime=widget.runtime;
    AccessLease? lease;
    if(widget.openOriginalPromotion!=null&&runtime.directory.canReviewOriginalPromotion(school,placement)){
      try{lease=await runtime.session.access();}catch(_){
        // Preserve the ordinary read-only route without a promotion entry.
      }
    }
    final record=await runtime.directory.readPlacementProvenance(school,student,placement,cancel:cancel);
    if(mounted&&!cancel.isCancelled&&identical(widget.school,school)&&identical(widget.student,student)&&
        identical(widget.placement,placement)&&identical(widget.runtime,runtime)&&lease!=null&&
        runtime.session.isCurrentBearer(lease)&&record.outgoingPromotionTimestamp==null){
      _promotionLease=lease;
    }
    return record;
  }

  @override
  void didUpdateWidget(covariant _PlacementProvenanceView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(widget.school,oldWidget.school)||!identical(widget.student,oldWidget.student)||
        !identical(widget.placement,oldWidget.placement)||!identical(widget.runtime,oldWidget.runtime)){
      _promotionLease=null;
    }
  }
  @override
  void dispose(){_promotionLease=null;super.dispose();}

  @override
  Widget build(BuildContext context) => _WorkspacePager<PlacementProvenance, Never>(
    load: (_, cancel) => _load(cancel),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'The exact placement record could not be verified',
    content: (record, _, refresh, _) {
      final schoolDay = MaterialLocalizations.of(
        context,
      ).formatFullDate(record.schoolToday);
      final promotion = record.outgoingPromotionTimestamp,lease=_promotionLease;
      final canOpen=promotion==null&&lease!=null&&widget.openOriginalPromotion!=null&&
        widget.runtime.session.isCurrentBearer(lease)&&
        widget.runtime.directory.canReviewOriginalPromotion(widget.school,widget.placement);
      return _List(
        count: canOpen?8:7,
        item: (_, i) => switch (i) {
          0 => _Heading(
            'Recorded placement details',
            '${widget.placement.yearLabel} · ${widget.placement.classLabel} · Section ${widget.placement.section}',
          ),
          1 => Text(
            'Academic year dates: '
            '${_labelDateRange(context, record.academicYearStart, record.academicYearEnd)}',
          ),
          2 => Text(
            'School date at lookup: $schoolDay · School zone: ${record.timezone}',
          ),
          3 => _PlanTextCard(
            'Placement recorded at (timestamp with offset)',
            record.placementTimestamp,
          ),
          4 => _PlanTextCard(
            'Outgoing promotion record',
            promotion ??
                'No outgoing promotion record was found for this placement.',
          ),
          5 => const Text(
            'These are recorded facts only. They do not establish current enrollment or an effective enrollment date.',
          ),
          6 => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: refresh,
              child: const Text('Refresh exact placement record'),
            ),
          ),
          _ => OutlinedButton(
            onPressed:canOpen?(){
              final current=_promotionLease;
              if(identical(current,lease)&&current!=null&&widget.runtime.session.isCurrentBearer(current)){
                widget.openOriginalPromotion?.call(current);
              }
            }:null,
            child:const Text('Review one original manual promotion'),
          ),
        },
      );
    },
  );
}
