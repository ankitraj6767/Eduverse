part of 'workspace_screen.dart';

class _StaffReportTemplatesView extends StatefulWidget {
  const _StaffReportTemplatesView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffReportTemplatesView> createState() =>
      _StaffReportTemplatesViewState();
}

class _StaffReportTemplatesViewState extends State<_StaffReportTemplatesView> {
  StaffReportTemplate? _selection;
  StaffReportTemplatesPage? _visibleCatalogue;
  AccessLease? _creationEntryLease,_creationOwner;
  VoidCallback? _creationCleanup;
  AccessLease? _versionAppendOwner;
  VoidCallback? _versionAppendCleanup;
  Object? _versionAppendOpening;
  bool _freshAfterAppend=false;
  ({StaffReportTemplatesCursor after, int page})? _returnPosition;
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _session = _runtime.session;
  late final _account = _session.generation;
  late int _epoch = _session.protectedReadEpoch;

  bool get _current =>
      mounted &&
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canReadStaffReportTemplates &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  void _releaseCreationOwner(){
    _creationCleanup?.call();_creationCleanup=null;
    _creationEntryLease=null;_creationOwner=null;
  }
  void _clearCreation(){
    _releaseCreationOwner();
    _selection=null;_visibleCatalogue=null;_returnPosition=null;_freshAfterAppend=true;
    if(identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&_session.generation==_account){
      _epoch=_session.protectedReadEpoch;
    }
  }
  Future<StaffReportTemplatesPage> _loadCatalogue(StaffReportTemplatesCursor? after,CancelToken cancel)async{
    AccessLease? lease;
    _creationEntryLease=null;
    if(_runtime.directory.canReviewReportTemplateCreation(_school)){
      try{lease=await _session.access();}catch(_){
        // Ordinary template reading does not require a creation lease.
      }
    }
    final page=await _runtime.directory.staffReportTemplates(_school,after:after,cancel:cancel);
    if(_current&&!cancel.isCancelled&&_selection==null&&_creationOwner==null&&!_freshAfterAppend&&
        lease!=null&&_session.isCurrentBearer(lease)){
      _creationEntryLease=lease;
    }
    return page;
  }
  void _openCreation(StaffReportTemplatesPage page){
    final lease=_creationEntryLease;
    if(!_current||_selection!=null||!identical(_visibleCatalogue,page)||_creationOwner!=null||
        _versionAppendOwner!=null||_versionAppendOpening!=null||
        !_runtime.directory.canReviewReportTemplateCreation(_school)){return;}
    if(lease==null||!_session.isCurrentBearer(lease)){setState(_clearCreation);return;}
    try{
      _creationOwner=lease;
      _creationCleanup=_session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_creationOwner,lease)){setState(_clearCreation);}
      });
      setState((){_visibleCatalogue=null;_returnPosition=null;});
    }on NoWorkspaceSession{setState(_clearCreation);}
  }
  void _releaseVersionAppendOwner(){
    _versionAppendCleanup?.call();_versionAppendCleanup=null;
    _versionAppendOwner=null;_versionAppendOpening=null;
  }
  void _clearVersionAppend(){
    _releaseVersionAppendOwner();
    _selection=null;_visibleCatalogue=null;_returnPosition=null;_freshAfterAppend=true;
    // Raw lease invalidation can advance the protected-read epoch without
    // notifying the widget tree. Only this cleared owned route may adopt it.
    if(identical(widget.school,_school)&&identical(widget.runtime,_runtime)&&_session.generation==_account){
      _epoch=_session.protectedReadEpoch;
    }
  }
  Future<void> _openVersionAppend(StaffReportTemplate selected)async{
    if(!_current||!identical(_selection,selected)||_versionAppendOwner!=null||_versionAppendOpening!=null||
        !_runtime.directory.canReviewReportTemplateVersionAppend(_school,selected)){return;}
    final opening=Object();
    setState(()=>_versionAppendOpening=opening);
    try{
      final lease=await _session.access();
      if(!mounted||!identical(_versionAppendOpening,opening)){return;}
      if(!_current||!identical(_selection,selected)||!_session.isCurrentBearer(lease)||
          !_runtime.directory.canReviewReportTemplateVersionAppend(_school,selected)){
        setState(_clearVersionAppend);return;
      }
      _versionAppendOwner=lease;
      _versionAppendCleanup=_session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_versionAppendOwner,lease)){setState(_clearVersionAppend);}
      });
      setState(()=>_versionAppendOpening=null);
    }catch(_){
      if(mounted&&identical(_versionAppendOpening,opening)){setState(_clearVersionAppend);}
    }
  }
  @override
  void didUpdateWidget(covariant _StaffReportTemplatesView oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!identical(widget.school,_school)||!identical(widget.runtime,_runtime)){
      _releaseCreationOwner();
    }
    if((!identical(widget.school,_school)||!identical(widget.runtime,_runtime))&&
        (_versionAppendOwner!=null||_versionAppendOpening!=null)){_clearVersionAppend();}
  }
  @override
  void dispose(){_releaseCreationOwner();_releaseVersionAppendOwner();_selection=null;_visibleCatalogue=null;_returnPosition=null;super.dispose();}

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _selection;
    final creationOwner=_creationOwner;
    if(creationOwner!=null){
      if(!_session.isCurrentBearer(creationOwner)){
        return ListView(padding:const EdgeInsets.all(16),children:[
          const Text('The private template creation review is no longer current.'),
          OutlinedButton(onPressed:()=>setState(_clearCreation),child:const Text('Return to report card templates')),
        ]);
      }
      return _ReportTemplateCreationView(
        key:ValueKey(('template-creation',school,runtime,creationOwner)),
        school:school,runtime:runtime,lease:creationOwner,onBack:()=>setState(_clearCreation),
      );
    }
    final owner=_versionAppendOwner;
    if(owner!=null&&selected!=null){
      if(!_session.isCurrentBearer(owner)){
        return ListView(padding:const EdgeInsets.all(16),children:[
          const Text('The private template version review is no longer current.'),
          OutlinedButton(onPressed:()=>setState(_clearVersionAppend),child:const Text('Return to report card templates')),
        ]);
      }
      return _ReportTemplateVersionAppendView(
        key:ValueKey(('template-version-append',school,runtime,selected,owner)),
        school:school,runtime:runtime,selected:selected,lease:owner,
        onBack:()=>setState(_clearVersionAppend),
      );
    }
    if(selected==null&&_freshAfterAppend){
      return ListView(padding:const EdgeInsets.all(16),children:[
        _Heading('Report card templates',school.displayName),
        const Text('Load a fresh template catalogue before reviewing another version.'),
        FilledButton(onPressed:()=>setState(()=>_freshAfterAppend=false),child:const Text('Load fresh report card templates')),
      ]);
    }
    if (selected == null) {
      return _WorkspacePager<
        StaffReportTemplatesPage,
        StaffReportTemplatesCursor
      >(
        initialPosition: _returnPosition,
        load: _loadCatalogue,
        signOut: runtime.session.signOut,
        errorTitle: 'Report card templates could not be loaded',
        content: (data, page, first, next) {
          _visibleCatalogue = data;
          bool currentPage() =>
              _current &&
              _selection == null &&
              identical(_visibleCatalogue, data);
          return _List(
            count: data.rows.length + 3,
            item: (_, index) {
              if (index == 0) {
                return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  _Heading('Report card templates',
                    '${school.displayName} · Latest configured versions · Read only'),
                  if(runtime.directory.canReviewReportTemplateCreation(school)&&_creationEntryLease!=null&&
                      _session.isCurrentBearer(_creationEntryLease!))
                    OutlinedButton(onPressed:()=>_openCreation(data),child:const Text('Review a new report template')),
                ]);
              }
              if (index == 1) {
                return _WorkspacePageStart(
                  page: page,
                  first: () {
                    if (!currentPage()) return;
                    _visibleCatalogue = null;_creationEntryLease=null;
                    first();
                  },
                  label: 'Refresh report card templates',
                );
              }
              if (index == data.rows.length + 2) {
                return _WorkspacePageEnd(
                  page: page,
                  empty: data.rows.isEmpty
                      ? (page == 1
                            ? 'No report card templates were found.'
                            : 'No more report card templates were found.')
                      : null,
                  onNext: data.next == null
                      ? null
                      : () {
                          if (!currentPage()) return;
                          _visibleCatalogue = null;_creationEntryLease=null;
                          next(data.next!);
                        },
                );
              }
              final row = data.rows[index - 2];
              return Card(
                child: ListTile(
                  title: Text(row.label),
                  subtitle: Text('Version ${row.version}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    if (!currentPage()) return;
                    final cursor = data.sourcePageCursor;
                    setState(() {
                      _visibleCatalogue = null;_creationEntryLease=null;
                      _returnPosition = cursor == null
                          ? null
                          : (after: cursor, page: page);
                      _selection = row;
                    });
                  },
                ),
              );
            },
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
          child: TextButton(
            onPressed: () {
              if (!_current || !identical(_selection, selected)) return;
              setState(() {_releaseVersionAppendOwner();_selection = null;});
            },
            child: const Text('Back to report card templates'),
          ),
        ),
        Expanded(
          child: _WorkspacePager<List<StaffReportSection>, Never>(
            load: (_, cancel) => runtime.directory.staffReportTemplateSections(
              school,
              selected,
              cancel: cancel,
            ),
            signOut: runtime.session.signOut,
            errorTitle: 'Template sections could not be loaded',
            content: (sections, page, first, _) => _List(
              count: sections.length + 2,
              item: (_, index) {
                if (index == 0) {
                  return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                    _Heading(
                      selected.label,
                      'Version ${selected.version} · Read only\n'
                      'This shows a template definition, not a student report card.',
                    ),
                    if(runtime.directory.canReviewReportTemplateVersionAppend(school,selected))
                      OutlinedButton(onPressed:_versionAppendOpening==null?()=>_openVersionAppend(selected):null,
                        child:const Text('Review append of a template version')),
                  ]);
                }
                if (index == 1) {
                  return _WorkspacePageStart(
                    page: page,
                    first: first,
                    label: 'Refresh template sections',
                  );
                }
                final section = sections[index - 2];
                return Card(
                  child: ListTile(
                    title: Text(section.heading),
                    subtitle: Text(section.kind.label),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
